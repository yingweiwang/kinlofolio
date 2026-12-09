import Foundation
import KinlofolioLibrary

struct ItemFacts {
    var id: UUID
    var kind: ItemKind
    var author: UUID
    var createdWall: Int64
    var createdLogical: Int32
    var source: ItemSource
    var sourceRef: String?
    var liveness = MVRegister<LivenessValue>()
    var title = MVRegister<FieldValue>()
    var caption = MVRegister<FieldValue>()
    var favorite = MVRegister<FieldValue>()
    var userDate = MVRegister<FieldValue>()
    var folder = MVRegister<FieldValue>()
    var docType = MVRegister<FieldValue>()
    var issuer = MVRegister<FieldValue>()
    var expires = MVRegister<FieldValue>()
    var captured: DateSpec?
    var filenameDate: DateSpec?
    var importDate: DateSpec?
    var sha256 = ""
    var duplicateOf: UUID?
    var dhash: UInt64?
    var byteCount: Int64 = 0
    var mime = "application/octet-stream"
    var filename: String?
    var width: Int?
    var height: Int?
    var pageCount: Int?
    var originalBlob = UUID()
    var thumbnailBlob: UUID?
    var screenBlob: UUID?
    var camera: String?
    var lens: String?
    var gpsLatitude: Double?
    var gpsLongitude: Double?
    var ocrText: String?
    var ocrState = "none"
    var tagNames: [String] = []
    var personNames: [String] = []
    var placeNames: [String] = []
    var albumNames: [String] = []
    var folderName: String?
    var headFileID = UUID()
    var rowID: Int64 = 0
    var editedWall: Int64 = 0
    var editedLogical: Int32 = 0
}

extension Catalog {
    func importUnlocked(_ request: ImportRequest, batch: UUID?) throws -> ImportResult {
        if request.original.isEmpty { throw LibraryError("original is empty") }
        let hash = ContentHash.sha256Hex(request.original)
        if let sourceRef = request.sourceRef,
           let existing = try findID(
            "SELECT id FROM item INDEXED BY item_source WHERE group_id = ? AND source = ? AND source_ref = ? AND visible = 1 LIMIT 1",
            [.text(groupID.storageString), .text(request.source.rawValue), .text(sourceRef)]
           ) {
            return .exactDuplicate(existing: existing)
        }
        let hashed = try findID(
            "SELECT id FROM item INDEXED BY item_sha WHERE group_id = ? AND sha256 = ? AND visible = 1 LIMIT 1",
            [.text(groupID.storageString), .text(hash)]
        )
        if let hashed, request.duplicatePolicy == .skip {
            return .exactDuplicate(existing: hashed)
        }
        let itemID = UUID()
        var links: [TagLink] = []
        for tag in request.tags {
            let tagID = try ensureTag(name: tag.name, kind: tag.kind, batch: batch)
            links.append(TagLink(tagID: tagID, addTag: UUID()))
        }
        let filenameDate = request.metadata.filenameDate ?? request.filename.flatMap(CaptureDateParser.filename)
        let blob = UUID()
        if request.persistBytes {
            try writeBytes(request.original, role: .original, blobID: blob)
        }
        let fileID = UUID()
        let body = CreateItem(
            kind: request.kind, source: request.source, sourceRef: request.sourceRef, filename: request.filename,
            mime: request.mime, byteCount: Int64(request.original.count), sha256Hex: hash, blobID: blob,
            width: request.metadata.pixelWidth, height: request.metadata.pixelHeight, pageCount: request.metadata.pageCount,
            captured: request.metadata.captured, filenameDate: filenameDate, importDate: importDate(),
            gpsLatitude: request.metadata.gpsLatitude, gpsLongitude: request.metadata.gpsLongitude,
            camera: request.metadata.camera, lens: request.metadata.lens, title: request.metadata.title,
            caption: request.metadata.caption, documentType: request.metadata.documentType, issuer: request.metadata.issuer,
            expires: request.metadata.expires, tags: links, suggestedTagNames: request.metadata.suggestedTagNames,
            duplicateOf: request.duplicatePolicy == .keepFlagged ? hashed : nil
        )
        let op = try makeOp(batch: batch, entity: .item, id: itemID, action: .createItem(body))
        try apply(op)
        if let thumbnail = request.thumbnail {
            try storeDerivative(itemID: itemID, role: .thumbnail, bytes: thumbnail, maxEdge: DerivativePolicy.standard.thumbnail.maxEdgePixels,
                                mime: DerivativePolicy.standard.thumbnail.mimeType, persistBytes: request.persistBytes)
        }
        if let screen = request.screen {
            try storeDerivative(itemID: itemID, role: .screen, bytes: screen, maxEdge: DerivativePolicy.standard.screen.maxEdgePixels,
                                mime: DerivativePolicy.standard.screen.mimeType, persistBytes: request.persistBytes)
        }
        if let dHash = request.dHash {
            try db.run("UPDATE item SET dhash = ? WHERE id = ?", [.integer(Int64(bitPattern: dHash)), .text(itemID.storageString)])
        }
        return .imported(itemID)
    }

