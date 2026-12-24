import AppKit
import IOKit.pwr_mgt
import OldHandCore

/// Does the real work. Called on the server queue. Anything slow is handed to a child process
/// or the sampling queue, so a pad never waits on it.
final class MacMachine: Machine {
    private let sampling = DispatchQueue(label: "oldhand.sampling")
    private let lock = NSLock()
    private var cached = Snapshot()
    private var lastSample = Date.distantPast
    private var sampleRunning = false
    private var weatherFetched: [String: Date] = [:]
    private let stats = Stats()
    private var awake: IOPMAssertionID?
    /// Input level to go back to, for microphones that have a level but no mute switch.
    private var micLevel: Float = 0.75

    // MARK: Actions

    func perform(_ action: ActionKind, value: String?) throws {
        let value = value ?? ""
        switch action {
        case .playPause: try mediaKey(16)
        case .next: try mediaKey(17)
        case .previous: try mediaKey(18)
        case .volumeUp, .volumeDown:
            guard let level = Audio.volume(.output) else { throw BoardError("This audio device does not let the Mac change its level.") }
            try Audio.setVolume(level + (action == .volumeUp ? 0.0625 : -0.0625), .output)
        case .muteToggle:
            guard Audio.setMuted(!Audio.muted(.output), .output) else { throw BoardError("This speaker has no mute switch.") }
        case .micToggle: try toggleMic()
        case .openApp: try openApp(value)
        case .openURL:
            let url = try Board.checkedURL(value)
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        case .keys: try press(KeyCombo(value))
        case .typeText: try type(value)
        case .shortcut: try run("/usr/bin/shortcuts", ["run", "--", value])
        case .darkMode:
            try run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
        case .keepAwake: try toggleAwake()
        case .lock: try press(KeyCombo("ctrl+cmd+q"))
        case .displayOff: try run("/usr/bin/pmset", ["displaysleepnow"])
        case .screenshot: try run("/usr/sbin/screencapture", ["-i", "-c"])
        case .page: break
        }
    }

    func setVolume(_ percent: Int) throws {
        try Audio.setVolume(Float(percent) / 100, .output)
        if percent > 0 && Audio.muted(.output) { _ = Audio.setMuted(false, .output) }
    }

    private var micMuted: Bool {
        if Audio.muted(.input) { return true }
        if let level = Audio.volume(.input) { return level == 0 }
        return false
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
        let workspace = NSWorkspace.shared
        var url = workspace.urlForApplication(withBundleIdentifier: name)
        if url == nil {
            let file = name.hasSuffix(".app") ? name : name + ".app"
            let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                           "/System/Volumes/Preboot/Cryptexes/App/System/Applications", "/System/Library/CoreServices",
                           NSHomeDirectory() + "/Applications"]
            url = folders.map { URL(fileURLWithPath: $0).appendingPathComponent(file) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        guard let url, url.pathExtension == "app" else { throw BoardError("There is no app called \(name) on this Mac.") }
        DispatchQueue.main.async { workspace.openApplication(at: url, configuration: .init()) }
    }

    // MARK: Keyboard

    private func requireAccessibility() throws {
        guard AXIsProcessTrusted() else {
            throw BoardError("Allow Old Hand in System Settings > Privacy & Security > Accessibility.")
        }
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
        result.awake = awake != nil
        return result
    }

    /// Only looks at what the board shows, and only while a pad is asking.
    private func sample(_ board: Board) {
        var next = Snapshot()
        lock.lock(); next.weather = cached.weather; lock.unlock()
        let kinds = board.kinds
        if kinds.contains(.stats) {
            next.cpu = stats.cpu(); next.memory = stats.memory(); next.battery = stats.battery()
        }
        if kinds.contains(.nowPlaying) { next.now = nowPlaying() }
        lock.lock()
        next.weather = cached.weather
        cached = next
        sampleRunning = false
        lock.unlock()
        if kinds.contains(.weather) { refreshWeather(board) }
    }

    /// Asks Spotify or Music, and only one that is already open, so nothing gets launched.
    private func nowPlaying() -> NowPlaying? {
        var paused: NowPlaying?
        for (id, name) in [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")] {
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { continue }
            let script = """
            tell application "\(name)"
              if player state is stopped then return ""
              return (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track)
            end tell
            """
            guard let output = capture("/usr/bin/osascript", ["-e", script], timeout: 3) else { continue }
            let lines = output.components(separatedBy: "\n")
            guard lines.count >= 3 else { continue }
            let track = NowPlaying(title: lines[1], artist: lines[2], playing: lines[0] == "playing")
            if track.playing { return track }
            paused = paused ?? track
        }
        return paused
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
        let fahrenheit = Locale.current.measurementSystem == .us
        for tile in board.pages.flatMap(\.tiles) where tile.kind == .weather {
            guard let value = tile.value, let (lat, lon) = Board.coordinates(value) else { continue }
            let key = tile.id + "|" + value
            guard Date().timeIntervalSince(weatherFetched[key] ?? .distantPast) > 900 else { continue }
            weatherFetched[key] = Date()
            let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code&temperature_unit=\(fahrenheit ? "fahrenheit" : "celsius")")!
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                struct Reply: Decodable {
                    struct Current: Decodable { let temperature_2m: Double; let weather_code: Int }
                    let current: Current
                }
                guard let self else { return }
                guard let data, let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
                    // Try again in a minute, not in fifteen.
                    self.sampling.async { self.weatherFetched[key] = Date().addingTimeInterval(-840) }
                    return
                }
                self.lock.lock()
                self.cached.weather[tile.id] = Weather(temperature: reply.current.temperature_2m, code: reply.current.weather_code,
                                                       unit: fahrenheit ? "F" : "C")
                self.lock.unlock()
            }.resume()
        }
    }
}

/// For tests and theme work: records what would have happened and touches nothing.
final class DryMachine: Machine {
    private var state: Snapshot = {
        var s = Snapshot()
        s.volume = 40; s.cpu = 18; s.memory = 52; s.battery = 87
        s.now = NowPlaying(title: "Test Tone in A", artist: "The Oscillators", playing: true)
        return s
    }()

    func perform(_ action: ActionKind, value: String?) throws {
        print("would \(action.rawValue) \(value ?? "")")
        switch action {
        case .micToggle: state.micMuted.toggle()
        case .muteToggle: state.muted.toggle()
        case .keepAwake: state.awake.toggle()
        case .playPause: state.now?.playing.toggle()
        case .volumeUp: state.volume = min(100, (state.volume ?? 0) + 6)
        case .volumeDown: state.volume = max(0, (state.volume ?? 0) - 6)
        default: break
        }
    }

    func setVolume(_ percent: Int) throws { print("would set volume \(percent)"); state.volume = percent }

    func snapshot(for board: Board) -> Snapshot {
        var s = state
        for tile in board.pages.flatMap(\.tiles) where tile.kind == .weather { s.weather[tile.id] = Weather(temperature: 21, code: 2, unit: "C") }
        return s
    }
}
