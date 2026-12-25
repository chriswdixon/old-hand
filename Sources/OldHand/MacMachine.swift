import AppKit
import CoreLocation
import IOKit.pwr_mgt
import OldHandCore

/// Does the real work. Called on the server queue. Anything slow is handed to a child process
/// or the sampling queue, so a pad never waits on it.
final class MacMachine: Machine {
    private let sampling = DispatchQueue(label: "oldhand.sampling")
    private let keyboard = DispatchQueue(label: "oldhand.keyboard")
    private let lock = NSLock()
    private var cached = Snapshot()
    private var lastSample = Date.distantPast
    private var sampleRunning = false
    private var weatherFetched: [String: Date] = [:]
    private var places: [String: Place] = [:]
    private let stats = Stats()
    /// The cover of the current track, and where it came from. Guarded by the lock.
    private var art: (url: String, data: Data?)?
    private let agenda = Agenda()
    /// Where each listed meeting is held. Guarded by the lock.
    private var links: [String: URL] = [:]
    private var batteries: [Battery] = [], batteriesRead = Date.distantPast
    private static let spotifyID = "com.spotify.client"
    private var awake: IOPMAssertionID?
    /// Input level to go back to, for microphones that have a level but no mute switch.
    private var micLevel: Float = 0.75

    // MARK: Actions

    func perform(_ action: ActionKind, value: String?, app: String?) throws {
        let value = value ?? ""
        switch action {
        case .playPause: try spotify("playpause")
        case .next: try spotify("next track")
        case .previous: try spotify("previous track")
        case .volumeUp, .volumeDown:
            guard let level = Audio.volume(.output) else { throw BoardError("This audio device does not let the Mac change its level.") }
            try Audio.setVolume(level + (action == .volumeUp ? 0.0625 : -0.0625), .output)
            showVolume()
        case .muteToggle:
            guard Audio.setMuted(!Audio.muted(.output), .output) else { throw BoardError("This speaker has no mute switch.") }
            showVolume()
        case .micToggle: try toggleMic()
        case .setVolume: try setVolume(Int(value) ?? 0)
        case .soundOutput: try Audio.switchOutput(to: value)
        case .openApp: try openApp(value)
        case .quitApp:
            guard let target = Apps.running(value) else { throw BoardError("\(value) is not open.") }
            // The polite way: an app with unsaved work still gets to ask about it.
            target.terminate()
        case .openFolder: try openFolder(value)
        case .hideOthers:
            DispatchQueue.main.async {
                for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isActive { app.hide() }
            }
        case .openURL:
            let url = try Board.checkedURL(value)
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        case .keys: try press(KeyCombo(value), in: app)
        case .typeText: try type(value)
        case .shortcut: try run("/usr/bin/shortcuts", ["run", "--", value])
        case .darkMode:
            if SystemCalls.switchDarkMode() { break }
            try run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
        case .keepAwake: try toggleAwake()
        case .lock: if !SystemCalls.lockScreen() { try press(KeyCombo("ctrl+cmd+q")) }
        case .displayOff: try run("/usr/bin/pmset", ["displaysleepnow"])
        // The Mac's own screenshot keys. Taking the picture here instead would need Screen Recording.
        case .screenshot: try snap(KeyCombo("ctrl+cmd+shift+4"))
        case .screenshotFile: try snap(KeyCombo("cmd+shift+3"))
        case .sleep: try run("/usr/bin/pmset", ["sleepnow"])
        case .brightnessUp: if !SystemCalls.changeBrightness(by: 0.0625) { try mediaKey(2) }
        case .brightnessDown: if !SystemCalls.changeBrightness(by: -0.0625) { try mediaKey(3) }
        case .focus: try focusKey()
        case .page: break
        }
    }

    func setVolume(_ percent: Int) throws {
        try Audio.setVolume(Float(percent) / 100, .output)
        if percent > 0 && Audio.muted(.output) { _ = Audio.setMuted(false, .output) }
        VolumeDisplay.show(percent, muted: false)
    }

    private func showVolume() {
        guard let level = Audio.volume(.output) else { return }
        VolumeDisplay.show(Int((level * 100).rounded()), muted: Audio.muted(.output))
    }

    private var micMuted: Bool {
        if Audio.muted(.input) { return true }
        if let level = Audio.volume(.input) { return level == 0 }
        return false
    }

    private let mic = MicMeter()
    func meter() throws -> Int { try mic.read() }

