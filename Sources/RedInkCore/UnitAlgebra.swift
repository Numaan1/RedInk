import Foundation

/// Dimensional algebra for the units a chemistry answer actually uses.
///
/// The rule this exists to enforce: `mol dm^-3` ≡ `mol/dm3` ≡ `mol L^-1`, but
/// never ≡ `g dm^-3`. Comparing unit strings textually gets that wrong in both
/// directions, so units are parsed into a dimension vector plus a scale factor.
public struct UnitExpression: Hashable, Sendable {
    /// Base dimension name -> exponent. Dimensions used: mass, length, time,
    /// amount, temperature, energy, current.
    public var dimensions: [String: Double]
    /// Multiplicative factor to coherent size, e.g. kJ -> 1000, cm3 -> 1e-6.
    public var scale: Double

    public init(dimensions: [String: Double], scale: Double) {
        self.dimensions = dimensions
        self.scale = scale
    }

    public var isDimensionless: Bool { dimensions.isEmpty }
}

public enum UnitRelation: Hashable, Sendable {
    /// Same dimension, same size — e.g. `mol dm^-3` against `mol/dm3`.
    case equal
    /// Same dimension, different prefix — e.g. `J mol^-1` against `kJ mol^-1`.
    /// The number is off by this factor, which is a real error, not a rounding one.
    case scaled(by: Double)
    /// Different physical quantity — a mark is genuinely not earned here.
    case different(expected: String, found: String)
    /// One side is not a unit string we recognise, so no claim is made.
    case indeterminate
}

public enum UnitAlgebra {

    // MARK: - Parsing

    /// Parse a unit string using the Chemistry subject configuration.
    /// This preserves the original API while using SubjectConfig internally.
    public static func parse(_ raw: String?) -> UnitExpression? {
        return parse(raw, config: ChemistrySubjectConfig.shared.config)
    }

    /// Parse a unit string using the given subject configuration.
    /// This internal function enables future multi-subject support.
    static func parse(_ raw: String?, config: SubjectConfig) -> UnitExpression? {
        guard let raw else { return nil }
        var s = AnswerNormaliser.normalise(raw)
        s = s.replacingOccurrences(of: "^", with: "")
        for (from, to) in config.aliases where s.contains(from) {
            s = s.replacingOccurrences(of: from, with: to)
        }
        s = s.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)

        if s.isEmpty { return UnitExpression(dimensions: [:], scale: 1) }

        var dimensions: [String: Double] = [:]
        var scale = 1.0
        var sawToken = false

        let sections = s.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !sections.isEmpty else { return nil }

