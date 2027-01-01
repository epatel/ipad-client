import SwiftUI
import WebKit

/// The web page. Capture makes a page of it to draw on, and Send view sends it as it is.
struct BrowserView: View {
    @ObservedObject var desk: Desk
    @ObservedObject var browser: Browser

    var body: some View {
        NavigationStack {
            WebView(view: browser.view)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    VStack {
                        QuestionsView(desk: desk)
                        problem
                    }
                    .padding()
                }
                // At the bottom, because web pages have their own buttons at the top.
                .overlay(alignment: .bottom) { ArrivalButton(desk: desk).padding(.bottom, 32) }
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) { navigation }
                    ToolbarItem(placement: .principal) {
                        VStack {
                            Text(browser.view.url?.absoluteString ?? "").font(.callout)
                            if let session = browser.visit?.session {
                                Text(desk.status(of: session)).font(.caption).accessibilityIdentifier("web status")
                            }
                        }
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Open in Safari", systemImage: "safari") { browser.openInSafari() }
                            .disabled(browser.address == nil)
                        Button("Capture") { capture(desk.keepCapture) }
                        Button("Send view") { capture(desk.sendView) }
                            .buttonStyle(.borderedProminent)
                            .disabled(!desk.canSendView)
                    }
                }
        }
        .background(Color(.systemBackground))  // or the buttons of the page behind it shine through
    }

    private func capture(_ use: @escaping @MainActor (Data) -> Void) {
        Task {
            if let picture = await browser.capture() { use(picture) }
        }
    }

    @ViewBuilder private var problem: some View {
        if let problem = browser.problem {
            Label("Could not load the page: \(problem)", systemImage: "exclamationmark.triangle")
                .padding()
                .foregroundStyle(.black)
                .background(.yellow.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @ViewBuilder private var navigation: some View {
        Button("Close") { desk.closeBrowser() }
        Button("Back", systemImage: "chevron.left") { browser.view.goBack() }
            .disabled(!browser.view.canGoBack)
        Button("Forward", systemImage: "chevron.right") { browser.view.goForward() }
            .disabled(!browser.view.canGoForward)
        if browser.view.isLoading {
            Button("Stop", systemImage: "xmark") { browser.view.stopLoading() }
        } else {
            Button("Reload", systemImage: "arrow.clockwise") { browser.reload() }
        }
    }
}

private struct WebView: UIViewRepresentable {
    let view: WKWebView

    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
