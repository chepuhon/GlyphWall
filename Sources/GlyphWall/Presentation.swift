#if os(macOS)
import AppKit
import AVFoundation
import Combine
import GlyphWallCore
import SwiftUI

@MainActor final class SurfaceState: ObservableObject {
    @Published var visual: Visual?
    @Published var style = DisplayStyle()
    @Published var paused = false
}

struct LiveSurface: View {
    @ObservedObject var state: SurfaceState
    var body: some View {
        ZStack {
            Color.black
            if let visual = state.visual {
                switch visual {
                case .scene(let scene):
                    ASCIISurface(scene: scene, style: state.style, paused: state.paused).id(scene.id)
                case .still(let raster, _):
                    RasterSurface(image: raster, mode: state.style.layout)
                case .animated(let frames, let clock, _):
                    AnimatedRaster(frames: frames, clock: clock, style: state.style, paused: state.paused)
                case .movie(let url, _, _):
                    VideoLayerView(url: url, layout: state.style.layout, speed: state.style.effectiveSpeed, paused: state.paused)
                }
                Color.black.opacity(1 - state.style.effectiveBrightness).allowsHitTesting(false)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct RasterSurface: View {
    let image: CGImage
    let mode: LayoutMode
    var body: some View {
        GeometryReader { area in
            let size = CGSize(width: image.width, height: image.height)
            let rect = PixelGeometry.drawRect(image: size, in: area.size, mode: mode)
            Image(decorative: image, scale: 1, orientation: .up)
                .resizable().interpolation(.high)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        }
    }
}

private struct MotionClock {
    var position = 0.0
    var base = Date()
    var speed = 1.0
    var paused = false
    func time(_ now: Date) -> Double { position + (paused ? 0 : max(0, now.timeIntervalSince(base)) * speed) }
    mutating func set(paused: Bool, speed: Double) {
        let now = Date()
        position = time(now); base = now
        self.paused = paused; self.speed = speed
    }
}

private struct AnimatedRaster: View {
    let frames: [CGImage]
    let clock: FrameClock
    let style: DisplayStyle
    let paused: Bool
    @State private var motion = MotionClock()
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / style.effectiveFPS, paused: paused)) { tick in
            let index = clock.index(at: motion.time(tick.date))
            if frames.indices.contains(index) { RasterSurface(image: frames[index], mode: style.layout) }
        }
        .onChange(of: paused, initial: true) { _, value in motion.set(paused: value, speed: style.effectiveSpeed) }
        .onChange(of: style.effectiveSpeed) { _, value in motion.set(paused: paused, speed: value) }
    }
}

private struct ASCIISurface: View {
    let scene: GlyphWallCore.Scene
    let style: DisplayStyle
    let paused: Bool
    @State private var motion = MotionClock()

    var body: some View {
        let frameRate = min(style.effectiveFPS, max(1, Double(scene.fps) * style.effectiveSpeed))
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: paused)) { tick in
            let index = scene.frameIndex(elapsed: motion.time(tick.date))
            Canvas(rendersAsynchronously: true) { context, size in
                let rows = scene.frames[index].split(separator: "\n", omittingEmptySubsequences: false)
                let palette = scene.palette.map { Self.color($0) }
                let baseSize = CGSize(width: Double(scene.cols) * 0.604 * 10, height: Double(scene.rows) * 11.6)
                let bounds = PixelGeometry.drawRect(image: baseSize, in: size, mode: style.layout)
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette[0]))
                guard bounds.width > 0, bounds.height > 0 else { return }
                var draw = context
                draw.translateBy(x: bounds.minX, y: bounds.minY)
                draw.scaleBy(x: bounds.width / baseSize.width, y: bounds.height / baseSize.height)
                // One text run per row instead of thousands of individual glyph views.
                for (line, row) in rows.enumerated() {
                    let row = Self.styled(row, palette: palette)
                    draw.draw(Text(row).font(.system(size: 10, weight: .regular, design: .monospaced)),
                              at: CGPoint(x: 0, y: Double(line) * 11.6), anchor: .topLeading)
                }
            }
        }
        .onChange(of: paused, initial: true) { _, value in motion.set(paused: value, speed: style.effectiveSpeed) }
        .onChange(of: style.effectiveSpeed) { _, value in motion.set(paused: paused, speed: value) }
    }

    private static func color(_ hex: String) -> Color {
        let color = GlyphWallCore.Scene.rgb(hex) ?? 0
        return Color(.sRGB, red: Double((color >> 16) & 255) / 255,
                     green: Double((color >> 8) & 255) / 255, blue: Double(color & 255) / 255, opacity: 1)
    }

    private static func styled(_ row: Substring, palette: [Color]) -> AttributedString {
        var result = AttributedString(), buffer = "", current = -1
        func flush() {
            if !buffer.isEmpty, current >= 0 {
                var chunk = AttributedString(buffer)
                chunk.foregroundColor = palette[current]
                result.append(chunk)
                buffer = ""
            }
        }
        for glyph in row {
            let shade = glyph == " " ? 0 : ".,':;".contains(glyph) ? 1 : "#@%&$MW".contains(glyph) ? 3 : 2
            if shade != current { flush(); current = shade }
            buffer.append(glyph)
        }
        flush()
        return result
    }
}

