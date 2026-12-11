import Foundation

public enum PaperComponent: String, Codable, Sendable {
    case paper2 = "2"
    case paper4 = "4"
    case paper5 = "5"
}

public enum PaperSection: String, Codable, Sendable {
    case structured
    case planning
    case analysis
    case evaluation
}

/// What kind of answer a part expects — decides the capture surface and whether
/// the engine is allowed to have an opinion at all.
public enum AnswerKind: String, Codable, Sendable {
    case text
    case numeric
    case formula
    case equation
    case drawing
    case table
    case plan
}

/// A mark scheme's numeric expectation: value, how far out is tolerated, and the
/// unit dimension it must carry.
public struct NumericExpectation: Codable, Hashable, Sendable {
    public enum Tolerance: Codable, Hashable, Sendable {
        case percent(Double)
        case absolute(Double)
        case significantFigures(Int)

        /// Authored mark schemes write `"tolerance": { "percent": 2.5 }`. The
        /// representation Swift would synthesise for this enum buries the number
        /// under `"_0"`, which no one is going to type by hand and the extraction
        /// CLI should never have to know about — so both forms are read, and the
        /// readable one is written.
        private enum Case: String, CodingKey, CaseIterable {
            case percent, absolute, significantFigures
        }

        public init(from decoder: Decoder) throws {
            let outer = try decoder.container(keyedBy: Case.self)
            guard let kind = outer.allKeys.first else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                         debugDescription: "tolerance has no case"))
            }
            func number() throws -> Double {
                if let v = try? outer.decode(Double.self, forKey: kind) { return v }
                if let boxed = try? outer.decode([String: Double].self, forKey: kind), let v = boxed.values.first { return v }
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                         debugDescription: "tolerance wants a number"))
            }
            func wholeNumber() throws -> Int {
                if let v = try? outer.decode(Int.self, forKey: kind) { return v }
                if let boxed = try? outer.decode([String: Int].self, forKey: kind), let v = boxed.values.first { return v }
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                         debugDescription: "significantFigures wants a whole number"))
            }
            switch kind {
            case .percent: self = .percent(try number())
            case .absolute: self = .absolute(try number())
            case .significantFigures: self = .significantFigures(try wholeNumber())
            }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Case.self)
            switch self {
            case .percent(let v): try c.encode(v, forKey: .percent)
            case .absolute(let v): try c.encode(v, forKey: .absolute)
            case .significantFigures(let n): try c.encode(n, forKey: .significantFigures)
            }
        }
    }

    public var value: Double
    public var tolerance: Tolerance
    /// Canonical dimension key, e.g. "energy_per_mol", "concentration", "none".
    public var unitDimension: String
    /// Minimum significant figures the scheme demands, when it demands any.
    public var minSigFigs: Int?
    /// Marks awarded for the method alone, so a right answer with no working
    /// scores 1/2 rather than 2/2 or 0/2.
    public var methodMarks: Int?
    /// Marks awarded for the accuracy of the final value.
    public var accuracyMarks: Int?

    public init(
        value: Double,
        tolerance: Tolerance = .percent(2.5),
        unitDimension: String = "none",
        minSigFigs: Int? = nil,
        methodMarks: Int? = nil,
        accuracyMarks: Int? = nil
    ) {
        self.value = value
        self.tolerance = tolerance
        self.unitDimension = unitDimension
        self.minSigFigs = minSigFigs
        self.methodMarks = methodMarks
        self.accuracyMarks = accuracyMarks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = try c.decode(Double.self, forKey: .value)
        tolerance = try c.decodeIfPresent(Tolerance.self, forKey: .tolerance) ?? .percent(2.5)
        unitDimension = try c.decodeIfPresent(String.self, forKey: .unitDimension) ?? "none"
        minSigFigs = try c.decodeIfPresent(Int.self, forKey: .minSigFigs)
        methodMarks = try c.decodeIfPresent(Int.self, forKey: .methodMarks)
        accuracyMarks = try c.decodeIfPresent(Int.self, forKey: .accuracyMarks)
    }
}

/// The piece of the printed paper a part asks from.
///
/// The student reads the question as it was set — figure, table, graph and all —
/// rather than as the words the importer recovered, because a Paper 4 question
/// without its figure is not the question. The words are still parsed, for the
/// marking engine and for topical search; the crop is what is shown.
public struct QuestionCrop: Codable, Hashable, Sendable {
    /// One-based page in the source PDF.
    public var pageNumber: Int
    /// `[x, y, width, height]` in PDF points, measured from the top-left of the
    /// page, in the same space as the words the importer read. A part that runs
    /// over a page break is simply two crops, shown one above the other.
    public var rect: [Double]

    public init(pageNumber: Int, rect: [Double]) {
        self.pageNumber = pageNumber
        self.rect = rect
    }

    public var x: Double { rect.count > 0 ? rect[0] : 0 }
    public var y: Double { rect.count > 1 ? rect[1] : 0 }
    public var width: Double { rect.count > 2 ? rect[2] : 0 }
    public var height: Double { rect.count > 3 ? rect[3] : 0 }

    /// A crop tall enough to be read, on a page that exists.
    public var isUsable: Bool {
        pageNumber > 0 && rect.count == 4 && width > 20 && height > 8 && x >= 0 && y >= 0
    }
}

