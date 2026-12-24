import AppKit
import IOKit.pwr_mgt

struct Todo: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var done = false
}

/// What every module shares: one note, one to-do list, one shelf, one set of colours.
@MainActor @Observable
final class SharedStore {
    static let shared = SharedStore()

    var note: String { didSet { Disk.save(note, to: "note.json") } }
    var todos: [Todo] { didSet { Disk.save(todos, to: "todos.json") } }
    var shelf: [URL] { didSet { Disk.save(shelf, to: "shelf.json") } }
    var colors: [String] { didSet { Disk.save(colors, to: "colors.json") } }

    private init() {
        note = Disk.load(String.self, from: "note.json") ?? ""
        todos = Disk.load([Todo].self, from: "todos.json") ?? []
        shelf = (Disk.load([URL].self, from: "shelf.json") ?? [])
        colors = Disk.load([String].self, from: "colors.json") ?? []
    }

    var openTodos: Int { todos.filter { !$0.done }.count }

    /// The shelf points at files where they are. It never copies or moves them.
    func addToShelf(_ urls: [URL]) {
        for url in urls where url.isFileURL && !shelf.contains(url) { shelf.insert(url, at: 0) }
    }

    func addColor(_ hex: String) {
        colors.removeAll { $0 == hex }
        colors.insert(hex, at: 0)
        if colors.count > 12 { colors.removeLast(colors.count - 12) }
    }
}

@MainActor @Observable
final class KeepAwake {
    static let shared = KeepAwake()
    private(set) var isOn = false
    @ObservationIgnored private var assertion: IOPMAssertionID = 0

    func toggle() { isOn ? off() : on() }

    func on() {
        guard !isOn else { return }
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn), "Sill Keep Awake" as CFString, &assertion)
        isOn = result == kIOReturnSuccess
    }

    func off() {
        guard isOn else { return }
        IOPMAssertionRelease(assertion)
        isOn = false
    }
}
