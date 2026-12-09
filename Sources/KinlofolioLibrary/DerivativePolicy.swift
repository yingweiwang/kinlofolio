import Foundation

public enum DerivativeRole: String, Codable, CaseIterable, Sendable {
    case thumbnail
    case screen
}

public struct DerivativeTier: Equatable, Sendable, Codable {
    public var role: DerivativeRole
    /// Longest edge of the decoded derivative, in pixels.
    public var maxEdgePixels: Int
    public var mimeType: String
    /// JPEG quality passed to the platform encoder, from 0 to 1.
    public var jpegQuality: Double

    public init(role: DerivativeRole, maxEdgePixels: Int, mimeType: String, jpegQuality: Double) {
        self.role = role
        self.maxEdgePixels = maxEdgePixels
        self.mimeType = mimeType
        self.jpegQuality = jpegQuality
    }
}

public enum DerivativePurpose: String, Sendable {
    /// Grid and timeline cells.
    case grid
    /// Fit-to-screen browsing.
    case browsing
    /// Pinch zoom or a 1:1 view.
    case zoom
    case export
    case share
}

/// Originals stay on device. Browsing uses a screen-sized JPEG and grids use a small JPEG.
/// The original is opened for zoom past the screen tier, and for export or share.
///
/// Sizes cover the owner's devices at their native pixel counts:
/// iPhone 13 Pro Max is 1284×2778 px and iPad Pro 13-inch (M4) is 2064×2752 px.
/// The screen tier's 2800 px long edge covers both without upscaling a fit-to-screen view.
/// The 480 px thumbnail covers a grid cell on a 3x phone and a 2x iPad.
public struct DerivativePolicy: Equatable, Sendable {
    public var thumbnail: DerivativeTier
    public var screen: DerivativeTier

    public init(thumbnail: DerivativeTier, screen: DerivativeTier) {
        self.thumbnail = thumbnail
        self.screen = screen
    }

    public static let standard = DerivativePolicy(
        thumbnail: DerivativeTier(role: .thumbnail, maxEdgePixels: 480, mimeType: "image/jpeg", jpegQuality: 0.70),
        screen: DerivativeTier(role: .screen, maxEdgePixels: 2800, mimeType: "image/jpeg", jpegQuality: 0.80)
    )

    public func tier(for purpose: DerivativePurpose) -> DerivativeTier? {
        switch purpose {
        case .grid: return thumbnail
        case .browsing: return screen
        case .zoom, .export, .share: return nil
        }
    }

    /// `requestedMaxEdge` is the pixel size the view needs. Zoom uses the original once that
    /// exceeds the screen derivative.
    public func usesOriginal(for purpose: DerivativePurpose, requestedMaxEdge: Int? = nil) -> Bool {
        switch purpose {
        case .grid, .browsing:
            return false
        case .export, .share:
            return true
        case .zoom:
            let needed = requestedMaxEdge ?? (screen.maxEdgePixels + 1)
            return needed > screen.maxEdgePixels
        }
    }
}

public enum ObjectRole: String, Codable, Sendable {
    case original
    case thumbnail
    case screen
}

public enum ObjectLayout {
    /// `objects/<role>/<blob-uuid>` with no filename and no extension.
    public static func relativePath(role: ObjectRole, blobID: UUID) -> String {
        "objects/\(role.rawValue)/\(blobID.storageString)"
    }
}
