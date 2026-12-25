import Foundation
import Security
import Testing
@testable import OldHandCore

final class FakeMachine: Machine {
    var performed: [(ActionKind, String?)] = []
    var volume = 0
    var apps: [String?] = [], sought: [Int] = []
    func perform(_ action: ActionKind, value: String?, app: String?) throws { if fails { throw BoardError("no") }; performed.append((action, value)); apps.append(app) }
    func seek(to seconds: Int) throws { sought.append(seconds) }
    func icon(app: String) -> Data? { app == "Safari" ? Data("png".utf8) : nil }
    func artwork() -> Data? { Data([0xFF, 0xD8, 1]) }
    var mic = 0, fails = false
    func meter() throws -> Int { 42 }
    var joined: [String] = [], inFront: [String] = []
    func front() -> [String] { inFront }
    func join(meeting id: String) throws { joined.append(id) }
    func setMicLevel(_ percent: Int) throws { mic = percent }
    func setVolume(_ percent: Int) throws { volume = percent }
    func snapshot(for board: Board) -> Snapshot { Snapshot() }
}

struct Rig {
    let machine = FakeMachine(), pairing = Pairing()
    let store: Store, router: Router
    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oldhand-" + UUID().uuidString)
        store = try Store(directory: folder)
        router = Router(store: store, pairing: pairing, machine: machine, web: WebFiles.directory)
    }
    func send(_ method: String, _ path: String, _ body: String = "", headers: [String: String] = [:], loopback: Bool = false) -> Response {
        router.handle(Request(method: method, path: path, headers: ["host": "mac.local:7420"].merging(headers) { $1 }, body: Data(body.utf8)), loopback: loopback)
    }
    func paired() throws -> [String: String] { ["x-oldhand-token": try store.addDevice(name: "Test")] }
}

