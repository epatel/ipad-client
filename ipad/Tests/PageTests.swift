import PencilKit
import XCTest
@testable import ClaudeDraw

@MainActor
final class PageTests: XCTestCase {
    private func ink(_ points: [CGPoint]) -> PKDrawing {
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(
                location: point, timeOffset: Double(index) / 100, size: CGSize(width: 4, height: 4),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date())
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)])
    }

    private func notebook() -> Notebook {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return Notebook(folder: folder)
    }

    func testLines() {
        XCTAssertEqual(
            PageText.lines("# Title\n\n- one\n[ ] Yes\n```\n# code\n```\nplain"),
            [.heading("Title"), .empty, .bullet("one"), .checkbox("Yes"), .code("# code"), .text("plain")])
    }

    func testLongTextMakesThePageTaller() {
        let long = Page.Content(text: String(repeating: "word ", count: 3000))
        XCTAssertEqual(PageLayout(nil).height, PageLayout.minHeight)
        XCTAssertGreaterThan(PageLayout(long).height, PageLayout.minHeight)
    }

    func testTicks() throws {
        var page = Page(content: .init(text: "[ ] **Yes**\n[ ] No\n[ ] Maybe"))
        let layout = PageLayout(page.content)
        XCTAssertEqual(layout.ticked(page), [])
        XCTAssertNil(PageLayout(nil).ticked(Page()))

        let row = layout.checkboxes[2].row
        let label = CGPoint(x: 700, y: row.midY)
        XCTAssertEqual(layout.checkbox(at: label), 2)
        XCTAssertNil(layout.checkbox(atPen: label), "the Pencil writes next to the box")
        let box = layout.checkboxes[0].box
        XCTAssertEqual(layout.checkbox(atPen: CGPoint(x: box.midX, y: box.midY)), 0)

        page.ticked = [2, 0]
        XCTAssertEqual(layout.ticked(page), ["Yes", "Maybe"])
        page.ticked = []
        page.drawing = ink([box.origin, CGPoint(x: box.midX, y: box.midY)])
        XCTAssertEqual(layout.ticked(page), [], "only what looks ticked is ticked")
    }

    func testPictureOfATallPageShowsThePartWithMarks() {
        var page = Page(content: .init(text: String(repeating: "word ", count: 3000)))
        let layout = PageLayout(page.content)
        XCTAssertEqual(PagePicture.area(of: page, layout: layout).height, layout.height)
        page.drawing = ink([CGPoint(x: 100, y: 1500), CGPoint(x: 200, y: 1510)])
        let area = PagePicture.area(of: page, layout: layout)
        XCTAssertLessThan(area.height, layout.height)
        XCTAssertTrue(area.contains(page.drawing.bounds))
        XCTAssertNotNil(UIImage(data: PagePicture.data(of: page, layout: layout, isDark: false)))
    }

    func testPageFromClaudeReplacesOnlyUntouchedPaper() {
        let notebook = notebook()
        let first = Page(content: .init(text: "first"))
        XCTAssertTrue(notebook.add(first))
        XCTAssertEqual(notebook.pages.map(\.id), [first.id])

        notebook.update(first.id) { $0.drawing = ink([.zero, CGPoint(x: 9, y: 9)]) }
        XCTAssertFalse(notebook.add(Page(content: .init(text: "second"))), "unsent ink keeps the screen")
        XCTAssertEqual(notebook.current.id, first.id)
        _ = notebook.add(first)
        XCTAssertEqual(notebook.pages.count, 2, "a page that is sent twice is added once")
    }

    func testPagesAreSaved() {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let notebook = Notebook(folder: folder)
        let page = Page(content: .init(text: "kept"), session: "project")
        _ = notebook.add(page)
        notebook.update(page.id) { $0.drawing = ink([.zero, CGPoint(x: 9, y: 9)]) }
        notebook.save()
        let restored = Notebook(folder: folder)
        XCTAssertEqual(restored.current.content?.text, "kept")
        XCTAssertEqual(restored.current.drawing.strokes.count, 1)
        restored.removeAll()
        XCTAssertNil(Notebook(folder: folder).current.content)
    }

    func testEachSessionHasItsOwnPages() {
        let notebook = self.notebook()
        let line = ink([.zero, CGPoint(x: 9, y: 9)])
        notebook.update(notebook.current.id) { $0.drawing = line }
        let loose = notebook.current.id
        notebook.open("a")  // drawn before there was a session: it joins the first one
        XCTAssertEqual(notebook.current.id, loose)
        XCTAssertEqual(notebook.current.session, "a")
        notebook.addPaper()
        notebook.update(notebook.current.id) { $0.drawing = line }
        notebook.turn(to: 0)

        notebook.open("b")
        XCTAssertEqual(notebook.pages.count, 1)
        XCTAssertTrue(notebook.current.isUntouchedPaper)
        notebook.open("a")
        XCTAssertEqual(notebook.current.id, loose)  // where the user left it
        XCTAssertEqual(notebook.pages.count, 2)
        XCTAssertEqual(notebook.sessions, ["a"])  // the empty page of b is gone

        // Unsent ink stays on screen, and the page waits in its own stack.
        let page = Page(content: .init(text: "hi"), session: "b")
        XCTAssertFalse(notebook.add(page))
        XCTAssertEqual(notebook.pages.count, 2)
        notebook.show(page.id)
        XCTAssertEqual(notebook.pages.map(\.id), [page.id])

        notebook.moveCurrent(to: "a")
        XCTAssertEqual(notebook.current.id, page.id)
        XCTAssertEqual(notebook.pages.count, 3)
        notebook.open("b")
        notebook.removeAll()
        XCTAssertEqual(notebook.current.session, "b")
        notebook.open("a")
        XCTAssertEqual(notebook.pages.count, 3)  // only the open stack was deleted
    }

    func testMessages() throws {
        let id = UUID()
        let json = Data(#"{"type":"show","id":"\#(id.uuidString.lowercased())","text":"hi"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(Incoming.self, from: json), .show(id: id, text: "hi", image: nil))
        let frame = try Frame.pack(Outgoing(type: .shown, id: "a"))
        XCTAssertEqual(Frame.size(frame.prefix(Frame.header)), frame.count - Frame.header)
    }

    func testMarksFromClaude() throws {
        let id = UUID()
        let json = Data("""
        {"type":"draw","id":"\(id.uuidString)","page_id":"\(id.uuidString)","replace":false,"marks":[
        {"kind":"arrow","points":[[100,100],[300,300]]},{"kind":"text","points":[[10,20]],"text":"here"}]}
        """.utf8)
        let marks = [
            Mark(kind: .arrow, points: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 300)]),
            Mark(kind: .text, points: [CGPoint(x: 10, y: 20)], text: "here"),
        ]
        XCTAssertEqual(
            try JSONDecoder().decode(Incoming.self, from: json), .draw(id: id, page: id, marks: marks, replace: false))

        var page = Page()
        let layout = PageLayout(nil)
        let blank = PagePicture.data(of: page, layout: layout, isDark: false)
        page.notes = [.init(id: id, marks: marks)]
        XCTAssertNotEqual(PagePicture.data(of: page, layout: layout, isDark: false), blank)
        page.hidesNotes = true
        XCTAssertEqual(PagePicture.data(of: page, layout: layout, isDark: false), blank)
        XCTAssertFalse(page.isUnsent, "marks from Claude are not something to send")
    }

    func testCaptureCanBeSentWithoutInk() {
        XCTAssertTrue(Page(content: .init(text: ""), capturedFrom: "https://example.com").isUnsent)
    }

    func testCaptureHasAFrame() {
        let white = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 50)).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        }
        let page = Page(content: .init(text: "", image: white.pngData()))
        let plain = PagePicture.data(of: page, layout: PageLayout(page.content), isDark: false)
        let framed = PagePicture.data(of: page, layout: PageLayout(page.content, framesPicture: true), isDark: false)
        XCTAssertEqual(plain, PagePicture.data(of: Page(), layout: PageLayout(nil), isDark: false), "white on white cannot be seen")
        XCTAssertNotEqual(framed, plain)
    }

    func testClaudeGetsALightPictureInDarkMode() {
        let page = Page(content: .init(text: "# Hi\n[ ] Yes\n```\ncode"), drawing: ink([.init(x: 100, y: 700), .init(x: 300, y: 800)]))
        let layout = PageLayout(page.content)
        var pictures: [Data] = []
        for style in [UIUserInterfaceStyle.light, .dark] {
            UITraitCollection(userInterfaceStyle: style).performAsCurrent {
                pictures.append(PagePicture.data(of: page, layout: layout, isDark: style == .dark))
            }
        }
        XCTAssertEqual(pictures[0], pictures[1])
    }

    func testClaudeSeesInkOnAPictureAsTheUserDoes() throws {
        let size = CGSize(width: 100, height: 50)
        let gray = UIGraphicsImageRenderer(size: size).image { renderer in
            UIColor.gray.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
        }
        let page = Page(content: .init(text: "", image: gray.pngData()), drawing: ink([.init(x: 200, y: 200), .init(x: 800, y: 200)]))
        func brightnessOfInk(isDark: Bool) throws -> CGFloat {
            let data = PagePicture.data(of: page, layout: PageLayout(page.content), isDark: isDark)
            let picture = try XCTUnwrap(UIImage(data: data)?.cgImage)
            let scale = CGFloat(picture.width) / PageLayout.width
            let point = try XCTUnwrap(picture.cropping(to: CGRect(x: 500 * scale, y: 200 * scale, width: 1, height: 1)))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format)
            let bytes = try XCTUnwrap(renderer.image { _ in UIImage(cgImage: point).draw(at: .zero) }.cgImage?.dataProvider?.data as Data?)
            return CGFloat(bytes[0]) / 255
        }
        XCTAssertLessThan(try brightnessOfInk(isDark: false), 0.4)
        XCTAssertGreaterThan(try brightnessOfInk(isDark: true), 0.6)
    }

    func testTemplates() throws {
        let layout = PageLayout(nil)
        var pictures: Set<Data> = [PagePicture.data(of: Page(), layout: layout, isDark: false)]
        for template in Template.allCases {
            let picture = PagePicture.data(of: Page(template: template), layout: layout, isDark: false)
            pictures.insert(picture)
            XCTAssertNotNil(UIImage(systemName: template.symbol), template.symbol)
            let attachment = XCTAttachment(data: picture, uniformTypeIdentifier: "public.png")
            attachment.name = template.rawValue
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertEqual(pictures.count, Template.allCases.count + 1, "Claude sees each template")
        let saved = try JSONEncoder().encode(Page(template: .phone))
        XCTAssertEqual(try JSONDecoder().decode(Page.self, from: saved).template, .phone)
        let old = Data(String(decoding: saved, as: UTF8.self).replacingOccurrences(of: "\"phone\"", with: "\"dottedGrid\"").utf8)
        XCTAssertEqual(try JSONDecoder().decode(Page.self, from: old).template, .grid, "a removed template")
    }

    func testChoosingATemplate() {
        let notebook = notebook()
        notebook.update(notebook.current.id) { $0.drawing = ink([.zero, CGPoint(x: 9, y: 9)]) }
        notebook.use(.grid)
        XCTAssertEqual(notebook.pages.count, 1)
        XCTAssertEqual(notebook.current.drawing.strokes.count, 1, "the ink stays")
        notebook.addPaper()
        notebook.use(.phone)
        _ = notebook.add(Page(content: .init(text: "hi")))
        XCTAssertEqual(notebook.pages.map(\.template), [.grid, .phone, nil], "Claude does not replace a chosen template")
        notebook.use(.dots)
        XCTAssertEqual(notebook.pages.count, 4, "a page with text gets no template, but a new page does")
        XCTAssertEqual(notebook.current.template, .dots)
    }

    func testGroupFromClaude() throws {
        let group = UUID()
        func page(_ index: Int) -> Page {
            Page(content: .init(text: "\(index)"), session: "a", group: .init(id: group, index: index, count: 3))
        }
        let json = Data(#"{"type":"show","id":"\#(group.uuidString)","text":"hi","group":{"id":"\#(group.uuidString)","index":2,"count":3}}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(Incoming.self, from: json),
            .show(id: group, text: "hi", image: nil, group: .init(id: group, index: 2, count: 3)))

        let notebook = notebook()
        let line = ink([.zero, CGPoint(x: 9, y: 9)])
        let first = page(1), second = page(2)
        XCTAssertTrue(notebook.add(first))
        notebook.addBehind(second)
        notebook.addBehind(second)
        notebook.addBehind(page(3))
        XCTAssertEqual(notebook.current.id, first.id, "the first page stays on screen")
        XCTAssertEqual(notebook.pages.map(\.group?.index), [1, 2, 3])

        notebook.update(second.id) { $0.drawing = line }
        notebook.addPaper()
        let paper = notebook.current.id
        notebook.update(paper) { $0.drawing = line }
        XCTAssertEqual(notebook.unsentTogether, [second.id, paper])
        notebook.show(first.id)
        XCTAssertEqual(notebook.unsentTogether, [second.id], "only the group on screen")

        XCTAssertNil(notebook.pageInGroup(at: -1))
        XCTAssertEqual(notebook.pageInGroup(at: 1), second.id)
        notebook.turn(to: 2)
        XCTAssertNil(notebook.pageInGroup(at: 1), "the paper after it is not in the group")
    }

    func testActivityMessage() throws {
        let json = Data(#"{"type":"activity","waiting":false,"steps":[{"text":"Reading","age":3.5}]}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(Incoming.self, from: json),
            .activity([.init(text: "Reading", age: 3.5)], isWaiting: false, question: nil))
        let asking = Data(#"{"type":"activity","waiting":false,"steps":[],"question":{"id":"abcde","tool":"Bash","about":"List files","details":"ls"}}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(Incoming.self, from: asking),
            .activity([], isWaiting: false, question: .init(id: "abcde", tool: "Bash", about: "List files", details: "ls")))
    }

    func testPairingLink() throws {
        let text = String(repeating: "_-8A", count: 10) + "AAA"  // 32 bytes in URL-safe base64
        let url = try XCTUnwrap(URL(string: "claude-draw://pair?key=\(text)"))
        XCTAssertEqual(Pairing.key(in: url)?.count, 32)
        XCTAssertNil(Pairing.key(in: URL(string: "claude-draw://pair?key=short")!))
    }
}
