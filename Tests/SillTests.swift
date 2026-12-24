import XCTest
@testable import Sill

final class SnapTests: XCTestCase {
    let area = CGRect(x: 0, y: 38, width: 1711, height: 1069)
    let w = CGRect(x: 200, y: 200, width: 800, height: 600)

    func testNeighboursMeetWithNoGapOrOverlap() {
        for set in [[Snap.leftHalf, .rightHalf], [.firstThird, .centerThird, .lastThird], [.firstFourth, .secondFourth, .thirdFourth, .lastFourth]] {
            let r = set.map { $0.rect(in: area, from: w)! }
            XCTAssertEqual(r.first!.minX, area.minX); XCTAssertEqual(r.last!.maxX, area.maxX)
            for (a, b) in zip(r, r.dropFirst()) { XCTAssertEqual(a.maxX, b.minX) }
        }
        XCTAssertEqual(Snap.topLeft.rect(in: area, from: w)!.maxY, Snap.bottomLeft.rect(in: area, from: w)!.minY)
    }

    func testCycleKeepsItsEdge() {
        let widths = (0..<4).map { Snap.rightHalf.rect(in: area, from: w, step: $0)! }
        XCTAssertTrue(widths.allSatisfy { $0.maxX == area.maxX })
        XCTAssertGreaterThan(widths[1].width, widths[0].width); XCTAssertLessThan(widths[2].width, widths[0].width); XCTAssertEqual(widths[3], widths[0])
        XCTAssertEqual(Snap.bottomHalf.rect(in: area, from: w, step: 1)!.maxY, area.maxY)
    }

    func testEverySnapStaysOnScreen() {
        for s in Snap.allCases { for gap in [0, 10] as [CGFloat] { if let r = s.rect(in: area, from: w, gap: gap) { XCTAssertTrue(area.insetBy(dx: -0.5, dy: -0.5).contains(r), "\(s) \(r)") } } }
        XCTAssertEqual(Snap.allCases.count, 42)
        XCTAssertEqual(Set(Snap.groups.flatMap(\.1)), Set(Snap.allCases))
    }

    func testGapIsEvenBetweenWindows() {
        let l = Snap.leftHalf.rect(in: area, from: w, gap: 12)!, r = Snap.rightHalf.rect(in: area, from: w, gap: 12)!
        XCTAssertEqual(r.minX - l.maxX, 12); XCTAssertEqual(l.minX - area.minX, 12); XCTAssertEqual(area.maxX - r.maxX, 12)
    }

    func testEdges() {
        let s = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(Snap.edge(CGPoint(x: 0, y: 450), in: s), .leftHalf); XCTAssertEqual(Snap.edge(CGPoint(x: 1439, y: 450), in: s), .rightHalf)
        XCTAssertEqual(Snap.edge(CGPoint(x: 700, y: 0), in: s), .maximize); XCTAssertEqual(Snap.edge(CGPoint(x: 2, y: 3), in: s), .topLeft)
        XCTAssertEqual(Snap.edge(CGPoint(x: 1439, y: 890), in: s), .bottomRight); XCTAssertEqual(Snap.edge(CGPoint(x: 720, y: 899), in: s), .centerThird)
        XCTAssertNil(Snap.edge(CGPoint(x: 700, y: 400), in: s))
    }

    func testCarryKeepsItsShare() {
        let b = CGRect(x: 1711, y: 0, width: 2560, height: 1440)
        XCTAssertEqual(Snap.carry(area, from: area, to: b), b)
        XCTAssertTrue(b.contains(Snap.carry(CGRect(x: 1500, y: 900, width: 800, height: 600), from: area, to: b)))
    }

    func testDefaultShortcutsAreUnique() { XCTAssertEqual(Set(Snap.defaultShortcuts.values).count, Snap.defaultShortcuts.count) }
}

final class ClipTests: XCTestCase {
    func testKinds() {
        XCTAssertEqual(ClipKind.of("https://example.com/a?b=1"), .link); XCTAssertEqual(ClipKind.of("#F29A33"), .color); XCTAssertEqual(ClipKind.of("#fff"), .color)
        XCTAssertEqual(ClipKind.of("Meet me at 6: bring the keys."), .text); XCTAssertEqual(ClipKind.of("func a() {\n  return 1;\n}"), .code); XCTAssertEqual(ClipKind.of("git push origin main"), .code)
        XCTAssertEqual(ClipKind.of("note: this is fine"), .text)
    }

