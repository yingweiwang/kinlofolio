import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ChatPhotoPreview {
    static let maximumNotesPhotoBytes = 1_500_000

    static func prepare(_ image: Data) throws -> Data {
        try prepare(image, sizes: [PairedChatCrypto.maximumPhotoSide, 680, 480, 320],
                    maximumBytes: PairedChatCrypto.maximumPhotoBytes)
    }

    static func prepareNote(_ image: Data) throws -> Data {
        try prepare(image, sizes: [1_600, 1_200, 900, 680], maximumBytes: maximumNotesPhotoBytes)
    }

    private static func prepare(_ image: Data, sizes: [Int], maximumBytes: Int) throws -> Data {
        guard image.count <= 80_000_000,
              let source = CGImageSourceCreateWithData(image as CFData, nil)
        else { throw PairedChatCrypto.Failure.invalidPhoto }

        for size in sizes {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size
            ]
            guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { throw PairedChatCrypto.Failure.invalidPhoto }
            for quality in [0.8, 0.6, 0.4] {
                let bytes = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
                else { throw PairedChatCrypto.Failure.invalidPhoto }
                let metadata: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
                CGImageDestinationAddImage(destination, thumbnail, metadata as CFDictionary)
                if CGImageDestinationFinalize(destination), bytes.length <= maximumBytes {
                    return bytes as Data
                }
            }
        }
        throw PairedChatCrypto.Failure.invalidPhoto
    }
}
