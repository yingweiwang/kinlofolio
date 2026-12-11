import Foundation
import KinlofolioLibrary

public final class Catalog {
    public let directory: URL
    public let groupID: UUID
    public let deviceID: UUID
    public var now: () -> Int64
    let db: SQLiteConnection
    var deviceSeq: Int64 = 0
    var lastStamp: ClockStamp?

    public static func systemNow() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1_000_000).rounded())
    }

    public init(directory: URL, groupID: UUID, deviceID: UUID, now: @escaping () -> Int64 = Catalog.systemNow) throws {
        self.directory = directory
        self.groupID = groupID
        self.deviceID = deviceID
        self.now = now
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for role in [ObjectRole.original, ObjectRole.thumbnail, ObjectRole.screen] {
            let folder = directory.appendingPathComponent("objects/\(role.rawValue)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        db = try SQLiteConnection(path: directory.appendingPathComponent("catalog.sqlite").path)
        try db.execute("PRAGMA journal_mode = WAL")
        try db.execute("PRAGMA synchronous = NORMAL")
        try db.execute("PRAGMA busy_timeout = 2000")
        try migrateIfNeeded()
        try loadClock()
    }

    public func fileURL(_ relativePath: String) -> URL {
        directory.appendingPathComponent(relativePath)
    }

    public func bytes(relativePath: String) throws -> Data {
        try Data(contentsOf: fileURL(relativePath))
    }

    public func importOriginal(_ request: ImportRequest) throws -> ImportResult {
        var result = ImportResult.imported(UUID())
        try db.transaction { result = try importUnlocked(request, batch: nil) }
        return result
    }

    public func importMany(_ requests: [ImportRequest], audienceID: UUID? = nil) throws -> [ImportResult] {
        var results: [ImportResult] = []
        results.reserveCapacity(requests.count)
        var index = 0
        while index < requests.count {
            let end = min(index + 1000, requests.count)
            try db.transaction {
                for request in requests[index..<end] {
                    let result = try importUnlocked(request, batch: nil)
                    if let audienceID, case .imported(let id) = result {
                        try addMembership(itemID: id, set: MembershipSet.audience, element: audienceID, batch: nil)
                    }
                    results.append(result)
                }
            }
            index = end
        }
        return results
    }

    public func setTitle(_ title: String?, itemID: UUID) throws {
        try mutateItem(itemID, field: ItemField.title, value: title.map(FieldValue.string) ?? .null)
    }

    public func setCaption(_ caption: String?, itemID: UUID) throws {
        try mutateItem(itemID, field: ItemField.caption, value: caption.map(FieldValue.string) ?? .null)
    }

    public func setFavorite(_ favorite: Bool, itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for id in itemIDs {
                try mutateItem(id, field: ItemField.favorite, value: .bool(favorite), batch: batch)
            }
        }
    }

    public func setUserDate(_ date: DateSpec?, itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for id in itemIDs {
                try mutateItem(id, field: ItemField.userDate, value: date.map(FieldValue.date) ?? .null, batch: batch)
            }
        }
    }

    public func setDocumentType(_ type: String?, itemID: UUID) throws {
        try mutateItem(itemID, field: ItemField.docType, value: type.map(FieldValue.string) ?? .null)
    }

    public func setIssuer(_ issuer: String?, itemID: UUID) throws {
        try mutateItem(itemID, field: ItemField.issuer, value: issuer.map(FieldValue.string) ?? .null)
    }

    public func setExpires(_ date: DateSpec?, itemID: UUID) throws {
        try mutateItem(itemID, field: ItemField.expires, value: date.map(FieldValue.date) ?? .null)
    }

    public func setFolder(_ folderID: UUID?, itemID: UUID) throws {
        if let folderID { try requireFolder(folderID) }
        try mutateItem(itemID, field: ItemField.folderID, value: folderID.map(FieldValue.uuid) ?? .null)
    }

    @discardableResult
    public func addTag(named name: String, kind: TagKind, to itemIDs: [UUID]) throws -> UUID {
        let batch = UUID()
        var tagID = UUID()
        try db.transaction {
            tagID = try ensureTag(name: name, kind: kind, batch: batch)
            for id in itemIDs where try itemExists(id) {
                try addMembership(itemID: id, set: MembershipSet.tags, element: tagID, batch: batch)
            }
        }
        return tagID
    }

    public func updateAudience(adding personOrFamilyIDs: [UUID], removing removedIDs: [UUID], on itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for itemID in itemIDs where try itemExists(itemID) {
                for id in removedIDs {
                    try removeMembership(itemID: itemID, set: MembershipSet.audience, element: id, batch: batch)
                }
                for id in personOrFamilyIDs {
                    try addMembership(itemID: itemID, set: MembershipSet.audience, element: id, batch: batch)
                }
            }
        }
    }

    public func updateTags(adding names: [String], removing tagIDs: [UUID], on itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            let additions = try names.map { try ensureTag(name: $0, kind: .general, batch: batch) }
            for itemID in itemIDs where try itemExists(itemID) {
                for tagID in tagIDs {
                    try removeMembership(itemID: itemID, set: MembershipSet.tags, element: tagID, batch: batch)
                }
                for tagID in additions {
                    try addMembership(itemID: itemID, set: MembershipSet.tags, element: tagID, batch: batch)
                }
            }
        }
    }

    public func removeTag(_ tagID: UUID, from itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for id in itemIDs {
                try removeMembership(itemID: id, set: MembershipSet.tags, element: tagID, batch: batch)
            }
        }
    }

    public func acceptSuggestedTag(itemID: UUID, displayName: String, kind: TagKind) throws {
        try addTag(named: displayName, kind: kind, to: [itemID])
        let normalized = TagIdentity.normalize(displayName)
        try db.run(
            "UPDATE suggested_tag SET accepted = 1 WHERE item_id = ? AND normalized_name = ?",
            [.text(itemID.storageString), .text(normalized)]
        )
    }

    @discardableResult
    public func createAlbum(name: String, kind: AlbumKind = .album) throws -> UUID {
        let id = UUID()
        try db.transaction {
            let op = try makeOp(batch: nil, entity: .album, id: id, action: .createAlbum(name: name, kind: kind))
            try apply(op)
        }
        return id
    }

    public func addToAlbum(_ albumID: UUID, items: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            try requireAlbum(albumID)
            for id in items where try itemExists(id) {
                try addMembership(itemID: id, set: MembershipSet.albums, element: albumID, batch: batch)
            }
        }
    }

    public func removeFromAlbum(_ albumID: UUID, items: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for id in items {
                try removeMembership(itemID: id, set: MembershipSet.albums, element: albumID, batch: batch)
            }
        }
    }

    @discardableResult
    public func createPlace(name: String, latitude: Double? = nil, longitude: Double? = nil) throws -> UUID {
        let id = UUID()
        try db.transaction {
            let op = try makeOp(batch: nil, entity: .place, id: id,
                                action: .createPlace(name: name, latitude: latitude, longitude: longitude))
            try apply(op)
        }
        return id
    }

    public func assignPlace(_ placeID: UUID, items: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            try requirePlace(placeID)
            for id in items where try itemExists(id) {
                try addMembership(itemID: id, set: MembershipSet.places, element: placeID, batch: batch)
            }
        }
    }

    @discardableResult
    public func createFolder(name: String, parentID: UUID? = nil) throws -> UUID {
        let id = UUID()
        try db.transaction {
            let op = try makeOp(batch: nil, entity: .folder, id: id, action: .createFolder(name: name, parentID: parentID))
            try apply(op)
        }
        return id
    }

    public func setFolderParent(folderID: UUID, parentID: UUID?) throws {
        try db.transaction {
            let op = try makeOp(batch: nil, entity: .folder, id: folderID, action: .setFolderParent(parentID))
            try apply(op)
        }
    }

    static let bundledSamplePhotoPredicate = """
        item.kind = 'photo' AND item.source = 'synthetic'
        AND item.source_ref GLOB 'sample-v3-[0-9]*'
        AND substr(item.source_ref, 11) NOT GLOB '*[^0-9]*'
        """

    public func retireBundledSamplePhotos() throws {
        let ids = try itemIDs(
            "SELECT item.id FROM item WHERE item.group_id = ? AND item.visible = 1 AND " + Self.bundledSamplePhotoPredicate,
            [.text(groupID.storageString)]
        )
        if !ids.isEmpty { try tombstone(itemIDs: ids) }
    }

    public func tombstone(itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for id in itemIDs where try itemExists(id) {
                let observed = try loadLiveness(id).entries.map(\.stamp)
                let op = try makeOp(batch: batch, entity: .item, id: id, action: .writeLiveness(.deleted, observed: observed))
                try apply(op)
            }
        }
    }

    public func restore(itemIDs: [UUID]) throws {
        let batch = UUID()
        try db.transaction {
            for id in itemIDs where try itemExists(id) {
                let observed = try loadLiveness(id).entries.map(\.stamp)
                let op = try makeOp(batch: batch, entity: .item, id: id, action: .writeLiveness(.alive, observed: observed))
                try apply(op)
            }
        }
    }

    public func addVersion(itemID: UUID, data: Data, mime: String, filename: String?, persistBytes: Bool = true) throws -> UUID {
        if data.isEmpty { throw LibraryError("version is empty") }
        let fileID = UUID()
        try db.transaction {
            guard try itemExists(itemID) else { throw LibraryError("item not found") }
            let parents = try versionHeads(itemID).map(\.id)
            let versionNo = try db.int("SELECT COALESCE(MAX(version_no), 0) FROM item_file WHERE item_id = ?", [.text(itemID.storageString)]) + 1
            let blob = UUID()
            let hash = ContentHash.sha256Hex(data)
            if persistBytes {
                try writeBytes(data, role: .original, blobID: blob)
            }
            let file = FileVersion(fileID: fileID, versionNo: Int(versionNo), parentIDs: parents, blobID: blob,
                                   sha256Hex: hash, byteCount: Int64(data.count), mime: mime, filename: filename, role: "original")
            let op = try makeOp(batch: nil, entity: .item, id: itemID, action: .addFile(file))
            try apply(op)
            let observed = try loadLiveness(itemID).entries.map(\.stamp)
            let live = try makeOp(batch: op.batchID, entity: .item, id: itemID, action: .writeLiveness(.alive, observed: observed))
            try apply(live)
        }
        return fileID
    }

    public func setDerivedOCR(itemID: UUID, text: String?) throws {
        try db.transaction {
            guard try itemExists(itemID) else { throw LibraryError("item not found") }
            var facts = try loadFacts(itemID)
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
            facts.ocrText = (trimmed?.isEmpty == false) ? trimmed : nil
            facts.ocrState = facts.ocrText == nil ? "empty" : "ready"
            try updateItem(facts)
        }
    }

    public func setDerivedHash(itemID: UUID, dHash: UInt64?) throws {
        try db.transaction {
            var facts = try loadFacts(itemID)
            facts.dhash = dHash
            try updateItem(facts)
        }
    }

    public func attachDerivative(itemID: UUID, role: DerivativeRole, bytes: Data, maxEdge: Int, mime: String, persistBytes: Bool = true) throws {
        try db.transaction {
            var facts = try loadFacts(itemID)
            let blob = UUID()
            if persistBytes { try writeBytes(bytes, role: role == .thumbnail ? .thumbnail : .screen, blobID: blob) }
            try db.run(
                "INSERT INTO derivative(item_file_id, role, blob_id, max_edge, mime, byte_count) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(item_file_id, role) DO UPDATE SET blob_id = excluded.blob_id, max_edge = excluded.max_edge, mime = excluded.mime, byte_count = excluded.byte_count",
                [.text(facts.headFileID.storageString), .text(role.rawValue), .text(blob.storageString), .integer(Int64(maxEdge)), .text(mime), .integer(Int64(bytes.count))]
            )
            if role == .thumbnail { facts.thumbnailBlob = blob } else { facts.screenBlob = blob }
            try updateItem(facts)
        }
    }

    public func saveSearch(name: String, query: LibraryQuery) throws -> UUID {
        let id = UUID()
        let json = try LibraryJSON.encode(query)
        try db.run(
            "INSERT INTO saved_search(id, group_id, name, query_json) VALUES(?, ?, ?, ?)",
            [.text(id.storageString), .text(groupID.storageString), .text(name), .text(json)]
        )
        return id
    }

    public func nearDuplicates(of itemID: UUID, maxDistance: Int = DifferenceHash.reviewThreshold) throws -> [NearDuplicate] {
        guard let raw = try optionalInt("SELECT dhash FROM item WHERE id = ?", [.text(itemID.storageString)]) else { return [] }
        let target = UInt64(bitPattern: raw)
        var found: [NearDuplicate] = []
        try db.query("SELECT id, dhash FROM item WHERE id != ? AND visible = 1 AND dhash IS NOT NULL", [.text(itemID.storageString)]) { row in
            guard let id = UUID(uuidString: row.text(0) ?? ""), !row.isNull(1) else { return }
            let distance = DifferenceHash.distance(target, UInt64(bitPattern: row.int(1)))
            if distance <= maxDistance {
                found.append(NearDuplicate(itemID: id, distance: distance))
            }
        }
        return found.sorted { $0.distance == $1.distance ? $0.itemID.storageString < $1.itemID.storageString : $0.distance < $1.distance }
    }

    public func purgeExpiredObjects(at now: Int64) throws -> [UUID] {
        var purged: [UUID] = []
        let ids = try itemIDs("SELECT id FROM item WHERE visible = 0")
        for id in ids {
            let liveness = try loadLiveness(id)
            guard !liveness.isVisible, let deleted = liveness.entries.filter({ $0.value == .deleted }).map(\.stamp.wallMicros).max() else { continue }
            guard TombstoneRetention.purgeAfter(deletedAtMicros: deleted) <= now else { continue }
            var facts = try loadFacts(id)
            for blob in [facts.originalBlob, facts.thumbnailBlob, facts.screenBlob].compactMap({ $0 }) {
                for role in [ObjectRole.original, .thumbnail, .screen] {
                    let url = fileURL(ObjectLayout.relativePath(role: role, blobID: blob))
                    if FileManager.default.fileExists(atPath: url.path) {
                        try FileManager.default.removeItem(at: url)
                    }
                }
            }
            purged.append(id)
        }
        return purged
    }

    func migrateIfNeeded() throws {
        let exists = try db.int("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'meta'")
        if exists == 0 {
            try db.execute(CatalogSchema.sql)
            try db.run("INSERT INTO meta(key, value) VALUES('schema_version', ?)", [.text(String(LibrarySchema.version))])
            try db.run("INSERT INTO meta(key, value) VALUES('format', ?)", [.text(LibrarySchema.format)])
            return
        }
        let version = try db.int("SELECT CAST(value AS INTEGER) FROM meta WHERE key = 'schema_version'")
        if version != Int64(LibrarySchema.version) {
            throw LibraryError("unsupported catalog schema \(version)")
        }
        try ensureEditedColumns()
    }

    /// `edited_wall` is the projection used by "recently edited". Older catalog files predate the column.
    func ensureEditedColumns() throws {
        var names: Set<String> = []
        try db.query("PRAGMA table_info(item)") { row in
            if let name = row.text(1) { names.insert(name) }
        }
        if !names.contains("edited_wall") {
            try db.execute("ALTER TABLE item ADD COLUMN edited_wall INTEGER NOT NULL DEFAULT 0")
        }
        if !names.contains("edited_logical") {
            try db.execute("ALTER TABLE item ADD COLUMN edited_logical INTEGER NOT NULL DEFAULT 0")
        }
        try db.execute("UPDATE item SET edited_wall = created_wall WHERE edited_wall = 0")
        try db.execute("CREATE INDEX IF NOT EXISTS item_edited ON item(group_id, visible, edited_wall, edited_logical, id)")
    }

    func loadClock() throws {
        deviceSeq = try db.int("SELECT COALESCE(MAX(device_seq), 0) FROM op_log WHERE device_id = ?", [.text(deviceID.storageString)])
        try db.query(
            "SELECT wall, logical FROM op_log WHERE device_id = ? ORDER BY wall DESC, logical DESC LIMIT 1",
            [.text(deviceID.storageString)]
        ) { row in
            lastStamp = ClockStamp(wallMicros: row.int(0), logical: Int32(row.int(1)), deviceID: deviceID)
        }
    }
}
