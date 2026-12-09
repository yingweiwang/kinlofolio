import Foundation

public enum LibrarySort: String, Codable, Sendable {
    /// Capture or user date, newest first. This is the date the photo was taken when one is known.
    case dateDescending
    /// Capture or user date, oldest first.
    case dateAscending
    case title
    /// Import time, newest first.
    case added
    /// Last metadata change, newest first. Derived files do not move this.
    case edited
}

public enum DateQualityFilter: String, Codable, Sendable {
    case any
    /// The only known date is the import instant.
    case undated
    /// Coarse, uncertain, filename or import dates.
    case needsReview
}

public struct DateConstraint: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable {
        case overlaps, within, contains, near
    }

    public var mode: Mode
    public var startMicros: Int64
    public var endMicros: Int64
    /// Used by `.near`. Defaults to seven days on each side.
    public var nearMicros: Int64

    public init(mode: Mode, startMicros: Int64, endMicros: Int64, nearMicros: Int64 = 7 * CivilCalendar.microsPerDay) {
        self.mode = mode
        self.startMicros = startMicros
        self.endMicros = endMicros
        self.nearMicros = nearMicros
    }

    public var queryStart: Int64 { mode == .near ? startMicros - nearMicros : startMicros }
    public var queryEnd: Int64 { mode == .near ? endMicros + nearMicros : endMicros }

    public func matches(start: Int64?, end: Int64?) -> Bool {
        guard let start, let end else { return false }
        switch mode {
        case .overlaps, .near:
            return start < queryEnd && end > queryStart
        case .within:
            return start >= startMicros && end <= endMicros
        case .contains:
            return start <= startMicros && end >= endMicros
        }
    }
}

public struct SortCursor: Codable, Equatable, Sendable {
    public var sortKey: Int64
    public var id: UUID
    /// Second key for sorts that need one, such as the logical clock of `.edited`.
    public var tie: Int64

    public init(sortKey: Int64, id: UUID, tie: Int64 = 0) {
        self.sortKey = sortKey
        self.id = id
        self.tie = tie
    }

    private enum CodingKeys: String, CodingKey { case sortKey, id, tie }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sortKey = try container.decode(Int64.self, forKey: .sortKey)
        id = try container.decode(UUID.self, forKey: .id)
        tie = try container.decodeIfPresent(Int64.self, forKey: .tie) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sortKey, forKey: .sortKey)
        try container.encode(id, forKey: .id)
        try container.encode(tie, forKey: .tie)
    }
}

/// Combined filter. Text, kinds, dates, tags, albums, places and folders are AND-ed.
public struct LibraryQuery: Codable, Equatable, Sendable {
    public var text: String?
    public var kinds: [ItemKind]
    public var date: DateConstraint?
    public var dateQuality: DateQualityFilter
    public var tagAll: [UUID]
    public var tagAny: [UUID]
    public var tagNone: [UUID]
    public var albumID: UUID?
    public var placeID: UUID?
    public var folderID: UUID?
    public var favoriteOnly: Bool
    public var deletedOnly: Bool
    public var sort: LibrarySort
    public var limit: Int
    public var cursor: SortCursor?

    public init(text: String? = nil, kinds: [ItemKind] = [], date: DateConstraint? = nil,
                dateQuality: DateQualityFilter = .any, tagAll: [UUID] = [], tagAny: [UUID] = [],
                tagNone: [UUID] = [], albumID: UUID? = nil, placeID: UUID? = nil, folderID: UUID? = nil,
                favoriteOnly: Bool = false, deletedOnly: Bool = false, sort: LibrarySort = .dateDescending,
                limit: Int = 200, cursor: SortCursor? = nil) {
        self.text = text
        self.kinds = kinds
        self.date = date
        self.dateQuality = dateQuality
        self.tagAll = tagAll
        self.tagAny = tagAny
        self.tagNone = tagNone
        self.albumID = albumID
        self.placeID = placeID
        self.folderID = folderID
        self.favoriteOnly = favoriteOnly
        self.deletedOnly = deletedOnly
        self.sort = sort
        self.limit = limit
        self.cursor = cursor
    }
}

public struct MatchableItem: Equatable, Sendable {
    public var id: UUID
    public var kind: ItemKind
    public var visible: Bool
    public var sortKey: Int64
    public var createdWall: Int64
    public var title: String?
    public var dateStart: Int64?
    public var dateEnd: Int64?
    public var dateOrigin: DateOrigin?
    public var needsDateReview: Bool
    public var favorite: Bool
    public var folderID: UUID?
    public var tagIDs: Set<UUID>
    public var albumIDs: Set<UUID>
    public var placeIDs: Set<UUID>
    public var searchBody: String

    public init(id: UUID, kind: ItemKind, visible: Bool, sortKey: Int64, createdWall: Int64, title: String?,
                dateStart: Int64?, dateEnd: Int64?, dateOrigin: DateOrigin?, needsDateReview: Bool,
                favorite: Bool, folderID: UUID?, tagIDs: Set<UUID>, albumIDs: Set<UUID>, placeIDs: Set<UUID>,
                searchBody: String) {
        self.id = id
        self.kind = kind
        self.visible = visible
        self.sortKey = sortKey
        self.createdWall = createdWall
        self.title = title
        self.dateStart = dateStart
        self.dateEnd = dateEnd
        self.dateOrigin = dateOrigin
        self.needsDateReview = needsDateReview
        self.favorite = favorite
        self.folderID = folderID
        self.tagIDs = tagIDs
        self.albumIDs = albumIDs
        self.placeIDs = placeIDs
        self.searchBody = searchBody
    }
}

extension LibraryQuery {
    /// In-memory predicate used to check the SQL compiler. Ignores limit, cursor and sort.
    public func matches(_ item: MatchableItem) -> Bool {
        if deletedOnly {
            if item.visible { return false }
        } else if !item.visible {
            return false
        }
        if !kinds.isEmpty && !kinds.contains(item.kind) { return false }
        if favoriteOnly && !item.favorite { return false }
        if let folderID, item.folderID != folderID { return false }
        if let albumID, !item.albumIDs.contains(albumID) { return false }
        if let placeID, !item.placeIDs.contains(placeID) { return false }
        if !tagAll.allSatisfy({ item.tagIDs.contains($0) }) { return false }
        if !tagAny.isEmpty && tagAny.allSatisfy({ !item.tagIDs.contains($0) }) { return false }
        if tagNone.contains(where: { item.tagIDs.contains($0) }) { return false }
        switch dateQuality {
        case .any: break
        case .undated:
            if item.dateOrigin != .importTime { return false }
        case .needsReview:
            if !item.needsDateReview { return false }
        }
        if let date, !date.matches(start: item.dateStart, end: item.dateEnd) { return false }
        if let text, let expression = SearchText.matchExpression(text), !expression.isEmpty {
            if !SearchText.matches(indexedBody: item.searchBody, query: text) { return false }
        }
        return true
    }
}
