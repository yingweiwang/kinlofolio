import Foundation
import KinlofolioLibrary

extension Catalog {
    public func search(_ query: LibraryQuery) throws -> [ItemSummary] {
        try search(query, matchingTagIDs: [])
    }

    public func search(_ query: LibraryQuery, matchingTagIDs: [UUID]) throws -> [ItemSummary] {
        let compiled = try compile(query, limited: true, matchingTagIDs: matchingTagIDs)
        let ids = try itemIDs("SELECT item.id FROM \(compiled.from) WHERE \(compiled.whereSQL) \(compiled.order) \(compiled.limit)", compiled.bindings)
        return try summaries(ids)
    }

    public func count(_ query: LibraryQuery) throws -> Int {
        let compiled = try compile(query, limited: false)
        return Int(try db.int("SELECT COUNT(*) FROM \(compiled.from) WHERE \(compiled.whereSQL)", compiled.bindings))
    }

    public func timeline(_ query: LibraryQuery) throws -> [TimelineBucket] {
        var relaxed = query
        relaxed.limit = 0
        relaxed.cursor = nil
        let compiled = try compile(relaxed, limited: false)
        var buckets: [TimelineBucket] = []
        try db.query(
            "SELECT sort_year, sort_month, COUNT(*) FROM \(compiled.from) WHERE \(compiled.whereSQL) GROUP BY sort_year, sort_month ORDER BY sort_year DESC, sort_month DESC",
            compiled.bindings
        ) { row in
            buckets.append(TimelineBucket(year: Int(row.int(0)), month: Int(row.int(1)), count: Int(row.int(2))))
        }
        return buckets
    }

    public func detail(_ id: UUID) throws -> ItemDetail? {
        let rows = try summaries([id])
        guard let summary = rows.first else { return nil }
        let facts = try loadFacts(id)
        let versions = try versionHeads(id)
        var suggested: [String] = []
        try db.query("SELECT display_name FROM suggested_tag WHERE item_id = ? AND accepted = 0 ORDER BY display_name", [.text(id.storageString)]) { row in
            if let name = row.text(0) { suggested.append(name) }
        }
        var tags: [TagRecord] = []
        try db.query(
            """
            SELECT DISTINCT t.id, t.kind, t.display_name FROM membership m
            JOIN tag t ON t.id = m.element_id
            WHERE m.item_id = ? AND m.set_name = 'tags' AND m.removed = 0
            ORDER BY t.display_name
            """,
            [.text(id.storageString)]
        ) { row in
            if let tagID = UUID(uuidString: row.text(0) ?? ""), let kind = TagKind(rawValue: row.text(1) ?? "") {
                tags.append(TagRecord(id: tagID, kind: kind, displayName: row.text(2) ?? "", useCount: 0))
            }
        }
        var places: [PlaceRecord] = []
        try db.query(
            """
            SELECT DISTINCT p.id, p.name, p.latitude, p.longitude FROM membership m
            JOIN place p ON p.id = m.element_id
            WHERE m.item_id = ? AND m.set_name = 'places' AND m.removed = 0
            """,
            [.text(id.storageString)]
        ) { row in
            if let placeID = UUID(uuidString: row.text(0) ?? "") {
                places.append(PlaceRecord(id: placeID, name: row.text(1) ?? "", latitude: row.isNull(2) ? nil : row.double(2),
                                           longitude: row.isNull(3) ? nil : row.double(3), count: 0))
            }
        }
        let titleConflicts = facts.title.hasConflict
            ? facts.title.entries.compactMap { entry -> String? in
                if case .string(let text) = entry.value { return text }
                return nil
            }
            : []
        let dateConflicts = facts.userDate.hasConflict ? facts.userDate.entries.compactMap(\.value.date) : []
        return ItemDetail(
            summary: summary, userDate: preferredDate(facts.userDate), capturedDate: facts.captured,
            filenameDate: facts.filenameDate, effectiveDate: effectiveDate(facts), dateConflicts: dateConflicts,
            titleConflicts: titleConflicts, tags: tags, suggestedTags: suggested, ocrText: facts.ocrText,
            versions: versions, folderName: facts.folderName, documentType: preferredString(facts.docType),
            issuer: preferredString(facts.issuer), expires: preferredDate(facts.expires), gpsLatitude: facts.gpsLatitude,
            gpsLongitude: facts.gpsLongitude, camera: facts.camera, lens: facts.lens, sha256Hex: facts.sha256,
            places: places, width: facts.width, height: facts.height,
            fileDate: EffectiveDate.choose(user: nil, exif: facts.captured, xmp: nil,
                                           filename: facts.filenameDate, fileTime: nil, importTime: facts.importDate),
            audienceIDs: try loadSet(itemID: id, set: MembershipSet.audience).members
        )
    }

