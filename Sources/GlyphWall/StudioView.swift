#if os(macOS)
import AppKit
import GlyphWallCore
import SwiftUI
import UniformTypeIdentifiers

private let mint = Color(red: 0.52, green: 0.91, blue: 0.79)
private let paper = Color(red: 0.89, green: 0.94, blue: 0.94)

struct StudioView: View {
    @ObservedObject var model: StudioModel
    @State private var search = ""
    @State private var category: WallKind?
    @State private var upscale = false
    @State private var pendingRemoval: Wallpaper?

    var body: some View {
        VStack(spacing: 17) {
            masthead
            HStack(alignment: .top, spacing: 15) {
                gallery.frame(width: 223)
                stage.frame(maxWidth: .infinity, maxHeight: .infinity)
                controls.frame(width: 238)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 27)
        .padding(.bottom, 21)
        .frame(minWidth: 970, minHeight: 640)
        .background {
            ZStack {
                Color(red: 0.037, green: 0.052, blue: 0.074)
                RadialGradient(colors: [Color(red: 0.11, green: 0.22, blue: 0.22), .clear],
                               center: .topLeading, startRadius: 20, endRadius: 730)
                RadialGradient(colors: [Color(red: 0.15, green: 0.12, blue: 0.29).opacity(0.65), .clear],
                               center: .bottomTrailing, startRadius: 5, endRadius: 650)
            }.ignoresSafeArea()
        }
        .foregroundStyle(paper)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $upscale) { UpscaleView(initial: model.selection?.kind == .photo ? model.selection?.url : nil) }
        .alert("Файл не обработан", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("Закрыть", role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
        .confirmationDialog("Удалить из библиотеки?", isPresented: Binding(get: { pendingRemoval != nil },
                                                                          set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            Button("Удалить локальную копию", role: .destructive) {
                if let pendingRemoval { model.remove(pendingRemoval) }
                pendingRemoval = nil
            }
            Button("Отмена", role: .cancel) { pendingRemoval = nil }
        } message: { Text("Исходный файл не изменится.") }
    }

    private var masthead: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(mint.opacity(0.13))
                RoundedRectangle(cornerRadius: 11).strokeBorder(mint.opacity(0.25))
                Image(systemName: "rectangle.inset.filled.on.rectangle").font(.system(size: 18, weight: .medium))
                    .foregroundStyle(mint).accessibilityHidden(true)
            }.frame(width: 43, height: 43)
            VStack(alignment: .leading, spacing: 2) {
                Text("GlyphWall").font(.system(size: 25, weight: .semibold)).tracking(-0.9)
                Text("СТУДИЯ ЖИВЫХ ОБОЕВ").font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.7).foregroundStyle(.secondary)
            }
            Spacer()
            Label(model.previewOnly ? "Только предпросмотр" : "На этом Mac",
                  systemImage: model.previewOnly ? "eye" : "lock.shield")
                .font(.caption.weight(.medium))
                .foregroundStyle(mint).padding(.vertical, 7).padding(.horizontal, 10)
                .background(mint.opacity(0.11), in: Capsule())
            Button { upscale = true } label: { Label("Увеличить фото", systemImage: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(GlyphButton()).accessibilityIdentifier("glyph-upscale")
            Button { model.importFromPanel() } label: { Label("Импорт", systemImage: "plus") }
                .buttonStyle(GlyphButton(prominent: true)).disabled(model.isImporting)
                .keyboardShortcut("i", modifiers: .command).accessibilityIdentifier("glyph-import")
        }
    }

    private var gallery: some View {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = model.wallpaperList.filter { item in
            (category == nil || category == item.kind)
            && (q.isEmpty || item.title.localizedCaseInsensitiveContains(q) || item.subtitle.localizedCaseInsensitiveContains(q))
        }
        return GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Коллекция").font(.headline)
                    Spacer()
                    Text("\(items.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Найти обои", text: $search).textFieldStyle(.plain)
                        .accessibilityIdentifier("glyph-library-search")
                }.padding(9).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Picker("Формат", selection: $category) {
                    Text("Все форматы").tag(Optional<WallKind>.none)
                    ForEach(WallKind.allCases) { Text($0.title).tag(Optional($0)) }
                }.accessibilityIdentifier("glyph-library-filter")
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(items) { item in
                            libraryCell(item)
                        }
                    }
                    if items.isEmpty {
                        Text(q.isEmpty && category == nil ? "Пока нет обоев.\nДобавь свой файл через «Импорт»." : "Ничего не найдено.")
                            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                            .padding(.vertical, 20).multilineTextAlignment(.center)
                    }
                }
                Divider().overlay(.white.opacity(0.04))
                Label("\(model.bundledCount) встроенных сцен", systemImage: "square.grid.2x2")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxHeight: .infinity)
        }
    }

    private func libraryCell(_ item: Wallpaper) -> some View {
        let selected = item.id == model.selection?.id
        return Button {
            model.select(item)
        } label: {
            HStack(spacing: 9) {
                VStack(spacing: 2) {
                    Image(systemName: item.kind.symbol).font(.system(size: 14, weight: .medium))
                    if let scene = item.scene {
                        HStack(spacing: 2) {
                            ForEach(Array(scene.palette.dropFirst().enumerated()), id: \.offset) { _, shade in
                                Circle().fill(hex(shade)).frame(width: 3, height: 3)
                            }
                        }
                    }
                }.foregroundStyle(mint)
                    .frame(width: 38, height: 38)
                    .background(mint.opacity(selected ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(item.kind.title + (item.isBuiltIn ? " · сцена" : " · импорт"))
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if selected { Circle().fill(mint).frame(width: 5, height: 5).accessibilityHidden(true) }
            }
            .padding(6)
            .background((selected ? mint.opacity(0.10) : .clear), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? mint.opacity(0.24) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title), \(item.kind.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("glyph-asset-\(item.id)")
        .contextMenu {
            if !item.isBuiltIn { Button("Удалить из библиотеки", role: .destructive) { pendingRemoval = item } }
        }
    }

    private var stage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ПРЕДПРОСМОТР").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2.2)
                Spacer()
                Button {
                    model.togglePreview()
                } label: {
                    Label(model.previewPaused ? "Запустить предпросмотр" : "Пауза предпросмотра",
                          systemImage: model.previewPaused ? "play.fill" : "pause.fill").labelStyle(.iconOnly)
                }.buttonStyle(GlyphButton()).disabled(!model.hasPreview)
                    .accessibilityIdentifier("glyph-preview-pause")
            }.foregroundStyle(.secondary)
            ZStack {
                LiveSurface(state: model.preview).id(model.selection?.id)
                if !model.hasPreview {
                    VStack(spacing: 11) {
                        if model.previewBusy { ProgressView().controlSize(.small) }
                        else { Image(systemName: "sparkles.tv").font(.system(size: 33)).foregroundStyle(mint.opacity(0.8)) }
                        Text(model.previewBusy ? "Загружаю…" : "Выбери обои").font(.headline)
                        if !model.previewBusy { Text("Встроенная сцена или файл с Mac").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.13)))
            .accessibilityIdentifier("glyph-preview")
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.selection?.title ?? "Рабочий стол").font(.system(size: 20, weight: .semibold)).lineLimit(1)
                    Text(model.selection?.subtitle ?? "Начни с какой-нибудь сцены из коллекции.")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                if let item = model.selection {
                    Label(item.kind.title, systemImage: item.kind.symbol).font(.caption.weight(.medium))
                        .foregroundStyle(mint)
                }
            }.frame(minHeight: 46)
            if let status = model.banner {
                Text(status).font(.caption).foregroundStyle(mint).lineLimit(2)
                    .accessibilityIdentifier("glyph-status")
            }
        }.padding(15)
            .background(.black.opacity(0.31), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.10)))
    }

    private var controls: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("На рабочем столе").font(.headline)
                    Spacer()
                    Image(systemName: "display").foregroundStyle(mint)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if model.displays.isEmpty { Text("Нет доступного дисплея").font(.caption).foregroundStyle(.secondary) }
                        else {
                            Picker("Дисплей", selection: Binding(get: { model.displayID }, set: model.selectDisplay)) {
                                ForEach(model.displays) { value in Text(value.name).tag(value.id) }
                            }.accessibilityIdentifier("glyph-display")
                            if let display = model.selectedDisplay {
                                Text("\(display.pixels) px · отдельный профиль").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Divider()
                        Picker("Масштаб", selection: styleBinding(\.layout)) {
                            ForEach(LayoutMode.allCases) { Text($0.title).tag($0) }
                        }.accessibilityIdentifier("glyph-layout")
                        slider("Яркость", key: \.brightness, range: 0.2...1, step: 0.05, label: "\(Int((model.displayedStyle.effectiveBrightness * 100).rounded()))%")
                        slider("Скорость", key: \.speed, range: 0.25...2, step: 0.05,
                               label: String(format: "%.2f×", model.displayedStyle.effectiveSpeed))
                        slider("Лимит FPS", key: \.frameLimit, range: 5...60, step: 1, label: "\(Int(model.displayedStyle.effectiveFPS))")
                            .disabled(model.selection?.kind == .photo || model.selection?.kind == .video)
                        Text("Лимит действует на ASCII и анимацию изображений. Видео идёт со своей частотой.")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Divider()
                        Toggle("Пауза в режиме экономии", isOn: Binding(get: { model.powerPause }, set: model.setPowerPause))
                            .toggleStyle(.switch).font(.caption)
                        if model.energyHolding {
                            Label("Экономия энергии: пауза", systemImage: "battery.25percent").font(.caption).foregroundStyle(mint)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                Button {
                    model.apply()
                } label: {
                    Label("Применить к экрану", systemImage: "display").frame(maxWidth: .infinity)
                }.buttonStyle(GlyphButton(prominent: true))
                    .disabled(!model.canApply).accessibilityIdentifier("glyph-apply")
                    .help(model.previewOnly ? "В безопасном режиме рабочий стол не меняется" : "Показать живые обои на выбранном дисплее")
                if model.activeOnSelected {
                    Button { model.stopSelected() } label: {
                        Label("Остановить на этом экране", systemImage: "stop").frame(maxWidth: .infinity)
                    }.buttonStyle(GlyphButton())
                }
                Text(model.desktopCount > 0 ? "Активных экранов: \(model.desktopCount)" : "Обои не меняются, пока ты не нажмёшь «Применить».")
                    .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.frame(maxHeight: .infinity)
        }
    }

    private func styleBinding<Value>(_ key: WritableKeyPath<DisplayStyle, Value>) -> Binding<Value> {
        Binding(get: { model.displayedStyle[keyPath: key] }, set: {
            var next = model.displayedStyle
            next[keyPath: key] = $0
            model.setStyle(next)
        })
    }

    private func slider(_ labelText: String, key: WritableKeyPath<DisplayStyle, Double>, range: ClosedRange<Double>,
                        step: Double, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(labelText).font(.system(size: 11, weight: .medium))
                Spacer()
                Text(label).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(mint)
            }
            Slider(value: styleBinding(key), in: range, step: step) { Text(labelText) }
                .labelsHidden().tint(mint).controlSize(.small).accessibilityLabel(labelText)
        }
    }

    private func hex(_ text: String) -> Color {
        let c = GlyphWallCore.Scene.rgb(text) ?? 0
        return Color(red: Double((c >> 16) & 255) / 255, green: Double((c >> 8) & 255) / 255, blue: Double(c & 255) / 255)
    }
}

