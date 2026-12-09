import Foundation
import KinlofolioCatalog
import KinlofolioLibrary

enum SampleLibrary {
    static func seedIfNeeded(_ catalog: Catalog, group: PreviewGroup) throws {
        let key = "kinlofolio.sample.seeded.\(group.catalogID.storageString)"
        if UserDefaults.standard.bool(forKey: key) { return }
        if try catalog.count(LibraryQuery(limit: 1)) > 0 {
            UserDefaults.standard.set(true, forKey: key)
            return
        }
        let photos: [(String, UInt8, UInt8, UInt8, DateSpec?, String)] = [
            ("北京家庭聚会", 176, 92, 48, DateSpec.day(year: 1985, month: 7, day: 4, origin: .exif), "family"),
            ("summer 1985", 214, 164, 74, DateSpec.season(year: 1985, season: .summer, label: "summer 1985", origin: .user), "family"),
            ("1970s", 92, 110, 84, DateSpec.decade(containing: 1974, label: "1970s", origin: .user), "archive"),
            ("上海外滩", 64, 112, 148, DateSpec.year(1998, origin: .user), "travel"),
            ("childhood", 186, 120, 132, DateSpec.month(year: 1991, month: 3, label: "March 1991", origin: .user), "family"),
            ("kitchen", 150, 118, 86, DateSpec.day(year: 2016, month: 11, day: 2, origin: .exif), "home"),
            ("birthday", 196, 96, 112, DateSpec.day(year: 2004, month: 9, day: 18, origin: .exif), "family"),
            ("reunion", 120, 96, 72, DateSpec.day(year: 2012, month: 8, day: 9, origin: .exif), "family")
        ]
        var imported: [UUID] = []
        for (index, photo) in photos.enumerated() {
            let png = SyntheticPNG.swatch(red: photo.1, green: photo.2, blue: photo.3, mark: photo.0)
            let derivatives = ImageDerivatives.make(from: png)
            let result = try catalog.importOriginal(ImportRequest(
                original: png, mime: "image/png", filename: "sample-\(index).png", kind: .photo, source: .synthetic,
                thumbnail: derivatives.thumbnail, screen: derivatives.screen,
                metadata: ImportMetadata(captured: photo.4, title: photo.0, caption: photo.0),
                tags: [(name: photo.5, kind: .general)]
            ))
            if case .imported(let id) = result { imported.append(id) }
        }
        if imported.count >= 3 {
            _ = try catalog.addTag(named: "奶奶", kind: .person, to: Array(imported.prefix(3)))
            _ = try catalog.addTag(named: "家庭", kind: .general, to: [imported[0], imported[1]])
            let album = try catalog.createAlbum(name: group.name)
            try catalog.addToAlbum(album, items: Array(imported.prefix(4)))
            let place = try catalog.createPlace(name: "北京", latitude: 39.9, longitude: 116.4)
            try catalog.assignPlace(place, items: [imported[0]])
            try catalog.setFavorite(true, itemIDs: [imported[0], imported[6]])
        }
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
        UserDefaults.standard.set(true, forKey: key)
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
