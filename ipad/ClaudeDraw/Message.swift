import Foundation

/// What the Mac sends. The Mac side is mac/connection.py.
enum Incoming: Equatable {
    case show(id: UUID, text: String, image: Data?, group: PageGroup? = nil)
    case draw(id: UUID, page: UUID, marks: [Mark], replace: Bool)
    case browse(id: UUID, url: URL, ports: [Int])
    case status(String)
    case activity([ActivityStep], isWaiting: Bool, question: Question?)
    case received(id: UUID)
    case snapshot(id: String)
}

/// The age instead of a time, because the clocks of Mac and iPad can differ.
struct ActivityStep: Decodable, Equatable {
    let text: String
    let age: TimeInterval
}

extension Incoming: Decodable {
    private enum Keys: String, CodingKey {
        case type, id, text, image, marks, replace, url, ports, steps, waiting, question, group
        case page = "page_id"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        switch try fields.decode(String.self, forKey: .type) {
        case "show":
            self = .show(
                id: try fields.decode(UUID.self, forKey: .id),
                text: try fields.decode(String.self, forKey: .text),
                image: try fields.decodeIfPresent(Data.self, forKey: .image),
                group: try fields.decodeIfPresent(PageGroup.self, forKey: .group)
            )
        case "draw":
            self = .draw(
                id: try fields.decode(UUID.self, forKey: .id),
                page: try fields.decode(UUID.self, forKey: .page),
                marks: try fields.decode([Mark].self, forKey: .marks),
                replace: try fields.decode(Bool.self, forKey: .replace)
            )
        case "browse":
            self = .browse(
                id: try fields.decode(UUID.self, forKey: .id),
                url: try fields.decode(URL.self, forKey: .url),
                ports: try fields.decode([Int].self, forKey: .ports)
            )
        case "status":
            self = .status(try fields.decode(String.self, forKey: .text))
        case "activity":
            self = .activity(
                try fields.decode([ActivityStep].self, forKey: .steps),
                isWaiting: try fields.decode(Bool.self, forKey: .waiting),
                question: try fields.decodeIfPresent(Question.self, forKey: .question)
            )
        case "received":
            self = .received(id: try fields.decode(UUID.self, forKey: .id))
        case "snapshot":
            self = .snapshot(id: try fields.decode(String.self, forKey: .id))
        case let type:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: fields, debugDescription: "unknown message \(type)")
        }
    }
}

/// What the app sends. Absent values are left out of the JSON.
struct Outgoing: Encodable {
    enum Kind: String, Encodable { case hello, tunnel, shown, drawing, snapshot }

    let type: Kind
    var id: String?
    var port: Int?
    var missing: Bool?
    var image: Data?
    var page: Int?
    var onReply: Bool?
    var ticked: [String]?
    var pageID: UUID?
    /// The part of the page in the picture.
    var top: Double?
    var height: Double?
    var capturedFrom: String?
    var group: PageGroup?

    enum CodingKeys: String, CodingKey {
        case type, id, port, missing, image, page, ticked, top, height, group
        case pageID = "page_id"
        case capturedFrom = "captured_from"
        case onReply = "on_reply"
    }
}

/// Each message is JSON after its size, in 4 bytes with the highest first.
enum Frame {
    static let header = 4

    static func pack(_ message: Outgoing) throws -> Data {
        let body = try JSONEncoder().encode(message)
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }

    static func size(_ header: Data) -> Int {
        header.reduce(0) { $0 << 8 | Int($1) }
    }
}