@Suite struct PairingTests {
    @Test func closedUntilOpenedAndSingleUse() {
        let pairing = Pairing()
        #expect(!pairing.redeem("000000"))
        let code = pairing.open()
        #expect(code.count == 6)
        #expect(pairing.redeem(code))
        #expect(!pairing.redeem(code))
    }
    @Test func expires() {
        var clock = Date()
        let pairing = Pairing(now: { clock })
        let code = pairing.open()
        clock += Pairing.lifetime + 1
        #expect(!pairing.redeem(code))
    }
    @Test func fiveWrongGuessesCloseIt() {
        let pairing = Pairing()
        let code = pairing.open()
        for _ in 0..<5 { #expect(!pairing.redeem("nope")) }
        #expect(!pairing.redeem(code))
    }
}

@Suite struct ThemeTests {
    @Test func everyThemeHasItsStyles() throws {
        let rig = try Rig(), reply = rig.send("GET", "/themes.css")
        let css = String(decoding: reply.body, as: UTF8.self)
        #expect(reply.status == 200)
        for theme in Board.themes {
            for part in [" {", " .tile {", " .tile.on", " .fill {", " .row span", " .bar span", " .row i", " .bar i"] {
                #expect(css.contains(".\(theme)\(part)"), "\(theme) is missing \(part)")
            }
        }
    }
}

@Suite struct WidgetTests {
    @Test func readsAirPodsAndSkipsWhatIsNotConnected() {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"Sam’s AirPods Pro":{"device_batteryLevelLeft":"81%","device_batteryLevelRight":"79%","device_batteryLevelCase":"40%"}},{"Magic Mouse":{"device_batteryLevelMain":"55%"}},{"Speaker":{}}],"device_not_connected":[{"Old":{"device_batteryLevelMain":"9%"}}]}]}"#
        #expect(Battery.bluetooth(Data(json.utf8)) == [Battery(name: "AirPods left", level: 81), Battery(name: "AirPods right", level: 79),
                                                      Battery(name: "AirPods case", level: 40), Battery(name: "Magic Mouse", level: 55)])
        #expect(Battery.bluetooth(Data("nonsense".utf8)).isEmpty)
    }
    @Test func microphoneLevelNeedsItsSlider() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/mic", #"{"level":40}"#, headers: headers).status == 404)
        var board = rig.store.board
        board.pages[0].tiles[0] = Tile("m", 0, 0, 1, 2, .micLevel)
        board.pages[0].tiles.append(Tile("f", 1, 0, 1, 1, label: "Focus", icon: "moon", action: .focus))
        try rig.store.save(board)
        #expect(rig.send("POST", "/api/mic", #"{"level":40}"#).status == 401)
        #expect(rig.send("POST", "/api/mic", #"{"level":101}"#, headers: headers).status == 400)
        #expect(rig.send("POST", "/api/mic", #"{"level":40}"#, headers: headers).status == 200 && rig.machine.mic == 40)
        #expect(rig.send("POST", "/api/press", #"{"tile":"f"}"#, headers: headers).status == 200)
        #expect(rig.machine.performed.last?.0 == .focus)
    }
    @Test func playerOnlyPlaysAndSkips() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/art", headers: headers).status == 404)
        var board = rig.store.board
        for p in board.pages.indices { board.pages[p].tiles.removeAll { $0.kind == .nowPlaying } }
        try rig.store.save(board)
        #expect(rig.send("POST", "/api/player", #"{"command":"next"}"#, headers: headers).status == 404)
        board.pages[0].tiles = [Tile("p", 0, 0, 3, 2, .player)]
        board.pages[1].tiles.removeAll { $0.id == "home2" }
        try rig.store.save(board)
        #expect(rig.send("POST", "/api/player", #"{"command":"next"}"#).status == 401)
        #expect(rig.send("POST", "/api/player", #"{"command":"next"}"#, headers: headers).status == 200)
        #expect(rig.send("POST", "/api/player", #"{"command":"sleep"}"#, headers: headers).status == 400)
        #expect(rig.machine.performed.map(\.0) == [.next])
        #expect(String(decoding: rig.send("POST", "/api/art", headers: headers).body, as: UTF8.self).contains("image\\/jpeg") || String(decoding: rig.send("POST", "/api/art", headers: headers).body, as: UTF8.self).contains("image/jpeg"))
    }
    @Test func onOffButtonsTakeTurns() throws {
        let rig = try Rig(), headers = try rig.paired()
        var board = rig.store.board, tile = Tile("o", 0, 0, 1, 1, label: "Lamp", action: .shortcut, value: "Lamp on")
        tile.offAction = .shortcut
        board.pages[0].tiles = [tile]
        #expect(throws: BoardError.self) { try board.validate() }
        tile.offValue = "Lamp off"
        board.pages[0].tiles = [tile]
        try rig.store.save(board)
        #expect(rig.store.board.redacted().pages[0].tiles[0].offValue == nil)
        func press() -> Int { rig.send("POST", "/api/press", #"{"tile":"o"}"#, headers: headers).status }
        func lit() -> Bool { String(decoding: rig.send("GET", "/api/state", headers: headers).body, as: UTF8.self).contains(#""on":["o"]"#) }
        #expect(!lit() && press() == 200 && lit())
        rig.machine.fails = true
        #expect(press() != 200 && lit())
        rig.machine.fails = false
        #expect(press() == 200 && !lit())
        #expect(rig.machine.performed.map(\.1) == ["Lamp on", "Lamp off"])
        tile.offAction = .page; tile.offValue = board.pages[0].id
        board.pages[0].tiles = [tile]
        #expect(throws: BoardError.self) { try board.validate() }
    }
    @Test func meterNeedsItsTile() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/meter", headers: headers).status == 404)
        var board = rig.store.board
        board.pages[0].tiles = [Tile("m", 0, 0, 1, 1, .micMeter)]
        try rig.store.save(board)
        #expect(rig.send("POST", "/api/meter").status == 401)
        #expect(String(decoding: rig.send("POST", "/api/meter", headers: headers).body, as: UTF8.self).contains("42"))
    }
    @Test func tabletsMayPickATheme() throws {
        let rig = try Rig(), headers = try rig.paired()
        func body(_ theme: String) throws -> String {
            let pages = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rig.store.board.pages))
            return String(decoding: try JSONSerialization.data(withJSONObject: ["revision": rig.store.revision, "theme": theme, "pages": pages] as [String: Any]), as: UTF8.self)
        }
        #expect(rig.send("POST", "/api/layout", try body("walnut"), headers: headers).status == 200 && rig.store.board.theme == "walnut")
        #expect(rig.send("POST", "/api/layout", try body("../x"), headers: headers).status == 422 && rig.store.board.theme == "walnut")
    }
    @Test func pagesFollowTheAppInFront() throws {
        let rig = try Rig(), headers = try rig.paired()
        func state() -> String { String(decoding: rig.send("GET", "/api/state", headers: headers).body, as: UTF8.self) }
        rig.machine.inFront = ["org.mozilla.firefox", "Firefox"]
        #expect(!state().contains("\"front\""))
        var board = rig.store.board
        board.pages = [Page(id: "a", name: "A", cols: 2, rows: 1, tiles: [Tile("t", 0, 0, 1, 1, .clock)]), Page(id: "b", name: "B", cols: 2, rows: 1, tiles: [])]
        board.pages[1].apps = "Safari,  firefox "
        try rig.store.save(board)
        #expect(state().contains(#""front":"b""#) && !state().lowercased().contains("firefox"))
        #expect(!String(decoding: rig.send("GET", "/api/board", headers: headers).body, as: UTF8.self).lowercased().contains("firefox"))
        rig.machine.inFront = ["com.apple.finder", "Finder"]
        #expect(!state().contains("\"front\""))
        // Rearranging on a tablet leaves the list alone.
        let layout = "{\"revision\":\(rig.store.revision),\"pages\":[{\"id\":\"a\",\"tiles\":[]},{\"id\":\"b\",\"tiles\":[{\"id\":\"t\",\"x\":1,\"y\":0,\"w\":1,\"h\":1}]}]}"
        #expect(rig.send("POST", "/api/layout", layout, headers: headers).status == 200)
        #expect(rig.store.board.pages[1].apps == "Safari,  firefox " && rig.store.board.pages[1].tiles.count == 1)
    }
    @Test func calendarOpensAndJoins() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/join", #"{"meeting":"a"}"#, headers: headers).status == 404)
        var board = rig.store.board
        board.pages[0].tiles = [Tile("c", 0, 0, 2, 1, .calendar, value: "Secret project")]
        try rig.store.save(board)
        #expect(rig.store.board.redacted().pages[0].tiles[0].value == nil)
        #expect(rig.send("POST", "/api/join", #"{"meeting":"a"}"#).status == 401 && rig.machine.joined.isEmpty)
        #expect(rig.send("POST", "/api/join", #"{"meeting":"a"}"#, headers: headers).status == 200 && rig.machine.joined == ["a"])
        #expect(rig.send("POST", "/api/press", #"{"tile":"c"}"#, headers: headers).status == 200 && rig.machine.performed.map(\.1) == ["Calendar"])
    }
    @Test func onlyMeetingServicesCount() {
        func link(_ text: String) -> String? { CalendarEvent(title: "", calendar: "", start: Date(), end: Date(), texts: ["Room 4", text]).link?.absoluteString }
        #expect(link("Join with Google Meet: https://meet.google.com/abc-defg-hij\nor call") == "https://meet.google.com/abc-defg-hij")
        #expect(link("<a href=\"https://acme.zoom.us/j/99?pwd=x\">Zoom</a>") == "https://acme.zoom.us/j/99?pwd=x")
        #expect(link("Agenda https://example.com/a then https://teams.microsoft.com/l/meetup-join/1") == "https://teams.microsoft.com/l/meetup-join/1")
        for bad in ["http://zoom.us/j/1", "https://zoom.us.evil.com/j/1", "https://evilzoom.us/j/1", "https://zoom.us@evil.com/j/1", "https://evil.com/?u=https://zoom.us/j/1", "file:///zoom.us/j/1", "https://zoom.us"] {
            #expect(link(bad) == nil, "\(bad)")
        }
    }
    @Test func upcomingLeavesOutTheNoise() {
        let now = Date()
        func event(_ title: String, _ from: Double, _ minutes: Double, _ calendar: String = "Work", allDay: Bool = false, declined: Bool = false, link: String = "") -> CalendarEvent {
            CalendarEvent(title: title, calendar: calendar, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval((from + minutes) * 60), allDay: allDay, declined: declined, texts: [link])
        }
        let events = [event("Later", 60, 30), event("Over", -60, 30), event("Running", -10, 30), event("Holiday", 0, 600, allDay: true), event("No", 5, 30, declined: true),
                      event("Away", -60, 3000), event("Twice", 20, 30, "Home"), event("Twice", 20, 30, link: "https://zoom.us/j/1")]
        let all = CalendarEvent.upcoming(events, calendars: nil, now: now)
        #expect(all.map(\.title) == ["Running", "Twice", "Later"] && all[1].joins && !all[0].joins)
        #expect(CalendarEvent.upcoming(events, calendars: " home , other", now: now).map(\.title) == ["Twice"])
    }
    @Test func weatherOpensItsApp() throws {
        let rig = try Rig(), headers = try rig.paired()
        var board = rig.store.board
        board.pages[0].tiles = [Tile("w", 0, 0, 1, 1, .weather, value: "41.88,-87.63"), Tile("n", 1, 0, 3, 1, .nowPlaying)]
        try rig.store.save(board)
        #expect(rig.send("POST", "/api/press", #"{"tile":"w"}"#, headers: headers).status == 200)
        #expect(rig.send("POST", "/api/player", #"{"command":"next"}"#, headers: headers).status == 200)
        #expect(rig.machine.performed.map(\.0) == [.openApp, .next])
    }
    @Test func ownPictures() throws {
        let rig = try Rig(), headers = try rig.paired(), admin = ["x-oldhand-admin": rig.router.adminToken]
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
        func upload(_ data: Data) -> Response { rig.send("POST", "/api/admin/image", "{\"png\":\"\(data.base64EncodedString())\"}", headers: admin, loopback: true) }
        #expect(rig.send("POST", "/api/admin/image", "{}", headers: headers).status == 403)
        #expect(upload(Data("<svg onload=x>".utf8)).status == 422)
        #expect(upload(png + Data(count: 700_000)).status == 422)
        #expect(upload(png).status == 200)
        let id = try rig.store.saveImage(png)
        #expect(rig.store.image(id) == png && rig.store.image("../board") == nil)
        var board = rig.store.board
        board.pages[0].tiles[3].icon = "image"
        #expect(throws: BoardError.self) { try board.validate() }
        board.pages[0].tiles[3].image = "../../../../etc/passwd"
        #expect(throws: BoardError.self) { try board.validate() }
        board.pages[0].tiles[3].image = id
        try rig.store.save(board)
        #expect(rig.store.board.redacted().pages[0].tiles[3].image == nil)
        #expect(rig.send("POST", "/api/icon", "{\"tile\":\"\(board.pages[0].tiles[3].id)\"}", headers: headers).status == 200)
    }
}

