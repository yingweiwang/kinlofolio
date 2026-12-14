import SwiftUI
import AVFoundation
@preconcurrency import UIKit
import PhotosUI
import UniformTypeIdentifiers
@preconcurrency import VisionKit
import PDFKit
import KinlofolioCatalog
import KinlofolioLibrary

enum ImportBuilder {
    static func photoRequest(data: Data, filename: String?, sourceRef: String?, source: ItemSource = .picker) -> ImportRequest {
        let metadata = ImageMetadataReader.read(data, filename: filename)
        let derivatives = ImageDerivatives.make(from: data)
        return ImportRequest(
            original: data, mime: mime(filename: filename, fallback: "image/jpeg"), filename: filename,
            kind: .photo, source: source, sourceRef: sourceRef, thumbnail: derivatives.thumbnail,
            screen: derivatives.screen, metadata: metadata
        )
    }

    static func videoRequest(url: URL, sourceRef: String?, source: ItemSource) async throws -> ImportRequest {
        let asset = AVURLAsset(url: url)
        guard try await asset.load(.isPlayable), !(try await asset.loadTracks(withMediaType: .video)).isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let edge = DerivativePolicy.standard.thumbnail.maxEdgePixels
        generator.maximumSize = CGSize(width: CGFloat(edge), height: CGFloat(edge))
        let frame = try? await generator.image(at: .zero).image
        let thumbnail = frame.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.8) }
        var metadata = ImportMetadata(filenameDate: CaptureDateParser.filename(url.lastPathComponent))
        if let timestamp = try? await asset.load(.creationDate),
           let date = try? await timestamp.load(.dateValue) {
            let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
            if let year = parts.year, let month = parts.month, let day = parts.day {
                metadata.captured = DateSpec.day(year: year, month: month, day: day, origin: .exif)
            }
        }
        return ImportRequest(original: try Data(contentsOf: url, options: source == .files ? [] : .mappedIfSafe),
                             mime: mime(filename: url.lastPathComponent, fallback: "video/quicktime"),
                             filename: url.lastPathComponent, kind: .video, source: source,
                             sourceRef: sourceRef, thumbnail: thumbnail, metadata: metadata)
    }

    static func fileRequest(data: Data, filename: String) -> ImportRequest {
        let type = UTType(filenameExtension: (filename as NSString).pathExtension)
        let mime = type?.preferredMIMEType ?? "application/octet-stream"
        let kind: ItemKind = type?.conforms(to: .image) == true ? .document : (type?.conforms(to: .pdf) == true ? .document : .document)
        var metadata = ImportMetadata(filenameDate: CaptureDateParser.filename(filename), title: (filename as NSString).deletingPathExtension)
        if type?.conforms(to: .image) == true {
            metadata = ImageMetadataReader.read(data, filename: filename)
            metadata.title = metadata.title ?? (filename as NSString).deletingPathExtension
        }
        let derivatives = type?.conforms(to: .image) == true ? ImageDerivatives.make(from: data) : (nil, nil)
        return ImportRequest(
            original: data, mime: mime, filename: filename, kind: kind, source: .files,
            thumbnail: derivatives.0, screen: derivatives.1, metadata: metadata
        )
    }

    static func scanRequest(images: [UIImage]) -> (ImportRequest, String)? {
        guard !images.isEmpty else { return nil }
        let document = PDFDocument()
        for (index, image) in images.enumerated() {
            if let page = PDFPage(image: image) { document.insert(page, at: index) }
        }
        guard let data = document.dataRepresentation() else { return nil }
        let text = VisionText.recognize(images: images)
        let preview = images.first?.jpegData(compressionQuality: 0.7)
        let metadata = ImportMetadata(title: "Scan", documentType: "scan")
        return (ImportRequest(
            original: data, mime: "application/pdf", filename: "scan.pdf", kind: .scan, source: .scanner,
            thumbnail: preview, screen: preview, metadata: metadata
        ), text)
    }

    private static func mime(filename: String?, fallback: String) -> String {
        guard let filename else { return fallback }
        return UTType(filenameExtension: (filename as NSString).pathExtension)?.preferredMIMEType ?? fallback
    }
}

struct DocumentScanner: UIViewControllerRepresentable {
    var onCancel: () -> Void
    var onScan: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onCancel: () -> Void
        let onScan: ([UIImage]) -> Void

        init(_ parent: DocumentScanner) {
            self.onCancel = parent.onCancel
            self.onScan = parent.onScan
        }

        nonisolated func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            MainActor.assumeIsolated { self.onCancel() }
        }

        nonisolated func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            MainActor.assumeIsolated { self.onCancel() }
        }

        nonisolated func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            MainActor.assumeIsolated {
                var images: [UIImage] = []
                for index in 0..<scan.pageCount { images.append(scan.imageOfPage(at: index)) }
                self.onScan(images)
            }
        }
    }
}

struct CameraCapture: UIViewControllerRepresentable {
    var onCancel: () -> Void
    var onPhoto: (Data) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onCancel: onCancel, onPhoto: onPhoto) }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCancel: () -> Void
        let onPhoto: (Data) -> Void

        init(onCancel: @escaping () -> Void, onPhoto: @escaping (Data) -> Void) {
            self.onCancel = onCancel
            self.onPhoto = onPhoto
        }

        nonisolated func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            MainActor.assumeIsolated { self.onCancel() }
        }

        nonisolated func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92)
            MainActor.assumeIsolated {
                if let data {
                    self.onPhoto(data)
                } else {
                    self.onCancel()
                }
            }
        }
    }
}

struct ExportedFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data
    var type: UTType
    init(data: Data, type: UTType) {
        self.data = data
        self.type = type
    }
    init(configuration: ReadConfiguration) throws { data = Data(); type = .data }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}


struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let file = folder.appendingPathComponent(received.file.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: received.file, to: file)
                return ImportedMovie(url: file)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
    }
}
