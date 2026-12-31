import Foundation
import PencilKit

/// The place of a page among pages that were sent together, in either direction.
struct PageGroup: Codable, Equatable {
    let id: UUID
    let index: Int  // from 1
    let count: Int
}

/// A sheet to draw on. A page from Claude also has a text or a picture under the ink.
struct Page: Codable, Identifiable {
    struct Content: Codable, Equatable {
        var text: String
        var image: Data?
    }

    struct Note: Codable, Identifiable {
        let id: UUID
        let marks: [Mark]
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
    /// What Claude drew: the id of its message, and the marks.
    var notes: [Note]?
    var hidesNotes: Bool?
    /// The address, if this is a capture of a web page.
    var capturedFrom: String?
    var template: Template?
    /// Set if Claude sent it together with other pages.
    var group: PageGroup?

    enum CodingKeys: String, CodingKey {
        case id, created, content, session, drawing, isSent, notes, hidesNotes, capturedFrom, template, group
        case ticked = "tapped"  // its name in pages that are saved already
    }

    var hasMarks: Bool { !drawing.strokes.isEmpty || !ticked.isEmpty }
    /// A capture can be sent as it is.
    var isUnsent: Bool { (hasMarks || capturedFrom != nil) && !isSent }
    var visibleMarks: [Mark] { hidesNotes == true ? [] : (notes ?? []).flatMap(\.marks) }
    var isUntouchedPaper: Bool { content == nil && !hasMarks && notes == nil && template == nil }
}
