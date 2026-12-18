import Foundation

/// Cambridge 9701 Chemistry subject configuration.
///
/// This configuration preserves the exact units, aliases, prefixes, and numeric
/// conventions currently used by the Chemistry marking engine. It is a pure
/// data extraction from the previous hardcoded values in `UnitAlgebra` and
/// `MarkingEngine`.
public struct ChemistrySubjectConfig {

    /// Shared singleton instance preserving current Chemistry behavior.
    public static let shared = ChemistrySubjectConfig()

    /// SubjectConfig instance with Chemistry-specific data.
    public let config: SubjectConfig

    private init() {
        self.config = SubjectConfig(
            units: Self.units,
            aliases: Self.aliases,
            prefixes: Self.prefixes,
            numericRowPrefixes: ["M", "A"],
            methodMarkPrefixes: ["M"],
            significantFiguresRequired: true,
            ecfEnabled: true,
            methodMarkRequiresWorking: true
        )
    }

    // MARK: - Unit Atoms (extracted from UnitAlgebra.atoms)

    /// Chemistry unit atoms: base dimensions + scale factors.
    /// Gram (not kilogram) is the coherent mass base per Cambridge syllabus.
    private static let units: [String: SubjectConfig.UnitAtom] = [
        "mol": .init(dimensions: ["amount": 1], scale: 1),
        "g": .init(dimensions: ["mass": 1], scale: 1),
        "u": .init(dimensions: ["mass": 1], scale: 1.660_539_067e-24),
        "m": .init(dimensions: ["length": 1], scale: 1),
        "dm": .init(dimensions: ["length": 1], scale: 0.1),
        "cm": .init(dimensions: ["length": 1], scale: 0.01),
        "mm": .init(dimensions: ["length": 1], scale: 0.001),
        "nm": .init(dimensions: ["length": 1], scale: 1e-9),
        "pm": .init(dimensions: ["length": 1], scale: 1e-12),
        "km": .init(dimensions: ["length": 1], scale: 1000),
        "l": .init(dimensions: ["length": 3], scale: 0.001),
        "s": .init(dimensions: ["time": 1], scale: 1),
        "min": .init(dimensions: ["time": 1], scale: 60),
        "h": .init(dimensions: ["time": 1], scale: 3600),
        "k": .init(dimensions: ["temperature": 1], scale: 1),
        "c": .init(dimensions: ["temperature": 1], scale: 1),
        "j": .init(dimensions: ["energy": 1], scale: 1),
        "kj": .init(dimensions: ["energy": 1], scale: 1000),
        "cal": .init(dimensions: ["energy": 1], scale: 4.184),
        "w": .init(dimensions: ["energy": 1, "time": -1], scale: 1),
        "pa": .init(dimensions: ["mass": 1, "length": -1, "time": -2], scale: 1),
        "kpa": .init(dimensions: ["mass": 1, "length": -1, "time": -2], scale: 1000),
        "atm": .init(dimensions: ["mass": 1, "length": -1, "time": -2], scale: 101_325),
        "a": .init(dimensions: ["current": 1], scale: 1),
        "%": .dimensionless,
        "ppm": .init(dimensions: [:], scale: 1e-6),
    ]

    // MARK: - Aliases (extracted from UnitAlgebra.aliases)

    /// Spelled-out forms folded at string level before tokenising.
    /// Compound forms like "mol/dm-3" folded first because a slash would
    /// otherwise flip the sign of an exponent that already carries one.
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

    // MARK: - SI Prefixes (extracted from UnitAlgebra.prefixes)

    /// SI prefixes applied only when the remainder is a known atom.
    /// So "mmol" resolves but "mol" is never mis-read as milli-"ol".
    private static let prefixes: [(String, Double)] = [
        ("k", 1000), ("d", 0.1), ("c", 0.01), ("m", 0.001), ("u", 1e-6),
        ("n", 1e-9), ("p", 1e-12), ("da", 10),
    ]
}