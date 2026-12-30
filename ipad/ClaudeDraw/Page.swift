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
    /// Positions of the ticked checkboxes.
    var ticked: Set<Int> = []
    var isSent = false

    enum CodingKeys: String, CodingKey {
        case id, created, content, session, drawing, isSent
        case ticked = "tapped"  // its name in pages that are saved already
    }

    var hasMarks: Bool { !drawing.strokes.isEmpty || !ticked.isEmpty }
    var isUnsent: Bool { hasMarks && !isSent }
    var isUntouchedPaper: Bool { content == nil && !hasMarks }
}
