import Foundation
import KinlofolioCore

public enum LibrarySchema {
    public static let version = 1
    /// Plain SQLite schema. SQLCipher can wrap this file later without a table rewrite.
    public static let format = "kinlofolio-catalog-1"
}

public enum EntityType: String, Codable, Sendable {
    case item, tag, album, place, folder
}

public struct TagLink: Codable, Equatable, Sendable {
    public var tagID: UUID
    public var addTag: UUID
    public init(tagID: UUID, addTag: UUID) {
        self.tagID = tagID
        self.addTag = addTag
    }
}

public struct CreateItem: Codable, Equatable, Sendable {
    public var kind: ItemKind
    public var source: ItemSource
    public var sourceRef: String?
    public var filename: String?
    public var mime: String
    public var byteCount: Int64
    public var sha256Hex: String
    public var blobID: UUID
    public var width: Int?
    public var height: Int?
    public var pageCount: Int?
    public var captured: DateSpec?
    public var filenameDate: DateSpec?
    public var importDate: DateSpec
    public var gpsLatitude: Double?
    public var gpsLongitude: Double?
    public var camera: String?
    public var lens: String?
    public var title: String?
    public var caption: String?
    public var documentType: String?
    public var issuer: String?
    public var expires: DateSpec?
    public var tags: [TagLink]
    public var suggestedTagNames: [String]
    public var duplicateOf: UUID?

    public init(kind: ItemKind, source: ItemSource, sourceRef: String? = nil, filename: String? = nil,
                mime: String, byteCount: Int64, sha256Hex: String, blobID: UUID, width: Int? = nil,
                height: Int? = nil, pageCount: Int? = nil, captured: DateSpec? = nil,
                filenameDate: DateSpec? = nil, importDate: DateSpec, gpsLatitude: Double? = nil,
                gpsLongitude: Double? = nil, camera: String? = nil, lens: String? = nil,
                title: String? = nil, caption: String? = nil, documentType: String? = nil,
                issuer: String? = nil, expires: DateSpec? = nil, tags: [TagLink] = [],
                suggestedTagNames: [String] = [], duplicateOf: UUID? = nil) {
        self.kind = kind
        self.source = source
        self.sourceRef = sourceRef
        self.filename = filename
        self.mime = mime
        self.byteCount = byteCount
        self.sha256Hex = sha256Hex
        self.blobID = blobID
        self.width = width
        self.height = height
        self.pageCount = pageCount
        self.captured = captured
        self.filenameDate = filenameDate
        self.importDate = importDate
        self.gpsLatitude = gpsLatitude
        self.gpsLongitude = gpsLongitude
        self.camera = camera
        self.lens = lens
        self.title = title
        self.caption = caption
        self.documentType = documentType
        self.issuer = issuer
        self.expires = expires
        self.tags = tags
        self.suggestedTagNames = suggestedTagNames
        self.duplicateOf = duplicateOf
    }
}

public struct FileVersion: Codable, Equatable, Sendable {
    public var fileID: UUID
    public var versionNo: Int
    public var parentIDs: [UUID]
    public var blobID: UUID
    public var sha256Hex: String
    public var byteCount: Int64
    public var mime: String
    public var filename: String?
    public var role: String

    public init(fileID: UUID, versionNo: Int, parentIDs: [UUID], blobID: UUID, sha256Hex: String,
                byteCount: Int64, mime: String, filename: String? = nil, role: String) {
        self.fileID = fileID
        self.versionNo = versionNo
        self.parentIDs = parentIDs
        self.blobID = blobID
        self.sha256Hex = sha256Hex
        self.byteCount = byteCount
        self.mime = mime
        self.filename = filename
        self.role = role
    }
}

public enum OperationAction: Equatable, Sendable {
    case createItem(CreateItem)
    case setField(field: String, value: FieldValue, observed: [ClockStamp], observedLiveness: [ClockStamp])
    case addToSet(set: String, element: UUID, addTag: UUID, region: NormalizedRect?)
    case removeFromSet(set: String, element: UUID, observedAddTags: [UUID])
    case writeLiveness(LivenessValue, observed: [ClockStamp])
    case createTag(kind: TagKind, displayName: String, normalizedName: String)
    case createAlbum(name: String, kind: AlbumKind)
    case createPlace(name: String, latitude: Double?, longitude: Double?)
    case createFolder(name: String, parentID: UUID?)
    case setFolderParent(UUID?)
    case addFile(FileVersion)
}

