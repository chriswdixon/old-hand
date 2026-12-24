import Foundation
import Network

/// One listener, one serial queue. The router and store are only touched on that queue.
public final class Server {
    public let queue = DispatchQueue(label: "oldhand.server")
    private let router: Router
    private var listener: NWListener?
    private var open: [ObjectIdentifier: Client] = [:]
    private static let maxClients = 64
    public var onState: ((NWListener.State) -> Void)?

    public init(router: Router) { self.router = router }

    public func start(port: UInt16, loopbackOnly: Bool) throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { throw BoardError("Bad port.") }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener: NWListener
        if loopbackOnly {
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: endpointPort)
            listener = try NWListener(using: parameters)
        } else {
            listener = try NWListener(using: parameters, on: endpointPort)
        }
        listener.stateUpdateHandler = { [weak self] in self?.onState?($0) }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        queue.async { self.open.values.forEach { $0.close() } }
    }

    private func accept(_ connection: NWConnection) {
        guard open.count < Self.maxClients else { connection.cancel(); return }
        let client = Client(connection, router: router, queue: queue)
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
        private var buffer = Data()
        private var idle: DispatchWorkItem?
        private var closed = false
        var onClose: (() -> Void)?

        init(_ connection: NWConnection, router: Router, queue: DispatchQueue) {
            self.connection = connection; self.router = router; self.queue = queue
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
                let response = router.handle(request, loopback: Server.isLoopback(connection.endpoint))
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
