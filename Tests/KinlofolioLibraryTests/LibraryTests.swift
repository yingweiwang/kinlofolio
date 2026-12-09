import XCTest
import KinlofolioCore
@testable import KinlofolioLibrary

final class LibraryTests: XCTestCase {
    func testCivilCalendarRoundTripAndKnownDays() {
        XCTAssertEqual(CivilCalendar.daysSinceUnixEpoch(year: 1970, month: 1, day: 1), 0)
        XCTAssertEqual(CivilCalendar.daysSinceUnixEpoch(year: 2000, month: 1, day: 1), 10957)
        XCTAssertEqual(CivilCalendar.parts(micros: 0).year, 1970)
        XCTAssertFalse(CivilCalendar.isValid(year: 1900, month: 2, day: 29))
        XCTAssertTrue(CivilCalendar.isValid(year: 2000, month: 2, day: 29))
        XCTAssertFalse(CivilCalendar.isValid(year: 0, month: 1, day: 1))
        var days = CivilCalendar.daysSinceUnixEpoch(year: 1900, month: 1, day: 1)
        var cursor = DateComponents()
        cursor.year = 1900
        cursor.month = 1
        cursor.day = 1
        while cursor.year! <= 2100 {
            let year = cursor.year!, month = cursor.month!, day = cursor.day!
            XCTAssertEqual(CivilCalendar.daysSinceUnixEpoch(year: year, month: month, day: day), days, "\(year)-\(month)-\(day)")
            let civil = CivilCalendar.civil(daysSinceUnixEpoch: days)
            XCTAssertEqual(civil.year, year)
            XCTAssertEqual(civil.month, month)
            XCTAssertEqual(civil.day, day)
            let micros = CivilCalendar.microseconds(year: year, month: month, day: day, hour: 3, minute: 4, second: 5)!
            let parts = CivilCalendar.parts(micros: micros)
            XCTAssertEqual(parts.hour, 3)
            XCTAssertEqual(parts.minute, 4)
            XCTAssertEqual(parts.second, 5)
            days += 1
            advance(&cursor)
        }
        let before = CivilCalendar.parts(micros: -CivilCalendar.microsPerDay)
        XCTAssertEqual(before.year, 1969)
        XCTAssertEqual(before.month, 12)
        XCTAssertEqual(before.day, 31)
    }

    func testDateSpecIntervalsSeasonsAndRanges() throws {
        let summer = try XCTUnwrap(DateSpec.season(year: 1985, season: .summer, label: "summer 1985"))
        XCTAssertEqual(summer.startMicros, CivilCalendar.microseconds(year: 1985, month: 6, day: 1))
        XCTAssertEqual(summer.endMicros, CivilCalendar.microseconds(year: 1985, month: 9, day: 1))
        XCTAssertEqual(summer.edtf, "1985-22")
        XCTAssertEqual(summer.displayText, "summer 1985")
        let parsed = try EDTF.parse(summer.edtf)
        XCTAssertEqual(parsed.startMicros, summer.startMicros)
        XCTAssertEqual(parsed.endMicros, summer.endMicros)
        XCTAssertEqual(parsed.precision, .season)

        let decade = try XCTUnwrap(DateSpec.decade(containing: 1975))
        XCTAssertEqual(decade.edtf, "197X")
        XCTAssertEqual(decade.displayText, "1970s")
        XCTAssertEqual(try EDTF.parse("197X").endMicros, decade.endMicros)
        XCTAssertNil(DateSpec.year(0))

        let day = try XCTUnwrap(DateSpec.day(year: 1985, month: 7, day: 4))
        XCTAssertTrue(summer.overlaps(day))
        XCTAssertTrue(summer.contains(day))
        XCTAssertFalse(day.contains(summer))
        XCTAssertFalse(decade.overlaps(try XCTUnwrap(DateSpec.year(1985))))

        let july = try XCTUnwrap(DateSpec.month(year: 1985, month: 7))
        let september = try XCTUnwrap(DateSpec.month(year: 1985, month: 9))
        let range = try XCTUnwrap(DateSpec.range(from: july, through: september, label: "July–Sept 1985"))
        XCTAssertEqual(range.edtf, "1985-07/1985-09")
        XCTAssertEqual(try EDTF.parse(range.edtf).endMicros, range.endMicros)
        XCTAssertEqual(range.displayText, "July–Sept 1985")
        XCTAssertTrue(range.overlaps(day))

        let wide = try XCTUnwrap(DateSpec.range(from: DateSpec.year(1983)!, through: DateSpec.year(1987)!, label: nil))
        let year = try XCTUnwrap(DateSpec.year(1985))
        XCTAssertTrue(wide.contains(year))
        XCTAssertFalse(day.contains(year))
        XCTAssertTrue(day.isWithin(year))
        XCTAssertFalse(wide.isWithin(year))

        let circa = try EDTF.parse("~1985?")
        XCTAssertEqual(circa.certainty, .approximate)
        let uncertain = try EDTF.parse("1985-07-04?")
        XCTAssertEqual(uncertain.certainty, .uncertain)
        XCTAssertEqual(uncertain.precision, .day)

        for precisionCase in [
            DateSpec.second(year: 1991, month: 3, day: 2, hour: 14, minute: 5, second: 6),
            DateSpec.day(year: 1991, month: 3, day: 2),
            DateSpec.month(year: 1991, month: 3),
            DateSpec.year(1991),
            DateSpec.season(year: 1985, season: .winter),
            DateSpec.centuryBlock(containing: 1985)
        ] {
            let spec = try XCTUnwrap(precisionCase)
            let again = try EDTF.parse(spec.edtf)
            XCTAssertEqual(again.startMicros, spec.startMicros, spec.edtf)
            XCTAssertEqual(again.endMicros, spec.endMicros, spec.edtf)
            XCTAssertEqual(again.precision, spec.precision, spec.edtf)
        }
    }

