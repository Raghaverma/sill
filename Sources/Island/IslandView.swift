import SwiftUI

struct IslandView: View {
    var model: IslandModel

    var body: some View {
        let size = model.size
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if model.isOpen { OpenIsland(model: model).transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top))) }
                else { ClosedIsland(model: model).transition(.opacity) }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .background { shape }
            .clipShape(clip)
            Spacer(minLength: 0)
        }
        .padding(.top, model.place.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: model.isOpen)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: model.wing)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: model.tab)
        .animation(.snappy(duration: 0.2), value: model.live)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var shape: some View {
        if model.place.hasNotch {
            NotchShape(flare: model.isOpen ? 12 : 5, radius: model.isOpen ? 28 : 10).fill(.black)
        } else {
            RoundedRectangle(cornerRadius: model.isOpen ? 28 : model.size.height / 2, style: .continuous).fill(.black)
        }
    }

    private var clip: AnyShape {
        model.place.hasNotch ? AnyShape(NotchShape(flare: model.isOpen ? 12 : 5, radius: model.isOpen ? 28 : 10))
            : AnyShape(RoundedRectangle(cornerRadius: model.isOpen ? 28 : model.size.height / 2, style: .continuous))
    }
}

/// Two wings with the notch between them. Nothing is ever drawn under the camera.
private struct ClosedIsland: View {
    var model: IslandModel
    private var music: NowPlaying { .shared }
    private var timers: TimerCenter { .shared }

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: model.wing)
            Color.clear.frame(width: model.place.notch.width)
            right.frame(width: model.wing)
        }
        .frame(height: model.place.notch.height)
        .foregroundStyle(.white)
        .contentShape(.rect)
    }

    @ViewBuilder private var left: some View {
        switch model.live {
        case .none: EmptyView()
        case .sign(let s): Image(systemName: s.symbol).font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace))
        case .timer:
            if music.isPlaying, Prefs.shared.island.showMusic { Artwork(size: model.place.notch.height - 10) }
            else if let t = timers.next { Ring(value: t.length > 0 ? t.remaining(at: timers.now) / t.length : 0, width: 2.5).frame(width: 18, height: 18) }
        case .music: Artwork(size: model.place.notch.height - 10)
        }
    }

    @ViewBuilder private var right: some View {
        switch model.live {
        case .none: EmptyView()
        case .sign(let s):
            if let level = s.level {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white).frame(width: max(4, 50 * level))
                }
                .frame(width: 50, height: 5).animation(.snappy(duration: 0.15), value: level)
            } else {
                Text(s.text).font(.system(size: 11, weight: .medium)).lineLimit(1).padding(.horizontal, 8)
            }
        case .timer:
            if let t = timers.next {
                Text(t.remaining(at: timers.now).clock).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(t.isPaused ? AnyShapeStyle(.white.opacity(0.5)) : AnyShapeStyle(Color.sill))
            }
        case .music: PlayingBars(playing: music.isPlaying, color: music.tint).frame(width: 18, height: 12)
        }
    }
}

private struct OpenIsland: View {
    @Bindable var model: IslandModel
    private var battery: BatteryState? { SystemMonitor.shared.battery }

    var body: some View {
        VStack(spacing: 0) {
            let tabs = Prefs.shared.island.tabs
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    Button { model.tab = tab; model.onSelect?(tab) } label: {
                        Image(systemName: tab.symbol).font(.system(size: 12, weight: .semibold)).frame(width: model.place.tabWidth(tabs.count), height: 24)
                            .foregroundStyle(model.tab == tab ? Color.sill : .white.opacity(0.55)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(tab.title).accessibilityLabel(tab.title)
                }
                Spacer(minLength: 0)
                if let b = battery {
                    Text("\(b.level)%").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                    Image(systemName: b.pluggedIn ? "bolt.fill" : "battery.75percent").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).padding(.leading, 3)
                }
                Button("Keep Awake", systemImage: KeepAwake.shared.isOn ? "cup.and.saucer.fill" : "cup.and.saucer") { KeepAwake.shared.toggle() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12)).frame(width: 26, height: 24)
                    .foregroundStyle(KeepAwake.shared.isOn ? Color.sill : .white.opacity(0.55)).help(KeepAwake.shared.isOn ? "Let your Mac sleep" : "Keep your Mac awake")
            }
            .padding(.horizontal, 14).frame(height: model.place.hasNotch ? model.place.notch.height : 32)

