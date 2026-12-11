#if os(macOS)
import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import GlyphWallCore
import ImageIO
import UniformTypeIdentifiers

struct Wallpaper: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let kind: WallKind
    let scene: Scene?
    let url: URL?
    let isBuiltIn: Bool
}

struct SavedAsset: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let ext: String
    let kind: WallKind
    let detail: String
    var fileName: String { id.uuidString + "." + ext }
    var wallID: String { id.uuidString }
}

enum Visual {
    case scene(Scene)
    case still(CGImage, CGSize)
    case animated([CGImage], FrameClock, CGSize)
    case movie(URL, CGSize, Double)

    var kind: WallKind {
        switch self { case .scene: .ascii; case .still: .photo; case .animated: .animated; case .movie: .video }
    }

    var detail: String {
        switch self {
        case .scene(let scene): return "\(scene.cols)×\(scene.rows) · \(scene.fps) FPS"
        case .still(_, let size): return dimensions(size)
        case .animated(let images, _, let size): return "\(dimensions(size)) · \(images.count) кадров"
        case .movie(_, let size, let seconds): return "\(dimensions(size)) · \(String(format: "%.1f", seconds)) с"
        }
    }

    private func dimensions(_ size: CGSize) -> String { "\(Int(size.width))×\(Int(size.height))" }
}

enum MediaIssue: LocalizedError {
    case unsupported, invalid, heavy, frames, movie, export, size
    var errorDescription: String? {
        switch self {
        case .unsupported: "Этот формат не поддерживается. Выбери изображение, MOV/MP4/M4V или сцену GlyphWall."
        case .invalid: "Файл повреждён или macOS не смогла прочитать изображение."
        case .heavy: "Файл превышает лимит GlyphWall: 400 МБ для изображения, 2 ГБ для видео."
        case .frames: "В анимации слишком много кадров (максимум 400)."
        case .movie: "Видео не воспроизводится в AVFoundation или не содержит видеодорожки."
        case .export: "Не удалось записать PNG."
        case .size: "Выход превышает 8192 пикселей по стороне или 32 мегапикселя. Выбери меньший масштаб."
        }
    }
}

enum MediaReader {
    private static let imageBudget = 32_000_000

    static func prepare(_ item: Wallpaper) async throws -> Visual {
        if let scene = item.scene { return .scene(scene) }
        guard let url = item.url else { throw MediaIssue.invalid }
        return try await read(url)
    }

    static func validateFile(_ url: URL) throws -> WallKind {
        guard url.isFileURL, let likely = WallKind.tentativeKind(forExtension: url.pathExtension) else { throw MediaIssue.unsupported }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else { throw MediaIssue.invalid }
        if likely == .ascii, size > Scene.maxBytes { throw Scene.Validation.size }
        guard size <= (likely == .video ? 2_000_000_000 : 400_000_000) else { throw MediaIssue.heavy }
        return likely
    }

    static func read(_ url: URL) async throws -> Visual {
        let kind = try validateFile(url)
        if kind == .video {
            let video = AVURLAsset(url: url)
            guard try await video.load(.isPlayable),
                  let track = try await video.loadTracks(withMediaType: .video).first else { throw MediaIssue.movie }
            let duration = try await video.load(.duration).seconds
            let raw = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let size = raw.applying(transform)
            let width = abs(size.width.rounded()), height = abs(size.height.rounded())
            guard duration.isFinite, duration > 0, width >= 1, height >= 1, width <= 16_384, height <= 16_384 else { throw MediaIssue.movie }
            return .movie(url, CGSize(width: width, height: height), duration)
        }
        let operation = Task.detached(priority: .userInitiated) { () throws -> Visual in
            if kind == .ascii { return .scene(try Scene.read(Data(contentsOf: url))) }
            return try loadImage(url)
        }
        return try await withTaskCancellationHandler(operation: { try await operation.value }, onCancel: { operation.cancel() })
    }

    private static func source(_ url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetStatus(source) == .statusComplete else { throw MediaIssue.invalid }
        return source
    }

