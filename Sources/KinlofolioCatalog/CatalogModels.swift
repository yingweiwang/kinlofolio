import Foundation
import KinlofolioLibrary

public struct ItemSummary: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: ItemKind
    public var title: String?
    public var caption: String?
    public var filename: String?
    public var favorite: Bool
    public var visible: Bool
    public var deletionConflict: Bool
    public var dateText: String
    public var dateOrigin: DateOrigin?
    public var needsDateReview: Bool
    public var sortKey: Int64
    public var createdWall: Int64
    public var thumbnailPath: String?
    public var screenPath: String?
    public var originalPath: String?
    public var mime: String
    public var byteCount: Int64
    public var tagNames: [String]
    public var personNames: [String]
    public var placeNames: [String]
    public var albumNames: [String]
    public var folderID: UUID?
    public var duplicateOf: UUID?
    public var pageCount: Int?
    public var ocrState: String
    public var editedWall: Int64
    public var editedLogical: Int32

    public init(id: UUID, kind: ItemKind, title: String?, caption: String?, filename: String?, favorite: Bool,
                visible: Bool, deletionConflict: Bool, dateText: String, dateOrigin: DateOrigin?,
                needsDateReview: Bool, sortKey: Int64, createdWall: Int64, thumbnailPath: String?,
                screenPath: String?, originalPath: String?, mime: String, byteCount: Int64, tagNames: [String],
                personNames: [String], placeNames: [String], albumNames: [String], folderID: UUID?,
                duplicateOf: UUID?, pageCount: Int?, ocrState: String, editedWall: Int64 = 0,
                editedLogical: Int32 = 0) {
        self.id = id
        self.kind = kind
        self.title = title
        self.caption = caption
        self.filename = filename
        self.favorite = favorite
        self.visible = visible
        self.deletionConflict = deletionConflict
        self.dateText = dateText
        self.dateOrigin = dateOrigin
        self.needsDateReview = needsDateReview
        self.sortKey = sortKey
        self.createdWall = createdWall
        self.thumbnailPath = thumbnailPath
        self.screenPath = screenPath
        self.originalPath = originalPath
        self.mime = mime
        self.byteCount = byteCount
        self.tagNames = tagNames
        self.personNames = personNames
        self.placeNames = placeNames
        self.albumNames = albumNames
        self.folderID = folderID
        self.duplicateOf = duplicateOf
        self.pageCount = pageCount
        self.ocrState = ocrState
        self.editedWall = editedWall
        self.editedLogical = editedLogical
    }
}

public struct VersionRecord: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var versionNo: Int
    public var parentIDs: [UUID]
    public var byteCount: Int64
    public var mime: String
    public var filename: String?
    public var sha256Hex: String
    public var isHead: Bool
    public var relativePath: String

    public init(id: UUID, versionNo: Int, parentIDs: [UUID], byteCount: Int64, mime: String, filename: String?,
                sha256Hex: String, isHead: Bool, relativePath: String) {
        self.id = id
        self.versionNo = versionNo
        self.parentIDs = parentIDs
        self.byteCount = byteCount
        self.mime = mime
        self.filename = filename
        self.sha256Hex = sha256Hex
        self.isHead = isHead
        self.relativePath = relativePath
    }
}

public struct ItemDetail: Equatable, Sendable {
    public var summary: ItemSummary
    public var userDate: DateSpec?
    public var capturedDate: DateSpec?
    public var filenameDate: DateSpec?
    public var effectiveDate: DateSpec?
    public var fileDate: DateSpec?
    public var audienceIDs: Set<UUID>
    public var dateConflicts: [DateSpec]
    public var titleConflicts: [String]
    public var tags: [TagRecord]
    public var suggestedTags: [String]
    public var ocrText: String?
    public var versions: [VersionRecord]
    public var folderName: String?
    public var documentType: String?
    public var issuer: String?
    public var expires: DateSpec?
    public var gpsLatitude: Double?
    public var gpsLongitude: Double?
    public var camera: String?
    public var lens: String?
    public var sha256Hex: String
    public var places: [PlaceRecord]
    public var width: Int?
    public var height: Int?