    public func tags() throws -> [TagRecord] { try tagRecords() }

    public func albums() throws -> [AlbumRecord] {
        var records: [AlbumRecord] = []
        try db.query(
            """
            SELECT a.id, a.name, a.kind, COUNT(DISTINCT CASE WHEN i.visible = 1 AND m.removed = 0 THEN m.item_id END)
            FROM album a
            LEFT JOIN membership m ON m.element_id = a.id AND m.set_name = 'albums'
            LEFT JOIN item i ON i.id = m.item_id
            WHERE a.group_id = ?
            GROUP BY a.id ORDER BY a.name COLLATE NOCASE
            """,
            [.text(groupID.storageString)]
        ) { row in
            if let id = UUID(uuidString: row.text(0) ?? ""), let kind = AlbumKind(rawValue: row.text(2) ?? "") {
                records.append(AlbumRecord(id: id, name: row.text(1) ?? "", kind: kind, count: Int(row.int(3))))
            }
        }
        return records
    }

    public func places() throws -> [PlaceRecord] {
        var records: [PlaceRecord] = []
        try db.query(
            """
            SELECT p.id, p.name, p.latitude, p.longitude,
                   COUNT(DISTINCT CASE WHEN i.visible = 1 AND m.removed = 0 THEN m.item_id END)
            FROM place p
            LEFT JOIN membership m ON m.element_id = p.id AND m.set_name = 'places'
            LEFT JOIN item i ON i.id = m.item_id
            WHERE p.group_id = ?
            GROUP BY p.id ORDER BY p.name COLLATE NOCASE
            """,
            [.text(groupID.storageString)]
        ) { row in
            if let id = UUID(uuidString: row.text(0) ?? "") {
                records.append(PlaceRecord(id: id, name: row.text(1) ?? "", latitude: row.isNull(2) ? nil : row.double(2),
                                            longitude: row.isNull(3) ? nil : row.double(3), count: Int(row.int(4))))
            }
        }
        return records
    }

    public func folders() throws -> [FolderRecord] {
        var records: [FolderRecord] = []
        try db.query(
            """
            SELECT f.id, f.name, f.parent_id, COUNT(DISTINCT CASE WHEN i.visible = 1 THEN i.id END)
            FROM folder f LEFT JOIN item i ON i.folder_id = f.id
            WHERE f.group_id = ? GROUP BY f.id ORDER BY f.name COLLATE NOCASE
            """,
            [.text(groupID.storageString)]
        ) { row in
            if let id = UUID(uuidString: row.text(0) ?? "") {
                records.append(FolderRecord(id: id, name: row.text(1) ?? "", parentID: UUID(uuidString: row.text(2) ?? ""), count: Int(row.int(3))))
            }
        }
        return records
    }

    public func savedSearches() throws -> [SavedSearchRecord] {
        var records: [SavedSearchRecord] = []
        try db.query("SELECT id, name, query_json FROM saved_search WHERE group_id = ? ORDER BY name", [.text(groupID.storageString)]) { row in
            if let id = UUID(uuidString: row.text(0) ?? ""), let name = row.text(1), let json = row.text(2),
               let query = try? LibraryJSON.decode(LibraryQuery.self, json) {
                records.append(SavedSearchRecord(id: id, name: name, query: query))
            }
        }
        return records
    }

