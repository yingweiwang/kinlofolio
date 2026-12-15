import XCTest
@testable import KinlofolioCatalog
@testable import KinlofolioLibrary

final class CatalogTests: XCTestCase {
    func testImportSearchDatesTagsAndDuplicates() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let reunion = try importPhoto(catalog, caption: "北京家庭聚会", filename: "IMG_19850704.jpg",
                                       captured: DateSpec.day(year: 1985, month: 7, day: 4, origin: .exif),
                                       bytes: Data("reunion".utf8), sourceRef: "asset-1")
        let tokyo = try importPhoto(catalog, caption: "东京旅行", filename: "tokyo.jpg",
                                     captured: DateSpec.day(year: 2019, month: 4, day: 1, origin: .exif),
                                     bytes: Data("tokyo".utf8))
        let english = try importPhoto(catalog, caption: "family reunion in Beijing", filename: "notes café.jpg",
                                       captured: DateSpec.day(year: 1986, month: 5, day: 1, origin: .exif), bytes: Data("english".utf8))
        _ = tokyo
        XCTAssertEqual(try catalog.search(LibraryQuery(text: "家庭", kinds: [.photo])).map(\.id), [reunion])
        XCTAssertEqual(try catalog.search(LibraryQuery(text: "北京")).map(\.id), [reunion])
        XCTAssertTrue(try catalog.search(LibraryQuery(text: "东京")).map(\.id).contains(tokyo))
        XCTAssertFalse(try catalog.search(LibraryQuery(text: "北家")).map(\.id).contains(reunion))
        XCTAssertEqual(try catalog.search(LibraryQuery(text: "Family")).map(\.id), [english])
        XCTAssertEqual(try catalog.search(LibraryQuery(text: "cafe")).map(\.id), [english])

        let year = try XCTUnwrap(DateSpec.year(1985))
        let in1985 = try catalog.search(LibraryQuery(date: DateConstraint(mode: .overlaps, startMicros: year.startMicros, endMicros: year.endMicros)))
        XCTAssertEqual(in1985.map(\.id), [reunion])
        let decade = try XCTUnwrap(DateSpec.decade(containing: 1972, origin: .user))
        try catalog.setUserDate(decade, itemIDs: [tokyo])
        let seventies = try catalog.search(LibraryQuery(date: DateConstraint(mode: .overlaps, startMicros: decade.startMicros, endMicros: decade.endMicros)))
        XCTAssertEqual(seventies.map(\.id), [tokyo])
        XCTAssertTrue(try XCTUnwrap(catalog.detail(tokyo)).summary.needsDateReview)
        XCTAssertEqual(try catalog.search(LibraryQuery(dateQuality: .needsReview)).map(\.id), [tokyo])

        let person = try catalog.addTag(named: "Grandma", kind: .person, to: [reunion, english])
        let topic = try catalog.addTag(named: "家庭", kind: .general, to: [reunion])
        XCTAssertEqual(person, try catalog.addTag(named: "grandma", kind: .person, to: []))
        let both = try catalog.search(LibraryQuery(text: "聚会", tagAll: [person, topic], favoriteOnly: false))
        XCTAssertEqual(both.map(\.id), [reunion])
        try catalog.setFavorite(true, itemIDs: [reunion])
        XCTAssertEqual(try catalog.search(LibraryQuery(date: DateConstraint(mode: .overlaps, startMicros: year.startMicros, endMicros: year.endMicros), tagAll: [person], favoriteOnly: true)).map(\.id), [reunion])
        try catalog.removeTag(topic, from: [reunion])
        XCTAssertFalse(try catalog.search(LibraryQuery(tagAll: [topic])).map(\.id).contains(reunion))

        let again = try catalog.importOriginal(ImportRequest(original: Data("reunion".utf8), mime: "image/jpeg", filename: "copy.jpg", kind: .photo, source: .picker, sourceRef: "other"))
        XCTAssertEqual(again, .exactDuplicate(existing: reunion))
        let sameSource = try catalog.importOriginal(ImportRequest(original: Data("different".utf8), mime: "image/jpeg", kind: .photo, source: .synthetic, sourceRef: "asset-1"))
        XCTAssertEqual(sameSource, .exactDuplicate(existing: reunion))

