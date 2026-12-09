import CryptoKit
import PhotosUI
import SwiftUI

enum NotesStore {
    struct Entry: Codable, Identifiable {
        let id: UUID
        let text: String
        let created: Date
        let photo: UUID?
    }

    private static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "Notes", directoryHint: .isDirectory)
    }
    private static var file: URL { directory.appending(path: "notes.sealed") }

    static func read() throws -> [Entry] {
        try PilotFileLock.withLock(in: directory, filename: "notes.lock") { try load() }
    }

    static func append(_ text: String, photo: Data? = nil) throws -> [Entry] {
        try PilotFileLock.withLock(in: directory, filename: "notes.lock") {
            guard !text.isEmpty || photo != nil,
                  text.utf8.count <= PairedChatCrypto.maximumTextBytes,
                  photo.map({ !$0.isEmpty && $0.count <= ChatPhotoPreview.maximumNotesPhotoBytes }) ?? true
            else { throw PairedChatCrypto.Failure.invalidPhoto }

            var notes = try load()
            let id = UUID()
            notes.append(.init(id: id, text: text, created: Date(), photo: photo == nil ? nil : id))
            var localDirectory = directory
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try localDirectory.setResourceValues(properties)
            let storageKey = try key(create: true)
            let attachment = photo.map { _ in photoURL(id) }
            if let photo, let attachment {
                let sealed = try AES.GCM.seal(photo, using: storageKey, authenticating: photoContext(id))
                guard let bytes = sealed.combined else { throw CocoaError(.fileWriteUnknown) }
                try bytes.write(to: attachment, options: [.atomic, .completeFileProtection])
            }
            do {
                let clear = try JSONEncoder().encode(notes)
                guard let sealed = try AES.GCM.seal(clear, using: storageKey).combined
                else { throw CocoaError(.fileWriteUnknown) }
                try sealed.write(to: file, options: [.atomic, .completeFileProtection])
            } catch {
                if let attachment { try? FileManager.default.removeItem(at: attachment) }
                throw error
            }
            return notes
        }
    }

    static func photo(_ id: UUID) throws -> Data {
        try PilotFileLock.withLock(in: directory, filename: "notes.lock") {
            let sealed = try Data(contentsOf: photoURL(id))
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key(create: false),
                                    authenticating: photoContext(id))
        }
    }

    private static func photoURL(_ id: UUID) -> URL {
        directory.appending(path: "\(id.uuidString).photo.sealed")
    }

    private static func photoContext(_ id: UUID) -> Data {
        Data("kinlofolio/notes-photo/v1|\(id.uuidString)".utf8)
    }

    private static func load() throws -> [Entry] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key(create: false))
        return try JSONDecoder().decode([Entry].self, from: clear)
    }

    private static func key(create: Bool) throws -> SymmetricKey {
        if let data = try TestDeviceIdentity.loadPrivateValue(account: "notes-encryption-v1") {
            return SymmetricKey(data: data)
        }
        guard create else { throw CocoaError(.fileReadCorruptFile) }
        let key = SymmetricKey(size: .bits256)
        try TestDeviceIdentity.savePrivateValue(key.withUnsafeBytes { Data($0) },
                                               account: "notes-encryption-v1")
        return key
    }
}

