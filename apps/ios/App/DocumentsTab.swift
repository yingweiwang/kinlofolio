import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import PDFKit
import VisionKit
import KinlofolioCatalog
import KinlofolioLibrary

struct DocumentsTab: View {
    @EnvironmentObject private var entities: EntityStore
    @ObservedObject var library: GroupLibrary
    let groupID: String
    let openSettings: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var browse: DocumentBrowse? = .all
    @State private var search = ""
    @State private var filters = LibraryFilters()
    @State private var selected: UUID?
    @State private var showFilters = false
    @State private var showImporter = false
    @State private var showScanner = false
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var didAutoOpen = false

    private var wide: Bool { horizontalSize == .regular && verticalSize == .regular }
    private var group: PreviewGroup { SampleGroups.group(groupID) }
    private var scanSupported: Bool { VNDocumentCameraViewController.isSupported }

    var body: some View {
        Group {
            if wide {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    filterList
                        .navigationTitle("Documents")
                        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
                } detail: {
                    HStack(spacing: 0) {
                        documentList
                            .frame(minWidth: 280, idealWidth: 340, maxWidth: 400)
                        Divider()
                        detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .navigationTitle(browseTitle)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    documentList
                        .navigationTitle("Documents")
                        .navigationDestination(item: $selected) { id in
                            DocumentDetailView(library: library, itemID: id)
                        }
                }
            }
        }
        .onAppear {
            reload()
            openFirstIfAsked()
        }
        .onChange(of: groupID) { _, _ in
            selected = nil
            reload()
        }
        .onChange(of: search) { _, _ in reload() }
        .onChange(of: entities.libraryTags.map(\.label)) { _, _ in reload() }
        .onChange(of: browse) { _, _ in reload() }
        .onChange(of: filters) { _, _ in reload() }
        .onChange(of: library.revision) { _, _ in reload() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf, .image, .plainText, .data], allowsMultipleSelection: true) { result in
            importFiles(result)
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner(onCancel: { showScanner = false }) { images in
                showScanner = false
                if let (request, text) = ImportBuilder.scanRequest(images: images) {
                    let results = library.importRequests([request], defaultAudience: entities.defaultAudience)
                    if case .imported(let id) = results.first {
                        if !text.isEmpty { library.setOCR(item: id, text: text) }
                        selected = id
                    }
                    reload()
                }
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 40, matching: .images)
        .onChange(of: photoItems) { _, items in importPicker(items) }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture(onCancel: { showCamera = false }) { data in
                showCamera = false
                let request = ImportBuilder.fileRequest(data: data, filename: "camera.jpg")
                library.importRequests([request], defaultAudience: entities.defaultAudience)
                reload()
            }
        }
    }

    private var filterList: some View {
        List(selection: $browse) {
            Section {
                row(.all, "All documents", "doc")
                row(.scans, "Scans", "doc.viewfinder")
                row(.favorites, "Favourites", "heart")
                row(.needsReview, "Needs a date", "questionmark.circle")
                row(.trash, "Recently deleted", "trash")
            }
            Section("Folders") {
                ForEach(library.folders) { folder in
                    row(.folder(folder.id), folder.name, "folder", count: folder.count)
                }
            }
        }
    }

    private func row(_ value: DocumentBrowse, _ title: String, _ symbol: String, count: Int? = nil) -> some View {
        Label {
            HStack {
                Text(title)
                Spacer()
                if let count { Text("\(count)").foregroundStyle(.secondary) }
            }
        } icon: { Image(systemName: symbol) }
        .tag(value)
    }

    private var documentList: some View {
        Group {
            if library.documents.isEmpty {
                ContentUnavailableView("No documents", systemImage: "doc", description: Text("Import a file or scan a page."))
            } else {
                List(library.documents) { item in
                    documentRow(item)
                        .listRowBackground(selected == item.id && wide ? Color.accentColor.opacity(0.12) : Color.clear)
                }
            }
        }
        .searchable(text: $search, prompt: "Search titles, tags, and scanned text")
        .accessibilityIdentifier("documents.list")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Photo library", systemImage: "photo.on.rectangle") { showPhotos = true }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Camera", systemImage: "camera") { showCamera = true }
                    }
                    Button("Files", systemImage: "folder") { showImporter = true }
                    if scanSupported {
                        Button("Scan document", systemImage: "doc.viewfinder") { showScanner = true }
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sort and filter", systemImage: "ellipsis.circle") { showFilters = true }
                    .labelStyle(.iconOnly)
            }
            AppSettingsToolbar(open: openSettings)
        }
        .sheet(isPresented: $showFilters) {
            LibraryFilterSheet(filters: $filters, group: group)
        }
        .overlay { if importing { SwiftUI.ProgressView("Importing").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
    }

    private func documentRow(_ item: ItemSummary) -> some View {
        let storedNames = Set(item.tagNames)
        let labels = entities.libraryTags.filter { storedNames.contains($0.storageName) }.map(\.label)
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title ?? item.filename ?? "Document").font(.body)
                Text(item.dateText).font(.caption).foregroundStyle(.secondary)
                if !labels.isEmpty {
                    Text(labels.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { selected = item.id }
            Spacer()
            Button {
                library.setFavorite(!item.favorite, items: [item.id])
            } label: {
                Image(systemName: item.favorite ? "heart.fill" : "heart")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.favorite ? "Unfavourite" : "Favourite")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("\(item.title ?? "Document"), \(item.dateText)")
    }

    private var detail: some View {
        Group {
            if let selected {
                DocumentDetailView(library: library, itemID: selected)
            } else {
                ContentUnavailableView("Select a document", systemImage: "doc")
            }
        }
    }

    private var browseTitle: String {
        switch browse ?? .all {
        case .all: return "All documents"
        case .scans: return "Scans"
        case .favorites: return "Favourites"
        case .needsReview: return "Needs a date"
        case .trash: return "Recently deleted"
        case .folder(let id): return library.folders.first { $0.id == id }?.name ?? "Folder"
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
                    requests.append(ImportBuilder.fileRequest(data: data, filename: url.lastPathComponent))
                }
            }
            await MainActor.run {
                library.importRequests(requests, defaultAudience: entities.defaultAudience)
                importing = false
                reload()
            }
        }
    }

    private func importPicker(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        importing = true
        Task {
            var requests: [ImportRequest] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    requests.append(ImportBuilder.fileRequest(data: data, filename: "photo.jpg"))
                }
            }
            await MainActor.run {
                library.importRequests(requests, defaultAudience: entities.defaultAudience)
                importing = false
                photoItems = []
                reload()
            }
        }
    }

    private func reload() {
        library.reloadDocuments(text: search, browse: browse ?? .all, filters: filters,
                      matchingTagIDs: entities.matchingLibraryTagIDs(search, in: group))
    }

    private func openFirstIfAsked() {
        guard !didAutoOpen, PreviewLaunch.openFirst else { return }
        didAutoOpen = true
        selected = library.documents.first?.id
    }
}

