import Foundation

public protocol DayViewStateUpdating: AnyObject {
    func move(from oldDate: Date, to newDate: Date)
}

public final class DayViewState {
    public private(set) var calendar: Calendar
    public private(set) var selectedDate: Date
    private var clients = [DayViewStateUpdating]()
    var serializesPageTransitions = false
    private var moveRevision: UInt = 0

    public init(date: Date = Date(), calendar: Calendar = Calendar.autoupdatingCurrent) {
        let date = date.dateOnly(calendar: calendar)
        self.calendar = calendar
        self.selectedDate = date
    }

    public func move(to date: Date) {
        if serializesPageTransitions {
            moveSerially(to: date, notifying: clients)
            return
        }

        let date = date.dateOnly(calendar: calendar)
        notify(clients: clients, moveTo: date)
        selectedDate = date
    }

    public func client(client: DayViewStateUpdating, didMoveTo date: Date) {
        if serializesPageTransitions {
            moveSerially(to: date, notifying: allClientsWithout(client: client))
            return
        }

        let date = date.dateOnly(calendar: calendar)
        notify(clients: allClientsWithout(client: client),
               moveTo: date)
        selectedDate = date
    }

    public func subscribe(client: DayViewStateUpdating) {
        clients.append(client)
    }

    public func unsubscribe(client: DayViewStateUpdating) {
        clients = allClientsWithout(client: client)
    }

    private func allClientsWithout(client: DayViewStateUpdating) -> [DayViewStateUpdating] {
        clients.filter{$0 !== client}
    }

    private func notify(clients: [DayViewStateUpdating], moveTo date: Date) {
        for client in clients {
            client.move(from: selectedDate, to: date)
        }
    }
}

// MARK: - Serialized page transitions

private extension DayViewState {
    func moveSerially(to date: Date, notifying clients: [DayViewStateUpdating]) {
        let date = date.dateOnly(calendar: calendar)
        moveRevision &+= 1
        let revision = moveRevision
        for client in clients {
            client.move(from: selectedDate, to: date)
            // A delegate can synchronously request another day, even the original one.
            guard revision == moveRevision else { return }
        }
        selectedDate = date
    }
}
