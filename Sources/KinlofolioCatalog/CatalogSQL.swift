import Foundation
import KinlofolioLibrary

extension Catalog {
    func insertOp(_ op: LibraryOperation) throws {
        let json = String(decoding: try OperationJSON.data(op), as: UTF8.self)
        try db.run(
            "INSERT INTO op_log(op_id, group_id, device_id, device_seq, wall, logical, batch_id, entity_type, entity_id, schema_version, action_json) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [.text(op.id.storageString), .text(op.groupID.storageString), .text(op.deviceID.storageString), .integer(op.deviceSeq),
             .integer(op.hlc.wallMicros), .integer(Int64(op.hlc.logical)), op.batchID.map { .text($0.storageString) } ?? .null,
             .text(op.entityType.rawValue), .text(op.entityID.storageString), .integer(Int64(op.schemaVersion)), .text(json)]
        )
    }

    func opExists(_ id: UUID) throws -> Bool {
        try db.int("SELECT COUNT(*) FROM op_log WHERE op_id = ?", [.text(id.storageString)]) > 0
    }

    func itemExists(_ id: UUID) throws -> Bool {
        try db.int("SELECT COUNT(*) FROM item WHERE id = ?", [.text(id.storageString)]) > 0
    }

    func tagExists(_ id: UUID) throws -> Bool {
        try db.int("SELECT COUNT(*) FROM tag WHERE id = ?", [.text(id.storageString)]) > 0
    }

    func requireAlbum(_ id: UUID) throws {
        if try db.int("SELECT COUNT(*) FROM album WHERE id = ?", [.text(id.storageString)]) == 0 {
            throw LibraryError("album not found")
        }
    }

    func requirePlace(_ id: UUID) throws {
        if try db.int("SELECT COUNT(*) FROM place WHERE id = ?", [.text(id.storageString)]) == 0 {
            throw LibraryError("place not found")
        }
    }

    func requireFolder(_ id: UUID) throws {
        if try db.int("SELECT COUNT(*) FROM folder WHERE id = ?", [.text(id.storageString)]) == 0 {
            throw LibraryError("folder not found")
        }
    }

    func findID(_ sql: String, _ bindings: [SQLiteValue]) throws -> UUID? {
        var found: UUID?
        try db.query(sql, bindings) { row in
            if found == nil { found = UUID(uuidString: row.text(0) ?? "") }
        }
        return found
    }

    func optionalInt(_ sql: String, _ bindings: [SQLiteValue]) throws -> Int64? {
        var found: Int64?
        try db.query(sql, bindings) { row in
            if found == nil, !row.isNull(0) { found = row.int(0) }
        }
        return found
    }

    func loadField(entity: EntityType, id: UUID, field: String) throws -> MVRegister<FieldValue> {
        var entries: [MVRegister<FieldValue>.Entry] = []
        try db.query(
            "SELECT wall, logical, device_id, value_json FROM register_entry WHERE entity_type = ? AND entity_id = ? AND field = ?",
            [.text(entity.rawValue), .text(id.storageString), .text(field)]
        ) { row in
            guard let device = UUID(uuidString: row.text(2) ?? ""), let json = row.text(3) else { return }
            let value = try LibraryJSON.decode(FieldValue.self, json)
            let stamp = ClockStamp(wallMicros: row.int(0), logical: Int32(row.int(1)), deviceID: device)
            entries.append(.init(stamp: stamp, value: value))
        }
        return MVRegister(entries: entries)
    }

    func saveField(_ entity: EntityType, _ id: UUID, _ field: String, _ register: MVRegister<FieldValue>) throws {
        try db.run(
            "DELETE FROM register_entry WHERE entity_type = ? AND entity_id = ? AND field = ?",
            [.text(entity.rawValue), .text(id.storageString), .text(field)]
        )
        for entry in register.entries {
            let json = try LibraryJSON.encode(entry.value)
            try db.run(
                "INSERT INTO register_entry(entity_type, entity_id, field, wall, logical, device_id, value_json) VALUES(?, ?, ?, ?, ?, ?, ?)",
                [.text(entity.rawValue), .text(id.storageString), .text(field), .integer(entry.stamp.wallMicros),
                 .integer(Int64(entry.stamp.logical)), .text(entry.stamp.deviceID.storageString), .text(json)]
            )
        }
    }

    func mutateRegister(entity: EntityType, id: UUID, field: String, value: FieldValue, stamp: ClockStamp, observed: [ClockStamp]) throws {
        var register = try loadField(entity: entity, id: id, field: field)
        register.write(value: value, stamp: stamp, observed: observed)
        try saveField(entity, id, field, register)
    }

    func loadLiveness(_ id: UUID) throws -> MVRegister<LivenessValue> {
        let stored = try loadField(entity: .item, id: id, field: "liveness")
        let entries = stored.entries.map { entry in
            MVRegister<LivenessValue>.Entry(stamp: entry.stamp, value: entry.value.string == "deleted" ? .deleted : .alive)
        }
        return MVRegister(entries: entries)
    }

    func livenessField(_ register: MVRegister<LivenessValue>) -> MVRegister<FieldValue> {
        MVRegister(entries: register.entries.map { .init(stamp: $0.stamp, value: .string($0.value.rawValue)) })
    }

    func mutateLiveness(itemID: UUID, value: LivenessValue, stamp: ClockStamp, observed: [ClockStamp]) throws {
        var register = try loadLiveness(itemID)
        register.write(value: value, stamp: stamp, observed: observed)
        try saveField(.item, itemID, "liveness", livenessField(register))
    }

    func loadSet(itemID: UUID, set: String) throws -> ORSet {
        var adds: [ORSet.Add] = []
        try db.query(
            "SELECT element_id, add_tag, removed, region_json FROM membership WHERE item_id = ? AND set_name = ?",
            [.text(itemID.storageString), .text(set)]
        ) { row in
            guard let element = UUID(uuidString: row.text(0) ?? ""), let tag = UUID(uuidString: row.text(1) ?? "") else { return }
            let region = row.text(3).flatMap { try? LibraryJSON.decode(NormalizedRect.self, $0) }
            adds.append(ORSet.Add(element: element, tag: tag, removed: row.int(2) != 0, region: region))
        }
        return ORSet(adds: adds)
    }

    func saveSet(itemID: UUID, set: String, _ membership: ORSet) throws {
        try db.run("DELETE FROM membership WHERE item_id = ? AND set_name = ?", [.text(itemID.storageString), .text(set)])
        for add in membership.adds {
            let region = try add.region.map { try LibraryJSON.encode($0) }
            try db.run(
                "INSERT INTO membership(item_id, set_name, element_id, add_tag, removed, region_json) VALUES(?, ?, ?, ?, ?, ?)",
                [.text(itemID.storageString), .text(set), .text(add.element.storageString), .text(add.tag.storageString),
                 .integer(add.removed ? 1 : 0), region.map(SQLiteValue.text) ?? .null]
            )
        }
    }

    func resolvedParent(folderID: UUID, requested: UUID?) -> UUID? {
        var cursor = requested
        var steps = 0
        while let current = cursor {
            if current == folderID { return nil }
            cursor = parentID(current)
            steps += 1
            if steps > 64 { return nil }
        }
        return requested
    }

    func parentID(_ id: UUID) -> UUID? {
        var found: UUID?
        try? db.query("SELECT parent_id FROM folder WHERE id = ?", [.text(id.storageString)]) { row in
            found = UUID(uuidString: row.text(0) ?? "")
        }
        return found
    }

    func names(for tagIDs: [UUID]) throws -> (tags: [String], people: [String]) {
        var tags: [String] = []
        var people: [String] = []
        for id in tagIDs {
            try db.query("SELECT kind, display_name FROM tag WHERE id = ?", [.text(id.storageString)]) { row in
                let name = row.text(1) ?? ""
                if row.text(0) == TagKind.person.rawValue { people.append(name) } else { tags.append(name) }
            }
        }
        return (tags, people)
    }

    func loadFacts(_ id: UUID) throws -> ItemFacts {
        var facts: ItemFacts?
        try db.query(
            """
            SELECT kind, author_device_id, created_wall, created_logical, source, source_ref, sha256, duplicate_of, dhash,
                   byte_count, mime, filename, width, height, page_count, original_blob, thumbnail_blob, screen_blob,
                   camera, lens, gps_lat, gps_lon, ocr_text, ocr_state, date_captured_json, date_filename_json,
                   date_import_json, head_file_id, edited_wall, edited_logical
            FROM item WHERE id = ?
            """,
            [.text(id.storageString)]
        ) { row in
            guard let kind = ItemKind(rawValue: row.text(0) ?? ""),
                  let author = UUID(uuidString: row.text(1) ?? ""),
                  let source = ItemSource(rawValue: row.text(4) ?? ""),
                  let original = UUID(uuidString: row.text(15) ?? ""),
                  let head = UUID(uuidString: row.text(27) ?? "") else { return }
            var loaded = ItemFacts(id: id, kind: kind, author: author, createdWall: row.int(2), createdLogical: Int32(row.int(3)),
                                    source: source, sourceRef: row.text(5))
            loaded.sha256 = row.text(6) ?? ""
            loaded.duplicateOf = UUID(uuidString: row.text(7) ?? "")
            loaded.dhash = row.isNull(8) ? nil : UInt64(bitPattern: row.int(8))
            loaded.byteCount = row.int(9)
            loaded.mime = row.text(10) ?? ""
            loaded.filename = row.text(11)
            loaded.width = row.isNull(12) ? nil : Int(row.int(12))
            loaded.height = row.isNull(13) ? nil : Int(row.int(13))
            loaded.pageCount = row.isNull(14) ? nil : Int(row.int(14))
            loaded.originalBlob = original
            loaded.thumbnailBlob = UUID(uuidString: row.text(16) ?? "")
            loaded.screenBlob = UUID(uuidString: row.text(17) ?? "")
            loaded.camera = row.text(18)
            loaded.lens = row.text(19)
            loaded.gpsLatitude = row.isNull(20) ? nil : row.double(20)
            loaded.gpsLongitude = row.isNull(21) ? nil : row.double(21)
            loaded.ocrText = row.text(22)
            loaded.ocrState = row.text(23) ?? "none"
            loaded.captured = try decodeDate(row.text(24))
            loaded.filenameDate = try decodeDate(row.text(25))
            loaded.importDate = try decodeDate(row.text(26))
            loaded.headFileID = head
            loaded.editedWall = row.int(28)
            loaded.editedLogical = Int32(row.int(29))
            facts = loaded
        }
        guard var facts else { throw LibraryError("item not found") }
        facts.liveness = try loadLiveness(id)
        facts.title = try loadField(entity: .item, id: id, field: ItemField.title)
        facts.caption = try loadField(entity: .item, id: id, field: ItemField.caption)
        facts.favorite = try loadField(entity: .item, id: id, field: ItemField.favorite)
        facts.userDate = try loadField(entity: .item, id: id, field: ItemField.userDate)
        facts.folder = try loadField(entity: .item, id: id, field: ItemField.folderID)
        facts.docType = try loadField(entity: .item, id: id, field: ItemField.docType)
        facts.issuer = try loadField(entity: .item, id: id, field: ItemField.issuer)
        facts.expires = try loadField(entity: .item, id: id, field: ItemField.expires)
        facts.rowID = try db.int("SELECT rowid FROM item_row WHERE item_id = ?", [.text(id.storageString)])
        let split = try membershipNames(id)
        facts.tagNames = split.tags
        facts.personNames = split.people
        facts.placeNames = split.places
        facts.albumNames = split.albums
        if let folder = preferredUUID(facts.folder) {
            facts.folderName = try findText("SELECT name FROM folder WHERE id = ?", [.text(folder.storageString)])
        }
        if let newest = try newestHead(id) {
            facts.headFileID = newest.id
            facts.originalBlob = newest.blob
            facts.sha256 = newest.sha
            facts.byteCount = newest.bytes
            facts.mime = newest.mime
            facts.filename = newest.filename ?? facts.filename
        }
        return facts
    }

    func membershipNames(_ id: UUID) throws -> (tags: [String], people: [String], places: [String], albums: [String]) {
        var tags: [String] = []
        var people: [String] = []
        var places: [String] = []
        var albums: [String] = []
        try db.query(
            """
            SELECT m.set_name, t.kind, t.display_name, p.name, a.name
            FROM membership m
            LEFT JOIN tag t ON m.set_name = 'tags' AND t.id = m.element_id
            LEFT JOIN place p ON m.set_name = 'places' AND p.id = m.element_id
            LEFT JOIN album a ON m.set_name = 'albums' AND a.id = m.element_id
            WHERE m.item_id = ? AND m.removed = 0
            ORDER BY COALESCE(t.display_name, p.name, a.name)
            """,
            [.text(id.storageString)]
        ) { row in
            switch row.text(0) {
            case MembershipSet.tags:
                if row.text(1) == TagKind.person.rawValue { people.append(row.text(2) ?? "") }
                else { tags.append(row.text(2) ?? "") }
            case MembershipSet.places:
                places.append(row.text(3) ?? "")
            case MembershipSet.albums:
                albums.append(row.text(4) ?? "")
            default:
                break
            }
        }
        return (tags, people, places, albums)
    }

    func newestHead(_ id: UUID) throws -> (id: UUID, blob: UUID, sha: String, bytes: Int64, mime: String, filename: String?)? {
        let versions = try versionHeads(id)
        guard let head = versions.max(by: { $0.versionNo < $1.versionNo }) else { return nil }
        var record: (UUID, UUID, String, Int64, String, String?)?
        try db.query("SELECT blob_id, sha256, byte_count, mime, filename FROM item_file WHERE id = ?", [.text(head.id.storageString)]) { row in
            if let blob = UUID(uuidString: row.text(0) ?? "") {
                record = (head.id, blob, row.text(1) ?? "", row.int(2), row.text(3) ?? "", row.text(4))
            }
        }
        return record
    }

    func versionHeads(_ itemID: UUID) throws -> [VersionRecord] {
        var versions: [VersionRecord] = []
        try db.query(
            "SELECT id, version_no, parent_ids, byte_count, mime, filename, sha256, blob_id FROM item_file WHERE item_id = ? ORDER BY version_no",
            [.text(itemID.storageString)]
        ) { row in
            guard let id = UUID(uuidString: row.text(0) ?? ""), let blob = UUID(uuidString: row.text(7) ?? "") else { return }
            let parents = (try? LibraryJSON.decode([String].self, row.text(2) ?? "[]")) ?? []
            versions.append(VersionRecord(
                id: id, versionNo: Int(row.int(1)), parentIDs: parents.compactMap(UUID.init(uuidString:)),
                byteCount: row.int(3), mime: row.text(4) ?? "", filename: row.text(5), sha256Hex: row.text(6) ?? "",
                isHead: false, relativePath: ObjectLayout.relativePath(role: .original, blobID: blob)
            ))
        }
        let parented = Set(versions.flatMap(\.parentIDs))
        return versions.map { version in
            var copy = version
            copy.isHead = !parented.contains(version.id)
            return copy
        }
    }

    func applyName(_ entity: EntityType, _ id: UUID, field: String) throws {
        guard field == ItemField.name else { return }
        let register = try loadField(entity: entity, id: id, field: field)
        let name = preferredString(register) ?? ""
        switch entity {
        case .tag:
            let normalized = TagIdentity.normalize(name)
            let current = try findText("SELECT normalized_name FROM tag WHERE id = ?", [.text(id.storageString)]) ?? ""
            guard normalized == current else { throw LibraryError("a tag keeps its identity when the spelling changes") }
            try db.run("UPDATE tag SET display_name = ? WHERE id = ?", [.text(name), .text(id.storageString)])
            try reindexMembers(set: MembershipSet.tags, element: id)
        case .album:
            try db.run("UPDATE album SET name = ? WHERE id = ?", [.text(name), .text(id.storageString)])
            try reindexMembers(set: MembershipSet.albums, element: id)
        case .place:
            try db.run("UPDATE place SET name = ? WHERE id = ?", [.text(name), .text(id.storageString)])
            try reindexMembers(set: MembershipSet.places, element: id)
        case .folder:
            try db.run("UPDATE folder SET name = ? WHERE id = ?", [.text(name), .text(id.storageString)])
            let ids = try itemIDs("SELECT id FROM item WHERE folder_id = ?", [.text(id.storageString)])
            for item in ids { try refresh(item) }
        case .item:
            break
        }
    }

    func reindexMembers(set: String, element: UUID) throws {
        let ids = try itemIDs(
            "SELECT item_id FROM membership WHERE set_name = ? AND element_id = ? AND removed = 0",
            [.text(set), .text(element.storageString)]
        )
        for id in ids { try refresh(id) }
    }

    func itemIDs(_ sql: String, _ bindings: [SQLiteValue] = []) throws -> [UUID] {
        var ids: [UUID] = []
        try db.query(sql, bindings) { row in
            if let id = UUID(uuidString: row.text(0) ?? "") { ids.append(id) }
        }
        return ids
    }

    func findText(_ sql: String, _ bindings: [SQLiteValue]) throws -> String? {
        var found: String?
        try db.query(sql, bindings) { row in
            if found == nil { found = row.text(0) }
        }
        return found
    }

    func decodeDate(_ text: String?) throws -> DateSpec? {
        guard let text, !text.isEmpty else { return nil }
        return try LibraryJSON.decode(DateSpec.self, text)
    }

    func insertItem(_ facts: ItemFacts) throws {
        let values = try bindings(facts)
        if values.count != itemColumnList.count {
            throw LibraryError("item column binding mismatch \(values.count) != \(itemColumnList.count)")
        }
        let placeholders = Array(repeating: "?", count: values.count).joined(separator: ", ")
        try db.run("INSERT INTO item(\(itemColumns)) VALUES(\(placeholders))", values)
        try writeIndex(facts, replacing: false)
    }

    func updateItem(_ facts: ItemFacts) throws {
        let values = try bindings(facts)
        let assignments = itemColumnList.map { "\($0) = ?" }.joined(separator: ", ")
        try db.run("UPDATE item SET \(assignments) WHERE id = ?", values + [.text(facts.id.storageString)])
        try writeIndex(facts, replacing: true)
    }

    func writeIndex(_ facts: ItemFacts, replacing: Bool) throws {
        let body = try searchBody(facts)
        if replacing {
            try db.run("DELETE FROM item_fts WHERE rowid = ?", [.integer(facts.rowID)])
            try db.run("DELETE FROM item_date_rt WHERE id = ?", [.integer(facts.rowID)])
        }
        try db.run("INSERT INTO item_fts(rowid, body) VALUES(?, ?)", [.integer(facts.rowID), .text(body)])
        if let effective = effectiveDate(facts) {
            let startDay = Double(CivilCalendar.unixDay(micros: effective.startMicros))
            let endDay = Double(CivilCalendar.unixDay(micros: effective.endMicros - 1) + 1)
            try db.run(
                "INSERT INTO item_date_rt(id, dmin, dmax) VALUES(?, ?, ?)",
                [.integer(facts.rowID), .double(startDay), .double(endDay)]
            )
        }
    }

    var itemColumnList: [String] {
        ["id", "group_id", "kind", "author_device_id", "created_wall", "created_logical", "source", "source_ref",
         "visible", "deletion_conflict", "sort_key", "sort_year", "sort_month", "sort_day",
         "date_start", "date_end", "date_precision", "date_certainty", "date_label", "date_origin", "date_tz",
         "date_needs_review", "date_conflict", "title", "title_conflict", "caption", "caption_conflict",
         "favorite", "favorite_conflict", "folder_id", "sha256", "duplicate_of", "dhash", "byte_count", "mime",
         "filename", "width", "height", "page_count", "original_blob", "thumbnail_blob", "screen_blob",
         "camera", "lens", "gps_lat", "gps_lon", "doc_type", "issuer", "expires_start", "expires_end",
         "expires_label", "ocr_text", "ocr_state", "date_captured_json", "date_filename_json", "date_import_json",
         "search_body", "head_file_id", "edited_wall", "edited_logical"]
    }

    var itemColumns: String { itemColumnList.joined(separator: ", ") }

    func bindings(_ facts: ItemFacts) throws -> [SQLiteValue] {
        let effective = effectiveDate(facts)
        let parts = CivilCalendar.parts(micros: effective?.midpointMicros ?? facts.createdWall)
        let userDate = preferredDate(facts.userDate)
        let expires = preferredDate(facts.expires)
        let folder = preferredUUID(facts.folder)
        return [
            .text(facts.id.storageString), .text(groupID.storageString), .text(facts.kind.rawValue),
            .text(facts.author.storageString), .integer(facts.createdWall), .integer(Int64(facts.createdLogical)),
            .text(facts.source.rawValue), facts.sourceRef.map(SQLiteValue.text) ?? .null,
            .integer(facts.liveness.isVisible ? 1 : 0), .integer(facts.liveness.deletionConflict ? 1 : 0),
            .integer(effective?.midpointMicros ?? facts.createdWall), .integer(Int64(parts.year)),
            .integer(Int64(parts.month)), .integer(Int64(parts.day)),
            effective.map { .integer($0.startMicros) } ?? .null, effective.map { .integer($0.endMicros) } ?? .null,
            effective.map { .text($0.precision.rawValue) } ?? .null, effective.map { .text($0.certainty.rawValue) } ?? .null,
            effective?.label.map(SQLiteValue.text) ?? .null, effective.map { .text($0.origin.rawValue) } ?? .null,
            effective?.tzOffsetMinutes.map { .integer(Int64($0)) } ?? .null,
            .integer((effective?.needsBetterDate ?? true) ? 1 : 0), .integer(facts.userDate.hasConflict ? 1 : 0),
            preferredString(facts.title).map(SQLiteValue.text) ?? .null, .integer(facts.title.hasConflict ? 1 : 0),
            preferredString(facts.caption).map(SQLiteValue.text) ?? .null, .integer(facts.caption.hasConflict ? 1 : 0),
            .integer(preferredBool(facts.favorite) ? 1 : 0), .integer(facts.favorite.hasConflict ? 1 : 0),
            folder.map { .text($0.storageString) } ?? .null, .text(facts.sha256),
            facts.duplicateOf.map { .text($0.storageString) } ?? .null,
            facts.dhash.map { .integer(Int64(bitPattern: $0)) } ?? .null,
            .integer(facts.byteCount), .text(facts.mime), facts.filename.map(SQLiteValue.text) ?? .null,
            facts.width.map { .integer(Int64($0)) } ?? .null, facts.height.map { .integer(Int64($0)) } ?? .null,
            facts.pageCount.map { .integer(Int64($0)) } ?? .null, .text(facts.originalBlob.storageString),
            facts.thumbnailBlob.map { .text($0.storageString) } ?? .null, facts.screenBlob.map { .text($0.storageString) } ?? .null,
            facts.camera.map(SQLiteValue.text) ?? .null, facts.lens.map(SQLiteValue.text) ?? .null,
            facts.gpsLatitude.map(SQLiteValue.double) ?? .null, facts.gpsLongitude.map(SQLiteValue.double) ?? .null,
            preferredString(facts.docType).map(SQLiteValue.text) ?? .null, preferredString(facts.issuer).map(SQLiteValue.text) ?? .null,
            expires.map { .integer($0.startMicros) } ?? .null, expires.map { .integer($0.endMicros) } ?? .null,
            expires?.label.map(SQLiteValue.text) ?? .null, facts.ocrText.map(SQLiteValue.text) ?? .null, .text(facts.ocrState),
            try dateValue(facts.captured), try dateValue(facts.filenameDate), try dateValue(facts.importDate),
            .text(try searchBody(facts)), .text(facts.headFileID.storageString),
            .integer(facts.editedWall), .integer(Int64(facts.editedLogical))
        ]
    }

    func searchBody(_ facts: ItemFacts) throws -> String {
        var parts: [String] = []
        if let title = preferredString(facts.title) { parts.append(title) }
        if let caption = preferredString(facts.caption) { parts.append(caption) }
        if let filename = facts.filename { parts.append(filename) }
        if let type = preferredString(facts.docType) { parts.append(type) }
        if let issuer = preferredString(facts.issuer) { parts.append(issuer) }
        if let folder = facts.folderName { parts.append(folder) }
        parts.append(contentsOf: facts.tagNames + facts.personNames + facts.placeNames + facts.albumNames)
        if let ocr = facts.ocrText { parts.append(ocr) }
        if let date = effectiveDate(facts) { parts.append(date.displayText) }
        _ = userFacing(facts)
        return SearchText.indexBody(parts)
    }

    func userFacing(_ facts: ItemFacts) -> DateSpec? { preferredDate(facts.userDate) }

    func effectiveDate(_ facts: ItemFacts) -> DateSpec? {
        EffectiveDate.choose(user: preferredDate(facts.userDate), exif: facts.captured, xmp: nil,
                              filename: facts.filenameDate, fileTime: nil, importTime: facts.importDate)
    }

    func dateValue(_ date: DateSpec?) throws -> SQLiteValue {
        guard let date else { return .null }
        return .text(try LibraryJSON.encode(date))
    }

    func preferredString(_ register: MVRegister<FieldValue>) -> String? {
        guard let value = register.preferred?.value else { return nil }
        if case .string(let text) = value { return text }
        return nil
    }

    func preferredBool(_ register: MVRegister<FieldValue>) -> Bool {
        guard let value = register.preferred?.value, case .bool(let flag) = value else { return false }
        return flag
    }

    func preferredDate(_ register: MVRegister<FieldValue>) -> DateSpec? {
        guard let value = register.preferred?.value, case .date(let date) = value else { return nil }
        return date
    }

    func preferredUUID(_ register: MVRegister<FieldValue>) -> UUID? {
        guard let value = register.preferred?.value, case .uuid(let id) = value else { return nil }
        return id
    }
}
