import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?
    var isOpen: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Sill"
            w.contentView = NSHostingView(rootView: SettingsView())
            w.contentMinSize = NSSize(width: 780, height: 520)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @State var page: ModuleID?
    @Bindable private var prefs = Prefs.shared

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { page?.rawValue ?? "home" }, set: { page = $0.flatMap(ModuleID.init(rawValue:)) })) {
                SwiftUI.Label("Your Mac", systemImage: ThisMac.isLaptop ? "macbook" : "desktopcomputer").tag("home")
                Section("Modules") {
                    ForEach(ModuleID.allCases) { m in
                        SwiftUI.Label { HStack { Text(m.title); Spacer(); if prefs.enabled.contains(m) { Circle().fill(Color.sill).frame(width: 6, height: 6).accessibilityLabel("On") } } } icon: { Image(systemName: m.symbol) }.tag(m.rawValue)
                    }
                }
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch page {
                case nil: HomePage(open: { page = $0 })
                case .island: IslandPage()
                case .dock: DockPage()
                case .clipboard: ClipboardPage()
                case .tiles: TilesPage()
                case .menubar: MenuBarPage()
                case .trackpad: TrackpadPage()
                }
            }
            .navigationTitle(page?.title ?? "Your Mac")
        }
        .tint(.sill)
    }
}

/// The switch and the permission each module's page starts with.
struct ModuleHeader: View {
    var id: ModuleID
    @Bindable private var prefs = Prefs.shared
    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { prefs.enabled.contains(id) }, set: { on in if on { prefs.enabled.insert(id) } else { prefs.enabled.remove(id) } })) {
                Text(id.title).font(.system(size: 15, weight: .semibold))
                Text(id.blurb)
            }
            .toggleStyle(.switch)
            if let use = id.accessibilityUse, !Permissions.shared.accessibility { AccessibilityRow(use: use) }
        }
    }
}

struct AccessibilityRow: View {
    var use: String
    var body: some View {
        HStack {
            Image(systemName: "lock.fill").foregroundStyle(Color.sill)
            VStack(alignment: .leading, spacing: 2) {
                Text("Allow Accessibility for Sill")
                Text("macOS needs it for \(use).").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Allow…") { Permissions.shared.askForAccessibility(); Permissions.shared.openAccessibilitySettings() }
        }
    }
}

// MARK: Home

private struct HomePage: View {
    var open: (ModuleID) -> Void
    @Bindable private var prefs = Prefs.shared
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var hover: ModuleID?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ScreenMap(hover: $hover) { id in if prefs.enabled.contains(id) { prefs.enabled.remove(id) } else { prefs.enabled.insert(id) } }
                    .frame(maxWidth: 520).frame(height: 330)
                VStack(spacing: 0) {
                    ForEach(ModuleID.allCases) { m in
                        HStack(spacing: 12) {
                            Image(systemName: m.symbol).font(.system(size: 15)).foregroundStyle(prefs.enabled.contains(m) ? Color.sill : .secondary).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) { Text(m.title).fontWeight(.medium); Text(m.blurb).font(.callout).foregroundStyle(.secondary) }
                            Spacer()
                            Button("Options", systemImage: "chevron.right") { open(m) }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).padding(6).contentShape(.rect)
                            Toggle(m.title, isOn: Binding(get: { prefs.enabled.contains(m) }, set: { on in if on { prefs.enabled.insert(m) } else { prefs.enabled.remove(m) } })).labelsHidden().toggleStyle(.switch)
                        }
                        .padding(.vertical, 9).padding(.horizontal, 14).background(.primary.opacity(hover == m ? 0.06 : 0)).onHover { hover = $0 ? m : nil }
                        if m != ModuleID.allCases.last { Divider().padding(.leading, 50) }
                    }
                }
                .background(.primary.opacity(0.04), in: .rect(cornerRadius: 14)).clipShape(.rect(cornerRadius: 14))
                if !Permissions.shared.accessibility { AccessibilityRow(use: "snapping windows, the trackpad pad and pasting for you").padding(14).background(.primary.opacity(0.04), in: .rect(cornerRadius: 14)) }
                UpdateBox()
                HStack { Text("Open Sill when you log in"); Spacer(); Toggle("Open Sill when you log in", isOn: $atLogin).labelsHidden().toggleStyle(.switch) }.padding(14).background(.primary.opacity(0.04), in: .rect(cornerRadius: 14))
                    .onChange(of: atLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { atLogin = SMAppService.mainApp.status == .enabled }
                    }
            }
            .frame(maxWidth: 600).padding(28).frame(maxWidth: .infinity)
        }
    }
}

