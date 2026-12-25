import EventKit
import OldHandCore

/// Reads the coming week from the Mac's own calendars. Only ever called on the sampling queue.
final class Agenda {
    private var store: EKEventStore?, asked = false
    private var events: [CalendarEvent] = [], read = Date.distantPast, problem: String?

    /// The events, or why there are none.
    func upcoming() -> (events: [CalendarEvent], problem: String?) {
        switch EKEventStore.authorizationStatus(for: .event) {
        // The same value as .fullAccess, by the name macOS 13 knows.
        case .authorized: break
        case .notDetermined: ask(); return ([], "Allow the calendar on your Mac")
        default: return ([], "Calendar is off for Old Hand in System Settings")
        }
        if Date().timeIntervalSince(read) > 30 { load() }
        return (events, problem)
    }

    private func ask() {
        // macOS stops an app that asks without saying why, and a bare binary cannot say.
        guard !asked, Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil else { return }
        asked = true
        let store = EKEventStore()
        self.store = store
        if #available(macOS 14, *) { store.requestFullAccessToEvents { _, _ in } } else { store.requestAccess(to: .event) { _, _ in } }
    }

    private func load() {
        // A store opened before permission was given stays empty, so start fresh each time. It is cheap at this pace.
        let store = EKEventStore(), now = Date()
        self.store = store; read = now
        let calendars = store.calendars(for: .event)
        let found = store.events(matching: store.predicateForEvents(withStart: now, end: now.addingTimeInterval(7 * 86_400), calendars: nil))
        events = found.filter { $0.status != .canceled }.map { event in
            CalendarEvent(title: event.title ?? "Busy", calendar: event.calendar?.title ?? "", start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                          declined: event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false,
                          texts: [event.url?.absoluteString, event.location, event.notes].compactMap { $0 })
        }
        let hasAccount = calendars.contains { [.calDAV, .exchange, .mobileMe].contains($0.source.sourceType) }
        problem = events.isEmpty && !hasAccount ? "Add your account in the Calendar app" : nil
    }
}