    func testSecrets() {
        for s in ["4242 4242 4242 4242", "4111-1111-1111-1111", "ghp_abcdefghijklmnopqrstuvwxyz0123456789", "AKIAIOSFODNN7EXAMPLE", "482913", "-----BEGIN PRIVATE KEY-----\nabc"] { XCTAssertTrue(Secrets.looksSecret(s), s) }
        for s in ["4242 4242 4242 4241", "hello", "2026", "98765", "https://example.com", "+91 98765 43210"] { XCTAssertFalse(Secrets.looksSecret(s), s) }
    }

    func testSearch() {
        XCTAssertNotNil(ClipSearch.score("invit", in: "Send the invitations")); XCTAssertNotNil(ClipSearch.score("invtation", in: "Send the invitations")); XCTAssertNotNil(ClipSearch.score("inivt", in: "Send the invitations"))
        XCTAssertNotNil(ClipSearch.score("cafe", in: "Café Lune")); XCTAssertNil(ClipSearch.score("banana", in: "Send the invitations")); XCTAssertNil(ClipSearch.score("send banana", in: "Send the invitations"))
        XCTAssertGreaterThan(ClipSearch.score("hall", in: "the hall")!, ClipSearch.score("hall", in: "a challenge")!)
    }

    func testDates() {
        let now = Date(), (rest, range) = ClipSearch.dates(in: "invoice yesterday", now: now)
        XCTAssertEqual(rest, "invoice"); XCTAssertTrue(range!.contains(now.addingTimeInterval(-86400))); XCTAssertFalse(range!.contains(now))
        XCTAssertNil(ClipSearch.dates(in: "invoice").range)
    }

    func testTransforms() {
        XCTAssertEqual(Transform.cleanLink("https://a.com/x?utm_source=n&page=2&fbclid=z"), "https://a.com/x?page=2"); XCTAssertEqual(Transform.cleanLink("https://a.com/x?utm_source=n#top"), "https://a.com/x#top"); XCTAssertNil(Transform.cleanLink("https://a.com/x?page=2"))
        func run(_ n: String, _ s: String) -> String? { Transform.all.first { $0.name == n }!.run(s) }
        XCTAssertEqual(run("Sentence case", "HELLO THERE. HOW ARE YOU"), "Hello there. How are you"); XCTAssertEqual(run("Minify JSON", "{ \"b\": 1, \"a\": \"x/y\" }"), "{\"a\":\"x/y\",\"b\":1}")
        XCTAssertEqual(run("Color as RGB", "#F29A33"), "rgb(242, 154, 51)"); XCTAssertEqual(run("Color as HSL", "#FF0000"), "hsl(0 100% 50%)"); XCTAssertEqual(run("Color as OKLCH", "#FF0000"), "oklch(62.8% 0.258 29.2)"); XCTAssertEqual(run("Color as OKLCH", "#FFFFFF"), "oklch(100.0% 0.000 0.0)")
        XCTAssertEqual(run("Remove repeated lines", "a\nb\na"), "a\nb"); XCTAssertEqual(run("Base64 decode", "aGVsbG8gdGhlcmU="), "hello there"); XCTAssertNil(run("Format JSON", "hello"))
    }

    @MainActor func testPasteboardRulesAndEncryption() throws {
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-tests")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents(); board.setString("hello", forType: .string)
        XCTAssertEqual(ClipHistory.shared.read(board, from: "com.apple.Notes")?.text, "hello")
        XCTAssertNil(ClipHistory.shared.read(board, from: "com.apple.keychainaccess"), "password apps are never read")
        board.clearContents(); board.setString("hunter2", forType: .string); board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        XCTAssertNil(ClipHistory.shared.read(board, from: "com.apple.Notes"), "concealed copies are never read")
        let v = Vault(key: .init(size: .bits256)), sealed = try XCTUnwrap(v.seal(Data("private".utf8)))
        XCTAssertNil(sealed.range(of: Data("private".utf8))); XCTAssertEqual(v.open(sealed), Data("private".utf8)); XCTAssertNil(Vault(key: .init(size: .bits256)).open(sealed))
    }
}

