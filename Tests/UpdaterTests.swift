import CryptoKit
import XCTest
@testable import Sill

final class UpdaterTests: XCTestCase {
    private let key = Curve25519.Signing.PrivateKey()
    private func feed(_ version: String = "9.0", url: String = "https://example.com/Sill.zip", size: Int = 5) -> Data {
        Data(#"{"version":"\#(version)","minimumSystem":"26.0","url":"\#(url)","size":\#(size),"sha256":"2CF24DBA5FB0A30E26E83B2AC5B9E29E1B161E5C1FA7425E73043362938B9824","notes":["One","Two"]}"#.utf8)
    }
    private func sign(_ d: Data, _ k: Curve25519.Signing.PrivateKey? = nil) throws -> Data { Data((try (k ?? key).signature(for: d).base64EncodedString() + "\n").utf8) }
    private func refused(_ e: UpdateError, _ run: () throws -> Release, line: UInt = #line) { XCTAssertThrowsError(try run(), line: line) { XCTAssertEqual($0 as? UpdateError, e, line: line) } }

    func testOnlyAcceptsWhatItsMakerSigned() throws {
        let f = feed(), s = try sign(f), pub = key.publicKey
        let r = try UpdateRules.read(f, signature: s, key: pub)
        XCTAssertEqual(r.version, "9.0"); XCTAssertEqual(r.notes, ["One", "Two"])
        refused(.badSignature) { try UpdateRules.read(feed("9.1"), signature: s, key: pub) }
        refused(.badSignature) { try UpdateRules.read(f + Data(" ".utf8), signature: s, key: pub) }
        refused(.badSignature) { try UpdateRules.read(f, signature: try sign(f, .init()), key: pub) }
        for junk in ["", "nonsense", "AAAA"] { refused(.badSignature) { try UpdateRules.read(f, signature: Data(junk.utf8), key: pub) } }
    }

    func testSignedNonsenseIsStillNonsense() throws {
        for f in [Data("{}".utf8), feed(url: "http://example.com/Sill.zip"), feed(url: "file:///tmp/Sill.zip"), feed(size: 0), feed(size: 900_000_000)] {
            refused(.damaged) { try UpdateRules.read(f, signature: try sign(f), key: key.publicKey) }
        }
    }

    func testVersionsCountUp() {
        for (a, b) in [("1.10", "1.9"), ("1.3.1", "1.3"), ("2", "1.99.99"), ("1.3.0", "1.2.9")] { XCTAssertTrue(UpdateRules.isNewer(a, than: b), "\(a) \(b)"); XCTAssertFalse(UpdateRules.isNewer(b, than: a), "\(b) \(a)") }
        for (a, b) in [("1.3", "1.3.0"), ("1.3", "1.3")] { XCTAssertFalse(UpdateRules.isNewer(a, than: b)); XCTAssertFalse(UpdateRules.isNewer(b, than: a)) }
        let mac = OperatingSystemVersion(majorVersion: 26, minorVersion: 6, patchVersion: 2)
        XCTAssertTrue(UpdateRules.runs("26.0", on: mac)); XCTAssertTrue(UpdateRules.runs("26.6.2", on: mac)); XCTAssertFalse(UpdateRules.runs("27.0", on: mac)); XCTAssertFalse(UpdateRules.runs("26.7", on: mac))
    }

    func testADamagedDownloadIsNoticed() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("sill-tests-download"), r = try JSONDecoder().decode(Release.self, from: feed())
        for (text, ok) in [("hello", true), ("hellO", false), ("hello!", false), ("", false)] { try Data(text.utf8).write(to: f); XCTAssertEqual(UpdateRules.matches(f, r), ok, text) }
        try FileManager.default.removeItem(at: f); XCTAssertFalse(UpdateRules.matches(f, r))
    }

    /// Against real apps, because this is what stands between a stranger's program and Sill's permissions.
    func testOnlySillsOwnSignatureCounts() {
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        XCTAssertTrue(UpdateRules.isGenuine(calculator, "anchor apple"), "the check itself works")
        XCTAssertFalse(UpdateRules.isGenuine(calculator, UpdateRules.requirement)); XCTAssertFalse(UpdateRules.isGenuine(URL(fileURLWithPath: "/nowhere.app"), UpdateRules.requirement))
        XCTAssertFalse(UpdateRules.isGenuine(Bundle.main.bundleURL, UpdateRules.requirement), "a copy built here has the right name but not the key")
        XCTAssertFalse(UpdateRules.isGenuine(calculator, "not a requirement"))
        XCTAssertEqual(Data(base64Encoded: UpdateRules.publicKey)?.count, 32)
    }

    @MainActor func testACopyYouBuiltIsLeftAlone() async {
        XCTAssertFalse(Updater.shared.isOfficial)
        await Updater.shared.check(asked: true)
        XCTAssertEqual(Updater.shared.state, .idle, "never even looks")
    }
}

/// The island on a screen without a notch.
final class GlassIslandTests: XCTestCase {
    private func place(_ bar: CGFloat) -> IslandPlace { IslandPlace(hasNotch: false, notch: CGSize(width: 0, height: bar)) }

