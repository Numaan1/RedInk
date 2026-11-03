import Foundation

/// Canonicalises an answer (and the mark scheme's own wording) into one comparable
/// form, so the matcher is never asked to compare "NH₃" against "nh3".
///
/// Both sides of every comparison go through this, which means consistency matters
/// more than grammatical correctness: converting a number word the scheme never
/// uses is harmless as long as the scheme's text takes the same path.
public enum AnswerNormaliser {

    // MARK: - Entry point

    public static func normalise(_ input: String) -> String {
        var s = input

        s = collapsePowerOfTenNotation(s)   // before digit folding, or 10²³ becomes 1023
        s = foldThousandsSeparators(s)
        s = foldDecimalCommas(s)
        s = foldSuperAndSubscripts(s)
        s = foldGreek(s)
        s = foldSymbols(s)
        s = foldNumberWords(s)
        s = s.lowercased()
        s = stripPunctuation(s)
        s = collapseWhitespace(s)
        return s
    }

    public static func words(_ input: String) -> [String] {
        normalise(input)
            .split(whereSeparator: { $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// A short displayable form of the fragment quoted back to the student.
    public static func excerpt(from original: String, around needle: String, span: Int = 34) -> String {
        guard !needle.isEmpty, let range = original.range(of: needle, options: .caseInsensitive) else {
            let head = String(original.prefix(span * 2))
            return head.count < original.count ? head + "…" : head
        }
        let chars = Array(original)
        let start = max(0, original.distance(from: original.startIndex, to: range.lowerBound) - 12)
        let end = min(chars.count, start + span * 2)
        var out = String(chars[start..<end])
        if start > 0 { out = "…" + out }
        if end < chars.count { out += "…" }
        return out
    }

    // MARK: - Powers of ten

    /// `6.02 x 10^23`, `6.02 × 10²³`, `6.02*10²³`, `6.02e23`, `6.02 E+23` all become `6.02e23`.
    private static func collapsePowerOfTenNotation(_ s: String) -> String {
        // Runs before digit folding, or `10²³` folds into the number `1023`.
        var out = replace(s, #"\s*[x×*∙·]\s*10\s*\^?\s*([0-9¹²³⁴⁵⁶⁷⁸⁹⁰]{1,3})"#, with: "e$1")
        out = replace(out, #"(?<=[\d.])\s*e\s*\+?\s*(\d{1,3})(?![a-z0-9])"#, with: "e$1")
        return out
    }

    // MARK: - Numeric punctuation

    private static func foldThousandsSeparators(_ s: String) -> String {
        var out = replace(s, #"(?<=\d)[ ,](?=\d{3}(?![0-9]))"#, with: "")
        out = replace(out, #"(?<=\d)\s(?=\d{3}(?![0-9]))"#, with: "")
        return out
    }

    private static func foldDecimalCommas(_ s: String) -> String {
        replace(s, #"(?<=\d),(?=\d)"#, with: ".")
    }

    // MARK: - Character folding

    private static let superAndSub: [Character: String] = [
        "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4",
        "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9",
        "⁺": "+", "⁻": "-", "ⁿ": "n",
        "₀": "0", "₁": "1", "₂": "2", "₃": "3", "₄": "4",
        "₅": "5", "₆": "6", "₇": "7", "₈": "8", "₉": "9",
        "₊": "+", "₋": "-",
    ]

    private static func foldSuperAndSubscripts(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if let mapped = superAndSub[ch] { out += mapped } else { out.append(ch) }
        }
        return out
    }

    private static let greek: [Character: String] = [
        "Δ": "delta", "δ": "delta", "α": "alpha", "β": "beta", "γ": "gamma",
        "θ": "theta", "λ": "lambda", "ν": "nu", "σ": "sigma",
        "π": "pi", "ω": "omega", "Σ": "sum",
    ]

    private static func foldGreek(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if let mapped = greek[ch] { out += " " + mapped + " " } else { out.append(ch) }
        }
        return out
    }

    /// Reaction arrows, equivalence signs, dashes and quotes, folded to a small
    /// stable vocabulary. `⇌`, `<->`, `=` and `→` all collapse to one token so a
    /// scheme written with `=` matches an answer written with `⇌`.
    private static func foldSymbols(_ s: String) -> String {
        var out = s
        out = replace(out, #"\u21CC|\u21C4|\u2194|\u2192|\u27F6|<->|<=><|<=>|\u2261|="#, with: " equil ")
        out = replace(out, #"[μµ]"#, with: "u")
        out = replace(out, #"\u2190|\u27F5"#, with: " equil ")
        out = replace(out, #"\u2206"#, with: " delta ")
        out = replace(out, #"\u00B7|[\u2013\u2014\u2012\u2011]"#, with: "-")
        out = replace(out, #"\u2212"#, with: "-")
        out = replace(out, #"\u00B0"#, with: " deg ")
        out = replace(out, #"\u00B1"#, with: " +- ")
        out = replace(out, #"\u2265"#, with: " >=")
        out = replace(out, #"\u2264"#, with: " <=")
        out = replace(out, #"\u2248"#, with: " approx ")
        out = replace(out, #"[\u2018\u2019\u201A\u201B]"#, with: "")
        out = replace(out, #"[\u201C\u201D\u201E\u201F"]"#, with: "")
        out = replace(out, #"\u00A0|\u202F|\u2009"#, with: " ")
        out = replace(out, #"(?<=\d)\s?(?=%)"#, with: "")
        return out
    }

    private static let numberWords: [String: String] = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
        "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
        "eleven": "11", "twelve": "12", "thirteen": "13", "fourteen": "14",
        "fifteen": "15", "sixteen": "16", "seventeen": "17", "eighteen": "18",
        "nineteen": "19", "twenty": "20",
    ]

    /// Only standalone quantity words, so "twice" and "no one" survive untouched —
    /// `twice` fails the whole-word match and "one" only becomes a digit when it is
    /// its own word, which is exactly the ambiguity the mark scheme shares.
    private static func foldNumberWords(_ s: String) -> String {
        replace(s, #"\b(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty)\b"#) { m in
            let w = m.lowercased()
            return numberWords[w] ?? w
        }
    }

    /// Keeps what a chemistry answer needs (`-`, `+`, `/`, `%`, parentheses, the
    /// decimal point and `:` used in ratios) and drops prose punctuation, so
    /// "colour, and a gas is given off." compares with "colour and gas given off".
    private static func stripPunctuation(_ s: String) -> String {
        let keep: Set<Character> = Set("abcdefghijklmnopqrstuvwxyz0123456789 .+-/%:=^'")
        // Dropped silently rather than turned into a space, so Ca(OH)2 stays one
        // token and can be compared with the formula the scheme prints.
        let silent: Set<Character> = Set("()“”\"")
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if keep.contains(ch) { out.append(ch) }
            else if silent.contains(ch) { continue }
            else if ch.isWhitespace { out.append(" ") }
            else { out.append(" ") }
        }
        return out
    }

    private static func collapseWhitespace(_ s: String) -> String {
        replace(s, #"\s+"#, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Regex plumbing

    private static var cache: [String: NSRegularExpression] = [:]
    private static let cacheQueue = DispatchQueue(label: "redink.normaliser.regex")

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        cacheQueue.sync {
            if let hit = cache[pattern] { return hit }
            let r = try? NSRegularExpression(pattern: pattern)
            if let r { cache[pattern] = r }
            return r
        }
    }

    private static func replace(_ s: String, _ pattern: String, with template: String) -> String {
        guard let r = regex(pattern) else { return s }
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    private static func replace(_ s: String, _ pattern: String, by transform: (String) -> String) -> String {
        guard let r = regex(pattern) else { return s }
        let matches = r.matches(in: s, range: NSRange(s.startIndex..., in: s))
        guard !matches.isEmpty else { return s }
        var out = ""
        var cursor = s.startIndex
        for m in matches {
            guard let full = Range(m.range, in: s) else { continue }
            out += s[cursor..<full.lowerBound]
            let group = m.range(at: 1)
            let text: String
            if let r1 = Range(group, in: s) { text = String(s[r1]) } else { text = String(s[full]) }
            out += transform(text)
            cursor = full.upperBound
        }
        out += s[cursor...]
        return out
    }
}