struct DocumentDetailView: View {
    @ObservedObject var library: GroupLibrary
    let itemID: UUID
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var exporting = false
    @State private var editingTags = false
    @State private var editingAudience = false
    @State private var showInformation = false

    private var detail: ItemDetail? { library.detail(itemID) }

    var body: some View {
        Group {
            if let detail {
                documentBody(detail)
            } else {
                ContentUnavailableView("Document unavailable", systemImage: "doc")
            }
        }
        .onChange(of: itemID) { _, _ in showInformation = false }
        .sheet(isPresented: $editingAudience) {
            LibraryTagEditor(library: library, itemIDs: [itemID], association: .audience)
        }
        .sheet(isPresented: $editingTags) {
            LibraryTagEditor(library: library, itemIDs: [itemID])
        }
    }

    private func documentBody(_ detail: ItemDetail) -> some View {
        documentLayout(detail)
            .navigationTitle(detail.summary.title ?? "Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        library.setFavorite(!detail.summary.favorite, items: [itemID])
                    } label: {
                        Image(systemName: detail.summary.favorite ? "heart.fill" : "heart")
                    }
                    .accessibilityLabel(detail.summary.favorite ? "Unfavourite" : "Favourite")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Document actions", systemImage: "ellipsis.circle") {
                        Button("Export") { exporting = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showInformation.toggle() } label: {
                        Image(systemName: showInformation ? "info.circle.fill" : "info.circle")
                    }
                    .accessibilityLabel(showInformation ? "Hide details" : "Show details")
                }
            }
            .fileExporter(isPresented: $exporting, document: exportFile(detail), contentType: .data, defaultFilename: detail.summary.filename ?? "document") { _ in }
            .toolbar(horizontalSize == .compact ? .hidden : .automatic, for: .tabBar)
            .safeAreaPadding(.bottom, horizontalSize == .compact ? 12 : 0)
    }

    private func documentLayout(_ detail: ItemDetail) -> some View {
        GeometryReader { geo in
            if !showInformation {
                ScrollView { preview(detail).frame(maxWidth: .infinity).padding(16) }
            } else if geo.size.width >= 760 {
                HStack(spacing: 0) {
                    ScrollView {
                        preview(detail)
                            .frame(maxWidth: .infinity)
                            .padding(16)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    meta(detail, showsPreview: false)
                        .frame(width: 360)
                        .frame(maxHeight: .infinity)
                }
            } else {
                meta(detail, showsPreview: true)
            }
        }
        .accessibilityIdentifier("document.detail")
    }

    @ViewBuilder
    private func preview(_ detail: ItemDetail) -> some View {
        if detail.summary.mime == "application/pdf", let path = detail.summary.originalPath, let data = library.bytes(path), let document = PDFDocument(data: data) {
            PDFKitView(document: document).frame(minHeight: 320)
        } else if let path = detail.summary.screenPath ?? detail.summary.originalPath, let image = ThumbnailCache.image(root: library.directory, relative: path) {
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 480)
        } else if let path = detail.summary.originalPath, let data = library.bytes(path), let text = String(data: data, encoding: .utf8), detail.summary.mime.hasPrefix("text/") {
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        } else {
            ContentUnavailableView("No preview", systemImage: "doc")
        }
    }

    private func meta(_ detail: ItemDetail, showsPreview: Bool) -> some View {
        Form {
            if showsPreview {
                Section {
                    preview(detail)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 220)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                }
            }
            LibraryItemTagSection(library: library, tagIDs: detail.audienceIDs, association: .audience) {
                editingAudience = true
            }
            if detail.documentType != nil || detail.expires != nil {
                Section {
                    if let type = detail.documentType { LabeledContent("Type", value: type) }
                    if let expires = detail.expires { LabeledContent("Expires", value: expires.displayText) }
                }
            }
            LibraryItemTagSection(library: library, tagIDs: Set(detail.tags.map(\.id))) {
                editingTags = true
            }
            MediaDateSection(detail: detail, showsDateReview: false) { library.setUserDate($0, items: [itemID]) }
            Section {
                if detail.summary.visible {
                    Button("Delete", role: .destructive) { library.tombstone([itemID]) }
                } else {
                    Button("Restore") { library.restore([itemID]) }
                }
            }
        }
    }

    private func exportFile(_ detail: ItemDetail) -> ExportedFile {
        let data = detail.summary.originalPath.flatMap { library.bytes($0) } ?? Data()
        return ExportedFile(data: data, type: .data)
    }
}

struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = document
        view.displayMode = .singlePageContinuous
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document !== document { uiView.document = document }
    }
}
