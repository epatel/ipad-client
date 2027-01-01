import Combine
import Foundation
import PencilKit
import UIKit

/// Connects the notebook with the Claude sessions.
@MainActor
final class Desk: ObservableObject {
    enum Arrival: Equatable { case page(Page.ID), web }

    let notebook = Notebook()
    let browser = Browser()
    let sessions = Sessions()
    @Published private(set) var isPaired: Bool
    /// The latest thing from Claude that came while the user was drawing.
    @Published private(set) var arrival: Arrival?
    @Published private var statuses: [String: String] = [:]
    @Published private var activities: [String: Activity] = [:]
    @Published private var closedQuestions: Set<Question.ID> = []
    private var key: Data?
    private var forwarding: AnyCancellable?
    /// The time that iPadOS gives us after the user left for Safari.
    private var extraTime = UIBackgroundTaskIdentifier.invalid
    /// Drawings that the Mac has not confirmed: message to page and session.
    private var sending: [UUID: (page: UUID, session: String)] = [:]
    private var layouts: [UUID: PageLayout] = [:]

    init() {
        key = Pairing.load()
        isPaired = key != nil
        // A view that watches the desk must also see changes in its parts.
        forwarding = notebook.objectWillChange
            .merge(with: sessions.objectWillChange, browser.objectWillChange)
            .sink { [weak self] in self?.objectWillChange.send() }
        browser.findMac = { [weak self] in self?.mac(behind: $0) }
        sessions.onMessage = { [weak self] in self?.received($1, from: $0) }
        sessions.onLost = { [weak self] in self?.lost($0) }
    }

    // MARK: Connection

    func wake() {
        browser.returned()
        endExtraTime()
        guard let key else { return }
        sessions.start(key: key)
        browser.connect()
    }

