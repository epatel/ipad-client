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
        XCTAssertNotNil(UIImage(data: PagePicture.data(of: page, layout: layout)))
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
        let blank = PagePicture.data(of: page, layout: layout)
        page.notes = [.init(id: id, marks: marks)]
        XCTAssertNotEqual(PagePicture.data(of: page, layout: layout), blank)
        page.hidesNotes = true
        XCTAssertEqual(PagePicture.data(of: page, layout: layout), blank)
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
        let plain = PagePicture.data(of: page, layout: PageLayout(page.content))
        let framed = PagePicture.data(of: page, layout: PageLayout(page.content, framesPicture: true))
        XCTAssertEqual(plain, PagePicture.data(of: Page(), layout: PageLayout(nil)), "white on white cannot be seen")
        XCTAssertNotEqual(framed, plain)
    }

    func testClaudeGetsALightPictureInDarkMode() {
        let page = Page(content: .init(text: "# Hi\n[ ] Yes\n```\ncode"), drawing: ink([.init(x: 100, y: 700), .init(x: 300, y: 800)]))
        let layout = PageLayout(page.content)
        var pictures: [Data] = []
        for style in [UIUserInterfaceStyle.light, .dark] {
            UITraitCollection(userInterfaceStyle: style).performAsCurrent {
                pictures.append(PagePicture.data(of: page, layout: layout))
            }
        }
        XCTAssertEqual(pictures[0], pictures[1])
    }

    func testActivityMessage() throws {
        let json = Data(#"{"type":"activity","waiting":false,"steps":[{"text":"Reading","age":3.5}]}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(Incoming.self, from: json),
            .activity([.init(text: "Reading", age: 3.5)], isWaiting: false))
    }

    func testPairingLink() throws {
        let text = String(repeating: "_-8A", count: 10) + "AAA"  // 32 bytes in URL-safe base64
        let url = try XCTUnwrap(URL(string: "claude-draw://pair?key=\(text)"))
        XCTAssertEqual(Pairing.key(in: url)?.count, 32)
        XCTAssertNil(Pairing.key(in: URL(string: "claude-draw://pair?key=short")!))
    }
}
