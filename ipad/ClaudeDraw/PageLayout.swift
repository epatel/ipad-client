import PencilKit
import UIKit

/// Where everything on a page is, in page units. The page is always 1000 wide, and is
/// zoomed to fit the screen. The screen and the picture for Claude both use draw().
@MainActor
struct PageLayout {
    struct Checkbox: Equatable {
        let label: String
        let box: CGRect
        /// Box and label: where a finger may tap.
        let row: CGRect
    }

    private enum Item {
        case text(NSAttributedString, CGRect)
        case picture(UIImage, CGRect)
    }

    nonisolated static let width: CGFloat = 1000
    /// Taller than any iPad screen at this width, so that there is no space outside the page.
    static let minHeight: CGFloat = 1400
    private static let margin: CGFloat = 60
    private static let writingRoom: CGFloat = 500

    static let paper = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : .white }

    private(set) var checkboxes: [Checkbox] = []
    private(set) var height = Self.minHeight
    private(set) var hasPicture = false
    private var items: [Item] = []
    private var y = Self.margin
    private let framesPicture: Bool

    /// A web page is often white, so without a frame its edges would not show on the paper.
    init(_ content: Page.Content?, framesPicture: Bool = false) {
        self.framesPicture = framesPicture
        guard let content else { return }
        for line in PageText.lines(content.text) { add(line) }
        if let picture = content.image.flatMap(UIImage.init(data:)) { add(picture) }
        height = max(Self.minHeight, y + Self.writingRoom)
    }

    private mutating func add(_ line: PageText.Line) {
        switch line {
        case .empty: y += 16
        case .heading(let text): add(PageText.heading(text), after: 12)
        case .text(let text): add(PageText.body(text), after: 6)
        case .code(let text): add(PageText.code(text), indent: 20, after: 2)
        case .bullet(let text):
            items.append(.text(PageText.body("•"), CGRect(x: Self.margin + 6, y: y, width: 24, height: 40)))
            add(PageText.body(text), indent: 32, after: 6)
        case .checkbox(let text): addCheckbox(PageText.body(text))
        }
    }

    private mutating func add(_ text: NSAttributedString, indent: CGFloat = 0, after: CGFloat) {
        let x = Self.margin + indent
        let room = CGSize(width: Self.width - Self.margin - x, height: .greatestFiniteMagnitude)
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let size = text.boundingRect(with: room, options: options, context: nil).size
        items.append(.text(text, CGRect(x: x, y: y, width: room.width, height: ceil(size.height))))
        y += ceil(size.height) + after
    }

    private mutating func addCheckbox(_ label: NSAttributedString) {
        let side: CGFloat = 36
        let top = y + 8
        let box = CGRect(x: Self.margin, y: top, width: side, height: side)
        y = top + 3
        add(label, indent: side + 18, after: 0)
        y = max(y, box.maxY) + 12
        let row = CGRect(x: 0, y: top - 8, width: Self.width, height: y - top + 4)
        checkboxes.append(Checkbox(label: label.string, box: box, row: row))
    }

    private mutating func add(_ picture: UIImage) {
        guard picture.size.width > 0, picture.size.height > 0 else { return }
        if y > Self.margin { y += 20 }
        let room = CGSize(width: Self.width - 2 * Self.margin, height: Self.minHeight - 2 * Self.margin)
        hasPicture = true
        let scale = min(room.width / picture.size.width, room.height / picture.size.height)
        let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
        items.append(.picture(picture, CGRect(origin: CGPoint(x: (Self.width - size.width) / 2, y: y), size: size)))
        y += size.height
    }

    // MARK: Checkboxes

    func checkbox(at point: CGPoint) -> Int? {
        checkboxes.firstIndex { $0.row.contains(point) }
    }

    /// The checkbox that the Pencil lands on. Next to the box it writes as usual.
    func checkbox(atPen point: CGPoint) -> Int? {
        checkboxes.firstIndex { $0.box.insetBy(dx: -8, dy: -8).contains(point) }
    }

    /// The labels of the ticked boxes, or nil if the page has no boxes.
    func ticked(_ page: Page) -> [String]? {
        guard !checkboxes.isEmpty else { return nil }
        return checkboxes.indices.filter(page.ticked.contains).map { checkboxes[$0].label }
    }

    // MARK: Drawing

    /// Draws everything but the ink in the current graphics context.
    func draw(ticked: Set<Int>, on template: Template?) {
        template?.draw(height: height)
        for item in items {
            switch item {
            case .text(let text, let frame):
                text.draw(with: frame, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            case .picture(let image, let frame):
                image.draw(in: frame)
                if framesPicture { drawFrame(around: frame) }
            }
        }
        UIColor.label.setStroke()
        for (index, checkbox) in checkboxes.enumerated() {
            let outline = UIBezierPath(roundedRect: checkbox.box.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 6)
            outline.lineWidth = 3
            outline.stroke()
            if ticked.contains(index) { drawTick(in: checkbox.box) }
        }
    }

    private func drawFrame(around picture: CGRect) {
        UIColor.gray.setStroke()
        let frame = UIBezierPath(rect: picture.insetBy(dx: -1, dy: -1))  // outside, to cover nothing
        frame.lineWidth = 2
        frame.stroke()
    }

    private func drawTick(in box: CGRect) {
        let tick = UIBezierPath()
        let corners: [(CGFloat, CGFloat)] = [(0.22, 0.52), (0.42, 0.76), (0.80, 0.24)]
        for (index, corner) in corners.enumerated() {
            let point = CGPoint(x: box.minX + corner.0 * box.width, y: box.minY + corner.1 * box.height)
            if index == 0 { tick.move(to: point) } else { tick.addLine(to: point) }
        }
        tick.lineWidth = 5
        tick.lineCapStyle = .round
        tick.lineJoinStyle = .round
        tick.stroke()
    }
}
