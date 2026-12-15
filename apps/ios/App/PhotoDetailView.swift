import SwiftUI
import AVKit
import Combine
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
    @State private var exporting = false
    @State private var editingTags = false
    @State private var editingAudience = false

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
        .sheet(isPresented: $editingTags) {
            LibraryTagEditor(library: library, itemIDs: [itemID])
        }
        .sheet(isPresented: $editingAudience) {
            LibraryTagEditor(library: library, itemIDs: [itemID], association: .audience)
        }
    }

    private func photoBody(_ detail: ItemDetail) -> some View {
        photoLayout(detail)
            .navigationTitle(detail.summary.title ?? (detail.summary.kind == .video ? "Video" : "Photo"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(detail.summary.favorite ? "Unfavorite" : "Favorite") {
                        library.setFavorite(!detail.summary.favorite, items: [itemID])
                    }
                }
                if detail.summary.kind != .video, let path = detail.summary.originalPath, let data = library.bytes(path) {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: ImagePayload(data: data), preview: SharePreview(detail.summary.title ?? "Photo", image: Image(systemName: "photo")))
                    }
                }
                if detail.summary.originalPath != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Export") { exporting = true }
                    }
                }
            }
            .fileExporter(isPresented: $exporting, document: exporting ? exportDocument(detail) : nil,
                          contentType: exportType(detail.summary),
                          defaultFilename: detail.summary.filename ?? (detail.summary.kind == .video ? "video" : "photo")) { _ in }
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
        if detail.summary.kind == .video {
            MemoryVideoPlayer(root: library.directory, item: detail.summary)
                .frame(height: 260)
        } else if let image = ThumbnailCache.image(root: library.directory, relative: path) {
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
            LibraryItemTagSection(library: library, tagIDs: detail.audienceIDs, association: .audience) {
                editingAudience = true
            }
            LibraryItemTagSection(library: library, tagIDs: Set(detail.tags.map(\.id))) {
                editingTags = true
            }
            Section("Caption") {
                TextField("Caption", text: $caption, axis: .vertical)
                Button("Save caption") { library.setCaption(caption, item: itemID) }
            }
            MediaDateSection(detail: detail) { library.setUserDate($0, items: [itemID]) }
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

    private func exportDocument(_ detail: ItemDetail) -> ExportedFile? {
        guard let path = detail.summary.originalPath, let data = library.bytes(path) else { return nil }
        return ExportedFile(data: data, type: exportType(detail.summary))
    }

    private func exportType(_ item: ItemSummary) -> UTType {
        guard item.kind == .video else { return .image }
        return UTType(mimeType: item.mime) ?? .movie
    }
}

struct PhotoBrowser: View {
    @ObservedObject var library: GroupLibrary
    let itemID: UUID
    let audience: String
    private let selectedVideo: ItemSummary?
    private let galleryItems: [ItemSummary]?
    var showsClose: Bool
    var onClose: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var currentID: UUID
    @State private var showInspector: Bool

    init(library: GroupLibrary, itemID: UUID, audience: String, showsClose: Bool, selectedVideo: ItemSummary? = nil,
         galleryItems: [ItemSummary]? = nil, onClose: @escaping () -> Void) {
        self.library = library
        self.itemID = itemID
        self.audience = audience
        self.showsClose = showsClose
        self.selectedVideo = selectedVideo
        self.galleryItems = galleryItems
        self.onClose = onClose
        _currentID = State(initialValue: itemID)
        _showInspector = State(initialValue: false)
    }