/// Which version this is, whether there's a newer one, and what to do about it.
struct UpdateBox: View {
    @Bindable private var prefs = Prefs.shared
    private var updater: Updater { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    TimelineView(.everyMinute) { _ in Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer()
                action
            }
            if case .downloading(_, let p) = updater.state { ProgressView(value: p).tint(.sill) }
            if let r = release, !r.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) { ForEach(r.notes, id: \.self) { n in HStack(alignment: .firstTextBaseline, spacing: 7) { Text("•"); Text(n).fixedSize(horizontal: false, vertical: true) } } }.font(.callout).foregroundStyle(.secondary)
            }
            if updater.isOfficial || updater.state != .idle {
                Divider()
                Picker("New versions", selection: $prefs.general.updates) { ForEach(UpdateMode.allCases, id: \.self) { Text($0.title).tag($0) } }
            }
        }
        .padding(14).background(.primary.opacity(0.04), in: .rect(cornerRadius: 14))
    }

    private var release: Release? {
        switch updater.state { case .available(let r), .ready(let r), .downloading(let r, _): r; default: nil }
    }

    private var title: String {
        switch updater.state {
        case .available(let r): "Sill \(r.version) is out"
        case .downloading(let r, _): "Getting Sill \(r.version)"
        case .ready(let r): "Sill \(r.version) is ready"
        default: "Sill \(Updater.version)"
        }
    }

    private var detail: String {
        switch updater.state {
        case .checking: "Looking for a new version…"
        case .failed(let why): why
        case .ready: prefs.general.updates == .automatic ? "It goes in by itself when you’re away from your Mac, or now if you like." : "It takes a second, and everything stays where it is."
        case .available, .downloading: "You have \(Updater.version)."
        case .idle where !updater.isOfficial: "You built this copy yourself, so it doesn’t update itself."
        case .idle, .upToDate:
            if let d = updater.lastChecked { "Up to date. Last checked \(d.formatted(.relative(presentation: .named)))." } else { "Not checked yet." }
        }
    }

    @ViewBuilder private var action: some View {
        switch updater.state {
        case .checking: ProgressView().controlSize(.small)
        case .downloading: EmptyView()
        case .available: Button("Get It") { Task { await updater.downloadNow() } }
        case .ready: Button("Restart and Update") { updater.install() }.buttonStyle(.borderedProminent)
        case .failed: HStack { Button("Try Again") { Task { await updater.check(asked: true) } }; Button("Download Page") { NSWorkspace.shared.open(Updater.page) } }
        default: if updater.isOfficial { Button("Check Now") { Task { await updater.check(asked: true) } } } else { Button("Releases") { NSWorkspace.shared.open(Updater.page) } }
        }
    }
}

/// A small Mac with each module where it lives. What's on is lit, and a click switches it. It's a laptop or a desktop, like the real one.
struct ScreenMap: View {
    @Binding var hover: ModuleID?
    var isLaptop = ThisMac.isLaptop
    var toggle: (ModuleID) -> Void

