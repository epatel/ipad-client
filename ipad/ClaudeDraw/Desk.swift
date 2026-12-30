import Combine
import Foundation
import PencilKit

/// Connects the notebook with the Claude sessions.
@MainActor
final class Desk: ObservableObject {
    let notebook = Notebook()
    let sessions = Sessions()
    @Published private(set) var isPaired: Bool
    /// The latest page from Claude that came while the user was drawing.
    @Published private(set) var newPage: Page.ID?
    @Published private var statuses: [String: String] = [:]
    private var key: Data?
    private var forwarding: AnyCancellable?
    /// Drawings that the Mac has not confirmed: message to page and session.
    private var sending: [UUID: (page: UUID, session: String)] = [:]
    private var layouts: [UUID: PageLayout] = [:]

    init() {
        key = Pairing.load()
        isPaired = key != nil
        // A view that watches the desk must also see changes in its parts.
        forwarding = notebook.objectWillChange.merge(with: sessions.objectWillChange)
            .sink { [weak self] in self?.objectWillChange.send() }
        sessions.onMessage = { [weak self] in self?.received($1, from: $0) }
        sessions.onLost = { [weak self] in self?.lost($0) }
    }

    // MARK: Connection

    func wake() {
        if let key { sessions.start(key: key) }
    }

    func sleep() {
        notebook.save()
        sessions.stop()
    }

    func pair(with url: URL) {
        guard let key = Pairing.key(in: url), Pairing.save(key) else { return }
        self.key = key
        isPaired = true
        sessions.stop()
        wake()
    }

    /// The session that Send goes to. A page from Claude never goes to another
    /// session unless the user picks one.
    var target: String? {
        if let session = notebook.current.session { return session }
        return sessions.connected.count == 1 ? sessions.connected.first : nil
    }

    var canSend: Bool {
        guard let target else { return false }
        return sessions.connected.contains(target) && notebook.current.isUnsent
    }

    var status: String {
        guard let target else {
            return sessions.connected.isEmpty ? "Looking for Claude…" : "Choose a session"
        }
        guard sessions.connected.contains(target) else { return "\(target) is not connected" }
        return statuses[target] ?? "Connected"
    }

    func choose(_ session: String) {
        notebook.update(notebook.current.id) {
            $0.session = session
            $0.isSent = false
        }
    }

    // MARK: Pages

    func layout(_ page: Page) -> PageLayout {
        if let layout = layouts[page.id] { return layout }
        let layout = PageLayout(page.content)
        layouts = layouts.count > 20 ? [:] : layouts  // pictures take memory
        layouts[page.id] = layout
        return layout
    }

    func turn(to index: Int) {
        notebook.turn(to: index)
        if notebook.current.id == newPage { newPage = nil }
    }

    func openNewPage() {
        if let index = notebook.pages.firstIndex(where: { $0.id == newPage }) { notebook.turn(to: index) }
        newPage = nil
    }

    func drew(_ drawing: PKDrawing, on id: UUID) {
        notebook.update(id) {
            $0.drawing = drawing
            $0.isSent = false
        }
    }

    func toggle(_ checkbox: Int, on id: UUID) {
        notebook.update(id) {
            $0.ticked.formSymmetricDifference([checkbox])
            $0.isSent = false
        }
    }

    func send() {
        guard canSend, let target else { return }
        let id = UUID()
        sending[id] = (notebook.current.id, target)
        sessions.send(message(.drawing, id: id.uuidString), to: target)
        statuses[target] = "Sending…"
        notebook.update(notebook.current.id) {
            $0.session = target
            $0.isSent = true
        }
    }

    private func message(_ kind: Outgoing.Kind, id: String) -> Outgoing {
        let page = notebook.current
        let layout = layout(page)
        return Outgoing(
            type: kind, id: id,
            image: PagePicture.data(of: page, layout: layout),
            page: notebook.index + 1,
            onReply: page.content != nil,
            ticked: layout.ticked(page)
        )
    }

    // MARK: Messages

    private func received(_ message: Incoming, from session: String) {
        switch message {
        case .show(let id, let text, let image):
            let page = Page(id: id, content: .init(text: text, image: image), session: session)
            if !notebook.add(page) { newPage = id }
            notebook.save()  // the Mac forgets the page once it is confirmed
            statuses[session] = nil
            sessions.send(Outgoing(type: .shown, id: id.uuidString.lowercased()), to: session)
        case .status(let text):
            statuses[session] = text
        case .received(let id):
            sending[id] = nil
            statuses[session] = "Sent"
        case .snapshot(let id):
            sessions.send(self.message(.snapshot, id: id), to: session)
        }
    }

    private func lost(_ session: String) {
        statuses[session] = nil
        for (id, drawing) in sending where drawing.session == session {
            sending[id] = nil
            notebook.update(drawing.page) { $0.isSent = false }
        }
    }
}