    /// Never turns a muted microphone on, and never mutes one: that is what the button is for.
    func setMicLevel(_ percent: Int) throws {
        guard Audio.device(.input) != nil else { throw BoardError("No microphone is connected.") }
        let level = Float(max(1, percent)) / 100
        if Audio.volume(.input) == 0 { micLevel = level; return }
        try Audio.setVolume(level, .input)
    }

    private func toggleMic() throws {
        guard Audio.device(.input) != nil else { throw BoardError("No microphone is connected.") }
        let mute = !micMuted
        if Audio.setMuted(mute, .input) {
            if !mute, Audio.volume(.input) == 0 { try Audio.setVolume(micLevel, .input) }
            return
        }
        if mute, let level = Audio.volume(.input), level > 0 { micLevel = level }
        try Audio.setVolume(mute ? 0 : micLevel, .input)
    }

    private func toggleAwake() throws {
        if let id = awake {
            IOPMAssertionRelease(id)
            awake = nil
            return
        }
        var id = IOPMAssertionID(0)
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Old Hand is keeping this Mac awake" as CFString, &id) == kIOReturnSuccess else {
            throw BoardError("macOS refused to stay awake.")
        }
        awake = id
    }

    /// Arguments go straight to the program. No shell ever sees them.
    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
    }

    private func openApp(_ name: String) throws {
        guard let url = Apps.url(for: name) else { throw BoardError("There is no app called \(name) on this Mac.") }
        DispatchQueue.main.async { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    /// Folders only. An app is a folder too, and Open an app is the button for that.
    private func openFolder(_ path: String) throws {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard let kind = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), kind.isDirectory == true, kind.isPackage != true else {
            throw BoardError("There is no folder at \(path).")
        }
        DispatchQueue.main.async { NSWorkspace.shared.open(url) }
    }

    func icon(app: String) -> Data? { Apps.icon(for: app) }

    // MARK: Keyboard

    /// macOS shows its own prompt with a button to the right settings page. Once per launch is enough.
    static func askAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    private var asked = false

    private func requireAccessibility() throws {
        guard AXIsProcessTrusted() else {
            if !asked { asked = true; DispatchQueue.main.async { Self.askAccessibility() } }
            throw BoardError("On the Mac, allow Old Hand in System Settings > Privacy & Security > Accessibility.")
        }
    }

    /// Straight to Spotify, not the media keys: macOS answers those by opening Apple Music when nothing is playing.
    private func spotify(_ command: String) throws {
        guard Apps.url(for: Self.spotifyID) != nil else { throw BoardError("Spotify is not on this Mac.") }
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyID).isEmpty {
            guard command == "playpause" else { throw BoardError("Spotify is not open.") }
            try run("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to play"])
            return
        }
        try run("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to \(command)"])
    }

    private func mediaKey(_ key: Int) throws {
        try requireAccessibility()
        for state in [0xA, 0xB] {
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                           data1: (key << 16) | (state << 8), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Meeting apps only listen while they are in front, so the app comes forward first.
    /// If it does not, nothing is pressed: the keys would land in some other app.
    private func press(_ combo: KeyCombo, in app: String?) throws {
        guard let app, !app.isEmpty else { try press(combo); return }
        try requireAccessibility()
        guard let target = Apps.running(app) else {
            throw BoardError("\(Apps.url(for: app)?.deletingPathExtension().lastPathComponent ?? app) is not open.")
        }
        keyboard.async {
            let pid = target.processIdentifier
            func inFront() -> Bool { DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid } }
            if !inFront() {
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                let deadline = Date().addingTimeInterval(1.5)
                while !inFront() {
                    guard Date() < deadline else { NSLog("Old Hand: \(app) did not come forward, so no keys were pressed"); return }
                    usleep(30_000)
                }
                usleep(120_000) // Its window needs a moment to take the keyboard.
            }
            try? self.press(combo)
        }
    }

    /// The moon key on Apple keyboards. It only counts with fn, which is how the keyboard sends it.
    private func focusKey() throws {
        try requireAccessibility()
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 178, keyDown: down)
            event?.flags = .maskSecondaryFn
            event?.post(tap: .cghidEventTap)
            usleep(40_000)
        }
    }

    /// Without Accessibility, the Mac's own Screenshot bar does the job with one more click.
    private func snap(_ combo: KeyCombo) throws {
        if AXIsProcessTrusted() { try press(combo) } else { try run("/usr/bin/open", ["/System/Applications/Utilities/Screenshot.app"]) }
    }

    private func press(_ combo: KeyCombo) throws {
        try requireAccessibility()
        var flags: CGEventFlags = []
        if combo.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if combo.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if combo.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if combo.modifiers.contains(.control) { flags.insert(.maskControl) }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private func type(_ text: String) throws {
        try requireAccessibility()
        let source = CGEventSource(stateID: .hidSystemState)
        // One character per event: apps drop the tail of longer strings, and emoji stay whole.
        for character in text {
            let units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    // MARK: State

    func snapshot(for board: Board) -> Snapshot {
        lock.lock()
        var result = cached
        let due = !sampleRunning && Date().timeIntervalSince(lastSample) > 1.8
        if due { sampleRunning = true; lastSample = Date() }
        lock.unlock()
        if due { sampling.async { self.sample(board) } }

        result.volume = Audio.volume(.output).map { Int(($0 * 100).rounded()) }
        result.muted = Audio.muted(.output)
        result.micMuted = micMuted
        result.micLevel = Audio.volume(.input).map { Int((($0 == 0 ? micLevel : $0) * 100).rounded()) }
        result.awake = awake != nil
        return result
    }

    /// Only looks at what the board shows, and only while a pad is asking.
    private func sample(_ board: Board) {
        var next = Snapshot()
        lock.lock(); next.weather = cached.weather; next.weatherProblems = cached.weatherProblems; lock.unlock()
        let kinds = board.kinds
        if kinds.contains(.stats) {
            next.cpu = stats.cpu(); next.memory = stats.memory(); next.battery = stats.battery()
        }
        next.now = kinds.isDisjoint(with: [.nowPlaying, .player]) ? nil : nowPlaying(cover: kinds.contains(.player))
        if kinds.contains(.battery) {
            if Date().timeIntervalSince(batteriesRead) > 30 {
                batteriesRead = Date()
                batteries = capture("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 10).map { Battery.bluetooth(Data($0.utf8)) } ?? []
            }
            next.batteries = (stats.battery().map { [Battery(name: "This Mac", level: $0)] } ?? []) + batteries
        }
        var held: [String: URL] = [:]
        if kinds.contains(.calendar) {
            let (events, problem) = agenda.upcoming()
            next.meetingsProblem = problem
            for tile in board.pages.flatMap(\.tiles) where tile.kind == .calendar { next.meetings[tile.id] = CalendarEvent.upcoming(events, calendars: tile.value) }
            for event in events { if let link = event.link { held[event.id] = link } }
        }
        lock.lock()
        links = held
        next.weather = cached.weather
        next.weatherProblems = cached.weatherProblems
        cached = next
        sampleRunning = false
        lock.unlock()
        if kinds.contains(.weather) { refreshWeather(board) }
    }

    /// Only asks if Spotify is already open, so nothing gets launched.
    private func nowPlaying(cover: Bool) -> NowPlaying? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyID).isEmpty else { return nil }
        // Whole numbers only: AppleScript writes decimals with the local separator. Hence the try, for anything without a length.
        let script = """
        tell application "Spotify"
          if player state is stopped then return ""
          set spot to -1
          set total to 0
          set art to ""
          try
            set art to artwork url of current track
          end try
          try
            set spot to (player position) div 1
            set total to (duration of current track) div 1000
          end try
          return (player state as text) & linefeed & spot & linefeed & total & linefeed & art & linefeed & (name of current track) & linefeed & (artist of current track)
        end tell
        """
        guard let lines = capture("/usr/bin/osascript", ["-e", script], timeout: 3)?.components(separatedBy: "\n"), lines.count >= 6 else { return nil }
        var track = NowPlaying(title: lines[4], artist: lines[5], playing: lines[0] == "playing")
        if let spot = Int(lines[1]), let total = Int(lines[2]), spot >= 0, total > 0 {
            track.position = min(spot, total); track.duration = total; track.at = Date().timeIntervalSince1970 * 1000
        }
        if cover { track.art = coverID(lines[3]) }
        return track
    }

    /// Fetches a cover the first time it is seen. Only from Spotify's own picture servers.
    private func coverID(_ text: String) -> String? {
        lock.lock(); let known = art; lock.unlock()
        if let known, known.url == text { return known.data == nil ? nil : String(Store.hash(text).prefix(16)) }
        guard let url = URL(string: text), url.scheme == "https", let host = url.host, host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com") else { return nil }
        lock.lock(); art = (text, nil); lock.unlock()
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 10)) { data, response, _ in
            let good = (response as? HTTPURLResponse)?.statusCode == 200 && (data?.count ?? 0) < 2_000_000
            self.lock.lock(); defer { self.lock.unlock() }
            guard self.art?.url == text else { return }
            // Forgetting a failure means the next look tries again.
            self.art = good ? data.map { (text, $0) } : nil
        }.resume()
        return nil
    }

    /// Old Hand's own windows and the lock screen do not count: the app before them still does.
    private var lastFront: [String] = []
    func front() -> [String] {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
              ![Bundle.main.bundleIdentifier, "com.apple.loginwindow", "com.apple.ScreenSaver.Engine"].contains(id) else { return lastFront }
        lastFront = [id, app.localizedName, app.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0 }
        return lastFront
    }

    func join(meeting id: String) throws {
        lock.lock(); let link = links[id]; lock.unlock()
        guard let link else { throw BoardError("That meeting has no link to join.") }
        DispatchQueue.main.async { NSWorkspace.shared.open(link) }
    }

    func artwork() -> Data? { lock.lock(); defer { lock.unlock() }; return art?.data }

    /// Runs on the sampling queue, so a reading taken before the jump cannot land after it.
    func seek(to seconds: Int) throws {
        lock.lock(); let duration = cached.now?.duration; lock.unlock()
        guard let duration else { throw BoardError("There is no track to move through.") }
        let spot = min(seconds, duration)
        sampling.async {
            guard self.capture("/usr/bin/osascript", ["-e", "tell application \"Spotify\" to if it is running then set player position to \(spot)"], timeout: 3) != nil else { return }
            self.lock.lock()
            self.cached.now?.position = spot
            self.cached.now?.at = Date().timeIntervalSince1970 * 1000
            self.lock.unlock()
        }
    }

    private func capture(_ tool: String, _ arguments: [String], timeout: TimeInterval) -> String? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        stop.cancel()
        return process.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    /// The one thing that leaves the local network, and only if the board has a weather tile.
    private func refreshWeather(_ board: Board) {
        for tile in board.pages.flatMap(\.tiles) where tile.kind == .weather {
            guard let value = tile.value else { continue }
            let key = tile.id + "|" + value
            guard Date().timeIntervalSince(weatherFetched[key] ?? .distantPast) > 900 else { continue }
            // A tile that now names somewhere else must not go on showing the old town.
            if weatherFetched[key] == nil { setWeather(nil, problem: nil, tile.id) }
            weatherFetched = weatherFetched.filter { !$0.key.hasPrefix(tile.id + "|") }
            weatherFetched[key] = Date()
            locate(value) { place, problem in
                // The tile may have moved on while this was being looked up.
                guard self.weatherFetched[key] != nil else { return }
                guard let place else { self.retryWeather(key); self.setWeather(nil, problem: problem, tile.id); return }
                self.fetchWeather(place, key: key, tile: tile.id)
            }
        }
    }

    private struct Place { let latitude: Double, longitude: Double, name: String? }

    /// Coordinates as they are, or a place name by way of Apple. Answers on the sampling queue.
    private func locate(_ value: String, then done: @escaping (Place?, String?) -> Void) {
        if let (latitude, longitude) = Board.coordinates(value) { return done(Place(latitude: latitude, longitude: longitude, name: nil), nil) }
        if let known = places[value] { return done(known, nil) }
        CLGeocoder().geocodeAddressString(value) { found, error in
            self.sampling.async {
                if let hit = found?.first, let spot = hit.location?.coordinate {
                    let place = Place(latitude: spot.latitude, longitude: spot.longitude, name: hit.locality ?? hit.name)
                    self.places[value] = place
                    done(place, nil)
                } else {
                    done(nil, (error as? CLError)?.code == .geocodeFoundNoResult ? "No place called \(value)" : nil)
                }
            }
        }
    }

    /// Again in a minute, not in fifteen.
    private func retryWeather(_ key: String) { weatherFetched[key] = Date().addingTimeInterval(-840) }

    private func setWeather(_ weather: Weather?, problem: String?, _ tile: String) {
        lock.lock()
        cached.weather[tile] = weather
        cached.weatherProblems[tile] = problem
        lock.unlock()
    }

    private func fetchWeather(_ place: Place, key: String, tile: String) {
        let fahrenheit = Locale.current.measurementSystem == .us
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(place.latitude)&longitude=\(place.longitude)&current=temperature_2m,weather_code&temperature_unit=\(fahrenheit ? "fahrenheit" : "celsius")")!
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            struct Reply: Decodable {
                struct Current: Decodable { let temperature_2m: Double; let weather_code: Int }
                let current: Current
            }
            guard let self else { return }
            let reply = data.flatMap { try? JSONDecoder().decode(Reply.self, from: $0) }
            self.sampling.async {
                guard self.weatherFetched[key] != nil else { return }
                guard let reply else { self.retryWeather(key); return }
                self.setWeather(Weather(temperature: reply.current.temperature_2m, code: reply.current.weather_code,
                                        unit: fahrenheit ? "F" : "C", place: place.name), problem: nil, tile)
            }
        }.resume()
    }
}

