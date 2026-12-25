import AppKit

/// Old Hand needs one switch: Accessibility, for pressing keys. Everything else is done in ways that need none.
enum Permissions {
    private static var watch: Timer?
    static var allowed: Bool { AXIsProcessTrusted() }

    /// macOS does not always put an app on its Accessibility list by itself, which leaves a page with no switch to turn on.
    /// So open the page and show the app in Finder next to it, ready to drag in.
    static func ask(changed: @escaping () -> Void) {
        guard !allowed else { changed(); return }
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        if let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(page) }
        watch?.invalidate()
        let until = Date().addingTimeInterval(600)
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            if allowed || Date() > until { timer.invalidate(); changed() }
        }
    }
}
