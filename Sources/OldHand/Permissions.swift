import AppKit
import CoreGraphics

/// Everything macOS wants a person to approve, for every button and widget Old Hand has. Main thread only.
///
/// AEDeterminePermissionToAutomateTarget looks like the way to ask about other apps, but it can wait forever.
/// Sending each app a harmless question makes macOS ask just the same, and that can only hold up its own process.
enum Permissions {
    private static let automated = [("com.apple.systemevents", "System Events", "Dark mode"), ("com.spotify.client", "Spotify", "Spotify")]
    private static var refused: Set<String> = []
    private static var watch: Timer?

    /// What is known to be off. Other apps only turn up here once they have been asked about.
    static func missing() -> [String] {
        var list: [String] = []
        if !AXIsProcessTrusted() { list.append("Accessibility") }
        if !CGPreflightScreenCaptureAccess() { list.append("Screen Recording") }
        return list + automated.map(\.2).filter(refused.contains)
    }

    /// Accessibility and Screen Recording each need a switch in System Settings, so open one page, wait for the switch,
    /// then open the next. The plain Allow prompts come along at the end.
    static func askForAll(changed: @escaping () -> Void) {
        watch?.invalidate()
        var step = 0, waited = 0
        func advance() {
            if step == 0 {
                step = 1
                if !AXIsProcessTrusted() { MacMachine.askAccessibility(); open("Privacy_Accessibility"); return }
            }
            if step == 1 {
                guard AXIsProcessTrusted() else { return }
                step = 2
                if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess(); open("Privacy_ScreenCapture"); return }
            }
            if step == 2 {
                guard CGPreflightScreenCaptureAccess() else { return }
                step = 3
                askApps(changed)
                // Looking is what makes macOS ask. Screenshot to desktop saves here.
                DispatchQueue.global().async { _ = try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/Desktop") }
            }
        }
        advance()
        changed()
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            waited += 1
            if step < 3 { advance() }
            changed()
            if step == 3 || waited > 600 { timer.invalidate() }
        }
    }

    private static func open(_ page: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + page) { NSWorkspace.shared.open(url) }
    }

    private static func askApps(_ changed: @escaping () -> Void) {
        for (id, app, name) in automated {
            // System Events has no window. Spotify is only asked if it is open already.
            if name == "Spotify", NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { continue }
            let ask = Process()
            ask.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            ask.arguments = ["-e", "tell application \"\(app)\" to get name"]
            ask.standardOutput = FileHandle.nullDevice
            ask.standardError = FileHandle.nullDevice
            ask.terminationHandler = { done in
                DispatchQueue.main.async {
                    if done.terminationStatus == 0 { refused.remove(name) } else { refused.insert(name) }
                    changed()
                }
            }
            try? ask.run()
        }
    }
}
