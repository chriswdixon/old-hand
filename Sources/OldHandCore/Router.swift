import Foundation

public struct NowPlaying: Codable, Equatable {
    public var title: String, artist: String, playing: Bool
    /// Whole seconds. Nil for radio and anything else without a length.
    public var position: Int?, duration: Int?
    /// When the position was read, in milliseconds since 1970. Pads count on from here.
    public var at: Double?
    /// Changes with the cover. Nil until there is one to fetch.
    public var art: String?
    public init(title: String, artist: String, playing: Bool, position: Int? = nil, duration: Int? = nil, at: Double? = nil) {
        self.title = title; self.artist = artist; self.playing = playing
        self.position = position; self.duration = duration; self.at = at
    }
}

public struct Weather: Codable, Equatable {
    public var temperature: Double, code: Int, unit: String
    /// The town the lookup settled on. Nil for coordinates.
    public var place: String?
    public init(temperature: Double, code: Int, unit: String, place: String? = nil) {
        self.temperature = temperature; self.code = code; self.unit = unit; self.place = place
    }
}

public struct Snapshot: Codable {
    /// 0 to 100. Nil when the current output has no software volume, as with many HDMI displays.
    public var volume: Int?
    public var muted = false
    public var micMuted = false
    /// 0 to 100. Nil when the microphone has no level to change.
    public var micLevel: Int?
    public var awake = false
    public var now: NowPlaying?
    public var cpu: Int?
    public var memory: Int?
    public var battery: Int?
    public var batteries: [Battery] = []
    public var weather: [String: Weather] = [:]
    /// Why a weather tile has nothing to show, by tile id.
    public var weatherProblems: [String: String] = [:]
    /// The coming meetings, by tile id.
    public var meetings: [String: [Meeting]] = [:]
    public var meetingsProblem: String?
    public init() {}
}

/// Everything that touches the Mac sits behind this, so the router can be tested without one.
public protocol Machine: AnyObject {
    func perform(_ action: ActionKind, value: String?, app: String?) throws
    func setVolume(_ percent: Int) throws
    func setMicLevel(_ percent: Int) throws
    /// How loud the microphone is right now, 0 to 100.
    func meter() throws -> Int
    /// Opens the link of a meeting the last snapshot listed.
    func join(meeting id: String) throws
    func seek(to seconds: Int) throws
    /// A PNG, or nil if there is no such app.
    func icon(app: String) -> Data?
    /// The cover of the current track, as a JPEG or PNG.
    func artwork() -> Data?
    func snapshot(for board: Board) -> Snapshot
    /// Everything the app in front goes by: its name, its identifier.
    func front() -> [String]
}

public final class Router {
    public let store: Store
    public let pairing: Pairing
    public let adminToken = Store.randomToken()
    private let machine: Machine
    /// The on/off buttons that are on. The Mac keeps this, so every pad agrees.
    private var on: Set<String> = []
    private let web: URL
    public var onPaired: ((String) -> Void)?

    public struct Secure {
        public let host: String, port: UInt16, authority: Data
        public init(host: String, port: UInt16, authority: Data) { self.host = host; self.port = port; self.authority = authority }
    }
    /// While this is on, plain HTTP gives tablets the setup page and nothing else.
    public var requireSecure = false
    /// Nil with requireSecure on means HTTPS failed to start. Tablets are then refused, not downgraded.
    public var secure: Secure?

    public init(store: Store, pairing: Pairing, machine: Machine, web: URL) {
        self.store = store; self.pairing = pairing; self.machine = machine; self.web = web
    }

    private static let files: [String: (String, String)] = [
        "/": ("pad.html", "text/html; charset=utf-8"),
        "/pad.css": ("pad.css", "text/css; charset=utf-8"),
        "/themes.css": ("themes.css", "text/css; charset=utf-8"),
        "/pad.js": ("pad.js", "application/javascript; charset=utf-8"),
        "/arrange.js": ("arrange.js", "application/javascript; charset=utf-8"),
        "/awake.js": ("awake.js", "application/javascript; charset=utf-8"),
        "/icons.js": ("icons.js", "application/javascript; charset=utf-8"),
        "/setup.css": ("setup.css", "text/css; charset=utf-8"),
        "/setup.js": ("setup.js", "application/javascript; charset=utf-8"),
        "/edit": ("edit.html", "text/html; charset=utf-8"),
        "/edit.css": ("edit.css", "text/css; charset=utf-8"),
        "/edit.js": ("edit.js", "application/javascript; charset=utf-8"),
    ]

