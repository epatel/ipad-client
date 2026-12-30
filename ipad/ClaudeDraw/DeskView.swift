import SwiftUI

struct DeskView: View {
    @ObservedObject var desk: Desk
    @ObservedObject private var browser: Browser
    @State private var isRemovingAll = false

    init(desk: Desk) {
        self.desk = desk
        browser = desk.browser
    }

    private var notebook: Notebook { desk.notebook }

    var body: some View {
        NavigationStack {
            Group {
                if desk.isPaired { paper } else { pairing }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .background(AppearanceSetter())
    }

    private var pairing: some View {
        VStack(spacing: 12) {
            Image(systemName: "qrcode.viewfinder").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("Pair with your Mac").font(.title2.bold())
            Text("Run **make pair** in the ipad-client folder on the Mac.\nScan the code with the Camera app on this iPad, and tap the link.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    private var paper: some View {
        PaperView(
            page: notebook.current, layout: desk.layout(notebook.current), showsTools: !browser.isOpen,
            onDraw: { desk.drew($0, on: $1) }, onToggle: { desk.toggle($0, on: $1) }
        )
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .top) {
            VStack(spacing: 12) {
                QuestionsView(desk: desk)
                ActivityView(steps: desk.steps)
                arrival
            }
            .padding(.top, 12)
        }
        .fullScreenCover(isPresented: $browser.isOpen) {
            BrowserView(desk: desk, browser: browser)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) { pageButtons }
            ToolbarItem(placement: .principal) {
                Text(desk.status).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("status")
            }
            ToolbarItemGroup(placement: .topBarTrailing) { sendButtons }
        }
        .confirmationDialog("Delete all pages?", isPresented: $isRemovingAll) {
            Button("Delete all pages", role: .destructive) { notebook.removeAll() }
        }
    }

    @ViewBuilder private var pageButtons: some View {
        Button("Previous page", systemImage: "chevron.left") { desk.turn(to: notebook.index - 1) }
            .disabled(notebook.index == 0)
        Text("\(notebook.index + 1) / \(notebook.pages.count)").monospacedDigit().fixedSize()
        Button("Next page", systemImage: "chevron.right") { desk.turn(to: notebook.index + 1) }
            .disabled(notebook.index == notebook.pages.count - 1)
        Button("New page", systemImage: "plus") { notebook.addPaper() }
        Menu("Delete", systemImage: "trash") {
            Button("Delete this page", role: .destructive) { notebook.removeCurrent() }
            Button("Delete all pages…", role: .destructive) { isRemovingAll = true }
        }
        AppearanceButton()
    }

    @ViewBuilder private var sendButtons: some View {
        if notebook.current.notes != nil {
            let isHidden = notebook.current.hidesNotes == true
            Button(isHidden ? "Show Claude's marks" : "Hide Claude's marks", systemImage: isHidden ? "eye.slash" : "eye") {
                desk.toggleNotes()
            }
        }
        if browser.visit != nil {
            Button("Web page", systemImage: "globe") { browser.isOpen = true }
        }
        Menu {
            ForEach(desk.sessions.connected.sorted(), id: \.self) { name in
                Button { desk.choose(name) } label: {
                    if name == desk.target { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
        } label: {
            Text(desk.target ?? "Session").lineLimit(1)
        }
        .disabled(desk.sessions.connected.isEmpty)
        Button("Send") { desk.send() }
            .buttonStyle(.borderedProminent)
            .disabled(!desk.canSend)
    }

    @ViewBuilder private var arrival: some View {
        if let arrival = desk.arrival {
            Button(arrival == .web ? "Web page from Claude" : "New from Claude", systemImage: "arrow.right.circle.fill") {
                desk.openArrival()
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
    }
}
