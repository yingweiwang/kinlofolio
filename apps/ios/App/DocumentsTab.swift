import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import VisionKit
import KinlofolioCatalog
import KinlofolioLibrary

struct DocumentsTab: View {
    @ObservedObject var library: GroupLibrary
    @Binding var groupID: String
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var browse: DocumentBrowse? = .all
    @State private var search = ""
    @State private var selected: UUID?
    @State private var showFilters = false
    @State private var showImporter = false
    @State private var showScanner = false
    @State private var importing = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    private var wide: Bool { horizontalSize == .regular && verticalSize == .regular }
    private var group: PreviewGroup { SampleGroups.group(groupID) }
    private var scanSupported: Bool { VNDocumentCameraViewController.isSupported }

    var body: some View {
        Group {
            if wide {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    filterList
                        .navigationTitle("Documents")
                        .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 340)
                } content: {
                    documentList.navigationTitle(browseTitle)
                } detail: {
                    detail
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
        .onAppear { library.reloadDocuments(text: search, browse: browse ?? .all) }
        .onChange(of: groupID) { _, _ in
            selected = nil
            library.reloadDocuments(text: search, browse: browse ?? .all)
        }
        .onChange(of: search) { _, _ in library.reloadDocuments(text: search, browse: browse ?? .all) }
        .onChange(of: browse) { _, _ in library.reloadDocuments(text: search, browse: browse ?? .all) }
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
                    library.reloadDocuments(text: search, browse: browse ?? .all)
                }
            }
        }
    }

    private var filterList: some View {
        List(selection: $browse) {
            Section(group.audience) {
                row(.all, "All documents", "doc")
                row(.scans, "Scans", "doc.viewfinder")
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
                    Button { selected = item.id } label: { documentRow(item) }
                        .buttonStyle(.plain)
                        .listRowBackground(selected == item.id && wide ? Color.accentColor.opacity(0.12) : Color.clear)
                }
            }
        }
        .searchable(text: $search, prompt: "Search titles, tags, and scanned text")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu(group.name) {
                    Picker("Group", selection: $groupID) {
                        ForEach(SampleGroups.all) { group in Text(group.name).tag(group.id) }
                    }
                }
            }
            ToolbarItem(placement: .principal) {
                Text(group.audience).font(.caption).foregroundStyle(.secondary)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: { Image(systemName: "square.and.arrow.down") }
            }
            if scanSupported {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showScanner = true } label: { Image(systemName: "doc.viewfinder") }
                }
            }
            if !wide {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                }
            }
        }
        .sheet(isPresented: $showFilters) {
            NavigationStack {
                filterList.navigationTitle("Browse")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilters = false } } }
            }
        }
        .overlay { if importing { ProgressView("Importing").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
    }

    private func documentRow(_ item: ItemSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title ?? item.filename ?? "Document").font(.body)
            Text("\(item.dateText) · \(group.audience)").font(.caption).foregroundStyle(.secondary)
            if !item.tagNames.isEmpty {
                Text(item.tagNames.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary)
            }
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
                library.reloadDocuments(text: search, browse: browse ?? .all)
            }
        }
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
    private var wide: Bool { horizontalSize == .regular }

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
    }

    @ViewBuilder
    private func documentLayout(_ detail: ItemDetail) -> some View {
        if wide {
            HStack(spacing: 0) {
                preview(detail)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(16)
                meta(detail)
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 440)
            }
        } else {
            meta(detail)
        }
    }

    @ViewBuilder
    private func preview(_ detail: ItemDetail) -> some View {
        if detail.summary.mime == "application/pdf", let path = detail.summary.originalPath, let data = library.bytes(path), let document = PDFDocument(data: data) {
            PDFKitView(document: document).frame(minHeight: 320)
        } else if let path = detail.summary.screenPath ?? detail.summary.originalPath, let image = ThumbnailCache.image(root: library.directory, relative: path) {
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 480)
        } else if let path = detail.summary.originalPath, let data = library.bytes(path), let text = String(data: data, encoding: .utf8), detail.summary.mime.hasPrefix("text/") {
            ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading).padding() }
        } else {
            ContentUnavailableView("No preview", systemImage: "doc")
        }
    }

    private func meta(_ detail: ItemDetail) -> some View {
        Form {
            if !wide {
                Section {
                    preview(detail)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 320)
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
            }
            Section { Button("Delete", role: .destructive) { library.tombstone([itemID]) } }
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