/// For tests and theme work: records what would have happened and touches nothing.
final class DryMachine: Machine {
    private var state: Snapshot = {
        var s = Snapshot()
        s.volume = 40; s.micLevel = 70; s.cpu = 18; s.memory = 52; s.battery = 87
        s.batteries = [Battery(name: "This Mac", level: 87), Battery(name: "AirPods left", level: 64), Battery(name: "AirPods right", level: 18), Battery(name: "AirPods case", level: 91)]
        s.now = NowPlaying(title: "Test Tone in A", artist: "The Oscillators", playing: true,
                           position: 102, duration: 246, at: Date().timeIntervalSince1970 * 1000)
        s.now?.art = "test"
        return s
    }()

    func perform(_ action: ActionKind, value: String?, app: String?) throws {
        print("would \(action.rawValue) \(value ?? "")\(app.map { " in " + $0 } ?? "")")
        switch action {
        case .openApp: opened = value.map { [$0] } ?? []
        case .quitApp: opened = []
        case .micToggle: state.micMuted.toggle()
        case .muteToggle: state.muted.toggle()
        case .keepAwake: state.awake.toggle()
        case .playPause: move(to: spot); state.now?.playing.toggle()
        case .setVolume: state.volume = Int(value ?? "")
        case .volumeUp: state.volume = min(100, (state.volume ?? 0) + 6)
        case .volumeDown: state.volume = max(0, (state.volume ?? 0) - 6)
        default: break
        }
    }

