import UIKit

/// The lines that Claude can write: headings, bullets, checkboxes, code and plain text.
enum PageText {
    enum Line: Equatable {
        case heading(String), bullet(String), checkbox(String), code(String), text(String), empty
    }

    static let bodySize: CGFloat = 25

    static func lines(_ text: String) -> [Line] {
        var lines: [Line] = []
        var isCode = false
        for line in text.trimmingCharacters(in: .newlines).components(separatedBy: .newlines) {
            if line.hasPrefix("```") {
                isCode.toggle()
            } else if isCode {
                lines.append(.code(line))
            } else {
                lines.append(plain(line))
            }
        }
        return lines
    }

    private static func plain(_ line: String) -> Line {
        if line.allSatisfy(\.isWhitespace) { return .empty }
        let kinds: [(String, (String) -> Line)] = [
            ("# ", Line.heading), ("- ", Line.bullet), ("[ ] ", Line.checkbox),
        ]
        for (start, kind) in kinds where line.hasPrefix(start) {
            return kind(String(line.dropFirst(start.count)))
        }
        return .text(line)
    }

    static func heading(_ text: String) -> NSAttributedString {
        styled(text, size: 38, weight: .bold)
    }

    static func body(_ text: String) -> NSAttributedString {
        styled(text, size: bodySize, weight: .regular)
    }

    static func code(_ text: String) -> NSAttributedString {
        let font = UIFont.monospacedSystemFont(ofSize: 20, weight: .regular)
        return NSAttributedString(string: text.isEmpty ? " " : text, attributes: [.font: font, .foregroundColor: UIColor.label])
    }

    /// Applies **bold**, *italic* and `code`.
    private static func styled(_ text: String, size: CGFloat, weight: UIFont.Weight) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let parsed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            result.append(NSAttributedString(
                string: String(parsed[run.range].characters),
                attributes: [.font: font(intent, size: size, weight: weight), .foregroundColor: UIColor.label]
            ))
        }
        return result
    }

    private static func font(
        _ intent: InlinePresentationIntent, size: CGFloat, weight: UIFont.Weight
    ) -> UIFont {
        if intent.contains(.code) { return .monospacedSystemFont(ofSize: size * 0.9, weight: weight) }
        let font = UIFont.systemFont(ofSize: size, weight: intent.contains(.stronglyEmphasized) ? .bold : weight)
        guard intent.contains(.emphasized),
              let italic = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic))
        else { return font }
        return UIFont(descriptor: italic, size: size)
    }
}
