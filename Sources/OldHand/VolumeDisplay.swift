import AppKit

/// macOS only shows its own volume display for the volume keys, so a change made from a pad would go unseen.
final class VolumeDisplay {
    static let shared = VolumeDisplay()
    private let size = NSSize(width: 260, height: 52)
    private let icon = NSImageView(), track = NSView(), fill = NSView()
    private let number = NSTextField(labelWithString: "")
    private var panel: NSPanel?
    private var hiding: DispatchWorkItem?

    /// Call from any queue. Does nothing without a running app, as with --headless.
    static func show(_ percent: Int, muted: Bool) {
        DispatchQueue.main.async {
            guard let app = NSApp, app.isRunning else { return }
            shared.present(percent, muted: muted)
        }
    }

    func makeView(_ percent: Int, muted: Bool) -> NSView {
        let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.masksToBounds = true
        icon.frame = NSRect(x: 14, y: 14, width: 26, height: 24)
        icon.contentTintColor = .labelColor
        track.frame = NSRect(x: 50, y: 23, width: 140, height: 6)
        for bar in [track, fill] { bar.wantsLayer = true; bar.layer?.cornerRadius = 3 }
        number.frame = NSRect(x: 196, y: 16, width: 52, height: 20)
        number.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        number.alignment = .right
        track.addSubview(fill)
        for part in [icon, track, number] { view.addSubview(part) }
        update(percent, muted: muted)
        return view
    }

    private func update(_ percent: Int, muted: Bool) {
        let name = muted || percent == 0 ? "speaker.slash.fill" : percent < 34 ? "speaker.wave.1.fill" : percent < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        icon.image = NSImage(systemSymbolName: name, accessibilityDescription: "Volume")
        number.stringValue = muted ? "Muted" : "\(percent)%"
        track.effectiveAppearance.performAsCurrentDrawingAppearance {
            track.layer?.backgroundColor = NSColor.tertiaryLabelColor.cgColor
            fill.layer?.backgroundColor = (muted ? NSColor.tertiaryLabelColor : NSColor.labelColor).cgColor
        }
        fill.frame = NSRect(x: 0, y: 0, width: track.bounds.width * CGFloat(percent) / 100, height: 6)
    }

    private func present(_ percent: Int, muted: Bool) {
        if panel == nil {
            // Never takes a click or the keyboard away from what is in front.
            let made = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            made.level = .statusBar
            made.isOpaque = false
            made.backgroundColor = .clear
            made.hidesOnDeactivate = false
            made.ignoresMouseEvents = true
            made.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            made.contentView = makeView(percent, muted: muted)
            panel = made
        }
        guard let panel else { return }
        update(percent, muted: muted)
        // On whichever display the pointer is, under the menu bar.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame { panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 14, y: area.maxY - size.height - 10)) }
        panel.orderFrontRegardless()
        hiding?.cancel()
        let hide = DispatchWorkItem { panel.orderOut(nil) }
        hiding = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: hide)
    }
}
