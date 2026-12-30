import Foundation

/// What the Mac sends. The Mac side is mac/connection.py.
enum Incoming: Equatable {
    case show(id: UUID, text: String, image: Data?)
    case status(String)
    case received(id: UUID)
    case snapshot(id: String)
}

extension Incoming: Decodable {
    private enum Keys: CodingKey { case type, id, text, image }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        switch try fields.decode(String.self, forKey: .type) {
        case "show":
            self = .show(
                id: try fields.decode(UUID.self, forKey: .id),
                text: try fields.decode(String.self, forKey: .text),
                image: try fields.decodeIfPresent(Data.self, forKey: .image)
            )
        case "status":
            self = .status(try fields.decode(String.self, forKey: .text))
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
    enum Kind: String, Encodable { case shown, drawing, snapshot }

    let type: Kind
    let id: String
    var image: Data?
    var page: Int?
    var onReply: Bool?
    var ticked: [String]?

    enum CodingKeys: String, CodingKey {
        case type, id, image, page, ticked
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
