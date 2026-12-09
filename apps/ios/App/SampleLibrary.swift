import Foundation
import KinlofolioCatalog
import KinlofolioLibrary

enum SampleLibrary {
    static func seedIfNeeded(_ catalog: Catalog, group: PreviewGroup) throws {
        let wanted = group.id == "personal" ? 60 : 12
        if try catalog.count(LibraryQuery(kinds: [.photo])) < wanted {
            let imported = try importSamplePhotos(catalog, limit: group.id == "personal" ? nil : 12)
            if imported.count >= 3 {
                _ = try catalog.addTag(named: "奶奶", kind: .person, to: Array(imported.prefix(8)))
                _ = try catalog.addTag(named: "家庭", kind: .general, to: Array(imported.prefix(4)))
                if try catalog.albums().isEmpty {
                    let album = try catalog.createAlbum(name: group.name)
                    try catalog.addToAlbum(album, items: Array(imported.prefix(12)))
                }
                if try catalog.places().isEmpty, let first = imported.first {
                    let place = try catalog.createPlace(name: "北京", latitude: 39.9, longitude: 116.4)
                    try catalog.assignPlace(place, items: [first])
                }
                if imported.count > 6 {
                    try catalog.setFavorite(true, itemIDs: [imported[0], imported[6]])
                }
            }
        }
        guard try catalog.count(LibraryQuery(kinds: [.document, .scan])) == 0 else { return }
        let folder = try catalog.createFolder(name: "Household")
        let note = minimalPDF(title: "Household note for \(group.name)")
        let document = try catalog.importOriginal(ImportRequest(
            original: note, mime: "application/pdf", filename: "household-note.pdf", kind: .document, source: .synthetic,
            metadata: ImportMetadata(captured: DateSpec.day(year: 2020, month: 3, day: 2, origin: .user),
                                      title: "Household note", documentType: "letter")
        ))
        if case .imported(let id) = document {
            try catalog.setFolder(folder, itemID: id)
            try catalog.setDerivedOCR(itemID: id, text: "税单 2020\nSample household document. Not a real record.")
            try catalog.setExpires(DateSpec.day(year: 2028, month: 3, day: 2, origin: .user), itemID: id)
            _ = try catalog.addTag(named: "tax", kind: .general, to: [id])
        }
        let letter = Data("A synthetic letter about a family reunion. 家庭聚会在北京。".utf8)
        _ = try catalog.importOriginal(ImportRequest(
            original: letter, mime: "text/plain", filename: "reunion.txt", kind: .document, source: .synthetic,
            metadata: ImportMetadata(title: "Reunion letter", caption: "家庭聚会在北京", documentType: "letter")
        ))
    }

    /// Eighty-four synthetic photos, several on the same day, so a continuous grid fills every row.
    private static func importSamplePhotos(_ catalog: Catalog, limit: Int?) throws -> [UUID] {
        let events: [(Int, Int, Int, String, String, UInt8, UInt8, UInt8, Int)] = [
            (2016, 11, 2, "kitchen", "home", 150, 118, 86, 6),
            (2012, 8, 9, "reunion", "family", 120, 96, 72, 8),
            (2004, 9, 18, "birthday", "family", 196, 96, 112, 6),
            (1998, 7, 12, "上海外滩", "travel", 64, 112, 148, 5),
            (1991, 3, 16, "childhood", "family", 186, 120, 132, 6),
            (1985, 7, 4, "北京家庭聚会", "family", 176, 92, 48, 8),
            (1985, 7, 17, "summer garden", "family", 214, 164, 74, 6),
            (1975, 1, 8, "1970s", "archive", 92, 110, 84, 5),
            (2019, 4, 3, "harbour", "travel", 70, 130, 160, 6),
            (2008, 6, 21, "picnic", "home", 180, 140, 70, 6),
            (2001, 12, 24, "winter", "home", 90, 120, 150, 6),
            (1995, 5, 8, "school", "archive", 140, 90, 90, 5),
            (2014, 10, 11, "market", "travel", 200, 120, 60, 6),
            (2006, 2, 14, "lanterns", "family", 210, 80, 70, 5)
        ]
        var imported: [UUID] = []
        var index = 0
        for event in events {
            for shot in 0..<event.8 {
                let day = min(28, event.2 + (shot >= 4 ? 1 : 0))
                let date = DateSpec.day(year: event.0, month: event.1, day: day, origin: .exif)
                let title = shot == 0 ? event.3 : "\(event.3) \(shot + 1)"
                let png = SyntheticPNG.swatch(
                    red: event.5 &+ UInt8(shot * 9),
                    green: event.6 &+ UInt8(shot * 5),
                    blue: event.7 &+ UInt8(shot * 7),
                    mark: title
                )
                let derivatives = ImageDerivatives.make(from: png)
                let result = try catalog.importOriginal(ImportRequest(
                    original: png, mime: "image/png", filename: "sample-\(index).png", kind: .photo, source: .synthetic,
                    sourceRef: "sample-v3-\(index)",
                    thumbnail: derivatives.thumbnail, screen: derivatives.screen,
                    metadata: ImportMetadata(captured: date, title: title, caption: title),
                    tags: [(name: event.4, kind: .general)]
                ))
                if case .imported(let id) = result { imported.append(id) }
                index += 1
                if let limit, index >= limit { return imported }
            }
        }
        return imported
    }

    private static func minimalPDF(title: String) -> Data {
        let escaped = title.replacingOccurrences(of: "(", with: "[").replacingOccurrences(of: ")", with: "]")
        let stream = "BT /F1 18 Tf 48 720 Td (\(escaped)) Tj ET"
        let objects = [
            "1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n",
            "2 0 obj << /Type /Pages /Count 1 /Kids [3 0 R] >> endobj\n",
            "3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n",
            "4 0 obj << /Length \(stream.utf8.count) >> stream\n\(stream)\nendstream endobj\n",
            "5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n"
        ]
        var body = "%PDF-1.4\n"
        var offsets: [Int] = []
        for object in objects {
            offsets.append(body.utf8.count)
            body += object
        }
        let xref = body.utf8.count
        body += "xref\n0 6\n0000000000 65535 f \n"
        for offset in offsets {
            body += String(format: "%010d 00000 n \n", offset)
        }
        body += "trailer << /Size 6 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF"
        return Data(body.utf8)
    }
}
