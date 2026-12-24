import AppKit

enum ClipKind: String, Codable, CaseIterable {
    case text, link, image, file, color, code
    var title: String {
        switch self {
        case .text: "Text"
        case .link: "Links"
        case .image: "Images"
        case .file: "Files"
        case .color: "Colors"
        case .code: "Code"
        }
    }
    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        case .color: "paintpalette"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }

    /// Works out what a piece of copied text is.
    static func of(_ raw: String) -> ClipKind {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.range(of: #"^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$"#, options: .regularExpression) != nil { return .color }
        if !s.contains(where: \.isWhitespace), let u = URL(string: s), let scheme = u.scheme?.lowercased(), ["http", "https", "mailto", "ftp"].contains(scheme),
           scheme == "mailto" || u.host() != nil { return .link }
        let lines = s.split(separator: "\n")
        let signs = [#"[;{}]\s*$"#, #"^\s*(func|let|var|const|import|class|struct|def|return|if|for|while|public|private|export|fn|package|#include|SELECT|FROM)\b.*[\(\{\}=;:<]"#,
                     #"^\s*</?[a-zA-Z][^>]*>"#, #"^\s*(\$|git|npm|pnpm|brew|cd|sudo|curl|docker)\s\S+"#, #"=>|->|:=|&&|\|\|"#]
        let hits = lines.prefix(40).filter { line in signs.contains { line.range(of: $0, options: .regularExpression) != nil } }.count
        if hits > 0, Double(hits) >= Double(min(lines.count, 40)) * 0.3 { return .code }
        return .text
    }
}

struct ClipItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ClipKind
    var text: String
    var rich: Data?
    /// Name of the encrypted picture beside the history.
    var image: String?
    var imageSize: CGSize?
    var files: [URL] = []
    var app: String?
    var date = Date()
    var pinned = false
    /// Looks like a card number, key or code: blurred, and forgotten after ten minutes.
    var secret = false

    var title: String {
        switch kind {
        case .image: imageSize.map { "Image, \(Int($0.width)) × \(Int($0.height))" } ?? "Image"
        case .file: files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"
        default: text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", maxSplits: 1).first.map(String.init) ?? "Empty"
        }
    }

    @MainActor var appName: String? {
        app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    func isSame(as o: ClipItem) -> Bool { kind == o.kind && text == o.text && files == o.files && (kind != .image || image == o.image) }
}

enum Secrets {
    static func looksSecret(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count < 6000 else { return false }
        if s.range(of: #"^\d{6}$"#, options: .regularExpression) != nil { return true }
        if s.contains("PRIVATE KEY-----") { return true }
        let tokens = #"^(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|AIza[\w-]{30,}|eyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]+|glpat-[\w-]{16,})$"#
        if s.range(of: tokens, options: .regularExpression) != nil { return true }
        let digits = s.filter { !" -".contains($0) }
        return (13...19).contains(digits.count) && digits.allSatisfy(\.isNumber) && luhn(digits)
    }

    static func luhn(_ s: String) -> Bool {
        var sum = 0
        for (i, c) in s.reversed().enumerated() {
            guard var d = c.wholeNumberValue else { return false }
            if i % 2 == 1 { d *= 2; if d > 9 { d -= 9 } }
            sum += d
        }
        return sum % 10 == 0 && s.contains { $0 != "0" }
    }
}

enum ClipSearch {
    /// Higher is better, nil is no match. Every word has to match somewhere, typos allowed in longer words.
    static func score(_ query: String, in haystack: String) -> Int? {
        let words = fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return 0 }
        let hay = fold(String(haystack.prefix(4000)))
        let tokens = hay.split { !$0.isLetter && !$0.isNumber }.prefix(400).map(String.init)
        var total = 0
        for w in words {
            if let r = hay.range(of: w) {
                let atStart = r.lowerBound == hay.startIndex || !hay[hay.index(before: r.lowerBound)].isLetter
                total += atStart ? 100 : 70
            } else if w.count >= 4, tokens.contains(where: { near(w, $0) }) {
                total += 40
            } else { return nil }
        }
        return total
    }

    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// One slip apart: a letter wrong, missing, extra or swapped. A longer word can still be half typed.
    static func near(_ typed: String, _ word: String) -> Bool {
        let a = Array(typed)
        return [a.count - 1, a.count, a.count + 1].contains { n in n > 0 && n <= word.count && slips(a, Array(word.prefix(n))) <= 1 }
    }

    static func slips(_ a: [Character], _ b: [Character]) -> Int {
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        for i in 1...a.count {
            for j in 1...b.count {
                d[i][j] = min(d[i-1][j] + 1, d[i][j-1] + 1, d[i-1][j-1] + (a[i-1] == b[j-1] ? 0 : 1))
                if i > 1, j > 1, a[i-1] == b[j-2], a[i-2] == b[j-1] { d[i][j] = min(d[i][j], d[i-2][j-2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// "today", "yesterday" and "last week" anywhere in the search narrow it by date.
    static func dates(in query: String, now: Date = Date(), calendar cal: Calendar = .current) -> (rest: String, range: Range<Date>?) {
        let q = fold(query), today = cal.startOfDay(for: now)
        func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)! }
        for (word, range) in [("last week", day(-7)..<today), ("yesterday", day(-1)..<today), ("today", today..<day(1))] {
            if let r = q.range(of: word) { return (q.replacingCharacters(in: r, with: " ").trimmingCharacters(in: .whitespaces), range) }
        }
        return (query, nil)
    }
}
