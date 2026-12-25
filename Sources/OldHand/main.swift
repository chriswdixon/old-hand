import AppKit
import OldHandCore

setvbuf(stdout, nil, _IOLBF, 0)

struct Options {
    var port: UInt16 = 7420, securePort: UInt16 = 7443
    var https = false, loopback = false, headless = false, dryRun = false
    var allowAll = false
    var directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OldHand")

    init(_ arguments: [String]) {
        var rest = arguments[...]
        while let flag = rest.popFirst() {
            switch flag {
            case "--port":
                guard let port = rest.popFirst().flatMap(UInt16.init), port > 0 else { Options.fail("--port needs a number") }
                self.port = port
            case "--https-port":
                guard let port = rest.popFirst().flatMap(UInt16.init), port > 0 else { Options.fail("--https-port needs a number") }
                securePort = port
            case "--https": https = true
            case "--data-dir":
                guard let path = rest.popFirst() else { Options.fail("--data-dir needs a path") }
                directory = URL(fileURLWithPath: path)
            case "--loopback": loopback = true
            case "--headless": headless = true
            case "--dry-run": dryRun = true
            case "--allow-all": allowAll = true
            case "--help":
                print("""
                Usage: OldHand [--port 7420] [--https] [--https-port 7443] [--data-dir PATH] [--loopback] [--headless] [--dry-run] [--allow-all]
                  --https      turn HTTPS on, as the menu does, and leave it on
                  --loopback   listen on this Mac only
                  --headless   no menu bar item; print a pairing code and editor link instead
                  --dry-run    print actions instead of doing them
                  --allow-all  ask macOS for every permission at once
                """)
                exit(0)
            default:
                // Finder and Xcode pass arguments of their own. Only complain about ours.
                if flag.hasPrefix("--") { Options.fail("unknown option \(flag)") }
            }
        }
        if port == securePort { Options.fail("--port and --https-port must differ") }
    }

    static func fail(_ text: String) -> Never {
        FileHandle.standardError.write(Data("OldHand: \(text)\n".utf8))
        exit(2)
    }
}

let options = Options(Array(CommandLine.arguments.dropFirst()))

let store: Store
do { store = try Store(directory: options.directory) } catch { Options.fail("cannot use \(options.directory.path): \(error.localizedDescription)") }
let machine: Machine = options.dryRun ? DryMachine() : MacMachine()
let router = Router(store: store, pairing: Pairing(), machine: machine, web: WebFiles.directory)
let server = Server(router: router)
let https = HTTPS(options: options, server: server, router: router)

if options.headless {
    server.onState = { port, state in
        switch state {
        case .ready where port == options.port:
            print("pad    http://localhost:\(options.port)/")
            print("code   \(router.pairing.open())")
            if let secure = router.secure { print("https  https://\(secure.host):\(secure.port)/") }
            print("editor http://localhost:\(options.port)/edit#\(router.adminToken)")
        case let .failed(error): Options.fail("cannot listen on port \(port): \(error)")
        default: break
        }
    }
    do {
        if options.https { try https.certificates.setEnabled(true) }
        if https.isEnabled { _ = try https.start() }
        try server.start(port: options.port, loopbackOnly: options.loopback)
    } catch { Options.fail("\(error)") }
    dispatchMain()
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate(options: options, server: server, router: router, https: https)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
