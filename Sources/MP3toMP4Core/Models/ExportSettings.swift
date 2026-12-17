import CoreGraphics
import Foundation

public enum ResolutionPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case hd1080
    case hd720
    case uhd4k
    case shorts1080

    public var id: String { rawValue }

    public var width: Int {
        switch self {
        case .hd1080: return 1920
        case .hd720: return 1280
        case .uhd4k: return 3840
        case .shorts1080: return 1080
        }
    }

    public var height: Int {
        switch self {
        case .hd1080: return 1080
        case .hd720: return 720
        case .uhd4k: return 2160
        case .shorts1080: return 1920
        }
    }

    public var size: CGSize {
        CGSize(width: width, height: height)
    }

    public var displayName: String {
        switch self {
        case .hd1080: return "1080p"
        case .hd720: return "720p"
        case .uhd4k: return "4K"
        case .shorts1080: return "9:16 Vertical"
        }
    }

    public var aspectLabel: String {
        switch self {
        case .hd1080: return "1920 × 1080 • Full HD 16:9"
        case .hd720: return "1280 × 720 • HD 16:9"
        case .uhd4k: return "3840 × 2160 • 4K UHD 16:9"
        case .shorts1080: return "1080 × 1920 • Vertical 9:16"
        }
    }

    public var targetBitrate: Int {
        switch self {
        case .hd1080: return 2_500_000
        case .hd720: return 1_500_000
        case .uhd4k: return 6_000_000
        case .shorts1080: return 2_500_000
        }
    }
}

public enum FramingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case blurredAmbient
    case fitColor
    case cropFill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blurredAmbient: return "Blurred"
        case .fitColor: return "Fit Color"
        case .cropFill: return "Crop Fill"
        }
    }
}

public enum FitColorMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case autoSampled
    case black
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .autoSampled: return "Auto"
        case .black: return "Black"
        case .custom: return "Custom"
        }
    }
}

public enum OverlayPosition: String, CaseIterable, Codable, Sendable, Identifiable {
    case bottomLeft
    case bottomCenter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bottomLeft: return "Bottom Left"
        case .bottomCenter: return "Bottom Center"
        }
    }
}

public enum OutputDestinationMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case sameAsSource
    case customFolder

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sameAsSource: return "Next to MP3"
        case .customFolder: return "Custom Folder"
        }
    }
}

public struct RGBAColor: Codable, Sendable, Equatable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(max(red, 0.0), 1.0)
        self.green = min(max(green, 0.0), 1.0)
        self.blue = min(max(blue, 0.0), 1.0)
        self.alpha = min(max(alpha, 0.0), 1.0)
    }

    public static let black = RGBAColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1.0)

    public var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

public struct ExportSettings: Codable, Sendable, Equatable {
    public var useEmbeddedArtwork: Bool
    public var resolution: ResolutionPreset
    public var framingMode: FramingMode
    public var blurIntensity: Double
    public var fitColorMode: FitColorMode
    public var customColor: RGBAColor
    public var showTextOverlay: Bool
    public var overlayPosition: OverlayPosition
    public var outputDestinationMode: OutputDestinationMode
    public var customOutputFolderPath: String?
    public var sharedCoverPath: String?

    public init(
        useEmbeddedArtwork: Bool = true,
        resolution: ResolutionPreset = .hd1080,
        framingMode: FramingMode = .blurredAmbient,
        blurIntensity: Double = 0.55,
        fitColorMode: FitColorMode = .autoSampled,
        customColor: RGBAColor = .black,
        showTextOverlay: Bool = false,
        overlayPosition: OverlayPosition = .bottomLeft,
        outputDestinationMode: OutputDestinationMode = .sameAsSource,
        customOutputFolderPath: String? = nil,
        sharedCoverPath: String? = nil
    ) {
        self.useEmbeddedArtwork = useEmbeddedArtwork
        self.resolution = resolution
        self.framingMode = framingMode
        self.blurIntensity = blurIntensity
        self.fitColorMode = fitColorMode
        self.customColor = customColor
        self.showTextOverlay = showTextOverlay
        self.overlayPosition = overlayPosition
        self.outputDestinationMode = outputDestinationMode
        self.customOutputFolderPath = customOutputFolderPath
        self.sharedCoverPath = sharedCoverPath
    }

    private static let defaultsKey = "com.mp3tomp4.exportSettings.v1"

    public static func load(from userDefaults: UserDefaults = .standard) -> ExportSettings {
        guard let data = userDefaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(ExportSettings.self, from: data) else {
            return ExportSettings()
        }
        return decoded
    }

    public func save(to userDefaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        userDefaults.set(data, forKey: Self.defaultsKey)
    }
}