    func mutateItem(_ id: UUID, field: String, value: FieldValue, batch: UUID? = nil) throws {
        try db.transaction {
            guard try itemExists(id) else { throw LibraryError("item not found") }
            let observed = try loadField(entity: .item, id: id, field: field).entries.map(\.stamp)
            let live = try loadLiveness(id).entries.map(\.stamp)
            let op = try makeOp(batch: batch, entity: .item, id: id,
                                action: .setField(field: field, value: value, observed: observed, observedLiveness: live))
            try apply(op)
        }
    }

    @discardableResult
    func ensureTag(name: String, kind: TagKind, batch: UUID?) throws -> UUID {
        let display = TagIdentity.displayName(name)
        let normalized = TagIdentity.normalize(display)
        if normalized.isEmpty { throw LibraryError("tag name is empty") }
        let id = TagIdentity.id(groupID: groupID, kind: kind, normalized: normalized)
        if try tagExists(id) { return id }
        let op = try makeOp(batch: batch, entity: .tag, id: id,
                            action: .createTag(kind: kind, displayName: display, normalizedName: normalized))
        try apply(op)
        return id
    }

    func addMembership(itemID: UUID, set: String, element: UUID, batch: UUID?) throws {
        if try loadSet(itemID: itemID, set: set).contains(element) { return }
        let region: NormalizedRect? = nil
        let op = try makeOp(batch: batch, entity: .item, id: itemID,
                            action: .addToSet(set: set, element: element, addTag: UUID(), region: region))
        try apply(op)
        let observed = try loadLiveness(itemID).entries.map(\.stamp)
        let live = try makeOp(batch: batch, entity: .item, id: itemID, action: .writeLiveness(.alive, observed: observed))
        try apply(live)
    }

    func removeMembership(itemID: UUID, set: String, element: UUID, batch: UUID?) throws {
        var setValue = try loadSet(itemID: itemID, set: set)
        let observed = setValue.liveTags(for: element)
        guard !observed.isEmpty else { return }
        let op = try makeOp(batch: batch, entity: .item, id: itemID,
                            action: .removeFromSet(set: set, element: element, observedAddTags: observed))
        try apply(op)
    }