    public func operations() throws -> [LibraryOperation] {
        var ops: [LibraryOperation] = []
        try db.query("SELECT action_json FROM op_log WHERE group_id = ? ORDER BY wall, logical, device_seq", [.text(groupID.storageString)]) { row in
            if let json = row.text(0) {
                ops.append(try OperationJSON.operation(Data(json.utf8)))
            }
        }
        return ops
    }

    public func replay(_ operations: [LibraryOperation]) throws {
        let ordered = operations.sorted { lhs, rhs in
            if lhs.hlc != rhs.hlc { return lhs.hlc < rhs.hlc }
            return lhs.id.storageString < rhs.id.storageString
        }
        try db.transaction {
            for operation in ordered { try apply(operation) }
        }
    }

    public func applyOperation(_ operation: LibraryOperation) throws {
        try db.transaction { try apply(operation) }
    }

    public func metadataDump() throws -> String {
        var lines: [String] = []
        let items = try itemIDs("SELECT id FROM item ORDER BY id")
        for id in items {
            let facts = try loadFacts(id)
            let effective = effectiveDate(facts)
            let tags = (facts.tagNames + facts.personNames).sorted().joined(separator: ",")
            let captions = facts.caption.entries.map { entry -> String in
                let text = entry.value.string ?? ""
                return "\(entry.stamp.deviceID.storageString):\(entry.stamp.logical):\(text)"
            }.sorted().joined(separator: "|")
            lines.append("item \(id.storageString) visible=\(facts.liveness.isVisible) kind=\(facts.kind.rawValue) title=\(preferredString(facts.title) ?? "") captions=\(captions) fav=\(preferredBool(facts.favorite)) date=\(effective?.edtf ?? "") origin=\(effective?.origin.rawValue ?? "") sha=\(facts.sha256) folder=\(preferredUUID(facts.folder)?.storageString ?? "") dup=\(facts.duplicateOf?.storageString ?? "") tags=\(tags) places=\(facts.placeNames.sorted().joined(separator: ",")) albums=\(facts.albumNames.sorted().joined(separator: ",")) conflict=\(facts.liveness.deletionConflict)")
        }
        try db.query("SELECT id, normalized_name, kind FROM tag ORDER BY id") { row in
            lines.append("tag \(row.text(0) ?? "") \(row.text(2) ?? "") \(row.text(1) ?? "")")
        }
        try db.query("SELECT id, parent_id, name FROM folder ORDER BY id") { row in
            lines.append("folder \(row.text(0) ?? "") parent=\(row.text(1) ?? "") \(row.text(2) ?? "")")
        }
        try db.query("SELECT item_id, version_no, parent_ids, sha256 FROM item_file ORDER BY item_id, version_no") { row in
            lines.append("file \(row.text(0) ?? "") v\(row.int(1)) \(row.text(2) ?? "") \(row.text(3) ?? "")")
        }
        return lines.sorted().joined(separator: "\n")
    }

    func debugMatchableItems() throws -> [MatchableItem] {
        var items: [UUID: MatchableItem] = [:]
        try db.query(
            """
            SELECT id, kind, visible, sort_key, created_wall, title, date_start, date_end, date_origin,
                   date_needs_review, favorite, folder_id, search_body
            FROM item
            """
        ) { row in
            guard let id = UUID(uuidString: row.text(0) ?? ""), let kind = ItemKind(rawValue: row.text(1) ?? "") else { return }
            items[id] = MatchableItem(
                id: id, kind: kind, visible: row.int(2) != 0, sortKey: row.int(3), createdWall: row.int(4),
                title: row.text(5), dateStart: row.isNull(6) ? nil : row.int(6), dateEnd: row.isNull(7) ? nil : row.int(7),
                dateOrigin: DateOrigin(rawValue: row.text(8) ?? ""), needsDateReview: row.int(9) != 0, favorite: row.int(10) != 0,
                folderID: UUID(uuidString: row.text(11) ?? ""), tagIDs: [], albumIDs: [], placeIDs: [], searchBody: row.text(12) ?? ""
            )
        }
        try db.query("SELECT item_id, set_name, element_id FROM membership WHERE removed = 0") { row in
            guard let itemID = UUID(uuidString: row.text(0) ?? ""), let element = UUID(uuidString: row.text(2) ?? ""),
                  var item = items[itemID] else { return }
            switch row.text(1) {
            case MembershipSet.tags: item.tagIDs.insert(element)
            case MembershipSet.albums: item.albumIDs.insert(element)
            case MembershipSet.places: item.placeIDs.insert(element)
            default: break
            }
            items[itemID] = item
        }
        return items.values.sorted { $0.id.storageString < $1.id.storageString }
    }

