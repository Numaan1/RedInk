import Foundation

/// Syllabus topics for Cambridge International AS & A Level Chemistry (9701).
///
/// Marking points are tagged with a topic, not questions: one question
/// legitimately spans two topics and the revision rollup wants the finer grain.
public enum Topic: String, Codable, CaseIterable, Sendable {
    case atomicStructure = "atomic_structure"
    case bondingStructure = "bonding_structure"
    case stoichiometry = "stoichiometry"
    case statesOfMatter = "states_of_matter"
    case thermochemistry = "thermochemistry"
    case entropyFreeEnergy = "entropy_free_energy"
    case kinetics = "kinetics"
    case equilibrium = "equilibrium_kc_kp"
    case redoxElectrode = "redox_electrode"
    case acidsBases = "acids_bases_ph"
    case ionicEquilibria = "ionic_equilibria_buffers"
    case solubilityProduct = "solubility_ksp"
    case latticeEnergy = "lattice_energy"

    case periodicityPeriod3 = "periodicity_period3"
    case group2 = "group_2"
    case group17 = "group_17_halogens"
    case nitrogenSulfur = "nitrogen_sulfur"
    case transitionMetals = "transition_metals"
    case inorganicUnknowns = "inorganic_unknowns"

    case alkanesRadical = "alkanes_radical"
    case alkenesAddition = "alkenes_addition"
    case halogenoalkanes = "halogenoalkanes_substitution_elimination"
    case alcohols = "alcohols"
    case carbonyls = "carbonyls_aldehydes_ketones"
    case carboxylicAcidsEsters = "carboxylic_acids_esters_acyl"
    case aromaticChemistry = "aromatic_benzene"
    case aminesProteins = "amines_amino_acids_proteins"
    case opticalIsomerism = "optical_isomerism"
    case polymers = "polymers"
    case organicSynthesis = "organic_synthesis_routes"

    case instrumentalAnalysis = "mass_spec_ir_nmr"
    case chromatographyTitration = "chromatography_titration"
    case qualitativeTests = "qualitative_tests"
    case preparationPurification = "preparation_purification"
    case planningEvaluation = "planning_evaluation"
    case riskAssessment = "risk_assessment"

    case unknown = "unknown"

    public enum Group: String, Sendable {
        case physical, inorganic, organic, analytical, unknown
    }

    public var group: Group {
        switch self {
        case .atomicStructure, .bondingStructure, .stoichiometry, .statesOfMatter,
              .thermochemistry, .entropyFreeEnergy, .kinetics, .equilibrium,
              .redoxElectrode, .acidsBases, .ionicEquilibria, .solubilityProduct,
              .latticeEnergy:
            return .physical
        case .periodicityPeriod3, .group2, .group17, .nitrogenSulfur,
             .transitionMetals, .inorganicUnknowns:
            return .inorganic
        case .alkanesRadical, .alkenesAddition, .halogenoalkanes, .alcohols,
             .carbonyls, .carboxylicAcidsEsters, .aromaticChemistry,
             .aminesProteins, .opticalIsomerism, .polymers, .organicSynthesis:
            return .organic
        case .instrumentalAnalysis, .chromatographyTitration, .qualitativeTests,
             .preparationPurification, .planningEvaluation, .riskAssessment:
            return .analytical
        case .unknown:
            return .unknown
        }
    }

    /// How it should read in the revision advice, not the machine key.
    public var title: String {
        switch self {
        case .atomicStructure: return "Atomic structure"
        case .bondingStructure: return "Bonding and structure"
        case .stoichiometry: return "Stoichiometry and moles"
        case .statesOfMatter: return "States of matter"
        case .thermochemistry: return "Thermochemistry"
        case .entropyFreeEnergy: return "Entropy and free energy"
        case .kinetics: return "Rate of reaction"
        case .equilibrium: return "Chemical equilibrium"
        case .redoxElectrode: return "Redox and electrode potential"
        case .acidsBases: return "Acids, bases and pH"
        case .ionicEquilibria: return "Ionic equilibria and buffers"
        case .solubilityProduct: return "Solubility product"
        case .latticeEnergy: return "Lattice energy"
        case .periodicityPeriod3: return "Periodicity of Period 3"
        case .group2: return "Group 2"
        case .group17: return "Group 17 halogens"
        case .nitrogenSulfur: return "Nitrogen and sulfur"
        case .transitionMetals: return "Transition metals"
        case .inorganicUnknowns: return "Inorganic qualitative analysis"
        case .alkanesRadical: return "Alkanes and radical substitution"
        case .alkenesAddition: return "Alkenes and addition"
        case .halogenoalkanes: return "Halogenoalkanes"
        case .alcohols: return "Alcohols"
        case .carbonyls: return "Aldehydes and ketones"
        case .carboxylicAcidsEsters: return "Carboxylic acids, esters and acyl chlorides"
        case .aromaticChemistry: return "Aromatic chemistry"
        case .aminesProteins: return "Amines, amino acids and proteins"
        case .opticalIsomerism: return "Optical isomerism"
        case .polymers: return "Polymers"
        case .organicSynthesis: return "Organic synthesis routes"
        case .instrumentalAnalysis: return "Mass spectrometry, IR and NMR"
        case .chromatographyTitration: return "Chromatography and titration"
        case .qualitativeTests: return "Qualitative tests"
        case .preparationPurification: return "Preparation and purification"
        case .planningEvaluation: return "Planning and evaluation"
        case .riskAssessment: return "Risk assessment"
        case .unknown: return "Uncategorised"
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Topic(rawValue: raw) ?? .unknown
    }
}
