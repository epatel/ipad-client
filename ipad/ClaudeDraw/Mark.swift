import UIKit

/// Something that Claude drew on a page, in page units. mac/marks.py makes these.
struct Mark: Codable, Equatable {
    enum Kind: String, Codable { case line, arrow, ellipse, rectangle, text }

    static let color = UIColor(red: 0.85, green: 0.33, blue: 0.13, alpha: 1)
    private static let lineWidth: CGFloat = 4

    let kind: Kind
    /// The course of a line or arrow, two opposite corners of a shape, or the start of a text.
    let points: [CGPoint]
    var text: String?

    func draw() {
        Self.color.setStroke()
        guard let first = points.first, let last = points.last else { return }
        let box = CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
                         width: abs(first.x - last.x), height: abs(first.y - last.y))
        switch kind {
        case .line: stroke(course)
        case .arrow:
            stroke(course)
            stroke(arrowhead)
        case .ellipse: stroke(UIBezierPath(ovalIn: box))
        case .rectangle: stroke(UIBezierPath(roundedRect: box, cornerRadius: 6))
        case .text: write(at: first)
        }
    }

    private func stroke(_ path: UIBezierPath) {
        path.lineWidth = Self.lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    /// Straight between two points, and a smooth curve when there are more.
    private var course: UIBezierPath {
        let path = UIBezierPath()
        path.move(to: points[0])
        for (point, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), controlPoint: point)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    private var arrowhead: UIBezierPath {
        let path = UIBezierPath()
        guard points.count > 1 else { return path }
        let tip = points[points.count - 1], before = points[points.count - 2]
        let direction = atan2(tip.y - before.y, tip.x - before.x)
        for (index, side) in [CGFloat(-0.5), 0, 0.5].enumerated() {
            let length: CGFloat = side == 0 ? 0 : 24
            let point = CGPoint(x: tip.x - length * cos(direction + side), y: tip.y - length * sin(direction + side))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func write(at start: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: Self.color,
        ]
        let room = CGRect(x: start.x, y: start.y, width: max(100, PageLayout.width - 20 - start.x), height: 2000)
        (text ?? "").draw(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil)
    }
}
