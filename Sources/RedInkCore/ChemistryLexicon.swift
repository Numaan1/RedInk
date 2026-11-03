import Foundation

/// Name ↔ formula ↔ trivial-name equivalence, as data rather than regex.
///
/// The matcher compares canonicalised text: every known variant of a substance is
/// rewritten to one canonical token on both sides of the comparison, so "ammonia"
/// matches `NH3` and "sulfur dioxide" matches `SO2` without either side needing the
/// other's wording. Keeping this a table means a wrong merge is a one-line fix and a
/// test case, not a regex nobody can read.
public enum ChemistryLexicon {

    /// canonical token -> the wordings that mean it.
    public static let groups: [(String, [String])] = [
        // Water, acids, bases, common reagents
        ("water", ["h2o", "aqua", "distilled water", "deionised water", "deionized water"]),
        ("hydrogen", ["h2", "dihydrogen", "hydrogen gas"]),
        ("oxygen", ["o2", "dioxygen", "oxygen gas"]),
        ("carbon_dioxide", ["co2", "carbon iv oxide", "carboniv oxide"]),
        ("carbon_monoxide", ["co", "carbon ii oxide", "carbonii oxide"]),
        ("ammonia", ["nh3", "ammonia gas"]),
        ("ammonium", ["nh4+", "nh4", "ammonium ion"]),
        ("methane", ["ch4"]),
        ("ethane", ["c2h6"]),
        ("ethene", ["c2h4"]),
        ("ethyne", ["c2h2", "acetylene"]),
        ("propane", ["c3h8"]),
        ("butane", ["c4h10"]),
        ("ethanol", ["c2h5oh", "ch3ch2oh", "alcohol"]),
        ("methanol", ["ch3oh"]),
        ("propanoic_acid", ["c2h5cooh", "ch3ch2cooh"]),
        ("ethanoic_acid", ["ch3cooh", "acetic acid", "glacial ethanoic"]),
        ("methanoic_acid", ["hcooh", "formic acid"]),
        ("hydrochloric_acid", ["hcl", "hydrogen chloride", "concentrated hydrochloric"]),
        ("sulfuric_acid", ["h2so4", "sulphuric acid", "sulphuric"]),
        ("nitric_acid", ["hno3"]),
        ("ethanoic anhydride", ["acetic anhydride"]),
        ("sodium_hydroxide", ["naoh", "caustic soda"]),
        ("potassium_hydroxide", ["koh"]),
        ("calcium_hydroxide", ["caoh2", "slaked lime"]),
        ("limewater", ["calcium hydroxide solution"]),
        ("sodium_carbonate", ["na2co3", "washing soda"]),
        ("sodium_hydrogencarbonate", ["nahco3", "na hco3", "sodium bicarbonate", "bicarbonate of soda"]),
        ("calcium_carbonate", ["caco3", "limestone", "marble", "chalk"]),
        ("silver_nitrate", ["agno3"]),
        ("barium_chloride", ["bacl2"]),
        ("barium_nitrate", ["bano32"]),
        ("lead_nitrate", ["pbno32"]),
        ("copper_sulfate", ["cuso4", "cupric sulfate", "cupric sulphate"]),
        ("anhydrous_copper_sulfate", ["white cuso4"]),
        ("hydrated_copper_sulfate", ["blue cuso4", "cuso4.5h2o"]),
        ("iron_ii", ["fe2+", "fe ii", "ferrous", "ironii"]),
        ("iron_iii", ["fe3+", "fe iii", "ferric", "ironiii"]),
        ("copper_ii", ["cu2+", "cupric", "copperii"]),
        ("aluminium_oxide", ["al2o3"]),
        ("sodium_oxide", ["na2o"]),
        ("magnesium_oxide", ["mgo"]),
        ("sulfur_dioxide", ["so2", "sulphur dioxide", "sulphur di oxide"]),
        ("sulfur_trioxide", ["so3", "sulphur trioxide"]),
        ("chlorine", ["cl2"]),
        ("bromine", ["br2"]),
        ("iodine", ["i2"]),
        ("hydrogen_bromide", ["hbr"]),
        ("hydrogen_iodide", ["hi"]),
        ("sodium_chloride", ["nacl", "brine"]),
        ("potassium_iodide", ["ki"]),
        ("sodium_bromide", ["nabr"]),
        ("magnesium", ["mg metal", "mg ribbon", "mg"]),
        ("calcium", ["ca"]),
        ("sodium", ["na"]),
        ("potassium", ["k"]),
        ("aluminium", ["al"]),
        ("zinc", ["zn"]),
        ("iron", ["fe"]),
        ("copper", ["cu"]),
        ("platinum", ["pt"]),
        ("vanadium", ["v"]),
        ("vanadium_oxide", ["v2o5", "vanadium(v) oxide", "vanadium pentoxide"]),
        ("iron_catalyst", ["finely divided iron", "iron catalyst"]),
        ("nickel", ["ni"]),
        ("acidified_potassium_manganate", ["kmno4", "acidified manganate", "manganate(vii)"]),
        ("potassium_dichromate", ["k2cr2o7", "acidified dichromate", "dichromate(vi)"]),
        ("bromine_water", ["bromine water"]),
        ("fehlings", ["fehling's solution", "fehling solution"]),
        ("tollens", ["tollens' reagent", "silver mirror reagent", "ammoniacal silver nitrate"]),
        ("universal_indicator", ["universal ind"]),
        ("litmus", ["blue litmus", "red litmus"]),
        ("propanone", ["acetone"]),
        ("glucose", ["c6h12o6"]),

        // Observation vocabulary — mark schemes accept any of these for the same mark
        ("effervescence", ["fizzing", "bubbles", "bubble", "gas given off", "gas evolved",
                           "gas produced", "brisk effervescence"]),
        ("precipitate", ["solid forms", "a solid", "cloudiness", "turns milky", "milky",
                         "insoluble solid"]),
        ("dissolves", ["dissolve", "soluble", "disappears", "disappear"]),
        ("melting_point", ["m.pt", "mp", "melting pt"]),
        ("boiling_point", ["b.pt", "bp", "boiling pt"]),
        ("endothermic", ["takes in heat", "absorbs heat", "heat absorbed", "temperature falls",
                         "temp decreases", "gets colder"]),
        ("exothermic", ["gives out heat", "releases heat", "heat released", "temperature rises",
                        "temp increases", "gets hotter"]),
        ("colourless", ["no colour", "no color", "colorless", "remains colourless"]),
        ("white", ["colour white"]),
        ("blue", ["blue colour", "blue colour solution"]),
        ("green", ["green colour", "light green"]),
        ("yellow", ["pale yellow", "yellow colour"]),
        ("orange", ["orange colour"]),
        ("red_brown", ["reddish brown", "dark brown", "brown"]),
        ("purple", ["violet", "pink", "magenta"]),
        ("sharp", ["pointed", "defined"]),
        ("anhydrous", ["without water"]),
        ("hydrated", ["with water", "water of crystallisation"]),
        ("saturated", ["no more dissolves"]),
        ("dilute", ["low concentration"]),
        ("concentrated", ["high concentration"]),
        ("equilibrium", ["dynamic equilibrium"]),
        ("catalyst", ["catalyzer", "speeds up the reaction", "increases the rate"]),
        ("yield", ["amount produced", "percentage yield"]),
        ("forward", ["to the right", "towards products"]),
        ("backward", ["to the left", "towards reactants"]),
        ("increase", ["rises", "higher", "greater", "larger", "goes up", "increases"]),
        ("decrease", ["falls", "lower", "smaller", "goes down", "decreases", "reduces"]),
        ("neutralisation", ["neutralization", "acid plus base", "acid and base"]),
        ("oxidation", ["loss of electrons", "gain of oxygen", "increase in oxidation number"]),
        ("reduction", ["gain of electrons", "loss of oxygen", "decrease in oxidation number"]),
        ("redox", ["oxidation reduction"]),
        ("isomer", ["structural isomer", "same molecular formula"]),
        ("homologous_series", ["same general formula", "same functional group"]),
        ("functional_group", ["reactive group"]),
        ("macromolecular", ["giant covalent", "giant molecular", "giant structure"]),
        ("giant_ionic", ["lattice of ions", "giant ionic lattice"]),
        ("simple_molecular", ["small molecules", "finite molecules", "discrete molecules"]),
        ("delocalised", ["delocalized", "mobile electrons", "free electrons"]),
        ("lattice", ["regular arrangement", "repeating pattern"]),
        ("lone_pair", ["unshared pair", "non-bonding pair"]),
        ("dative", ["coordinate bond", "donor bond"]),
        ("ionic_bond", ["electrostatic attraction between ions"]),
        ("covalent_bond", ["shared pair of electrons", "sharing of electrons"]),
        ("electronegative", ["pulls electrons", "attracts bonding electrons"]),
        ("shielding", ["screening", "inner shells repel"]),

        // Kept last: these are single common words that other groups quote inside
        // longer phrases, so substituting them early would break those phrases.
        ("equal", ["same", "equivalent", "identical"]),
    ]

