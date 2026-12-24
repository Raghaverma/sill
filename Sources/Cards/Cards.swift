import EventKit
import SwiftUI

struct NowPlayingCard: View {
    private var music: NowPlaying { .shared }
    var body: some View {
        if let t = music.track {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    Button { music.openApp() } label: { Artwork(size: 76) }.buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Scrubber(tint: .sill)
                Transport(size: 17)
            }
            .frame(width: 280)
        } else {
            Empty(symbol: "music.note", title: "Nothing is playing", detail: "Start something in Music, Spotify or your browser.")
        }
    }
}

struct Empty: View {
    var symbol: String
    var title: String
    var detail: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(width: 230).padding(.vertical, 10)
    }
}

struct TimerList: View {
    private var center: TimerCenter { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(center.timers) { t in
                HStack(spacing: 10) {
                    Ring(value: t.length > 0 ? t.remaining(at: center.now) / t.length : 0).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.remaining(at: center.now).clock).font(.system(size: 17, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                        Text(t.label).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    IconButton(title: t.isPaused ? "Resume" : "Pause", symbol: t.isPaused ? "play.fill" : "pause.fill") { center.toggle(t.id) }
                    IconButton(title: "Cancel timer", symbol: "xmark") { center.cancel(t.id) }
                }
            }
        }
    }
}

struct TimerCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if TimerCenter.shared.timers.isEmpty { Text("Start a timer").font(.system(size: 15, weight: .semibold)) } else { TimerList() }
            Presets()
        }
        .frame(width: 270, alignment: .leading)
    }
}

struct ActivityCard: View {
    private var mac: SystemMonitor { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Text("Processor"); Spacer(); Text(Figure.percent(mac.cpu)).monospacedDigit() }.font(.system(size: 13, weight: .semibold))
                Sparkline(values: mac.cpuHistory).frame(height: 40)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(mac.cores.enumerated()), id: \.offset) { _, v in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.1))
                            RoundedRectangle(cornerRadius: 3).fill(Color.sill).frame(height: max(3, 26 * v))
                        }
                        .frame(height: 26)
                    }
                }
            }
            Divider()
            row("Memory", Figure.gigabytes(mac.memoryUsed), "of " + Figure.gigabytes(mac.memoryTotal))
            row("Free space", Figure.bytes(mac.diskFree), "of " + Figure.bytes(mac.diskTotal))
            row("Download", Figure.speed(mac.down), "")
            row("Upload", Figure.speed(mac.up), "")
            Button("Open Activity Monitor") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            .buttonStyle(.plain).foregroundStyle(Color.sill).font(.system(size: 12))
        }
        .frame(width: 250)
        .onAppear { mac.want("activity-card") }.onDisappear { mac.drop("activity-card") }
    }

    private func row(_ name: String, _ value: String, _ of: String) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.secondary); Spacer()
            Text(value).monospacedDigit(); if !of.isEmpty { Text(of).foregroundStyle(.secondary) }
        }
        .font(.system(size: 12))
    }
}

struct BatteryCard: View {
    private var mac: SystemMonitor { .shared }
    var body: some View {
        if let b = mac.battery {
            HStack(spacing: 14) {
                Ring(value: Double(b.level) / 100, width: 6, color: b.level <= 20 && !b.pluggedIn ? .red : .sill).frame(width: 56, height: 56)
                    .overlay { Image(systemName: b.pluggedIn ? "bolt.fill" : "laptopcomputer").font(.system(size: 16)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(b.level)%").font(.system(size: 22, weight: .semibold)).monospacedDigit()
                    Text(line(b)).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.trailing, 8)
        } else {
            Empty(symbol: "powerplug", title: "No battery", detail: "This Mac runs from the wall.")
        }
    }
    private func line(_ b: BatteryState) -> String {
        if let m = b.minutesLeft { return Figure.minutes(m) + (b.charging ? " until full" : " left") }
        return b.charging ? "Charging" : b.pluggedIn ? "Plugged in" : "On battery"
    }
}

struct NoteCard: View {
    var size = CGSize(width: 280, height: 200)
    @Bindable private var store = SharedStore.shared
    var body: some View {
        TextEditor(text: $store.note).font(.system(size: 13)).scrollContentBackground(.hidden).scrollIndicators(.never).frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                if store.note.isEmpty { Text("Write something. It saves as you type.").font(.system(size: 13)).foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false) }
            }
    }
}

