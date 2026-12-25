import AppKit

/// Old Hand needs one switch: Accessibility, for pressing keys. Everything else is done in ways that need none.
enum Permissions {
    private static var watch: Timer?
    static var allowed: Bool { AXIsProcessTrusted() }

    /// The first time, macOS has to put Old Hand on the list, and its own prompt does that and leads to the switch.
    /// After that the prompt is only in the way, so go straight to the switch.
    static func ask(changed: @escaping () -> Void) {
        guard !allowed else { changed(); return }
        let key = "askedForAccessibility"
        if UserDefaults.standard.bool(forKey: key), let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(page)
        } else {
            UserDefaults.standard.set(true, forKey: key)
            MacMachine.askAccessibility()
        }
        watch?.invalidate()
        let until = Date().addingTimeInterval(600)
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            if allowed || Date() > until { timer.invalidate(); changed() }
        }
    }
}
