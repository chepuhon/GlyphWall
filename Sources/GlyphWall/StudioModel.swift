#if os(macOS)
import AppKit
import Combine
import GlyphWallCore
import SwiftUI
import UniformTypeIdentifiers

private struct StudioDocument: Codable {
    var version = 1
    var library: [SavedAsset] = []
    var displays: [String: DisplaySettings] = [:]
    var lastSelection: String?
    var lowPowerPause = true
}

@MainActor final class StudioModel: ObservableObject {
    static let openTypeInfo = "PNG, JPEG, HEIC, TIFF, BMP, WebP · GIF/APNG · MOV, MP4, M4V · .glyphwall/.json"
    @Published private(set) var wallpaperList: [Wallpaper] = []
    @Published private(set) var selection: Wallpaper?
    @Published private(set) var displays: [ScreenInfo] = []
    @Published private(set) var displayID = ""
    @Published private(set) var displayedStyle = DisplayStyle()
    @Published private(set) var previewBusy = false
    @Published private(set) var isImporting = false
    @Published private(set) var hasPreview = false
    @Published private(set) var desktopCount = 0
    @Published private(set) var desktopPaused = false
    @Published private(set) var previewPaused = false
    @Published private(set) var powerPause = true
    @Published private(set) var energyHolding = false
    @Published var banner: String?
    @Published var error: String?
    let previewOnly: Bool
    let preview = SurfaceState()
    let bundledCount: Int

    private let desktop: DesktopSessions
    private let root: URL
    private let builtIns: [Wallpaper]
    private var data = StudioDocument()
    private var readyID: String?
    private var allowSave = true
    private var sleeping = false
    private var selectionJob: Task<Void, Never>?
    private var saveJob: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []
    private var volatileLibrary: [Wallpaper] = []

    init(previewOnly: Bool) {
        self.previewOnly = previewOnly
        self.desktop = DesktopSessions(previewOnly: previewOnly)
        self.root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GlyphWall", isDirectory: true)
        let catalog = SceneBundle.load()
        bundledCount = catalog.scenes.count
        builtIns = catalog.scenes.map { scene in
            Wallpaper(id: "builtin:\(scene.id)", title: scene.title, subtitle: scene.subtitle, kind: .ascii,
                      scene: scene, url: nil, isBuiltIn: true)
        }
        if !previewOnly, FileManager.default.fileExists(atPath: documentURL.path) {
            do {
                let restored = try JSONDecoder().decode(StudioDocument.self, from: Data(contentsOf: documentURL))
                guard restored.version == 1 else { throw CocoaError(.fileReadUnsupportedScheme) }
                data = restored
            } catch {
                allowSave = false
                banner = "Не удалось открыть библиотеку. Исходный catalog.json сохранён, доступен предпросмотр."
            }
        }
        if !catalog.problems.isEmpty { banner = "Некоторые встроенные сцены пропущены: \(catalog.problems.count)." }
        powerPause = data.lowPowerPause
        reloadDisplays()
        reloadLibrary()
        if let favorite = wallpaperList.first(where: { $0.id == data.lastSelection }) ?? wallpaperList.first { select(favorite) }
        monitor()
    }

    private var documentURL: URL { root.appendingPathComponent("catalog.json") }
    private var mediaFolder: URL { root.appendingPathComponent("Media", isDirectory: true) }