    /// Rewrites every known variant to its canonical token. Applied to both the
    /// student's answer and the mark scheme's statement before comparison, so the
    /// two sides meet in one vocabulary.
    public static func canonicalise(_ normalisedText: String) -> String {
        var out = " " + normalisedText + " "
        for (canonical, variants) in groups {
            let token = "[\(canonical)]"
            for variant in variants.sorted(by: { $0.count > $1.count }) {
                let needle = " " + variant + " "
                out = out.replacingOccurrences(of: needle, with: " " + token + " ")
            }
        }
        // Also canonicalise the canonical name itself, spelled with underscores
        // (as the table writes it) and with spaces (as a sentence would).
        for (canonical, _) in groups {
            for spelling in [canonical, canonical.replacingOccurrences(of: "_", with: " ")] {
                out = out.replacingOccurrences(of: " " + spelling + " ", with: " [\(canonical)] ")
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// True when two already-canonicalised texts mean the same thing.
    public static func shareCanonical(_ a: String, _ b: String) -> Bool {
        let x = Set(tokenLabels(a))
        let y = Set(tokenLabels(b))
        return !x.isDisjoint(with: y)
    }

    public static func tokenLabels(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        var inside = false
        for ch in s {
            if ch == "[" { inside = true; current = "" }
            else if ch == "]" { if inside { out.append(current) }; inside = false }
            else if inside { current.append(ch) }
        }
        return out
    }
}