final class KeyTests: XCTestCase {
    func testDoubleTap() {
        func run(_ e: [(Bool, Bool, Double)]) -> Bool { var d = DoubleTap(); return e.map { d.flags(held: $0.0, alone: $0.1, at: $0.2) }.contains(true) }
        XCTAssertTrue(run([(true, true, 0), (false, true, 0.08), (true, true, 0.2), (false, true, 0.28)]))
        XCTAssertFalse(run([(true, true, 0), (false, true, 0.08), (true, true, 0.9), (false, true, 0.98)]), "too slow")
        XCTAssertFalse(run([(true, true, 0), (false, true, 0.6), (true, true, 0.7), (false, true, 0.75)]), "held")
        XCTAssertFalse(run([(true, true, 0), (true, false, 0.05), (false, true, 0.1), (true, true, 0.2), (false, true, 0.25)]), "with another modifier")
        var d = DoubleTap()
        _ = d.flags(held: true, alone: true, at: 0); d.other(); _ = d.flags(held: false, alone: true, at: 0.1); _ = d.flags(held: true, alone: true, at: 0.2)
        XCTAssertFalse(d.flags(held: false, alone: true, at: 0.25), "⌘C then ⌘ isn’t a double tap")
    }

    func testHoldKeyTellsSidesApart() {
        XCTAssertTrue(HoldKey.rightCommand.isHeldAlone(.init(rawValue: 0x100010))); XCTAssertFalse(HoldKey.rightCommand.isHeldAlone(.init(rawValue: 0x100008))); XCTAssertFalse(HoldKey.rightCommand.isHeldAlone(.init(rawValue: 0x120012)))
    }
}

final class PadTests: XCTestCase {
    let layout = PadLayout.standard
    func touch(_ x: CGFloat, _ y: CGFloat, _ id: Int32 = 1) -> [PadTouch] { [PadTouch(id: id, x: x, y: y)] }

    func testSliderFollowsTheFinger() {
        var e = PadEngine()
        XCTAssertEqual(e.touches(touch(0.97, 0.3), in: layout), [])
        guard case .slide(.right, let d)? = e.touches(touch(0.97, 0.4), in: layout).first else { return XCTFail() }
        XCTAssertEqual(d, 0.1, accuracy: 0.0001)
        XCTAssertTrue(e.holdsPointer); XCTAssertTrue(e.holdsClick)
        XCTAssertNotNil(e.touches(touch(0.6, 0.5), in: layout).first, "keeps sliding once it has begun, wherever the finger goes")
        XCTAssertEqual(e.touches([], in: layout), []); XCTAssertNil(e.zone)
    }

    func testButtons() {
        var e = PadEngine()
        XCTAssertEqual(e.touches(touch(0.5, 0.95), in: layout), [.tick]); XCTAssertEqual(e.touches([], in: layout), [.press(1)])
        _ = e.touches(touch(0.2, 0.95), in: layout); XCTAssertEqual(e.touches(touch(0.8, 0.95), in: layout), [.tick]); XCTAssertEqual(e.touches([], in: layout), [.press(2)])
        _ = e.touches(touch(0.5, 0.95), in: layout); _ = e.touches(touch(0.5, 0.3), in: layout); XCTAssertEqual(e.touches([], in: layout), [], "sliding away cancels")
    }

    func testTwoFingersAreTheMacs() {
        var e = PadEngine()
        _ = e.touches(touch(0.5, 0.95), in: layout)
        XCTAssertEqual(e.touches(touch(0.5, 0.95) + touch(0.6, 0.5, 2), in: layout), []); XCTAssertFalse(e.holdsPointer)
        XCTAssertEqual(e.touches(touch(0.6, 0.5, 2), in: layout), []); XCTAssertFalse(e.holdsPointer); XCTAssertEqual(e.touches([], in: layout), [])
        XCTAssertEqual(e.touches(touch(0.5, 0.95), in: layout), [.tick], "works again after every finger is up")
    }

