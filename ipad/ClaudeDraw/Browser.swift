import UIKit
import WebKit

/// The web page that Claude opened. It stays open while the user draws on a capture of it.
@MainActor
final class Browser: NSObject, ObservableObject, WKUIDelegate, WKNavigationDelegate {
    struct Visit: Equatable {
        let url: URL
        let ports: [Int]
        let session: String
    }

    let view = WKWebView()
    @Published private(set) var visit: Visit?
    @Published var isOpen = false
    /// The page on screen, or the one that was asked for if nothing loaded.
    var address: URL? { view.url ?? visit?.url }
    /// The user went to Safari with a page that may need the tunnels.
    private(set) var isInSafari = false
    /// Why the page on screen is not the one that was asked for.
    @Published private(set) var problem: String?
    private let tunnels = Tunnels()
    /// The Mac behind a visit. After the iPad wakes up, it takes a moment before this is known again.
    var findMac: (Visit) -> Tunnel.Target? = { _ in nil }
    private var changes: [NSKeyValueObservation] = []

    override init() {
        super.init()
        view.uiDelegate = self
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.accessibilityIdentifier = "web"
        changes = [
            view.observe(\.url) { [weak self] _, _ in self?.changed() },
            view.observe(\.canGoBack) { [weak self] _, _ in self?.changed() },
            view.observe(\.canGoForward) { [weak self] _, _ in self?.changed() },
            view.observe(\.isLoading) { [weak self] _, _ in self?.changed() },
        ]
    }

    nonisolated private func changed() {
        MainActor.assumeIsolated { objectWillChange.send() }
    }

    func open(_ visit: Visit) {
        self.visit = visit
        connect()
        loadFresh(visit.url)
    }

    /// Claude often opens a page again right after changing it, so never show a saved copy.
    private func loadFresh(_ url: URL) {
        let copies: Set = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        Task {
            await view.configuration.websiteDataStore.removeData(ofTypes: copies, modifiedSince: .distantPast)
            view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
    }

    /// After a page failed to load there is nothing to reload, so start again.
    func reload() {
        if view.url != nil {
            view.reloadFromOrigin()
        } else if let visit {
            loadFresh(visit.url)
        }
    }

    func connect() {
        guard let visit else { return }
        tunnels.keep(visit.ports) { [weak self] in self?.findMac(visit) }
    }

    func openInSafari() {
        guard let address else { return }
        isInSafari = visit?.ports.isEmpty == false
        UIApplication.shared.open(address)
    }

    func returned() {
        isInSafari = false
    }

    func disconnect() {
        tunnels.stop()
    }

    /// The visible part of the web page.
    func capture() async -> Data? {
        try? await view.takeSnapshot(configuration: nil).pngData()
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        problem = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // Not a problem: the user went on to another page before this one came.
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        problem = error.localizedDescription
    }

    /// A link that wants a new window opens in this one.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        webView.load(action.request)
        return nil
    }
}