    func summaries(_ ids: [UUID]) throws -> [ItemSummary] {
        if ids.isEmpty { return [] }
        let marks = Array(repeating: "?", count: ids.count).joined(separator: ",")
        var byID: [UUID: ItemSummary] = [:]
        try db.query(
            """
            SELECT id, kind, title, caption, filename, favorite, visible, deletion_conflict, date_start, date_end,
                   date_precision, date_certainty, date_label, date_origin, date_tz, date_needs_review, sort_key,
                   created_wall, thumbnail_blob, screen_blob, original_blob, mime, byte_count, folder_id, duplicate_of,
                   page_count, ocr_state, edited_wall, edited_logical
            FROM item WHERE id IN (\(marks))
            """,
            ids.map { .text($0.storageString) }
        ) { row in
            guard let id = UUID(uuidString: row.text(0) ?? ""), let kind = ItemKind(rawValue: row.text(1) ?? "") else { return }
            let dateText = displayDate(row)
            let summary = ItemSummary(
                id: id, kind: kind, title: row.text(2), caption: row.text(3), filename: row.text(4),
                favorite: row.int(5) != 0, visible: row.int(6) != 0, deletionConflict: row.int(7) != 0,
                dateText: dateText, dateOrigin: DateOrigin(rawValue: row.text(13) ?? ""), needsDateReview: row.int(15) != 0,
                sortKey: row.int(16), createdWall: row.int(17),
                thumbnailPath: blobPath(.thumbnail, row.text(18)), screenPath: blobPath(.screen, row.text(19)),
                originalPath: blobPath(.original, row.text(20)), mime: row.text(21) ?? "", byteCount: row.int(22),
                tagNames: [], personNames: [], placeNames: [], albumNames: [],
                folderID: UUID(uuidString: row.text(23) ?? ""), duplicateOf: UUID(uuidString: row.text(24) ?? ""),
                pageCount: row.isNull(25) ? nil : Int(row.int(25)), ocrState: row.text(26) ?? "none",
                editedWall: row.int(27), editedLogical: Int32(row.int(28))
            )
            byID[id] = summary
        }
        try db.query(
            """
            SELECT m.item_id, m.set_name, t.kind, t.display_name, p.name, a.name
            FROM membership m
            LEFT JOIN tag t ON m.set_name = 'tags' AND t.id = m.element_id
            LEFT JOIN place p ON m.set_name = 'places' AND p.id = m.element_id
            LEFT JOIN album a ON m.set_name = 'albums' AND a.id = m.element_id
            WHERE m.removed = 0 AND m.item_id IN (\(marks))
            ORDER BY COALESCE(t.display_name, p.name, a.name)
            """,
            ids.map { .text($0.storageString) }
        ) { row in
            guard let id = UUID(uuidString: row.text(0) ?? ""), var summary = byID[id] else { return }
            switch row.text(1) {
            case MembershipSet.tags:
                if row.text(2) == TagKind.person.rawValue { summary.personNames.append(row.text(3) ?? "") }
                else { summary.tagNames.append(row.text(3) ?? "") }
            case MembershipSet.places:
                summary.placeNames.append(row.text(4) ?? "")
            case MembershipSet.albums:
                summary.albumNames.append(row.text(5) ?? "")
            default:
                break
            }
            byID[id] = summary
        }
        return ids.compactMap { byID[$0] }
    }

    func displayDate(_ row: SQLiteRow) -> String {
        guard !row.isNull(8), !row.isNull(9),
              let precision = DatePrecision(rawValue: row.text(10) ?? ""),
              let certainty = DateCertainty(rawValue: row.text(11) ?? ""),
              let origin = DateOrigin(rawValue: row.text(13) ?? "") else { return "No date" }
        let spec = DateSpec(startMicros: row.int(8), endMicros: row.int(9), precision: precision, certainty: certainty,
                             label: row.text(12), tzOffsetMinutes: row.isNull(14) ? nil : Int(row.int(14)), origin: origin)
        return spec.displayText(in: .current)
    }