extension OperationAction: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, item, field, value, observed, observedLiveness, set, element, addTag, region
        case observedAddTags, liveness, kind, displayName, normalizedName, name, latitude, longitude
        case parentID, file, albumKind
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .createItem(let item):
            try container.encode("createItem", forKey: .type)
            try container.encode(item, forKey: .item)
        case .setField(let field, let value, let observed, let observedLiveness):
            try container.encode("setField", forKey: .type)
            try container.encode(field, forKey: .field)
            try container.encode(value, forKey: .value)
            try container.encode(observed, forKey: .observed)
            try container.encode(observedLiveness, forKey: .observedLiveness)
        case .addToSet(let set, let element, let addTag, let region):
            try container.encode("addToSet", forKey: .type)
            try container.encode(set, forKey: .set)
            try container.encode(element, forKey: .element)
            try container.encode(addTag, forKey: .addTag)
            try container.encodeIfPresent(region, forKey: .region)
        case .removeFromSet(let set, let element, let observedAddTags):
            try container.encode("removeFromSet", forKey: .type)
            try container.encode(set, forKey: .set)
            try container.encode(element, forKey: .element)
            try container.encode(observedAddTags, forKey: .observedAddTags)
        case .writeLiveness(let value, let observed):
            try container.encode("writeLiveness", forKey: .type)
            try container.encode(value, forKey: .liveness)
            try container.encode(observed, forKey: .observed)
        case .createTag(let kind, let displayName, let normalizedName):
            try container.encode("createTag", forKey: .type)
            try container.encode(kind, forKey: .kind)
            try container.encode(displayName, forKey: .displayName)
            try container.encode(normalizedName, forKey: .normalizedName)
        case .createAlbum(let name, let kind):
            try container.encode("createAlbum", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encode(kind, forKey: .albumKind)
        case .createPlace(let name, let latitude, let longitude):
            try container.encode("createPlace", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(latitude, forKey: .latitude)
            try container.encodeIfPresent(longitude, forKey: .longitude)
        case .createFolder(let name, let parentID):
            try container.encode("createFolder", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(parentID, forKey: .parentID)
        case .setFolderParent(let parentID):
            try container.encode("setFolderParent", forKey: .type)
            try container.encodeIfPresent(parentID, forKey: .parentID)
        case .addFile(let file):
            try container.encode("addFile", forKey: .type)
            try container.encode(file, forKey: .file)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "createItem":
            self = .createItem(try container.decode(CreateItem.self, forKey: .item))
        case "setField":
            self = .setField(field: try container.decode(String.self, forKey: .field),
                             value: try container.decode(FieldValue.self, forKey: .value),
                             observed: try container.decode([ClockStamp].self, forKey: .observed),
                             observedLiveness: try container.decode([ClockStamp].self, forKey: .observedLiveness))
        case "addToSet":
            self = .addToSet(set: try container.decode(String.self, forKey: .set),
                             element: try container.decode(UUID.self, forKey: .element),
                             addTag: try container.decode(UUID.self, forKey: .addTag),
                             region: try container.decodeIfPresent(NormalizedRect.self, forKey: .region))
        case "removeFromSet":
            self = .removeFromSet(set: try container.decode(String.self, forKey: .set),
                                  element: try container.decode(UUID.self, forKey: .element),
                                  observedAddTags: try container.decode([UUID].self, forKey: .observedAddTags))
        case "writeLiveness":
            self = .writeLiveness(try container.decode(LivenessValue.self, forKey: .liveness),
                                  observed: try container.decode([ClockStamp].self, forKey: .observed))
        case "createTag":
            self = .createTag(kind: try container.decode(TagKind.self, forKey: .kind),
                              displayName: try container.decode(String.self, forKey: .displayName),
                              normalizedName: try container.decode(String.self, forKey: .normalizedName))
        case "createAlbum":
            self = .createAlbum(name: try container.decode(String.self, forKey: .name),
                                kind: try container.decode(AlbumKind.self, forKey: .albumKind))
        case "createPlace":
            self = .createPlace(name: try container.decode(String.self, forKey: .name),
                                latitude: try container.decodeIfPresent(Double.self, forKey: .latitude),
                                longitude: try container.decodeIfPresent(Double.self, forKey: .longitude))
        case "createFolder":
            self = .createFolder(name: try container.decode(String.self, forKey: .name),
                                 parentID: try container.decodeIfPresent(UUID.self, forKey: .parentID))
        case "setFolderParent":
            self = .setFolderParent(try container.decodeIfPresent(UUID.self, forKey: .parentID))
        case "addFile":
            self = .addFile(try container.decode(FileVersion.self, forKey: .file))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "unknown action")
        }
    }
}

public struct LibraryOperation: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var id: UUID
    public var groupID: UUID
    public var deviceID: UUID
    public var deviceSeq: Int64
    public var batchID: UUID?
    public var hlc: ClockStamp
    public var entityType: EntityType
    public var entityID: UUID
    public var action: OperationAction

    public init(schemaVersion: Int = LibrarySchema.version, id: UUID, groupID: UUID, deviceID: UUID,
                deviceSeq: Int64, batchID: UUID? = nil, hlc: ClockStamp, entityType: EntityType,
                entityID: UUID, action: OperationAction) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.groupID = groupID
        self.deviceID = deviceID
        self.deviceSeq = deviceSeq
        self.batchID = batchID
        self.hlc = hlc
        self.entityType = entityType
        self.entityID = entityID
        self.action = action
    }

    /// The identity a future sync layer can hand to `DeliveryLedger` without renaming fields.
    public var logicalMessageID: LogicalMessageID {
        LogicalMessageID(groupID: groupID, senderDeviceID: deviceID, messageID: id)
    }
}

public enum OperationJSON {
    public static func data(_ operation: LibraryOperation) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(operation)
    }

    public static func operation(_ data: Data) throws -> LibraryOperation {
        try JSONDecoder().decode(LibraryOperation.self, from: data)
    }
}