    private var wide: Bool { horizontalSize == .regular }
    private var items: [ItemSummary] { galleryItems ?? library.memories }
    private var current: ItemSummary? {
        items.first { $0.id == currentID } ?? selectedVideo ?? items.first { $0.id == itemID }
    }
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
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: onClose)
                            .accessibilityValue(PreviewLaunch.flag("KFVerifyPhotoSelection") ? editorID.uuidString : "")
                    }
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

    @ViewBuilder
    private func photoWell(_ size: CGSize) -> some View {
        if let selectedVideo {
            MemoryVideoPlayer(root: library.directory, item: selectedVideo)
                .frame(width: max(size.width, 1), height: max(size.height, 1))
                .background(Color.black)
        } else {
            pagedMedia(size)
        }
    }

    private func pagedMedia(_ size: CGSize) -> some View {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        return TabView(selection: $currentID) {
            ForEach(items) { item in
                ZStack {
                    if item.kind == .video {
                        if item.id == currentID {
                            MemoryVideoPlayer(root: library.directory, item: item)
                        } else {
                            Color.black
                        }
                    } else {
                        FittedPhoto(library: library, item: item, audience: audience, width: width, height: height)
                    }
                }
                .frame(width: width, height: height)
                .tag(item.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(width: width, height: height)
        .background(Color.black)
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
                    .accessibilityIdentifier("photo.image.\(item.id.uuidString)")
            } else {
                ContentUnavailableView("No preview", systemImage: "photo")
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }
}

// Catalog originals are extensionless. A temporary hard link gives AVFoundation
// the container suffix without copying the video or changing its stored path.
private struct PlayableMovie {
    let url: URL
    let folder: URL

    init(root: URL, item: ItemSummary) throws {
        guard let original = item.originalPath else { throw CocoaError(.fileNoSuchFile) }
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        let ext = (item.filename as NSString?)?.pathExtension
        let suffix = ext.flatMap { $0.isEmpty ? nil : $0 } ?? UTType(mimeType: item.mime)?.preferredFilenameExtension ?? "mov"
        let movie = directory.appendingPathComponent("video").appendingPathExtension(suffix)
        do {
            try manager.linkItem(at: root.appendingPathComponent(original), to: movie)
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
        folder = directory
        url = movie
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

private struct MemoryVideoPlayer: View {
    let root: URL
    let item: ItemSummary
    @State private var movie: PlayableMovie?
    @State private var player: AVPlayer?
    @State private var started = false
    @State private var failed = false
    @State private var audioSessionActive = false

    var body: some View {
        ZStack {
            Color.black
            if failed {
                ContentUnavailableView("Video unavailable", systemImage: "video.slash")
            } else if let player, let playerItem = player.currentItem {
                MemoryVideoControls(player: player)
                    .onReceive(playerItem.publisher(for: \.status, options: [.initial, .new])
                        .receive(on: DispatchQueue.main)) { status in
                        guard self.player === player else { return }
                        if status == .readyToPlay && !started {
                            started = true
                            let session = AVAudioSession.sharedInstance()
                            do {
                                try session.setCategory(.playback, mode: .moviePlayback)
                                try session.setActive(true)
                                audioSessionActive = true
                            } catch {
                                // Let silent videos remain playable if audio activation fails.
                            }
                            player.play()
                        } else if status == .failed {
                            failed = true
                        }
                    }
            }
            if !started && !failed {
                ProgressView("Loading video")
                    .tint(.white)
                    .foregroundStyle(.white)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.video.player.\(item.id.uuidString)")
        .onAppear {
            guard player == nil else { return }
            do {
                let file = try PlayableMovie(root: root, item: item)
                movie = file
                player = AVPlayer(url: file.url)
            } catch {
                failed = true
            }
        }
        .onDisappear {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
            if audioSessionActive {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                audioSessionActive = false
            }
            movie?.remove()
            movie = nil
            started = false
            failed = false
        }
    }
}

private struct MemoryVideoControls: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}

struct VideoThumbnailBadge: View {
    let library: GroupLibrary
    let item: ItemSummary
    @State private var duration: String?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "play.fill")
            if let duration { Text(duration).monospacedDigit() }
        }
        .font(.caption2.weight(.semibold))
        .padding(4)
        .foregroundStyle(.white)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
        .padding(4)
        .allowsHitTesting(false)
        .task(id: item.originalPath) {
            duration = nil
            guard let movie = try? PlayableMovie(root: library.directory, item: item) else { return }
            defer { movie.remove() }
            let asset = AVURLAsset(url: movie.url)
            guard let seconds = try? await asset.load(.duration).seconds,
                  seconds.isFinite, seconds >= 0, seconds < Double(Int.max), !Task.isCancelled else { return }
            let whole = Int(seconds)
            let minutes = whole / 60
            duration = minutes < 60
                ? String(format: "%d:%02d", minutes, whole % 60)
                : String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, whole % 60)
        }
    }
}

struct ImagePayload: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .data) { $0.data }
    }
}
