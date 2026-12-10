import Foundation

public enum ItemKind: String, Codable, CaseIterable, Sendable {
    case photo, video, document, scan
}

public enum ItemSource: String, Codable, Sendable {
    case picker, photoKit, files, camera, scanner, shareExtension, synthetic
}

public enum TagKind: String, Codable, CaseIterable, Sendable {
    /// An ordinary subject tag.
    case general
    /// A person entered by hand. Facial recognition is not part of this model.
    case person
}

public enum AlbumKind: String, Codable, Sendable {
    case album, event, smart
}

public enum DuplicatePolicy: String, Codable, Sendable {
    /// Same plaintext hash in the group: do not store a second original.
    case skip
    /// Store another item and point `duplicateOf` at the earlier one.
    case keepFlagged
}

public enum ItemField {
    public static let title = "title"
    public static let caption = "caption"
    public static let favorite = "favorite"
    public static let userDate = "userDate"
    public static let folderID = "folderID"
    public static let docType = "docType"
    public static let issuer = "issuer"
    public static let expires = "expires"
    public static let name = "name"
}

public enum MembershipSet {
    public static let tags = "tags"
    public static let audience = "audience"
    public static let albums = "albums"
    public static let places = "places"
}

public enum FieldValue: Equatable, Sendable {
    case string(String)
    case bool(Bool)
    case int(Int64)
    case date(DateSpec)
    case uuid(UUID)
    case null

    public var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var bool: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var date: DateSpec? {
        if case .date(let value) = self { return value }
        return nil
    }

    public var uuid: UUID? {
        if case .uuid(let value) = self { return value }
        return nil
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

extension FieldValue: Codable {
    private enum CodingKeys: String, CodingKey { case type, string, bool, int, date, uuid }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let value):
            try container.encode("string", forKey: .type)
            try container.encode(value, forKey: .string)
        case .bool(let value):
            try container.encode("bool", forKey: .type)
            try container.encode(value, forKey: .bool)
        case .int(let value):
            try container.encode("int", forKey: .type)
            try container.encode(value, forKey: .int)
        case .date(let value):
            try container.encode("date", forKey: .type)
            try container.encode(value, forKey: .date)
        case .uuid(let value):
            try container.encode("uuid", forKey: .type)
            try container.encode(value, forKey: .uuid)
        case .null:
            try container.encode("null", forKey: .type)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "string": self = .string(try container.decode(String.self, forKey: .string))
        case "bool": self = .bool(try container.decode(Bool.self, forKey: .bool))
        case "int": self = .int(try container.decode(Int64.self, forKey: .int))
        case "date": self = .date(try container.decode(DateSpec.self, forKey: .date))
        case "uuid": self = .uuid(try container.decode(UUID.self, forKey: .uuid))
        case "null": self = .null
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "unknown field value")
        }
    }
}

public struct ImportMetadata: Equatable, Sendable {
    public var captured: DateSpec?
    public var filenameDate: DateSpec?
    public var gpsLatitude: Double?
    public var gpsLongitude: Double?
    public var camera: String?
    public var lens: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var pageCount: Int?
    public var title: String?
    public var caption: String?
    public var suggestedTagNames: [String]
    public var documentType: String?
    public var issuer: String?
    public var expires: DateSpec?

    public init(captured: DateSpec? = nil, filenameDate: DateSpec? = nil, gpsLatitude: Double? = nil,
                gpsLongitude: Double? = nil, camera: String? = nil, lens: String? = nil,
                pixelWidth: Int? = nil, pixelHeight: Int? = nil, pageCount: Int? = nil,
                title: String? = nil, caption: String? = nil, suggestedTagNames: [String] = [],
                documentType: String? = nil, issuer: String? = nil, expires: DateSpec? = nil) {
        self.captured = captured
        self.filenameDate = filenameDate
        self.gpsLatitude = gpsLatitude
        self.gpsLongitude = gpsLongitude
        self.camera = camera
        self.lens = lens
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pageCount = pageCount
        self.title = title
        self.caption = caption
        self.suggestedTagNames = suggestedTagNames
        self.documentType = documentType
        self.issuer = issuer
        self.expires = expires
    }
}

/// 64-bit difference hash over a 9×8 grayscale buffer. Near-duplicates are flagged, never merged.
public enum DifferenceHash {
    public static let reviewThreshold = 10

    public static func hash(gray9x8 pixels: [UInt8]) -> UInt64 {
        precondition(pixels.count == 72, "dHash expects 9×8 grayscale samples")
        var bits: UInt64 = 0
        var bit = 0
        for row in 0..<8 {
            for column in 0..<8 {
                let left = pixels[row * 9 + column]
                let right = pixels[row * 9 + column + 1]
                if left > right { bits |= (1 << bit) }
                bit += 1
            }
        }
        return bits
    }

    public static func distance(_ lhs: UInt64, _ rhs: UInt64) -> Int {
        (lhs ^ rhs).nonzeroBitCount
    }

    public static func hex(_ value: UInt64) -> String {
        String(format: "%016llx", value)
    }

    public static func parse(_ hex: String) -> UInt64? {
        UInt64(hex, radix: 16)
    }
}
