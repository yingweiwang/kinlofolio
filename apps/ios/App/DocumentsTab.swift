import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import PDFKit
import VisionKit
import KinlofolioCatalog
import KinlofolioLibrary

struct DocumentsTab: View {
    @ObservedObject var library: GroupLibrary
    @Binding var groupID: String
    let openSettings: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var browse: DocumentBrowse? = .all
    @State private var search = ""
    @State private var filters = LibraryFilters()
    @State private var selected: UUID?
    @State private var multiSelect = false
    @State private var picked: Set<UUID> = []
    @State private var showFilters = false
    @State private var showImporter = false
    @State private var showScanner = false
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showTagSheet = false
    @State private var showDateSheet = false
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
                            DocumentDetailView(library: library, itemID: id, audience: group.audience)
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
                    let results = library.importRequests([request])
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
                library.importRequests([request])
                reload()
            }
        }
    }

    private var filterList: some View {
        List(selection: $browse) {
            Section(group.audience) {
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
                ContentUnavailableView("No documents", systemImage: "doc", description: Text("Import a file or scan a page. \(group.audience)."))
            } else {
                List(library.documents) { item in
                    documentRow(item)
                        .listRowBackground(selected == item.id && wide && !multiSelect ? Color.accentColor.opacity(0.12) : Color.clear)
                }
            }
        }
        .searchable(text: $search, prompt: "Search titles, tags, and scanned text")
        .accessibilityIdentifier("documents.list")
        .toolbar {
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
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Camera", systemImage: "camera") { showCamera = true }
                    }
                    Button("Files", systemImage: "folder") { showImporter = true }
                } label: {
                    Image(systemName: "plus")
                }
            }
            if scanSupported {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showScanner = true } label: { Image(systemName: "doc.viewfinder") }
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
        .sheet(isPresented: $showFilters) {
            NavigationStack {
                LibraryFilterForm(filters: $filters, tags: library.tags)
                    .navigationTitle("Sort and filter")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilters = false } } }
            }
        }
        .sheet(isPresented: $showTagSheet) {
            NavigationStack {
                List {
                    ForEach(library.tags) { tag in
                        Button(tag.displayName) {
                            library.addTag(named: tag.displayName, kind: tag.kind, items: Array(picked))
                            showTagSheet = false
                        }
                    }
                }
                .navigationTitle("Tag \(picked.count)")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showTagSheet = false } } }
            }
        }
        .sheet(isPresented: $showDateSheet) {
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
        }
        .overlay { if importing { SwiftUI.ProgressView("Importing").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
    }

    private func documentRow(_ item: ItemSummary) -> some View {
        HStack {
            if multiSelect {
                Image(systemName: picked.contains(item.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(picked.contains(item.id) ? Color.accentColor : .secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title ?? item.filename ?? "Document").font(.body)
                Text("\(item.dateText) · \(group.audience)").font(.caption).foregroundStyle(.secondary)
                if !item.tagNames.isEmpty {
                    Text(item.tagNames.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                if multiSelect {
                    if picked.contains(item.id) { picked.remove(item.id) } else { picked.insert(item.id) }
                } else {
                    selected = item.id
                }
            }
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
        .accessibilityLabel("\(item.title ?? "Document"), \(item.dateText), \(group.audience)")
    }

    private var detail: some View {
        Group {
            if let selected {
                DocumentDetailView(library: library, itemID: selected, audience: group.audience)
            } else {
                ContentUnavailableView("Select a document", systemImage: "doc", description: Text(group.audience))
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
                library.importRequests(requests)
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
                library.importRequests(requests)
                importing = false
                photoItems = []
                reload()
            }
        }
    }

    private func reload() { library.reloadDocuments(text: search, browse: browse ?? .all, filters: filters) }

    private func openFirstIfAsked() {
        guard !didAutoOpen, PreviewLaunch.openFirst else { return }
        didAutoOpen = true
        selected = library.documents.first?.id
    }
}

struct DocumentDetailView: View {
    @ObservedObject var library: GroupLibrary
    let itemID: UUID
    let audience: String
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var tagDraft = ""
    @State private var showVersionImporter = false
    @State private var exporting = false

    private var detail: ItemDetail? { library.detail(itemID) }

    var body: some View {
        Group {
            if let detail {
                documentBody(detail)
            } else {
                ContentUnavailableView("Document unavailable", systemImage: "doc")
            }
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
                ToolbarItem(placement: .topBarTrailing) { Button("Export") { exporting = true } }
                ToolbarItem(placement: .topBarTrailing) { Button("Add version") { showVersionImporter = true } }
            }
            .fileImporter(isPresented: $showVersionImporter, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result, url.startAccessingSecurityScopedResource() {
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let data = try? Data(contentsOf: url) {
                        library.addVersion(item: itemID, data: data, mime: "application/octet-stream", filename: url.lastPathComponent)
                    }
                }
            }
            .fileExporter(isPresented: $exporting, document: exportFile(detail), contentType: .data, defaultFilename: detail.summary.filename ?? "document") { _ in }
            .toolbar(horizontalSize == .compact ? .hidden : .automatic, for: .tabBar)
            .safeAreaPadding(.bottom, horizontalSize == .compact ? 12 : 0)
    }

    private func documentLayout(_ detail: ItemDetail) -> some View {
        GeometryReader { geo in
            if geo.size.width >= 760 {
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
            Section {
                LabeledContent("Audience", value: audience)
                LabeledContent("Date", value: detail.effectiveDate?.displayText(in: .current) ?? detail.summary.dateText)
                if let type = detail.documentType { LabeledContent("Type", value: type) }
                if let expires = detail.expires { LabeledContent("Expires", value: expires.displayText) }
                if detail.versions.filter(\.isHead).count > 1 {
                    Text("Two current versions. Add a new version when you have chosen one.")
                        .font(.footnote)
                }
                ForEach(detail.versions) { version in
                    Text("Version \(version.versionNo)\(version.isHead ? " · current" : "") · \(version.byteCount) bytes")
                        .font(.caption)
                }
            }
            Section("Date") {
                DateEditor(initial: detail.userDate ?? detail.effectiveDate) { spec in
                    library.setUserDate(spec, items: [itemID])
                }
            }
            Section("Scanned text") {
                if let text = detail.ocrText, !text.isEmpty {
                    Text(text).font(.body).textSelection(.enabled)
                } else {
                    Text("No recognized text yet.").foregroundStyle(.secondary)
                }
            }
            Section("Tags") {
                ForEach(detail.tags) { tag in
                    HStack {
                        Text(tag.displayName)
                        Spacer()
                        Button("Remove") { library.removeTag(tag.id, items: [itemID]) }
                    }
                }
                TextField("Add tag", text: $tagDraft)
                Button("Add") {
                    library.addTag(named: tagDraft, kind: .general, items: [itemID])
                    tagDraft = ""
                }.disabled(tagDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                ForEach(tagSuggestions(detail)) { tag in
                    Button("Add \(tag.displayName)") { library.addTag(named: tag.displayName, kind: tag.kind, items: [itemID]) }
                }
            }
            Section {
                if detail.summary.visible {
                    Button("Delete", role: .destructive) { library.tombstone([itemID]) }
                } else {
                    Button("Restore") { library.restore([itemID]) }
                }
            }
        }
    }

    private func tagSuggestions(_ detail: ItemDetail) -> [TagRecord] {
        library.tags.filter { tag in
            !detail.tags.contains(where: { $0.id == tag.id }) &&
            (tagDraft.isEmpty || tag.displayName.localizedCaseInsensitiveContains(tagDraft))
        }.prefix(8).map { $0 }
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