    func blobPath(_ role: ObjectRole, _ text: String?) -> String? {
        guard let text, let id = UUID(uuidString: text) else { return nil }
        return ObjectLayout.relativePath(role: role, blobID: id)
    }

    func tagRecords() throws -> [TagRecord] {
        var records: [TagRecord] = []
        try db.query(
            """
            SELECT t.id, t.kind, t.display_name,
                   COUNT(DISTINCT CASE WHEN i.visible = 1 AND m.removed = 0 THEN m.item_id END)
            FROM tag t
            LEFT JOIN membership m ON m.element_id = t.id AND m.set_name = 'tags'
            LEFT JOIN item i ON i.id = m.item_id
            WHERE t.group_id = ?
            GROUP BY t.id ORDER BY t.display_name COLLATE NOCASE
            """,
            [.text(groupID.storageString)]
        ) { row in
            if let id = UUID(uuidString: row.text(0) ?? ""), let kind = TagKind(rawValue: row.text(1) ?? "") {
                records.append(TagRecord(id: id, kind: kind, displayName: row.text(2) ?? "", useCount: Int(row.int(3))))
            }
        }
        return records
    }

    struct CompiledQuery {
        var from: String
        var whereSQL: String
        var order: String
        var limit: String
        var bindings: [SQLiteValue]
    }