    var body: some View {
        GeometryReader { g in
            if isLaptop {
                VStack(spacing: 0) {
                    display(corners: 18, foot: 6).frame(width: g.size.width * 0.82, height: g.size.height * 0.76)
                    VStack(spacing: 0) { trackpad(width: g.size.width * 0.26, height: g.size.height * 0.15).padding(.top, 8); Spacer(minLength: 0) }
                        .frame(width: g.size.width, height: g.size.height * 0.24)
                        .background(metal, in: UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 16, bottomTrailingRadius: 16, topTrailingRadius: 4))
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    display(corners: 14, foot: 14).frame(width: g.size.width * 0.80, height: g.size.height * 0.74)
                    Rectangle().fill(LinearGradient(colors: [Color(white: 0.52), Color(white: 0.72)], startPoint: .top, endPoint: .bottom)).frame(width: g.size.width * 0.13, height: g.size.height * 0.08)
                    Capsule().fill(metal).frame(width: g.size.width * 0.28, height: 7)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) {
                    // The Mac mini on one side of the desk and a Magic Trackpad on the other.
                    HStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 9).fill(metal).frame(width: g.size.width * 0.15, height: g.size.height * 0.085)
                            .overlay(alignment: .bottomTrailing) { Circle().fill(.white).frame(width: 3).padding(7) }
                        Spacer()
                        trackpad(width: g.size.width * 0.19, height: g.size.height * 0.15)
                    }
                    .padding(.horizontal, g.size.width * 0.10)
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: Prefs.shared.enabled)
    }

    private var metal: LinearGradient { LinearGradient(colors: [Color(white: 0.80), Color(white: 0.70)], startPoint: .top, endPoint: .bottom) }

    private func trackpad(width: CGFloat, height: CGFloat) -> some View {
        part(.trackpad) { on in
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color(white: isLaptop ? 0.66 : 0.86))
                HStack { Capsule().fill(on ? Color.sill : .clear).frame(width: 4); Spacer(); Capsule().fill(on ? Color.sill : .clear).frame(width: 4) }.padding(5)
            }
            .frame(width: width, height: height)
        }
    }

    private func display(corners: CGFloat, foot: CGFloat) -> some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: corners, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: corners).fill(Color(white: 0.08))
            LinearGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.33), Color(red: 0.47, green: 0.35, blue: 0.42), Color(red: 0.90, green: 0.60, blue: 0.38)], startPoint: .top, endPoint: .bottom)
                .clipShape(.rect(cornerRadius: isLaptop ? 11 : 8)).padding(7)
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    part(.menubar) { on in
                        HStack(spacing: 5) {
                            ForEach([14, 20, 16], id: \.self) { Capsule().fill(.white.opacity(0.5)).frame(width: $0, height: 4) }
                            Spacer()
                            ForEach(0..<4, id: \.self) { i in RoundedRectangle(cornerRadius: 1.5).fill(on ? Color.sill : .white.opacity(0.35)).frame(width: 5, height: [8, 11, 6, 9][i]) }
                        }
                        .padding(.horizontal, 12).frame(height: 18).contentShape(.rect)
                    }
                    part(.island) { on in
                        let inside = HStack { Circle().fill(on ? Color.sill : .clear).frame(width: 7); Spacer(); Capsule().fill(on ? Color.sill : .clear).frame(width: 14, height: 4) }.padding(.horizontal, 7)
                        if isLaptop { inside.padding(.horizontal, 2).frame(width: on ? 126 : 74, height: 18).background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)) }
                        else { inside.frame(width: on ? 92 : 34, height: on ? 13 : 3).background(.white.opacity(on ? 0.32 : 0.5), in: .capsule).padding(.top, on ? 2.5 : 2).padding(.bottom, 4) }
                    }
                }
                Spacer(minLength: 10)
                HStack(spacing: 7) {
                    part(.tiles) { on in
                        HStack(spacing: on ? 5 : 12) {
                            ForEach(0..<2, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.85)).overlay(alignment: .topLeading) { HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(on ? Color.sill : .gray.opacity(0.6)).frame(width: 4) } }.padding(6) }
                                    .offset(y: on ? 0 : i == 0 ? 8 : -5)
                            }
                        }
                    }
                    part(.clipboard) { on in
                        VStack(spacing: 4) { ForEach(0..<4, id: \.self) { i in RoundedRectangle(cornerRadius: 3).fill(on && i == 0 ? Color.sill : .white.opacity(0.45)).frame(height: 10) } }
                            .padding(8).frame(width: 78).background(.black.opacity(0.35), in: .rect(cornerRadius: 9)).opacity(on ? 1 : 0.5)
                    }
                }
                .padding(.horizontal, 26)
                Spacer(minLength: 10)
                part(.dock) { on in
                    HStack(spacing: 5) {
                        ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.75)).frame(width: 15, height: 15) }
                        if on { ForEach(0..<2, id: \.self) { i in RoundedRectangle(cornerRadius: 4).fill(Color.sill).frame(width: i == 0 ? 34 : 15, height: 15) } }
                    }
                    .padding(5).background(.white.opacity(0.25), in: .rect(cornerRadius: 8))
                }
                .padding(.bottom, 6)
            }
            .padding(7)
        }
    }

    private func part<V: View>(_ id: ModuleID, @ViewBuilder _ view: (Bool) -> V) -> some View {
        let on = Prefs.shared.enabled.contains(id)
        return Button { toggle(id) } label: { view(on).contentShape(.rect) }.buttonStyle(.plain)
            .shadow(color: hover == id ? Color.sill : .clear, radius: 7).onHover { hover = $0 ? id : nil }
            .help("\(id.title): \(on ? "on" : "off")").accessibilityLabel(id.title).accessibilityValue(on ? "On" : "Off")
    }
}

