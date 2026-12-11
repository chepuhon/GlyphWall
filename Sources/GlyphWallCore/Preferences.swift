import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum LayoutMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill, fit, stretch
    public var id: String { rawValue }
    public var title: String {
        switch self { case .fill: return "Заполнить"; case .fit: return "Вписать"; case .stretch: return "Растянуть" }
    }
}

public enum WallKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case ascii, photo, animated, video
    public var id: String { rawValue }
    public var title: String {
        switch self { case .ascii: return "ASCII"; case .photo: return "Фото"; case .animated: return "Анимация"; case .video: return "Видео" }
    }
    public var symbol: String {
        switch self { case .ascii: return "text.alignleft"; case .photo: return "photo"; case .animated: return "sparkles.tv"; case .video: return "film" }
    }
    public static let allowedExtensions = ["glyphwall", "json", "png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "bmp", "webp", "gif", "apng", "mov", "mp4", "m4v"]
    public static func tentativeKind(forExtension ext: String) -> WallKind? {
        switch ext.lowercased() {
        case "glyphwall", "json": return .ascii
        case "mov", "mp4", "m4v": return .video
        case "gif", "apng": return .animated
        case "png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "bmp", "webp": return .photo
        default: return nil
        }
    }
}

public struct DisplayStyle: Codable, Equatable, Sendable {
    public var layout: LayoutMode = .fill
    public var frameLimit: Double = 24
    public var brightness: Double = 1
    public var speed: Double = 1
    public init(layout: LayoutMode = .fill, frameLimit: Double = 24, brightness: Double = 1, speed: Double = 1) {
        self.layout = layout
        self.frameLimit = frameLimit
        self.brightness = brightness
        self.speed = speed
    }
    public var effectiveFPS: Double { Self.clamp(frameLimit, defaultValue: 24, min: 5, max: 60) }
    public var effectiveBrightness: Double { Self.clamp(brightness, defaultValue: 1, min: 0.20, max: 1) }
    public var effectiveSpeed: Double { Self.clamp(speed, defaultValue: 1, min: 0.25, max: 2) }
    private static func clamp(_ value: Double, defaultValue: Double, min minimum: Double, max maximum: Double) -> Double {
        value.isFinite ? Swift.min(maximum, Swift.max(minimum, value)) : defaultValue
    }
}

public struct DisplaySettings: Codable, Equatable, Sendable {
    public var assetID: String?
    public var style: DisplayStyle
    public init(assetID: String? = nil, style: DisplayStyle = DisplayStyle()) {
        self.assetID = assetID; self.style = style
    }
}

/// A draw plan used by the desktop and studio preview; never changes the source asset.
public enum PixelGeometry {
    public static func drawRect(image: CGSize, in bounds: CGSize, mode: LayoutMode) -> CGRect {
        guard image.width.isFinite, image.height.isFinite, bounds.width.isFinite, bounds.height.isFinite,
              image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return CGRect(x: 0, y: 0, width: 0, height: 0) }
        if mode == .stretch { return CGRect(origin: CGPoint(x: 0, y: 0), size: bounds) }
        let sx: CGFloat = bounds.width / image.width
        let sy: CGFloat = bounds.height / image.height
        let scale: CGFloat = mode == .fill ? max(sx, sy) : min(sx, sy)
        let width: CGFloat = image.width * scale
        let height: CGFloat = image.height * scale
        let x: CGFloat = (bounds.width - width) / 2
        let y: CGFloat = (bounds.height - height) / 2
        return CGRect(x: x, y: y, width: width, height: height)
    }

    public static func upscaledSize(width: Int, height: Int, factor: Int) -> CGSize? {
        guard (1...12_000).contains(width), (1...12_000).contains(height), [2, 4].contains(factor) else { return nil }
        let resultW = width * factor, resultH = height * factor
        guard resultW <= 8192, resultH <= 8192, resultW * resultH <= 32_000_000 else { return nil }
        return CGSize(width: CGFloat(resultW), height: CGFloat(resultH))
    }
}