            content.padding(.horizontal, model.tab == .terminal ? 14 : 20).padding(.top, model.tab == .terminal ? 4 : 10).padding(.bottom, model.tab == .terminal ? 0 : 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(.white)
        .overlay {
            if model.dropping {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 26))
                    Text("Drop to keep on the shelf").font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.92)).foregroundStyle(Color.sill).allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.tab {
        case .home: HomeTab()
        case .timers:
            VStack(alignment: .leading, spacing: 14) {
                Presets(minutes: [1, 5, 10, 15, 25, 45, 60])
                if TimerCenter.shared.timers.isEmpty { Text("Pick a length and it counts down beside the notch.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)) }
                else { ScrollView { TimerList() } }
            }
        case .upNext: AgendaList()
        case .shelf:
            if SharedStore.shared.shelf.isEmpty {
                Empty(symbol: "tray.and.arrow.down", title: "The shelf is empty", detail: "Drag files onto the island. They stay where they are on your Mac.").frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 2) {
                        ForEach(SharedStore.shared.shelf, id: \.self) { url in FileTile(url: url) { SharedStore.shared.shelf.removeAll { $0 == url } } }
                    }
                }
                .scrollIndicators(.never)
            }
        case .clipboard: ClipTab()
        case .notes: NoteCard(size: CGSize(width: 600, height: 160))
        case .terminal: TerminalTab()
        case .ai: AIUsageView(isWide: true)
        case .stats: StatsTab()
        }
    }
}

private struct TerminalTab: View {
    private var terminal: IslandTerminal { .shared }
    var body: some View {
        ZStack {
            if let view = terminal.view { ShellBox(view: view).id(ObjectIdentifier(view)) }
            if terminal.hasEnded {
                VStack(spacing: 10) {
                    Text("The shell has ended").font(.system(size: 14, weight: .semibold))
                    Button("Start a New One") { terminal.start(); terminal.takeKeyboard() }.controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.75))
            }
        }
        .frame(width: IslandTerminal.size.width, height: IslandTerminal.size.height)
        .onAppear { if terminal.view == nil { terminal.start() } }
    }
}

/// Holds the one terminal view. It keeps its size while the island grows around it, so the shell isn't told about every step.
private struct ShellBox: NSViewRepresentable {
    var view: NSView
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ box: NSView, context: Context) {
        guard view.superview !== box else { return }
        view.frame = CGRect(origin: .zero, size: IslandTerminal.size)
        box.addSubview(view)
    }
}

private struct HomeTab: View {
    private var music: NowPlaying { .shared }
    var body: some View {
        if let t = music.track {
            HStack(alignment: .top, spacing: 18) {
                Button { music.openApp() } label: {
                    Artwork(size: 128).shadow(color: Color(nsColor: music.tint).opacity(0.45), radius: 22)
                }
                .buttonStyle(.plain).padding(.leading, 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(t.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    Spacer(minLength: 6)
                    Scrubber(tint: Color(nsColor: music.tint))
                    Transport(size: 17).frame(maxWidth: .infinity).padding(.top, 4)
                }
                .frame(height: 132)
            }
            .padding(.top, 8)
        } else {
            HStack(spacing: 30) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date(), format: .dateTime.weekday(.wide)).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                    Text(Date(), format: .dateTime.day().month(.wide)).font(.system(size: 24, weight: .semibold)).fontWidth(.expanded)
                    Text("Nothing is playing.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).padding(.top, 6)
                    Presets().padding(.top, 8)
                }
                AgendaList().frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 10)
        }
    }
}

private struct ClipTab: View {
    private var history: ClipHistory { .shared }
    var body: some View {
        let items = Array((history.items.filter(\.pinned) + history.items.filter { !$0.pinned }).filter { !$0.secret }.prefix(8))
        if !Prefs.shared.enabled.contains(.clipboard) {
            Text("Turn on Clipboard in Sill’s settings to see your copies here.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
        } else if items.isEmpty {
            Text("Copy something and it shows up here.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(items) { item in
                    Button { history.copy(item); Signs.shared.post(Sign(symbol: "checkmark", text: "Copied")) } label: {
                        ClipThumb(item: item).frame(height: 74).frame(maxWidth: .infinity).background(.white.opacity(0.09), in: .rect(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) { if item.pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(Color.sill).padding(7) } }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct StatsTab: View {
    private var mac: SystemMonitor { .shared }
    var body: some View {
        HStack(spacing: 22) {
            stat("Processor", Figure.percent(mac.cpu), mac.cpuHistory, 1)
            stat("Memory", Figure.gigabytes(mac.memoryUsed), mac.memoryHistory, 1)
            stat("Download", Figure.speed(mac.down), mac.downHistory, nil)
        }
        .padding(.top, 8)
        .onAppear { mac.want("island") }.onDisappear { mac.drop("island") }
    }
    private func stat(_ name: String, _ value: String, _ history: [Double], _ top: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            Text(value).font(.system(size: 19, weight: .semibold)).monospacedDigit().lineLimit(1)
            Sparkline(values: history, top: top).frame(height: 78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
