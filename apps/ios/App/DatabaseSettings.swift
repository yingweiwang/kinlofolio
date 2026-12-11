import Foundation
import KinlofolioCatalog
import SwiftUI
import UniformTypeIdentifiers

struct DatabaseSettings: View {
    let libraries: LibraryHost
    let entities: EntityStore
    @Binding var working: Bool

    @State private var filename = ""
    @State private var namingBackup = false
    @State private var choosingBackup = false
    @State private var restoreFile: URL?
    @State private var export: BackupExport?
    @State private var exporting = false
    @State private var status: String?

    private var cleanName: String {
        filename.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Section {
            Button("Database Backup", systemImage: "externaldrive.badge.plus") {
                let date = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
                filename = "Kinlofolio Backup \(date)"
                namingBackup = true
            }
            Button("Database Restore", systemImage: "arrow.counterclockwise") {
                choosingBackup = true
            }
            if let restoreFile {
                Text("Restore “\(restoreFile.lastPathComponent)”? This will replace your local people, families, houses, events, photos, and documents.")
                    .font(.footnote)
                Button("Restore and Replace Database", role: .destructive) {
                    self.restoreFile = nil
                    restore(restoreFile)
                }
                Button("Cancel Restore") { self.restoreFile = nil }
            }
            if working { ProgressView() }
            if let status { Text(status).font(.footnote) }
        } header: {
            Text("Database")
        } footer: {
            Text("Backs up local people, families, houses, timeline events, photos, and documents. Chats, Notes, and sign-in details are separate.")
        }
        .disabled(working)
        .alert("Name your backup", isPresented: $namingBackup) {
            TextField("Filename", text: $filename)
            Button("Continue") { createBackup() }
                .disabled(cleanName.isEmpty || cleanName.utf8.count > 200 ||
                          cleanName.rangeOfCharacter(from: .controlCharacters) != nil ||
                          cleanName.contains("/") || cleanName.contains(":") || cleanName.hasPrefix("."))
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose where to save the backup in Files after confirming the name.")
        }
        .fileImporter(isPresented: $choosingBackup, allowedContentTypes: [BackupExport.contentType]) { result in
            switch result {
            case .success(let url):
                restoreFile = url
            case .failure(let error):
                status = error.localizedDescription
            }
        }
        .fileExporter(isPresented: $exporting, document: export, contentTypes: [BackupExport.contentType],
                      defaultFilename: export?.file.lastPathComponent) { result in
            removeExport()
            switch result {
            case .success: status = "Backup saved to Files."
            case .failure(let error): status = "Backup could not be saved. \(error.localizedDescription)"
            }
        } onCancellation: {
            removeExport()
        }
    }

    private func removeExport() {
        if let export {
            try? FileManager.default.removeItem(at: export.file.deletingLastPathComponent())
        }
        export = nil
    }

    private func createBackup() {
        working = true
        status = nil
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let snapshot = folder.appendingPathComponent("snapshot")
        let name = cleanName.hasSuffix(".kinlofolio") ? cleanName : "\(cleanName).kinlofolio"
        let file = folder.appendingPathComponent(name)
        let groups = SampleGroups.all.map(\.catalogID)
        Task {
            defer { working = false }
            do {
                try libraries.snapshot(to: snapshot)
                try await Task.detached(priority: .userInitiated) {
                    try LibraryBackup.write(snapshot: snapshot, to: file, groups: groups)
                    try FileManager.default.removeItem(at: snapshot)
                }.value
                export = BackupExport(file: file)
                exporting = true
            } catch {
                try? manager.removeItem(at: folder)
                status = "Backup failed. \(String(describing: error))"
            }
        }
    }

    private func restore(_ file: URL) {
        working = true
        status = nil
        let staged = libraries.root.deletingLastPathComponent()
            .appendingPathComponent("Kinlofolio-Restore-\(UUID().uuidString)")
        let groups = SampleGroups.all.map(\.catalogID)
        Task {
            defer { working = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    let accessed = file.startAccessingSecurityScopedResource()
                    defer { if accessed { file.stopAccessingSecurityScopedResource() } }
                    let coordinator = NSFileCoordinator()
                    var coordinationError: NSError?
                    var result: Result<Void, Error>?
                    coordinator.coordinate(readingItemAt: file, options: [], error: &coordinationError) { source in
                        result = Result { try LibraryBackup.unpack(source, into: staged, groups: groups) }
                    }
                    if let coordinationError { throw coordinationError }
                    guard let result else { throw CocoaError(.fileReadUnknown) }
                    try result.get()
                }.value
                try libraries.restore(from: staged, entities: entities)
                try? FileManager.default.removeItem(at: staged)
                status = "Database restored."
            } catch {
                if !(error is DatabaseRecoveryError) {
                    try? FileManager.default.removeItem(at: staged)
                }
                status = "Restore failed. \(String(describing: error))"
            }
        }
    }
}

struct DatabaseRecoveryError: Error, CustomStringConvertible {
    var description: String { "The previous database was kept on this device for recovery." }
}

private struct BackupExport: FileDocument {
    static let contentType = UTType(filenameExtension: "kinlofolio", conformingTo: .data) ?? .data
    static let readableContentTypes = [contentType]
    let file: URL

    init(file: URL) {
        self.file = file
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let wrapper = try FileWrapper(url: file, options: [])
        wrapper.preferredFilename = file.lastPathComponent
        return wrapper
    }
}
