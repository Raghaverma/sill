import SwiftUI

/// How much of a limit is used. The empty part is a lighter step of the same colour, so the state reads across the whole bar.
struct Meter: View {
    var value: Double
    var isCritical = false
    var body: some View {
        let color = isCritical ? Color.red : .sill
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.24))
                if value > 0 { Capsule().fill(color).frame(width: max(6, g.size.width * min(value, 1))) }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Each limit with a bar and when it starts over. A figure from a window that has ended is never shown as if it still counted.
struct LimitMeters: View {
    private var ai: AIUsage { .shared }

    var body: some View {
        TimelineView(.everyMinute) { time in
            VStack(alignment: .leading, spacing: 10) {
                if ai.limits.isEmpty { Text("No limits saved yet. Refresh asks Claude Code for them.").font(.system(size: 12)).foregroundStyle(.secondary) }
                ForEach(ai.limits) { row($0, ended: $0.hasEnded(at: time.date)) }
                footer(time.date)
            }
        }
    }

    private func row(_ l: UsageLimit, ended: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(l.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 8)
                if !ended, l.isNearlyUsedUp { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(.red).accessibilityLabel("Nearly used up") }
                Text(ended ? "–" : Figure.percent(l.used)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            Meter(value: ended ? 0 : l.used, isCritical: l.isNearlyUsedUp && !ended)
            if let r = l.resets { Text(ended ? "Started over \(Self.when(r))" : "Starts over \(Self.when(r))").font(.system(size: 11)).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private func footer(_ now: Date) -> some View {
        HStack(spacing: 6) {
            if ai.isAsking { ProgressView().controlSize(.mini); Text("Asking Claude Code…") }
            else {
                if let p = ai.problem { Text(p).fixedSize(horizontal: false, vertical: true) } else if let t = ai.asOf { Text("As of \(Self.when(t).replacingOccurrences(of: "at ", with: ""))") }
                Button("Refresh") { ai.ask() }.buttonStyle(.plain).foregroundStyle(.primary).underline()
            }
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
    }

    /// "at 5:30 PM" today, "Saturday at 7:30 AM" otherwise.
    static func when(_ d: Date) -> String {
        let time = "at " + d.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(d) ? time : d.formatted(.dateTime.weekday(.wide)) + " " + time
    }
}

/// Tokens written on each of seven days. Today is the point, so only today has the colour. Point at another day to read it.
struct WrittenChart: View {
    var days: [UsageSummary.Day]
    var height: CGFloat = 64
    @State private var over: Date?

    var body: some View {
        let top = max(days.map(\.totals.written).max() ?? 1, 1)
        let shown = days.first { $0.date == over } ?? days.last
        VStack(alignment: .leading, spacing: 10) {
            if let d = shown {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name(d.date)).font(.system(size: 12, weight: .medium))
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(Figure.compact(d.totals.written)).font(.system(size: 22, weight: .semibold))
                        Text("tokens written").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Text("\(Figure.compact(d.totals.read)) read, \(Figure.compact(d.totals.replies)) replies").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(days) { d in
                    let on = d.id == shown?.id
                    VStack(spacing: 3) {
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(on ? AnyShapeStyle(Color.sill) : AnyShapeStyle(Color(white: 0.56)))
                            .frame(maxWidth: 22)
                            .frame(height: max(2, height * CGFloat(d.totals.written) / CGFloat(top))).frame(height: height, alignment: .bottom)
                        Text(d.date, format: .dateTime.weekday(.narrow)).font(.system(size: 10, weight: on ? .semibold : .regular)).foregroundStyle(on ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity).contentShape(.rect)
                    .onHover { inside in if inside { over = d.date } else if over == d.date { over = nil } }
                    .accessibilityElement().accessibilityLabel(name(d.date)).accessibilityValue("\(d.totals.written) tokens written")
                }
            }
        }
    }

    private func name(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? "Today" : d.formatted(.dateTime.weekday(.wide)) }
}

struct ModelList: View {
    var models: [UsageSummary.Model]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Written in 7 days").font(.system(size: 12, weight: .medium))
            if models.isEmpty { Text("Nothing yet.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(models.prefix(5)) { m in
                HStack { Text(m.name).foregroundStyle(.secondary).lineLimit(1); Spacer(minLength: 8); Text(Figure.compact(m.totals.written)).monospacedDigit() }.font(.system(size: 12))
                    .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Side by side in the island, one under the other in a card.
struct AIUsageView: View {
    var isWide = false
    private var ai: AIUsage { .shared }

    var body: some View {
        Group {
            if !ai.isHere {
                Empty(symbol: "sparkles", title: "Claude Code isn’t on this Mac", detail: "AI Usage shows the limits and token counts that Claude Code keeps here.").frame(maxWidth: isWide ? .infinity : nil)
            } else if isWide {
                HStack(alignment: .top, spacing: 34) { LimitMeters().frame(width: 232); logs }
            } else {
                VStack(alignment: .leading, spacing: 14) { LimitMeters(); Divider(); logs }.frame(width: 260)
            }
        }
        .onAppear { ai.want(isWide ? "island" : "card"); ai.looked() }
        .onDisappear { ai.drop(isWide ? "island" : "card") }
    }

    @ViewBuilder private var logs: some View {
        if let s = ai.summary {
            WrittenChart(days: s.days).frame(width: isWide ? 170 : nil)
            if !isWide { Divider() }
            ModelList(models: s.models).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Counting this week’s replies…").font(.system(size: 12)).foregroundStyle(.secondary) }
        }
    }
}

struct TemperatureCard: View {
    private var heat: Temperature { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Processor", heat.processor)
            row("Graphics", heat.graphics)
            Text("The average of the chip’s own sensors.").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .frame(width: 210)
        .onAppear { heat.want("card") }.onDisappear { heat.drop("card") }
    }
    private func row(_ name: String, _ t: Double?) -> some View {
        HStack { Text(name).font(.system(size: 13)); Spacer(); Text(Temperature.text(t)).font(.system(size: 17, weight: .semibold)).monospacedDigit() }
    }
}
