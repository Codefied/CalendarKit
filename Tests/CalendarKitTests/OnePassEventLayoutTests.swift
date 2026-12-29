import XCTest
@testable import CalendarKit

@MainActor
final class OnePassEventLayoutTests: XCTestCase {
    private let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_796_688_000))
    private let timeline = TimelineView(frame: CGRect(x: 0, y: 0, width: 375, height: 1300))

    func testRandomSchedulesMatchTheOriginalLayout() {
        var generator = SeededGenerator(seed: 1192)
        for iteration in 0..<400 {
            let count = Int.random(in: 0...40, using: &generator)
            let step = [1, 7, 15, 60].randomElement(using: &generator)!
            let longestSteps = [2, 8, 40].randomElement(using: &generator)!
            let events = (0..<count).map { _ in
                event(
                    startMinute: Int.random(in: -120...1500, using: &generator) / step * step,
                    minutes: Int.random(in: 0...longestSteps, using: &generator) * step,
                    isAllDay: Int.random(in: 0..<12, using: &generator) == 0
                )
            }
            let repeated = events.filter { _ in Int.random(in: 0..<15, using: &generator) == 0 }
            assertSameLayout(
                (events + repeated).shuffled(using: &generator),
                eventGap: [-1, 0, 1].randomElement(using: &generator)!,
                leadingInset: [0, 53, 80].randomElement(using: &generator)!,
                eventsWillOverlap: Int.random(in: 0..<5, using: &generator) == 0,
                "iteration \(iteration)"
            )
        }
    }

    func testEdgeCasesMatchTheOriginalLayout() {
        let repeated = event(startMinute: 540, minutes: 60)
        let repeatedInstant = event(startMinute: 540, minutes: 0)
        let schedules: [String: [Event]] = [
            "empty": [],
            "single": [event(startMinute: 540, minutes: 60)],
            "back to back": (0..<6).map { event(startMinute: 540 + $0 * 60, minutes: 60) },
            "identical": (0..<6).map { _ in event(startMinute: 540, minutes: 60) },
            "staircase": (0..<12).map { event(startMinute: 540 + $0 * 15, minutes: 45) },
            "long one behind short ones": [event(startMinute: 0, minutes: 1440)]
                + (0..<12).map { event(startMinute: 480 + $0 * 30, minutes: 30) },
            "column is reused": [
                event(startMinute: 540, minutes: 180),
                event(startMinute: 540, minutes: 30),
                event(startMinute: 600, minutes: 30)
            ],
            "zero length": [
                event(startMinute: 540, minutes: 0),
                event(startMinute: 540, minutes: 60),
                event(startMinute: 600, minutes: 0)
            ],
            "crosses midnight": [event(startMinute: -60, minutes: 120), event(startMinute: 1410, minutes: 120)],
            "same descriptor twice": [repeated, event(startMinute: 540, minutes: 60), repeated],
            "same zero length descriptor twice": [repeatedInstant, repeatedInstant]
        ]
        for (name, events) in schedules {
            for eventGap in [-1.0, 0.0, 1.0] {
                for eventsWillOverlap in [false, true] {
                    assertSameLayout(events, eventGap: eventGap, eventsWillOverlap: eventsWillOverlap, name)
                }
            }
        }
    }

    func testOverlappingEventsShareTheWidth() {
        let events = [
            event(startMinute: 540, minutes: 180),
            event(startMinute: 540, minutes: 30),
            event(startMinute: 600, minutes: 30)
        ]

        let frames = frames(events, usesOnePassEventLayout: true, eventGap: 1, eventsWillOverlap: false)

        XCTAssertEqual(Set(frames.map(\.width)), [161])
        XCTAssertEqual(frames.map(\.minX), [214, 53, 53])
    }

    func testAWidthChangeMovesEventsTheWayTheOriginalLayoutDoes() {
        let events = [540, 540, 555, 600, 700].map { event(startMinute: $0, minutes: 90) }

        let layouts = [false, true].map { usesOnePassEventLayout in
            let timeline = TimelineView(frame: CGRect(x: 0, y: 0, width: 0, height: 1300))
            timeline.date = day
            timeline.usesOnePassEventLayout = usesOnePassEventLayout
            let attributes = events.map(EventLayoutAttributes.init)
            timeline.layoutAttributes = attributes
            return [375.0, 812, 320].map { width in
                timeline.frame.size.width = width
                timeline.layoutIfNeeded()
                return attributes.map(\.frame)
            }
        }

        XCTAssertEqual(layouts[0].map(\.last?.width), [322, 759, 267])
        XCTAssertEqual(layouts[1], layouts[0])
    }

    func testAVeryBusyDayLaysOutFasterThanWithTheOriginalLayout() {
        let events = (0..<600).map { event(startMinute: 480 + $0 % 36 * 15, minutes: 60 + $0 % 3 * 60) }
            + [event(startMinute: 0, minutes: 1440)]
        _ = layoutTime(events, usesOnePassEventLayout: true)

        let original = layoutTime(events, usesOnePassEventLayout: false)
        let onePass = (0..<3).map { _ in layoutTime(events, usesOnePassEventLayout: true) }.min()!

        XCTAssertLessThan(onePass * 3, original)
    }

    func testBothLayoutsStackEventViewsTheSameWayOnEveryReload() {
        let events = [540, 540, 555, 600, 700].map { event(startMinute: $0, minutes: 90) }

        let stackings = [false, true].map { usesOnePassEventLayout in
            let timeline = TimelineView(frame: CGRect(x: 0, y: 0, width: 375, height: 1300))
            timeline.date = day
            timeline.usesOnePassEventLayout = usesOnePassEventLayout
            return (0..<3).map { _ in
                timeline.layoutAttributes = events.map(EventLayoutAttributes.init)
                timeline.layoutIfNeeded()
                return timeline.subviews.compactMap { ($0 as? EventView)?.descriptor }.map(ObjectIdentifier.init)
            }
        }

        XCTAssertEqual(stackings[0].map(\.count), [5, 5, 5])
        XCTAssertEqual(stackings[0], stackings[1])
    }

    func testEveryPageUsesTheLayoutSetWhenItLoadsItsEvents() throws {
        let dayView = DayView()
        let source = EventSource(events: [event(startMinute: 540, minutes: 60)])
        dayView.dataSource = source
        XCTAssertFalse(dayView.usesOnePassEventLayout)

        let pager = try XCTUnwrap(
            Mirror(reflecting: dayView.timelinePagerView).children
                .first { $0.label == "pagingViewController" }?.value as? UIPageViewController
        )
        let visible = try XCTUnwrap(pager.viewControllers?.first as? TimelineContainerController)
        let neighbour = try XCTUnwrap(
            dayView.timelinePagerView.pageViewController(pager, viewControllerAfter: visible) as? TimelineContainerController
        )
        pager.addChild(neighbour)

        for isOn in [true, false] {
            dayView.usesOnePassEventLayout = isOn
            dayView.reloadData()
            let new = try XCTUnwrap(
                dayView.timelinePagerView.pageViewController(pager, viewControllerBefore: visible) as? TimelineContainerController
            )

            XCTAssertEqual([visible, neighbour, new].map(\.timeline.usesOnePassEventLayout), [isOn, isOn, isOn])
        }
    }

    // MARK: - Helpers

    private func event(startMinute: Int, minutes: Int, isAllDay: Bool = false) -> Event {
        let event = Event()
        event.dateInterval = DateInterval(
            start: day.addingTimeInterval(Double(startMinute) * 60),
            duration: Double(minutes) * 60
        )
        event.isAllDay = isAllDay
        return event
    }

    private func frames(
        _ events: [Event], usesOnePassEventLayout: Bool,
        eventGap: Double, leadingInset: Double = 53, eventsWillOverlap: Bool
    ) -> [CGRect] {
        var style = TimelineStyle()
        style.eventGap = eventGap
        style.leadingInset = leadingInset
        style.eventsWillOverlap = eventsWillOverlap
        timeline.updateStyle(style)
        timeline.date = day
        timeline.usesOnePassEventLayout = usesOnePassEventLayout
        let attributes = events.map(EventLayoutAttributes.init)
        timeline.layoutAttributes = attributes
        return attributes.map(\.frame)
    }

    private func layoutTime(_ events: [Event], usesOnePassEventLayout: Bool) -> TimeInterval {
        let start = Date()
        _ = frames(events, usesOnePassEventLayout: usesOnePassEventLayout, eventGap: 1, eventsWillOverlap: false)
        return Date().timeIntervalSince(start)
    }

    private func assertSameLayout(
        _ events: [Event], eventGap: Double, leadingInset: Double = 53, eventsWillOverlap: Bool, _ message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let original = frames(
            events, usesOnePassEventLayout: false,
            eventGap: eventGap, leadingInset: leadingInset, eventsWillOverlap: eventsWillOverlap
        )
        let onePass = frames(
            events, usesOnePassEventLayout: true,
            eventGap: eventGap, leadingInset: leadingInset, eventsWillOverlap: eventsWillOverlap
        )
        XCTAssertEqual(onePass, original, message, file: file, line: line)
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

private final class EventSource: EventDataSource {
    let events: [EventDescriptor]

    init(events: [EventDescriptor]) {
        self.events = events
    }

    func eventsForDate(_ date: Date) -> [EventDescriptor] { events }
}
