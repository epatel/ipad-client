import SwiftUI
import UIKit

/// A background to draw on, in page units. It is not ink: the eraser leaves it alone.
/// The raw values are in saved pages, so do not change them.
enum Template: String, Codable, CaseIterable {
    case dots, grid, lines, phone, threePhones, tablet, browser, storyboard

    private static let step: CGFloat = 40
    private static let thin: CGFloat = 0.75
    private static let faint = UIColor.systemGray4  // paper to write on
    private static let clear = UIColor.systemGray2  // frames to draw in

    /// A page must still open when its template is gone from the app.
    init(from decoder: Decoder) throws {
        self = Template(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .grid
    }

    private struct Style {
        let name: String
        let symbol: String
        /// Gets the whole page.
        let draw: @MainActor (CGRect) -> Void
    }

    /// Every template must be in here.
    private static let styles: [Template: Style] = [
        .dots: Style(name: "Dots", symbol: "circle.grid.3x3") { drawDots(on: $0) },
        .grid: Style(name: "Grid", symbol: "squareshape.split.3x3") { drawGrid(on: $0) },
        .lines: Style(name: "Lines", symbol: "line.3.horizontal") { drawLines(on: $0) },
        .phone: Style(name: "Mobile", symbol: "iphone") { _ in
            drawPhone(CGRect(x: 269, y: 40, width: 462, height: 1000))
        },
        .threePhones: Style(name: "Three mobiles", symbol: "rectangle.split.3x1") { _ in
            for x in [CGFloat(30), 360, 690] { drawPhone(CGRect(x: x, y: 60, width: 280, height: 606)) }
        },
        .tablet: Style(name: "Tablet", symbol: "ipad") { _ in
            drawTablet(CGRect(x: 125, y: 40, width: 750, height: 1000))
        },
        .browser: Style(name: "Browser", symbol: "macwindow") { _ in
            drawBrowser(CGRect(x: 40, y: 40, width: 920, height: 720))
        },
        .storyboard: Style(name: "Storyboard", symbol: "rectangle.grid.2x2") { _ in drawStoryboard() },
    ]

    private var style: Style { Self.styles[self]! }
    var name: String { style.name }
    var symbol: String { style.symbol }

    /// Draws in the current graphics context, on a page of this height.
    @MainActor func draw(height: CGFloat) {
        style.draw(CGRect(x: 0, y: 0, width: PageLayout.width, height: height))
    }

    // MARK: Paper

    private static func drawDots(on page: CGRect) {
        let radius: CGFloat = 1.5
        let dots = UIBezierPath()
        for y in stride(from: step, to: page.maxY, by: step) {
            for x in stride(from: step, to: page.maxX, by: step) {
                dots.append(UIBezierPath(ovalIn: CGRect(x: x, y: y, width: 0, height: 0).insetBy(dx: -radius, dy: -radius)))
            }
        }
        clear.setFill()
        dots.fill()
    }

    private static func drawGrid(on page: CGRect) {
        let grid = UIBezierPath()
        for x in stride(from: step, to: page.maxX, by: step) {
            grid.addSegment(CGPoint(x: x, y: 0), CGPoint(x: x, y: page.maxY))
        }
        for y in stride(from: step, to: page.maxY, by: step) {
            grid.addSegment(CGPoint(x: 0, y: y), CGPoint(x: page.maxX, y: y))
        }
        grid.stroke(faint, width: thin)
    }

    private static func drawLines(on page: CGRect) {
        let lines = UIBezierPath()
        for y in stride(from: CGFloat(120), to: page.maxY, by: 60) {
            lines.addSegment(CGPoint(x: 40, y: y), CGPoint(x: page.maxX - 40, y: y))
        }
        lines.stroke(faint, width: thin)
    }

    // MARK: Frames
    // They end above 1080, because the pen tools cover what is below that on an upright iPad.

    private static func drawPhone(_ frame: CGRect) {
        let unit = frame.width / 100
        let outline = UIBezierPath(roundedRect: frame, cornerRadius: 13 * unit)
        outline.append(pill(in: frame, y: 3 * unit, width: 28 * unit, height: 7 * unit))  // camera
        outline.append(pill(in: frame, y: frame.height - 4 * unit, width: 34 * unit, height: 1.2 * unit))  // home bar
        outline.stroke(clear, width: 3)
    }

    private static func drawTablet(_ frame: CGRect) {
        let outline = UIBezierPath(roundedRect: frame, cornerRadius: 44)
        outline.append(UIBezierPath(roundedRect: frame.insetBy(dx: 28, dy: 28), cornerRadius: 18))
        outline.stroke(clear, width: 3)
    }

    private static func drawBrowser(_ frame: CGRect) {
        let bar: CGFloat = 64
        let outline = UIBezierPath(roundedRect: frame, cornerRadius: 16)
        outline.addSegment(CGPoint(x: frame.minX, y: frame.minY + bar), CGPoint(x: frame.maxX, y: frame.minY + bar))
        for x in [CGFloat(22), 50, 78] {
            outline.append(UIBezierPath(ovalIn: CGRect(x: frame.minX + x, y: frame.minY + 23, width: 18, height: 18)))
        }
        let address = CGRect(x: frame.minX + 130, y: frame.minY + 13, width: frame.width - 160, height: 38)
        outline.append(UIBezierPath(roundedRect: address, cornerRadius: 19))
        outline.stroke(clear, width: 3)
    }

    private static func drawStoryboard() {
        let boxes = UIBezierPath(), lines = UIBezierPath()
        for row in 0..<3 {
            for x in [CGFloat(50), 520] {
                let box = CGRect(x: x, y: 40 + CGFloat(row) * 350, width: 430, height: 242)
                boxes.append(UIBezierPath(rect: box))
                for y in [box.maxY + 40, box.maxY + 80] {
                    lines.addSegment(CGPoint(x: box.minX, y: y), CGPoint(x: box.maxX, y: y))
                }
            }
        }
        boxes.stroke(clear, width: 1.5)
        lines.stroke(faint, width: thin)
    }

    private static func pill(in frame: CGRect, y: CGFloat, width: CGFloat, height: CGFloat) -> UIBezierPath {
        let place = CGRect(x: frame.midX - width / 2, y: frame.minY + y, width: width, height: height)
        return UIBezierPath(roundedRect: place, cornerRadius: height / 2)
    }
}

private extension UIBezierPath {
    func addSegment(_ start: CGPoint, _ end: CGPoint) {
        move(to: start)
        addLine(to: end)
    }

    func stroke(_ color: UIColor, width: CGFloat) {
        color.setStroke()
        lineWidth = width
        stroke()
    }
}

/// Chooses the background of the page on screen.
struct TemplateMenu: View {
    @ObservedObject var notebook: Notebook

    var body: some View {
        Menu("Template", systemImage: "squareshape.split.3x3") {
            Picker("Template", selection: Binding(get: { notebook.current.template }, set: notebook.use)) {
                Label("Blank", systemImage: "doc").tag(Template?.none)
                ForEach(Template.allCases, id: \.self) { template in
                    Label(template.name, systemImage: template.symbol).tag(Template?.some(template))
                }
            }
        }
    }
}