    public func handle(_ request: Request, loopback: Bool, secure isSecure: Bool = false) -> Response {
        guard let host = request.headers["host"], Self.isLocalHost(host) else {
            return .error(403, "Open Old Hand by its .local name or its IP address.")
        }
        if let origin = request.headers["origin"], origin.lowercased() != (isSecure ? "https://" : "http://") + host.lowercased() {
            return .error(403, "Requests from other sites are refused.")
        }
        let editing = request.path.hasPrefix("/edit") || request.path.hasPrefix("/api/admin/")
        if editing && !loopback { return .error(403, "The editor only opens on the Mac itself.") }

        let reading = request.method == "GET" || request.method == "HEAD"
        if requireSecure {
            if reading, let response = setup(request.path, asPage: request.path == "/setup" || (request.path == "/" && !isSecure && !loopback)) { return response }
            if !isSecure && !loopback { return .error(403, "This Mac only talks to tablets over HTTPS.") }
        }
        if reading {
            if request.path == "/custom.css" {
                return Response(type: "text/css; charset=utf-8", body: (try? Data(contentsOf: store.customCSS)) ?? Data())
            }
            if let (name, type) = Self.files[request.path] {
                guard let data = try? Data(contentsOf: web.appendingPathComponent(name)) else { return .error(500, "Missing \(name).") }
                return Response(type: type, body: data)
            }
        }
        if request.path.hasPrefix("/api/admin/") { return admin(request) }
        if request.path == "/api/pair" { return request.method == "POST" ? pair(request) : .error(405, "Use POST.") }
        guard request.path.hasPrefix("/api/") else { return .error(404, "Nothing here.") }
        guard let token = request.headers["x-oldhand-token"], store.device(token: token) != nil else {
            return .error(401, "This device is not paired.")
        }
        return pad(request)
    }

    private func setup(_ path: String, asPage: Bool) -> Response? {
        if asPage {
            guard let secure else { return .error(500, "HTTPS did not start. Check the Old Hand menu on your Mac.") }
            guard let page = try? String(contentsOf: web.appendingPathComponent("setup.html"), encoding: .utf8) else { return .error(500, "Missing setup.html.") }
            // The host was checked when the certificate was made: letters, digits, dots and hyphens only.
            let filled = page.replacingOccurrences(of: "{{address}}", with: "https://\(secure.host):\(secure.port)/")
            return Response(type: "text/html; charset=utf-8", body: Data(filled.utf8))
        }
        switch path {
        case "/old-hand.cer":
            return secure.map { Response(type: "application/x-x509-ca-cert", body: $0.authority) }
        case "/setup.css", "/setup.js":
            guard let (name, type) = Self.files[path], let data = try? Data(contentsOf: web.appendingPathComponent(name)) else { return nil }
            return Response(type: type, body: data)
        default: return nil
        }
    }

