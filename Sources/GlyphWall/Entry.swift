import Foundation
import GlyphWallCore

enum SceneBundle {
    static var bundle: Bundle {
        if let url = Bundle.main.url(forResource: "GlyphWall_GlyphWall", withExtension: "bundle"),
           let bundle = Bundle(url: url) { return bundle }
        return Bundle.module
    }

    static func load() -> (scenes: [Scene], problems: [String]) {
        let root = bundle.resourceURL?.appendingPathComponent("Scenes", isDirectory: true)
        guard let root,
              let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey])
        else { return ([], ["Папка Scenes не найдена в ресурсах."]) }
        var result: [Scene] = [], failures: [String] = [], ids = Set<String>()
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension.lowercased() == "json" {
            do {
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Scene.maxBytes else { throw Scene.Validation.size }
                let item = try Scene.read(Data(contentsOf: url))
                guard ids.insert(item.id).inserted else { failures.append("Повтор ID: \(item.id)"); continue }
                result.append(item)
            } catch { failures.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        return (result, failures)
    }

    static func printValidation(require minimum: Int = 0) -> Bool {
        let info = load()
        print("Bundle: \(bundle.bundleURL.path)")
        print("Scenes: \(info.scenes.count)")
        for scene in info.scenes {
            print("\(scene.id): \(scene.cols)×\(scene.rows), \(scene.frames.count) frames @ \(scene.fps) fps")
        }
        for error in info.problems { print("Error: \(error)") }
        return info.problems.isEmpty && info.scenes.count >= minimum
    }
}

#if !os(macOS)
@main struct PortableEntry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--validate-resources") {
            Foundation.exit(SceneBundle.printValidation() ? 0 : 1)
        }
        print("GlyphWall is a native macOS 14+ app. Use swift test for the portable core.")
    }
}
#endif
