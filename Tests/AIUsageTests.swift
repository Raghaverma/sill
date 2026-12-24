import XCTest
@testable import Sill

final class AIUsageTests: XCTestCase {
    private func line(_ id: String, _ time: String, model: String = "claude-opus-5-6", written: Int = 100, read: Int = 1000, type: String = "assistant", extra: String = "") -> String {
        "{\"message\":{\"model\":\"\(model)\",\"id\":\"\(id)\",\"content\":[{\"type\":\"text\",\"text\":\"private words\"}],\"usage\":{\"input_tokens\":1,\"cache_creation_input_tokens\":9,\"cache_read_input_tokens\":\(read - 10),\"output_tokens\":\(written)}},\"requestId\":\"req_\(id)\",\"type\":\"\(type)\",\"timestamp\":\"\(time)\"\(extra)}\n"
    }
    private func stamp(_ d: Date) -> String { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.string(from: d) }

    func testCountsEachReplyOnce() {
        let t = "2026-12-24T10:00:00.123Z"
        let log = line("a", t) + line("a", t) + line("a", t) + line("b", t, written: 40, read: 500)
        let (r, used) = UsageLog.replies(in: Data(log.utf8))
        XCTAssertEqual(r.map(\.totals), [.init(written: 100, read: 1000, replies: 1), .init(written: 40, read: 500, replies: 1)])
        XCTAssertEqual(used, log.utf8.count)
    }

    func testIgnoresEverythingThatIsntAReply() {
        let t = "2026-12-24T10:00:00Z"
        let log = line("err", t, extra: ",\"isApiErrorMessage\":true") + line("syn", t, model: "<synthetic>") + line("u", t, type: "user")
            + "{\"type\":\"user\",\"message\":{\"content\":\"she wrote \\\"usage\\\":{\\\"output_tokens\\\":9} and \\\"type\\\":\\\"assistant\\\"\"}}\n"
            + "{\"type\":\"user\",\"toolUseResult\":{\"usage\":{\"output_tokens\":5}},\"note\":{\"type\":\"assistant\"}}\n" + "not json \"usage\":{ \"type\":\"assistant\"\n" + line("ok", t)
        let unfinished = String(line("late", t).dropLast(20))
        let (r, used) = UsageLog.replies(in: Data((log + unfinished).utf8))
        XCTAssertEqual(r.count, 1); XCTAssertEqual(r.first?.totals.written, 100)
        XCTAssertEqual(used, log.utf8.count, "a line that’s still being written waits for next time")
        XCTAssertEqual(UsageLog.replies(in: Data(unfinished.utf8)).consumed, 0); XCTAssertTrue(UsageLog.replies(in: Data()).replies.isEmpty)
    }

    func testReadsOnlyWhatsNewAndNeverTwice() throws {
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-tests-usage")
        try? FileManager.default.removeItem(at: Disk.folder)
        let root = Disk.folder.appendingPathComponent("projects"), log = root.appendingPathComponent("-secret-project/one.jsonl")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        let now = Date(), t = stamp(now.addingTimeInterval(-60))
        func total(_ s: UsageSummary) -> Int { s.days.reduce(0) { $0 + $1.totals.written } }
        func append(_ s: String) throws { let h = try FileHandle(forWritingTo: log); try h.seekToEnd(); try h.write(contentsOf: Data(s.utf8)); try h.close() }

        try Data((line("a", t) + line("a", t)).utf8).write(to: log)
        let reader = UsageReader(root: root, keptIn: "usage.json")
        XCTAssertEqual(total(reader.update()), 100)
        XCTAssertEqual(total(reader.update()), 100, "nothing new")
        // Half a line now and the rest later, the way a log is really written.
        let next = line("b", t, written: 7)
        try append(String(next.prefix(90))); XCTAssertEqual(total(reader.update()), 100)
        try append(String(next.dropFirst(90))); XCTAssertEqual(total(reader.update()), 107)
        try append(line("old", stamp(now.addingTimeInterval(-20 * 86400)), written: 5000)); XCTAssertEqual(total(reader.update()), 107, "older than a week")
        reader.save()
        XCTAssertEqual(total(UsageReader(root: root, keptIn: "usage.json").update()), 107, "carries on after a restart")
        try FileManager.default.copyItem(at: log, to: root.appendingPathComponent("-secret-project/resumed.jsonl"))
        let again = UsageReader(root: root, keptIn: "usage.json")
        XCTAssertEqual(total(again.update()), 107, "a resumed conversation copies old replies")
        try Data(line("a", t).utf8).write(to: log); XCTAssertEqual(total(again.update()), 107, "a log that got shorter starts over")
        again.save()
        let kept = try String(contentsOf: Disk.url("usage.json"), encoding: .utf8)
        XCTAssertFalse(kept.contains("secret-project")); XCTAssertFalse(kept.contains("private words"))
    }

