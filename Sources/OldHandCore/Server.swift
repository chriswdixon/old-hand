import Foundation
import Network
import Security

/// One serial queue for every listener. The router and store are only touched on that queue.
public final class Server {
    public let queue = DispatchQueue(label: "oldhand.server")
    private let router: Router
    private var listeners: [UInt16: NWListener] = [:]
    private var open: [ObjectIdentifier: Client] = [:]
    private static let maxClients = 64
    public var onState: ((UInt16, NWListener.State) -> Void)?

    public init(router: Router) { self.router = router }

    /// Pass an identity to serve HTTPS on this port.
    public func start(port: UInt16, loopbackOnly: Bool, identity: SecIdentity? = nil) throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { throw BoardError("Bad port.") }
        let parameters: NWParameters
        if let identity {
            guard let secIdentity = sec_identity_create(identity) else { throw BoardError("Could not use this Mac's certificate.") }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            parameters = NWParameters(tls: tls)
        } else {
            parameters = .tcp
        }
        parameters.allowLocalEndpointReuse = true
        let listener: NWListener
        if loopbackOnly {
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: endpointPort)
            listener = try NWListener(using: parameters)
        } else {
            listener = try NWListener(using: parameters, on: endpointPort)
        }
        listener.stateUpdateHandler = { [weak self] in self?.onState?(port, $0) }
        listener.newConnectionHandler = { [weak self] in self?.accept($0, secure: identity != nil) }
        listener.start(queue: queue)
        listeners[port] = listener
    }

    /// Also hangs up on everyone, so no connection outlives a change of rules.
    public func stop(port: UInt16) {
        listeners.removeValue(forKey: port)?.cancel()
        dropClients()
    }

    public func dropClients() {
        queue.async { self.open.values.forEach { $0.close() } }
    }

    private func accept(_ connection: NWConnection, secure: Bool) {
        guard open.count < Self.maxClients else { connection.cancel(); return }
        let client = Client(connection, router: router, queue: queue, secure: secure)
        let key = ObjectIdentifier(client)
        open[key] = client
        client.onClose = { [weak self] in self?.open[key] = nil }
        client.start()
    }

    static func isLoopback(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case let .ipv4(address): return address.isLoopback
        case let .ipv6(address): return address.isLoopback || (address.asIPv4?.isLoopback ?? false)
        default: return false
        }
    }

    private final class Client {
        private let connection: NWConnection
        private let router: Router
        private let queue: DispatchQueue
        private let secure: Bool
        private var buffer = Data()
        private var idle: DispatchWorkItem?
        private var closed = false
        var onClose: (() -> Void)?

        init(_ connection: NWConnection, router: Router, queue: DispatchQueue, secure: Bool) {
            self.connection = connection; self.router = router; self.queue = queue; self.secure = secure
        }

        func start() {
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled: self?.close()
                default: break
                }
            }
            connection.start(queue: queue)
            touch()
            receive()
        }

        func close() {
            guard !closed else { return }
            closed = true
            idle?.cancel()
            connection.cancel()
            onClose?()
        }

        private func touch() {
            idle?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.close() }
            idle = work
            queue.asyncAfter(deadline: .now() + 30, execute: work)
        }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
                guard let self, !self.closed else { return }
                if let data { self.buffer.append(data) }
                if error != nil || (done && self.buffer.isEmpty) { self.close(); return }
                self.drain(finished: done)
            }
        }

        private func drain(finished: Bool) {
            switch HTTPParser.parse(buffer) {
            case .incomplete:
                if finished { close() } else { receive() }
            case let .invalid(status):
                send(.error(status, "Bad request."), keepAlive: false)
            case let .complete(request, consumed):
                buffer = Data(buffer.dropFirst(consumed))
                touch()
                let response = router.handle(request, loopback: Server.isLoopback(connection.endpoint), secure: secure)
                let keep = !finished && request.headers["connection"]?.lowercased() != "close"
                send(response, keepAlive: keep, includeBody: request.method != "HEAD")
            }
        }

        private func send(_ response: Response, keepAlive: Bool, includeBody: Bool = true) {
            let data = response.serialized(keepAlive: keepAlive, includeBody: includeBody)
            connection.send(content: data, completion: .contentProcessed { [weak self] error in
                guard let self, !self.closed else { return }
                if error != nil || !keepAlive { self.close() } else { self.drain(finished: false) }
            })
        }
    }
}
