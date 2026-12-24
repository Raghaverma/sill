import AppKit

/// Runs a command off the main thread and hands back what it printed. Nil if it failed or took too long.
enum Shell {
    static func run(_ path: String, _ args: [String], env: [String: String] = [:], in folder: URL? = nil, timeout: Double = 8) async -> String? {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .utility).async {
                let p = Process(), out = Pipe()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                p.standardInput = FileHandle.nullDevice
                p.currentDirectoryURL = folder
                do { try p.run() } catch { c.resume(returning: nil); return }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                c.resume(returning: p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil)
            }
        }
    }
}

struct GitState: Identifiable, Equatable {
    var id: String { path }
    var path: String
    var branch = ""
    var changes = 0
    var ahead = 0
    var behind = 0
    var failed = false
    var name: String { URL(fileURLWithPath: path).lastPathComponent }

    /// Reads `git status --porcelain=v2 --branch`.
    static func parse(_ s: String, path: String) -> GitState {
        var g = GitState(path: path)
        for line in s.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") { g.branch = String(line.dropFirst(14)) }
            else if line.hasPrefix("# branch.ab ") {
                let p = line.dropFirst(12).split(separator: " ")
                if p.count == 2 { g.ahead = Int(p[0].dropFirst()) ?? 0; g.behind = Int(p[1].dropFirst()) ?? 0 }
            } else if !line.hasPrefix("#") { g.changes += 1 }
        }
        return g
    }
}

struct DevServer: Identifiable, Equatable {
    var id: Int { port }
    var port: Int
    var name: String
    var pid: Int32

    /// Reads `lsof -F pcn`: p is the process, c its name, n each address it listens on.
    /// Ports from 49152 up are handed out by the system for programs talking to themselves, so they're left out.
    static func parse(_ s: String, keep: (Int32) -> Bool) -> [DevServer] {
        var pid: Int32 = 0, name = "", out: [Int: DevServer] = [:]
        for line in s.split(separator: "\n") {
            let v = String(line.dropFirst())
            switch line.first {
            case "p": pid = Int32(v) ?? 0
            case "c": name = v
            case "n": if let port = v.split(separator: ":").last.flatMap({ Int($0) }), (1024..<49152).contains(port), keep(pid), out[port] == nil { out[port] = DevServer(port: port, name: name, pid: pid) }
            default: break
            }
        }
        return out.values.sorted { $0.port < $1.port }
    }

    /// Leaves out macOS's own services and installed apps, so what's left is what you started.
    static func isYours(_ pid: Int32) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let path = String(cString: buffer)
        return !["/System/", "/usr/libexec/", "/usr/sbin/", "/Applications/", "/Library/"].contains { path.hasPrefix($0) } && !path.contains("/Library/Application Support/") && !path.contains(".app/Contents/") || path.contains("/Developer/")
    }
}

@MainActor @Observable
final class DevTools {
    static let shared = DevTools()
    private(set) var repos: [GitState] = []
    private(set) var servers: [DevServer] = []
    @ObservationIgnored private var busy: Set<String> = []

    func readGit() {
        guard busy.insert("git").inserted else { return }
        let paths = Prefs.shared.menubar.repos
        Task {
            var out: [GitState] = []
            for p in paths {
                // Without this, reading would lock the index and get in the way of your own git commands.
                let s = await Shell.run("/usr/bin/git", ["-C", p, "status", "--porcelain=v2", "--branch"], env: ["GIT_OPTIONAL_LOCKS": "0"])
                out.append(s.map { GitState.parse($0, path: p) } ?? GitState(path: p, failed: true))
            }
            if out != repos { repos = out }
            busy.remove("git")
        }
    }

    func readServers() {
        guard busy.insert("servers").inserted else { return }
        Task {
            let s = await Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-u", "\(getuid())", "-F", "pcn"])
            let new = DevServer.parse(s ?? "", keep: DevServer.isYours)
            if new != servers { servers = new }
            busy.remove("servers")
        }
    }

    func fake() {
        repos = [GitState(path: "/x/garden-notes", branch: "main", changes: 3, ahead: 2, behind: 0), GitState(path: "/x/recipes-api", branch: "search", changes: 0, ahead: 0, behind: 1)]
        servers = [DevServer(port: 3000, name: "node", pid: 1), DevServer(port: 8000, name: "python3.13", pid: 2)]
    }
}
