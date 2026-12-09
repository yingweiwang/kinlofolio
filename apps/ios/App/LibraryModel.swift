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
    case tag(UUID), album(UUID), place(UUID)
}

enum DocumentBrowse: Hashable {
    case all, scans, favorites, needsReview, trash
    case folder(UUID)
}

struct LibraryFilters: Equatable {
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
    var tags: [TagRecord]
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
                Toggle("Favourites only", isOn: $filters.favoriteOnly)
                Toggle("Limit to a date or range", isOn: $limitDate)
                if limitDate {
                    Stepper("From \(fromYear)", value: $fromYear, in: 1...9999)
                    Stepper("Through \(throughYear)", value: $throughYear, in: 1...9999)
                }
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags) { tag in
                        Button {
                            if filters.tagIDs.contains(tag.id) {
                                filters.tagIDs.removeAll { $0 == tag.id }
                            } else {
                                filters.tagIDs.append(tag.id)
                            }
                        } label: {
                            HStack {
                                Text(tag.displayName)
                                Spacer()
                                if filters.tagIDs.contains(tag.id) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .buttonStyle(.plain)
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
    @Published var tags: [TagRecord] = []
    @Published var albums: [AlbumRecord] = []
    @Published var places: [PlaceRecord] = []
    @Published var folders: [FolderRecord] = []
    @Published var timeline: [TimelineBucket] = []
    @Published var errorMessage: String?
    @Published private(set) var revision = 0
    private let catalog: Catalog?

    init(group: PreviewGroup, directory: URL, deviceID: UUID) {
        self.group = group
        self.directory = directory
        let opened: Catalog
        do {
            opened = try Catalog(directory: directory, groupID: group.catalogID, deviceID: deviceID)
            try SampleLibrary.seedIfNeeded(opened, group: group)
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

    func reloadMemories(text: String, browse: MemoryBrowse, filters: LibraryFilters = LibraryFilters()) {
        guard let catalog else { return }
        do {
            var query = LibraryQuery(text: text.isEmpty ? nil : text, kinds: [.photo], favoriteOnly: filters.favoriteOnly, sort: filters.sort, limit: 500)
            query.date = filters.dateConstraint
            query.tagAll = filters.tagIDs
            switch browse {
            case .all, .timeline: break
            case .favorites: query.favoriteOnly = true
            case .needsReview: query.dateQuality = .needsReview
            case .trash: query.deletedOnly = true
            case .tag(let id):
                if !query.tagAll.contains(id) { query.tagAll.append(id) }
            case .album(let id): query.albumID = id
            case .place(let id): query.placeID = id
            }
            memories = try catalog.search(query)
            timeline = try catalog.timeline(LibraryQuery(kinds: [.photo], limit: 1))
            try reloadLists()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reloadDocuments(text: String, browse: DocumentBrowse, filters: LibraryFilters = LibraryFilters()) {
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
            documents = try catalog.search(query)
            try reloadLists()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func timelineItems() throws -> [ItemSummary] {
        guard let catalog else { return [] }
        return try catalog.search(LibraryQuery(kinds: [.photo, .document, .scan], sort: .dateDescending, limit: 500))
    }

    func detail(_ id: UUID) -> ItemDetail? {
        try? catalog?.detail(id)
    }

    @discardableResult
    func importRequests(_ requests: [ImportRequest]) -> [ImportResult] {
        guard let catalog else { return [] }
        do {
            let results = try catalog.importMany(requests)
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
    func addTag(named name: String, kind: TagKind, items: [UUID]) { mutate { try $0.addTag(named: name, kind: kind, to: items) } }
    func removeTag(_ id: UUID, items: [UUID]) { mutate { try $0.removeTag(id, from: items) } }
    func acceptSuggested(_ name: String, kind: TagKind, item: UUID) { mutate { try $0.acceptSuggestedTag(itemID: item, displayName: name, kind: kind) } }
    func tombstone(_ items: [UUID]) { mutate { try $0.tombstone(itemIDs: items) } }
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
        tags = try catalog.tags()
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