    func testEffectiveDatePrecedenceAndCaptureParsers() throws {
        let user = try XCTUnwrap(DateSpec.year(1970, origin: .user))
        let exif = try XCTUnwrap(DateSpec.day(year: 1980, month: 1, day: 2, origin: .exif))
        let filename = try XCTUnwrap(DateSpec.year(1990, certainty: .uncertain, origin: .filename))
        let imported = try XCTUnwrap(DateSpec.day(year: 2020, month: 1, day: 1, origin: .importTime))
        XCTAssertEqual(EffectiveDate.choose(user: user, exif: exif, xmp: nil, filename: filename, fileTime: nil, importTime: imported), user)
        XCTAssertEqual(EffectiveDate.choose(user: nil, exif: exif, xmp: nil, filename: filename, fileTime: nil, importTime: imported), exif)
        XCTAssertEqual(EffectiveDate.choose(user: nil, exif: nil, xmp: nil, filename: filename, fileTime: nil, importTime: imported), filename)
        XCTAssertTrue(imported.needsBetterDate)
        XCTAssertFalse(exif.needsBetterDate)
        XCTAssertTrue(try XCTUnwrap(DateSpec.decade(containing: 1970, origin: .user)).needsBetterDate)

        let parsed = try XCTUnwrap(CaptureDateParser.exif("2020:01:02 03:04:05", offset: "+08:00"))
        XCTAssertEqual(parsed.tzOffsetMinutes, 480)
        XCTAssertEqual(parsed.startMicros, CivilCalendar.microseconds(year: 2020, month: 1, day: 2, hour: 3, minute: 4, second: 5))
        XCTAssertEqual(CaptureDateParser.offsetMinutes("-05:30"), -330)
        let named = try XCTUnwrap(CaptureDateParser.filename("IMG_20190714_153045.JPG"))
        XCTAssertEqual(named.precision, .second)
        XCTAssertEqual(named.origin, .filename)
        XCTAssertEqual(named.certainty, .uncertain)
        XCTAssertEqual(try XCTUnwrap(CaptureDateParser.filename("Scan_1985.pdf")).precision, .year)
        XCTAssertEqual(try XCTUnwrap(CaptureDateParser.filename("notes-1985-07-14.txt")).precision, .day)
    }

