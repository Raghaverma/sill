import SwiftUI
import UniformTypeIdentifiers

struct DockView: View {
    var model: DockModel
    var controller: DockController?
    private var prefs: DockPrefs { Prefs.shared.dock }
    private var pad: CGFloat { 8 }
    private var size: CGFloat { model.fitted.size }
    private var height: CGFloat { size + pad * 2 }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 0) {
                if prefs.onePiece {
                    HStack(alignment: .bottom, spacing: 10) {
                        apps
                        if !model.fitted.widgets.isEmpty { Divider().frame(height: size * 0.7).padding(.bottom, size * 0.15 + pad); widgets(glass: false) }
                    }
                    .frame(height: height, alignment: .bottom).glassEffect(.regular, in: .rect(cornerRadius: radius))
                } else {
                    HStack(alignment: .bottom, spacing: 8) {
                        apps.frame(height: height, alignment: .bottom).glassEffect(.regular, in: .rect(cornerRadius: radius))
                        widgets(glass: true)
                    }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.bar = $0 }
            .offset(y: model.hidden ? height + 24 : 0)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.34, dampingFraction: 0.9), value: model.hidden)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: model.apps)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: prefs)
        .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.86), value: model.pointer)
    }

    private var radius: CGFloat { height * 0.34 }

    private var apps: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(model.apps.filter(\.kept)) { AppIcon(app: $0, model: model) }
            let open = model.apps.filter { !$0.kept }
            if !open.isEmpty {
                separator
                ForEach(open) { AppIcon(app: $0, model: model) }
            }
            separator
            TrashIcon(model: model)
        }
        .padding(.horizontal, pad - 2)
    }

    private var separator: some View {
        Capsule().fill(.primary.opacity(0.18)).frame(width: 1.5, height: size * 0.6).padding(.horizontal, 5).padding(.bottom, pad + size * 0.2)
    }

    private func widgets(glass: Bool) -> some View {
        ForEach(model.fitted.widgets) { w in
            WidgetTile(widget: w, model: model, controller: controller, size: size, pad: pad, glass: glass, radius: radius)
        }
    }
}

private struct HoverEffect: ViewModifier {
    var id: String
    var model: DockModel
    func body(content: Content) -> some View {
        let p = Prefs.shared.dock, size = model.fitted.size
        let pull = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : model.pull(id, reach: size * (p.hover == .grow ? 2.6 : 1.7))
        let grow = p.hover == .grow ? 1 + 0.55 * pull : 1
        content
            .frame(width: size * grow, height: size * grow)
            .offset(y: p.hover == .rise ? -7 * pull : 0)
            .padding(.horizontal, 3).padding(.bottom, 8)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                model.frames[id] = $0
                if model.pointer == nil { model.resting[id] = $0 }
            }
    }
}

private struct Label: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize().padding(.horizontal, 11).padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule).allowsHitTesting(false)
    }
}

private struct AppIcon: View {
    var app: DockApp
    var model: DockModel
    @State private var target = false
    @State private var hop = false

    var body: some View {
        Button { model.open(app) } label: {
            Image(nsImage: model.icon(app.path)).resizable().interpolation(.high).brightness(target ? -0.2 : 0)
                .offset(y: hop ? -16 : 0)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if let badge = model.badges[app.path], Prefs.shared.dock.showBadges {
                Text(badge).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                    .background(.red, in: .capsule).offset(x: 3, y: -2).allowsHitTesting(false)
            }
        }
        .modifier(HoverEffect(id: app.id, model: model))
        .overlay(alignment: .bottom) { if app.running { Circle().fill(.primary.opacity(0.7)).frame(width: 4, height: 4).padding(.bottom, 2.5) } }
        .overlay(alignment: .top) { if model.isOver(app.id) { Label(text: app.name).offset(y: -40) } }
        .onDrop(of: [.fileURL], isTargeted: $target) { providers in
            Task { @MainActor in
                let urls = await providers.fileURLs()
                if !urls.isEmpty { _ = try? await NSWorkspace.shared.open(urls, withApplicationAt: URL(fileURLWithPath: app.path), configuration: .init()) }
            }
            return true
        }
        .contextMenu { menu }
        .accessibilityLabel(app.name).accessibilityValue(app.running ? "Open" : "")
        .onChange(of: model.launching.contains(app.path)) { _, on in
            withAnimation(on ? .easeOut(duration: 0.32).repeatForever(autoreverses: true) : .easeIn(duration: 0.2)) { hop = on }
        }
    }

