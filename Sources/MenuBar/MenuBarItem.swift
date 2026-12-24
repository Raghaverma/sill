import AppKit

enum MenuBarItem: String, Codable, CaseIterable, Identifiable {
    case overview, cpu, memory, temperature, disk, network, battery, uptime
    case git, servers, ai
    case nowPlaying, timers, date, keepAwake, todos, note, colors, appearance
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"; case .cpu: "Processor"; case .memory: "Memory"; case .temperature: "Temperature"; case .disk: "Free Space"; case .network: "Network"; case .battery: "Battery"; case .uptime: "Uptime"
        case .git: "Git"; case .servers: "Dev Servers"; case .ai: "AI Usage"; case .nowPlaying: "Now Playing"; case .timers: "Timers"; case .date: "Date"; case .keepAwake: "Keep Awake"
        case .todos: "To-Dos"; case .note: "Note"; case .colors: "Color Picker"; case .appearance: "Light or Dark"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "chart.bar.fill"; case .cpu: "cpu"; case .memory: "memorychip"; case .temperature: "thermometer.medium"; case .disk: "internaldrive"; case .network: "arrow.up.arrow.down"; case .battery: "battery.75percent"; case .uptime: "clock.arrow.circlepath"
        case .git: "arrow.triangle.branch"; case .servers: "server.rack"; case .ai: "sparkles"; case .nowPlaying: "music.note"; case .timers: "timer"; case .date: "calendar"; case .keepAwake: "cup.and.saucer"
        case .todos: "checklist"; case .note: "note.text"; case .colors: "eyedropper"; case .appearance: "circle.lefthalf.filled"
        }
    }
    var detail: String {
        switch self {
        case .overview: "Processor, memory and disk as three small bars"; case .cpu: "How hard your Mac is working"; case .memory: "How much is in use"; case .temperature: "The processor’s, and the graphics’ when you click"; case .disk: "What’s left on your startup disk"
        case .network: "Download and upload speeds"; case .battery: "Its charge, and the time left when you click"; case .uptime: "How long since your Mac started"
        case .git: "Branch and changes of the repositories you add"; case .servers: "Servers you’re running, by port"; case .ai: "The Claude limit closest to running out"; case .nowPlaying: "The song, with controls when you click"
        case .timers: "Counting down, the same timers as the island"; case .date: "Click for the month"; case .keepAwake: "Click to stop your Mac from sleeping"
        case .todos: "How many are still open"; case .note: "The same note as the island"; case .colors: "Pick any colour on screen and copy it"; case .appearance: "Click to switch"
        }
    }
    /// A few letters to set above the figure, for items that are one. Beside a notch there's room for little more.
    var shortName: String? {
        switch self {
        case .cpu: "CPU"; case .memory: "RAM"; case .temperature: "TEMP"; case .disk: "DISK"; case .network: "NET"; case .battery: "BAT"; case .ai: "AI"
        default: nil
        }
    }
    var styles: [MenuBarStyle] { shortName == nil ? [] : hasGraph ? MenuBarStyle.allCases : [.compact, .figure] }
    var defaultStyle: MenuBarStyle { shortName == nil ? .figure : .compact }
    /// Only figures that change by the minute have a graph worth drawing.
    var hasGraph: Bool { self == .cpu || self == .memory || self == .network }
    var needsMonitor: Bool { [.overview, .cpu, .memory, .disk, .network].contains(self) }
}

enum MenuBarStyle: String, Codable, CaseIterable {
    case compact, figure, graph, both
    var title: String { switch self { case .compact: "Compact"; case .figure: "Symbol and figure"; case .graph: "Graph"; case .both: "Graph and figure" } }
}