public struct QuestionPart: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID

    /// Display and grading key, e.g. "(b)" or "(b)(ii)".
    public var label: String
    public var text: String
    /// The printed `[3]`.
    public var marks: Int

    public var answerKind: AnswerKind
    public var expectedUnit: String?
    public var numericTarget: NumericExpectation?
    public var markingPoints: [MarkingPoint]

    /// Where the part is printed, for the question image.
    public var crops: [QuestionCrop]

    /// Falls back to the first marking point's topic when unset.
    public var reviseTopic: Topic?

    /// A cap printed on the part itself, e.g. "MAX 2".
    public var maxAwardable: Int?

    public init(
        id: UUID = UUID(),
        label: String,
        text: String,
        marks: Int,
        answerKind: AnswerKind = .text,
        expectedUnit: String? = nil,
        numericTarget: NumericExpectation? = nil,
        markingPoints: [MarkingPoint],
        crops: [QuestionCrop] = [],
        reviseTopic: Topic? = nil,
        maxAwardable: Int? = nil
    ) {
        self.id = id
        self.label = label
        self.text = text
        self.marks = marks
        self.answerKind = answerKind
        self.expectedUnit = expectedUnit
        self.numericTarget = numericTarget
        self.markingPoints = markingPoints
        self.crops = crops
        self.reviseTopic = reviseTopic
        self.maxAwardable = maxAwardable
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? "(a)"
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        marks = try c.decodeIfPresent(Int.self, forKey: .marks) ?? 0
        answerKind = try c.decodeIfPresent(AnswerKind.self, forKey: .answerKind) ?? .text
        expectedUnit = try c.decodeIfPresent(String.self, forKey: .expectedUnit)
        numericTarget = try c.decodeIfPresent(NumericExpectation.self, forKey: .numericTarget)
        markingPoints = try c.decodeIfPresent([MarkingPoint].self, forKey: .markingPoints) ?? []
        crops = try c.decodeIfPresent([QuestionCrop].self, forKey: .crops) ?? []
        reviseTopic = try c.decodeIfPresent(Topic.self, forKey: .reviseTopic)
        maxAwardable = try c.decodeIfPresent(Int.self, forKey: .maxAwardable)
    }

    public var topic: Topic {
        if let reviseTopic { return reviseTopic }
        return markingPoints.first?.topic ?? .unknown
    }
}

public struct StructuredQuestion: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID

    public var number: Int
    /// Shared stem or preface above the parts.
    public var text: String
    public var parts: [QuestionPart]
    /// Where the question's shared stem is printed.
    public var crops: [QuestionCrop]
    public var section: PaperSection?

    public init(
        id: UUID = UUID(),
        number: Int,
        text: String,
        parts: [QuestionPart],
        crops: [QuestionCrop] = [],
        section: PaperSection? = nil
    ) {
        self.id = id
        self.number = number
        self.text = text
        self.parts = parts
        self.crops = crops
        self.section = section
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        number = try c.decodeIfPresent(Int.self, forKey: .number) ?? 0
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        parts = try c.decodeIfPresent([QuestionPart].self, forKey: .parts) ?? []
        crops = try c.decodeIfPresent([QuestionCrop].self, forKey: .crops) ?? []
        section = try c.decodeIfPresent(PaperSection.self, forKey: .section)
    }

    public var totalMarks: Int { parts.reduce(0) { $0 + $1.marks } }
}

public struct WrittenPaper: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID

    public var title: String
    public var syllabus: String
    /// "21"/"22"/"41"/"53" — the variant slot, same string shape as Paper 1's variant.
    public var component: String
    public var paperType: PaperComponent
    public var session: String
    public var year: Int
    public var questions: [StructuredQuestion]

    /// Gates migration; a v1 file must still load after the schema moves.
    public var schemaVersion: Int

    public var qpFileName: String?
    public var msFileName: String?
    public var isBundled: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        syllabus: String = "9701",
        component: String,
        paperType: PaperComponent,
        session: String,
        year: Int,
        questions: [StructuredQuestion],
        schemaVersion: Int = 1,
        qpFileName: String? = nil,
        msFileName: String? = nil,
        isBundled: Bool = false
    ) {
        self.id = id
        self.title = title
        self.syllabus = syllabus
        self.component = component
        self.paperType = paperType
        self.session = session
        self.year = year
        self.questions = questions
        self.schemaVersion = schemaVersion
        self.qpFileName = qpFileName
        self.msFileName = msFileName
        self.isBundled = isBundled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled paper"
        syllabus = try c.decodeIfPresent(String.self, forKey: .syllabus) ?? "9701"
        component = try c.decodeIfPresent(String.self, forKey: .component) ?? ""
        paperType = try c.decodeIfPresent(PaperComponent.self, forKey: .paperType) ?? .paper2
        session = try c.decodeIfPresent(String.self, forKey: .session) ?? ""
        year = try c.decodeIfPresent(Int.self, forKey: .year) ?? 0
        questions = try c.decodeIfPresent([StructuredQuestion].self, forKey: .questions) ?? []
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        qpFileName = try c.decodeIfPresent(String.self, forKey: .qpFileName)
        msFileName = try c.decodeIfPresent(String.self, forKey: .msFileName)
        isBundled = try c.decodeIfPresent(Bool.self, forKey: .isBundled) ?? false
    }

    public var totalMarks: Int { questions.reduce(0) { $0 + $1.totalMarks } }

    public var allParts: [(question: StructuredQuestion, part: QuestionPart)] {
        questions.flatMap { question in question.parts.map { (question, $0) } }
    }
}
