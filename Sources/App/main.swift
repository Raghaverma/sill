import AppKit

MainActor.assumeIsolated {
    #if DEBUG
    if let i = CommandLine.arguments.firstIndex(of: "--snapshots"), CommandLine.arguments.count > i + 1 {
        Snapshots.run(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    if let i = CommandLine.arguments.firstIndex(of: "--pictures"), CommandLine.arguments.count > i + 1 { Pictures.run(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    if let i = CommandLine.arguments.firstIndex(of: "--selftest") { SelfTest.run(CommandLine.arguments.dropFirst(i + 1).first ?? "windows") }
    if CommandLine.arguments.contains("--ask") { SelfTest.ask() }
    #endif
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