    func sleep() {
        notebook.save()
        guard browser.isInSafari, extraTime == .invalid else { return disconnect() }
        // Safari reaches a server on the Mac through our tunnels, so keep them as long as we may.
        extraTime = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated {
                self?.disconnect()
                self?.endExtraTime()
            }
        }
        if extraTime == .invalid { disconnect() }
    }

    private func disconnect() {
        notebook.save()
        sessions.stop()
        browser.disconnect()
    }

    private func endExtraTime() {
        guard extraTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extraTime)
        extraTime = .invalid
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

    var canSendSeveral: Bool {
        guard let target else { return false }
        return sessions.connected.contains(target) && notebook.pages.count > 1
    }

    var status: String {
        guard let target else {
            return sessions.connected.isEmpty ? "Looking for Claude…" : "Choose a session"
        }
        return status(of: target)
    }

    func status(of session: String) -> String {
        guard sessions.connected.contains(session) else { return "\(session) is not connected" }
        return statuses[session] ?? activities[session]?.status ?? "Connected"
    }

    /// What Claude is doing in the session of this page.
    var steps: [Activity.Step] { target.flatMap { activities[$0]?.steps } ?? [] }

    var questions: [(session: String, question: Question)] {
        activities.sorted { $0.key < $1.key }.compactMap { session, activity in
            guard let question = activity.question, !closedQuestions.contains(question.id) else { return nil }
            return (session, question)
        }
    }

    func close(_ question: Question) {
        closedQuestions.insert(question.id)
    }

    /// All sessions to choose from. One that is not connected still has its pages.
    var choices: [String] { sessions.connected.union(notebook.sessions).sorted() }

    func choose(_ session: String) {
        notebook.open(session)
        clearSeenArrival()
    }

    // MARK: Pages

    func layout(_ page: Page) -> PageLayout {
        if let layout = layouts[page.id] { return layout }
        let layout = PageLayout(page.content, framesPicture: page.capturedFrom != nil)
        layouts = layouts.count > 20 ? [:] : layouts  // pictures take memory
        layouts[page.id] = layout
        return layout
    }

    func turn(to index: Int) {
        notebook.turn(to: index)
        clearSeenArrival()
    }

    func show(_ id: Page.ID) {
        notebook.show(id)
        clearSeenArrival()
    }

    private func clearSeenArrival() {
        if arrival == .page(notebook.current.id) { arrival = nil }
    }

    func openArrival() {
        switch arrival {
        case .page(let id):
            notebook.show(id)
            browser.isOpen = false
        case .web: browser.isOpen = true
        case nil: break
        }
        arrival = nil
    }

    func toggleNotes() {
        notebook.update(notebook.current.id) { $0.hidesNotes = $0.hidesNotes != true }
    }

    func keepCapture(_ picture: Data) {
        insertCapture(picture)
        browser.isOpen = false
    }

    var canSendView: Bool { browser.visit.map { sessions.connected.contains($0.session) } ?? false }

    /// Sends what the web page shows, such as ink on a design board, and stays there to see the answer.
    func sendView(_ picture: Data) {
        guard canSendView else { return }
        insertCapture(picture)
        send()
    }

    func closeBrowser() {
        browser.isOpen = false
        clearSeenArrival()
    }

    private func insertCapture(_ picture: Data) {
        guard let visit = browser.visit else { return }
        notebook.insert(Page(
            content: .init(text: "", image: picture), session: visit.session,
            capturedFrom: (browser.address ?? visit.url).absoluteString))
    }

    private func mac(behind visit: Browser.Visit) -> Tunnel.Target? {
        guard let key, let mac = sessions.endpoint(of: visit.session) else { return nil }
        return .init(mac: mac, key: key)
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
        guard canSend else { return }
        send([notebook.current])
    }

    /// Sends pages of the open stack together, in the order of the stack.
    func send(_ chosen: Set<Page.ID>) {
        guard canSendSeveral else { return }
        send(notebook.pages.filter { chosen.contains($0.id) })
    }

    private func send(_ pages: [Page]) {
        guard let target, !pages.isEmpty else { return }
        let group = UUID()
        for (index, page) in pages.enumerated() {
            let id = UUID()
            var message = message(.drawing, id: id.uuidString, page: page)
            if pages.count > 1 { message.group = PageGroup(id: group, index: index + 1, count: pages.count) }
            sending[id] = (page.id, target)
            sessions.send(message, to: target)
        }
        statuses[target] = "Sending…"
        notebook.open(target)  // a page without a session gets one now
        for page in pages { notebook.update(page.id) { $0.isSent = true } }
    }

    private func message(_ kind: Outgoing.Kind, id: String, page: Page) -> Outgoing {
        let layout = layout(page)
        let area = PagePicture.area(of: page, layout: layout)
        return Outgoing(
            type: kind, id: id,
            image: PagePicture.data(of: page, layout: layout, isDark: Appearance.isDark),
            page: (notebook.pages.firstIndex { $0.id == page.id } ?? 0) + 1,
            onReply: page.content != nil && page.capturedFrom == nil,
            ticked: layout.ticked(page),
            pageID: page.id, top: area.minY, height: area.height,
            capturedFrom: page.capturedFrom
        )
    }

    // MARK: Messages

    private func received(_ message: Incoming, from session: String) {
        switch message {
        case .show(let id, let text, let image, let group):
            show(Page(id: id, content: .init(text: text, image: image), session: session, group: group))
            confirm(id, to: session)
        case .draw(let id, let page, let marks, let replace):
            let isDrawn = draw(.init(id: id, marks: marks), on: page, replace: replace)
            confirm(id, to: session, missing: !isDrawn)
        case .browse(let id, let url, let ports):
            browse(.init(url: url, ports: ports, session: session))
            confirm(id, to: session)
        case .status(let text):
            statuses[session] = text
        case .activity(let steps, let isWaiting, let question):
            statuses[session] = nil
            activities[session] = Activity(steps, isWaiting: isWaiting, question: question)
        case .received(let id):
            sending[id] = nil
            statuses[session] = "Sent"
        case .snapshot(let id):
            sessions.send(self.message(.snapshot, id: id, page: notebook.current), to: session)
        }
    }

    private func show(_ page: Page) {
        if let group = page.group, group.index > 1 {
            notebook.addBehind(page)
        } else if !notebook.add(page) || browser.isOpen {  // the web page covers it
            arrival = .page(page.id)
        }
    }

    /// The Mac forgets a message once it is confirmed, so save first.
    private func confirm(_ id: UUID, to session: String, missing: Bool = false) {
        notebook.save()
        statuses[session] = nil
        sessions.send(
            Outgoing(type: .shown, id: id.uuidString.lowercased(), missing: missing ? true : nil), to: session)
    }

    /// Returns false if the user has deleted the page.
    private func draw(_ note: Page.Note, on page: UUID, replace: Bool) -> Bool {
        guard notebook.contains(page) else { return false }
        notebook.update(page) {
            let earlier = replace ? [] : ($0.notes ?? []).filter { $0.id != note.id }  // it can come twice
            $0.notes = earlier + [note]
            $0.hidesNotes = nil
        }
        if notebook.current.id != page, !notebook.current.isUnsent { notebook.show(page) }
        if notebook.current.id != page || browser.isOpen { arrival = .page(page) }
        return true
    }

    private func browse(_ visit: Browser.Visit) {
        browser.open(visit)
        if notebook.current.isUnsent { arrival = .web } else { browser.isOpen = true }
    }

    private func lost(_ session: String) {
        statuses[session] = nil
        activities[session] = nil  // the Mac tells it again when we are back
        for (id, drawing) in sending where drawing.session == session {
            sending[id] = nil
            notebook.update(drawing.page) { $0.isSent = false }
        }
    }
}