// MARK: Module pages

private struct IslandPage: View {
    @Bindable private var prefs = Prefs.shared
    var body: some View {
        Form {
            ModuleHeader(id: .island)
            Section("While it’s closed") {
                Toggle("Show what’s playing", isOn: $prefs.island.showMusic)
                Toggle("Show timers", isOn: $prefs.island.showTimers)
                Toggle(isOn: $prefs.island.showSigns) { Text("Show short messages"); Text("Volume, charging, headphones and finished timers.") }
                Toggle("Open when the pointer rests on it", isOn: $prefs.island.openOnHover)
            }
            Section {
                Toggle(isOn: $prefs.island.onEveryDisplay) { Text("Show it on every display"); Text("Otherwise it’s only on the one with the notch, or with the menu bar if none has one.") }
            } footer: { Text("On a display with a notch the island is black, like the notch. On any other it’s a thin glass handle at the top. Push the pointer against the edge there to open it.") }
            Section {
                ForEach(IslandTab.allCases) { t in
                    Toggle(isOn: Binding(get: { !prefs.island.hidden.contains(t) }, set: { on in
                        prefs.island.hidden.removeAll { $0 == t }
                        if !on { prefs.island.hidden.append(t) }
                    })) { SwiftUI.Label(t.title, systemImage: t.symbol) }
                    .disabled(prefs.island.tabs == [t])
                }
            } header: { Text("Tabs") } footer: { Text("What you run in the Terminal tab has the same permissions you’ve given Sill. If a server you’re connected to asks for your clipboard, it won’t get it.") }
            Section {
                Toggle(isOn: $prefs.general.freshLimits) { Text("Keep limits fresh"); Text("When you open AI Usage and the figures are over ten minutes old, Sill runs your own claude tool to update them. That goes online and uses no tokens.") }
            } header: { Text("AI Usage") } footer: { Text("Sill reads the limits, times and token counts Claude Code keeps on this Mac. It never keeps your prompts or its answers, and never sees your sign-in.") }
        }
        .formStyle(.grouped)
    }
}

