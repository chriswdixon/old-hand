import Foundation
import OldHandCore
import SystemConfiguration

extension Options {
    /// The name tablets use for this Mac.
    var host: String {
        loopback ? "localhost" : (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0.lowercased() + ".local" } ?? "localhost"
    }
}

/// Ties the certificate, the second listener and the router's rules together.
final class HTTPS {
    let certificates: CertificateStore
    private let options: Options, server: Server, router: Router

    init(options: Options, server: Server, router: Router) {
        self.options = options; self.server = server; self.router = router
        certificates = CertificateStore(directory: options.directory)
    }

    var isEnabled: Bool { certificates.isEnabled }

    /// Returns true if the certificate is new, so tablets have to install it.
    func start() throws -> Bool {
        // Shut plain HTTP first. If anything below fails, tablets are refused, not downgraded.
        server.queue.sync { router.requireSecure = true; router.secure = nil }
        server.dropClients()
        let isNew = try certificates.prepare(host: options.host)
        let identity = try certificates.identity()
        guard let authority = certificates.authority else { throw BoardError("This Mac's certificate is missing.") }
        try server.start(port: options.securePort, loopbackOnly: options.loopback, identity: identity)
        server.queue.sync { router.secure = .init(host: options.host, port: options.securePort, authority: authority) }
        return isNew
    }

    func stop() {
        server.stop(port: options.securePort)
        server.queue.sync { router.requireSecure = false; router.secure = nil }
    }
}
