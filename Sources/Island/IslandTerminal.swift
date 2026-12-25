import AppKit
import SwiftTerm

/// The shell in the island. It starts the first time its tab opens and keeps running while the island is closed.
@MainActor @Observable
final class IslandTerminal {
    static let shared = IslandTerminal()
    static let size = CGSize(width: 612, height: 296)

    private(set) var view: NSView?
    private(set) var hasEnded = false
    @ObservationIgnored private var wantsKeyboard = false
    private var shell: ShellView? { view as? ShellView }

    /// Starts the user's own login shell. Tests give another command.
    func start(_ command: [String]? = nil) {
        end()
        hasEnded = false
        let v = ShellView(frame: CGRect(origin: .zero, size: Self.size), font: Self.font, options: TerminalOptions(cursorStyle: .steadyBar, scrollback: 2000))
        v.setUp()
        view = v
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if let command {
            v.startProcess(executable: command[0], args: Array(command.dropFirst()), environment: Self.environment, currentDirectory: home)
        } else {
            let path = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_shell) } ?? "/bin/zsh"
            // The dash is how a shell knows it's a login shell, so it reads the same files as in Terminal.
            v.startProcess(executable: path, environment: Self.environment, execName: "-" + (path as NSString).lastPathComponent, currentDirectory: home)
        }
    }

    func end() {
        guard let shell else { return }
        // Interactive shells ignore a polite request to stop, but they do leave when their terminal hangs up.
        if shell.process.running, shell.process.shellPid > 0 { kill(shell.process.shellPid, SIGHUP) }
        shell.terminate()
        shell.removeFromSuperview()
        view = nil
    }

    /// What you type goes to the terminal from now on, or as soon as it's on screen.
    func takeKeyboard() { wantsKeyboard = true; arrived() }

    fileprivate func arrived() {
        guard wantsKeyboard, let view, let window = view.window else { return }
        wantsKeyboard = false
        window.makeKey()
        window.makeFirstResponder(view)
    }

    fileprivate func ended(_ v: NSView) { if v === view { hasEnded = true } }

    /// Something is running in it, or somebody used it lately. Restarting Sill would lose that.
    var isInUse: Bool {
        guard let shell, !hasEnded, shell.process.running else { return false }
        var child = [pid_t](repeating: 0, count: 8)
        return proc_listchildpids(shell.process.shellPid, &child, Int32(MemoryLayout<pid_t>.stride * child.count)) > 0 || Date().timeIntervalSince(lastShown) < 3600
    }
    @ObservationIgnored fileprivate(set) var lastShown = Date.distantPast

    /// For tests: types as if at the keyboard, and counts the programs that asked for the clipboard.
    func type(_ s: String) { shell?.send(txt: s) }
    var refusedReads: Int { shell?.gate?.refused ?? 0 }
    /// What's on screen, for tests.
    var text: String { shell.map { String(decoding: $0.getBufferAsData(), as: UTF8.self) } ?? "" }

    /// Prompts often use symbols only a Nerd Font has, so use one if it's installed.
    private static let font: NSFont = {
        let families = NSFontManager.shared.availableFontFamilies
        let family = families.first { $0.hasSuffix("Nerd Font Mono") } ?? families.first { $0.hasSuffix("Nerd Font") }
        return family.flatMap { NSFontManager.shared.font(withFamily: $0, traits: [], weight: 5, size: 12) } ?? .monospacedSystemFont(ofSize: 12, weight: .regular)
    }()

    private static var environment: [String] {
        var e = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("XPC_") && !$0.key.hasPrefix("SILL_") && $0.key != "__CFBundleIdentifier" }
        e["TERM"] = "xterm-256color"
        e["COLORTERM"] = "truecolor"
        e["TERM_PROGRAM"] = "Sill"
        let here = Locale.current.identifier(.icu).prefix { $0 != "@" } + ".UTF-8"
        e["LANG"] = e["LANG"] ?? (FileManager.default.fileExists(atPath: "/usr/share/locale/\(here)") ? String(here) : "en_US.UTF-8")
        return e.map { "\($0.key)=\($0.value)" }
    }
}

private final class ShellView: LocalProcessTerminalView {
    private(set) var gate: ClipboardGate?
    private let watcher = ShellWatcher()

    func setUp() {
        let gate = ClipboardGate(self)
        self.gate = gate
        terminalDelegate = gate
        processDelegate = watcher
        nativeBackgroundColor = .black
        nativeForegroundColor = NSColor(white: 0.9, alpha: 1)
        caretColor = NSColor(srgbRed: 0.95, green: 0.60, blue: 0.20, alpha: 1)
        selectedTextBackgroundColor = NSColor(white: 1, alpha: 0.24)
        installColors(Self.palette.map(Self.color))
    }

    /// Black, red, green, yellow, blue, magenta, cyan and white, then the same brighter. The usual dark blue can't be read on black.
    private static let palette: [UInt32] = [0x3a3a3c, 0xff6b62, 0x7ed492, 0xf0bf63, 0x74aeff, 0xd6a0f2, 0x74d3d9, 0xd8d8dc,
                                            0x86868b, 0xff8f87, 0xa0e6b0, 0xffd68f, 0x9cc6ff, 0xe6bffa, 0x9ce5ea, 0xffffff]
    private static func color(_ hex: UInt32) -> SwiftTerm.Color {
        let r = UInt16(hex >> 16 & 255), g = UInt16(hex >> 8 & 255), b = UInt16(hex & 255)
        return SwiftTerm.Color(red8: r, green8: g, blue8: b)
    }

    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        IslandTerminal.shared.lastShown = Date()
        IslandTerminal.shared.arrived()
    }
}

/// Stands between the shell and its view, and changes one thing: the terminal never hands over your clipboard when it's asked to.
/// Otherwise a server you connect to could read it without you noticing. Pasting yourself still works.
@MainActor
private final class ClipboardGate: @MainActor TerminalViewDelegate {
    private unowned let shell: LocalProcessTerminalView
    init(_ shell: LocalProcessTerminalView) { self.shell = shell }

    private(set) var refused = 0
    func clipboardRead(source: TerminalView) -> Data? { refused += 1; return nil }

    func clipboardCopy(source: TerminalView, content: Data) { shell.clipboardCopy(source: source, content: content) }
    func send(source: TerminalView, data: ArraySlice<UInt8>) { shell.send(source: source, data: data) }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) { shell.sizeChanged(source: source, newCols: newCols, newRows: newRows) }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) { shell.requestOpenLink(source: source, request: request) }
}

@MainActor
private final class ShellWatcher: @MainActor LocalProcessTerminalViewDelegate {
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) { IslandTerminal.shared.ended(source) }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) { IslandTerminal.shared.ended(source) }
}