    private static func properties(_ source: CGImageSource, index: Int) -> [String: Any] {
        CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] ?? [:]
    }

    private static func originalSize(_ props: [String: Any]) throws -> CGSize {
        guard let width = props[kCGImagePropertyPixelWidth as String] as? Int,
              let height = props[kCGImagePropertyPixelHeight as String] as? Int,
              (1...32768).contains(width), (1...32768).contains(height), width * height <= 100_000_000 else { throw MediaIssue.invalid }
        let orientation = props[kCGImagePropertyOrientation as String] as? Int ?? 1
        return (5...8).contains(orientation) ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    private static func image(_ source: CGImageSource, index: Int, cap: Int) throws -> CGImage {
        guard let raster = CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: cap,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary) else { throw MediaIssue.invalid }
        return raster
    }

    private static func loadImage(_ url: URL) throws -> Visual {
        let src = try source(url)
        let props = properties(src, index: 0)
        let size = try originalSize(props)
        let frameCount = CGImageSourceGetCount(src)
        let type = CGImageSourceGetType(src) as String? ?? ""
        let animation = frameCount > 1 && (type == UTType.gif.identifier || type == UTType.png.identifier)
        if animation {
            guard frameCount <= 400 else { throw MediaIssue.frames }
            // Conservative square bound (≤128 MB decoded across the frames).
            let cap = max(64, min(1600, Int(sqrt(Double(imageBudget / frameCount)))))
            var frames: [CGImage] = [], delays: [Double] = []
            for index in 0..<frameCount {
                try Task.checkCancellation()
                let frame = properties(src, index: index)
                _ = try originalSize(frame)
                frames.append(try image(src, index: index, cap: cap))
                let gif = frame[kCGImagePropertyGIFDictionary as String] as? [String: Any]
                let png = frame[kCGImagePropertyPNGDictionary as String] as? [String: Any]
                let local = gif ?? png ?? [:]
                delays.append(local["UnclampedDelayTime"] as? Double ?? local["DelayTime"] as? Double ?? 0.1)
            }
            return .animated(frames, FrameClock(delays: delays), size)
        }
        let cap = min(8192, Int(sqrt(Double(imageBudget) / (size.width * size.height)) * max(size.width, size.height)),
                      Int(max(size.width, size.height)))
        return .still(try image(src, index: 0, cap: max(1, cap)), size)
    }

    static func upscale(_ sourceURL: URL, to output: URL, factor: Int, sharpen: Bool) async throws -> CGSize {
        let job = Task.detached(priority: .userInitiated) { () throws -> CGSize in
            guard try validateFile(sourceURL) == .photo else { throw MediaIssue.unsupported }
            let src = try source(sourceURL)
            guard CGImageSourceGetCount(src) == 1 else { throw MediaIssue.unsupported }
            let original = try originalSize(properties(src, index: 0))
            guard let size = PixelGeometry.upscaledSize(width: Int(original.width), height: Int(original.height), factor: factor)
            else { throw MediaIssue.size }
            let raster = try image(src, index: 0, cap: Int(max(original.width, original.height)))
            let scale = CIFilter.lanczosScaleTransform()
            scale.inputImage = CIImage(cgImage: raster)
            scale.aspectRatio = 1
            scale.scale = Float(factor)
            guard let scaled = scale.outputImage else { throw MediaIssue.export }
            let rendered: CIImage
            if sharpen {
                let filter = CIFilter.sharpenLuminance()
                filter.inputImage = scaled
                filter.sharpness = 0.32
                rendered = filter.outputImage ?? scaled
            } else { rendered = scaled }
            let context = CIContext(options: [.cacheIntermediates: false])
            let bounds = CGRect(origin: scaled.extent.origin, size: size)
            try Task.checkCancellation()
            guard let final = context.createCGImage(rendered, from: bounds) else { throw MediaIssue.export }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
            else { throw MediaIssue.export }
            CGImageDestinationAddImage(destination, final, nil)
            guard CGImageDestinationFinalize(destination) else { throw MediaIssue.export }
            try Task.checkCancellation()
            try (data as Data).write(to: output, options: .atomic)
            return size
        }
        return try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
    }
}
#endif