    func testRegistersAndTagIdentity() {
        let deviceA = UUID(), deviceB = UUID()
        let stampA = ClockStamp(wallMicros: 10, logical: 0, deviceID: deviceA)
        let stampB = ClockStamp(wallMicros: 10, logical: 0, deviceID: deviceB)
        var left = MVRegister<String>()
        var right = MVRegister<String>()
        left.write(value: "A", stamp: stampA, observed: [])
        left.write(value: "B", stamp: stampB, observed: [])
        right.write(value: "B", stamp: stampB, observed: [])
        right.write(value: "A", stamp: stampA, observed: [])
        XCTAssertEqual(left.entries, right.entries)
        XCTAssertTrue(left.hasConflict)
        left.write(value: "C", stamp: ClockStamp(wallMicros: 11, logical: 0, deviceID: deviceA), observed: [stampA, stampB])
        XCTAssertEqual(left.entries.map(\.value), ["C"])

        var same = MVRegister<String>()
        let later = ClockStamp(wallMicros: 12, logical: 1, deviceID: deviceA)
        let earlier = ClockStamp(wallMicros: 12, logical: 0, deviceID: deviceA)
        same.write(value: "new", stamp: later, observed: [])
        same.write(value: "old", stamp: earlier, observed: [])
        XCTAssertEqual(same.entries.map(\.value), ["new"])

        let add1 = UUID(), add2 = UUID(), element = UUID()
        var first = ORSet()
        var second = ORSet()
        first.add(element: element, tag: add1)
        first.remove(element: element, observedTags: [add1])
        first.add(element: element, tag: add2)
        second.remove(element: element, observedTags: [add1])
        second.add(element: element, tag: add2)
        second.add(element: element, tag: add1)
        XCTAssertEqual(first.members, second.members)
        XCTAssertEqual(first.members, [element])
        XCTAssertFalse(first.liveTags(for: element).contains(add1))

        let group = UUID()
        XCTAssertEqual(TagIdentity.normalize("  Family Reunion  "), TagIdentity.normalize("family   reunion"))
        XCTAssertEqual(TagIdentity.normalize("Ｆａｍｉｌｙ"), "family")
        XCTAssertEqual(TagIdentity.normalize("家庭"), "家 庭")
        let leftID = TagIdentity.id(groupID: group, kind: .person, normalized: TagIdentity.normalize("Grandma"))
        let rightID = TagIdentity.id(groupID: group, kind: .person, normalized: TagIdentity.normalize("grandma"))
        XCTAssertEqual(leftID, rightID)
        XCTAssertNotEqual(leftID, TagIdentity.id(groupID: group, kind: .general, normalized: "grandma"))
        XCTAssertNotEqual(leftID, TagIdentity.id(groupID: UUID(), kind: .person, normalized: "grandma"))
    }