private struct VideoLayerView: NSViewRepresentable {
    let url: URL
    let layout: LayoutMode
    let speed: Double
    let paused: Bool

    final class PlayerView: NSView {
        let playerLayer = AVPlayerLayer()
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var current: URL?
        var appliedSpeed = 0.0
        var appliedPause = true
        override init(frame: CGRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = playerLayer
            playerLayer.backgroundColor = NSColor.black.cgColor
        }
        required init?(coder: NSCoder) { nil }
        func update(url: URL, layout: LayoutMode, speed: Double, paused: Bool) {
            if current != url {
                stop()
                current = url
                let fresh = AVQueuePlayer()
                fresh.isMuted = true
                looper = AVPlayerLooper(player: fresh, templateItem: AVPlayerItem(url: url))
                player = fresh
                playerLayer.player = fresh
                appliedPause = true; appliedSpeed = 0
            }
            playerLayer.videoGravity = layout == .fill ? .resizeAspectFill : layout == .fit ? .resizeAspect : .resize
            if appliedPause != paused || appliedSpeed != speed {
                if paused { player?.pause() } else { player?.playImmediately(atRate: Float(speed)) }
                appliedPause = paused; appliedSpeed = speed
            }
        }
        func stop() {
            player?.pause()
            looper?.disableLooping()
            player?.removeAllItems()
            playerLayer.player = nil
            looper = nil; player = nil; current = nil
        }
    }

    func makeNSView(context: Context) -> PlayerView { PlayerView(frame: .zero) }
    func updateNSView(_ view: PlayerView, context: Context) { view.update(url: url, layout: layout, speed: speed, paused: paused) }
    static func dismantleNSView(_ view: PlayerView, coordinator: ()) { view.stop() }
}

struct ScreenInfo: Identifiable {
    let id: String
    let nsScreen: NSScreen
    var name: String { nsScreen.localizedName }
    var pixels: String {
        let scale = nsScreen.backingScaleFactor
        let size = nsScreen.frame.size
        return "\(Int(size.width * scale))×\(Int(size.height * scale))"
    }
    static func current() -> [ScreenInfo] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return ScreenInfo(id: number.stringValue, nsScreen: screen)
        }
    }
}

@MainActor final class WallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    static func hidden(on screen: NSScreen) -> WallpaperWindow {
        let window = WallpaperWindow(contentRect: screen.frame, styleMask: [.borderless],
                                     backing: .buffered, defer: false, screen: screen)
        let desktop = Int(CGWindowLevelForKey(.desktopWindow))
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        window.level = NSWindow.Level(rawValue: min(desktop + 1, icons - 1))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.backgroundColor = .black
        window.setFrame(screen.frame, display: false)
        return window
    }
}

@MainActor final class DesktopSessions {
    struct Active {
        let assetID: String
        let window: WallpaperWindow
        let content: SurfaceState
    }
    private(set) var sessions: [String: Active] = [:]
    let previewOnly: Bool
    init(previewOnly: Bool) { self.previewOnly = previewOnly }

    func show(_ visual: Visual, assetID: String, on display: ScreenInfo, style: DisplayStyle, paused: Bool) {
        guard !previewOnly else { return }
        if let existing = sessions[display.id] {
            existing.content.style = style
            existing.content.paused = paused
            existing.window.setFrame(display.nsScreen.frame, display: true)
            if existing.assetID == assetID { return }
            close(display.id)
        }
        let window = WallpaperWindow.hidden(on: display.nsScreen)
        let content = SurfaceState()
        content.visual = visual; content.style = style; content.paused = paused
        window.contentView = NSHostingView(rootView: LiveSurface(state: content))
        sessions[display.id] = Active(assetID: assetID, window: window, content: content)
        window.orderBack(nil)
    }

    func update(style: DisplayStyle, for id: String) { sessions[id]?.content.style = style }
    func pause(_ value: Bool) { for session in sessions.values { session.content.paused = value } }

    func reconcile(_ screens: [ScreenInfo]) {
        let connected = Dictionary(uniqueKeysWithValues: screens.map { ($0.id, $0) })
        for id in Array(sessions.keys) {
            if let screen = connected[id] { sessions[id]?.window.setFrame(screen.nsScreen.frame, display: true) }
            else { close(id) }
        }
    }

    func close(_ id: String) {
        if let active = sessions.removeValue(forKey: id) { active.window.orderOut(nil); active.window.close() }
    }
    func stopAll() { for id in Array(sessions.keys) { close(id) } }
}
#endif