@Suite struct RouterTests {
    @Test func tabletsRearrangeButNeverRewire() throws {
        let rig = try Rig(), headers = try rig.paired(), before = rig.store.board
        func body(_ revision: Int, _ change: (inout [[String: Any]]) -> Void) throws -> String {
            var pages: [[String: Any]] = before.pages.map { p in ["id": p.id, "tiles": p.tiles.map { ["id": $0.id, "x": $0.x, "y": $0.y, "w": $0.w, "h": $0.h] as [String: Any] }] }
            change(&pages)
            return String(decoding: try JSONSerialization.data(withJSONObject: ["revision": revision, "pages": pages]), as: UTF8.self)
        }
        func edit(_ pages: inout [[String: Any]], _ id: String, _ change: (inout [String: Any]) -> Void) {
            var tiles = pages[0]["tiles"] as! [[String: Any]]
            change(&tiles[tiles.firstIndex { $0["id"] as? String == id }!]); pages[0]["tiles"] = tiles
        }
        let start = rig.store.revision
        let swap = try body(start) { p in
            edit(&p, "dark") { $0["x"] = 5; $0["action"] = "openURL"; $0["value"] = "https://example.com" }
            edit(&p, "lock") { $0["x"] = 4 }
        }
        #expect(rig.send("POST", "/api/layout", swap).status == 401)
        #expect(rig.send("POST", "/api/layout", swap, headers: headers).status == 200)
        #expect(rig.store.board.tile("dark")?.x == 5 && rig.store.board.tile("lock")?.x == 4)
        #expect(rig.store.board.tile("dark")?.action == .darkMode && rig.store.board.tile("dark")?.value == nil)
        #expect(rig.send("POST", "/api/layout", swap, headers: headers).status == 409)
        let now = rig.store.revision
        #expect(rig.send("POST", "/api/layout", try body(now) { edit(&$0, "dark") { $0["x"] = 5 } }, headers: headers).status == 422)
        #expect(rig.send("POST", "/api/layout", try body(now) { edit(&$0, "dark") { $0["x"] = 99 } }, headers: headers).status == 422)
        #expect(rig.send("POST", "/api/layout", try body(now) { edit(&$0, "dark") { $0["id"] = "lock" } }, headers: headers).status == 422)
        #expect(rig.send("POST", "/api/layout", try body(now) { $0.removeLast() }, headers: headers).status == 422)
        #expect(rig.store.revision == now)
        #expect(throws: BoardError.self) { try rig.store.board.arranged(JSONDecoder().decode(Layout.self, from: Data(#"{"revision":1,"pages":[{"id":"home","rows":13,"tiles":[]}]}"#.utf8))) }
        // An editor that loaded before the tablet's change must not undo it.
        let board = String(decoding: try JSONEncoder().encode(before), as: UTF8.self)
        let admin = ["x-oldhand-admin": rig.router.adminToken, "x-oldhand-revision": String(start)]
        #expect(rig.send("PUT", "/api/admin/board", board, headers: admin, loopback: true).status == 409)
        #expect(rig.store.board.tile("dark")?.x == 5)
    }
    @Test func pairThenPress() throws {
        let rig = try Rig()
        #expect(rig.send("POST", "/api/pair", #"{"code":"123456"}"#).status == 403)
        let code = rig.pairing.open()
        let reply = rig.send("POST", "/api/pair", #"{"code":"\#(code)","name":"iPad"}"#)
        #expect(reply.status == 200)
        let token = try #require(try JSONDecoder().decode([String: String].self, from: reply.body)["token"])
        #expect(rig.send("POST", "/api/press", #"{"tile":"safari"}"#, headers: ["x-oldhand-token": token]).status == 200)
        #expect(rig.machine.performed.first?.0 == .openApp)
        #expect(rig.machine.performed.first?.1 == "Safari")
        let onDisk = try String(contentsOf: rig.store.directory.appendingPathComponent("devices.json"), encoding: .utf8)
        #expect(!onDisk.contains(token))
    }
    @Test func strangersGetNothing() throws {
        let rig = try Rig()
        for (method, path) in [("GET", "/api/board"), ("GET", "/api/state"), ("POST", "/api/press"), ("POST", "/api/volume")] {
            #expect(rig.send(method, path).status == 401)
        }
        let headers = try rig.paired()
        #expect(rig.send("GET", "/api/board", headers: headers).status == 200)
        try rig.store.forget(nil)
        #expect(rig.send("GET", "/api/board", headers: headers).status == 401)
    }
    @Test func padCannotInventActions() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/press", #"{"tile":"nope","action":"typeText","value":"x"}"#, headers: headers).status == 404)
        #expect(rig.send("POST", "/api/press", #"{"tile":"clock"}"#, headers: headers).status == 404)
        #expect(rig.send("POST", "/api/volume", #"{"level":101}"#, headers: headers).status == 400)
        #expect(rig.machine.performed.isEmpty)
    }
    @Test func foreignHostsAndOriginsRefused() throws {
        let rig = try Rig()
        for host in ["evil.example", "evil.local.example", "1.2.3.4.example", ".local", "300.1.1.1", ""] {
            #expect(rig.send("GET", "/", headers: ["host": host]).status == 403, "\(host)")
        }
        for host in ["mac.local:7420", "192.168.0.4:7420", "localhost:7420", "[fe80::1]:7420"] {
            #expect(rig.send("GET", "/", headers: ["host": host]).status == 200, "\(host)")
        }
        #expect(rig.send("GET", "/", headers: ["origin": "https://evil.example"]).status == 403)
        #expect(rig.send("GET", "/", headers: ["origin": "http://mac.local:7420"]).status == 200)
    }
    @Test func editorIsLoopbackAndTokenOnly() throws {
        let rig = try Rig()
        let admin = ["x-oldhand-admin": rig.router.adminToken]
        #expect(rig.send("GET", "/edit").status == 403)
        #expect(rig.send("GET", "/api/admin/board", headers: admin).status == 403)
        #expect(rig.send("GET", "/api/admin/board", loopback: true).status == 401)
        #expect(rig.send("GET", "/api/admin/board", headers: admin, loopback: true).status == 200)
        #expect(rig.send("PUT", "/api/admin/board", #"{"theme":"bench","pages":[]}"#, headers: admin, loopback: true).status == 422)
        #expect(rig.store.board == .starter)
    }
    @Test func seeksOnlyWhereTheBoardShowsATrack() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/seek", #"{"position":30}"#).status == 401)
        #expect(rig.send("POST", "/api/seek", #"{"position":30}"#, headers: headers).status == 200)
        for bad in ["-1", "86401", "\"5\"", "1e99"] { #expect(rig.send("POST", "/api/seek", "{\"position\":\(bad)}", headers: headers).status == 400) }
        try rig.store.save(Board(theme: "bench", pages: [Page(id: "p", name: "P", cols: 1, rows: 1, tiles: [])]))
        #expect(rig.send("POST", "/api/seek", #"{"position":30}"#, headers: headers).status == 404)
        #expect(rig.machine.sought == [30])
    }
    @Test func iconsOnlyForTilesThatShowOne() throws {
        let rig = try Rig(), headers = try rig.paired()
        #expect(rig.send("POST", "/api/icon", #"{"tile":"safari"}"#).status == 401)
        let reply = rig.send("POST", "/api/icon", #"{"tile":"safari"}"#, headers: headers)
        #expect(try JSONDecoder().decode([String: String].self, from: reply.body)["image"] == "data:image/png;base64,cG5n")
        #expect(rig.send("POST", "/api/icon", #"{"tile":"lock"}"#, headers: headers).status == 404)
        #expect(rig.send("POST", "/api/icon", #"{"app":"Safari"}"#, headers: headers).status == 404, "a pad cannot probe for apps")
        #expect(rig.send("POST", "/api/admin/icon", #"{"app":"Safari"}"#, headers: headers, loopback: true).status == 401)
    }
    @Test func shortcutsCarryTheirApp() throws {
        let rig = try Rig(), headers = try rig.paired()
        var board = Board.starter
        board.pages[0].tiles = [Tile("m", 0, 0, 1, 1, label: "Mic", action: .keys, value: "cmd+shift+a", app: "us.zoom.xos")]
        try rig.store.save(board)
        #expect(rig.send("POST", "/api/press", #"{"tile":"m"}"#, headers: headers).status == 200)
        #expect(rig.machine.apps == ["us.zoom.xos"])
        #expect(!String(decoding: rig.send("GET", "/api/board", headers: headers).body, as: UTF8.self).contains("zoom"))
        let old = #"{"id":"a","x":0,"y":0,"w":1,"h":1,"kind":"button","action":"keys","value":"f5"}"#
        #expect(try JSONDecoder().decode(Tile.self, from: Data(old.utf8)).app == nil, "boards saved before this still open")
    }
    @Test func padNeverSeesWhatAButtonDoes() throws {
        let rig = try Rig()
        var board = Board.starter
        board.pages[0].tiles = [Tile("s", 0, 0, 1, 1, label: "Sign-off", action: .typeText, value: "a private phrase")]
        try rig.store.save(board)
        let body = String(decoding: rig.send("GET", "/api/board", headers: try rig.paired()).body, as: UTF8.self)
        #expect(body.contains("Sign-off"))
        #expect(!body.contains("a private phrase"))
    }
}

@Suite struct BoardTests {
    @Test func starterIsValid() throws { try Board.starter.validate() }
    @Test func rejectsBadTiles() {
        let bad: [[Tile]] = [
            [Tile("a", 5, 0, 2, 1, .clock)],
            [Tile("a", 0, 0, 2, 2, .clock), Tile("b", 1, 1, 1, 1, .clock)],
            [Tile("a", 0, 0, 1, 1, .clock), Tile("a", 1, 0, 1, 1, .clock)],
            [Tile("a", Int.max, 0, 1, 1, .clock)],
            [Tile("a", 0, 0, 1, 1)],
            [Tile("a", 0, 0, 1, 1, action: .openApp)],
            [Tile("a", 0, 0, 1, 1, action: .openURL, value: "file:///etc/passwd")],
            [Tile("a", 0, 0, 1, 1, action: .openURL, value: "JavaScript:alert(1)")],
            [Tile("a", 0, 0, 1, 1, action: .keys, value: "cmd+")],
            [Tile("a", 0, 0, 1, 1, action: .page, value: "nowhere")],
            [Tile("a", 0, 0, 1, 1, .clock, value: "Mars/Base")],
            [Tile("a", 0, 0, 1, 1, .weather, value: "91,0")],
            [Tile("a", 0, 0, 1, 1, .timer, value: "0")],
        ]
        for tiles in bad {
            let board = Board(theme: "bench", pages: [Page(id: "p", name: "P", cols: 6, rows: 4, tiles: tiles)])
            #expect(throws: BoardError.self, "\(tiles)") { try board.validate() }
        }
    }
    @Test func shortcuts() throws {
        let combo = try KeyCombo("Cmd + Shift+4")
        #expect(combo.keyCode == 21)
        #expect(combo.modifiers == [.command, .shift])
        for bad in ["", "cmd", "cmd+a+b", "hyper+a"] { #expect(throws: BoardError.self) { try KeyCombo(bad) } }
    }
    @Test func brokenFileIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oldhand-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{ my notes".utf8).write(to: folder.appendingPathComponent("board.json"))
        let store = try Store(directory: folder)
        #expect(store.board == .starter)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("broken") })
    }
}

@Suite struct HTTPTests {
    func status(_ text: String) -> Int? {
        if case let .invalid(status) = HTTPParser.parse(Data(text.utf8)) { return status }
        return nil
    }
    @Test func parsesAcrossPieces() throws {
        let raw = Data("POST /api/press?x=1 HTTP/1.1\r\nHost: a.local\r\nContent-Length: 4\r\n\r\nabcdNEXT".utf8)
        for cut in 0..<(raw.count - 4) {
            guard case .incomplete = HTTPParser.parse(raw.prefix(cut)) else { Issue.record("cut \(cut)"); return }
        }
        guard case let .complete(request, used) = HTTPParser.parse(raw) else { Issue.record("not complete"); return }
        #expect(request.path == "/api/press")
        #expect(request.body == Data("abcd".utf8))
        #expect(used == raw.count - 4)
    }
    @Test func refusesTricks() {
        #expect(status("GET / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") == 501)
        #expect(status("GET / HTTP/1.1\r\nContent-Length: -1\r\n\r\n") == 400)
        #expect(status("GET / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n") == 400)
        #expect(status("GET / HTTP/1.1\r\nContent-Length: 99999999999999999999\r\n\r\n") == 413)
        #expect(status("GET http://x/ HTTP/1.1\r\n\r\n") == 400)
        #expect(status(String(repeating: "a", count: 17000)) == 431)
    }
}

@Suite struct HTTPSTests {
    func evaluate(_ certificate: SecCertificate, anchor: Data, host: String) throws -> Bool {
        var trust: SecTrust?
        SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, host as CFString), &trust)
        let made = try #require(trust), root = try #require(SecCertificateCreateWithData(nil, anchor as CFData))
        SecTrustSetAnchorCertificates(made, [root] as CFArray)
        SecTrustSetAnchorCertificatesOnly(made, true)
        return SecTrustEvaluateWithError(made, nil)
    }

