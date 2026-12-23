import XCTest
@testable import CalendarKit

@MainActor
final class PageTransitionQueueTests: XCTestCase {
    func testSerializationIsOptInForEachDayView() {
        let original = DayView()
        let disabled = DayView(serializesPageTransitions: false)
        let enabled = DayView(serializesPageTransitions: true)

        for view in [original, disabled] {
            XCTAssertNil(view.dayHeaderView.transitionQueue)
            XCTAssertNil(view.timelinePagerView.transitionQueue)
        }
        XCTAssertNotNil(enabled.dayHeaderView.transitionQueue)
        XCTAssertNotNil(enabled.timelinePagerView.transitionQueue)
        XCTAssertFalse(enabled.dayHeaderView.transitionQueue === enabled.timelinePagerView.transitionQueue)
    }

    func testOnlyTheLatestRequestRunsAfterAnInteractiveTransition() async {
        let queue = PageTransitionQueue()
        let first = Date(timeIntervalSince1970: 0)
        let last = Date(timeIntervalSince1970: 86400)
        let drained = expectation(description: "Latest date delivered once")

        queue.beginInteractiveTransition()
        XCTAssertTrue(queue.enqueueIfBusy(first))
        XCTAssertTrue(queue.enqueueIfBusy(last))
        XCTAssertFalse(queue.canCommit(first))
        XCTAssertTrue(queue.canCommit(last))
        queue.finish { date in
            XCTAssertEqual(date, last)
            drained.fulfill()
        }

        await fulfillment(of: [drained], timeout: 2)
        XCTAssertFalse(queue.enqueueIfBusy(first))
    }

    func testRequestBeforeTheNextRunLoopSupersedesThePendingDate() async {
        let queue = PageTransitionQueue()
        let nextTurn = expectation(description: "Main queue drained")
        queue.beginInteractiveTransition()
        XCTAssertTrue(queue.enqueueIfBusy(Date(timeIntervalSince1970: 0)))
        queue.finish { _ in XCTFail("Obsolete move") }
        XCTAssertFalse(queue.enqueueIfBusy(Date(timeIntervalSince1970: 86400)))
        DispatchQueue.main.async { nextTurn.fulfill() }

        await fulfillment(of: [nextTurn], timeout: 2)
    }

    func testProgrammaticPagingOnlySuspendsAnEnabledPagingPan() throws {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        let scrollView = try XCTUnwrap(pager.view.subviews.compactMap { $0 as? UIScrollView }.first)
        let queue = PageTransitionQueue()

        for wasEnabled in [true, false] {
            scrollView.panGestureRecognizer.isEnabled = wasEnabled
            queue.beginProgrammaticTransition(in: pager)
            XCTAssertFalse(scrollView.panGestureRecognizer.isEnabled)
            XCTAssertTrue(pager.view.isUserInteractionEnabled)
            XCTAssertTrue(scrollView.isUserInteractionEnabled)
            queue.finish { _ in XCTFail("Unexpected move") }
            XCTAssertEqual(scrollView.panGestureRecognizer.isEnabled, wasEnabled)
        }
    }

    func testNewerProgrammaticRequestWinsEvenWhenItReturnsToTheOriginalDay() throws {
        let controller = RecordingController()
        controller.dayView = DayView(serializesPageTransitions: true)
        controller.loadViewIfNeeded()
        let state = try XCTUnwrap(controller.dayView.state)
        let observer = RecordingObserver()
        state.subscribe(client: observer)
        let original = state.selectedDate
        let next = try XCTUnwrap(state.calendar.date(byAdding: .day, value: 1, to: original))
        controller.nextRequest = original

        controller.move(to: next)

        XCTAssertEqual(state.selectedDate, original)
        XCTAssertEqual(observer.dates, [original])
    }

    func testSelectingTheVisibleDayPreservesDataAndDelegateCalls() throws {
        for enabled in [false, true] {
            let controller = RecordingController()
            controller.dayView = DayView(serializesPageTransitions: enabled)
            controller.loadViewIfNeeded()
            let selectedDate = try XCTUnwrap(controller.dayView.state?.selectedDate)
            controller.requests.removeAll()

            controller.move(to: selectedDate)

            XCTAssertEqual(controller.requests, [selectedDate])
            XCTAssertEqual(controller.willMove, [selectedDate])
            XCTAssertTrue(controller.didMove.isEmpty)
        }
    }
}

private final class RecordingObserver: DayViewStateUpdating {
    var dates: [Date] = []

    func move(from oldDate: Date, to newDate: Date) {
        dates.append(newDate)
    }
}

private final class RecordingController: DayViewController {
    var nextRequest: Date?
    var requests: [Date] = []
    var willMove: [Date] = []
    var didMove: [Date] = []

    override func eventsForDate(_ date: Date) -> [EventDescriptor] {
        requests.append(date)
        return []
    }

    override func dayView(dayView: DayView, willMoveTo date: Date) {
        willMove.append(date)
        if let target = nextRequest {
            nextRequest = nil
            move(to: target)
        }
    }

    override func dayView(dayView: DayView, didMoveTo date: Date) {
        didMove.append(date)
    }
}
