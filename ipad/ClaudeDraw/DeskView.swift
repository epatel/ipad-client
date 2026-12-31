import SwiftUI

struct DeskView: View {
    @ObservedObject var desk: Desk
    @ObservedObject private var browser: Browser
    @State private var isChoosingPages = false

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
            page: notebook.current, layout: desk.layout(notebook.current), showsTools: !browser.isOpen && !isChoosingPages,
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
        .overlay(alignment: .topTrailing) { GroupStepper(desk: desk).padding(10) }
        .fullScreenCover(isPresented: $browser.isOpen) {
            BrowserView(desk: desk, browser: browser)
        }
        .sheet(isPresented: $isChoosingPages) { SendSeveralView(desk: desk) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) { pageButtons }
            ToolbarItem(placement: .principal) {
                Text(desk.status).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("status")
            }
            ToolbarItemGroup(placement: .topBarTrailing) { sendButtons }
        }
    }

    @ViewBuilder private var pageButtons: some View {
        Button("Previous page", systemImage: "chevron.left") { desk.turn(to: notebook.index - 1) }
            .disabled(notebook.index == 0)
        Text("\(notebook.index + 1) / \(notebook.pages.count)").monospacedDigit().fixedSize()
        Button("Next page", systemImage: "chevron.right") { desk.turn(to: notebook.index + 1) }
            .disabled(notebook.index == notebook.pages.count - 1)
        Button("New page", systemImage: "plus") { notebook.addPaper() }
        TemplateMenu(notebook: notebook)
        Menu("Delete", systemImage: "trash") {
            Button("Delete this page", role: .destructive) { notebook.removeCurrent() }
            // Asks once more inside the menu: a dialog would point at the middle of the page, not at this button.
            Menu("Delete all pages") {
                Button("Yes, delete all \(notebook.pages.count) pages", role: .destructive) { notebook.removeAll() }
            }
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
            ForEach(desk.choices, id: \.self) { name in
                let title = desk.sessions.connected.contains(name) ? name : "\(name) (not connected)"
                Button { desk.choose(name) } label: {
                    if name == desk.target { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
            moveMenu
        } label: {
            Text(desk.target ?? "Session").lineLimit(1)
        }
        .disabled(desk.choices.isEmpty)
        Button("Send several pages", systemImage: "square.stack") { isChoosingPages = true }
            .disabled(!desk.canSendSeveral)
        Button("Send") { desk.send() }
            .buttonStyle(.borderedProminent)
            .disabled(!desk.canSend)
    }

    @ViewBuilder private var moveMenu: some View {
        let others = desk.sessions.connected.filter { $0 != notebook.current.session }.sorted()
        if notebook.current.session != nil, !others.isEmpty {
            Menu("Move this page to") {
                ForEach(others, id: \.self) { name in
                    Button(name) { notebook.moveCurrent(to: name) }
                }
            }
        }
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