    func compile(_ query: LibraryQuery, limited: Bool, matchingTagIDs: [UUID] = []) throws -> CompiledQuery {
        var from = "item"
        var clauses: [String] = []
        var bindings: [SQLiteValue] = []
        let match = query.text.flatMap(SearchText.matchExpression)
        if !matchingTagIDs.isEmpty {
            let placeholders = Array(repeating: "?", count: matchingTagIDs.count).joined(separator: ", ")
            let membership = "item.id IN (SELECT item_id FROM membership WHERE set_name = 'tags' AND removed = 0 AND element_id IN (\(placeholders)))"
            let textMatch = "item.id IN (SELECT item_row.item_id FROM item_fts JOIN item_row ON item_row.rowid = item_fts.rowid WHERE item_fts MATCH ?)"
            clauses.append(match == nil ? membership : "(\(membership) OR \(textMatch))")
            bindings.append(contentsOf: matchingTagIDs.map { .text($0.storageString) })
            if let match { bindings.append(.text(match)) }
        } else if let match {
            // Drive from FTS. Joining item to item_fts the other way is a cross join at 100k rows.
            from = "item_fts CROSS JOIN item_row ON item_row.rowid = item_fts.rowid CROSS JOIN item ON item.id = item_row.item_id"
            clauses.append("item_fts MATCH ?")
            bindings.append(.text(match))
        }
        clauses.append("item.group_id = ?")
        bindings.append(.text(groupID.storageString))
        clauses.append(query.deletedOnly ? "item.visible = 0" : "item.visible = 1")
        clauses.append("NOT COALESCE((" + Self.bundledSamplePhotoPredicate + "), 0)")
        if !query.kinds.isEmpty {
            clauses.append("item.kind IN (\(Array(repeating: "?", count: query.kinds.count).joined(separator: ",")))")
            bindings.append(contentsOf: query.kinds.map { .text($0.rawValue) })
        }
        if query.favoriteOnly {
            clauses.append("item.favorite = 1")
        }
        if let folder = query.folderID {
            clauses.append("item.folder_id = ?")
            bindings.append(.text(folder.storageString))
        }
        switch query.dateQuality {
        case .any: break
        case .undated: clauses.append("item.date_origin = 'importTime'")
        case .needsReview: clauses.append("item.date_needs_review = 1")
        }
        if let date = query.date {
            switch date.mode {
            case .overlaps, .near:
                let start = date.queryStart
                let end = date.queryEnd
                let startDay = Double(CivilCalendar.unixDay(micros: start))
                let endDay = Double(CivilCalendar.unixDay(micros: max(start, end - 1)) + 1)
                clauses.append("item.date_start < ? AND item.date_end > ?")
                bindings.append(.integer(end))
                bindings.append(.integer(start))
                clauses.append("""
                item.id IN (
                  SELECT rt_row.item_id FROM item_date_rt
                  JOIN item_row AS rt_row ON rt_row.rowid = item_date_rt.id
                  WHERE item_date_rt.dmin < ? AND item_date_rt.dmax > ?
                )
                """)
                bindings.append(.double(endDay))
                bindings.append(.double(startDay))
            case .within:
                clauses.append("item.date_start >= ? AND item.date_end <= ?")
                bindings.append(.integer(date.startMicros))
                bindings.append(.integer(date.endMicros))
            case .contains:
                clauses.append("item.date_start <= ? AND item.date_end >= ?")
                bindings.append(.integer(date.startMicros))
                bindings.append(.integer(date.endMicros))
            }
        }
        func exists(_ set: String, _ id: UUID, negated: Bool = false) {
            let keyword = negated ? "NOT EXISTS" : "EXISTS"
            clauses.append("\(keyword) (SELECT 1 FROM membership m WHERE m.item_id = item.id AND m.set_name = ? AND m.element_id = ? AND m.removed = 0)")
            bindings.append(.text(set))
            bindings.append(.text(id.storageString))
        }
        for id in query.tagAll { exists(MembershipSet.tags, id) }
        if !query.tagAny.isEmpty {
            let parts = query.tagAny.map { _ in
                "EXISTS (SELECT 1 FROM membership m WHERE m.item_id = item.id AND m.set_name = 'tags' AND m.element_id = ? AND m.removed = 0)"
            }
            clauses.append("(\(parts.joined(separator: " OR ")))")
            bindings.append(contentsOf: query.tagAny.map { .text($0.storageString) })
        }
        for id in query.tagNone { exists(MembershipSet.tags, id, negated: true) }
        if let album = query.albumID { exists(MembershipSet.albums, album) }
        if let place = query.placeID { exists(MembershipSet.places, place) }
        let hasText = match != nil || !matchingTagIDs.isEmpty
        if limited, let cursor = query.cursor, !hasText {
            switch query.sort {
            case .dateDescending:
                clauses.append("(item.sort_key < ? OR (item.sort_key = ? AND item.id < ?))")
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.text(cursor.id.storageString))
            case .dateAscending:
                clauses.append("(item.sort_key > ? OR (item.sort_key = ? AND item.id > ?))")
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.text(cursor.id.storageString))
            case .added:
                clauses.append("(item.created_wall < ? OR (item.created_wall = ? AND item.id < ?))")
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.text(cursor.id.storageString))
            case .edited:
                clauses.append("(item.edited_wall < ? OR (item.edited_wall = ? AND item.edited_logical < ?) OR (item.edited_wall = ? AND item.edited_logical = ? AND item.id < ?))")
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.integer(cursor.tie))
                bindings.append(.integer(cursor.sortKey))
                bindings.append(.integer(cursor.tie))
                bindings.append(.text(cursor.id.storageString))
            case .title:
                break
            }
        }
        let textRanked = match != nil && matchingTagIDs.isEmpty
        let order: String
        if textRanked {
            order = "ORDER BY bm25(item_fts), item.id"
        } else {
            switch query.sort {
            case .dateDescending: order = "ORDER BY item.sort_key DESC, item.id DESC"
            case .dateAscending: order = "ORDER BY item.sort_key ASC, item.id ASC"
            case .added: order = "ORDER BY item.created_wall DESC, item.id DESC"
            case .edited: order = "ORDER BY item.edited_wall DESC, item.edited_logical DESC, item.id DESC"
            case .title: order = "ORDER BY item.title COLLATE NOCASE ASC, item.id ASC"
            }
        }
        let limitSQL = limited && query.limit > 0 ? "LIMIT \(query.limit)" : ""
        return CompiledQuery(from: from, whereSQL: clauses.joined(separator: " AND "), order: order, limit: limitSQL, bindings: bindings)
    }
}
