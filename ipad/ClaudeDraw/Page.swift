import Foundation
import PencilKit

/// A sheet to draw on. A page from Claude also has a text or a picture under the ink.
struct Page: Codable, Identifiable {
    struct Content: Codable, Equatable {
        var text: String
        var image: Data?
    }

    var id = UUID()
    var created = Date()
    var content: Content?
    /// The Claude session that Send goes to.
    var session: String?
    var drawing = PKDrawing()
    /// Checkboxes ticked with a finger. Ink in a box also ticks it: see PageLayout.
    var tapped: Set<Int> = []
    var isSent = false

    var hasMarks: Bool { !drawing.strokes.isEmpty || !tapped.isEmpty }
    var isUnsent: Bool { hasMarks && !isSent }
    var isUntouchedPaper: Bool { content == nil && !hasMarks }
}