    private func reloadLibrary() {
        let local = data.library.compactMap { record -> Wallpaper? in
            guard WallKind.allowedExtensions.contains(record.ext) else { return nil }
            let url = mediaFolder.appendingPathComponent(record.fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return Wallpaper(id: record.wallID, title: record.name, subtitle: record.detail, kind: record.kind,
                             scene: nil, url: url, isBuiltIn: false)
        }
        wallpaperList = builtIns + local + volatileLibrary
    }

    private func createStorage() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func writeData(_ snapshot: StudioDocument) throws {
        guard !previewOnly else { return }
        guard allowSave else { throw CocoaError(.fileWriteNoPermission) }
        try createStorage()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(snapshot).write(to: documentURL, options: .atomic)
    }

    private func persistSoon() {
        guard !previewOnly, allowSave else { return }
        saveJob?.cancel()
        saveJob = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(260))
                guard let self else { return }
                self.persistNow()
            } catch {}
        }
    }

    func persistNow() {
        guard !previewOnly, allowSave else { return }
        do { try writeData(data) }
        catch { banner = "Не удалось сохранить настройки: \(error.localizedDescription)" }
    }

    private func monitor() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.reloadDisplays() }.store(in: &observers)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sleeping = true; self?.updatePause() }.store(in: &observers)
        workspace.publisher(for: NSWorkspace.screensDidWakeNotification).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sleeping = false; self?.reloadDisplays(); self?.updatePause() }.store(in: &observers)
        Timer.publish(every: 5, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.updatePause() }.store(in: &observers)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.persistNow(); self?.desktop.stopAll() }.store(in: &observers)
        updatePause()
    }

    private func reloadDisplays() {
        displays = ScreenInfo.current()
        if !displays.contains(where: { $0.id == displayID }) { displayID = displays.first?.id ?? "" }
        desktop.reconcile(displays)
        desktopCount = desktop.sessions.count
        displayedStyle = data.displays[displayID]?.style ?? .init()
        preview.style = displayedStyle
    }

    func selectDisplay(_ id: String) {
        displayID = id
        displayedStyle = data.displays[id]?.style ?? .init()
        preview.style = displayedStyle
        if let previous = data.displays[id]?.assetID, let asset = wallpaperList.first(where: { $0.id == previous }) { select(asset) }
    }

    func setStyle(_ style: DisplayStyle) {
        displayedStyle = style
        preview.style = style
        if !displayID.isEmpty {
            var profile = data.displays[displayID] ?? .init()
            profile.style = style
            data.displays[displayID] = profile
            desktop.update(style: style, for: displayID)
        }
        persistSoon()
    }

    func select(_ item: Wallpaper) {
        selectionJob?.cancel()
        selection = item; readyID = nil; hasPreview = false
        preview.visual = nil; banner = nil; previewBusy = true
        data.lastSelection = item.id
        persistSoon()
        selectionJob = Task { [weak self] in
            do {
                let asset = try await MediaReader.prepare(item)
                try Task.checkCancellation()
                guard let self, self.selection?.id == item.id else { return }
                self.preview.visual = asset
                self.readyID = item.id; self.hasPreview = true; self.previewBusy = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.previewBusy = false
                self.banner = error.localizedDescription
            }
        }
    }

    func importFromPanel() {
        guard !isImporting else { return }
        let panel = NSOpenPanel()
        panel.title = "Добавить обои"; panel.message = Self.openTypeInfo
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { importFiles(panel.urls) }
    }

    func importFiles(_ input: [URL]) {
        guard !isImporting, !input.isEmpty else { return }
        isImporting = true
        let paths = Array(input.prefix(20))
        Task { [weak self] in
            guard let self else { return }
            defer { self.isImporting = false }
            var successful = 0, details: [String] = []
            for url in paths {
                do { try await self.importOne(url); successful += 1 }
                catch { details.append("\(url.lastPathComponent): \(error.localizedDescription)") }
            }
            if successful > 0 { self.banner = self.previewOnly ? "Открыто для предпросмотра: \(successful)." : "Добавлено в библиотеку: \(successful)." }
            // Report the refused files even when the remaining imports succeeded.
            if !details.isEmpty { self.error = details.joined(separator: "\n") }
        }
    }

    private func importOne(_ input: URL) async throws {
        let accessing = input.startAccessingSecurityScopedResource()
        defer { if accessing { input.stopAccessingSecurityScopedResource() } }
        let url = input.resolvingSymlinksInPath()
        let visual = try await MediaReader.read(url)
        let id = UUID()
        let record = SavedAsset(id: id, name: String(url.deletingPathExtension().lastPathComponent.prefix(120)),
                                ext: url.pathExtension.lowercased(), kind: visual.kind, detail: visual.detail)
        let ownURL: URL
        if previewOnly {
            ownURL = url
        } else {
            guard allowSave else { throw CocoaError(.fileWriteNoPermission) }
            try createStorage()
            let target = mediaFolder.appendingPathComponent(record.fileName)
            let copying = Task.detached(priority: .userInitiated) { try FileManager.default.copyItem(at: url, to: target) }
            try await copying.value
            var proposed = data
            proposed.library.append(record)
            proposed.lastSelection = record.wallID
            do { try writeData(proposed); data = proposed }
            catch { try? FileManager.default.removeItem(at: target); throw error }
            ownURL = target
        }
        let bakedScene: GlyphWallCore.Scene?
        if case .scene(let scene) = visual { bakedScene = scene } else { bakedScene = nil }
        let item = Wallpaper(id: record.wallID, title: bakedScene?.title ?? record.name, subtitle: bakedScene?.subtitle ?? record.detail,
                             kind: record.kind, scene: bakedScene, url: ownURL, isBuiltIn: false)
        if previewOnly { volatileLibrary.append(item) }
        reloadLibrary()
        selectionJob?.cancel()
        selection = wallpaperList.first(where: { $0.id == item.id }) ?? item
        let prepared: Visual
        if case .movie(_, let size, let seconds) = visual { prepared = .movie(ownURL, size, seconds) }
        else { prepared = visual }
        preview.visual = prepared; hasPreview = true; previewBusy = false; readyID = item.id
    }

    var canApply: Bool { !previewOnly && hasPreview && !displays.isEmpty && selection?.id == readyID }
    var selectedDisplay: ScreenInfo? { displays.first { $0.id == displayID } }
    var activeOnSelected: Bool { desktop.sessions[displayID] != nil }

    func apply() {
        guard canApply, let item = selection, let display = selectedDisplay, let visual = preview.visual else { return }
        var profile = data.displays[display.id] ?? .init()
        profile.assetID = item.id; profile.style = displayedStyle
        data.displays[display.id] = profile
        desktop.show(visual, assetID: item.id, on: display, style: profile.style, paused: desktopPaused || energyHolding)
        desktopCount = desktop.sessions.count
        banner = "Обои включены на «\(display.name)»."
        persistNow()
    }

    func stopSelected() {
        desktop.close(displayID); desktopCount = desktop.sessions.count
        banner = "Обычные обои снова видны."
    }

    func stopAll() {
        desktop.stopAll(); desktopCount = 0
        banner = "Все живые обои остановлены."
    }

    func togglePreview() { previewPaused.toggle(); updatePause() }
    func toggleDesktopPause() { desktopPaused.toggle(); updatePause() }
    func setPowerPause(_ value: Bool) { powerPause = value; data.lowPowerPause = value; updatePause(); persistSoon() }

    private func updatePause() {
        let newValue = sleeping || (powerPause && ProcessInfo.processInfo.isLowPowerModeEnabled)
        if newValue != energyHolding { energyHolding = newValue }
        let freezePreview = previewPaused || newValue
        if preview.paused != freezePreview { preview.paused = freezePreview }
        desktop.pause(desktopPaused || newValue)
    }

    func remove(_ item: Wallpaper) {
        guard !item.isBuiltIn, !desktop.sessions.values.contains(where: { $0.assetID == item.id }) else {
            error = "Сначала останови эти обои на рабочем столе."
            return
        }
        if previewOnly {
            volatileLibrary.removeAll { $0.id == item.id }
        } else if let record = data.library.first(where: { $0.wallID == item.id }) {
            var updated = data
            updated.library.removeAll { $0.id == record.id }
            for key in Array(updated.displays.keys) where updated.displays[key]?.assetID == item.id {
                updated.displays[key]?.assetID = nil
            }
            if updated.lastSelection == item.id { updated.lastSelection = nil }
            do { try writeData(updated); data = updated }
            catch { self.error = error.localizedDescription; return }
            let url = mediaFolder.appendingPathComponent(record.fileName)
            do { try FileManager.default.removeItem(at: url) }
            catch { self.error = "Обои убраны из библиотеки, но не удалось удалить локальную копию: \(error.localizedDescription)" }
        }
        reloadLibrary()
        if selection?.id == item.id {
            if let first = wallpaperList.first { select(first) }
            else {
                selectionJob?.cancel(); selection = nil; readyID = nil
                preview.visual = nil; hasPreview = false; previewBusy = false
            }
        }
    }
}
#endif
