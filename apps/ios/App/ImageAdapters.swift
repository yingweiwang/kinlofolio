import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit
import Vision
import KinlofolioLibrary

enum ImageMetadataReader {
    static func read(_ data: Data, filename: String?) -> ImportMetadata {
        var metadata = ImportMetadata()
        metadata.filenameDate = filename.flatMap(CaptureDateParser.filename)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return metadata
        }
        if let width = properties[kCGImagePropertyPixelWidth] as? Int { metadata.pixelWidth = width }
        if let height = properties[kCGImagePropertyPixelHeight] as? Int { metadata.pixelHeight = height }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            let make = tiff[kCGImagePropertyTIFFMake] as? String
            let model = tiff[kCGImagePropertyTIFFModel] as? String
            metadata.camera = [make, model].compactMap { $0 }.joined(separator: " ")
            if metadata.camera?.isEmpty == true { metadata.camera = nil }
        }
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            metadata.lens = exif[kCGImagePropertyExifLensModel] as? String
            if let date = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
                let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
                metadata.captured = CaptureDateParser.exif(date, offset: offset)
            }
        }
        if let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] {
            if let latitude = gps[kCGImagePropertyGPSLatitude] as? Double {
                let ref = gps[kCGImagePropertyGPSLatitudeRef] as? String
                metadata.gpsLatitude = ref == "S" ? -abs(latitude) : latitude
            }
            if let longitude = gps[kCGImagePropertyGPSLongitude] as? Double {
                let ref = gps[kCGImagePropertyGPSLongitudeRef] as? String
                metadata.gpsLongitude = ref == "W" ? -abs(longitude) : longitude
            }
        }
        if let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            metadata.suggestedTagNames = keywords(iptc[kCGImagePropertyIPTCKeywords])
            if metadata.caption == nil {
                metadata.caption = iptc[kCGImagePropertyIPTCCaptionAbstract] as? String
            }
        }
        return metadata
    }

    private static func keywords(_ value: Any?) -> [String] {
        if let many = value as? [String] { return many }
        if let one = value as? String { return [one] }
        return []
    }
}

enum ImageDerivatives {
    static func make(from data: Data, policy: DerivativePolicy = .standard) -> (thumbnail: Data?, screen: Data?) {
        (jpeg(data, maxEdge: policy.thumbnail.maxEdgePixels, quality: policy.thumbnail.jpegQuality),
         jpeg(data, maxEdge: policy.screen.maxEdgePixels, quality: policy.screen.jpegQuality))
    }

    static func jpeg(_ data: Data, maxEdge: Int, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let properties = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

enum VisionText {
    /// English first, then Simplified and Traditional Chinese. Runs on device.
    static func recognize(_ image: UIImage) -> String {
        recognize(images: [image])
    }

    static func recognize(images: [UIImage]) -> String {
        images.compactMap { image -> String? in
            guard let cgImage = image.cgImage else { return nil }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
            let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
            return text.isEmpty ? nil : text
        }.joined(separator: "\n")
    }
}

@MainActor
enum ThumbnailCache {
    static let images = NSCache<NSString, UIImage>()

    static func image(root: URL, relative: String?) -> UIImage? {
        guard let relative else { return nil }
        if let cached = images.object(forKey: relative as NSString) { return cached }
        let url = root.appendingPathComponent(relative)
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
        images.setObject(image, forKey: relative as NSString)
        return image
    }
}
