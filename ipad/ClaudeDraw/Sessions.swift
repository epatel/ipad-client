import Combine
import Foundation
import Network

/// All Claude sessions on the network. Each one is known by the name of its project folder.
@MainActor
final class Sessions: ObservableObject {
    @Published private(set) var connected: Set<String> = []
    var onMessage: (String, Incoming) -> Void = { _, _ in }
    var onLost: (String) -> Void = { _ in }
    private var links: [String: Link] = [:]
    private var browser: NWBrowser?

    func start(key: Data) {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_claude-draw._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.found(results, key: key) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        found([], key: Data())
    }

    func send(_ message: Outgoing, to name: String) {
        links[name]?.send(message)
    }

    func endpoint(of name: String) -> NWEndpoint? {
        links[name]?.endpoint
    }

    private func found(_ results: Set<NWBrowser.Result>, key: Data) {
        var endpoints: [String: NWEndpoint] = [:]
        for result in results {
            if case .service(let name, _, _, _) = result.endpoint { endpoints[name] = result.endpoint }
        }
        for (name, link) in links where endpoints[name] == nil {
            link.stop()
            links[name] = nil
        }
        for (name, endpoint) in endpoints where links[name] == nil {
            let link = Link(
                endpoint: endpoint, key: key,
                onChange: { [weak self] in self?.changed(name, isConnected: $0) },
                onMessage: { [weak self] in self?.onMessage(name, $0) }
            )
            links[name] = link
            link.start()
        }
    }

    private func changed(_ name: String, isConnected: Bool) {
        if isConnected {
            connected.insert(name)
        } else {
            connected.remove(name)
            onLost(name)
        }
    }
}