    @ViewBuilder private var menu: some View {
        let keep = Prefs.shared.dock.apps ?? []
        if app.path != DockModel.finder {
            if app.kept {
                Button("Move Left") { move(-1) }.disabled(keep.first == app.path)
                Button("Move Right") { move(1) }.disabled(keep.last == app.path)
                Button("Remove from Dock") { Prefs.shared.dock.apps?.removeAll { $0 == app.path } }
            } else {
                Button("Keep in Dock") { Prefs.shared.dock.apps = keep + [app.path] }
            }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
        if app.running {
            Divider()
            Button("Hide") { model.process(app)?.hide() }
            if app.path != DockModel.finder { Button("Quit") { model.process(app)?.terminate() } }
        }
    }

    private func move(_ n: Int) {
        guard var list = Prefs.shared.dock.apps, let i = list.firstIndex(of: app.path), list.indices.contains(i + n) else { return }
        list.swapAt(i, i + n)
        Prefs.shared.dock.apps = list
    }
}

extension [NSItemProvider] {
    @MainActor func fileURLs() async -> [URL] {
        var out: [URL] = []
        for p in self {
            let url: URL? = await withCheckedContinuation { c in _ = p.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }
            if let url, url.isFileURL { out.append(url) }
        }
        return out
    }
}

private struct TrashIcon: View {
    var model: DockModel
    @State private var target = false
    var body: some View {
        Button { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")) } label: {
            Image(nsImage: NSImage(named: model.trashFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()).resizable().brightness(target ? -0.2 : 0)
        }
        .buttonStyle(.plain)
        .modifier(HoverEffect(id: "trash", model: model))
        .overlay(alignment: .top) { if model.isOver("trash") { Label(text: "Trash").offset(y: -40) } }
        .onDrop(of: [.fileURL], isTargeted: $target) { providers in
            Task { @MainActor in
                let urls = await providers.fileURLs()
                // The Trash, never a delete: Put Back works as usual.
                if !urls.isEmpty { _ = try? await NSWorkspace.shared.recycle(urls); model.trashFull = true }
            }
            return true
        }
        .accessibilityLabel("Trash")
    }
}

struct WidgetTile: View {
    var widget: DockWidget
    var model: DockModel
    var controller: DockController?
    var size: CGFloat
    var pad: CGFloat
    var glass: Bool
    var radius: CGFloat
    @State private var held = false
    @State private var target = false

    var body: some View {
        let face = WidgetFace(widget: widget, size: size)
            .frame(height: size).padding(.horizontal, glass ? pad + 2 : 2).padding(.vertical, pad)
            .contentShape(.rect)
            .scaleEffect(held ? 0.94 : 1)
            .animation(.snappy(duration: 0.2), value: held)
        Group { if glass { face.glassEffect(.regular, in: .rect(cornerRadius: radius)) } else { face } }
            .brightness(target ? 0.1 : 0)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.frames["w-" + widget.id] = $0 }
            .overlay(alignment: .top) { if model.isOver("w-" + widget.id), CardPanel.shared.owner == nil { Label(text: widget.title).offset(y: -34) } }
            .onTapGesture { controller?.quick(widget) }
            .onLongPressGesture(minimumDuration: 0.3) { controller?.card(widget) } onPressingChanged: { held = $0 }
            .onDrop(of: widget == .shelf ? [.fileURL] : [], isTargeted: $target) { providers in
                Task { @MainActor in SharedStore.shared.addToShelf(await providers.fileURLs()) }
                return true
            }
            .contextMenu {
                Button("Open \(widget.title)") { controller?.card(widget) }
                Button("Remove from Dock") { Prefs.shared.dock.widgets.removeAll { $0 == widget } }
            }
            .accessibilityElement(children: .combine).accessibilityLabel(widget.title).accessibilityAddTraits(.isButton)
    }
}

/// What a widget shows in the Dock, before it opens.
struct WidgetFace: View {
    var widget: DockWidget
    var size: CGFloat
    private var music: NowPlaying { .shared }
    private var timers: TimerCenter { .shared }
    private var mac: SystemMonitor { .shared }
    private var store: SharedStore { .shared }