struct TodoCard: View {
    @Bindable private var store = SharedStore.shared
    @State private var new = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Add a to-do", text: $new).textFieldStyle(.plain).font(.system(size: 14))
                .onSubmit {
                    let t = new.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { store.todos.insert(Todo(text: t), at: 0) }
                    new = ""
                }
            Divider()
            if store.todos.isEmpty { Text("Nothing to do.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach($store.todos) { $todo in
                        Button { todo.done.toggle() } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: todo.done ? "checkmark.circle.fill" : "circle").foregroundStyle(todo.done ? Color.sill : .secondary)
                                Text(todo.text).strikethrough(todo.done).foregroundStyle(todo.done ? .secondary : .primary)
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).font(.system(size: 13))
                    }
                }
            }
            .frame(height: min(CGFloat(store.todos.count) * 25, 220))
            if store.todos.contains(where: \.done) {
                Button("Clear finished") { store.todos.removeAll(where: \.done) }.buttonStyle(.plain).foregroundStyle(Color.sill).font(.system(size: 12))
            }
        }
        .frame(width: 250)
    }
}

struct MonthCard: View {
    @State private var month = Date()
    private let cal = Calendar.current
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 14, weight: .semibold)); Spacer()
                IconButton(title: "Previous month", symbol: "chevron.left") { move(-1) }
                IconButton(title: "Next month", symbol: "chevron.right") { move(1) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(cal.veryShortStandaloneWeekdaySymbols[(i + cal.firstWeekday - 1) % 7]).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    if let d {
                        let today = cal.isDateInToday(d)
                        Text("\(cal.component(.day, from: d))").font(.system(size: 12, weight: today ? .bold : .regular)).monospacedDigit().frame(width: 28, height: 26)
                            .foregroundStyle(today ? Color.black : .primary).background(today ? Color.sill : .clear, in: .circle)
                    } else { Color.clear.frame(height: 26) }
                }
            }
        }
        .frame(width: 222)
    }
    private func move(_ n: Int) { month = cal.date(byAdding: .month, value: n, to: month) ?? month }
    private var days: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month), let first = cal.dateInterval(of: .month, for: month)?.start else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + range.map { cal.date(byAdding: .day, value: $0 - 1, to: first) }
    }
}

struct FileTile: View {
    var url: URL
    var remove: (() -> Void)?
    @State private var over = false
    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 48, height: 48)
            Text(url.lastPathComponent).font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.center).truncationMode(.middle)
        }
        .frame(width: 74, height: 82, alignment: .top).padding(4).background(.primary.opacity(over ? 0.1 : 0), in: .rect(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            if over, let remove {
                Button("Take off the shelf", systemImage: "xmark.circle.fill", action: remove).labelStyle(.iconOnly).buttonStyle(.plain).padding(3)
            }
        }
        .contentShape(.rect).onHover { over = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .help(url.path)
    }
}

struct ShelfCard: View {
    var width: CGFloat = 270
    private var store: SharedStore { .shared }
    var body: some View {
        if store.shelf.isEmpty {
            Empty(symbol: "tray.and.arrow.down", title: "The shelf is empty", detail: "Drop files here and drag them out later. They stay where they are on your Mac.")
        } else {
            ScrollView(.vertical) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 4) {
                    ForEach(store.shelf, id: \.self) { url in
                        FileTile(url: url) { store.shelf.removeAll { $0 == url } }
                            .opacity(FileManager.default.fileExists(atPath: url.path) ? 1 : 0.35)
                    }
                }
            }
            .frame(width: width, height: min(CGFloat((store.shelf.count + 2) / 3) * 94, 200))
        }
    }
}

@MainActor @Observable
final class Downloads {
    static let shared = Downloads()
    struct Item: Identifiable { var id: URL { url }; let url: URL; let date: Date; let size: Int }
    private(set) var items: [Item] = []
    private(set) var denied = false
    let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]

    /// Only on demand: macOS asks the user the first time a program looks in here.
    func refresh() {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey]
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            denied = false
            items = urls.map { u in
                let v = try? u.resourceValues(forKeys: keys)
                return Item(url: u, date: v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast, size: v?.fileSize ?? 0)
            }
            .sorted { $0.date > $1.date }
        } catch { denied = true; items = [] }
    }
}

