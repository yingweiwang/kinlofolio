import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import KinlofolioCatalog
import KinlofolioLibrary

struct MemoriesTab: View {
    @ObservedObject var library: GroupLibrary
    @Binding var groupID: String
    let openSettings: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var browse: MemoryBrowse? = .all
    @State private var search = ""
    @State private var filters = LibraryFilters()
    @State private var viewerID: UUID?
    @State private var multiSelect = false
    @State private var picked: Set<UUID> = []
    @State private var densityDelta = 0
    @State private var topPhotoID: UUID?
    @State private var showFilters = false
    @State private var showTagSheet = false
    @State private var showDateSheet = false
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showFiles = false
    @State private var tagDraft = ""
    @State private var tagKind: TagKind = .general
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var didAutoOpen = false

    private var wide: Bool { horizontalSize == .regular && verticalSize == .regular }
    private var group: PreviewGroup { SampleGroups.group(groupID) }
    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    private var sectionGrain: SectionGrain {
        browse == .timeline ? .year : .flat
    }

    var body: some View {
        Group {
            if wide {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    filterList
                        .navigationTitle("Memories")
                        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
                } detail: {
                    gallery.navigationTitle(browseTitle)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack { gallery.navigationTitle("Memories") }
            }
        }
        .onAppear {
            reload()
            openFirstIfAsked()
        }
        .onChange(of: groupID) { _, _ in
            viewerID = nil
            reload()
        }
        .onChange(of: search) { _, _ in reload() }
        .onChange(of: browse) { _, _ in reload() }
        .onChange(of: filters) { _, _ in reload() }
        .onChange(of: library.revision) { _, _ in reload() }
        .alert("Memories", isPresented: errorPresented) {
            Button("OK", role: .cancel) {}
        } message: { Text(library.errorMessage ?? "") }
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })
    }

    private var filterList: some View {
        List(selection: $browse) {
            Section(group.audience) {
                browseRow(.all, "Library", "photo.on.rectangle")
                browseRow(.timeline, "Timeline", "calendar")
                browseRow(.favorites, "Favourites", "heart")
                browseRow(.needsReview, "Needs a date", "questionmark.circle")
                browseRow(.trash, "Recently deleted", "trash")
            }
            if !library.tags.filter({ $0.kind == .person }).isEmpty {
                Section("People") {
                    ForEach(library.tags.filter { $0.kind == .person }) { tag in
                        browseRow(.tag(tag.id), tag.displayName, "person", count: tag.useCount)
                    }
                }
            }
            Section("Tags") {
                ForEach(library.tags.filter { $0.kind == .general }) { tag in
                    browseRow(.tag(tag.id), tag.displayName, "tag", count: tag.useCount)
                }
            }
            Section("Places") {
                ForEach(library.places) { place in
                    browseRow(.place(place.id), place.name, "mappin", count: place.count)
                }
            }
            Section("Albums") {
                ForEach(library.albums) { album in
                    browseRow(.album(album.id), album.name, "rectangle.stack", count: album.count)
                }
            }
        }
    }

    private func browseRow(_ value: MemoryBrowse, _ title: String, _ symbol: String, count: Int? = nil) -> some View {
        Label {
            HStack {
                Text(title)
                Spacer()
                if let count { Text("\(count)").foregroundStyle(.secondary) }
            }
        } icon: { Image(systemName: symbol) }
        .tag(value)
    }

    private var gallery: some View {
        Group {
            if library.memories.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: browse == .trash ? "trash" : "photo",
                                        description: Text(emptyDetail))
            } else {
                photoGrid
            }
        }
        .searchable(text: $search, prompt: "Search photos, tags, captions")
        .toolbar { galleryToolbar }
        .sheet(isPresented: $showFilters) { filterSheet }
        .sheet(isPresented: $showTagSheet) { tagSheet }
        .sheet(isPresented: $showDateSheet) { dateSheet }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 40, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            importFiles(result)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture(onCancel: { showCamera = false }) { data in
                showCamera = false
                let request = ImportBuilder.photoRequest(data: data, filename: "camera.jpg", sourceRef: nil, source: .camera)
                library.importRequests([request])
                reload()
            }
        }
        .fullScreenCover(isPresented: viewerPresented) {
            if let viewerID {
                PhotoBrowser(library: library, itemID: viewerID, audience: group.audience, showsClose: true) {
                    self.viewerID = nil
                }
            }
        }
        .overlay { if importing { SwiftUI.ProgressView("Importing").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .onChange(of: photoItems) { _, items in importPhotos(items) }
        .simultaneousGesture(MagnificationGesture().onEnded { value in
            if value > 1.2 { densityDelta = max(-3, densityDelta - 1) }
            else if value < 0.8 { densityDelta = min(3, densityDelta + 1) }
        })
    }

    private var viewerPresented: Binding<Bool> {
        Binding(get: { viewerID != nil }, set: { if !$0 { viewerID = nil } })
    }

    private var photoGrid: some View {
        GeometryReader { geo in
            let count = columnCount(for: geo.size.width)
            ScrollView(.vertical) {
                Text(group.audience)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                if sectionGrain == .flat {
                    continuousGrid(count: count)
                } else {
                    sectionedGrid(count: count)
                }
            }
            .scrollPosition(id: $topPhotoID, anchor: .top)
            .contentMargins(.bottom, wide ? 12 : 96, for: .scrollContent)
            .overlay(alignment: .topTrailing) {
                if sectionGrain == .flat, let label = floatingDate {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 6)
                        .padding(.trailing, 10)
                        .accessibilityIdentifier("memories.date")
                }
            }
        }
        .accessibilityIdentifier("memories.grid")
    }

    private func columnCount(for width: CGFloat) -> Int {
        let tile: CGFloat = wide ? 140 : 112
        let spacing: CGFloat = 2
        let fitted = max(2, Int((width + spacing) / (tile + spacing)))
        return min(8, max(2, fitted + densityDelta))
    }

    private func continuousGrid(count: Int) -> some View {
        LazyVGrid(columns: gridColumns(count), spacing: 2) {
            ForEach(library.memories) { item in
                photoCell(item).id(item.id)
            }
        }
        .scrollTargetLayout()
        .padding(.bottom, 8)
    }

    private func sectionedGrid(count: Int) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(photoSections) { section in
                if !section.title.isEmpty {
                    Text(section.title)
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                }
                LazyVGrid(columns: gridColumns(count), spacing: 2) {
                    ForEach(section.items) { photoCell($0) }
                }
            }
        }
        .padding(.bottom, 8)
    }

    private var floatingDate: String? {
        let id = topPhotoID ?? library.memories.first?.id
        guard let item = library.memories.first(where: { $0.id == id }) else { return nil }
        let parts = CivilCalendar.parts(micros: item.sortKey)
        let names = ["", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let month = parts.month >= 1 && parts.month < names.count ? names[parts.month] : ""
        return "\(month) \(parts.year)"
    }

    private func gridColumns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 2), count: count)
    }

    private var photoSections: [PhotoSection] {
        let items = library.memories
        guard sectionGrain != .flat else { return [PhotoSection(id: "all", title: "", items: items)] }
        var result: [PhotoSection] = []
        for item in items {
            let parts = CivilCalendar.parts(micros: item.sortKey)
            let (id, title) = sectionLabel(parts)
            if result.last?.id == id {
                result[result.count - 1].items.append(item)
            } else {
                result.append(PhotoSection(id: id, title: title, items: [item]))
            }
        }
        return result
    }

    private func sectionLabel(_ parts: CivilCalendar.Parts) -> (String, String) {
        let names = ["", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        switch sectionGrain {
        case .year:
            return ("\(parts.year)", String(parts.year))
        case .month:
            let month = parts.month >= 1 && parts.month < names.count ? names[parts.month] : ""
            return ("\(parts.year)-\(parts.month)", "\(month) \(parts.year)")
        case .flat:
            return ("all", "")
        }
    }

    private func photoCell(_ item: ItemSummary) -> some View {
        Color(uiColor: .secondarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = ThumbnailCache.image(root: library.directory, relative: item.thumbnailPath ?? item.originalPath) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !multiSelect {
                    Button {
                        library.setFavorite(!item.favorite, items: [item.id])
                    } label: {
                        Image(systemName: item.favorite ? "heart.fill" : "heart")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                            .padding(5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.favorite ? "Unfavourite" : "Favourite")
                }
            }
            .overlay(alignment: .topLeading) {
                if multiSelect {
                    Image(systemName: picked.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(5)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture {
                if multiSelect {
                    if picked.contains(item.id) { picked.remove(item.id) } else { picked.insert(item.id) }
                } else {
                    viewerID = item.id
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("memory.photo")
            .accessibilityLabel("\(item.title ?? item.caption ?? "Photo"), \(item.dateText), \(group.audience)")
    }

    @ToolbarContentBuilder
    private var galleryToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu(group.name) {
                Picker("Group", selection: $groupID) {
                    ForEach(SampleGroups.all) { group in Text(group.name).tag(group.id) }
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Photo library", systemImage: "photo.on.rectangle") { showPhotos = true }
                if cameraAvailable {
                    Button("Camera", systemImage: "camera") { showCamera = true }
                }
                Button("Files", systemImage: "folder") { showFiles = true }
            } label: {
                Image(systemName: "plus")
            }
            .disabled(importing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Grid", systemImage: "square.grid.3x3") {
                Button("Larger") { densityDelta = max(-3, densityDelta - 1) }
                Button("Smaller") { densityDelta = min(3, densityDelta + 1) }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showFilters = true } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                .accessibilityLabel("Sort and filter")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(multiSelect ? "Done" : "Select") {
                multiSelect.toggle()
                if !multiSelect { picked.removeAll() }
            }
        }
        AppSettingsToolbar(open: openSettings)
        if multiSelect && !picked.isEmpty {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Tag") { showTagSheet = true }
                Button("Date") { showDateSheet = true }
                Button("Favourite") { library.setFavorite(true, items: Array(picked)) }
                if browse == .trash {
                    Button("Restore") { library.restore(Array(picked)); picked.removeAll() }
                } else {
                    Button("Delete", role: .destructive) { library.tombstone(Array(picked)); picked.removeAll() }
                }
            }
        }
    }

    private var filterSheet: some View {
        NavigationStack {
            LibraryFilterForm(filters: $filters, tags: library.tags)
                .navigationTitle("Sort and filter")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilters = false } } }
        }
    }

    private var tagSheet: some View {
        NavigationStack {
            List {
                Section("Existing tags") {
                    ForEach(library.tags) { tag in
                        Button(tag.displayName) {
                            library.addTag(named: tag.displayName, kind: tag.kind, items: Array(picked))
                            showTagSheet = false
                        }
                    }
                }
                Section("New tag") {
                    TextField("Tag", text: $tagDraft)
                    Picker("Kind", selection: $tagKind) {
                        Text("Topic").tag(TagKind.general)
                        Text("Person").tag(TagKind.person)
                    }
                    Button("Add") {
                        library.addTag(named: tagDraft, kind: tagKind, items: Array(picked))
                        tagDraft = ""
                        showTagSheet = false
                    }.disabled(tagDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Tag \(picked.count)")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showTagSheet = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var dateSheet: some View {
        NavigationStack {
            Form {
                DateEditor(initial: nil) { spec in
                    library.setUserDate(spec, items: Array(picked))
                    showDateSheet = false
                }
            }
            .navigationTitle("Date for \(picked.count)")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showDateSheet = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var browseTitle: String {
        switch browse ?? .all {
        case .all: return "Library"
        case .timeline: return "Timeline"
        case .favorites: return "Favourites"
        case .needsReview: return "Needs a date"
        case .trash: return "Recently deleted"
        case .tag(let id): return library.tags.first { $0.id == id }?.displayName ?? "Tag"
        case .album(let id): return library.albums.first { $0.id == id }?.name ?? "Album"
        case .place(let id): return library.places.first { $0.id == id }?.name ?? "Place"
        }
    }

    private var emptyTitle: String { browse == .trash ? "Recently deleted is empty" : "No photos" }
    private var emptyDetail: String {
        browse == .trash ? "Deleted photos stay here for 30 days." : "Import a photo. \(group.audience)."
    }

    private func reload() { library.reloadMemories(text: search, browse: browse ?? .all, filters: filters) }

    private func openFirstIfAsked() {
        guard !didAutoOpen, PreviewLaunch.openFirst else { return }
        didAutoOpen = true
        viewerID = library.memories.first?.id
    }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        importing = true
        Task {
            var requests: [ImportRequest] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    requests.append(ImportBuilder.photoRequest(data: data, filename: nil, sourceRef: item.itemIdentifier, source: .picker))
                }
            }
            await MainActor.run {
                library.importRequests(requests)
                importing = false
                photoItems = []
                reload()
            }
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        importing = true
        Task {
            var requests: [ImportRequest] = []
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    requests.append(ImportBuilder.photoRequest(data: data, filename: url.lastPathComponent, sourceRef: url.lastPathComponent, source: .files))
                }
            }
            await MainActor.run {
                library.importRequests(requests)
                importing = false
                reload()
            }
        }
    }
}

private enum SectionGrain { case month, year, flat }

private struct PhotoSection: Identifiable {
    var id: String
    var title: String
    var items: [ItemSummary]
}