    var body: some View {
        switch widget {
        case .nowPlaying:
            if let t = music.track {
                HStack(spacing: 10) {
                    Artwork(size: size - 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(t.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(width: 96, alignment: .leading)
                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 15)).contentTransition(.symbolEffect(.replace)).frame(width: 18)
                }
            } else { symbol("music.note", dim: true) }
        case .timer:
            if let t = timers.next {
                ZStack {
                    Ring(value: t.length > 0 ? t.remaining(at: timers.now) / t.length : 0, width: 3.5)
                    Text(t.remaining(at: timers.now).clock).font(.system(size: size * 0.23, weight: .semibold)).monospacedDigit().opacity(t.isPaused ? 0.5 : 1)
                }
                .frame(width: size, height: size)
            } else { symbol("timer") }
        case .activity:
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text("CPU").foregroundStyle(.secondary); Text(Figure.percent(mac.cpu)).monospacedDigit().frame(width: 32, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .semibold))
                Sparkline(values: mac.cpuHistory).frame(height: size - 24)
            }
            .frame(width: 64)
        case .battery:
            if let b = mac.battery {
                Ring(value: Double(b.level) / 100, width: 3.5, color: b.level <= 20 && !b.pluggedIn ? .red : .sill)
                    .overlay {
                        VStack(spacing: -1) {
                            Text("\(b.level)").font(.system(size: size * 0.28, weight: .semibold)).monospacedDigit()
                            if b.pluggedIn { Image(systemName: "bolt.fill").font(.system(size: 8)).foregroundStyle(Color.sill) }
                        }
                    }
                    .frame(width: size, height: size)
            } else { symbol("powerplug") }
        case .clock:
            TimelineView(.everyMinute) { t in
                VStack(spacing: 0) {
                    Text(t.date, format: .dateTime.hour().minute()).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    Text(t.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .fixedSize().padding(.horizontal, 2)
            }
        case .upNext:
            if let e = Agenda.shared.events.first {
                HStack(spacing: 8) {
                    Capsule().fill(Color(nsColor: e.color)).frame(width: 3, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(e.allDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened)).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 120, alignment: .leading)
                }
                .fixedSize()
            } else { symbol("calendar") }
        case .downloads: Image(nsImage: NSWorkspace.shared.icon(forFile: Downloads.shared.folder.path)).resizable().frame(width: size, height: size)
        case .shelf: symbol(store.shelf.isEmpty ? "tray" : "tray.full").overlay(alignment: .topTrailing) { count(store.shelf.count) }
        case .note: symbol("note.text", dim: store.note.isEmpty)
        case .todos: symbol("checklist").overlay(alignment: .topTrailing) { count(store.openTodos) }
        case .ai:
            if let l = AIUsage.shared.tightest {
                Ring(value: l.used, width: 3.5, color: l.isNearlyUsedUp ? .red : .sill)
                    .overlay { VStack(spacing: 0) { Image(systemName: "sparkles").font(.system(size: size * 0.18)); Text("\(Int((l.used * 100).rounded()))").font(.system(size: size * 0.25, weight: .semibold)).monospacedDigit() } }
                    .frame(width: size, height: size)
            } else { symbol("sparkles", dim: true) }
        case .keepAwake: symbol(KeepAwake.shared.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", tint: KeepAwake.shared.isOn)
        }
    }

    private func symbol(_ name: String, dim: Bool = false, tint: Bool = false) -> some View {
        Image(systemName: name).font(.system(size: size * 0.44)).foregroundStyle(tint ? AnyShapeStyle(Color.sill) : AnyShapeStyle(.primary.opacity(dim ? 0.45 : 0.85)))
            .contentTransition(.symbolEffect(.replace)).frame(width: size, height: size)
    }

    @ViewBuilder private func count(_ n: Int) -> some View {
        if n > 0 {
            Text("\(n)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(.black).padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Color.sill, in: .capsule)
        }
    }
}
