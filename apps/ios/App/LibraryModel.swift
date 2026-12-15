import Darwin
import Foundation
import SwiftUI
import KinlofolioCatalog
import KinlofolioLibrary

struct PreviewGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let audience: String
    let catalogID: UUID
}

enum SampleGroups {
    static let all: [PreviewGroup] = [
        PreviewGroup(id: "personal", name: "Personal", audience: "Only you",
                     catalogID: UUID(uuidString: "A1000001-0000-4000-8000-000000000001")!),
        PreviewGroup(id: "household", name: "Household", audience: "Sample household",
                     catalogID: UUID(uuidString: "A1000001-0000-4000-8000-000000000002")!),
        PreviewGroup(id: "family", name: "Family", audience: "Sample family",
                     catalogID: UUID(uuidString: "A1000001-0000-4000-8000-000000000003")!)
    ]

    static func group(_ id: String) -> PreviewGroup {
        all.first { $0.id == id } ?? all[0]
    }
}

enum MemoryBrowse: Hashable {
    case all, favorites, timeline, needsReview, trash
    case album(UUID), place(UUID)
}

enum DocumentBrowse: Hashable {
    case all, scans, favorites, needsReview, trash
    case folder(UUID)
}

enum MemoriesMediaFilter: String, CaseIterable {
    case all = "All", photos = "Photos", videos = "Videos"

    var kinds: [ItemKind] {
        switch self {
        case .all: [.photo, .video]
        case .photos: [.photo]
        case .videos: [.video]
        }
    }
}

struct LibraryFilters: Equatable {
    var media = MemoriesMediaFilter.all
    var favoriteOnly = false
    var tagIDs: [UUID] = []
    var year: Int?
    var endYear: Int?
    var sort: LibrarySort = .dateDescending

    var dateConstraint: DateConstraint? {
        guard let year, let start = DateSpec.year(year) else { return nil }
        let end = DateSpec.year(endYear ?? year) ?? start
        let lower = min(start.startMicros, end.startMicros)
        let upper = max(start.endMicros, end.endMicros)
        return DateConstraint(mode: .overlaps, startMicros: lower, endMicros: upper)
    }
}

struct LibraryFilterForm: View {
    @Binding var filters: LibraryFilters
    let group: PreviewGroup
    var showsMediaFilter = false
    @State private var limitDate = false
    @State private var fromYear = 1985
    @State private var throughYear = 1985

    var body: some View {
        Form {
            Section("Sort") {
                Picker("Order", selection: $filters.sort) {
                    Text("Date taken, newest").tag(LibrarySort.dateDescending)
                    Text("Date taken, oldest").tag(LibrarySort.dateAscending)
                    Text("Date added").tag(LibrarySort.added)
                    Text("Title").tag(LibrarySort.title)
                    Text("Recently edited").tag(LibrarySort.edited)
                }
            }
            Section("Filters") {
                if showsMediaFilter {
                    Picker("Media", selection: $filters.media) {
                        ForEach(MemoriesMediaFilter.allCases, id: \.self) { choice in
                            Text(choice.rawValue).tag(choice)
                        }
                    }
                }
                Toggle("Favourites only", isOn: $filters.favoriteOnly)
                Toggle("Limit to a date or range", isOn: $limitDate)
                if limitDate {
                    Stepper("From \(fromYear)", value: $fromYear, in: 1...9999)
                    Stepper("Through \(throughYear)", value: $throughYear, in: 1...9999)
                }
            }
            Section {
                NavigationLink("Filter by tags") {
                    EntityTagPicker(group: group, selected: Set(filters.tagIDs)) { tag, enabled in
                        let id = tag.catalogID(in: group)
                        filters.tagIDs.removeAll { $0 == id }
                        if enabled { filters.tagIDs.append(id) }
                    }
                }
            }
        }
        .onAppear {
            limitDate = filters.year != nil
            fromYear = filters.year ?? 1985
            throughYear = filters.endYear ?? filters.year ?? 1985
        }
        .onChange(of: limitDate) { _, _ in writeDate() }
        .onChange(of: fromYear) { _, _ in writeDate() }
        .onChange(of: throughYear) { _, _ in writeDate() }
    }

