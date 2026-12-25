import AppKit
import os
import OldHandCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let options: Options
    private let server: Server
    private let router: Router
    private let https: HTTPS
    private var item: NSStatusItem!
    private var status = "Starting" { didSet { statusLabel.stringValue = status } }
    private let statusLabel = NSTextField(labelWithString: "Starting")
    private var pairingWindow: NSWindow?
    private var homeWindow: NSWindow?
    private lazy var allowButton = NSButton(title: "Allow Everything...", target: self, action: #selector(allowEverything))
    private let permissionLog = Logger(subsystem: "com.chriswdixon.oldhand", category: "permissions")
    private var lastMissing: [String]?
    private let missingLabel = NSTextField(labelWithString: "")

    init(options: Options, server: Server, router: Router, https: HTTPS) {
        self.https = https; self.options = options; self.server = server; self.router = router
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "hand.tap", accessibilityDescription: "Old Hand")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        router.onPaired = { [weak self] name in
            DispatchQueue.main.async {
                self?.pairingWindow?.close()
                self?.tell("\(name) is paired", "It can press the buttons on your board. Forget it any time from the editor.")
            }
        }
        server.onState = { [weak self] port, state in
            DispatchQueue.main.async {
                guard let self else { return }
                switch state {
                case .ready: self.refreshStatus()
                case let .failed(error):
                    self.status = "Not running"
                    self.tell("Old Hand cannot start", "Port \(port) is not available. Is another copy open?\n\n\(error.localizedDescription)")
                default: break
                }
            }
        }
        if options.https { try? https.certificates.setEnabled(true) }
        // Set the rule before the plain port opens, and start HTTPS after it: its alerts would hold up the setup page.
        router.requireSecure = https.isEnabled
        do { try server.start(port: options.port, loopbackOnly: options.loopback) } catch {
            status = "Not running"
            tell("Old Hand cannot start", "\(error)")
        }
        // Login is the one time nobody asked to see it.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if !atLogin { showHome() }
        if options.allowAll { allowEverything() }
        if https.isEnabled { startHTTPS() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showHome()
        return false
    }

    /// Opening the app always shows this, because a full menu bar or a notch can hide the icon.
    private func showHome() {
        if homeWindow == nil {
            let title = NSTextField(labelWithString: "Old Hand")
            title.font = .systemFont(ofSize: 26, weight: .bold)
            statusLabel.stringValue = status
            statusLabel.isSelectable = true
            let pairButton = NSButton(title: "Pair a Device", target: self, action: #selector(pair))
            pairButton.keyEquivalent = "\r"
            let more = NSButton(title: "More...", target: self, action: #selector(showMore(_:)))
            let buttons = NSStackView(views: [pairButton, NSButton(title: "Edit Board", target: self, action: #selector(edit)), more])
            let note = NSTextField(labelWithString: "You can close this window. Old Hand keeps running, under the hand in the menu bar.")
            note.textColor = .secondaryLabelColor
            homeWindow = panel("Old Hand", [title, statusLabel, buttons, missingLabel, allowButton, note])
        }
        refreshAllow()
        NSApp.activate(ignoringOtherApps: true)
        homeWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationDidBecomeActive(_ notification: Notification) { refreshAllow() }

    /// Some buttons do nothing without these, so name what is off until it is allowed.
    private func refreshAllow() {
        showMissing()
        Permissions.check { [weak self] in self?.showMissing() }
    }

    private func showMissing() {
        guard let window = homeWindow, let stack = window.contentView else { return }
        let missing = Permissions.missing()
        if missing != lastMissing { lastMissing = missing; permissionLog.notice("not allowed yet: \(missing.joined(separator: ", "), privacy: .public)") }
        missingLabel.stringValue = "Not allowed yet: " + missing.joined(separator: ", ")
        missingLabel.isHidden = missing.isEmpty
        allowButton.isHidden = missing.isEmpty
        window.setContentSize(stack.fittingSize)
    }

    @objc private func showMore(_ sender: NSButton) {
        item.menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }

    private func panel(_ title: String, _ views: [NSView]) -> NSWindow {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 36, bottom: 28, right: 36)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
        window.center()
        return window
    }

    private var plainAddress: String { "http://\(options.host):\(options.port)" }
    private var address: String { https.isEnabled ? "https://\(options.host):\(options.securePort)" : plainAddress }

    private func refreshStatus() {
        status = https.isEnabled && router.secure == nil ? "HTTPS did not start" : "On at \(address)"
    }

    private func startHTTPS() {
        do {
            if try https.start() {
                tell("Tablets need this Mac's certificate", "On each tablet, open \(plainAddress) and follow the steps. Then pair it again if it asks.\n\nThis certificate lasts about two years, or until you rename this Mac.")
            }
        } catch { tell("HTTPS did not start", "Tablets cannot connect until this is fixed or HTTPS is turned off.\n\n\((error as? BoardError)?.description ?? error.localizedDescription)") }
        refreshStatus()
    }

    @objc private func toggleHTTPS() {
        let turningOn = !https.isEnabled
        let alert = NSAlert()
        alert.messageText = turningOn ? "Use HTTPS?" : "Turn HTTPS off?"
        alert.informativeText = turningOn
            ? "Everything between your tablets and this Mac will be encrypted. Each tablet installs a certificate once, then pairs again."
            : "Taps will travel unencrypted on your network. Every tablet has to pair again."
        alert.addButton(withTitle: turningOn ? "Use HTTPS" : "Turn Off")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            // Keys that ever crossed the network in the clear stop working here.
            try server.queue.sync { try router.store.forget(nil); router.pairing.close() }
            pairingWindow?.close()
            try https.certificates.setEnabled(turningOn)
        } catch { tell("Could not change HTTPS", error.localizedDescription); return }
        if turningOn { startHTTPS() } else { https.stop() }
        refreshStatus()
    }

    /// Plan B for networks that block .local names.
    private var numericAddress: String? {
        // A certificate names this Mac, not its number, so there is no plan B with HTTPS.
        guard !options.loopback, !https.isEnabled else { return nil }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for pointer in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let entry = pointer?.pointee, let socket = entry.ifa_addr, socket.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: host)
            if !text.hasPrefix("169.254.") { return "http://\(text):\(options.port)" }
        }
        return nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add(menu, "Pair a Device...", #selector(pair))
        add(menu, "Edit Board...", #selector(edit))
        add(menu, "Use HTTPS", #selector(toggleHTTPS)).state = https.isEnabled ? .on : .off
        menu.addItem(.separator())
        if !Permissions.missing().isEmpty { add(menu, "Allow Everything...", #selector(allowEverything)) }
        if Bundle.main.bundleIdentifier != nil {
            add(menu, "Open at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        add(menu, "Quit Old Hand", #selector(quit), key: "q")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func pair() {
        let code = server.queue.sync { router.pairing.open() }
        pairingWindow?.close()

        let title = NSTextField(labelWithString: "On your tablet, open this address:")
        let link = NSTextField(labelWithString: address)
        link.font = .systemFont(ofSize: 20, weight: .semibold)
        link.isSelectable = true
        let backup = NSTextField(labelWithString: https.isEnabled ? "New tablet? Install the certificate first, from \(plainAddress)"
            : numericAddress.map { "If that does not load, try \($0)" } ?? "")
        backup.textColor = .secondaryLabelColor
        backup.isSelectable = true
        let digits = NSTextField(labelWithString: String(code.prefix(3)) + " " + String(code.suffix(3)))
        digits.font = .monospacedDigitSystemFont(ofSize: 56, weight: .bold)
        digits.setAccessibilityLabel("Pairing code " + code.map(String.init).joined(separator: " "))
        let note = NSTextField(labelWithString: "This code works once, for the next five minutes.")
        note.textColor = .secondaryLabelColor

        var views = [title, link, backup, digits, note]
        if https.isEnabled, let print = https.certificates.fingerprint {
            let pairs = print.split(separator: " ")
            let half = NSTextField(wrappingLabelWithString: "Certificate SHA-256\n" + pairs.prefix(16).joined(separator: " ") + "\n" + pairs.suffix(16).joined(separator: " "))
            half.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            half.alignment = .center
            views.append(half)
        }
        let window = panel("Pair a Device", views)
        pairingWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func edit() {
        NSWorkspace.shared.open(URL(string: "http://localhost:\(options.port)/edit#\(router.adminToken)")!)
    }

    @objc private func allowEverything() {
        Permissions.askForAll { [weak self] in self?.refreshAllow() }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { tell("Could not change the login item", error.localizedDescription) }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func tell(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