private struct DockPage: View {
    @Bindable private var prefs = Prefs.shared
    var body: some View {
        Form {
            ModuleHeader(id: .dock)
            Section("The Mac’s own Dock") {
                Toggle(isOn: $prefs.dock.hideMacDock) { Text("Hide it while Sill’s Dock is on"); Text("It comes back exactly as it was when you turn this off or quit Sill.") }
            }
            Section("Look") {
                Slider(value: $prefs.dock.iconSize, in: 36...72, step: 2) { Text("Icon size") }
                Picker("When you point at an icon", selection: $prefs.dock.hover) { Text("It rises").tag(DockPrefs.Hover.rise); Text("It grows").tag(DockPrefs.Hover.grow); Text("Nothing moves").tag(DockPrefs.Hover.none) }
                Picker("Hiding", selection: $prefs.dock.hiding) { Text("When a window needs the room").tag(DockPrefs.Hiding.smart); Text("Always").tag(DockPrefs.Hiding.always); Text("Never").tag(DockPrefs.Hiding.never) }
                Toggle("Apps and widgets in one bar", isOn: $prefs.dock.onePiece)
                Toggle(isOn: $prefs.dock.showBadges) { Text("Show unread badges"); Text("Needs Accessibility.") }
            }
            Section { list } header: { Text("Widgets") } footer: { Text("Click a widget in the Dock for its quick job. Press and hold to open it.") }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var list: some View {
        ForEach(prefs.dock.widgets.filter(ThisMac.offers)) { w in
            HStack {
                SwiftUI.Label(w.title, systemImage: w.symbol); Spacer()
                IconButton(title: "Move left", symbol: "chevron.up") { move(w, -1) }.disabled(prefs.dock.widgets.first == w)
                IconButton(title: "Move right", symbol: "chevron.down") { move(w, 1) }.disabled(prefs.dock.widgets.last == w)
                IconButton(title: "Remove", symbol: "minus") { prefs.dock.widgets.removeAll { $0 == w } }
            }
        }
        let rest = DockWidget.allCases.filter { !prefs.dock.widgets.contains($0) && ThisMac.offers($0) }
        if !rest.isEmpty { Menu("Add a Widget") { ForEach(rest) { w in Button(w.title, systemImage: w.symbol) { prefs.dock.widgets.append(w) } } }.fixedSize() }
    }

    private func move(_ w: DockWidget, _ n: Int) {
        guard let i = prefs.dock.widgets.firstIndex(of: w), prefs.dock.widgets.indices.contains(i + n) else { return }
        prefs.dock.widgets.swapAt(i, i + n)
    }
}

private struct ClipboardPage: View {
    @Bindable private var prefs = Prefs.shared
    @State private var confirming = false
    var body: some View {
        Form {
            ModuleHeader(id: .clipboard)
            if !ClipHistory.shared.saves {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your saved copies are locked")
                            Text("macOS wants your password before this copy of Sill may read them. They’re safe, and until then new copies are only kept while Sill is open.").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Unlock…") { ClipHistory.shared.unlock() }.disabled(ClipHistory.shared.isAsking)
                    }
                }
            }
            if NSPasteboard.general.accessBehavior != .alwaysAllow {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Let Sill read what other apps copy")
                            Text("In Privacy & Security, open Paste from Other Apps and set Sill to Allow. Otherwise macOS may ask each time you copy.").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!) }
                    }
                }
            }
            Section("Open it") {
                Picker("Double-tap", selection: $prefs.clipboard.doubleTap) { ForEach(DoubleTapKey.allCases, id: \.self) { Text($0.label).tag($0) } }
                LabeledContent("Or press", value: "⌃⌘V")
            }
            Section("Keep") {
                Picker("Copies for", selection: $prefs.clipboard.keepDays) { Text("A day").tag(1); Text("A week").tag(7); Text("A month").tag(30); Text("A year").tag(365); Text("Ever").tag(0) }
                Picker("At most", selection: $prefs.clipboard.keepCount) { ForEach([100, 250, 500, 1000], id: \.self) { Text("\($0) copies").tag($0) } }
            }
            Section {
                ForEach(prefs.clipboard.excluded, id: \.self) { id in
                    HStack { Text(name(id)); Spacer(); IconButton(title: "Record this app again", symbol: "minus") { prefs.clipboard.excluded.removeAll { $0 == id } } }
                }
                Button("Add an App…") { AppPicker.pick { url in if let id = Bundle(url: url)?.bundleIdentifier, !prefs.clipboard.excluded.contains(id) { prefs.clipboard.excluded.append(id) } } }
            } header: { Text("Never record") } footer: { Text("Anything an app marks as private is skipped too. Card numbers, keys and one-time codes are hidden, never saved, and forgotten after ten minutes.") }
            Section {
                Button("Clear the Last Hour") { ClipHistory.shared.clear(since: Date().addingTimeInterval(-3600)) }
                Button("Clear History…", role: .destructive) { confirming = true }
                    .confirmationDialog("Clear your clipboard history?", isPresented: $confirming) { Button("Clear History", role: .destructive) { ClipHistory.shared.clear(since: nil) } } message: { Text("Pinned copies stay. You can’t undo this.") }
            } footer: { Text("Your history is encrypted on this Mac, with its key in your keychain.") }
        }
        .formStyle(.grouped)
    }
    private func name(_ id: String) -> String { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path) } ?? ClipboardPrefs.names[id] ?? id }
}

@MainActor
enum AppPicker {
    static func pick(_ done: (URL) -> Void) {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        if p.runModal() == .OK, let u = p.url { done(u) }
    }
}