    private func writeDate() {
        if limitDate {
            filters.year = min(fromYear, throughYear)
            filters.endYear = max(fromYear, throughYear)
        } else {
            filters.year = nil
            filters.endYear = nil
        }
    }
}

@MainActor
final class LibraryHost: ObservableObject {
    let root: URL
    let deviceID: UUID
    @Published private(set) var libraries: [String: GroupLibrary] = [:]

    init() {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        root = base.appendingPathComponent("Kinlofolio", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = root
        try? mutable.setResourceValues(values)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: root.path)
        if let stored = UserDefaults.standard.string(forKey: "kinlofolio.preview.deviceID"), let id = UUID(uuidString: stored) {
            deviceID = id
        } else {
            let id = UUID()
            UserDefaults.standard.set(id.uuidString, forKey: "kinlofolio.preview.deviceID")
            deviceID = id
        }
        var built: [String: GroupLibrary] = [:]
        for group in SampleGroups.all {
            built[group.id] = GroupLibrary(group: group, directory: root.appendingPathComponent(group.catalogID.storageString, isDirectory: true), deviceID: deviceID)
        }
        libraries = built
    }

    func snapshot(to directory: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let entities = root.appendingPathComponent("Entities.json")
        if manager.fileExists(atPath: entities.path) {
            try manager.copyItem(at: entities, to: directory.appendingPathComponent("Entities.json"))
        }
        for library in libraries.values {
            try library.snapshot(to: directory.appendingPathComponent(library.group.catalogID.storageString))
        }
    }

    func restore(from staged: URL, entities: EntityStore) throws {
        try EntityStore.validateBackup(in: staged)
        for group in SampleGroups.all {
            let directory = staged.appendingPathComponent(group.catalogID.storageString)
            let catalog = try Catalog(directory: directory, groupID: group.catalogID, deviceID: deviceID)
            _ = try catalog.count(LibraryQuery())
            _ = try catalog.albums()
            _ = try catalog.places()
            _ = try catalog.folders()
        }
        var protected = staged
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protected.setResourceValues(values)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: staged.path)

        func swap() throws {
            guard renameatx_np(AT_FDCWD, root.path, AT_FDCWD, staged.path, UInt32(RENAME_SWAP)) == 0 else {
                let code = POSIXErrorCode(rawValue: errno) ?? .EIO
                throw POSIXError(code)
            }
        }

        for library in libraries.values { library.closeForRestore() }
        do {
            try swap()
        } catch {
            for library in libraries.values { try? library.reopenAfterRestore(deviceID: deviceID) }
            throw error
        }

        do {
            for library in libraries.values { try library.reopenAfterRestore(deviceID: deviceID) }
            try entities.reloadFromDisk()
            ThumbnailCache.images.removeAllObjects()
        } catch {
            for library in libraries.values { library.closeForRestore() }
            do { try swap() }
            catch { throw DatabaseRecoveryError() }
            for library in libraries.values { try library.reopenAfterRestore(deviceID: deviceID) }
            try entities.reloadFromDisk()
            throw error
        }
    }

    func library(for group: PreviewGroup) -> GroupLibrary {
        libraries[group.id] ?? libraries[SampleGroups.all[0].id]!
    }
}

@MainActor
final class GroupLibrary: ObservableObject {
    let group: PreviewGroup
    let directory: URL
    @Published var memories: [ItemSummary] = []
    @Published var documents: [ItemSummary] = []
    @Published var albums: [AlbumRecord] = []
    @Published var places: [PlaceRecord] = []
    @Published var folders: [FolderRecord] = []
    @Published var timeline: [TimelineBucket] = []
    @Published var errorMessage: String?
    @Published private(set) var revision = 0
    private var catalog: Catalog?

