#if os(macOS)
import AppKit
import AVFoundation
import Darwin
import GlyphWallCore
import SwiftUI

@main enum GlyphWallEntry {
    @MainActor static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments.first {
        case "--validate-resources":
            exit(SceneBundle.printValidation(require: arguments.contains("--require-scenes") ? 10 : 0) ? 0 : 1)
        case "--self-test":
            exit(await SelfCheck.run(arguments: Array(arguments.dropFirst())) ? 0 : 1)
        case "--help", "-h":
            print("""
            GlyphWall — local live wallpapers for macOS 14+
              --preview-only [file]       isolated studio preview; no desktop or persisted settings
              --validate-resources         print bundled scenes, add --require-scenes for release checks
              --self-test [files or dir]   offline media/upsample and hidden-window checks
            """)
        default:
            GlyphWallApp.main()
        }
    }
}

@MainActor private struct GlyphWallApp: App {
    @StateObject private var model: StudioModel
    private let fixture: URL?
    @State private var openedFixture = false

    init() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let previewOnly = arguments.contains("--preview-only") || arguments.contains("--ui-testing")
        if let position = arguments.firstIndex(of: "--preview-only"), arguments.indices.contains(position + 1),
           !arguments[position + 1].hasPrefix("--") {
            fixture = URL(fileURLWithPath: arguments[position + 1])
        } else { fixture = nil }
        _model = StateObject(wrappedValue: StudioModel(previewOnly: previewOnly))
    }

    var body: some SwiftUI.Scene {
        Window("GlyphWall", id: "studio") {
            StudioView(model: model)
                .task {
                    if !openedFixture, let fixture {
                        openedFixture = true
                        model.importFiles([fixture])
                    }
                }
        }
        .defaultSize(width: 1130, height: 700)
        .windowResizability(.contentMinSize)
        MenuBarExtra("GlyphWall", systemImage: "rectangle.inset.filled.on.rectangle") {
            GlyphMenu(model: model)
        }
    }
}

private struct GlyphMenu: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: StudioModel
    var body: some View {
        Button("Открыть GlyphWall") {
            openWindow(id: "studio")
            NSApp.activate()
        }
        Divider()
        Button(model.desktopPaused ? "Продолжить живые обои" : "Пауза живых обоев") {
            model.toggleDesktopPause()
        }.disabled(model.desktopCount == 0)
        Button("Остановить все живые обои") { model.stopAll() }.disabled(model.desktopCount == 0)
        Divider()
        Button("Выйти из GlyphWall") { model.persistNow(); NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

@MainActor private enum SelfCheck {
    static func run(arguments: [String]) async -> Bool {
        let resourcesOK = SceneBundle.printValidation(require: arguments.contains("--require-scenes") ? 10 : 0)
        _ = NSApplication.shared
        var success = resourcesOK
        if let screen = ScreenInfo.current().first {
            let first = WallpaperWindow.hidden(on: screen.nsScreen)
            let valid = first.ignoresMouseEvents && !first.canBecomeKey && !first.canBecomeMain && !first.isVisible
                && first.frame == screen.nsScreen.frame && first.styleMask == .borderless
                && first.level.rawValue > Int(CGWindowLevelForKey(.desktopWindow))
                && first.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow))
                && first.collectionBehavior.contains(.canJoinAllSpaces)
            print("Hidden desktop window: \(valid ? "PASS" : "FAIL"); clicks ignored, never ordered in")
            success = success && valid
            first.close()
        } else {
            print("Hidden desktop window: SKIP (no attached screen)")
        }
        var files: [URL] = []
        for path in arguments where !path.hasPrefix("--") {
            let url = URL(fileURLWithPath: path)
            do {
                let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if info.isDirectory == true {
                    let local = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                                           options: [.skipsHiddenFiles])
                    files += local.filter { WallKind.tentativeKind(forExtension: $0.pathExtension) != nil }.sorted { $0.path < $1.path }
                } else if info.isRegularFile == true { files.append(url) }
                else { print("FAIL: invalid fixture path \(path)"); success = false }
            } catch { print("FAIL: \(error.localizedDescription)"); success = false }
        }
        var upscaleChecked = false
        for url in files {
            let invalid = url.lastPathComponent.lowercased().contains("invalid")
            do {
                let visual = try await MediaReader.read(url)
                guard !invalid else { print("FAIL: damaged fixture accepted"); success = false; continue }
                switch visual {
                case .still(_, let size) where !upscaleChecked && size.width <= 512 && size.height <= 512:
                    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("glyphwall-smoke-\(UUID().uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
                    defer { try? FileManager.default.removeItem(at: temp) }
                    let out = temp.appendingPathComponent("upscaled.png")
                    let rendered = try await MediaReader.upscale(url, to: out, factor: 2, sharpen: true)
                    guard case .still(_, let imported) = try await MediaReader.read(out),
                          imported == rendered, imported.width == size.width * 2, imported.height == size.height * 2 else {
                        print("FAIL: incorrect upscale dimensions"); success = false; continue
                    }
                    print("Lanczos PNG 2×: PASS (\(Int(size.width))×\(Int(size.height)) → \(Int(imported.width))×\(Int(imported.height)))")
                    upscaleChecked = true
                case .movie(let file, let size, _):
                    let extractor = AVAssetImageGenerator(asset: AVURLAsset(url: file))
                    extractor.appliesPreferredTrackTransform = true
                    let (frame, _) = try await extractor.image(at: .zero)
                    guard frame.width > 0, frame.height > 0, size.width > 0 else { throw MediaIssue.movie }
                    print("AVFoundation decoded first frame: \(frame.width)×\(frame.height)")
                case .animated(let frames, let clock, _):
                    guard frames.count > 1, clock.duration > 0,
                          clock.index(at: clock.duration) == 0 else { throw MediaIssue.invalid }
                    print("ImageIO animation: \(frames.count) frames, \(String(format: "%.3f", clock.duration)) s, wraps to frame 0")
                default: break
                }
                print("PASS \(url.lastPathComponent): \(visual.kind.rawValue), \(visual.detail)")
            } catch {
                if invalid { print("PASS refused damaged fixture: \(url.lastPathComponent)") }
                else { print("FAIL \(url.lastPathComponent): \(error.localizedDescription)"); success = false }
            }
        }
        if !files.isEmpty { print("Media fixtures: \(files.count)") }
        return success
    }
}
#endif