    /// Only names that cannot be pointed at this Mac from outside. This is what stops DNS rebinding.
    static func isLocalHost(_ header: String) -> Bool {
        var host = header.lowercased()
        if host.hasPrefix("[") {
            guard let close = host.firstIndex(of: "]") else { return false }
            let inner = host[host.index(after: host.startIndex)..<close]
            return !inner.isEmpty && inner.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
        }
        if let colon = host.lastIndex(of: ":") { host = String(host[..<colon]) }
        if host == "localhost" || (host.hasSuffix(".local") && host.count > 6) { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ request: Request) -> T? {
        try? JSONDecoder().decode(type, from: request.body)
    }

    private func pair(_ request: Request) -> Response {
        struct Body: Decodable { let code: String; let name: String? }
        guard let body = decode(Body.self, request) else { return .error(400, "Send a code.") }
        guard pairing.isOpen else { return .error(403, "Pairing is closed. Choose Pair a Device in the menu on your Mac.") }
        guard pairing.redeem(body.code) else {
            return .error(403, pairing.isOpen ? "That code is not right." : "Too many tries. Start again from the menu on your Mac.")
        }
        do {
            let name = body.name ?? "Tablet"
            let token = try store.addDevice(name: name)
            onPaired?(name)
            return .json(["token": token])
        } catch { return .error(500, "Could not save this device: \(error.localizedDescription)") }
    }

    private struct State: Encodable {
        let revision: Int
        let time: Double
        /// Seconds from UTC for each clock tile. Old Safari has no time zone data of its own.
        let clocks: [String: Int]
        let on: [String]
        /// The page for the app in front. The pad learns the page, never the app.
        let front: String?
        let machine: Snapshot
    }

    private func isOn() -> [String] {
        on.filter { store.board.tile($0)?.offAction != nil }.sorted()
    }

    private func pad(_ request: Request) -> Response {
        switch (request.method, request.path) {
        case ("GET", "/api/board"):
            struct Body: Encodable { let revision: Int; let board: Board; let themes: [String]; let follows: Bool }
            return .json(Body(revision: store.revision, board: store.board.redacted(), themes: Board.themes, follows: store.board.follows))
        case ("GET", "/api/state"):
            let date = Date()
            var clocks: [String: Int] = [:]
            for tile in store.board.pages.flatMap(\.tiles) where tile.kind == .clock {
                let zone = tile.value.flatMap(TimeZone.init(identifier:)) ?? .current
                clocks[tile.id] = zone.secondsFromGMT(for: date)
            }
            return .json(State(revision: store.revision, time: date.timeIntervalSince1970 * 1000,
                               clocks: clocks, on: isOn(), front: store.board.follows ? store.board.page(for: machine.front()) : nil, machine: machine.snapshot(for: store.board)))
        case ("POST", "/api/press"):
            struct Body: Decodable { let tile: String }
            guard let body = decode(Body.self, request), let tile = store.board.tile(body.tile) else { return .error(404, "That button is gone.") }
            if tile.kind == .calendar { return attempt { try machine.perform(.openApp, value: "Calendar", app: nil) } }
            if tile.kind == .weather { return attempt { try machine.perform(.openApp, value: "Weather", app: nil) } }
            guard let action = tile.action, tile.kind == .button, action != .page else {
                return .error(404, "That button is gone.")
            }
            guard let off = tile.offAction else { return attempt { try machine.perform(action, value: tile.value, app: tile.app) } }
            let wasOn = isOn().contains(tile.id)
            return attempt {
                if wasOn { try machine.perform(off, value: tile.offValue, app: tile.offApp) } else { try machine.perform(action, value: tile.value, app: tile.app) }
                if wasOn { on.remove(tile.id) } else { on.insert(tile.id) }
            }
        case ("POST", "/api/volume"):
            struct Body: Decodable { let level: Int }
            guard let body = decode(Body.self, request), (0...100).contains(body.level) else { return .error(400, "Send a level from 0 to 100.") }
            return attempt { try machine.setVolume(body.level) }
        case ("POST", "/api/mic"):
            struct Body: Decodable { let level: Int }
            guard let body = decode(Body.self, request), (0...100).contains(body.level) else { return .error(400, "Send a level from 0 to 100.") }
            guard store.board.kinds.contains(.micLevel) else { return .error(404, "This board has no microphone slider.") }
            return attempt { try machine.setMicLevel(body.level) }
        case ("POST", "/api/join"):
            struct Body: Decodable { let meeting: String }
            guard let body = decode(Body.self, request) else { return .error(400, "Send a meeting.") }
            guard store.board.kinds.contains(.calendar) else { return .error(404, "This board has no calendar.") }
            return attempt { try machine.join(meeting: body.meeting) }
        case ("POST", "/api/meter"):
            guard store.board.kinds.contains(.micMeter) else { return .error(404, "This board has no microphone meter.") }
            var level = 0
            return attempt { level = try machine.meter() } then: { ["level": level] }
        case ("POST", "/api/seek"):
            struct Body: Decodable { let position: Int }
            guard let body = decode(Body.self, request), (0...86_400).contains(body.position) else { return .error(400, "Send a position in seconds.") }
            guard !store.board.kinds.isDisjoint(with: [.nowPlaying, .player]) else { return .error(404, "This board does not show what is playing.") }
            return attempt { try machine.seek(to: body.position) }
        case ("POST", "/api/layout"):
            // Where tiles sit, and nothing about what they do. Changing that takes the editor on the Mac.
            guard let layout = decode(Layout.self, request) else { return .error(400, "Send a layout.") }
            guard layout.revision == store.revision else { return .error(409, "The board changed on your Mac. Try that again.") }
            return attempt { try store.save(store.board.arranged(layout)) } then: { ["revision": store.revision] }
        case ("POST", "/api/player"):
            struct Body: Decodable { let command: ActionKind }
            guard let body = decode(Body.self, request), [.playPause, .next, .previous].contains(body.command) else { return .error(400, "Send playPause, next or previous.") }
            guard !store.board.kinds.isDisjoint(with: [.nowPlaying, .player]) else { return .error(404, "This board has no player.") }
            return attempt { try machine.perform(body.command, value: nil, app: nil) }
        case ("POST", "/api/art"):
            guard store.board.kinds.contains(.player), let art = machine.artwork() else { return .error(404, "There is no cover.") }
            return .json(["image": Self.dataURI(art)])
        case ("POST", "/api/icon"):
            // By tile, not by app, so a pad cannot ask what is installed on this Mac.
            struct Body: Decodable { let tile: String }
            guard let body = decode(Body.self, request), let tile = store.board.tile(body.tile) else { return .error(404, "That tile is gone.") }
            if tile.icon == "image", let image = tile.image { return picture(image) }
            guard tile.icon == "app", let app = tile.iconApp else { return .error(404, "That tile has no app icon.") }
            return icon(app)
        default:
            return .error(404, "Nothing here.")
        }
    }

    /// Sent as a data URI, because an img tag cannot carry the pairing token.
    private func icon(_ app: String) -> Response {
        guard let png = machine.icon(app: app) else { return .error(404, "There is no app called \(app) on this Mac.") }
        return .json(["image": Self.dataURI(png)])
    }

    private func picture(_ id: String) -> Response {
        guard let png = store.image(id) else { return .error(404, "That picture is missing.") }
        return .json(["image": Self.dataURI(png)])
    }

    private static func dataURI(_ image: Data) -> String {
        "data:image/\(image.starts(with: [0xFF, 0xD8]) ? "jpeg" : "png");base64," + image.base64EncodedString()
    }

    private func attempt(_ work: () throws -> Void) -> Response { attempt(work) { ["ok": true] } }

    private func attempt<T: Encodable>(_ work: () throws -> Void, then reply: () -> T) -> Response {
        do { try work(); return .json(reply()) } catch let error as BoardError { return .error(422, error.description) }
        catch { return .error(500, error.localizedDescription) }
    }

    private struct DeviceInfo: Encodable { let id: String; let name: String; let pairedAt: Double }
    private struct AdminBody: Encodable {
        let board: Board, devices: [DeviceInfo], themes: [String], revision: Int
    }

    private func admin(_ request: Request) -> Response {
        guard request.headers["x-oldhand-admin"] == adminToken else {
            return .error(401, "This editor link has expired. Open the editor from the Old Hand menu.")
        }
        switch (request.method, request.path) {
        case ("GET", "/api/admin/board"):
            let devices = store.devices.map { DeviceInfo(id: $0.id, name: $0.name, pairedAt: $0.pairedAt.timeIntervalSince1970 * 1000) }
            return .json(AdminBody(board: store.board, devices: devices, themes: Board.themes, revision: store.revision))
        case ("PUT", "/api/admin/board"):
            guard let board = decode(Board.self, request) else { return .error(400, "That is not a board.") }
            // A tablet can rearrange tiles while the editor is open. Do not let an old copy undo that.
            if let seen = request.headers["x-oldhand-revision"], seen != String(store.revision) {
                return .error(409, "The board was rearranged on a tablet. Reload this page to get the new layout, then make your change again.")
            }
            return attempt { try store.save(board) } then: { ["revision": store.revision] }
        case ("POST", "/api/admin/icon"):
            struct Body: Decodable { let app: String?, image: String? }
            guard let body = decode(Body.self, request) else { return .error(400, "Send an app name.") }
            if let image = body.image { return picture(image) }
            return icon(body.app ?? "")
        case ("POST", "/api/admin/image"):
            struct Body: Decodable { let png: Data }
            guard let body = decode(Body.self, request) else { return .error(400, "Send a picture.") }
            var id = ""
            return attempt { id = try store.saveImage(body.png) } then: { ["image": id] }
        case ("POST", "/api/admin/forget"):
            struct Body: Decodable { let id: String }
            guard let body = decode(Body.self, request) else { return .error(400, "Send a device id.") }
            return attempt { try store.forget(body.id) }
        default:
            return .error(404, "Nothing here.")
        }
    }
}