    public init(summary: ItemSummary, userDate: DateSpec?, capturedDate: DateSpec?, filenameDate: DateSpec?,
                effectiveDate: DateSpec?, dateConflicts: [DateSpec], titleConflicts: [String], tags: [TagRecord],
                suggestedTags: [String], ocrText: String?, versions: [VersionRecord], folderName: String?,
                documentType: String?, issuer: String?, expires: DateSpec?, gpsLatitude: Double?,
                gpsLongitude: Double?, camera: String?, lens: String?, sha256Hex: String, places: [PlaceRecord],
                width: Int?, height: Int?, fileDate: DateSpec? = nil, audienceIDs: Set<UUID> = []) {
        self.summary = summary
        self.userDate = userDate
        self.capturedDate = capturedDate
        self.filenameDate = filenameDate
        self.effectiveDate = effectiveDate
        self.fileDate = fileDate
        self.audienceIDs = audienceIDs
        self.dateConflicts = dateConflicts
        self.titleConflicts = titleConflicts
        self.tags = tags
        self.suggestedTags = suggestedTags
        self.ocrText = ocrText
        self.versions = versions
        self.folderName = folderName
        self.documentType = documentType
        self.issuer = issuer
        self.expires = expires
        self.gpsLatitude = gpsLatitude
        self.gpsLongitude = gpsLongitude
        self.camera = camera
        self.lens = lens
        self.sha256Hex = sha256Hex
        self.places = places
        self.width = width
        self.height = height
    }
}

public struct TagRecord: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: TagKind
    public var displayName: String
    public var useCount: Int
    public init(id: UUID, kind: TagKind, displayName: String, useCount: Int) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.useCount = useCount
    }
}

public struct AlbumRecord: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: AlbumKind
    public var count: Int
    public init(id: UUID, name: String, kind: AlbumKind, count: Int) {
        self.id = id
        self.name = name
        self.kind = kind
        self.count = count
    }
}

public struct PlaceRecord: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var latitude: Double?
    public var longitude: Double?
    public var count: Int
    public init(id: UUID, name: String, latitude: Double?, longitude: Double?, count: Int) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.count = count
    }
}

public struct FolderRecord: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var parentID: UUID?
    public var count: Int
    public init(id: UUID, name: String, parentID: UUID?, count: Int) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.count = count
    }
}

public struct TimelineBucket: Equatable, Sendable {
    public var year: Int
    public var month: Int
    public var count: Int
    public init(year: Int, month: Int, count: Int) {
        self.year = year
        self.month = month
        self.count = count
    }
}

public struct NearDuplicate: Equatable, Sendable {
    public var itemID: UUID
    public var distance: Int
    public init(itemID: UUID, distance: Int) {
        self.itemID = itemID
        self.distance = distance
    }
}

public struct SavedSearchRecord: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var query: LibraryQuery
    public init(id: UUID, name: String, query: LibraryQuery) {
        self.id = id
        self.name = name
        self.query = query
    }
}

public struct ImportRequest: Sendable {
    public var original: Data
    public var mime: String
    public var filename: String?
    public var kind: ItemKind
    public var source: ItemSource
    public var sourceRef: String?
    public var thumbnail: Data?
    public var screen: Data?
    public var metadata: ImportMetadata
    public var duplicatePolicy: DuplicatePolicy
    public var dHash: UInt64?
    public var persistBytes: Bool
    public var tags: [(name: String, kind: TagKind)]

    public init(original: Data, mime: String, filename: String? = nil, kind: ItemKind, source: ItemSource,
                sourceRef: String? = nil, thumbnail: Data? = nil, screen: Data? = nil,
                metadata: ImportMetadata = ImportMetadata(), duplicatePolicy: DuplicatePolicy = .skip,
                dHash: UInt64? = nil, persistBytes: Bool = true, tags: [(name: String, kind: TagKind)] = []) {
        self.original = original
        self.mime = mime
        self.filename = filename
        self.kind = kind
        self.source = source
        self.sourceRef = sourceRef
        self.thumbnail = thumbnail
        self.screen = screen
        self.metadata = metadata
        self.duplicatePolicy = duplicatePolicy
        self.dHash = dHash
        self.persistBytes = persistBytes
        self.tags = tags
    }
}

public enum ImportResult: Equatable, Sendable {
    case imported(UUID)
    case exactDuplicate(existing: UUID)
}