    @Test func appleAcceptsTheCertificateForThisMacOnly() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oldhand-" + UUID().uuidString)
        let certificates = CertificateStore(directory: folder)
        #expect(!certificates.isEnabled)
        #expect(try certificates.prepare(host: "Test-Mac.local"))
        #expect(try !certificates.prepare(host: "test-mac.local"), "kept while still good")

        let names = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("tls").path)
        #expect(Set(names) == ["identity.p12", "authority.der", "host"], "the authority's private key must be gone")

        var certificate: SecCertificate?
        SecIdentityCopyCertificate(try certificates.identity(), &certificate)
        let leaf = try #require(certificate), first = try #require(certificates.authority)
        let root = try #require(SecCertificateCreateWithData(nil, first as CFData))
        #expect(SecCertificateCopySubjectSummary(root) as String? == "Old Hand on test-mac.local")
        #expect(SecCertificateCopySubjectSummary(leaf) as String? == "test-mac.local")
        #expect(try evaluate(leaf, anchor: first, host: "test-mac.local"))
        #expect(try !evaluate(leaf, anchor: first, host: "example.com"))

        #expect(try certificates.prepare(host: "renamed.local"), "a renamed Mac needs a new one")
        #expect(certificates.authority != first)
        #expect(throws: BoardError.self) { try certificates.prepare(host: "a.local,DNS:example.com") }
    }

    @Test func plainHTTPOnlyOffersSetup() throws {
        let rig = try Rig(), headers = try rig.paired()
        rig.router.requireSecure = true
        #expect(rig.send("GET", "/").status == 500, "refused, not downgraded, when HTTPS failed to start")
        #expect(rig.send("GET", "/api/board", headers: headers).status == 403)
        rig.router.secure = .init(host: "mac.local", port: 7443, authority: Data("cert".utf8))
        let page = String(decoding: rig.send("GET", "/").body, as: UTF8.self)
        #expect(page.contains("https://mac.local:7443/"))
        #expect(!page.contains("{{"))
        #expect(rig.send("GET", "/old-hand.cer").body == Data("cert".utf8))
        #expect(rig.send("GET", "/setup.css").status == 200)
        for path in ["/pad.js", "/api/board", "/api/state"] { #expect(rig.send("GET", path, headers: headers).status == 403) }
        rig.machine.performed = []
        let code = rig.pairing.open()
        #expect(rig.send("POST", "/api/pair", #"{"code":"\#(code)"}"#).status == 403)
        #expect(rig.pairing.isOpen)
        #expect(rig.send("POST", "/api/press", #"{"tile":"safari"}"#, headers: headers).status == 403)
        #expect(rig.machine.performed.isEmpty)

        let secure = Request(method: "GET", path: "/api/board", headers: headers.merging(["host": "mac.local:7443", "origin": "https://mac.local:7443"]) { $1 })
        #expect(rig.router.handle(secure, loopback: false, secure: true).status == 200)
        #expect(rig.router.handle(secure, loopback: false, secure: false).status == 403)
    }
}

