import SwiftUI
import UniformTypeIdentifiers
import KinlofolioCatalog
import KinlofolioLibrary

struct PhotoDetailView: View {
    @ObservedObject var library: GroupLibrary
    let itemID: UUID
    let audience: String
    var editorsOnly = false
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var zoom: CGFloat = 1
    @State private var showOriginal = false
    @State private var caption = ""
    @State private var tagDraft = ""
    @State private var tagKind: TagKind = .general
    @State private var exporting = false

    private var detail: ItemDetail? { library.detail(itemID) }

    private var wide: Bool { horizontalSize == .regular }

    var body: some View {
        Group {
            if let detail {
                if editorsOnly {
                    meta(detail, showsImage: false)
                } else {
                    photoBody(detail)
                }
            } else {
                ContentUnavailableView("Photo unavailable", systemImage: "photo")
            }
        }
        .onAppear { caption = library.detail(itemID)?.summary.caption ?? "" }
        .onChange(of: itemID) { _, _ in caption = library.detail(itemID)?.summary.caption ?? "" }
    }

    private func photoBody(_ detail: ItemDetail) -> some View {
        photoLayout(detail)
            .navigationTitle(detail.summary.title ?? "Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(detail.summary.favorite ? "Unfavorite" : "Favorite") {
                        library.setFavorite(!detail.summary.favorite, items: [itemID])
                    }
                }
                if let path = detail.summary.originalPath, let data = library.bytes(path) {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: ImagePayload(data: data), preview: SharePreview(detail.summary.title ?? "Photo", image: Image(systemName: "photo")))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Export") { exporting = true }
                    }
                }
            }
            .fileExporter(isPresented: $exporting, document: exportDocument(detail) ?? ExportedFile(data: Data(), type: .image), contentType: .image, defaultFilename: detail.summary.filename ?? "photo") { _ in }
            .onAppear { caption = detail.summary.caption ?? "" }
    }

    @ViewBuilder
    private func photoLayout(_ detail: ItemDetail) -> some View {
        if wide {
            HStack(spacing: 0) {
                ScrollView {
                    photoImage(detail)
                        .frame(maxWidth: .infinity)
                        .padding(24)
                }
                .background(Color(uiColor: .secondarySystemBackground))
                meta(detail, showsImage: false)
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 440)
            }
        } else {
            meta(detail, showsImage: true)
        }
    }

    @ViewBuilder
    private func photoImage(_ detail: ItemDetail) -> some View {
        let path = displayPath(detail)
        if let image = ThumbnailCache.image(root: library.directory, relative: path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(zoom)
                .gesture(MagnificationGesture().onChanged { value in
                    zoom = min(max(value, 1), 4)
                    if DerivativePolicy.standard.usesOriginal(for: .zoom, requestedMaxEdge: Int(zoom * 2800)) {
                        showOriginal = true
                    }
                })
                .accessibilityLabel("\(detail.summary.caption ?? "Photo"), \(detail.summary.dateText), \(audience)")
        } else {
            ContentUnavailableView("No preview", systemImage: "photo")
                .frame(height: 220)
        }
    }

    private func displayPath(_ detail: ItemDetail) -> String? {
        if showOriginal || zoom > 1.15 { return detail.summary.originalPath }
        return detail.summary.screenPath ?? detail.summary.thumbnailPath ?? detail.summary.originalPath
    }

    private func meta(_ detail: ItemDetail, showsImage: Bool) -> some View {
        Form {
            if showsImage {
                Section {
                    photoImage(detail)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 280)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                }
            }
            Section {
                LabeledContent("Audience", value: audience)
                LabeledContent("Date", value: detail.effectiveDate?.displayText(in: .current) ?? detail.summary.dateText)
                if let origin = detail.effectiveDate?.origin {
                    LabeledContent("Date from", value: origin.rawValue)
                }
                Text("Scroll for the caption, tags, and date editor.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if detail.summary.needsDateReview {
                    Text("This date needs a closer look.").font(.footnote).foregroundStyle(.secondary)
                }
                if !detail.dateConflicts.isEmpty {
                    Text("Conflicting dates: \(detail.dateConflicts.map(\.displayText).joined(separator: ", "))")
                        .font(.footnote)
                }
            }
            Section("Caption") {
                TextField("Caption", text: $caption, axis: .vertical)
                Button("Save caption") { library.setCaption(caption, item: itemID) }
            }
            Section("Tags and people") {
                if detail.tags.isEmpty { Text("No tags yet").foregroundStyle(.secondary) }
                ForEach(detail.tags) { tag in
                    HStack {
                        Label(tag.displayName, systemImage: tag.kind == .person ? "person" : "tag")
                        Spacer()
                        Button("Remove") { library.removeTag(tag.id, items: [itemID]) }
                    }
                }
                TextField("Add tag", text: $tagDraft)
                Picker("Kind", selection: $tagKind) {
                    Text("Topic").tag(TagKind.general)
                    Text("Person").tag(TagKind.person)
                }
                Button("Add") {
                    library.addTag(named: tagDraft, kind: tagKind, items: [itemID])
                    tagDraft = ""
                }.disabled(tagDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                ForEach(tagSuggestions(detail)) { tag in
                    Button("Add \(tag.displayName)") { library.addTag(named: tag.displayName, kind: tag.kind, items: [itemID]) }
                }
                ForEach(detail.suggestedTags, id: \.self) { name in
                    Button("Add imported tag \(name)") { library.acceptSuggested(name, kind: .general, item: itemID) }
                }
            }
            Section("Date") {
                DateEditor(initial: detail.userDate ?? detail.effectiveDate) { spec in
                    library.setUserDate(spec, items: [itemID])
                }
            }
            if !detail.places.isEmpty {
                Section("Places") { ForEach(detail.places) { Text($0.name) } }
            }
            Section {
                if detail.summary.visible {
                    Button("Delete", role: .destructive) { library.tombstone([itemID]) }
                } else {
                    Button("Restore") { library.restore([itemID]) }
                }
            }
        }
        .safeAreaPadding(.bottom, 12)
    }

    private func tagSuggestions(_ detail: ItemDetail) -> [TagRecord] {
        library.tags.filter { tag in
            !detail.tags.contains(where: { $0.id == tag.id }) &&
            (tagDraft.isEmpty || tag.displayName.localizedCaseInsensitiveContains(tagDraft))
        }.prefix(8).map { $0 }
    }

    private func exportDocument(_ detail: ItemDetail) -> ExportedFile? {
        guard let path = detail.summary.originalPath, let data = library.bytes(path) else { return nil }
        return ExportedFile(data: data, type: .image)
    }
}