    func testDaysFollowTheLocalClock() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let now = UsageLog.date("2026-12-24T10:00:00Z")!
        var store = UsageStore()
        // Midnight in India is 18:30 UTC, in the middle of an hour.
        store.add(UsageLog.replies(in: Data((line("late", "2026-12-23T18:20:00Z", written: 3) + line("early", "2026-12-23T18:40:00Z", written: 50)).utf8)).replies, now: now)
        let days = store.summary(now: now, calendar: cal).days
        XCTAssertEqual(days.count, 7); XCTAssertEqual(days[5].totals.written, 3); XCTAssertEqual(days[6].totals.written, 50)
        store.forgetOld(now: now.addingTimeInterval(9 * 86400)); XCTAssertTrue(store.sums.isEmpty); XCTAssertTrue(store.counted.isEmpty)
    }

    func testModelNames() {
        for (id, name) in ["claude-opus-5-6": "Opus 5.6", "claude-fable-5-2": "Fable 5.2", "claude-3-5-sonnet-20241022": "Sonnet 3.5", "claude-sonnet-5": "Sonnet 5", "claude-opus-5-6[1m]": "Opus 5.6",
                           "us.anthropic.claude-haiku-5-5-v1:0": "Haiku 5.5", "claude-haiku-4-5@20251001": "Haiku 4.5", "something": "Something"] { XCTAssertEqual(UsageLog.name(of: id), name) }
    }

    func testLimits() throws {
        let json = """
        {"oauthAccount":{"emailAddress":"x"},"cachedUsageUtilization":{"fetchedAtMs":1798107587000,"utilization":{"five_hour":{"utilization":38,"resets_at":"2026-12-24T12:00:00+00:00"},"seven_day_opus":null,
        "limits":[{"kind":"session","percent":38,"resets_at":"2026-12-24T12:00:00+00:00"},{"kind":"weekly_all","percent":93,"resets_at":"2026-12-26T02:00:00.123456+00:00"},
        {"kind":"weekly_scoped","percent":25,"resets_at":null,"scope":{"model":{"id":null,"display_name":"Fable"}}},{"kind":"something_new","percent":1.5}]}}}
        """
        let r = try XCTUnwrap(UsageLimit.parse(Data(json.utf8)))
        XCTAssertEqual(r.limits.map(\.name), ["5-hour limit", "Weekly limit", "Weekly limit, Fable", "Something New"]); XCTAssertEqual(r.limits.map(\.used), [0.38, 0.93, 0.25, 0.015])
        XCTAssertEqual(r.asOf.timeIntervalSince1970, 1_798_107_587); XCTAssertNotNil(r.limits[1].resets, "with fractions of a second"); XCTAssertNil(r.limits[2].resets)
        XCTAssertEqual(r.limits.map(\.isNearlyUsedUp), [false, true, false, false])
        let noon = UsageLog.date("2026-12-24T12:00:00Z")!
        XCTAssertFalse(r.limits[0].hasEnded(at: noon - 1)); XCTAssertTrue(r.limits[0].hasEnded(at: noon)); XCTAssertFalse(r.limits[2].hasEnded(at: noon))
        let older = try XCTUnwrap(UsageLimit.parse(Data(#"{"cachedUsageUtilization":{"fetchedAtMs":1,"utilization":{"five_hour":{"utilization":18,"resets_at":"2026-12-24T07:00:00+00:00"},"seven_day":{"utilization":65}}}}"#.utf8)))
        XCTAssertEqual(older.limits.map(\.used), [0.18, 0.65])
        XCTAssertNil(UsageLimit.parse(Data("{}".utf8))); XCTAssertNil(UsageLimit.parse(Data("nonsense".utf8)))
    }

    func testCompactFigures() {
        for (n, s) in [(0, "0"), (999, "999"), (12_900, "12.9K"), (412_000, "412K"), (999_999, "1M"), (2_134_000, "2.1M"), (412_000_000, "412M"), (2_870_000_000, "2.9B")] { XCTAssertEqual(Figure.compact(n), s) }
    }
}

final class UpgradeTests: XCTestCase {
    private func saved(_ json: String, _ name: String) throws {
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-tests-upgrade")
        Disk.write(Data(json.utf8), to: name)
    }

    func testNewSettingsDontResetOldOnes() throws {
        try saved(#"{"dragToSnap":false,"cycle":true,"shortcuts":[]}"#, "tiles.json")
        let t = Disk.load(over: TilesPrefs(), from: "tiles.json")
        XCTAssertFalse(t.dragToSnap); XCTAssertTrue(t.glide, "missing, so the default"); XCTAssertTrue(t.shortcuts.isEmpty); XCTAssertNil(t.gridShortcut, "cleared by the user, not missing")
        try saved("broken", "tiles.json"); XCTAssertEqual(Disk.load(over: TilesPrefs(), from: "tiles.json"), TilesPrefs())
        var changed = TilesPrefs(); changed.gap = 12; changed.gridShortcut = nil; Disk.save(changed, to: "tiles.json"); XCTAssertEqual(Disk.load(over: TilesPrefs(), from: "tiles.json"), changed)
    }

    func testTabsFromTheFirstVersion() throws {
        try saved(#"{"showTimers":false,"openOnHover":true,"showSigns":true,"tabs":["home","timers","upNext","shelf","clipboard","notes","stats"],"showMusic":true}"#, "island.json")
        var p = IslandPrefs.upgraded(from: "island.json")
        XCTAssertEqual(p.tabs, IslandTab.allCases, "new tabs show up"); XCTAssertFalse(p.showTimers)
        try saved(#"{"tabs":["home","notes"]}"#, "island.json")
        p = IslandPrefs.upgraded(from: "island.json"); XCTAssertEqual(p.tabs, [.home, .notes, .terminal, .ai], "what was off stays off")
        p.hidden.append(.ai); Disk.save(p, to: "island.json"); XCTAssertEqual(IslandPrefs.upgraded(from: "island.json"), p)
    }

    func testTabsFitBesideTheNotch() {
        for notch in stride(from: 150, through: 230, by: 1) as StrideThrough<CGFloat> {
            let place = IslandPlace(hasNotch: true, notch: CGSize(width: notch, height: 32)), n = IslandTab.allCases.count
            XCTAssertLessThanOrEqual(14 + place.tabWidth(n) * CGFloat(n), (IslandPlace.openWidth - notch) / 2, "notch \(notch)"); XCTAssertGreaterThan(place.tabWidth(n), 19, "still wide enough to click")
        }
    }
}

final class TerminalTests: XCTestCase {
    @MainActor private func run(_ script: String, refused: inout Int) -> String {
        let t = IslandTerminal()
        t.start(["/bin/sh", "-c", script])
        let end = Date() + 6
        while !t.text.contains("done:"), Date() < end { RunLoop.main.run(until: Date() + 0.05) }
        RunLoop.main.run(until: Date() + 0.1)
        refused = t.refusedReads
        defer { t.end() }
        return t.text
    }
    @MainActor private func run(_ script: String) -> String { var n = 0; return run(script, refused: &n) }

    @MainActor func testRunsAShell() {
        let out = run("echo \"$TERM $TERM_PROGRAM\"; tput cols; pwd; echo done:")
        XCTAssertTrue(out.contains("xterm-256color Sill"), out); XCTAssertTrue(out.contains(FileManager.default.homeDirectoryForCurrentUser.path))
        let cols = out.split(whereSeparator: \.isNewline).compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.first ?? 0
        XCTAssertGreaterThanOrEqual(cols, 80)
    }

    /// Asks the terminal a question and counts the bytes of its answer.
    private func ask(_ question: String) -> String { "stty raw -echo min 0 time 8; printf '\(question)'; n=$(dd bs=1 count=400 2>/dev/null | wc -c | tr -d ' '); stty sane; echo \"done:$n\"" }

    /// The gate is the only place the library gets clipboard text from, so a request that reached it and got nothing back is proof, whatever is copied.
    @MainActor func testTheTerminalNeverHandsOverTheClipboard() {
        var refused = 0
        XCTAssertFalse(run(ask("\\033[c"), refused: &refused).contains("done:0"), "the terminal does answer an ordinary question"); XCTAssertEqual(refused, 0)
        XCTAssertTrue(run(ask("\\033]52;c;?\\007"), refused: &refused).contains("done:0"), "but not this one"); XCTAssertEqual(refused, 1, "and it was asked")
    }

    @MainActor func testSaysWhenTheShellEnds() {
        let t = IslandTerminal.shared
        t.start(["/bin/sh", "-c", "exit 3"])
        let end = Date() + 4; while !t.hasEnded, Date() < end { RunLoop.main.run(until: Date() + 0.05) }
        XCTAssertTrue(t.hasEnded)
        t.start(["/bin/cat"]); XCTAssertFalse(t.hasEnded); t.end(); XCTAssertNil(t.view)
    }
}