        let kept = try catalog.importOriginal(ImportRequest(original: Data("reunion".utf8), mime: "image/jpeg", kind: .photo, source: .files, duplicatePolicy: .keepFlagged))
        guard case .imported(let duplicateID) = kept else {
            return XCTFail("expected a flagged duplicate")
        }
        XCTAssertEqual(try catalog.detail(duplicateID)?.summary.duplicateOf, reunion)
    }

    func testSearchCombinesRecordTagIDsWithTextAndRespectsFilters() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let tagged = try importPhoto(catalog, caption: "Portrait", bytes: Data("portrait".utf8))
        let textMatch = try importPhoto(catalog, caption: "New alias", bytes: Data("text match".utf8))
        let unrelated = try importPhoto(catalog, caption: "Landscape", bytes: Data("landscape".utf8))
        let stableTag = try catalog.addTag(named: "kinlofolio entity " + UUID().uuidString, kind: .general, to: [tagged])
        let initial = try catalog.search(LibraryQuery(text: "Old alias"), matchingTagIDs: [stableTag])
        XCTAssertEqual(initial.map(\.id), [tagged])
        let renamed = try catalog.search(LibraryQuery(text: "New alias"), matchingTagIDs: [stableTag])
        XCTAssertEqual(Set(renamed.map(\.id)), [tagged, textMatch])
        XCTAssertFalse(renamed.map(\.id).contains(unrelated))
        let filtered = try catalog.search(LibraryQuery(text: "New alias", tagAll: [stableTag]), matchingTagIDs: [stableTag])
        XCTAssertEqual(filtered.map(\.id), [tagged])
    }

    func testFileDateAndAudienceRemainIndependentFromEditsAndTags() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let fileDate = try XCTUnwrap(DateSpec.day(year: 2020, month: 5, day: 3, origin: .exif))
        let photo = try importPhoto(catalog, caption: "Portrait", captured: fileDate, bytes: Data("portrait".utf8))
        let tagID = try catalog.addTag(named: "Portrait", kind: .general, to: [photo])
        let personID = UUID()
        try catalog.updateAudience(adding: [personID], removing: [], on: [photo])
        let editedDate = try XCTUnwrap(DateSpec.day(year: 2021, month: 2, day: 4))
        try catalog.setUserDate(editedDate, itemIDs: [photo])

        let edited = try XCTUnwrap(catalog.detail(photo))
        XCTAssertEqual(edited.fileDate, fileDate)
        XCTAssertEqual(edited.effectiveDate, editedDate)
        XCTAssertEqual(edited.audienceIDs, [personID])
        XCTAssertEqual(edited.tags.map(\.id), [tagID])

        try catalog.updateAudience(adding: [], removing: [personID], on: [photo])
        try catalog.setUserDate(nil, itemIDs: [photo])
        let reset = try XCTUnwrap(catalog.detail(photo))
        XCTAssertTrue(reset.audienceIDs.isEmpty)
        XCTAssertEqual(reset.tags.map(\.id), [tagID])
        XCTAssertEqual(reset.effectiveDate, fileDate)
    }

    func testTagQueryCanFilterMixedMemoriesByMediaType() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let requests: [ImportRequest] = [.photo, .video, .document].map { kind in
            ImportRequest(original: Data(kind.rawValue.utf8), mime: "application/octet-stream",
                          kind: kind, source: .files, tags: [(name: "Family gathering", kind: .general)])
        }
        _ = try catalog.importMany(requests)
        let tag = try XCTUnwrap(catalog.tags().first)
        var query = LibraryQuery(kinds: [.photo, .video], tagAll: [tag.id])
        XCTAssertEqual(Set(try catalog.search(query).map(\.kind)), [.photo, .video])
        query.kinds = [.photo]
        XCTAssertEqual(try catalog.search(query).map(\.kind), [.photo])
        query.kinds = [.video]
        XCTAssertEqual(try catalog.search(query).map(\.kind), [.video])
    }

    func testImportAppliesDefaultAudienceOnlyToNewItems() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let family = UUID()
        let originalAudience = UUID()
        let photo = ImportRequest(original: Data("photo".utf8), mime: "image/jpeg", kind: .photo, source: .files)
        let document = ImportRequest(original: Data("document".utf8), mime: "text/plain", kind: .document, source: .files)
        let scan = ImportRequest(original: Data("scan".utf8), mime: "application/pdf", kind: .scan, source: .files)
        let original = try catalog.importMany([scan], audienceID: originalAudience)
        guard case .imported(let scanID) = original.first else { return XCTFail("Scan import failed") }
        let result = try catalog.importMany([photo, document, scan], audienceID: family)
        guard case .imported(let photoID) = result[0], case .imported(let documentID) = result[1] else {
            return XCTFail("Photo or document import failed")
        }
        XCTAssertEqual(result[2], .exactDuplicate(existing: scanID))
        XCTAssertEqual(try catalog.detail(photoID)?.audienceIDs, [family])
        XCTAssertEqual(try catalog.detail(documentID)?.audienceIDs, [family])
        XCTAssertEqual(try catalog.detail(scanID)?.audienceIDs, [originalAudience])
    }

    func testBackupRoundTripPreservesCatalogAndMediaAndRejectsEscapingPaths() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: work) }
        let snapshot = work.appendingPathComponent("snapshot")
        let group = snapshot.appendingPathComponent(catalog.groupID.storageString)
        try manager.createDirectory(at: group, withIntermediateDirectories: true)
        let photo = Data(repeating: 0x4A, count: 1_100_000)
        let id = try importPhoto(catalog, caption: "In the backup", filename: "photo.jpg", bytes: photo)
        let mediaKinds: [ItemKind] = [.video, .document, .scan]
        let additionalItems = mediaKinds.map { kind in
            ImportRequest(original: Data(kind.rawValue.utf8), mime: "application/octet-stream",
                          kind: kind, source: .files, tags: [(name: "Family gathering", kind: .general)])
        }
        _ = try catalog.importMany(additionalItems)
        try catalog.writeBackup(to: group.appendingPathComponent("catalog.sqlite"))
        try manager.copyItem(at: catalog.directory.appendingPathComponent("objects"),
                             to: group.appendingPathComponent("objects"))
        let entities = Data(#"{"people":[],"families":[],"memberships":[]}"#.utf8)
        try entities.write(to: snapshot.appendingPathComponent("Entities.json"))
        try catalog.setCaption("Changed after backup", itemID: id)

        let backup = work.appendingPathComponent("backup.kinlofolio")
        let restored = work.appendingPathComponent("restored")
        try LibraryBackup.write(snapshot: snapshot, to: backup, groups: [catalog.groupID])
        try LibraryBackup.unpack(backup, into: restored, groups: [catalog.groupID])
        let reopened = try Catalog(directory: restored.appendingPathComponent(catalog.groupID.storageString),
                                   groupID: catalog.groupID, deviceID: catalog.deviceID)
        let item = try XCTUnwrap(reopened.detail(id)?.summary)
        XCTAssertEqual(item.caption, "In the backup")
        XCTAssertEqual(try reopened.bytes(relativePath: XCTUnwrap(item.originalPath)), photo)
        XCTAssertEqual(try Data(contentsOf: restored.appendingPathComponent("Entities.json")), entities)
        let tag = try XCTUnwrap(reopened.tags().first)
        let linkedMedia = try reopened.search(LibraryQuery(kinds: [.photo, .video], tagAll: [tag.id]))
        let linkedDocuments = try reopened.search(LibraryQuery(kinds: [.document, .scan], tagAll: [tag.id]))
        XCTAssertEqual(linkedMedia.map(\.kind), [.video])
        XCTAssertEqual(Set(linkedDocuments.map(\.kind)), [.document, .scan])
        for restoredItem in linkedMedia + linkedDocuments {
            let path = try XCTUnwrap(restoredItem.originalPath)
            XCTAssertEqual(try reopened.bytes(relativePath: path), Data(restoredItem.kind.rawValue.utf8))
        }

        let database = try SQLiteConnection(path: backup.path)
        try database.run("INSERT INTO backup_file(path) VALUES(?)", [.text("../outside")])
        XCTAssertThrowsError(try LibraryBackup.unpack(backup, into: work.appendingPathComponent("unsafe"),
                                                       groups: [catalog.groupID]))
        XCTAssertFalse(manager.fileExists(atPath: work.appendingPathComponent("outside").path))
    }

    func testRetiringBundledSamplesPreservesImportedPhotos() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }

        func photo(_ name: String, source: ItemSource, reference: String) throws -> UUID {
            let result = try catalog.importOriginal(ImportRequest(
                original: Data(name.utf8), mime: "image/png", filename: "sample-0.png",
                kind: .photo, source: source, sourceRef: reference
            ))
            guard case .imported(let id) = result else {
                throw CocoaError(.fileWriteUnknown)
            }
            return id
        }

        let liveSample = try photo("Generated one", source: .synthetic, reference: "sample-v3-0")
        let deletedSample = try photo("Generated two", source: .synthetic, reference: "sample-v3-1")
        let imported = try photo("Imported photo", source: .files, reference: "sample-v3-0")
        let unrelated = try photo("Other synthetic photo", source: .synthetic, reference: "sample-v3-2-copy")
        try catalog.tombstone(itemIDs: [deletedSample])
        try catalog.retireBundledSamplePhotos()
        try catalog.retireBundledSamplePhotos()

        XCTAssertEqual(try catalog.detail(liveSample)?.summary.visible, false)
        XCTAssertEqual(Set(try catalog.search(LibraryQuery(kinds: [.photo])).map(\.id)), [imported, unrelated])
        XCTAssertTrue(try catalog.search(LibraryQuery(kinds: [.photo], deletedOnly: true)).isEmpty)
    }

    func testAlbumsPlacesFoldersVersionsOCRAndTrash() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let photo = try importPhoto(catalog, caption: "kitchen", bytes: Data("photo".utf8))
        let album = try catalog.createAlbum(name: "Family")
        try catalog.addToAlbum(album, items: [photo])
        XCTAssertEqual(try catalog.search(LibraryQuery(albumID: album)).map(\.id), [photo])
        let place = try catalog.createPlace(name: "Beijing", latitude: 39.9, longitude: 116.4)
        try catalog.assignPlace(place, items: [photo])
        XCTAssertEqual(try catalog.search(LibraryQuery(text: "Beijing")).map(\.id), [photo])
        XCTAssertEqual(try catalog.places().first?.count, 1)

        let folderA = try catalog.createFolder(name: "Household")
        let folderB = try catalog.createFolder(name: "Letters", parentID: folderA)
        let document = try catalog.importOriginal(ImportRequest(
            original: Data("%PDF-1.1 synthetic".utf8), mime: "application/pdf", filename: "note.pdf",
            kind: .document, source: .files, metadata: ImportMetadata(title: "Household note", documentType: "letter")
        ))
        guard case .imported(let documentID) = document else { return XCTFail("import") }
        try catalog.setFolder(folderB, itemID: documentID)
        try catalog.setDerivedOCR(itemID: documentID, text: "税单 2020")
        XCTAssertEqual(try catalog.search(LibraryQuery(text: "税单", kinds: [.document])).map(\.id), [documentID])
        XCTAssertEqual(try catalog.operations().count, try countOps(catalog))
        let beforeOCROps = try catalog.operations().count
        try catalog.setDerivedOCR(itemID: documentID, text: "税单 2020 revised")
        XCTAssertEqual(try catalog.operations().count, beforeOCROps)

        _ = try catalog.addVersion(itemID: documentID, data: Data("version-2".utf8), mime: "application/pdf", filename: "note-v2.pdf")
        let versions = try XCTUnwrap(catalog.detail(documentID)).versions
        XCTAssertEqual(versions.count, 2)
        XCTAssertEqual(versions.filter(\.isHead).count, 1)
        XCTAssertEqual(versions.first(where: { $0.versionNo == 2 })?.parentIDs.count, 1)

        try catalog.setFolderParent(folderID: folderA, parentID: folderB)
        XCTAssertNil(try catalog.folders().first { $0.id == folderA }?.parentID)

        try catalog.tombstone(itemIDs: [photo])
        XCTAssertTrue(try catalog.search(LibraryQuery(kinds: [.photo])).isEmpty)
        XCTAssertEqual(try catalog.search(LibraryQuery(kinds: [.photo], deletedOnly: true)).map(\.id), [photo])
        try catalog.restore(itemIDs: [photo])
        XCTAssertEqual(try catalog.search(LibraryQuery(kinds: [.photo])).map(\.id), [photo])

        let thumb = Data([0xFF, 0xD8, 0xFF, 0xD9])
        try catalog.attachDerivative(itemID: photo, role: .thumbnail, bytes: thumb, maxEdge: 480, mime: "image/jpeg")
        let path = try XCTUnwrap(catalog.detail(photo)?.summary.thumbnailPath)
        XCTAssertEqual(try catalog.bytes(relativePath: path), thumb)

        var pixels = [UInt8](repeating: 20, count: 72)
        let hash = DifferenceHash.hash(gray9x8: pixels)
        pixels[1] = 21
        let close = DifferenceHash.hash(gray9x8: pixels)
        try catalog.setDerivedHash(itemID: photo, dHash: hash)
        let other = try importPhoto(catalog, caption: "near", bytes: Data("near".utf8), dHash: close)
        XCTAssertEqual(try catalog.nearDuplicates(of: photo).map(\.itemID), [other])
    }

    func testReplayIsolationConflictsAndQueryOracle() throws {
        let group = UUID()
        let device = UUID()
        let original = try makeCatalog(group: group, device: device)
        defer { remove(original) }
        let photo = try importPhoto(original, caption: "start", bytes: Data("bytes".utf8))
        try original.setCaption("edited", itemID: photo)
        try original.addTag(named: "family", kind: .general, to: [photo])
        try original.setDerivedOCR(itemID: photo, text: "should not sync")
        let copy = try makeCatalog(group: group, device: UUID())
        defer { remove(copy) }
        try copy.replay(original.operations())
        XCTAssertEqual(try original.metadataDump(), try copy.metadataDump())
        XCTAssertEqual(try copy.detail(photo)?.summary.caption, "edited")
        XCTAssertNil(try copy.detail(photo)?.ocrText)

        let otherGroup = try makeCatalog()
        defer { remove(otherGroup) }
        _ = try importPhoto(otherGroup, caption: "北京家庭聚会", bytes: Data("secret".utf8))
        XCTAssertTrue(try original.search(LibraryQuery(text: "秘密")).isEmpty)
        XCTAssertNotEqual(
            TagIdentity.id(groupID: group, kind: .general, normalized: "family"),
            TagIdentity.id(groupID: otherGroup.groupID, kind: .general, normalized: "family")
        )

        let deviceA = UUID(), deviceB = UUID()
        let stampA = ClockStamp(wallMicros: 50, logical: 1, deviceID: deviceA)
        let stampB = ClockStamp(wallMicros: 50, logical: 1, deviceID: deviceB)
        let opA = LibraryOperation(id: UUID(), groupID: group, deviceID: deviceA, deviceSeq: 1, hlc: stampA, entityType: .item, entityID: photo,
                                    action: .setField(field: ItemField.caption, value: .string("alpha"), observed: [], observedLiveness: []))
        let opB = LibraryOperation(id: UUID(), groupID: group, deviceID: deviceB, deviceSeq: 1, hlc: stampB, entityType: .item, entityID: photo,
                                    action: .setField(field: ItemField.caption, value: .string("beta"), observed: [], observedLiveness: []))
        let forward = try makeCatalog(group: group, device: device)
        let reverse = try makeCatalog(group: group, device: device)
        defer { remove(forward); remove(reverse) }
        try forward.replay(original.operations())
        try reverse.replay(original.operations())
        try forward.applyOperation(opA)
        try forward.applyOperation(opB)
        try reverse.applyOperation(opB)
        try reverse.applyOperation(opA)
        XCTAssertEqual(try forward.metadataDump(), try reverse.metadataDump())
        let dump = try forward.metadataDump()
        XCTAssertTrue(dump.contains("alpha"))
        XCTAssertTrue(dump.contains("beta"))

        try oracle(original)
    }

    func testEditedSortFollowsTheLatestChange() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let older = try importPhoto(catalog, caption: "older letter", bytes: Data("older".utf8))
        let newer = try importPhoto(catalog, caption: "newer letter", bytes: Data("newer".utf8))
        XCTAssertEqual(try catalog.search(LibraryQuery(sort: .edited)).map(\.id), [newer, older])
        try catalog.setCaption("rewritten", itemID: older)
        let edited = try catalog.search(LibraryQuery(sort: .edited))
        XCTAssertEqual(edited.map(\.id), [older, newer])
        XCTAssertGreaterThan(edited[0].editedLogical, edited[1].editedLogical)
        var page = LibraryQuery(sort: .edited, limit: 1)
        let first = try catalog.search(page)
        XCTAssertEqual(first.map(\.id), [older])
        page.cursor = SortCursor(sortKey: first[0].editedWall, id: first[0].id, tie: Int64(first[0].editedLogical))
        XCTAssertEqual(try catalog.search(page).map(\.id), [newer])

        try catalog.setFavorite(true, itemIDs: [newer])
        try catalog.tombstone(itemIDs: [older])
        XCTAssertEqual(try catalog.search(LibraryQuery(favoriteOnly: true, sort: .edited)).map(\.id), [newer])
        XCTAssertEqual(try catalog.search(LibraryQuery(deletedOnly: true, sort: .added)).map(\.id), [older])
        try catalog.restore(itemIDs: [older])
        XCTAssertEqual(try catalog.search(LibraryQuery(sort: .edited)).map(\.id), [older, newer])
        try catalog.setTitle("Zebra", itemID: newer)
        try catalog.setTitle("Alpha", itemID: older)
        XCTAssertEqual(try catalog.search(LibraryQuery(sort: .title, limit: 2)).map(\.title), ["Alpha", "Zebra"])
    }

    func testKeysetPaginationAndSavedSearch() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        var ids: [UUID] = []
        for index in 0..<5 {
            let id = try importPhoto(catalog, caption: "page \(index)",
                                      captured: DateSpec.day(year: 2000 + index, month: 1, day: 2, origin: .exif),
                                      bytes: Data("page-\(index)".utf8))
            ids.append(id)
        }
        var page = LibraryQuery(sort: .dateDescending, limit: 2)
        let first = try catalog.search(page)
        XCTAssertEqual(first.count, 2)
        page.cursor = SortCursor(sortKey: first[1].sortKey, id: first[1].id)
        let second = try catalog.search(page)
        XCTAssertEqual(Set(first.map(\.id)).intersection(second.map(\.id)), [])
        XCTAssertEqual(first.count + second.count, 4)
        let saved = try catalog.saveSearch(name: "Recent", query: LibraryQuery(kinds: [.photo], limit: 2))
        XCTAssertEqual(try catalog.savedSearches().first?.id, saved)
    }

    func testImportThroughputSample() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let total = 4_000
        let requests = (0..<total).map { index -> ImportRequest in
            var metadata = ImportMetadata(caption: "memory \(index)")
            metadata.captured = DateSpec.day(year: 1980 + index % 30, month: index % 12 + 1, day: index % 28 + 1, origin: .exif)
            return ImportRequest(original: Data("n-\(index)".utf8), mime: "image/jpeg", filename: "n\(index).jpg",
                                  kind: .photo, source: .synthetic, metadata: metadata, persistBytes: false,
                                  tags: [(name: "tag-\(index % 20)", kind: .general)])
        }
        let started = Date()
        _ = try catalog.importMany(requests)
        let seconds = Date().timeIntervalSince(started)
        print("sample-import \(total) in \(seconds)s rate=\(Double(total)/seconds)/s")
        XCTAssertGreaterThan(Double(total) / seconds, 150)
    }

    func testTextQueryUsesFullTextIndex() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        _ = try importPhoto(catalog, caption: "memory 1", bytes: Data("explain".utf8))
        let compiled = try catalog.compile(LibraryQuery(text: "memory"), limited: false)
        let sql = "EXPLAIN QUERY PLAN SELECT COUNT(*) FROM \(compiled.from) WHERE \(compiled.whereSQL)"
        var lines: [String] = []
        try catalog.db.query(sql) { row in
            lines.append((0..<6).compactMap { row.text(Int32($0)) }.joined(separator: " "))
        }
        XCTAssertTrue(lines[0].contains("item_fts"))
        XCTAssertTrue(lines[0].contains("M1"))
        XCTAssertFalse(lines.joined(separator: "\n").contains("item_sort"))
    }

    func testLargeLibraryQueries() throws {
        let catalog = try makeCatalog()
        defer { remove(catalog) }
        let total = 100_000
        var requests: [ImportRequest] = []
        requests.reserveCapacity(total)
        for index in 0..<total {
            let year = 1950 + index % 77
            let month = index % 12 + 1
            let day = index % 28 + 1
            let caption: String
            if index == 1 { caption = "合成检索词" }
            else if index == 2 { caption = "zzqpeanut" }
            else { caption = "memory \(index % 17)" }
            var metadata = ImportMetadata(caption: caption)
            metadata.captured = DateSpec.day(year: year, month: month, day: day, origin: .exif)
            requests.append(ImportRequest(
                original: Data("item-\(index)".utf8), mime: "image/jpeg", filename: "p\(index).jpg",
                kind: .photo, source: .synthetic, metadata: metadata, persistBytes: false,
                tags: [(name: "tag-\(index % 100)", kind: .general)]
            ))
        }
        let started = Date()
        _ = try catalog.importMany(requests)
        let imported = Date().timeIntervalSince(started)
        let year = try XCTUnwrap(DateSpec.year(1985))
        let overlapQuery = LibraryQuery(date: DateConstraint(mode: .overlaps, startMicros: year.startMicros, endMicros: year.endMicros), limit: 1)
        let overlapStarted = Date()
        let overlap = try catalog.count(overlapQuery)
        let overlapTime = Date().timeIntervalSince(overlapStarted)
        var expectedOverlap = 0
        var expectedCombo = 0
        for index in 0..<total {
            let itemYear = 1950 + index % 77
            if itemYear == 1985 {
                expectedOverlap += 1
                if index % 100 == 7 { expectedCombo += 1 }
            }
        }
        XCTAssertEqual(overlap, expectedOverlap)
        let tag = TagIdentity.id(groupID: catalog.groupID, kind: .general, normalized: TagIdentity.normalize("tag-7"))
        let comboStarted = Date()
        let combo = try catalog.count(LibraryQuery(date: overlapQuery.date, tagAll: [tag]))
        let comboTime = Date().timeIntervalSince(comboStarted)
        XCTAssertEqual(combo, expectedCombo)
        let textStarted = Date()
        XCTAssertEqual(try catalog.count(LibraryQuery(text: "zzqpeanut")), 1)
        XCTAssertEqual(try catalog.count(LibraryQuery(text: "检索")), 1)
        XCTAssertEqual(try catalog.count(LibraryQuery(text: "memory")), total - 2)
        let textTime = Date().timeIntervalSince(textStarted)
        let timelineStarted = Date()
        let buckets = try catalog.timeline(LibraryQuery(kinds: [.photo]))
        let timelineTime = Date().timeIntervalSince(timelineStarted)
        XCTAssertEqual(buckets.reduce(0) { $0 + $1.count }, total)
        print("large-library import=\(imported)s overlap=\(overlapTime)s combo=\(comboTime)s text=\(textTime)s timeline=\(timelineTime)s")
        // Indexed queries stay well under a second on a quiet machine. Eight seconds still fails a table scan.
        XCTAssertLessThan(overlapTime, 8)
        XCTAssertLessThan(comboTime, 8)
        XCTAssertLessThan(textTime, 8)
        XCTAssertLessThan(timelineTime, 8)
        XCTAssertLessThan(imported, 420)
    }

    private func oracle(_ catalog: Catalog) throws {
        for index in 0..<40 {
            let year = 1970 + index % 20
            var metadata = ImportMetadata(title: index % 2 == 0 ? "oracle \(index)" : "样本 \(index)", caption: index % 5 == 0 ? "家庭" : "note")
            metadata.captured = DateSpec.day(year: year, month: index % 12 + 1, day: index % 27 + 1, origin: .exif)
            let kind: ItemKind = index % 4 == 0 ? .document : .photo
            let result = try catalog.importOriginal(ImportRequest(
                original: Data("oracle-\(index)".utf8), mime: "application/octet-stream", filename: "o\(index).bin",
                kind: kind, source: .synthetic, metadata: metadata, persistBytes: false,
                tags: [(name: index % 3 == 0 ? "alpha" : "beta", kind: .general)]
            ))
            if index % 6 == 0, case .imported(let id) = result {
                try catalog.setFavorite(true, itemIDs: [id])
            }
        }
        let items = try catalog.debugMatchableItems()
        let alpha = TagIdentity.id(groupID: catalog.groupID, kind: .general, normalized: "alpha")
        let year = try XCTUnwrap(DateSpec.year(1980))
        let queries = [
            LibraryQuery(kinds: [.photo], limit: 500),
            LibraryQuery(text: "家庭", limit: 500),
            LibraryQuery(text: "oracle", favoriteOnly: true, limit: 500),
            LibraryQuery(tagAll: [alpha], limit: 500),
            LibraryQuery(tagAny: [alpha], tagNone: [], limit: 500),
            LibraryQuery(kinds: [.photo], date: DateConstraint(mode: .overlaps, startMicros: year.startMicros, endMicros: year.endMicros), tagAll: [alpha], limit: 500),
            LibraryQuery(date: DateConstraint(mode: .within, startMicros: year.startMicros, endMicros: year.endMicros), limit: 500),
            LibraryQuery(dateQuality: .needsReview, limit: 500)
        ]
        for query in queries {
            let expected = Set(items.filter { query.matches($0) }.map(\.id))
            let actual = Set(try catalog.search(query).map(\.id))
            XCTAssertEqual(actual, expected, "query \(query)")
        }
    }

    private func importPhoto(_ catalog: Catalog, caption: String, filename: String = "photo.jpg",
                             captured: DateSpec? = nil, bytes: Data, sourceRef: String? = nil, dHash: UInt64? = nil) throws -> UUID {
        let result = try catalog.importOriginal(ImportRequest(
            original: bytes, mime: "image/jpeg", filename: filename, kind: .photo, source: .synthetic,
            sourceRef: sourceRef, metadata: ImportMetadata(captured: captured, caption: caption), dHash: dHash, persistBytes: true
        ))
        guard case .imported(let id) = result else { throw ImportFailure.duplicate }
        return id
    }

    private func makeCatalog(group: UUID = UUID(), device: UUID = UUID()) throws -> Catalog {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("kinlofolio-tests-\(UUID().uuidString)", isDirectory: true)
        return try Catalog(directory: directory, groupID: group, deviceID: device, now: { 1_600_000_000_000_000 })
    }

    private func remove(_ catalog: Catalog) {
        try? FileManager.default.removeItem(at: catalog.directory)
    }

    private func countOps(_ catalog: Catalog) throws -> Int { try catalog.operations().count }

    private enum ImportFailure: Error { case duplicate }
}