private struct TilesPage: View {
    @Bindable private var prefs = Prefs.shared
    private var rival: String? {
        let rivals = ["com.knollsoft.Rectangle", "com.knollsoft.Hookshot", "com.crowdcafe.windowmagnet"]
        return NSWorkspace.shared.runningApplications.first { rivals.contains($0.bundleIdentifier ?? "") }?.localizedName
    }
    var body: some View {
        Form {
            ModuleHeader(id: .tiles)
            if let rival { Section { SwiftUI.Label("\(rival) is open and uses many of the same shortcuts. Quit it, or both will move your windows.", systemImage: "exclamationmark.triangle") } }
            Section {
                Toggle("Drag a window to a screen edge to snap it", isOn: $prefs.tiles.dragToSnap)
                Toggle(isOn: $prefs.tiles.takeOverMacTiling) { Text("Turn off macOS’s own edge tiling meanwhile"); Text("Your setting comes back when you quit Sill.") }.disabled(!prefs.tiles.dragToSnap)
                Toggle(isOn: $prefs.tiles.cycle) { Text("Press again for more sizes"); Text("A half, then two thirds, then a third.") }
                Toggle("Glide windows into place", isOn: $prefs.tiles.glide)
                Slider(value: $prefs.tiles.gap, in: 0...24, step: 2) { Text("Gap between windows") }
            }
            Section("Shortcuts") { LabeledContent("Size grid") { ComboField(combo: $prefs.tiles.gridShortcut) } }
            ForEach(Snap.groups, id: \.0) { group, snaps in
                Section(group) { ForEach(snaps) { s in LabeledContent { ComboField(combo: Binding(get: { prefs.tiles.shortcuts[s] }, set: { prefs.tiles.shortcuts[s] = $0 })) } label: { HStack { SnapIcon(snap: s); Text(s.title) } } } }
            }
            Section { Button("Restore Default Shortcuts") { prefs.tiles.shortcuts = Snap.defaultShortcuts } }
        }
        .formStyle(.grouped)
    }
}

struct SnapIcon: View {
    var snap: Snap
    var body: some View {
        let area = CGRect(x: 0, y: 0, width: 24, height: 16)
        let r = snap.rect(in: area, from: CGRect(x: 6, y: 4, width: 12, height: 8)) ?? CGRect(x: 6, y: 4, width: 12, height: 8)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).stroke(.secondary.opacity(0.6), lineWidth: 1)
            RoundedRectangle(cornerRadius: 2).fill(Color.sill).frame(width: max(2, r.width - 3), height: max(2, r.height - 3)).offset(x: r.minX + 1.5, y: r.minY + 1.5)
        }
        .frame(width: 24, height: 16).accessibilityHidden(true)
    }
}

/// Click, then press the shortcut. Esc cancels and Delete clears it.
struct ComboField: View {
    @Binding var combo: KeyCombo?
    @State private var monitor: Any?
    var body: some View {
        Button(monitor != nil ? "Press keys…" : combo?.label ?? "None") { monitor == nil ? record() : stop() }
            .buttonStyle(.bordered).foregroundStyle(monitor != nil ? AnyShapeStyle(Color.sill) : combo == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .onDisappear { stop() }
    }
    private func record() {
        // Let the current shortcuts rest, or macOS would act on them instead of passing them here.
        HotKeys.shared.clear("tiles")
        HotKeys.shared.clear("clipboard")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let plain = e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            if e.keyCode == 53, plain { stop() }
            else if e.keyCode == 51, plain { combo = nil; stop() }
            else if let c = KeyCombo(event: e) { combo = c; stop() }
            else { NSSound.beep() }
            return nil
        }
    }
    private func stop() {
        guard let m = monitor else { return }
        NSEvent.removeMonitor(m)
        monitor = nil
        Modules.shared.apply()
    }
}

