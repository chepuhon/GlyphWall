import Foundation

public struct Scene: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let palette: [String]
    public let cols: Int
    public let rows: Int
    public let fps: Int
    public let frames: [String]

    public enum Validation: Error, LocalizedError, Equatable {
        case size, metadata, palette, grid, frame(Int)
        public var errorDescription: String? {
            switch self {
            case .size: return "Сцена слишком большая (больше 8 МБ)."
            case .metadata: return "В сцене нет допустимого ID или названия."
            case .palette: return "Для сцены нужны четыре цвета #RRGGBB."
            case .grid: return "Допустимая сетка 4–200 × 4–100, 1–60 кадр/с, до 240 кадров."
            case .frame(let index): return "Кадр \(index + 1) не соответствует размеру или содержит не-ASCII символы."
            }
        }
    }

    public static let maxBytes = 8 * 1024 * 1024

    public static func read(_ data: Data) throws -> Scene {
        guard data.count <= maxBytes else { throw Validation.size }
        let scene = try JSONDecoder().decode(Scene.self, from: data)
        try scene.validate()
        return scene
    }

    public func validate() throws {
        guard (1...80).contains(id.utf8.count),
              id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 120, subtitle.count <= 240 else { throw Validation.metadata }
        guard palette.count == 4, palette.allSatisfy({ Self.rgb($0) != nil }) else { throw Validation.palette }
        guard (4...200).contains(cols), (4...100).contains(rows), (1...60).contains(fps),
              (1...240).contains(frames.count) else { throw Validation.grid }
        for (index, frame) in frames.enumerated() {
            let lines = frame.split(separator: "\n", omittingEmptySubsequences: false)
            guard lines.count == rows, lines.allSatisfy({
                $0.utf8.count == cols && $0.utf8.allSatisfy { (32...126).contains($0) }
            }) else { throw Validation.frame(index) }
        }
    }

    public static func rgb(_ string: String) -> UInt32? {
        let bytes = string.utf8
        guard bytes.count == 7, bytes.first == 35,
              bytes.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        return UInt32(string.dropFirst(), radix: 16)
    }

    public func frameIndex(elapsed seconds: Double) -> Int {
        guard frames.count > 1, fps > 0, seconds.isFinite, seconds >= 0 else { return 0 }
        let period = Double(frames.count) / Double(fps)
        let position = seconds.truncatingRemainder(dividingBy: period) * Double(fps)
        return min(frames.count - 1, max(0, Int(position.rounded(.down))))
    }
}

/// Actual source frame delays, sampled at the chosen preview cadence.
public struct FrameClock: Sendable {
    private let ends: [Double]
    public var duration: Double { ends.last ?? 0 }
    public init(delays: [Double]) {
        var sum = 0.0
        ends = delays.map { delay in
            sum += delay.isFinite && delay >= 0.02 ? min(delay, 30) : 0.1
            return sum
        }
    }
    public func index(at elapsed: Double) -> Int {
        guard !ends.isEmpty, elapsed.isFinite, elapsed >= 0, duration > 0 else { return 0 }
        let time = elapsed.truncatingRemainder(dividingBy: duration)
        var low = 0, high = ends.count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if ends[mid] > time { high = mid } else { low = mid + 1 }
        }
        return low
    }
}