@Suite struct ActionTests {
    private func board(_ action: ActionKind, _ value: String?) -> Board {
        Board(theme: "bench", pages: [Page(id: "p", name: "P", cols: 1, rows: 1, tiles: [Tile("t", 0, 0, 1, 1, action: action, value: value)])])
    }

    @Test func valuesAreChecked() throws {
        for (action, good, bad) in [(ActionKind.setVolume, "30", ["", "101", "-1", "loud"]), (.openFolder, "~/Downloads", ["", "Downloads", "file:///etc"]), (.quitApp, "Notes", [""])] {
            try board(action, good).validate()
            for value in bad { #expect(throws: BoardError.self, "\(action) \(value)") { try board(action, value).validate() } }
        }
        try board(.soundOutput, nil).validate()
        for (value, fine) in [("Chicago, IL", true), ("60614", true), ("41.88,-87.63", true), ("91,0", false), ("", false), (" ", false)] {
            let weather = Board(theme: "bench", pages: [Page(id: "p", name: "P", cols: 1, rows: 1, tiles: [Tile("w", 0, 0, 1, 1, .weather, value: value)])])
            if fine { try weather.validate() } else { #expect(throws: BoardError.self, "\(value)") { try weather.validate() } }
        }
        try board(.sleep, nil).validate()
        var logo = board(.openURL, "https://example.com")
        logo.pages[0].tiles[0].app = "Safari"; logo.pages[0].tiles[0].iconSize = "full"
        try logo.validate()
        #expect(logo.pages[0].tiles[0].iconApp == "Safari")
        #expect(logo.redacted().pages[0].tiles[0].iconSize == "full" && logo.redacted().pages[0].tiles[0].app == nil)
        logo.pages[0].tiles[0].iconSize = "huge"
        #expect(throws: BoardError.self) { try logo.validate() }
    }

    @Test func theEditorOffersEveryActionAndItsPresetsParse() throws {
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/OldHandCore/Web").standardized
        let script = try String(contentsOf: web.appendingPathComponent("edit.js"), encoding: .utf8)
        for action in ActionKind.allCases { #expect(script.contains("\(action.rawValue): '"), "\(action)") }
        let combos = script.matches(of: #/'((?:(?:cmd|ctrl|opt|shift)\+)+[^' ]+)'/#).map { String($0.1) }
        #expect(combos.count > 30)
        for combo in combos { _ = try KeyCombo(combo) }
    }

    /// The film is a data URI, so the page's own policy has to let it play.
    @Test func thePadMayPlayItsStayAwakeFilm() throws {
        let head = String(decoding: Response(type: "text/html", body: Data()).serialized(keepAlive: false), as: UTF8.self)
        #expect(head.contains("media-src data:;"))
    }
}
