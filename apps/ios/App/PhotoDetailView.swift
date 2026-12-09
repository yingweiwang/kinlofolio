import SwiftUI
import UniformTypeIdentifiers
import KinlofolioCatalog
import KinlofolioLibrary

struct PhotoDetailView: View {
    @ObservedObject var library: GroupLibrary
    let itemID: UUID
    let audience: String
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
                photoBody(detail)
            } else {
                ContentUnavailableView("Photo unavailable", systemImage: "photo")
            }
        }
    }

    private func photoBody(_ detail: ItemDetail) -> some View {
        photoLayout(detail)
            .navigationTitle(detail.summary.title ?? "Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(detail.summary.favorite ? "Unfavorite" : "Favorite") {
                        library.setFavorite(!detail.summary.favorite, items: [itemID])
                        library.reloadMemories(text: "", browse: .all)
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
                if detail.summary.needsDateReview {
                    Text("This date needs a closer look.").font(.footnote).foregroundStyle(.secondary)
                }
                if !detail.dateConflicts.isEmpty {
                    Text("Conflicting dates: \(detail.dateConflicts.map(\.displayText).joined(separator: ", "))")
                        .font(.footnote)
                }
            }
            Section("Date") { DateEditor(initial: detail.userDate ?? detail.effectiveDate) { spec in
                library.setUserDate(spec, items: [itemID])
            } }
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
                ForEach(detail.suggestedTags, id: \.self) { name in
                    Button("Add imported tag \(name)") { library.acceptSuggested(name, kind: .general, item: itemID) }
                }
            }
            if !detail.places.isEmpty {
                Section("Places") { ForEach(detail.places) { Text($0.name) } }
            }
            Section {
                Button("Delete", role: .destructive) { library.tombstone([itemID]) }
            }
        }
    }

    private func exportDocument(_ detail: ItemDetail) -> ExportedFile? {
        guard let path = detail.summary.originalPath, let data = library.bytes(path) else { return nil }
        return ExportedFile(data: data, type: .image)
    }
}

struct ImagePayload: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .data) { $0.data }
    }
}
