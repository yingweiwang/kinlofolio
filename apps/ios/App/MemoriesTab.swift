import SwiftUI
import PhotosUI
import KinlofolioCatalog
import KinlofolioLibrary

struct MemoriesTab: View {
    @ObservedObject var library: GroupLibrary
    @Binding var groupID: String
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var browse: MemoryBrowse? = .all
    @State private var search = ""
    @State private var selected: UUID?
    @State private var multiSelect = false
    @State private var picked: Set<UUID> = []
    @State private var showFilters = false
    @State private var showTagSheet = false
    @State private var tagDraft = ""
    @State private var tagKind: TagKind = .general
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    private var wide: Bool { horizontalSize == .regular && verticalSize == .regular }
    private var group: PreviewGroup { SampleGroups.group(groupID) }

    var body: some View {
        Group {
            if wide {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    filterList
                        .navigationTitle("Memories")
                        .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 340)
                } content: {
                    gallery.navigationTitle(browseTitle)
                } detail: {
                    detail
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    gallery
                        .navigationTitle("Memories")
                        .navigationDestination(item: $selected) { id in
                            PhotoDetailView(library: library, itemID: id, audience: group.audience)
                        }
                }
            }
        }
        .onAppear { library.reloadMemories(text: search, browse: browse ?? .all) }
        .onChange(of: groupID) { _, _ in
            selected = nil
            library.reloadMemories(text: search, browse: browse ?? .all)
        }
        .onChange(of: search) { _, _ in library.reloadMemories(text: search, browse: browse ?? .all) }
        .onChange(of: browse) { _, _ in library.reloadMemories(text: search, browse: browse ?? .all) }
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
                browseRow(.all, "All photos", "photo.on.rectangle")
                browseRow(.timeline, "Timeline", "calendar")
                browseRow(.favorites, "Favorites", "heart")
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
                ContentUnavailableView("No photos", systemImage: "photo",
                                        description: Text("Import a photo or switch sample group. \(group.audience)."))
            } else if browse == .timeline {
                timeline
            } else {
                photoGrid
            }
        }
        .searchable(text: $search, prompt: "Search photos, tags, captions")
        .toolbar { galleryToolbar }
        .sheet(isPresented: $showFilters) { NavigationStack { filterList.navigationTitle("Browse").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilters = false } } } } }
        .sheet(isPresented: $showTagSheet) { tagSheet }
        .overlay { if importing { ProgressView("Importing").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .onChange(of: photoItems) { _, items in importPhotos(items) }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: wide ? 140 : 108), spacing: 3)]
    }

    private var photoGrid: some View {
        ScrollView(.vertical) {
            Text(group.audience)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 4)
            LazyVGrid(columns: gridColumns, spacing: 3) {
                ForEach(library.memories) { item in
                    photoCell(item)
                }
            }
            .padding(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var timeline: some View {
        let groups = Dictionary(grouping: library.memories) { CivilCalendar.parts(micros: $0.sortKey).year }
        let years = groups.keys.sorted(by: >)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(years, id: \.self) { year in
                    Text(String(year)).font(.title2.bold()).padding(.horizontal, 12)
                    LazyVGrid(columns: gridColumns, spacing: 3) {
                        ForEach(groups[year] ?? []) { photoCell($0) }
                    }
                }
            }
        }
    }

    private func photoCell(_ item: ItemSummary) -> some View {
        Button {
            if multiSelect {
                if picked.contains(item.id) { picked.remove(item.id) } else { picked.insert(item.id) }
            } else {
                selected = item.id
            }
        } label: {
            Color(uiColor: .secondarySystemFill)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image = ThumbnailCache.image(root: library.directory, relative: item.thumbnailPath ?? item.originalPath) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    Text(group.audience)
                        .font(.caption2)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(6)
                }
                .overlay(alignment: .topTrailing) {
                    if item.favorite {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if multiSelect {
                        Image(systemName: picked.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                            .padding(6)
                    }
                }
                .clipped()
                .overlay {
                    if selected == item.id && !multiSelect { Rectangle().stroke(Color.accentColor, lineWidth: 3) }
                }
        }
        .buttonStyle(.plain)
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
            PhotosPicker(selection: $photoItems, maxSelectionCount: 40, matching: .images) {
                Image(systemName: "photo.badge.plus")
            }
            .disabled(importing)
        }
        if !wide {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showFilters = true } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(multiSelect ? "Done" : "Select") {
                multiSelect.toggle()
                if !multiSelect { picked.removeAll() }
            }
        }
        if multiSelect && !picked.isEmpty {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Tag") { showTagSheet = true }
                Button("Favorite") { library.setFavorite(true, items: Array(picked)); reloadKeepingBrowse() }
                Button("Delete", role: .destructive) { library.tombstone(Array(picked)); picked.removeAll(); reloadKeepingBrowse() }
            }
        }
    }

    private var detail: some View {
        Group {
            if let selected {
                PhotoDetailView(library: library, itemID: selected, audience: group.audience)
            } else {
                ContentUnavailableView("Select a photo", systemImage: "photo", description: Text(group.audience))
            }
        }
    }

    private var tagSheet: some View {
        NavigationStack {
            Form {
                TextField("Tag", text: $tagDraft)
                Picker("Kind", selection: $tagKind) {
                    Text("Topic").tag(TagKind.general)
                    Text("Person").tag(TagKind.person)
                }
            }
            .navigationTitle("Tag \(picked.count)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showTagSheet = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        library.addTag(named: tagDraft, kind: tagKind, items: Array(picked))
                        tagDraft = ""
                        showTagSheet = false
                        reloadKeepingBrowse()
                    }.disabled(tagDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var browseTitle: String {
        switch browse ?? .all {
        case .all: return "All photos"
        case .timeline: return "Timeline"
        case .favorites: return "Favorites"
        case .needsReview: return "Needs a date"
        case .trash: return "Recently deleted"
        case .tag(let id): return library.tags.first { $0.id == id }?.displayName ?? "Tag"
        case .album(let id): return library.albums.first { $0.id == id }?.name ?? "Album"
        case .place(let id): return library.places.first { $0.id == id }?.name ?? "Place"
        }
    }

    private func reloadKeepingBrowse() { library.reloadMemories(text: search, browse: browse ?? .all) }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        importing = true
        Task {
            var requests: [ImportRequest] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    requests.append(ImportBuilder.photoRequest(data: data, filename: nil, sourceRef: item.itemIdentifier))
                }
            }
            await MainActor.run {
                library.importRequests(requests)
                importing = false
                photoItems = []
                reloadKeepingBrowse()
            }
        }
    }
}
