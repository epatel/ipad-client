import Foundation
import Network

/// Makes a port of the Mac available as the same port on this iPad, for the web view only.
/// So a page keeps its usual address, and the traffic uses the encrypted connection.
final class Tunnel {
    struct Target {
        let mac: NWEndpoint
        let key: Data
    }

    private static let queue = DispatchQueue(label: "tunnel")
    private let listener: NWListener

    /// It asks for the target at each visit, so it can keep its port when another session needs it.
    init?(port: UInt16, target: @escaping @MainActor () -> Target?) {
        guard let local = NWEndpoint.Port(rawValue: port),
              let request = try? Frame.pack(Outgoing(type: .tunnel, port: Int(port)))
        else { return nil }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: local)
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return nil }
        self.listener = listener
        listener.newConnectionHandler = { visitor in
            Task { @MainActor in
                guard let target = target() else { return visitor.cancel() }
                Self.join(visitor, to: target, request: request)
            }
        }
        listener.start(queue: Self.queue)
    }

    private static func join(_ visitor: NWConnection, to target: Target, request: Data) {
        let connection = NWConnection(to: target.mac, using: Pairing.parameters(key: target.key))
        for end in [visitor, connection] {
            end.stateUpdateHandler = { state in
                switch state {
                case .failed, .waiting:
                    visitor.cancel()
                    connection.cancel()
                default: break
                }
            }
            end.start(queue: queue)
        }
        connection.send(content: request, completion: .idempotent)
        copy(from: visitor, to: connection)
        copy(from: connection, to: visitor)
    }

    func stop() {
        listener.cancel()
    }

    /// When one side ends, both end: a browser does not close one direction and keep the other.
    private static func copy(from source: NWConnection, to target: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, _ in
            let isLast = isComplete || data == nil
            target.send(content: data, completion: .contentProcessed { error in
                guard error == nil, !isLast else {
                    source.cancel()
                    target.cancel()
                    return
                }
                copy(from: source, to: target)
            })
        }
    }
}

/// The tunnels that the web page needs now.
@MainActor
final class Tunnels {
    private var open: [UInt16: Tunnel] = [:]
    private var target: () -> Tunnel.Target? = { nil }

    /// A tunnel that is there stays: a new one could not get the port while the old one lets go of it.
    func keep(_ ports: [Int], to target: @escaping () -> Tunnel.Target?) {
        self.target = target
        let needed = Set(ports.compactMap { UInt16(exactly: $0) })
        for (port, tunnel) in open where !needed.contains(port) {
            tunnel.stop()
            open[port] = nil
        }
        for port in needed where open[port] == nil {
            open[port] = Tunnel(port: port) { [weak self] in self?.target() }
        }
    }

    func stop() {
        open.values.forEach { $0.stop() }
        open = [:]
    }
}