    func testTapInTheMiddleIsLeftAlone() {
        var e = PadEngine()
        _ = e.touches(touch(0.5, 0.5), in: layout); XCTAssertFalse(e.holdsClick); XCTAssertEqual(e.touches([], in: layout), [])
    }

    private func wobble(_ s: [CGPoint], scale: CGFloat = 1, turn: Double = 0, noise: CGFloat = 0.012, seed: Int = 1) -> [CGPoint] {
        var g = SystemSeed(state: UInt64(seed))
        let n = StrokeMatcher.normal(s)!.points
        return n.map { p in CGPoint(x: (p.x * cos(turn) - p.y * sin(turn)) * scale + CGFloat.random(in: -noise...noise, using: &g), y: (p.x * sin(turn) + p.y * cos(turn)) * scale + CGFloat.random(in: -noise...noise, using: &g)) }
    }

    func testKnownShapesAreRecognised() {
        for seed in 1...12 {
            for (name, s) in [("Circle", StrokeMatcher.circle), ("Tick", StrokeMatcher.tick), ("Z", StrokeMatcher.zed)] {
                XCTAssertEqual(StrokeMatcher.match(wobble(s, scale: 0.4 + CGFloat(seed) * 0.05, turn: Double(seed % 5 - 2) * 0.08, seed: seed), in: layout.shapes)?.name, name, "seed \(seed)")
            }
        }
        XCTAssertEqual(StrokeMatcher.match(StrokeMatcher.circle.reversed(), in: layout.shapes)?.name, "Circle", "either way round")
        let bottom = (0...40).map { let a = Double($0) / 40 * 2 * .pi + .pi; return CGPoint(x: sin(a), y: cos(a)) }
        XCTAssertEqual(StrokeMatcher.match(bottom, in: layout.shapes)?.name, "Circle", "from anywhere")
    }

    func testOtherDrawingsDoNothing() {
        let line = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.05)], up = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1)], caret = [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 1, y: 0)]
        let ell = [CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0), CGPoint(x: 0.7, y: 0)], ess = (0...40).map { (i: Int) -> CGPoint in let t = Double(i) / 40; return CGPoint(x: 0.5 + 0.35 * sin(t * 2 * .pi), y: 1 - t) }
        for (n, s) in [("line", line), ("up", up), ("caret", caret), ("L", ell), ("S", ess)] { XCTAssertNil(StrokeMatcher.match(s, in: layout.shapes), "\(n) matched \(StrokeMatcher.match(s, in: layout.shapes)?.name ?? "")") }
        XCTAssertNil(StrokeMatcher.match([CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.51, y: 0.5)], in: layout.shapes))
    }
    struct SystemSeed: RandomNumberGenerator { var state: UInt64; mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state } }
}

final class DockTests: XCTestCase {
    @MainActor func testFitsEveryScreen() {
        var p = DockPrefs(); p.widgets = DockWidget.allCases; p.iconSize = 72
        for width in [1280, 1470, 1920, 2560] as [CGFloat] {
            for n in [3, 12, 24, 36] {
                let f = DockModel.fit(p, icons: n, across: width)
                XCTAssertLessThanOrEqual(CGFloat(n) * (f.size + 6) + 40, width, "\(n) icons across \(width)"); XCTAssertLessThanOrEqual(f.size, 72); XCTAssertGreaterThanOrEqual(f.size, 18)
            }
        }
        XCTAssertEqual(DockModel.fit(DockPrefs(), icons: 8, across: 1920).size, 50, "no shrinking when there’s room")
    }