    func apply(_ op: LibraryOperation) throws {
        if op.groupID != groupID { throw LibraryError("operation group does not match this catalog") }
        if op.schemaVersion != LibrarySchema.version { throw LibraryError("unsupported operation schema \(op.schemaVersion)") }
        if try opExists(op.id) { return }
        try insertOp(op)
        note(op)
        switch op.action {
        case .createItem(let body):
            try applyCreate(op, body)
        case .setField(let field, let value, let observed, let observedLiveness):
            try mutateRegister(entity: op.entityType, id: op.entityID, field: field, value: value, stamp: op.hlc, observed: observed)
            if op.entityType == .item {
                try mutateLiveness(itemID: op.entityID, value: .alive, stamp: op.hlc, observed: observedLiveness)
                try refresh(op.entityID, stamp: op.hlc)
            } else {
                try applyName(op.entityType, op.entityID, field: field)
            }
        case .addToSet(let set, let element, let addTag, let region):
            var membership = try loadSet(itemID: op.entityID, set: set)
            membership.add(element: element, tag: addTag, region: region)
            try saveSet(itemID: op.entityID, set: set, membership)
            try refresh(op.entityID, stamp: op.hlc)
        case .removeFromSet(let set, let element, let observedAddTags):
            var membership = try loadSet(itemID: op.entityID, set: set)
            membership.remove(element: element, observedTags: observedAddTags)
            try saveSet(itemID: op.entityID, set: set, membership)
            try refresh(op.entityID, stamp: op.hlc)
        case .writeLiveness(let value, let observed):
            try mutateLiveness(itemID: op.entityID, value: value, stamp: op.hlc, observed: observed)
            try refresh(op.entityID, stamp: op.hlc)
        case .createTag(let kind, let display, let normalized):
            let expected = TagIdentity.id(groupID: groupID, kind: kind, normalized: normalized)
            guard op.entityID == expected else { throw LibraryError("tag id does not match its normalized name") }
            try db.run(
                "INSERT OR IGNORE INTO tag(id, group_id, kind, normalized_name, display_name) VALUES(?, ?, ?, ?, ?)",
                [.text(op.entityID.storageString), .text(groupID.storageString), .text(kind.rawValue), .text(normalized), .text(display)]
            )
        case .createAlbum(let name, let kind):
            try db.run(
                "INSERT OR IGNORE INTO album(id, group_id, name, kind) VALUES(?, ?, ?, ?)",
                [.text(op.entityID.storageString), .text(groupID.storageString), .text(name), .text(kind.rawValue)]
            )
        case .createPlace(let name, let latitude, let longitude):
            try db.run(
                "INSERT OR IGNORE INTO place(id, group_id, name, latitude, longitude) VALUES(?, ?, ?, ?, ?)",
                [.text(op.entityID.storageString), .text(groupID.storageString), .text(name), latitude.map(SQLiteValue.double) ?? .null, longitude.map(SQLiteValue.double) ?? .null]
            )
        case .createFolder(let name, let parentID):
            let parent = resolvedParent(folderID: op.entityID, requested: parentID)
            try db.run(
                "INSERT OR IGNORE INTO folder(id, group_id, name, parent_id) VALUES(?, ?, ?, ?)",
                [.text(op.entityID.storageString), .text(groupID.storageString), .text(name), parent.map { .text($0.storageString) } ?? .null]
            )
        case .setFolderParent(let parentID):
            let parent = resolvedParent(folderID: op.entityID, requested: parentID)
            try db.run("UPDATE folder SET parent_id = ? WHERE id = ?", [parent.map { .text($0.storageString) } ?? .null, .text(op.entityID.storageString)])
        case .addFile(let file):
            let parents = try LibraryJSON.encode(file.parentIDs.map(\.storageString))
            try db.run(
                "INSERT OR IGNORE INTO item_file(id, item_id, version_no, parent_ids, blob_id, sha256, byte_count, mime, filename, role, created_wall) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                [.text(file.fileID.storageString), .text(op.entityID.storageString), .integer(Int64(file.versionNo)), .text(parents),
                 .text(file.blobID.storageString), .text(file.sha256Hex), .integer(file.byteCount), .text(file.mime),
                 file.filename.map(SQLiteValue.text) ?? .null, .text(file.role), .integer(op.hlc.wallMicros)]
            )
            try refresh(op.entityID, stamp: op.hlc)
        }
    }

    func applyCreate(_ op: LibraryOperation, _ body: CreateItem) throws {
        var facts = ItemFacts(id: op.entityID, kind: body.kind, author: op.deviceID, createdWall: op.hlc.wallMicros,
                               createdLogical: op.hlc.logical, source: body.source, sourceRef: body.sourceRef)
        facts.liveness.write(value: .alive, stamp: op.hlc, observed: [])
        if let title = body.title { facts.title.write(value: .string(title), stamp: op.hlc, observed: []) }
        if let caption = body.caption { facts.caption.write(value: .string(caption), stamp: op.hlc, observed: []) }
        if let type = body.documentType { facts.docType.write(value: .string(type), stamp: op.hlc, observed: []) }
        if let issuer = body.issuer { facts.issuer.write(value: .string(issuer), stamp: op.hlc, observed: []) }
        if let expires = body.expires { facts.expires.write(value: .date(expires), stamp: op.hlc, observed: []) }
        facts.captured = body.captured
        facts.filenameDate = body.filenameDate
        facts.importDate = body.importDate
        facts.sha256 = body.sha256Hex
        facts.duplicateOf = body.duplicateOf
        facts.byteCount = body.byteCount
        facts.mime = body.mime
        facts.filename = body.filename
        facts.width = body.width
        facts.height = body.height
        facts.pageCount = body.pageCount
        facts.originalBlob = body.blobID
        facts.camera = body.camera
        facts.lens = body.lens
        facts.gpsLatitude = body.gpsLatitude
        facts.gpsLongitude = body.gpsLongitude
        facts.headFileID = UUID()
        facts.editedWall = op.hlc.wallMicros
        facts.editedLogical = op.hlc.logical
        let names = try names(for: body.tags.map(\.tagID))
        facts.tagNames = names.tags
        facts.personNames = names.people
        try saveField(.item, op.entityID, "liveness", livenessField(facts.liveness))
        try saveField(.item, op.entityID, ItemField.title, facts.title)
        try saveField(.item, op.entityID, ItemField.caption, facts.caption)
        try saveField(.item, op.entityID, ItemField.docType, facts.docType)
        try saveField(.item, op.entityID, ItemField.issuer, facts.issuer)
        try saveField(.item, op.entityID, ItemField.expires, facts.expires)
        let parents = "[]"
        try db.run(
            "INSERT INTO item_file(id, item_id, version_no, parent_ids, blob_id, sha256, byte_count, mime, filename, role, created_wall) VALUES(?, ?, 1, ?, ?, ?, ?, ?, ?, 'original', ?)",
            [.text(facts.headFileID.storageString), .text(op.entityID.storageString), .text(parents), .text(body.blobID.storageString),
             .text(body.sha256Hex), .integer(body.byteCount), .text(body.mime), body.filename.map(SQLiteValue.text) ?? .null, .integer(op.hlc.wallMicros)]
        )
        for link in body.tags {
            try db.run(
                "INSERT OR IGNORE INTO membership(item_id, set_name, element_id, add_tag, removed, region_json) VALUES(?, 'tags', ?, ?, 0, NULL)",
                [.text(op.entityID.storageString), .text(link.tagID.storageString), .text(link.addTag.storageString)]
            )
        }
        for suggested in body.suggestedTagNames {
            let display = TagIdentity.displayName(suggested)
            let normalized = TagIdentity.normalize(display)
            if normalized.isEmpty { continue }
            try db.run(
                "INSERT OR IGNORE INTO suggested_tag(item_id, normalized_name, display_name, accepted) VALUES(?, ?, ?, 0)",
                [.text(op.entityID.storageString), .text(normalized), .text(display)]
            )
        }
        try db.run("INSERT INTO item_row(item_id) VALUES(?)", [.text(op.entityID.storageString)])
        facts.rowID = db.lastRowID
        try insertItem(facts)
    }

    func refresh(_ id: UUID, stamp: ClockStamp? = nil) throws {
        guard try itemExists(id) else { return }
        var facts = try loadFacts(id)
        if let stamp, (stamp.wallMicros > facts.editedWall
            || (stamp.wallMicros == facts.editedWall && stamp.logical >= facts.editedLogical)) {
            facts.editedWall = stamp.wallMicros
            facts.editedLogical = stamp.logical
        }
        try updateItem(facts)
    }

    func makeOp(batch: UUID?, entity: EntityType, id: UUID, action: OperationAction) throws -> LibraryOperation {
        deviceSeq += 1
        let stamp = HybridClock.tick(now: now(), last: lastStamp, deviceID: deviceID)
        lastStamp = stamp
        return LibraryOperation(id: UUID(), groupID: groupID, deviceID: deviceID, deviceSeq: deviceSeq, batchID: batch,
                         hlc: stamp, entityType: entity, entityID: id, action: action)
    }

    func note(_ op: LibraryOperation) {
        guard op.deviceID == deviceID else { return }
        if op.deviceSeq > deviceSeq { deviceSeq = op.deviceSeq }
        if lastStamp == nil || op.hlc.wallMicros > lastStamp!.wallMicros
            || (op.hlc.wallMicros == lastStamp!.wallMicros && op.hlc.logical >= lastStamp!.logical) {
            lastStamp = op.hlc
        }
    }

    func importDate() -> DateSpec {
        let parts = CivilCalendar.parts(micros: now())
        return DateSpec.second(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour,
                                minute: parts.minute, second: parts.second, origin: .importTime)
            ?? DateSpec(startMicros: 0, endMicros: CivilCalendar.microsPerSecond, precision: .second, certainty: .exact, origin: .importTime)
    }

    func writeBytes(_ data: Data, role: ObjectRole, blobID: UUID) throws {
        let url = fileURL(ObjectLayout.relativePath(role: role, blobID: blobID))
        try data.write(to: url, options: .atomic)
    }

    func storeDerivative(itemID: UUID, role: DerivativeRole, bytes: Data, maxEdge: Int, mime: String, persistBytes: Bool) throws {
        var facts = try loadFacts(itemID)
        let blob = UUID()
        let objectRole: ObjectRole = role == .thumbnail ? .thumbnail : .screen
        if persistBytes { try writeBytes(bytes, role: objectRole, blobID: blob) }
        try db.run(
            "INSERT INTO derivative(item_file_id, role, blob_id, max_edge, mime, byte_count) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(item_file_id, role) DO UPDATE SET blob_id = excluded.blob_id, max_edge = excluded.max_edge, mime = excluded.mime, byte_count = excluded.byte_count",
            [.text(facts.headFileID.storageString), .text(role.rawValue), .text(blob.storageString), .integer(Int64(maxEdge)), .text(mime), .integer(Int64(bytes.count))]
        )
        if role == .thumbnail { facts.thumbnailBlob = blob } else { facts.screenBlob = blob }
        try updateItem(facts)
    }
}
