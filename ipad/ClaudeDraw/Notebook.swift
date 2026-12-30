import Combine
import Foundation

/// The pages, each saved in a file of its own. There is always at least one.
@MainActor
final class Notebook: ObservableObject {
    @Published private(set) var pages: [Page] = []
    @Published private(set) var index = 0
    private let folder: URL
    private var unsaved: Set<UUID> = []
    private var saving: Task<Void, Never>?

    init(folder: URL = .applicationSupportDirectory.appending(path: "pages")) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        pages = files
            .compactMap { try? JSONDecoder().decode(Page.self, from: Data(contentsOf: $0)) }
            .sorted { $0.created < $1.created }
        if pages.isEmpty { pages = [Page()] }
        index = pages.count - 1
    }

    var current: Page { pages[index] }

    func turn(to index: Int) {
        guard pages.indices.contains(index) else { return }
        self.index = index
    }

    func update(_ id: UUID, _ change: (inout Page) -> Void) {
        guard let position = pages.firstIndex(where: { $0.id == id }) else { return }
        change(&pages[position])
        changed(id)
    }

    func addPaper() {
        insert(Page(session: current.session))
    }

    /// A page that the user made, which belongs on screen at once.
    func insert(_ page: Page) {
        pages.append(page)
        index = pages.count - 1
        changed(page.id)
    }

    /// Adds a page from Claude. It never takes the place of ink that was not sent:
    /// then the user stays there and turns the page when ready. Returns whether it is on screen.
    func add(_ page: Page) -> Bool {
        guard !pages.contains(where: { $0.id == page.id }) else { return true }  // sent twice
        let stays = current.isUnsent
        if current.isUntouchedPaper { remove(at: index) }
        pages.append(page)
        changed(page.id)
        if !stays { index = pages.count - 1 }
        return !stays
    }

    func removeCurrent() {
        let session = current.session
        remove(at: index)
        if pages.isEmpty { pages = [Page(session: session)] }
        index = min(index, pages.count - 1)
    }

    func removeAll() {
        while pages.count > 1 { remove(at: 0) }
        index = 0
        removeCurrent()
    }

    func save() {
        saving?.cancel()
        for page in pages where unsaved.contains(page.id) {
            guard let data = try? JSONEncoder().encode(page) else { continue }
            try? data.write(to: file(page.id), options: .atomic)
        }
        unsaved.removeAll()
    }

    private func remove(at position: Int) {
        let page = pages.remove(at: position)
        unsaved.remove(page.id)
        try? FileManager.default.removeItem(at: file(page.id))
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