    /// Against a made-up program's settings, never the real Dock's.
    @MainActor func testTheMacsDockComesBackExactly() {
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-tests-dock")
        try? FileManager.default.removeItem(at: Disk.folder)
        let old = MacDock.domain, domain = "in.raghav.sill.tests.fakedock" as CFString
        MacDock.domain = domain; MacDock.restarts = false
        defer { MacDock.domain = old; MacDock.restarts = true; for k in ["autohide", "autohide-delay", "autohide-time-modifier"] { CFPreferencesSetAppValue(k as CFString, nil, domain) }; CFPreferencesAppSynchronize(domain) }
        func get(_ k: String) -> Any? { CFPreferencesCopyAppValue(k as CFString, domain) }
        CFPreferencesSetAppValue("autohide" as CFString, false as CFBoolean, domain); CFPreferencesSetAppValue("autohide-delay" as CFString, 0.3 as CFNumber, domain)
        MacDock.hide()
        XCTAssertTrue(MacDock.isHidden); XCTAssertEqual(get("autohide") as? Bool, true); XCTAssertEqual(get("autohide-delay") as? Double, 1000)
        MacDock.hide()
        MacDock.restore()
        XCTAssertFalse(MacDock.isHidden); XCTAssertEqual(get("autohide") as? Bool, false); XCTAssertEqual(get("autohide-delay") as? Double, 0.3); XCTAssertNil(get("autohide-time-modifier"), "a setting that wasn’t there is removed again")
    }
}

final class ReaderTests: XCTestCase {
    func testGit() {
        let g = GitState.parse("# branch.oid abc\n# branch.head main\n# branch.upstream origin/main\n# branch.ab +2 -1\n1 .M N... 100644 100644 100644 a b f.swift\n? new.txt\n", path: "/x/y")
        XCTAssertEqual(g, GitState(path: "/x/y", branch: "main", changes: 2, ahead: 2, behind: 1)); XCTAssertEqual(g.name, "y")
    }
    func testServers() {
        let s = DevServer.parse("p10\ncnode\nf20\nn*:3000\nf21\nn[::1]:3000\np11\ncpython\nf3\nn127.0.0.1:80\nn127.0.0.1:8000\np12\ncother\nn*:5000\n") { $0 != 12 }
        XCTAssertEqual(s, [DevServer(port: 3000, name: "node", pid: 10), DevServer(port: 8000, name: "python", pid: 11)])
    }
    func testTimers() {
        let now = Date(), t = RunningTimer(label: "a", length: 60, ends: now.addingTimeInterval(30), left: 60)
        XCTAssertEqual(t.remaining(at: now), 30, accuracy: 0.001); XCTAssertEqual(t.remaining(at: now + 100), 0); XCTAssertEqual(299.2.clock, "5:00"); XCTAssertEqual(3723.0.clock, "1:02:03")
    }
    @MainActor func testSettingsSurviveSaving() throws {
        func round<T: Codable & Equatable>(_ v: T) throws { XCTAssertEqual(try JSONDecoder().decode(T.self, from: JSONEncoder().encode(v)), v) }
        try round(TilesPrefs()); try round(TrackpadPrefs()); try round(DockPrefs()); try round(MenuBarPrefs(items: [.cpu], styles: [.cpu: .both], repos: ["/a"])); try round(IslandPrefs()); try round(ClipboardPrefs())
    }
    func testEveryReadingOpensItsOwnCard() {
        let cards = MenuBarItem.allCases.compactMap { k in k.card.map { (k, $0) } }
        for (i, a) in cards.enumerated() { for b in cards.dropFirst(i + 1) { XCTAssertNotEqual(a.1, b.1, "\(a.0) and \(b.0) open the same card") } }
        XCTAssertEqual([MenuBarItem.cpu, .memory, .network, .disk, .temperature, .battery].map(\.card), [.processor, .memory, .network, .disk, .temperature, .battery])
    }

    func testAppsAreAddedUpWithTheirHelpers() {
        let rows = ProcessList.parse("""
          644  71:08.06 246816 /Applications/Some Browser.app/Contents/Frameworks/Some Browser Helper (Renderer).app/Contents/MacOS/Some Browser Helper (Renderer)
            1 1:02:03.50   100 /sbin/launchd
          700   0:01.00  1024 /Applications/Some Browser.app/Contents/MacOS/Some Browser
          701   0:00.25   512 /Users/me/.local/share/claude/versions/2.1.358
          702   0:00.10     0 claude
          junk
        """)
        XCTAssertEqual(rows.map(\.pid), [644, 1, 700, 701, 702]); XCTAssertEqual(rows[0].seconds, 4268.06, accuracy: 0.001); XCTAssertEqual(rows[1].seconds, 3723.5, accuracy: 0.001); XCTAssertEqual(rows[2].memory, 1_048_576)
        let top = ProcessList.top(rows.map { ($0.path, $0.seconds) })
        XCTAssertEqual(top.map(\.name), ["Some Browser", "launchd", "claude"]); XCTAssertEqual(top[0].value, 4269.06, accuracy: 0.001); XCTAssertEqual(top[0].app, "/Applications/Some Browser.app"); XCTAssertNil(top[1].app); XCTAssertEqual(top[2].value, 0.35, accuracy: 0.001)
        XCTAssertEqual(ProcessList.owner(of: "/opt/homebrew/bin/python3.13").name, "python3.13"); XCTAssertEqual(ProcessList.top([("/a", 0), ("/b", 1)]).count, 1)
    }

