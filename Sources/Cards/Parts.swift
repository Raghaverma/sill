import SwiftUI

extension Color {
    /// Late sun on a window ledge. Used only for what's live or chosen.
    static let sill = Color(.sRGB, red: 0.95, green: 0.60, blue: 0.20)
}

struct Sparkline: View {
    var values: [Double]
    /// Nil scales to the tallest value.
    var top: Double? = 1
    var color: Color = .sill

    var body: some View {
        Canvas { ctx, size in
            let peak = max(top ?? (values.max() ?? 1), 0.0001)
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(values.count - 1)
            var line = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: CGFloat(i) * step, y: size.height - 1 - CGFloat(min(v / peak, 1)) * (size.height - 2))
                i == 0 ? line.move(to: p) : line.addLine(to: p)
            }
            var fill = line
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            ctx.fill(fill, with: .color(color.opacity(0.18)))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

struct Ring: View {
    var value: Double
    var width: CGFloat = 3
    var color: Color = .sill
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.16), lineWidth: width)
            Circle().trim(from: 0, to: max(0.001, min(value, 1))).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .padding(width / 2)
    }
}

/// Three bars that move while music plays. Core Animation runs them, so they cost the app nothing.
struct PlayingBars: NSViewRepresentable {
    var playing: Bool
    var color: NSColor

    func makeNSView(context: Context) -> Bars { Bars() }
    func updateNSView(_ view: Bars, context: Context) {
        // A layer can't follow light and dark by itself.
        var ink = color.cgColor
        NSAppearance(named: context.environment.colorScheme == .dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance { ink = color.cgColor }
        view.set(playing: playing, color: ink)
    }

    final class Bars: NSView {
        private let bars = (0..<4).map { _ in CALayer() }
        private var moving = false
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            bars.forEach { $0.cornerRadius = 1.25; layer?.addSublayer($0) }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() {
            super.layout()
            let gap = bounds.width / CGFloat(bars.count)
            for (i, b) in bars.enumerated() {
                b.bounds = CGRect(x: 0, y: 0, width: 2.5, height: bounds.height)
                b.position = CGPoint(x: gap * (CGFloat(i) + 0.5), y: bounds.midY)
            }
        }
        func set(playing: Bool, color: CGColor) {
            bars.forEach { $0.backgroundColor = color }
            guard playing != moving || bars[0].animationKeys() == nil else { return }
            moving = playing
            for (i, b) in bars.enumerated() {
                b.removeAllAnimations()
                b.transform = CATransform3DMakeScale(1, 0.25, 1)
                guard playing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
                let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
                let shape: [CGFloat] = [0.3, 0.9, 0.45, 1, 0.35, 0.7, 0.3]
                a.values = shape.indices.map { shape[($0 + i * 2) % shape.count] } + [shape[(i * 2) % shape.count]]
                a.duration = 1.25 + Double(i) * 0.13
                a.repeatCount = .infinity
                a.calculationMode = .cubic
                b.add(a, forKey: "bars")
            }
        }
    }
}

struct Artwork: View {
    var size: CGFloat
    private var music: NowPlaying { .shared }
    var body: some View {
        Group {
            if let art = music.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else if let icon = music.appIcon {
                Image(nsImage: icon).resizable().padding(size * 0.08)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.1))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.2))
        .accessibilityHidden(true)
    }
}

struct Transport: View {
    var size: CGFloat = 16
    private var music: NowPlaying { .shared }
    var body: some View {
        HStack(spacing: size * 1.3) {
            Button("Previous", systemImage: "backward.fill") { music.previous() }.font(.system(size: size))
            Button(music.isPlaying ? "Pause" : "Play", systemImage: music.isPlaying ? "pause.fill" : "play.fill") { music.playPause() }
                .font(.system(size: size * 1.4)).contentTransition(.symbolEffect(.replace)).frame(width: size * 1.6)
            Button("Next", systemImage: "forward.fill") { music.next() }.font(.system(size: size))
        }
        .labelStyle(.iconOnly).buttonStyle(.plain)
    }
}

struct Scrubber: View {
    var tint: Color
    @State private var drag: Double?
    private var music: NowPlaying { .shared }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            if let t = music.track, t.duration > 0 {
                let at = drag ?? t.position(at: time.date)
                VStack(spacing: 4) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.2))
                            Capsule().fill(tint).frame(width: max(5, g.size.width * at / t.duration))
                        }
                        .frame(height: 5).frame(maxHeight: .infinity).contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { drag = min(max($0.location.x / g.size.width, 0), 1) * t.duration }
                            .onEnded { _ in if let d = drag { music.seek(to: d) }; drag = nil })
                    }
                    .frame(height: 12)
                    HStack {
                        Text(at.clock); Spacer(); Text("-" + max(0, t.duration - at).clock)
                    }
                    .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement().accessibilityLabel("Position").accessibilityValue(at.clock)
            }
        }
    }
}

struct IconButton: View {
    var title: String
    var symbol: String
    var action: () -> Void
    @State private var over = false
    var body: some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
            .frame(width: 24, height: 24).background(Color.primary.opacity(over ? 0.2 : 0.1), in: .circle).contentShape(.circle)
            .onHover { over = $0 }.help(title)
    }
}

struct Presets: View {
    var minutes: [Double] = [5, 15, 25, 45]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(minutes, id: \.self) { m in
                Button("\(Int(m)) min") { TimerCenter.shared.start(minutes: m, label: "\(Int(m)) minutes") }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.primary.opacity(0.11), in: .capsule).contentShape(.capsule)
            }
        }
    }
}