    /// Opening an app brings it to the front, even a pretend one.
    private var opened: [String] = []
    func front() -> [String] { opened }

    private let events: [CalendarEvent] = [(-40, 45, "Oscillator check-in", ""), (4, 30, "Weekly tone review with the whole orchestra", "https://meet.google.com/abc-defg-hij"),
                                           (90, 60, "Lunch", ""), (1500, 30, "Tuning", "https://example.zoom.us/j/123"), (3000, 30, "Harmonics", "")].map {
        let start = Date(timeIntervalSinceNow: Double($0.0) * 60)
        return CalendarEvent(title: $0.2, calendar: "Work", start: start, end: start.addingTimeInterval(Double($0.1) * 60), texts: [$0.3])
    }

    private var spot: Int {
        guard let now = state.now, let position = now.position, let at = now.at, let duration = now.duration else { return 0 }
        return min(duration, position + (now.playing ? Int(Date().timeIntervalSince1970 - at / 1000) : 0))
    }
    private func move(to seconds: Int) { state.now?.position = seconds; state.now?.at = Date().timeIntervalSince1970 * 1000 }

    func seek(to seconds: Int) throws { print("would seek to \(seconds)"); move(to: seconds) }
    func artwork() -> Data? { Apps.icon(for: "Spotify") ?? Apps.icon(for: "Finder") }
    /// Reading an icon changes nothing, so a dry run shows the real ones.
    func icon(app: String) -> Data? { Apps.icon(for: app) }
    func join(meeting id: String) throws { print("would join \(id)") }
    func meter() throws -> Int { Int(50 + 45 * sin(Date().timeIntervalSince1970 * 3)) }
    func setMicLevel(_ percent: Int) throws { print("would set mic \(percent)"); state.micLevel = max(1, percent) }
    func setVolume(_ percent: Int) throws { print("would set volume \(percent)"); state.volume = percent }

    func snapshot(for board: Board) -> Snapshot {
        var s = state
        for tile in board.pages.flatMap(\.tiles) where tile.kind == .weather { s.weather[tile.id] = Weather(temperature: 21, code: 2, unit: "C", place: "Testville") }
        for tile in board.pages.flatMap(\.tiles) where tile.kind == .calendar { s.meetings[tile.id] = CalendarEvent.upcoming(events, calendars: tile.value) }
        return s
    }
}