struct NotesChatView: View {
    @State private var notes: [NotesStore.Entry] = []
    @State private var draft = ""
    @State private var errorMessage: String?
    @State private var showingSettings = false
    @State private var selection: PhotosPickerItem?
    @State private var draftPhoto: Data?
    @State private var preparingPhoto = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .trailing, spacing: 12) {
                        ForEach(notes) { note in
                            NoteBubble(note: note)
                                .padding(12)
                                .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 15))
                        }
                        Color.clear.frame(height: 1).id("last-note")
                    }
                    .padding()
                }
                .overlay {
                    if notes.isEmpty {
                        ContentUnavailableView("No notes yet", systemImage: "note.text",
                                               description: Text("Add a note for yourself."))
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: notes.count, initial: true) { _, _ in
                    scroll.scrollTo("last-note", anchor: .bottom)
                }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            }
            if let draftPhoto, let image = UIImage(data: draftPhoto) {
                HStack {
                    Image(uiImage: image)
                        .resizable().scaledToFit()
                        .frame(width: 76, height: 62)
                        .accessibilityLabel("Photo ready to save")
                    Button("Remove photo", systemImage: "xmark.circle") {
                        selection = nil
                        self.draftPhoto = nil
                    }
                    .labelStyle(.iconOnly)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
            }
            HStack(alignment: .bottom, spacing: 12) {
                PhotosPicker(selection: $selection, matching: .images) {
                    Image(systemName: "photo").padding(6)
                }
                .accessibilityLabel("Choose photo")
                .disabled(preparingPhoto)
                TextField("Note", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Button(action: addNote) {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .accessibilityLabel("Save note")
                .disabled(preparingPhoto || (note.isEmpty && draftPhoto == nil) ||
                          note.utf8.count > PairedChatCrypto.maximumTextBytes)
            }
            .padding()
            .background(.bar)
        }
        .navigationTitle("Notes")
        .toolbar {
            Button("Chat settings", systemImage: "info.circle") { showingSettings = true }
                .labelStyle(.iconOnly)
        }
        .task {
            do { notes = try NotesStore.read() }
            catch { errorMessage = "Could not read notes on this device." }
        }
        .task(id: selection) {
            guard let item = selection else { return }
            preparingPhoto = true
            errorMessage = nil
            draftPhoto = nil
            defer { if selection == item { preparingPhoto = false } }
            do {
                guard let data = try await item.loadTransferable(type: Data.self)
                else { throw PairedChatCrypto.Failure.invalidPhoto }
                let ready = try await Task.detached(priority: .userInitiated) {
                    try ChatPhotoPreview.prepareNote(data)
                }.value
                try Task.checkCancellation()
                if selection == item { draftPhoto = ready }
            } catch {
                if !Task.isCancelled, selection == item { errorMessage = "Could not prepare this photo." }
            }
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                Form {
                    Section("Chat name") { Text("Notes") }
                    Section("Members") {
                        Label("You", systemImage: "person")
                        Text("Notes are stored on this device.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("Chat settings")
                .toolbar { Button("Done") { showingSettings = false } }
            }
        }
    }

    private var note: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func addNote() {
        guard !preparingPhoto, !note.isEmpty || draftPhoto != nil,
              note.utf8.count <= PairedChatCrypto.maximumTextBytes else { return }
        do {
            notes = try NotesStore.append(note, photo: draftPhoto)
            draft = ""
            draftPhoto = nil
            selection = nil
            errorMessage = nil
        } catch {
            errorMessage = "Could not save this note on this device."
        }
    }
}


private struct NoteBubble: View {
    let note: NotesStore.Entry
    @State private var photo: UIImage?
    @State private var photoUnavailable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let photo {
                Image(uiImage: photo)
                    .resizable().scaledToFit()
                    .frame(maxWidth: 300, maxHeight: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Photo in Notes")
            } else if photoUnavailable {
                Label("Photo unavailable", systemImage: "photo")
                    .font(.footnote)
            }
            if !note.text.isEmpty {
                Text(note.text)
                    .textSelection(.enabled)
                    .accessibilityLabel("Note: \(note.text)")
            }
        }
        .task(id: note.photo) {
            guard let id = note.photo else { return }
            do {
                let data = try await Task.detached(priority: .userInitiated) { try NotesStore.photo(id) }.value
                try Task.checkCancellation()
                photo = UIImage(data: data)
                photoUnavailable = photo == nil
            } catch {
                if !Task.isCancelled { photoUnavailable = true }
            }
        }
    }
}
