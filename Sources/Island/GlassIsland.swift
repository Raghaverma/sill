import SwiftUI

/// What the capsule says. The view and its width both come from here, so they can't disagree.
struct CapsuleLine: Equatable {
    enum Lead: Equatable { case artwork, symbol(String), ring(Double) }
    var lead: Lead
    var text: String?
    var detail: String?
    var clock: String?
    var isPaused = false
    var level: Double?
    var bars = false

    static let bold = NSFont.systemFont(ofSize: 12, weight: .semibold), plain = NSFont.systemFont(ofSize: 12), digits = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    static let levelWidth: CGFloat = 96, gap: CGFloat = 8, edge: CGFloat = 9
    /// A long title gives way, so the capsule never spreads over an app's menus.
    static let mostText: CGFloat = 200, mostDetail: CGFloat = 130

    private static func measure(_ s: String?, _ f: NSFont) -> CGFloat { s.map { ceil(($0 as NSString).size(withAttributes: [.font: f]).width) + 1 } ?? 0 }
    var textWidth: CGFloat { min(Self.measure(text, Self.bold), Self.mostText) }
    var detailWidth: CGFloat { min(Self.measure(detail, Self.plain), Self.mostDetail) }
    /// As wide as its widest digits, so a countdown doesn't shake.
    var clockWidth: CGFloat { Self.measure(clock.map { String($0.map { $0.isNumber ? "0" : $0 }) }, Self.digits) }

    var width: CGFloat {
        let parts = [20, textWidth, detailWidth, clockWidth, level == nil ? 0 : Self.levelWidth, bars ? 18 : 0].filter { $0 > 0 }
        return parts.reduce(0, +) + Self.gap * CGFloat(parts.count - 1) + Self.edge * 2
    }

    @MainActor static func now(_ live: IslandModel.Live, narrow: Bool = false) -> CapsuleLine? {
        let track = NowPlaying.shared.track, artist = track?.artist
        switch live {
        case .none: return nil
        case .file: return CapsuleLine(lead: .symbol("tray.and.arrow.down.fill"), text: "Drop to keep")
        case .sign(let s): return CapsuleLine(lead: .symbol(s.symbol), text: s.level == nil ? s.text : nil, level: s.level)
        case .timer:
            guard let t = TimerCenter.shared.next else { return nil }
            let left = t.remaining(at: TimerCenter.shared.now), musicToo = NowPlaying.shared.isPlaying && Prefs.shared.island.showMusic
            return CapsuleLine(lead: musicToo ? .artwork : .ring(t.length > 0 ? left / t.length : 0), text: narrow ? nil : musicToo ? track?.title : t.label, clock: left.clock, isPaused: t.isPaused)
        case .music: return CapsuleLine(lead: .artwork, text: narrow ? nil : track?.title, detail: narrow || artist?.isEmpty != false ? nil : artist, bars: true)
        }
    }
}

/// The island on a screen without a notch. There's no hardware to blend into, so it's a pane of glass: a thin handle until something
/// is happening, a capsule in the middle of the menu bar while it is, and a card below the menu bar when it's open.
struct GlassIsland: View {
    var model: IslandModel
    @Namespace private var glass

    var body: some View {
        let size = model.size
        VStack(spacing: 0) {
            GlassEffectContainer(spacing: 0) {
                Group {
                    if model.isOpen {
                        OpenIsland(model: model).frame(width: size.width, height: size.height, alignment: .top).clipShape(.rect(cornerRadius: 28))
                            .glassEffect(.regular, in: .rect(cornerRadius: 28)).glassEffectID("pane", in: glass)
                    } else if let line = model.line {
                        GlassCapsule(line: line, art: min(18, size.height - 5)).frame(width: size.width, height: size.height)
                            .glassEffect(.regular, in: .capsule).glassEffectID("pane", in: glass)
                    } else {
                        Capsule().fill(Color.primary.opacity(0.5)).frame(width: size.width, height: size.height).glassEffectID("pane", in: glass)
                    }
                }
            }
            .shadow(color: .black.opacity(model.isOpen ? 0.22 : 0), radius: 22, y: 10)
            Spacer(minLength: 0)
        }
        .padding(.top, model.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: size)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: model.isOpen)
        .animation(.snappy(duration: 0.2), value: model.live)
    }
}