    init(group: PreviewGroup, directory: URL, deviceID: UUID) {
        self.group = group
        self.directory = directory
        let opened: Catalog
        do {
            opened = try Catalog(directory: directory, groupID: group.catalogID, deviceID: deviceID)
            try opened.retireBundledSamplePhotos()
            try SampleLibrary.seedDocumentsIfNeeded(opened, group: group)
            #if DEBUG
            if group.id == "personal", PreviewLaunch.flag("KFSeedPhotoFixtures") {
                try SampleLibrary.seedTestPhotosIfNeeded(opened)
            }
            #endif
        } catch {
            catalog = nil
            errorMessage = error.localizedDescription
            return
        }
        catalog = opened
        do {
            try reloadLists()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func snapshot(to destination: URL) throws {
        guard let catalog else { throw CocoaError(.fileReadUnknown) }
        let manager = FileManager.default
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        try catalog.writeBackup(to: destination.appendingPathComponent("catalog.sqlite"))
        try manager.copyItem(at: directory.appendingPathComponent("objects"),
                             to: destination.appendingPathComponent("objects"))
    }

    func closeForRestore() {
        catalog = nil
    }

    func reopenAfterRestore(deviceID: UUID) throws {
        catalog = try Catalog(directory: directory, groupID: group.catalogID, deviceID: deviceID)
        try catalog?.retireBundledSamplePhotos()
        try reloadLists()
        errorMessage = nil
        revision += 1
    }

    func photosTagged(_ tagID: UUID) -> [ItemSummary] {
        itemsTagged(tagID, kinds: MemoriesMediaFilter.all.kinds)
    }

    func documentsTagged(_ tagID: UUID) -> [ItemSummary] {
        itemsTagged(tagID, kinds: [.document, .scan])
    }

    private func itemsTagged(_ tagID: UUID, kinds: [ItemKind]) -> [ItemSummary] {
        guard let catalog else { return [] }
        return (try? catalog.search(LibraryQuery(kinds: kinds, tagAll: [tagID], limit: 500))) ?? []
    }

    func reloadMemories(text: String, browse: MemoryBrowse, filters: LibraryFilters = LibraryFilters(), matchingTagIDs: [UUID] = []) {
        guard let catalog else { return }
        do {
            var query = LibraryQuery(text: text.isEmpty ? nil : text, kinds: filters.media.kinds, favoriteOnly: filters.favoriteOnly, sort: filters.sort, limit: 500)
            query.date = filters.dateConstraint
            query.tagAll = filters.tagIDs
            switch browse {
            case .all, .timeline: break
            case .favorites: query.favoriteOnly = true
            case .needsReview: query.dateQuality = .needsReview
            case .trash: query.deletedOnly = true
            case .album(let id): query.albumID = id
            case .place(let id): query.placeID = id
            }
            memories = try catalog.search(query, matchingTagIDs: matchingTagIDs)
            timeline = try catalog.timeline(LibraryQuery(kinds: filters.media.kinds, limit: 1))
            try reloadLists()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reloadDocuments(text: String, browse: DocumentBrowse, filters: LibraryFilters = LibraryFilters(), matchingTagIDs: [UUID] = []) {
        guard let catalog else { return }
        do {
            var query = LibraryQuery(text: text.isEmpty ? nil : text, kinds: browse == .scans ? [.scan] : [.document, .scan], favoriteOnly: filters.favoriteOnly, sort: filters.sort, limit: 500)
            query.date = filters.dateConstraint
            query.tagAll = filters.tagIDs
            switch browse {
            case .all, .scans: break
            case .favorites: query.favoriteOnly = true
            case .needsReview: query.dateQuality = .needsReview
            case .trash: query.deletedOnly = true
            case .folder(let id): query.folderID = id
            }
            documents = try catalog.search(query, matchingTagIDs: matchingTagIDs)
            try reloadLists()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func detail(_ id: UUID) -> ItemDetail? {
        try? catalog?.detail(id)
    }

    @discardableResult
    func importRequests(_ requests: [ImportRequest], defaultAudience: EntityLibraryTag?) -> [ImportResult] {
        guard let catalog else { return [] }
        do {
            let results = try catalog.importMany(requests, audienceID: defaultAudience?.catalogID(in: group))
            ThumbnailCache.images.removeAllObjects()
            revision += 1
            return results
        } catch {
            errorMessage = error.localizedDescription
            return []
        }
    }

    func setCaption(_ text: String, item: UUID) { mutate { try $0.setCaption(text, itemID: item) } }
    func setFavorite(_ favorite: Bool, items: [UUID]) { mutate { try $0.setFavorite(favorite, itemIDs: items) } }
    func setUserDate(_ date: DateSpec?, items: [UUID]) { mutate { try $0.setUserDate(date, itemIDs: items) } }
    func saveAudience(adding: [UUID], removing: [UUID], items: [UUID]) throws {
        guard let catalog else { throw CocoaError(.fileWriteUnknown) }
        guard !adding.isEmpty || !removing.isEmpty else { return }
        try catalog.updateAudience(adding: adding, removing: removing, on: items)
        revision += 1
    }

    func saveEntityTags(adding: [String], removing: [UUID], items: [UUID]) throws {
        guard let catalog else { throw CocoaError(.fileWriteUnknown) }
        guard !adding.isEmpty || !removing.isEmpty else { return }
        try catalog.updateTags(adding: adding, removing: removing, on: items)
        revision += 1
    }

    func moveToTrash(_ items: [UUID]) throws {
        guard let catalog else { throw CocoaError(.fileWriteUnknown) }
        try catalog.tombstone(itemIDs: items)
        revision += 1
    }

    func tombstone(_ items: [UUID]) {
        do { try moveToTrash(items) }
        catch { errorMessage = error.localizedDescription }
    }
    func restore(_ items: [UUID]) { mutate { try $0.restore(itemIDs: items) } }
    func createAlbum(name: String) { mutate { _ = try $0.createAlbum(name: name) } }
    func addToAlbum(_ album: UUID, items: [UUID]) { mutate { try $0.addToAlbum(album, items: items) } }
    func createPlace(name: String) { mutate { _ = try $0.createPlace(name: name) } }
    func assignPlace(_ place: UUID, items: [UUID]) { mutate { try $0.assignPlace(place, items: items) } }
    func createFolder(name: String) { mutate { _ = try $0.createFolder(name: name) } }
    func setFolder(_ folder: UUID?, item: UUID) { mutate { try $0.setFolder(folder, itemID: item) } }
    func setDocumentType(_ type: String?, item: UUID) { mutate { try $0.setDocumentType(type, itemID: item) } }
    func setExpires(_ date: DateSpec?, item: UUID) { mutate { try $0.setExpires(date, itemID: item) } }
    func addVersion(item: UUID, data: Data, mime: String, filename: String?) {
        mutate { _ = try $0.addVersion(itemID: item, data: data, mime: mime, filename: filename) }
    }
    func setOCR(item: UUID, text: String) { mutate { try $0.setDerivedOCR(itemID: item, text: text) } }

    func bytes(_ relative: String) -> Data? {
        try? catalog?.bytes(relativePath: relative)
    }

    private func reloadLists() throws {
        guard let catalog else { return }
        albums = try catalog.albums()
        places = try catalog.places()
        folders = try catalog.folders()
    }

    private func mutate(_ body: (Catalog) throws -> Void) {
        guard let catalog else { return }
        do {
            try body(catalog)
            revision += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}


struct EntityLibraryTag: Identifiable {
    enum Category: String, CaseIterable {
        case family = "Family tag"
        case person = "Person tag"
        case event = "Event tag"
        case house = "House tag"
    }

    let id: UUID
    let category: Category
    let alias: String
    let fallback: String

    var label: String {
        let name = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }

    var storageName: String { "kinlofolio entity " + id.uuidString.lowercased() }

    func catalogID(in group: PreviewGroup) -> UUID {
        TagIdentity.id(groupID: group.catalogID, kind: .general, normalized: TagIdentity.normalize(storageName))
    }
}

enum MediaAssociation {
    case tags, audience

    var title: String { self == .tags ? "Tags" : "Audience" }

    func id(for tag: EntityLibraryTag, in group: PreviewGroup) -> UUID {
        self == .tags ? tag.catalogID(in: group) : tag.id
    }

    func ids(in detail: ItemDetail) -> Set<UUID> {
        self == .tags ? Set(detail.tags.map(\.id)) : detail.audienceIDs
    }
}

struct EntityTagPicker: View {
    @EnvironmentObject private var entities: EntityStore
    let group: PreviewGroup
    var association: MediaAssociation = .tags
    let selected: Set<UUID>
    let onChange: (EntityLibraryTag, Bool) -> Void
    @State private var category: EntityLibraryTag.Category = .family

    var body: some View {
        List {
            Picker("Category", selection: $category) {
                ForEach(association == .tags ? EntityLibraryTag.Category.allCases : [.family, .person], id: \.self) { category in
                    Text(association == .tags ? category.rawValue : (category == .family ? "Families" : "People"))
                        .tag(category)
                }
            }
            .pickerStyle(.segmented)
            let tags = entities.libraryTags.filter { $0.category == category }
            if tags.isEmpty {
                Text("No records in this category").foregroundStyle(.secondary)
            }
            ForEach(tags) { tag in
                Toggle(tag.label, isOn: Binding(
                    get: { selected.contains(association.id(for: tag, in: group)) },
                    set: { onChange(tag, $0) }
                ))
            }
        }
        .navigationTitle(association.title)
    }
}

struct LibraryTagEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var library: GroupLibrary
    let itemIDs: [UUID]
    var association: MediaAssociation = .tags
    @State private var initialSelection: Set<UUID> = []
    @State private var selection: Set<UUID> = []
    @State private var pendingAdditions: [UUID: String] = [:]
    @State private var didLoad = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            EntityTagPicker(group: library.group, association: association, selected: selection) { tag, enabled in
                let id = association.id(for: tag, in: library.group)
                if enabled {
                    selection.insert(id)
                    if !initialSelection.contains(id) { pendingAdditions[id] = tag.storageName }
                } else {
                    selection.remove(id)
                    pendingAdditions[id] = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        do {
                            let removals = Array(initialSelection.subtracting(selection))
                            if association == .audience {
                                try library.saveAudience(adding: Array(selection.subtracting(initialSelection)),
                                                         removing: removals, items: itemIDs)
                            } else {
                                try library.saveEntityTags(adding: Array(pendingAdditions.values),
                                                           removing: removals, items: itemIDs)
                            }
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            let tagSets = itemIDs.map { id in library.detail(id).map { association.ids(in: $0) } ?? [] }
            initialSelection = tagSets.dropFirst().reduce(tagSets.first ?? []) { $0.intersection($1) }
            selection = initialSelection
        }
        .alert("Couldn’t save changes", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }
}

struct LibraryItemTagSection: View {
    @EnvironmentObject private var entities: EntityStore
    let library: GroupLibrary
    let tagIDs: Set<UUID>
    var association: MediaAssociation = .tags
    let edit: () -> Void

    var body: some View {
        Section(association.title) {
            ForEach(entities.libraryTags.filter {
                (association == .tags || $0.category == .family || $0.category == .person) && tagIDs.contains(association.id(for: $0, in: library.group))
            }) { tag in
                if association == .audience {
                    Label(tag.label, systemImage: tag.category == .family ? "person.2" : "person")
                } else {
                    LabeledContent(tag.category.rawValue, value: tag.label)
                }
            }
            Button(association == .tags ? "Edit tags" : "Edit audience", action: edit)
        }
    }
}

struct LibraryFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var applied: LibraryFilters
    @State private var draft: LibraryFilters
    let group: PreviewGroup

    let showsMediaFilter: Bool

    init(filters: Binding<LibraryFilters>, group: PreviewGroup, showsMediaFilter: Bool = false) {
        _applied = filters
        _draft = State(initialValue: filters.wrappedValue)
        self.showsMediaFilter = showsMediaFilter
        self.group = group
    }

    var body: some View {
        NavigationStack {
            LibraryFilterForm(filters: $draft, group: group, showsMediaFilter: showsMediaFilter)
                .navigationTitle("Sort and filter")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            applied = draft
                            dismiss()
                        }
                    }
                }
        }
    }
}


struct MediaDateSection: View {
    let detail: ItemDetail
    var showsDateReview = true
    let save: (DateSpec?) -> Void

    var body: some View {
        Section("Date") {
            LabeledContent("File Date", value: detail.fileDate?.displayText(in: .current) ?? "Unknown")
            LabeledContent("Date", value: detail.effectiveDate?.displayText(in: .current) ?? detail.summary.dateText)
            DateEditor(initial: detail.effectiveDate, onSave: save)
            if showsDateReview && detail.summary.needsDateReview {
                Text("This date needs a closer look.").font(.footnote).foregroundStyle(.secondary)
            }
            if !detail.dateConflicts.isEmpty {
                Text("Conflicting dates: \(detail.dateConflicts.map(\.displayText).joined(separator: ", "))")
                    .font(.footnote)
            }
        }
    }
}

struct BatchPhotoInformation: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var library: GroupLibrary
    let itemIDs: [UUID]
    @State private var editing: MediaAssociation?
    @State private var confirmingDeletion = false
    @State private var deletionError: String?

    var body: some View {
        let details = itemIDs.compactMap { library.detail($0) }
        let visibleIDs = details.filter { $0.summary.visible }.map { $0.summary.id }
        NavigationStack {
            Form {
                LibraryItemTagSection(library: library, tagIDs: commonIDs(.audience, in: details), association: .audience) {
                    editing = .audience
                }
                LibraryItemTagSection(library: library, tagIDs: commonIDs(.tags, in: details)) {
                    editing = .tags
                }
                if let first = details.first {
                    let sharedDate = details.allSatisfy { $0.effectiveDate == first.effectiveDate }
                    let sharedFileDate = details.allSatisfy { $0.fileDate == first.fileDate }
                    Section("Date") {
                        LabeledContent("File Date", value: sharedFileDate
                            ? (first.fileDate?.displayText(in: .current) ?? "Unknown") : "Multiple dates")
                        LabeledContent("Date", value: sharedDate
                            ? (first.effectiveDate?.displayText(in: .current) ?? first.summary.dateText) : "Multiple dates")
                        DateEditor(initial: sharedDate ? first.effectiveDate : nil) { date in
                            library.setUserDate(date, items: itemIDs)
                        }
                    }
                }
                Section {
                    Button("Delete all selected", role: .destructive) { confirmingDeletion = true }
                        .disabled(visibleIDs.isEmpty)
                }
            }
            .navigationTitle("Photo information")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } }
            }
            .alert("Delete all selected?", isPresented: $confirmingDeletion) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    do {
                        try library.moveToTrash(visibleIDs)
                        dismiss()
                    } catch {
                        deletionError = error.localizedDescription
                    }
                }
            } message: {
                Text(visibleIDs.count == 1 ? "Move 1 item to Recently Deleted."
                     : "Move \(visibleIDs.count) items to Recently Deleted.")
            }
            .alert("Couldn’t delete selected items", isPresented: Binding(
                get: { deletionError != nil }, set: { if !$0 { deletionError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deletionError ?? "")
            }
            .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                if let editing {
                    LibraryTagEditor(library: library, itemIDs: itemIDs, association: editing)
                }
            }
        }
    }

    private func commonIDs(_ association: MediaAssociation, in details: [ItemDetail]) -> Set<UUID> {
        let sets = details.map { association.ids(in: $0) }
        return sets.dropFirst().reduce(sets.first ?? []) { $0.intersection($1) }
    }
}