    func testStaysInsideTheMenuBarUntilItOpensBelowIt() {
        for bar in [CGFloat(24), 30, 33, 37] {
            let p = place(bar), shut = p.size(open: false, wing: 0, capsule: 200), top = p.top(open: false, idle: false)
            XCTAssertGreaterThanOrEqual(top, 1); XCTAssertLessThanOrEqual(top + shut.height, bar, "bar \(bar)"); XCTAssertEqual(shut.width, 200)
            XCTAssertEqual(p.size(open: false, wing: 0, capsule: nil), IslandPlace.handle); XCTAssertLessThan(p.top(open: false, idle: true) + IslandPlace.handle.height, 8, "a thin target at the edge")
            XCTAssertGreaterThan(p.top(open: true, idle: false), bar)
        }
        let notch = IslandPlace(hasNotch: true, notch: CGSize(width: 185, height: 32))
        XCTAssertEqual(notch.top(open: true, idle: false), 0); XCTAssertEqual(notch.size(open: false, wing: 40, capsule: nil), CGSize(width: 265, height: 32))
    }

    func testTheCapsuleNeverSpreads() {
        let long = String(repeating: "A very long title ", count: 20)
        XCTAssertLessThan(CapsuleLine(lead: .artwork, text: long, detail: long, bars: true).width, 420)
        XCTAssertLessThan(CapsuleLine(lead: .artwork, bars: true).width, 80)
        XCTAssertGreaterThan(CapsuleLine(lead: .artwork, text: "Song", detail: "Artist", bars: true).width, CapsuleLine(lead: .artwork, text: "Song", bars: true).width)
    }

    func testACountdownDoesntShake() {
        let widths = Set(["24:59", "11:11", "00:00", "18:47"].map { CapsuleLine(lead: .ring(0.5), text: "Focus", clock: $0).width })
        XCTAssertEqual(widths.count, 1); XCTAssertGreaterThan(CapsuleLine(lead: .ring(0.5), text: "Focus", clock: "1:00:00").width, widths.first!)
    }

    @MainActor func testADesktopIsntOfferedABattery() {
        let was = ThisMac.actsAsDesktop
        defer { ThisMac.actsAsDesktop = was }
        ThisMac.actsAsDesktop = true
        XCTAssertFalse(ThisMac.offers(MenuBarItem.battery)); XCTAssertFalse(ThisMac.offers(DockWidget.battery))
        XCTAssertTrue(MenuBarItem.allCases.filter { $0 != .battery }.allSatisfy(ThisMac.offers)); XCTAssertTrue(DockWidget.allCases.filter { $0 != .battery }.allSatisfy(ThisMac.offers))
        XCTAssertFalse(NSScreen.screens.contains(where: ThisMac.hasNotch))
    }
}
