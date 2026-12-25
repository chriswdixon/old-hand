import AppKit
import CoreGraphics

/// Everything macOS wants a person to approve, for every button and widget Old Hand has.
enum Permissions {
    /// Apps that buttons and widgets talk to. System Events is how dark mode is switched.
    private static let automated = [("com.apple.systemevents", "Dark mode"), ("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]
    private static let queue = DispatchQueue(label: "oldhand.permissions")

    /// Main thread only. The apps found to be off by the last check.
    private static var refused: Set<String> = []

    /// What is known to be off. An app that is not open cannot be checked, so it is left out.
    static func missing() -> [String] {
        var list: [String] = []
        if !AXIsProcessTrusted() { list.append("Accessibility") }
        if !CGPreflightScreenCaptureAccess() { list.append("Screen Recording") }
        return list + automated.map(\.1).filter(refused.contains)
    }

    /// macOS answers for other apps in its own time, and never on a blocked main thread, so each is asked on the side.
    static func check(then done: @escaping () -> Void) {
        for (id, name) in automated {
            DispatchQueue.global().async {
                let off = [errAEEventNotPermitted, errAEEventWouldRequireUserConsent].contains(Int(automation(id, ask: false)))
                DispatchQueue.main.async {
                    guard refused.contains(name) != off else { return }
                    if off { refused.insert(name) } else { refused.remove(name) }
                    done()
                }
            }
        }
    }

    private static func automation(_ id: String, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        guard let address = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
    }

    /// The plain Allow prompts come first, one after another. The two that need a switch in System Settings come last,
    /// so that window is what is left on screen.
    static func askForAll(then done: @escaping () -> Void) {
        queue.async {
            // This one has no window. The others are only asked about if they are open already.
            if let events = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systemevents") {
                let ready = DispatchSemaphore(value: 0)
                let quietly = NSWorkspace.OpenConfiguration()
                quietly.activates = false
                NSWorkspace.shared.openApplication(at: events, configuration: quietly) { _, _ in ready.signal() }
                _ = ready.wait(timeout: .now() + 5)
            }
            for (id, _) in automated { _ = automation(id, ask: true) }
            // Looking is what makes macOS ask. Screenshot to desktop saves here.
            _ = try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/Desktop")
            DispatchQueue.main.async {
                if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
                if !AXIsProcessTrusted() { MacMachine.askAccessibility() }
                done()
            }
        }
    }
}