private struct GlassCapsule: View {
    var line: CapsuleLine
    var art: CGFloat
    @Environment(\.colorScheme) private var scheme
    private var music: NowPlaying { .shared }

    var body: some View {
        HStack(spacing: CapsuleLine.gap) {
            Group {
                switch line.lead {
                case .artwork: Artwork(size: art)
                case .symbol(let s): Image(systemName: s).font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                case .ring(let v): Ring(value: v, width: 2.5).frame(width: 16, height: 16)
                }
            }
            .frame(width: 20)
            if let t = line.text { Text(t).font(Font(CapsuleLine.bold)).lineLimit(1).frame(width: line.textWidth, alignment: .leading) }
            if let d = line.detail { Text(d).font(Font(CapsuleLine.plain)).foregroundStyle(.secondary).lineLimit(1).frame(width: line.detailWidth, alignment: .leading) }
            if let l = line.level {
                ZStack(alignment: .leading) {
                    // Glass washes `.primary` out of shapes, though not out of text.
                    let ink = scheme == .dark ? Color.white : .black
                    Capsule().fill(ink.opacity(0.22))
                    Capsule().fill(ink).frame(width: max(5, CapsuleLine.levelWidth * l))
                }
                .frame(width: CapsuleLine.levelWidth, height: 5).animation(.snappy(duration: 0.15), value: l)
            }
            if let c = line.clock { Text(c).font(Font(CapsuleLine.digits)).frame(width: line.clockWidth, alignment: .trailing).opacity(line.isPaused ? 0.5 : 1) }
            if line.bars { PlayingBars(playing: music.isPlaying, color: .labelColor).frame(width: 18, height: 12) }
        }
        .padding(.horizontal, CapsuleLine.edge).fixedSize().contentShape(.capsule)
    }
}

/// The tabs, when there's no notch to work around. There's room to say which one is open.
struct GlassTabs: View {
    @Bindable var model: IslandModel
    @Namespace private var chosen

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Prefs.shared.island.tabs) { tab in
                let on = model.tab == tab
                Button { model.tab = tab; model.onSelect?(tab) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? AnyShapeStyle(Color.sill) : AnyShapeStyle(.secondary))
                        if on { Text(tab.title).font(.system(size: 13, weight: .semibold)).fixedSize() }
                    }
                    .padding(.horizontal, on ? 12 : 9).frame(height: 30)
                    .background { if on { Capsule().fill(Color.primary.opacity(0.13)).matchedGeometryEffect(id: "tab", in: chosen) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).help(tab.title).accessibilityLabel(tab.title).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
            if ThisMac.isLaptop, let b = SystemMonitor.shared.battery {
                HStack(spacing: 3) { Text("\(b.level)%").monospacedDigit(); Image(systemName: b.pluggedIn ? "bolt.fill" : "battery.75percent") }.font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(.trailing, 4)
            }
            KeepAwakeButton().frame(width: 32, height: 30)
        }
        .padding(.horizontal, 12).frame(height: IslandPlace.tabsHeight).animation(.snappy(duration: 0.22), value: model.tab)
    }
}

struct KeepAwakeButton: View {
    var body: some View {
        let on = KeepAwake.shared.isOn
        Button("Keep Awake", systemImage: on ? "cup.and.saucer.fill" : "cup.and.saucer") { KeepAwake.shared.toggle() }
            .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(on ? AnyShapeStyle(Color.sill) : AnyShapeStyle(.secondary))
            .help(on ? "Let your Mac sleep" : "Keep your Mac awake")
    }
}
