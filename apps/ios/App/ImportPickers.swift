import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import VisionKit
import PDFKit
import KinlofolioCatalog
import KinlofolioLibrary

enum ImportBuilder {
    static func photoRequest(data: Data, filename: String?, sourceRef: String?) -> ImportRequest {
        let metadata = ImageMetadataReader.read(data, filename: filename)
        let derivatives = ImageDerivatives.make(from: data)
        return ImportRequest(
            original: data, mime: mime(filename: filename, fallback: "image/jpeg"), filename: filename,
            kind: .photo, source: .picker, sourceRef: sourceRef, thumbnail: derivatives.thumbnail,
            screen: derivatives.screen, metadata: metadata
        )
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

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        // VisionKit delivers these callbacks on the main thread. The closures are
        // stored nonisolated so the delegate methods can call them without sending
        // the coordinator into a main-actor closure.
        nonisolated(unsafe) let onCancel: () -> Void
        nonisolated(unsafe) let onScan: ([UIImage]) -> Void

        init(_ parent: DocumentScanner) {
            self.onCancel = parent.onCancel
            self.onScan = parent.onScan
        }

        nonisolated func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        nonisolated func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onCancel()
        }

        nonisolated func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var images: [UIImage] = []
            for index in 0..<scan.pageCount { images.append(scan.imageOfPage(at: index)) }
            onScan(images)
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
