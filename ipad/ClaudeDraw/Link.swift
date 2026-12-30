import Foundation
import Network

/// The connection to one Claude session. It tries again until it is stopped.
@MainActor
final class Link {
    private static let maxMessage = 64 << 20

    let endpoint: NWEndpoint
    private let key: Data
    private let onChange: (Bool) -> Void
    private let onMessage: (Incoming) -> Void
    private var connection: NWConnection?
    private var retry: Task<Void, Never>?
    private var failures = 0
    private(set) var isConnected = false

    init(
        endpoint: NWEndpoint, key: Data,
        onChange: @escaping (Bool) -> Void, onMessage: @escaping (Incoming) -> Void
    ) {
        self.endpoint = endpoint
        self.key = key
        self.onChange = onChange
        self.onMessage = onMessage
    }

    func start() {
        let connection = NWConnection(to: endpoint, using: Pairing.parameters(key: key))
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.changed(to: state, of: connection) }
        }
        connection.start(queue: .main)
    }

    func stop() {
        retry?.cancel()
        disconnect()
    }

    func send(_ message: Outgoing) {
        guard let connection, let data = try? Frame.pack(message) else { return }
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard error != nil else { return }
            MainActor.assumeIsolated { self?.lost(connection) }
        })
    }

    private func changed(to state: NWConnection.State, of connection: NWConnection) {
        guard connection === self.connection else { return }
        switch state {
        case .ready:
            failures = 0
            isConnected = true
            send(Outgoing(type: .hello))
            onChange(true)
            receiveHeader(from: connection)
        case .waiting, .failed:
            lost(connection)
        default:
            break
        }
    }

    private func disconnect() {
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        guard isConnected else { return }
        isConnected = false
        onChange(false)
    }

    private func lost(_ connection: NWConnection) {
        guard connection === self.connection else { return }
        disconnect()
        failures += 1
        let pause = min(1 << failures, 30)
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled else { return }
            self?.start()
        }
    }

    private func receiveHeader(from connection: NWConnection) {
        receive(Frame.header, from: connection) { link, header in
            let size = Frame.size(header)
            guard 1...Self.maxMessage ~= size else { return link.lost(connection) }
            link.receive(size, from: connection) { link, body in
                // A message that this version doesn't know is skipped.
                if let message = try? JSONDecoder().decode(Incoming.self, from: body) {
                    link.onMessage(message)
                }
                link.receiveHeader(from: connection)
            }
        }
    }

    private func receive(
        _ count: Int, from connection: NWConnection, then handle: @escaping @MainActor (Link, Data) -> Void
    ) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, connection === self.connection else { return }
                guard let data, data.count == count else { return self.lost(connection) }
                handle(self, data)
            }
        }
    }
}
