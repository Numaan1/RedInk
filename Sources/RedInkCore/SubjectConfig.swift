import Foundation

/// Configuration for a subject's units, numeric conventions, and marking rules.
///
/// This struct holds all subject-specific data that was previously hardcoded
/// in `UnitAlgebra` and `MarkingEngine`. Each subject (Chemistry, Biology, Physics)
/// provides its own `SubjectConfig` implementation.
///
/// The default `ChemistrySubjectConfig.shared` preserves the existing Cambridge
/// 9701 behavior exactly.
public struct SubjectConfig: Sendable {

    /// Unit atom definition: base dimensions and scale factor.
    public struct UnitAtom: Hashable, Sendable {
        public var dimensions: [String: Double]
        public var scale: Double

        public init(dimensions: [String: Double], scale: Double) {
            self.dimensions = dimensions
            self.scale = scale
        }

        public static let dimensionless = UnitAtom(dimensions: [:], scale: 1)
    }

    /// Atom table: unit symbol → (dimensions, scale).
    /// Keys are the canonical unit symbols after alias folding.
    public let units: [String: UnitAtom]

    /// Spelled-out form aliases folded at string level before tokenising.
    /// Longest keys first so "deg c" folds before "deg".
    public let aliases: [(String, String)]

    /// SI prefixes applied when the remainder is a known atom.
    /// Order: longest prefix first to avoid mis-parsing (e.g., "mmol" vs "mol").
    public let prefixes: [(String, Double)]

    /// Row code prefixes that indicate a numeric marking point.
    /// Chemistry uses ["M", "A"] for method/accuracy marks.
    public let numericRowPrefixes: Set<String>

    /// Row code prefixes that indicate a method mark specifically.
    /// Chemistry uses ["M"] for method marks.
    public let methodMarkPrefixes: Set<String>

    /// Whether significant figures are checked against `minSigFigs`.
    public let significantFiguresRequired: Bool

    /// Whether error-carried-forward (ECF) is enabled for this subject.
    public let ecfEnabled: Bool

    /// Whether a method mark requires visible working (Cambridge convention).
    public let methodMarkRequiresWorking: Bool

    public init(
        units: [String: UnitAtom],
        aliases: [(String, String)],
        prefixes: [(String, Double)],
        numericRowPrefixes: Set<String> = ["M", "A"],
        methodMarkPrefixes: Set<String> = ["M"],
        significantFiguresRequired: Bool = true,
        ecfEnabled: Bool = true,
        methodMarkRequiresWorking: Bool = true
    ) {
        self.units = units
        self.aliases = aliases
        self.prefixes = prefixes
        self.numericRowPrefixes = numericRowPrefixes
        self.methodMarkPrefixes = methodMarkPrefixes
        self.significantFiguresRequired = significantFiguresRequired
        self.ecfEnabled = ecfEnabled
        self.methodMarkRequiresWorking = methodMarkRequiresWorking
    }
}