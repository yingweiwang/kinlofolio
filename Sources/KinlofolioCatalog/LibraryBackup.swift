import Foundation
import KinlofolioLibrary

extension Catalog {
    /// Captures committed data, including changes that still reside in the WAL.
    public func writeBackup(to destination: URL) throws {
        try db.run("VACUUM INTO ?", [.text(destination.path)])
    }

    public static func validateBackup(at file: URL, groupID: UUID) throws {
        let database = try SQLiteConnection(path: file.path, readOnly: true)
        try database.execute("PRAGMA trusted_schema = OFF")
        var valid = false
        try database.query("PRAGMA quick_check") { valid = $0.text(0) == "ok" }
        guard valid,
              try database.int("SELECT count(*) FROM meta WHERE key = 'format' AND value = ?",
                               [.text(LibrarySchema.format)]) == 1,
              try database.int("SELECT count(*) FROM meta WHERE key = 'schema_version' AND value = ?",
                               [.text(String(LibrarySchema.version))]) == 1,
              try database.int("SELECT count(*) FROM op_log WHERE group_id <> ?",
                               [.text(groupID.storageString)]) == 0
        else { throw LibraryBackup.invalidFile }
    }
}

/// A single versioned file containing catalog snapshots, entity records, and media.
/// Store file contents in chunks so large media do not need to fit in memory.
public enum LibraryBackup {
    private static let chunkSize = 1_048_576

    static var invalidFile: LibraryError { LibraryError("This is not a valid Kinlofolio database backup.") }

    public static func write(snapshot: URL, to destination: URL, groups: [UUID]) throws {
        let database = try SQLiteConnection(path: destination.path)
        try database.execute("""
            PRAGMA user_version = 1;
            CREATE TABLE backup_file (id INTEGER PRIMARY KEY, path TEXT NOT NULL UNIQUE);
            CREATE TABLE backup_chunk (file_id INTEGER NOT NULL, part INTEGER NOT NULL, content BLOB NOT NULL,
                                       PRIMARY KEY (file_id, part)) WITHOUT ROWID;
            """)
        let manager = FileManager.default
        var paths = ["Entities.json"].filter {
            manager.fileExists(atPath: snapshot.appendingPathComponent($0).path)
        }
        for group in groups {
            let prefix = group.storageString
            paths.append("\(prefix)/catalog.sqlite")
            for role in [ObjectRole.original, .thumbnail, .screen] {
                let folder = "\(prefix)/objects/\(role.rawValue)"
                for name in try manager.contentsOfDirectory(atPath: snapshot.appendingPathComponent(folder).path) {
                    guard let id = UUID(uuidString: name), id.storageString == name else { continue }
                    paths.append("\(folder)/\(name)")
                }
            }
        }
        try database.transaction {
            for path in paths {
                let file = snapshot.appendingPathComponent(path)
                try database.run("INSERT INTO backup_file(path) VALUES(?)", [.text(path)])
                let id = database.lastRowID
                let input = try FileHandle(forReadingFrom: file)
                defer { try? input.close() }
                var part: Int64 = 0
                while let bytes = try input.read(upToCount: chunkSize), !bytes.isEmpty {
                    try database.run("INSERT INTO backup_chunk VALUES(?, ?, ?)",
                                     [.integer(id), .integer(part), .blob(bytes)])
                    part += 1
                }
            }
        }
    }

    public static func unpack(_ source: URL, into destination: URL, groups: [UUID]) throws {
        let names = Set(groups.map(\.storageString))
        let database = try SQLiteConnection(path: source.path, readOnly: true)
        try database.execute("PRAGMA trusted_schema = OFF")
        guard try database.int("PRAGMA user_version") == 1 else { throw invalidFile }
        let manager = FileManager.default
        try manager.createDirectory(at: destination, withIntermediateDirectories: false)
        var paths: Set<String> = []
        try database.query("SELECT id, path FROM backup_file") { row in
            guard let path = row.text(1), allowed(path, groups: names), paths.insert(path).inserted
            else { throw invalidFile }
            let file = destination.appendingPathComponent(path)
            try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard manager.createFile(atPath: file.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            var part: Int64 = 0
            try database.query("""
                SELECT part, CASE WHEN length(content) BETWEEN 1 AND ? THEN content END
                FROM backup_chunk WHERE file_id = ? ORDER BY part
                """, [.integer(Int64(chunkSize)), .integer(row.int(0))]) { chunk in
                guard chunk.int(0) == part, let bytes = chunk.blob(1) else { throw invalidFile }
                try output.write(contentsOf: bytes)
                part += 1
            }
            try output.synchronize()
        }
        for group in groups {
            let path = "\(group.storageString)/catalog.sqlite"
            guard paths.contains(path) else { throw invalidFile }
            try Catalog.validateBackup(at: destination.appendingPathComponent(path), groupID: group)
        }
    }

    private static func allowed(_ path: String, groups: Set<String>) -> Bool {
        if path == "Entities.json" { return true }
        let parts = path.components(separatedBy: "/")
        guard parts.count >= 2, groups.contains(parts[0]) else { return false }
        if parts.count == 2 { return parts[1] == "catalog.sqlite" }
        guard parts.count == 4, parts[1] == "objects",
              ObjectRole(rawValue: parts[2]) != nil,
              let id = UUID(uuidString: parts[3])
        else { return false }
        return id.storageString == parts[3]
    }
}