private struct MenuBarPage: View {
    @Bindable private var prefs = Prefs.shared
    private let groups: [(String, [MenuBarItem])] = [("Your Mac", [.overview, .cpu, .memory, .temperature, .disk, .network, .battery, .uptime]), ("Your code", [.git, .servers, .ai]),
                                                     ("Your day", [.nowPlaying, .timers, .date, .keepAwake, .todos, .note, .colors, .appearance])]
    var body: some View {
        Form {
            ModuleHeader(id: .menubar)
            ForEach(groups, id: \.0) { name, items in
                Section(name) {
                    ForEach(items.filter(ThisMac.offers)) { i in
                        HStack {
                            Toggle(isOn: Binding(get: { prefs.menubar.items.contains(i) }, set: { on in
                                if on { prefs.menubar.items.append(i) } else { prefs.menubar.items.removeAll { $0 == i } }
                            })) { SwiftUI.Label { Text(i.title); Text(i.detail).font(.callout).foregroundStyle(.secondary) } icon: { Image(systemName: i.symbol) } }
                            if !i.styles.isEmpty, prefs.menubar.items.contains(i) {
                                Picker("Show", selection: Binding(get: { prefs.menubar.styles[i] ?? i.defaultStyle }, set: { prefs.menubar.styles[i] = $0 })) { ForEach(i.styles, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
                            }
                        }
                    }
                }
            }
            Section("Git repositories") {
                ForEach(prefs.menubar.repos, id: \.self) { r in HStack { Text(r).truncationMode(.head).lineLimit(1); Spacer(); IconButton(title: "Remove", symbol: "minus") { prefs.menubar.repos.removeAll { $0 == r } } } }
                Button("Add Repository…") { RepoPicker.add() }
            }
        }
        .formStyle(.grouped)
    }
}

private struct TrackpadPage: View {
    @Bindable private var prefs = Prefs.shared
    @State private var chosen: UUID?
    @State private var teaching = false
    private var index: Int { prefs.trackpad.layouts.firstIndex { $0.id == chosen } ?? 0 }

    var body: some View {
        Form {
            ModuleHeader(id: .trackpad)
            if TrackpadController.countTrackpads() == 0 {
                Section { SwiftUI.Label { Text("No trackpad here yet"); Text("Connect a Magic Trackpad and this starts working by itself.").font(.callout).foregroundStyle(.secondary) } icon: { Image(systemName: "rectangle.dashed") } }
            }
            Section {
                Picker("Hold this key", selection: $prefs.trackpad.key) { ForEach(HoldKey.allCases) { Text($0.title).tag($0) } }
                Toggle("Tick in the trackpad", isOn: $prefs.trackpad.haptics)
                Toggle("Show the pad on screen", isOn: $prefs.trackpad.indicator)
            } footer: { Text("While the key is down: slide an edge, tap along the top, or draw in the middle with one finger. Two fingers always stay the Mac’s.") }
            Section("Layout") {
                HStack {
                    Picker("For", selection: Binding(get: { prefs.trackpad.layouts[index].id }, set: { chosen = $0 })) { ForEach(prefs.trackpad.layouts) { Text($0.name).tag($0.id) } }
                    Button("Add an App…") {
                        AppPicker.pick { url in
                            guard let id = Bundle(url: url)?.bundleIdentifier, !prefs.trackpad.layouts.contains(where: { $0.app == id }) else { return }
                            var l = prefs.trackpad.layouts[0]
                            l.id = UUID(); l.app = id; l.name = url.deletingPathExtension().lastPathComponent
                            prefs.trackpad.layouts.append(l)
                            chosen = l.id
                        }
                    }
                    if prefs.trackpad.layouts[index].app != nil { Button("Remove") { prefs.trackpad.layouts.remove(at: index); chosen = nil } }
                }
                Picker("Left edge", selection: $prefs.trackpad.layouts[index].left) { sliders }
                Picker("Right edge", selection: $prefs.trackpad.layouts[index].right) { sliders }
                Picker("Bottom edge", selection: $prefs.trackpad.layouts[index].bottom) { sliders }
            }
            Section("Buttons along the top") {
                ForEach(Array(prefs.trackpad.layouts[index].buttons.enumerated()), id: \.offset) { i, _ in
                    HStack {
                        ActionPicker(title: "Button \(i + 1)", action: Binding(get: { let b = prefs.trackpad.layouts[index].buttons; return b.indices.contains(i) ? b[i] : .none },
                                                                             set: { if prefs.trackpad.layouts[index].buttons.indices.contains(i) { prefs.trackpad.layouts[index].buttons[i] = $0 } }))
                        IconButton(title: "Remove", symbol: "minus") { prefs.trackpad.layouts[index].buttons.remove(at: i) }
                    }
                }
                if prefs.trackpad.layouts[index].buttons.count < 8 { Button("Add a Button") { prefs.trackpad.layouts[index].buttons.append(.playPause) } }
            }
            Section("Shapes") {
                ForEach(prefs.trackpad.layouts[index].shapes) { s in
                    HStack {
                        ShapeIcon(points: s.samples.first ?? [])
                        ActionPicker(title: s.name, action: Binding(get: { prefs.trackpad.layouts[index].shapes.first { $0.id == s.id }?.action ?? .none },
                                                                   set: { a in if let k = prefs.trackpad.layouts[index].shapes.firstIndex(where: { $0.id == s.id }) { prefs.trackpad.layouts[index].shapes[k].action = a } }))
                        IconButton(title: "Remove", symbol: "minus") { prefs.trackpad.layouts[index].shapes.removeAll { $0.id == s.id } }
                    }
                }
                Button("Teach a Shape…") { teaching = true }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $teaching) { TeachShape(known: prefs.trackpad.layouts[index].shapes) { prefs.trackpad.layouts[index].shapes.append($0) } }
    }
    private var sliders: some View { ForEach(SliderKind.allCases) { Text($0.title).tag($0) } }
}

struct ShapeIcon: View {
    var points: [CGPoint]
    var body: some View {
        Canvas { ctx, size in
            guard let n = StrokeMatcher.normal(points) else { return }
            var p = Path()
            p.addLines(n.points.map { CGPoint(x: size.width / 2 + $0.x * size.width * 0.8, y: size.height / 2 - $0.y * size.height * 0.8) })
            ctx.stroke(p, with: .color(.sill), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 26, height: 26).accessibilityHidden(true)
    }
}

struct ActionPicker: View {
    var title: String
    @Binding var action: PadAction
    @State private var asking = false
    @State private var name = ""
    @State private var keys: KeyCombo?

    var body: some View {
        LabeledContent(title) {
            HStack {
                if case .keys = action { ComboField(combo: Binding(get: { if case .keys(let k) = action { k } else { nil } }, set: { if let k = $0 { action = .keys(k) } })) }
                Menu {
                    ForEach(PadAction.simple, id: \.self) { a in Button(a.title, systemImage: a.symbol) { action = a } }
                    Divider()
                    Menu("Place the window") { ForEach(Snap.allCases) { s in Button(s.title) { action = .snap(s) } } }
                    Button("Press keys…") { action = .keys(KeyCombo(code: 17, command: true)) }
                    Button("Open an app…") { AppPicker.pick { action = .app($0.path) } }
                    Button("Run a shortcut…") { asking = true }
                } label: { if case .keys = action { Text("Press keys") } else { SwiftUI.Label(action.title, systemImage: action.symbol) } }
                .fixedSize()
            }
        }
        .alert("Run which shortcut?", isPresented: $asking) {
            TextField("Its name in the Shortcuts app", text: $name)
            Button("Use It") { if !name.isEmpty { action = .shortcut(name) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Draw the same shape three times and choose what it does.
private struct TeachShape: View {
    var known: [PadShape]
    var save: (PadShape) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var action = PadAction.missionControl
    @State private var samples: [[CGPoint]] = []
    @State private var live: [CGPoint] = []
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(samples.count < 3 ? "Draw your shape, \(3 - samples.count) more" : "Got it").font(.system(size: 17, weight: .semibold))
            Canvas { ctx, size in
                func draw(_ s: [CGPoint], _ o: Double) { var p = Path(); p.addLines(s.map { CGPoint(x: $0.x * size.height, y: (1 - $0.y) * size.height) }); ctx.stroke(p, with: .color(.sill.opacity(o)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)) }
                samples.forEach { draw($0, 0.3) }
                draw(live, 1)
            }
            .frame(width: 380, height: 230).background(.primary.opacity(0.06), in: .rect(cornerRadius: 16))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { live.append(CGPoint(x: $0.location.x / 230, y: 1 - $0.location.y / 230)) }
                .onEnded { _ in take(); live = [] })
            Text(note ?? "One stroke, drawn by clicking and dragging. Any size works.").font(.callout).foregroundStyle(note == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.sill))
            TextField("Name", text: $name)
            ActionPicker(title: "It does", action: $action)
            HStack { Button("Start Over") { samples = []; note = nil }.disabled(samples.isEmpty); Spacer(); Button("Cancel", role: .cancel) { dismiss() }
                Button("Save") { save(PadShape(name: name.isEmpty ? "My shape" : name, samples: samples, action: action)); dismiss() }.keyboardShortcut(.defaultAction).disabled(samples.count < 3) }
        }
        .padding(22).frame(width: 424)
    }

    private func take() {
        guard samples.count < 3 else { return }
        guard StrokeMatcher.length(live) > 0.25, let n = StrokeMatcher.normal(live) else { note = "That was too short. Try a bigger one."; return }
        if let c = StrokeMatcher.clash(live, in: known) { note = "That’s too close to \(c.name). Try another shape."; return }
        if let first = samples.first.flatMap(StrokeMatcher.normal), StrokeMatcher.distance(n, first) > StrokeMatcher.accept { note = "That one looks different from the first. Draw the same shape again."; return }
        note = nil
        samples.append(live)
    }
}
