import AppKit

/// A change you can make to a copy before pasting it. Nil means it doesn't fit this text.
struct Transform: Identifiable {
    var id: String { name }
    var name: String
    var run: (String) -> String?

    static func available(for text: String) -> [(Transform, String)] {
        all.compactMap { t in t.run(text).flatMap { $0 != text ? (t, $0) : nil } }
    }

    static let all: [Transform] = [
        .init(name: "Strip tracking from the link", run: cleanLink),
        .init(name: "Format JSON") { json($0, pretty: true) },
        .init(name: "Minify JSON") { json($0, pretty: false) },
        .init(name: "Color as RGB") { color($0) { c in String(format: "rgb(%d, %d, %d)", c.r, c.g, c.b) } },
        .init(name: "Color as HSL") { color($0, hsl) },
        .init(name: "Color as OKLCH") { color($0, oklch) },
        .init(name: "UPPERCASE") { $0.uppercased() },
        .init(name: "lowercase") { $0.lowercased() },
        .init(name: "Title Case") { $0.capitalized },
        .init(name: "Sentence case", run: sentence),
        .init(name: "Trim spaces") { $0.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) },
        .init(name: "Join lines") { $0.contains("\n") ? $0.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") : nil },
        .init(name: "Sort lines") { lines($0) { $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending } } },
        .init(name: "Remove repeated lines") { lines($0) { var seen = Set<String>(); return $0.filter { seen.insert($0).inserted } } },
        .init(name: "Straighten quotes") { s in ["“": "\"", "”": "\"", "‘": "'", "’": "'"].reduce(s) { $0.replacingOccurrences(of: $1.key, with: $1.value) } },
        .init(name: "URL encode") { $0.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))) },
        .init(name: "URL decode") { $0.contains("%") ? $0.removingPercentEncoding : nil },
        .init(name: "Base64 encode") { Data($0.utf8).base64EncodedString() },
        .init(name: "Base64 decode") { s in
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.count >= 8, t.count % 4 == 0, let d = Data(base64Encoded: t) else { return nil }
            return String(data: d, encoding: .utf8)
        }
    ]

    private static func lines(_ s: String, _ f: ([String]) -> [String]) -> String? {
        let l = s.components(separatedBy: "\n")
        return l.count > 1 ? f(l).joined(separator: "\n") : nil
    }

    private static func sentence(_ s: String) -> String? {
        var up = true
        return String(s.lowercased().map { c in
            defer { if ".!?\n".contains(c) { up = true } else if !c.isWhitespace { up = false } }
            return up ? Character(c.uppercased().first.map(String.init) ?? String(c)) : c
        })
    }

    private static func json(_ s: String, pretty: Bool) -> String? {
        guard let first = s.trimmingCharacters(in: .whitespacesAndNewlines).first, "{[".contains(first), let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)),
              let d = try? JSONSerialization.data(withJSONObject: o, options: pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static let trackers: Set<String> = ["fbclid", "gclid", "gbraid", "wbraid", "msclkid", "igshid", "igsh", "mc_cid", "mc_eid", "yclid", "dclid", "twclid", "ttclid", "_hsenc", "_hsmi", "vero_id", "si", "ref_src", "ref_url", "mkt_tok"]

    static func cleanLink(_ s: String) -> String? {
        guard ClipKind.of(s) == .link, var c = URLComponents(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), let q = c.percentEncodedQueryItems else { return nil }
        let kept = q.filter { !$0.name.lowercased().hasPrefix("utm_") && !trackers.contains($0.name.lowercased()) }
        guard kept.count < q.count else { return nil }
        c.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return c.string
    }

    struct RGB { var r: Int; var g: Int; var b: Int }

    static func color(_ s: String, _ f: (RGB) -> String) -> String? {
        guard ClipKind.of(s) == .color, let c = NSColor(hex: s) else { return nil }
        return f(RGB(r: Int((c.redComponent * 255).rounded()), g: Int((c.greenComponent * 255).rounded()), b: Int((c.blueComponent * 255).rounded())))
    }

    static func hsl(_ c: RGB) -> String {
        let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
        let hi = max(r, g, b), lo = min(r, g, b), l = (hi + lo) / 2, d = hi - lo
        guard d > 0 else { return String(format: "hsl(0 0%% %.0f%%)", l * 100) }
        let s = d / (1 - abs(2 * l - 1))
        let h = hi == r ? ((g - b) / d).truncatingRemainder(dividingBy: 6) : hi == g ? (b - r) / d + 2 : (r - g) / d + 4
        return String(format: "hsl(%.0f %.0f%% %.0f%%)", (h * 60 + 360).truncatingRemainder(dividingBy: 360), s * 100, l * 100)
    }

    static func oklch(_ c: RGB) -> String {
        func lin(_ v: Int) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = lin(c.r), g = lin(c.g), b = lin(c.b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let C = (A * A + B * B).squareRoot()
        let H = C < 0.0005 ? 0 : (atan2(B, A) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return String(format: "oklch(%.1f%% %.3f %.1f)", L * 100, C, H)
    }
}
