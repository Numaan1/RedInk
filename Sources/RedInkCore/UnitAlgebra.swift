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

    // MARK: - Atoms

    private struct Atom: Hashable {
        var dimensions: [String: Double]
        var scale: Double
        static let dimensionless = Atom(dimensions: [:], scale: 1)
    }

    /// Gram, not kilogram, is the coherent mass base here: it is what the syllabus writes.
    private static let atoms: [String: Atom] = [
        "mol": Atom(dimensions: ["amount": 1], scale: 1),
        "g": Atom(dimensions: ["mass": 1], scale: 1),
        "u": Atom(dimensions: ["mass": 1], scale: 1.660_539_067e-24),
        "m": Atom(dimensions: ["length": 1], scale: 1),
        "dm": Atom(dimensions: ["length": 1], scale: 0.1),
        "cm": Atom(dimensions: ["length": 1], scale: 0.01),
        "mm": Atom(dimensions: ["length": 1], scale: 0.001),
        "nm": Atom(dimensions: ["length": 1], scale: 1e-9),
        "pm": Atom(dimensions: ["length": 1], scale: 1e-12),
        "km": Atom(dimensions: ["length": 1], scale: 1000),
        "l": Atom(dimensions: ["length": 3], scale: 0.001),
        "s": Atom(dimensions: ["time": 1], scale: 1),
        "min": Atom(dimensions: ["time": 1], scale: 60),
        "h": Atom(dimensions: ["time": 1], scale: 3600),
        "k": Atom(dimensions: ["temperature": 1], scale: 1),
        "c": Atom(dimensions: ["temperature": 1], scale: 1),
        "j": Atom(dimensions: ["energy": 1], scale: 1),
        "kj": Atom(dimensions: ["energy": 1], scale: 1000),
        "cal": Atom(dimensions: ["energy": 1], scale: 4.184),
        "w": Atom(dimensions: ["energy": 1, "time": -1], scale: 1),
        "pa": Atom(dimensions: ["mass": 1, "length": -1, "time": -2], scale: 1),
        "kpa": Atom(dimensions: ["mass": 1, "length": -1, "time": -2], scale: 1000),
        "atm": Atom(dimensions: ["mass": 1, "length": -1, "time": -2], scale: 101_325),
        "a": Atom(dimensions: ["current": 1], scale: 1),
        "%": Atom.dimensionless,
        "ppm": Atom(dimensions: [:], scale: 1e-6),
    ]

    /// Spelled-out forms folded at string level before tokenising. Compound forms
    /// like "mol/dm-3" are folded because a slash would otherwise flip the sign of
    /// an exponent that already carries one.
    private static let aliases: [(String, String)] = {
        let raw: [String: String] = [
            "moles": "mol", "mole": "mol",
            "grams": "g", "gram": "g", "kilograms": "kg", "kilogram": "kg",
            "litres": "l", "litre": "l", "liters": "l", "liter": "l",
            "millilitres": "ml", "millilitre": "ml", "milliliter": "ml",
            "seconds": "s", "second": "s", "secs": "s", "sec": "s",
            "minutes": "min", "minute": "min", "mins": "min",
            "hours": "h", "hour": "h", "hrs": "h", "hr": "h",
            "kelvins": "k", "kelvin": "k",
            "degrees celsius": "c", "degree celsius": "c", "deg c": "c",
            "celsius": "c", "degrees": "c", "degree": "c", "deg": "c",
            "joules": "j", "joule": "j", "kilojoules": "kj", "kilojoule": "kj",
            "kj/mol": "kj mol-1", "j/mol": "j mol-1", "g/mol": "g mol-1",
            "kjmol": "kj mol-1", "per mole": "mol-1", "per gram": "g-1",
            "mol/dm-3": "mol dm-3", "g/cm-3": "g cm-3", "g/dm-3": "g dm-3",
            "molar": "mol dm-3",
            "moles per cubic decimetre": "mol dm-3",
            "moles per cubic centimetre": "mol cm-3",
            "per cubic decimetre": "dm-3", "per cubic centimetre": "cm-3",
            "cubic decimetre": "dm3", "cubic centimetre": "cm3",
            "grams per mole": "g mol-1", "per mol": "mol-1",
            "atmospheres": "atm", "atmosphere": "atm",
            "pascals": "pa", "pascal": "pa", "kilopascals": "kpa", "kilopascal": "kpa",
            "amperes": "a", "ampere": "a",
            "percent": "%", "per cent": "%",
            "no units": "", "no unit": "", "none": "", "unitless": "", "dimensionless": "",
        ]
        // Longest keys first, so "deg c" folds before "deg".
        return raw.sorted { $0.key.count > $1.key.count }
    }()

    /// SI prefixes, only ever applied when what remains is itself a known atom —
    /// so "mmol" resolves but "mol" is never mis-read as milli-"ol".
    private static let prefixes: [(String, Double)] = [
        ("k", 1000), ("d", 0.1), ("c", 0.01), ("m", 0.001), ("u", 1e-6),
        ("n", 1e-9), ("p", 1e-12), ("da", 10),
    ]

    // MARK: - Parsing

    public static func parse(_ raw: String?) -> UnitExpression? {
        guard let raw else { return nil }
        var s = AnswerNormaliser.normalise(raw)
        s = s.replacingOccurrences(of: "^", with: "")
        for (from, to) in aliases where s.contains(from) {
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
                guard let atom = atom(for: token) else { return nil }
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
    private static func atom(for token: String) -> TokenAtom? {
        if let direct = expand(token, exponent: 1) { return direct }

        let chars = Array(token)
        var i = chars.count
        while i > 0 {
            let head = String(chars[0..<i])
            let tail = String(chars[i...])
            if let e = exponentLiteral(tail), let a = expand(head, exponent: e) { return a }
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

    private static func expand(_ name: String, exponent: Double) -> TokenAtom? {
        if let a = atoms[name] { return TokenAtom(dimensions: a.dimensions, scale: a.scale, exponent: exponent) }
        for (prefix, factor) in prefixes where name.hasPrefix(prefix) && name.count > prefix.count {
            let rest = String(name.dropFirst(prefix.count))
            if let a = atoms[rest] {
                return TokenAtom(dimensions: a.dimensions, scale: a.scale * factor, exponent: exponent)
            }
        }
        return nil
    }

    // MARK: - Comparison

    public static func compare(found: String?, expected: String?) -> UnitRelation {
        guard let f = parse(found), let e = parse(expected) else { return .indeterminate }
        if f.dimensions == e.dimensions {
            return abs(f.scale - e.scale) < 1e-12 ? .equal : .scaled(by: f.scale / e.scale)
        }
        return .different(expected: describe(e), found: describe(f))
    }

    /// A human-readable dimension, used in the "why was this not awarded" line.
    public static func describe(_ u: UnitExpression) -> String {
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
        guard let parsed = parse(raw) else { return raw ?? "no unit" }
        return describe(parsed)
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
                    guard parse(candidate) != nil, !AnswerNormaliser.normalise(candidate).isEmpty else { break }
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