        for (index, section) in sections.enumerated() {
            let sign: Double = index == 0 ? 1 : -1
            for token in section.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
                guard let atom = atom(for: token, config: config) else { return nil }
                sawToken = true
                scale *= pow(atom.scale, sign * atom.exponent)
                for (d, e) in atom.dimensions {
                    dimensions[d, default: 0] += e * sign * atom.exponent
                }
            }
        }
        guard sawToken else { return nil }
        dimensions = dimensions.filter { abs($0.value) > 1e-9 }
        return UnitExpression(dimensions: dimensions, scale: scale)
    }

    private struct TokenAtom {
        var dimensions: [String: Double]
        var scale: Double
        var exponent: Double
    }

    /// A token is an atom name plus an optional trailing exponent: `dm3`, `mol-1`,
    /// `kj`. Trailing digits that belong to a formula (`h2o`, `so4`) must NOT be read
    /// as exponents, which is why resolution is "longest name that is a known atom",
    /// not "letters then whatever digits follow".
    private static func atom(for token: String, config: SubjectConfig) -> TokenAtom? {
        if let direct = expand(token, exponent: 1, config: config) { return direct }

        let chars = Array(token)
        var i = chars.count
        while i > 0 {
            let head = String(chars[0..<i])
            let tail = String(chars[i...])
            if let e = exponentLiteral(tail), let a = expand(head, exponent: e, config: config) { return a }
            i -= 1
        }
        return nil
    }

    private static func exponentLiteral(_ s: String) -> Double? {
        guard !s.isEmpty else { return nil }
        var body = s
        if body.hasPrefix("^") { body.removeFirst() }
        guard let value = Double(body), value == value.rounded(), abs(value) <= 6 else { return nil }
        // "2" alone after a name is only an exponent for unit atoms, never a count.
        return value
    }

    private static func expand(_ name: String, exponent: Double, config: SubjectConfig) -> TokenAtom? {
        if let a = config.units[name] { return TokenAtom(dimensions: a.dimensions, scale: a.scale, exponent: exponent) }
        for (prefix, factor) in config.prefixes where name.hasPrefix(prefix) && name.count > prefix.count {
            let rest = String(name.dropFirst(prefix.count))
            if let a = config.units[rest] {
                return TokenAtom(dimensions: a.dimensions, scale: a.scale * factor, exponent: exponent)
            }
        }
        return nil
    }

    // MARK: - Comparison

    public static func compare(found: String?, expected: String?) -> UnitRelation {
        return compare(found: found, expected: expected, config: ChemistrySubjectConfig.shared.config)
    }

    static func compare(found: String?, expected: String?, config: SubjectConfig) -> UnitRelation {
        guard let f = parse(found, config: config), let e = parse(expected, config: config) else { return .indeterminate }
        if f.dimensions == e.dimensions {
            return abs(f.scale - e.scale) < 1e-12 ? .equal : .scaled(by: f.scale / e.scale)
        }
        return .different(expected: describe(e), found: describe(f))
    }

    /// A human-readable dimension, used in the "why was this not awarded" line.
    public static func describe(_ u: UnitExpression) -> String {
        return describe(u, config: ChemistrySubjectConfig.shared.config)
    }

    static func describe(_ u: UnitExpression, config: SubjectConfig) -> String {
        if u.isDimensionless { return "no unit" }
        let order = ["mass", "length", "time", "amount", "temperature", "energy", "current"]
        let parts = order.compactMap { d -> String? in
            guard let e = u.dimensions[d] else { return nil }
            if abs(e - 1) < 1e-9 { return d }
            return "\(d)^\(Int(e.rounded()))"
        }
        return parts.isEmpty ? "unknown" : parts.joined(separator: "·")
    }

    public static func describe(raw: String?) -> String {
        return describe(raw: raw, config: ChemistrySubjectConfig.shared.config)
    }

    static func describe(raw: String?, config: SubjectConfig) -> String {
        guard let parsed = parse(raw, config: config) else { return raw ?? "no unit" }
        return describe(parsed, config: config)
    }

    // MARK: - Numbers in running text

    /// A number found in an answer, with the unit string that followed it.
    public struct ScannedNumber: Hashable, Sendable {
        public var value: Double
        public var literal: String
        public var unit: String?
        public var significantFigures: Int
    }

    /// The lookbehind keeps a digit inside a formula or a unit exponent out of the
    /// scan: in `mol dm^-3` neither `3` nor `-3` is a measurement the student made.
    /// `-` sits last in the class on purpose — anywhere else it reads as a range.
    private static let numberPattern = #"(?<![a-z0-9.+^-])([+-]?\d+(?:\.\d+)?(?:e[+-]?\d{1,3})?)"#

    /// Scans normalised text for `2 mol dm-3` style pairs. The unit is the longest
    /// run of following words that still parses, so "of" stops the run but the
    /// space inside "mol dm-3" does not.
    public static func scanNumbers(in normalisedText: String) -> [ScannedNumber] {
        return scanNumbers(in: normalisedText, config: ChemistrySubjectConfig.shared.config)
    }

    static func scanNumbers(in normalisedText: String, config: SubjectConfig) -> [ScannedNumber] {
        guard let re = try? NSRegularExpression(pattern: numberPattern) else { return [] }
        let text = normalisedText
        var out: [ScannedNumber] = []
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let full = Range(m.range, in: text),
                  let lit = Range(m.range(at: 1), in: text) else { continue }
            let literal = String(text[lit])
            guard let value = Double(literal.hasPrefix("+") ? String(literal.dropFirst()) : literal) else { continue }

            let words = String(text[full.upperBound...])
                .split(separator: " ", omittingEmptySubsequences: true)
                .map(String.init)
            var unit: String?
            if !words.isEmpty {
                for limit in 1...min(3, words.count) {
                    let candidate = words[0..<limit].joined(separator: " ")
                    guard parse(candidate, config: config) != nil, !AnswerNormaliser.normalise(candidate).isEmpty else { break }
                    unit = candidate
                }
            }
            out.append(ScannedNumber(value: value, literal: literal, unit: unit,
                                         significantFigures: significantFigures(of: literal)))
        }
        return out
    }

    /// Cambridge marks significant figures explicitly, so the count is read off the
    /// digits the student wrote, not off the parsed Double.
    public static func significantFigures(of literal: String) -> Int {
        var s = literal
        if let e = s.firstIndex(of: "e") { s = String(s[..<e]) }
        s = s.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "-", with: "")

        let hasPoint = s.contains(".")
        let digits: String
        if hasPoint {
            digits = s.replacingOccurrences(of: ".", with: "")
        } else {
            digits = s
        }
        let strippedLeading = String(digits.drop(while: { $0 == "0" }))
        if strippedLeading.isEmpty { return 1 }
        if hasPoint {
            // Leading zeros after the point are not significant; everything else is.
            let beforePoint = String(s.prefix(while: { $0 != "." }))
            let afterPoint = String(s.dropFirst(beforePoint.count + 1))
            if beforePoint.trimmingCharacters(in: CharacterSet(charactersIn: "0")).isEmpty {
                return max(1, afterPoint.drop(while: { $0 == "0" }).count)
            }
            return digits.count
        }
        var body = strippedLeading
        while body.last == "0" { body.removeLast() }
        return max(1, body.count)
    }
}