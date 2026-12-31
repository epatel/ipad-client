import Combine
import Foundation

/// The pages, each saved in a file of its own. Each session has its own stack of them, and the page
/// on screen decides which stack is open. There is always a page on screen.
@MainActor
final class Notebook: ObservableObject {
    @Published private var all: [Page]
    @Published private var currentID: Page.ID
    /// The page that was on screen when the user left the stack of a session.
    private var lastOpen: [String: Page.ID] = [:]
    private let folder: URL
    private var unsaved: Set<UUID> = []
    private var saving: Task<Void, Never>?

    init(folder: URL = .applicationSupportDirectory.appending(path: "pages")) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let saved = files
            .compactMap { try? JSONDecoder().decode(Page.self, from: Data(contentsOf: $0)) }
            .sorted { $0.created < $1.created }
        let newest = saved.last ?? Page()
        all = saved.isEmpty ? [newest] : saved
        currentID = newest.id
        if let session = newest.session { adoptLoosePages(to: session) }
    }

    var current: Page { all.first { $0.id == currentID } ?? all[0] }
    /// The open stack: the pages of the same session as the current page.
    var pages: [Page] { pages(of: current.session) }
    var index: Int { pages.firstIndex { $0.id == currentID } ?? 0 }
    var sessions: Set<String> { Set(all.compactMap(\.session)) }

    func contains(_ id: Page.ID) -> Bool { all.contains { $0.id == id } }

    func turn(to index: Int) {
        guard pages.indices.contains(index) else { return }
        show(pages[index].id)
    }

    /// Puts a page on screen, and with it the stack of its session.
    func show(_ id: Page.ID) {
        guard let page = all.first(where: { $0.id == id }) else { return }
        let previous = current
        currentID = id
        guard page.session != previous.session else { return }
        if let session = previous.session { lastOpen[session] = previous.id }
        if previous.isUntouchedPaper { remove(previous.id) }
        if let session = page.session { adoptLoosePages(to: session) }
    }

    /// Opens the stack of a session where the user left it.
    func open(_ session: String) {
        guard session != current.session else { return }
        if current.session == nil, !current.isUntouchedPaper {
            return adoptLoosePages(to: session)  // drawn before there was a session: stay on it
        }
        let stack = pages(of: session)
        if let page = stack.first(where: { $0.id == lastOpen[session] }) ?? stack.last {
            show(page.id)
        } else {
            insert(Page(session: session))
        }
    }

    /// Moves the current page to the stack of another session, and opens that.
    func moveCurrent(to session: String) {
        update(currentID) {
            $0.session = session
            $0.isSent = false
        }
    }

    func update(_ id: UUID, _ change: (inout Page) -> Void) {
        guard let position = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[position])
        changed(id)
    }

    func addPaper() {
        insert(Page(session: current.session))
    }

    /// Sets the background of the current page. A page with text or a picture has no room for one,
    /// so then it comes on a new page.
    func use(_ template: Template?) {
        guard template != current.template else { return }
        guard current.content == nil else { return insert(Page(session: current.session, template: template)) }
        update(currentID) {
            $0.template = template
            $0.isSent = false
        }
    }

    /// A page that the user made, which belongs on screen at once.
    func insert(_ page: Page) {
        all.append(page)
        changed(page.id)
        show(page.id)
    }

    /// Adds a page from Claude. It never takes the place of ink that was not sent:
    /// then the user stays there and turns the page when ready. Returns whether it is on screen.
    func add(_ page: Page) -> Bool {
        guard !contains(page.id) else { return true }  // sent twice
        let previous = current
        all.append(page)
        changed(page.id)
        guard !previous.isUnsent else { return false }
        show(page.id)
        if previous.isUntouchedPaper { remove(previous.id) }
        return true
    }

    /// Adds a later page of a group from Claude. The first page is the one that comes on screen.
    func addBehind(_ page: Page) {
        guard !contains(page.id) else { return }  // sent twice
        all.append(page)
        changed(page.id)
    }

    /// A page of the group on screen, counted from the current page.
    func pageInGroup(at distance: Int) -> Page.ID? {
        guard let group = current.group?.id else { return nil }
        let ids = pages.filter { $0.group?.id == group }.map(\.id)
        guard let place = ids.firstIndex(of: currentID), ids.indices.contains(place + distance) else { return nil }
        return ids[place + distance]
    }

    /// What the user probably wants to send together: the group on screen, or else all that was not sent.
    var unsentTogether: Set<Page.ID> {
        let group = current.group?.id
        return Set(pages.filter { $0.isUnsent && (group == nil || $0.group?.id == group) }.map(\.id))
    }

    func removeCurrent() {
        let removed = current, stack = pages, position = index
        let rest = stack.filter { $0.id != removed.id }
        let next = rest.isEmpty ? Page(session: removed.session) : rest[min(position, rest.count - 1)]
        if rest.isEmpty { all.append(next) }
        currentID = next.id
        remove(removed.id)
    }

    /// Empties the open stack. The other sessions keep their pages.
    func removeAll() {
        for page in pages where page.id != currentID { remove(page.id) }
        removeCurrent()
    }

    func save() {
        saving?.cancel()
        for page in all where unsaved.contains(page.id) {
            guard let data = try? JSONEncoder().encode(page) else { continue }
            try? data.write(to: file(page.id), options: .atomic)
        }
        unsaved.removeAll()
    }

    private func pages(of session: String?) -> [Page] {
        all.filter { $0.session == session }
    }

    /// Pages without a session have no name in the menu, so they join the first stack that opens.
    private func adoptLoosePages(to session: String) {
        for page in pages(of: nil) { update(page.id) { $0.session = session } }
    }

    private func remove(_ id: Page.ID) {
        all.removeAll { $0.id == id }
        unsaved.remove(id)
        try? FileManager.default.removeItem(at: file(id))
    }

    private func changed(_ id: UUID) {
        unsaved.insert(id)
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func file(_ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).json")
    }
}
