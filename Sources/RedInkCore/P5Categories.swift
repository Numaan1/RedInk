import Foundation

/// Paper 4 (planning/analysis) and Paper 5 (Q1) award marks for *kinds* of
/// statement, not for particular words: a "method" mark, an "observation" mark, a
/// "suitability" mark. So the categories have to be structural, and a marking point
/// declares which category it wants.
///
/// A point whose category is set but whose statement does not match the category's
/// shape is authored wrong — the validator flags it rather than the engine guessing.
public enum StatementCategory: String, Codable, CaseIterable, Sendable {
    case procedure
    case measurement
    case observation
    case conclusion
    case safety
    case suitability
    case controlVariable
    case none

    /// The label the mark sheet shows next to the point.
    public var title: String {
        switch self {
        case .procedure: return "Method"
        case .measurement: return "Measurement"
        case .observation: return "Observation"
        case .conclusion: return "Conclusion"
        case .safety: return "Safety"
        case .suitability: return "Suitability"
        case .controlVariable: return "Control variable"
        case .none: return "Statement"
        }
    }
}

/// The six frames Paper 5 marking is organised around, used by `Paper5PlanView`.
public enum PlanFrame: String, Codable, CaseIterable, Sendable {
    case procedure, measurement, observation, conclusion, safety, suitability

    public var prompt: String {
        switch self {
        case .procedure: return "What you do, in order."
        case .measurement: return "What you measure, and with what."
        case .observation: return "What you see, and when you stop."
        case .conclusion: return "What the result means."
        case .safety: return "How you do it without harm."
        case .suitability: return "Why this way is the right way."
        }
    }

    public var category: StatementCategory {
        switch self {
        case .procedure: return .procedure
        case .measurement: return .measurement
        case .observation: return .observation
        case .conclusion: return .conclusion
        case .safety: return .safety
        case .suitability: return .suitability
        }
    }

    /// Where an answer fragment is best treated as belonging to this frame.
    public var dictionary: [String] { P5Categories.dictionary[category] ?? [] }
}

public enum P5Categories {

    /// Wordings that indicate each kind of statement. Deliberately generous: these
    /// only ever *support* a verdict, and a category with no signal becomes
    /// `unclear` rather than a zero.
    public static let dictionary: [StatementCategory: [String]] = [
        .procedure: [
            "heat", "heat under reflux", "reflux", "warm", "shake", "stir", "mix", "add",
            "filter", "distil", "distill", "evaporate", "dry", "dry in a funnel",
            "recrystallise", "recrystallize", "wash", "rinse", "titrate", "pipette",
            "measure out", "weigh", "dissolve", "make up to", "leave", "wait",
            "separating funnel", "fractional distillation", "crystallise", "precipitate out",
            "excess", "boiling tube", "water bath", "condenser", "funnel", "residue",
            "filtrate", "anhydrous", "desiccator",
        ],
        .measurement: [
            "measure", "measuring", "record", "read", "read the", "note the",
            "thermometer", "balance", "mass", "weigh", "volume", "burette", "pipette",
            "measuring cylinder", "stopwatch", "clock", "timer", "colorimeter",
            "colorimeter reading", "ph meter", "gas syringe", "to the nearest",
            "constant mass", "repeat", "average", "mean", "initial", "final",
            "same time interval", "every 30 seconds", "until no further",
        ],
        .observation: [
            "colour changes", "color changes", "turns", "goes from", "changes from",
            "effervescence", "fizzing", "bubbles", "precipitate", "solid forms",
            "no longer dissolves", "constant mass", "constant temperature",
            "until the colour just", "endpoint", "permanent pink", "neutral",
            "temperature reaches", "readings stable", "colourless to",
        ],
        .conclusion: [
            "therefore", "so the", "this shows", "this means", "indicating",
            "the answer is", "highest yield", "fastest", "most effective",
            "because the", "which proves", "can be calculated by",
            "the ion present is", "it is a", "primary alcohol", "aldehyde",
        ],
        .safety: [
            "safety", "safety goggles", "goggles", "glove", "gloves", "tongs",
            "eye protection", "mask", "fume cupboard", "ventilated", "face mask",
            "careful", "risk", "hazard", "toxic", "corrosive", "flammable",
            "open flame", "hot", "wash hands", "tie back hair", "lay down the burette",
        ],
        .suitability: [
            "because", "since", "as it is", "so that", "more accurate", "more precise",
            "suitable", "appropriate", "better", "avoids", "prevents", "ensures",
            "reduces error", "minimise heat loss", "reduces heat loss",
            "insulated", "lid", "draft shield", "large range", "safe to use",
            "too dangerous", "too slow", "too fast", "readable scale",
            "0 to 50", "nearest 1", "smallest division", "error is small",
        ],
        .controlVariable: [
            "same", "equal", "constant", "kept the same", "controlled",
            "the same concentration", "same volume", "same mass", "same temperature",
            "same surface area", "same amount", "identical", "fixed",
            "only variable", "independent variable", "fair test",
        ],
        .none: [],
    ]

    /// Words that make a "measurement" statement actually gradeable — a measuring
    /// instrument or a quantity with units. Cambridge awards the mark for naming what
    /// is measured, not for the verb.
    public static let measurableQuantities: [String] = [
        "mass", "volume", "temperature", "time", "ph", "height", "distance",
        "concentration", "amount", "rate", "colour", "absorbance", "pressure",
        "number of drops", "temperature change", "change in mass", "change in volume",
    ]

    /// Comparative wording that only earns a control mark when it is attached to a
    /// quantity — "same" alone is not a control variable.
    public static func controlSignal(in canonicalised: String) -> Bool {
        let controls = dictionary[.controlVariable] ?? []
        guard controls.contains(where: { canonicalised.contains(" " + $0 + " ") || canonicalised.contains($0) })
        else { return false }
        return measurableQuantities.contains { canonicalised.contains($0) }
    }
}