struct DownloadsCard: View {
    private var downloads: Downloads { .shared }
    @State private var search = ""
    private var shown: [Downloads.Item] {
        Array((search.isEmpty ? downloads.items : downloads.items.filter { $0.url.lastPathComponent.localizedCaseInsensitiveContains(search) }).prefix(40))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search Downloads", text: $search).textFieldStyle(.plain).font(.system(size: 14))
                IconButton(title: "Open in Finder", symbol: "folder") { NSWorkspace.shared.open(downloads.folder) }
            }
            Divider()
            if downloads.denied {
                Text("macOS is keeping Sill out of Downloads. You can allow it in System Settings, Privacy & Security, Files & Folders.").font(.system(size: 12)).foregroundStyle(.secondary)
            } else if shown.isEmpty {
                Text(search.isEmpty ? "No downloads." : "No file has that in its name.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(shown) { item in
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.url.lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                Text(item.date.formatted(.relative(presentation: .named)) + (item.size > 0 ? " · " + Figure.bytes(Int64(item.size)) : ""))
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(4).contentShape(.rect)
                        .onTapGesture { NSWorkspace.shared.open(item.url); CardPanel.shared.close() }
                        .onDrag { NSItemProvider(object: item.url as NSURL) }
                    }
                }
            }
            .frame(height: 300)
        }
        .frame(width: 300)
        .onAppear { downloads.refresh() }
    }
}

@MainActor @Observable
final class Agenda {
    static let shared = Agenda()
    struct Event: Identifiable, Equatable { let id: String; let title: String; let start: Date; let end: Date; let allDay: Bool; let color: NSColor }
    private(set) var events: [Event] = []
    private(set) var access = EKEventStore.authorizationStatus(for: .event)
    @ObservationIgnored private let store = EKEventStore()

    private init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Agenda.shared.refresh() }
        }
    }

    func ask() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            access = EKEventStore.authorizationStatus(for: .event)
            refresh()
        }
    }

    func refresh() {
        guard access == .fullAccess, !faked else { return }
        let cal = Calendar.current, now = Date()
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now))!
        events = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }.prefix(8)
            .map { Event(id: $0.calendarItemIdentifier + "\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay, color: $0.calendar.color) }
    }

    @ObservationIgnored private var faked = false

    func fake() {
        faked = true
        access = .fullAccess
        let s = Calendar.current.startOfDay(for: Date()).addingTimeInterval(16.5 * 3600)
        events = [Event(id: "a", title: "Design review", start: s, end: s.addingTimeInterval(1800), allDay: false, color: .systemOrange),
                  Event(id: "b", title: "Call with Mum", start: s.addingTimeInterval(9000), end: s.addingTimeInterval(10800), allDay: false, color: .systemTeal)]
    }
}

struct AgendaList: View {
    private var agenda: Agenda { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch agenda.access {
            case .fullAccess:
                if agenda.events.isEmpty { Text("Nothing more today or tomorrow.").font(.system(size: 13)).foregroundStyle(.secondary) }
                ForEach(agenda.events.prefix(4)) { e in
                    HStack(spacing: 10) {
                        Capsule().fill(Color(nsColor: e.color)).frame(width: 3, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(when(e)).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            case .notDetermined:
                Text("See your next events here").font(.system(size: 13, weight: .semibold))
                Text("Sill reads your calendar on this Mac and sends it nowhere.").font(.system(size: 12)).foregroundStyle(.secondary)
                Button("Allow Calendar") { agenda.ask() }.controlSize(.small)
            default:
                Text("Calendar is turned off for Sill. You can allow it in System Settings, Privacy & Security, Calendars.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .onAppear { agenda.refresh() }
    }
    private func when(_ e: Agenda.Event) -> String {
        let day = Calendar.current.isDateInToday(e.start) ? "" : "Tomorrow, "
        return e.allDay ? day + "all day" : day + e.start.formatted(date: .omitted, time: .shortened) + " to " + e.end.formatted(date: .omitted, time: .shortened)
    }
}
