import Foundation

/// A link keeps only scheme and host, since a token can sit anywhere after; a MITM line also keeps
/// the plain words its path starts with, to show the interface a rule hit without IDs or query.
enum LogLinks {
    private static let userInfo = try? NSRegularExpression(pattern: #"(?<=://)[^/\s@]+@"#)
    private static let link = try? NSRegularExpression(
        pattern: #"([a-z][a-z0-9+.-]*://[^/\s?#"']+)([/?#][^\s"']*)?"#,
        options: .caseInsensitive
    )
    private static let word = try? NSRegularExpression(
        pattern: #"^(?:[a-z][a-z_-]{0,23}|v[0-9]{1,2})(?:\.[a-z]{1,5})?$"#
    )
    private static let maxWords = 6

    static func redacted(_ line: String) -> String {
        var text = line
        if let userInfo {
            let range = NSRange(text.startIndex..., in: text)
            text = userInfo.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        guard let link else { return text }
        let keepsWords = text.contains("[MITM]")
        var out = ""
        var last = text.startIndex
        for match in link.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text),
                  let origin = Range(match.range(at: 1), in: text)
            else { continue }
            out += text[last..<whole.lowerBound]
            out += text[origin]
            if let rest = Range(match.range(at: 2), in: text) {
                out += keepsWords ? shown(text[rest]) : "/…"
            }
            last = whole.upperBound
        }
        out += text[last...]
        return out
    }

    /// `/youtubei/v1/browse?key=…` shows as `/youtubei/v1/browse?…`, `/vi/AbC123/hq.jpg` as `/vi/…`.
    static func shown(_ rest: Substring) -> String {
        var rest = rest
        var tail = ""
        while let end = rest.last, ":,;)".contains(end) {
            tail = String(end) + tail
            rest = rest.dropLast()
        }
        let path = rest.prefix { $0 != "?" && $0 != "#" }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        var kept: [Substring] = []
        for segment in segments {
            guard kept.count < maxWords, isWord(segment) else { break }
            kept.append(segment)
        }
        var shown = kept.isEmpty ? "" : "/" + kept.joined(separator: "/")
        if kept.count < segments.count { shown += "/…" }
        if path.count < rest.count { shown += "?…" }
        return shown + tail
    }

    private static func isWord(_ segment: Substring) -> Bool {
        let text = String(segment)
        return word?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
