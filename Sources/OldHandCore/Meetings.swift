import Foundation

/// What a pad learns about a meeting. The link, the guests and the notes stay on the Mac.
public struct Meeting: Codable, Equatable {
    public var id: String, title: String
    /// Milliseconds since 1970.
    public var start: Double, end: Double
    /// Seconds from UTC on the Mac when it starts. Old Safari has no time zone data of its own.
    public var offset: Int
    public var joins: Bool
    public init(id: String, title: String, start: Double, end: Double, offset: Int, joins: Bool) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.offset = offset; self.joins = joins
    }
}

/// An event as the Mac's calendar has it.
public struct CalendarEvent {
    public var title: String, calendar: String, start: Date, end: Date
    public var allDay = false, declined = false
    /// Anywhere a meeting link might be: the link field, the place, the notes.
    public var texts: [String] = []
    public init(title: String, calendar: String, start: Date, end: Date, allDay: Bool = false, declined: Bool = false, texts: [String] = []) {
        self.title = title; self.calendar = calendar; self.start = start; self.end = end
        self.allDay = allDay; self.declined = declined; self.texts = texts
    }

    public var id: String { String(Store.hash("\(title)|\(start.timeIntervalSince1970)").prefix(16)) }

    static let services = ["zoom.us", "zoomgov.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
                           "app.slack.com", "facetime.apple.com", "whereby.com", "gotomeeting.com", "goto.com", "chime.aws"]

    /// Anyone can send an invitation, so only a secure link to a meeting service counts.
    public var link: URL? {
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts {
            for match in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, url.scheme?.lowercased() == "https", url.user == nil, url.path.count > 1, let host = url.host?.lowercased() else { continue }
                if Self.services.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    /// The next few, soonest first. Leaves out anything over, declined, or a day long and more.
    /// `calendars` is a list of names with commas. Blank means all of them.
    public static func upcoming(_ events: [CalendarEvent], calendars: String?, now: Date = Date()) -> [Meeting] {
        let wanted = (calendars ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        var seen = Set<String>()
        return events
            .filter { !$0.allDay && !$0.declined && $0.end > now && $0.end.timeIntervalSince($0.start) < 86_400 }
            .filter { wanted.isEmpty || wanted.contains($0.calendar.lowercased()) }
            // The copy with a link wins when the same meeting is on two calendars.
            .sorted { ($0.start, $0.link == nil ? 1 : 0) < ($1.start, $1.link == nil ? 1 : 0) }
            .filter { seen.insert($0.id).inserted }
            .prefix(8)
            .map { Meeting(id: $0.id, title: String($0.title.prefix(120)), start: $0.start.timeIntervalSince1970 * 1000, end: $0.end.timeIntervalSince1970 * 1000,
                           offset: TimeZone.current.secondsFromGMT(for: $0.start), joins: $0.link != nil) }
    }
}