    func testClockHashSearchAndDerivatives() throws {
        let device = UUID()
        var last: ClockStamp?
        var wall: Int64 = 1_000
        for _ in 0..<5 {
            let stamp = HybridClock.tick(now: wall, last: last, deviceID: device)
            if let last { XCTAssertTrue(stamp > last || stamp.logical > last.logical) }
            last = stamp
            wall += 10
        }
        XCTAssertThrowsError(try HybridClock.receive(
            remote: ClockStamp(wallMicros: 5_000_000_000_000, logical: 0, deviceID: UUID()),
            now: 0, last: nil, localDeviceID: device, maxSkewMicros: 1_000
        ))

        XCTAssertEqual(ContentHash.sha256Hex(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(ContentHash.sha256Hex(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(
            ContentHash.sha256Hex(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        )
        let dns = UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8")!
        XCTAssertEqual(UUIDv5.make(namespace: dns, name: "www.example.com").uuidString.lowercased(), "2ed6657d-e927-568b-95e1-2665a8aea6a2")

        XCTAssertEqual(SearchText.tokens(in: "Family café"), ["family", "cafe"])
        XCTAssertEqual(SearchText.tokens(in: "北京家庭"), ["北", "京", "家", "庭"])
        XCTAssertEqual(SearchText.matchExpression("北京 family"), "\"北 京\" AND family*")
        XCTAssertTrue(SearchText.matches(indexedBody: SearchText.indexBody(["北京家庭聚会", "family reunion"]), query: "家庭"))
        XCTAssertTrue(SearchText.matches(indexedBody: SearchText.indexBody(["北京家庭聚会"]), query: "北京"))
        XCTAssertFalse(SearchText.matches(indexedBody: SearchText.indexBody(["北京家庭聚会"]), query: "北家"))
        XCTAssertFalse(SearchText.matches(indexedBody: SearchText.indexBody(["北京家庭"]), query: "东京"))
        XCTAssertTrue(SearchText.matches(indexedBody: SearchText.indexBody(["Family reunion"]), query: "famil"))
        XCTAssertNil(SearchText.matchExpression("   "))

        var pixels = [UInt8](repeating: 0, count: 72)
        let same = DifferenceHash.hash(gray9x8: pixels)
        pixels[0] = 9
        XCTAssertEqual(DifferenceHash.distance(same, same), 0)
        XCTAssertGreaterThan(DifferenceHash.distance(same, DifferenceHash.hash(gray9x8: pixels)), 0)
        XCTAssertFalse(DerivativePolicy.standard.usesOriginal(for: .browsing))
        XCTAssertFalse(DerivativePolicy.standard.usesOriginal(for: .zoom, requestedMaxEdge: 2800))
        XCTAssertTrue(DerivativePolicy.standard.usesOriginal(for: .zoom, requestedMaxEdge: 2801))
        XCTAssertTrue(DerivativePolicy.standard.usesOriginal(for: .export))
        XCTAssertEqual(DerivativePolicy.standard.screen.maxEdgePixels, 2800)
        XCTAssertEqual(DerivativePolicy.standard.thumbnail.maxEdgePixels, 480)

        let operation = LibraryOperation(
            id: UUID(), groupID: UUID(), deviceID: device, deviceSeq: 1,
            hlc: ClockStamp(wallMicros: 1, logical: 0, deviceID: device),
            entityType: .item, entityID: UUID(),
            action: .writeLiveness(.alive, observed: [])
        )
        XCTAssertEqual(operation.logicalMessageID.groupID, operation.groupID)
        XCTAssertEqual(operation.logicalMessageID.senderDeviceID, operation.deviceID)
        XCTAssertEqual(operation.logicalMessageID.messageID, operation.id)
        let encoded = try OperationJSON.data(operation)
        XCTAssertEqual(try OperationJSON.operation(encoded), operation)
        XCTAssertEqual(TombstoneRetention.purgeAfter(deletedAtMicros: 0), Int64(TombstoneRetention.days) * CivilCalendar.microsPerDay)
        let imported = try XCTUnwrap(DateSpec.second(year: 1970, month: 1, day: 1, hour: 0, minute: 0, second: 0, origin: .importTime))
        let halifax = TimeZone(secondsFromGMT: -4 * 3600)!
        XCTAssertEqual(imported.displayText(in: halifax), "31 Dec 1969, 20:00:00")
        XCTAssertEqual(imported.displayText(in: TimeZone(secondsFromGMT: 0)!), "1 Jan 1970, 00:00:00")
        XCTAssertEqual(imported.editingParts(in: halifax).day, 31)
        XCTAssertEqual(imported.editingParts(in: halifax).month, 12)
        XCTAssertEqual(imported.editingParts(in: halifax).year, 1969)
        XCTAssertEqual(imported.editingParts(in: halifax).hour, 20)
        let reunion = try XCTUnwrap(DateSpec.second(year: 2026, month: 12, day: 9, hour: 1, minute: 53, second: 0, origin: .importTime))
        XCTAssertEqual(reunion.editingParts(in: halifax).day, 8)
        XCTAssertEqual(reunion.editingParts(in: halifax).hour, 21)
        let floating = try XCTUnwrap(DateSpec.day(year: 1985, month: 7, day: 4, origin: .exif))
        XCTAssertEqual(floating.displayText(in: halifax), floating.displayText)
        XCTAssertEqual(floating.editingParts(in: halifax).day, 4)
        XCTAssertEqual(floating.editingParts(in: halifax).month, 7)
    }

    private func advance(_ components: inout DateComponents) {
        var day = components.day! + 1
        var month = components.month!
        var year = components.year!
        let lengths = [0, 31, CivilCalendar.isLeapYear(year) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        if day > lengths[month] {
            day = 1
            month += 1
            if month > 12 {
                month = 1
                year += 1
            }
        }
        components.year = year
        components.month = month
        components.day = day
    }
}