private struct GlassPanel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(13)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.12)))
    }
}

private struct GlyphButton: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(prominent ? Color.black.opacity(0.86) : paper)
            .padding(.vertical, 8).padding(.horizontal, 11)
            .background(prominent ? mint : .white.opacity(0.085), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.12)))
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.40)
    }
}

private struct UpscaleView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var source: URL?
    @State private var factor = 2
    @State private var detail = true
    @State private var work: Task<Void, Never>?
    @State private var result: String?
    @State private var outputURL: URL?

    init(initial: URL?) { _source = State(initialValue: initial) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Увеличить изображение", systemImage: "arrow.up.left.and.arrow.down.right")
                .font(.title2.weight(.semibold))
            Text("Локальная интерполяция Lanczos сохраняет пропорции. Никакого облака или дорисовки деталей ИИ.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Text(source?.lastPathComponent ?? "Файл не выбран").lineLimit(1)
                Spacer()
                Button("Выбрать фото…", action: choose).buttonStyle(GlyphButton()).disabled(work != nil)
            }
            Divider()
            Picker("Увеличение", selection: $factor) {
                Text("2×").tag(2); Text("4×").tag(4)
            }.pickerStyle(.segmented).disabled(work != nil)
            Toggle("Слегка повысить резкость", isOn: $detail).disabled(work != nil)
            Text("Экспорт PNG. До 8192 пикселей по стороне и до 32 МП.")
                .font(.caption).foregroundStyle(.secondary)
            if let result { Text(result).font(.caption).foregroundStyle(mint).accessibilityIdentifier("glyph-upscale-result") }
            HStack {
                Button("Закрыть") { work?.cancel(); dismiss() }.buttonStyle(GlyphButton())
                Spacer()
                if work != nil { ProgressView().controlSize(.small) }
                if let outputURL { Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([outputURL]) }.buttonStyle(GlyphButton()) }
                Button("Сохранить PNG…", action: export).buttonStyle(GlyphButton(prominent: true))
                    .disabled(source == nil || work != nil)
            }
        }
        .padding(25).frame(width: 505).background(.regularMaterial)
        .onDisappear { work?.cancel() }
        .accessibilityIdentifier("glyph-upscale-sheet")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]; panel.canChooseDirectories = false
        if panel.runModal() == .OK { source = panel.url; result = nil; outputURL = nil }
    }

    private func export() {
        guard let source else { return }
        let dialog = NSSavePanel(); dialog.allowedContentTypes = [.png]
        dialog.nameFieldStringValue = "\(source.deletingPathExtension().lastPathComponent)-\(factor)x.png"
        guard dialog.runModal() == .OK, let target = dialog.url else { return }
        guard source.resolvingSymlinksInPath() != target.resolvingSymlinksInPath() else {
            result = "Выбери новое имя: исходный файл не перезаписывается."
            return
        }
        let multiplier = factor, sharpen = detail
        result = nil; outputURL = nil
        work = Task {
            defer { work = nil }
            let accessing = source.startAccessingSecurityScopedResource()
            defer { if accessing { source.stopAccessingSecurityScopedResource() } }
            do {
                let size = try await MediaReader.upscale(source, to: target, factor: multiplier, sharpen: sharpen)
                guard !Task.isCancelled else { return }
                outputURL = target
                result = "Сохранено: \(Int(size.width))×\(Int(size.height)) px."
            } catch {
                if !Task.isCancelled { result = error.localizedDescription }
            }
        }
    }
}
#endif