    func testNetworkUseIsReadFromTheLastSample() {
        let net = ProcessList.parseNetwork(",bytes_in,bytes_out,\nold.1,999,999,\n,bytes_in,bytes_out,\nSome App.45,1000,24,\ncom.apple.WebKi.46,5,0,\nidle.47,0,0,\n")
        XCTAssertEqual(net.map(\.pid), [45, 46]); XCTAssertEqual(net.map(\.bytes), [1024, 5]); XCTAssertTrue(ProcessList.parseNetwork("").isEmpty)
    }

    func testMemoryFigures() {
        for (n, s) in [(412 * 1_048_576, "412 MB"), (1_717_986_918, "1.6 GB"), (8 * 1_073_741_824, "8 GB"), (0, "0 MB")] as [(UInt64, String)] { XCTAssertEqual(Figure.memory(n), s) }
        XCTAssertEqual(Figure.share(0.0941), "9.4%"); XCTAssertEqual(Figure.share(0.234), "23%"); XCTAssertEqual(Figure.share(0.0996), "10%")
    }

    @MainActor func testCompactItemsAreNarrowAndHoldStill() {
        SystemMonitor.shared.want("test"); defer { SystemMonitor.shared.drop("test") }
        for k in MenuBarItem.allCases where k.shortName != nil {
            let f = MenuBarFace(k, style: .compact)
            XCTAssertEqual(f.text, "", "all in one picture"); XCTAssertLessThanOrEqual(f.image?.size.width ?? 99, k == .disk ? 44 : 31, k.title)
        }
        for (n, s) in [(5_560_000_000, "5.6 GB"), (48_200_000_000, "48 GB"), (1_240_000_000_000, "1.2 TB")] as [(Int64, String)] { XCTAssertEqual(Figure.shortSize(n), s) }
        func width(_ v: String) -> CGFloat? { var f = MenuBarFace(.cpu, style: .compact); f.art = .named("CPU", v, widest: "99%"); return f.image?.size.width }
        XCTAssertEqual(width("3%"), width("100"))
        for (n, s) in [(0.0, "0K"), (212_400, "212K"), (999_900, "1.0M"), (1_840_000, "1.8M"), (42_000_000, "42M")] { XCTAssertEqual(Figure.shortSpeed(n), s) }
    }
    @MainActor func testTemperatureReadsThisMac() {
        let t = Temperature.shared
        t.want("test"); let end = Date() + 4; while t.processor == nil, Date() < end { RunLoop.main.run(until: Date() + 0.05) }; t.drop("test")
        XCTAssertGreaterThan(t.processor ?? 0, 15); XCTAssertLessThan(t.processor ?? 200, 115); XCTAssertGreaterThan(t.graphics ?? 0, 15); XCTAssertEqual(Temperature.text(61.6), "62°"); XCTAssertEqual(Temperature.text(nil), "–")
    }
    @MainActor func testTheMonitorReadsThisMac() {
        let m = SystemMonitor.shared
        m.want("test"); RunLoop.main.run(until: Date() + 2.6); m.drop("test")
        XCTAssertGreaterThan(m.memory, 0.1); XCTAssertLessThan(m.memory, 1); XCTAssertEqual(m.cores.count, ProcessInfo.processInfo.processorCount); XCTAssertGreaterThan(m.diskTotal, m.diskFree); XCTAssertGreaterThan(m.diskFree, 0)
    }
}