struct PhotoBrowser: View {
    @ObservedObject var library: GroupLibrary
    let itemID: UUID
    let audience: String
    var showsClose: Bool
    var onClose: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var currentID: UUID
    @State private var showInspector: Bool

    init(library: GroupLibrary, itemID: UUID, audience: String, showsClose: Bool, onClose: @escaping () -> Void) {
        self.library = library
        self.itemID = itemID
        self.audience = audience
        self.showsClose = showsClose
        self.onClose = onClose
        _currentID = State(initialValue: itemID)
        _showInspector = State(initialValue: true)
    }

    private var wide: Bool { horizontalSize == .regular }
    private var items: [ItemSummary] { library.memories }
    private var current: ItemSummary? { items.first { $0.id == currentID } ?? items.first { $0.id == itemID } }
    private var editorID: UUID { current?.id ?? itemID }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if !showInspector {
                    photoWell(geo.size)
                } else if wide {
                    HStack(spacing: 0) {
                        photoWell(CGSize(width: max(geo.size.width - 380, 1), height: geo.size.height))
                        inspector.frame(width: 380)
                    }
                } else {
                    VStack(spacing: 0) {
                        photoWell(CGSize(width: geo.size.width, height: max(geo.size.height * 0.36, 160)))
                        Label("Scroll for caption, tags, and the date editor", systemImage: "chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color(uiColor: .systemBackground))
                            .accessibilityIdentifier("photo.editorHint")
                        inspector.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .navigationTitle(current?.title ?? current?.dateText ?? "Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsClose {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", action: onClose) }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showInspector.toggle() } label: {
                        Image(systemName: showInspector ? "info.circle.fill" : "info.circle")
                    }
                    .accessibilityLabel(showInspector ? "Hide details" : "Show details")
                }
                if let current {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            library.setFavorite(!current.favorite, items: [current.id])
                        } label: {
                            Image(systemName: current.favorite ? "heart.fill" : "heart")
                        }
                        .accessibilityLabel(current.favorite ? "Unfavourite" : "Favourite")
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .toolbar(.hidden, for: .tabBar)
        .accessibilityIdentifier("photo.viewer")
    }

    private var inspector: some View {
        PhotoDetailView(library: library, itemID: editorID, audience: audience, editorsOnly: true)
            .id(editorID)
    }

    private func photoWell(_ size: CGSize) -> some View {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(items) { item in
                        FittedPhoto(library: library, item: item, audience: audience, width: width, height: height)
                            .frame(width: width, height: height)
                            .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding<UUID?>(get: { currentID }, set: { if let new = $0 { currentID = new } }))
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .frame(width: width, height: height)
            .background(Color.black)
            .onAppear { proxy.scrollTo(currentID, anchor: .center) }
        }
    }
}

private struct FittedPhoto: View {
    @ObservedObject var library: GroupLibrary
    let item: ItemSummary
    let audience: String
    let width: CGFloat
    let height: CGFloat
    @State private var zoom: CGFloat = 1
    @State private var showOriginal = false

    var body: some View {
        let path = (showOriginal || zoom > 1.05) ? (item.originalPath ?? item.screenPath) : (item.screenPath ?? item.thumbnailPath ?? item.originalPath)
        ZStack {
            Color.black
            if let image = ThumbnailCache.image(root: library.directory, relative: path) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: width, maxHeight: height)
                    .scaleEffect(zoom)
                    .gesture(MagnificationGesture().onChanged { value in
                        let next = min(max(value, 1), 4)
                        zoom = next
                        if DerivativePolicy.standard.usesOriginal(for: .zoom, requestedMaxEdge: Int(next * 2800)) {
                            showOriginal = true
                        }
                    })
                    .accessibilityLabel("\(item.caption ?? item.title ?? "Photo"), \(item.dateText), \(audience)")
            } else {
                ContentUnavailableView("No preview", systemImage: "photo")
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }
}

struct ImagePayload: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .data) { $0.data }
    }
}
