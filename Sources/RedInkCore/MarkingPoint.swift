import Foundation

/// How a marking point is decided.
public enum GradingMode: String, Codable, Sendable {
    /// The engine may award or deny the mark.
    case automatic
    /// The engine abstains and the student ticks it — used where the scheme is
    /// genuinely ambiguous, or where the engine has not yet earned the right.
    case selfAssess
    /// A drawn answer (mechanism, displayed formula, graph, table). Shown against
    /// the mark scheme's own diagram; never claimed as auto-marked.
    case diagram
}

/// One markable claim in a mark scheme — approximately one "1" in the marks column.
///
/// This is the atom of the product: partial credit, "you missed this", and the
/// topic rollup all derive from it.
public struct MarkingPoint: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID

    /// The scheme's own label: "M1", "A1", "B1", "C1", or a bare "1"/"2".
    public var code: String
    public var marks: Int

    /// The answer text exactly as the mark scheme words it.
    public var statement: String

    /// Wordings that earn the mark, in addition to the statement itself.
    public var accepts: [String]
    /// Wordings that void it, including the scheme's explicit "NOT" entries.
    public var rejects: [String]
    /// Things to ignore entirely — colour, state, significant figures.
    public var ignores: [String]

    /// true = every clause must appear; false = any one of them earns it.
    public var requiresAll: Bool

    /// e.g. an accuracy mark that is void unless its method mark was earned.
    public var dependsOn: [UUID]

    /// "allow ecf" — error carried forward from a previous part.
    public var ecfAllowed: Bool

    /// "MAX 2" / "OTORE" style caps, applied when this point is awarded.
    public var maxTimeAwardable: Int?

    public var topic: Topic
    public var gradingMode: GradingMode

    /// Examiner guidance shown on the mark sheet.
    public var notes: String?

    /// The verbatim mark-scheme row, so the student can check the engine
    /// rather than trust it.
    public var msRowText: String?

    public init(
        id: UUID = UUID(),
        code: String,
        marks: Int = 1,
        statement: String,
        accepts: [String] = [],
        rejects: [String] = [],
        ignores: [String] = [],
        requiresAll: Bool = false,
        dependsOn: [UUID] = [],
        ecfAllowed: Bool = false,
        maxTimeAwardable: Int? = nil,
        topic: Topic,
        gradingMode: GradingMode = .automatic,
        notes: String? = nil,
        msRowText: String? = nil
    ) {
        self.id = id
        self.code = code
        self.marks = marks
        self.statement = statement
        self.accepts = accepts
        self.rejects = rejects
        self.ignores = ignores
        self.requiresAll = requiresAll
        self.dependsOn = dependsOn
        self.ecfAllowed = ecfAllowed
        self.maxTimeAwardable = maxTimeAwardable
        self.topic = topic
        self.gradingMode = gradingMode
        self.notes = notes
        self.msRowText = msRowText
    }

    /// Forward-compatible decode: anything missing takes a safe default rather
    /// than failing the whole paper.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? "1"
        marks = try c.decodeIfPresent(Int.self, forKey: .marks) ?? 1
        statement = try c.decodeIfPresent(String.self, forKey: .statement) ?? ""
        accepts = try c.decodeIfPresent([String].self, forKey: .accepts) ?? []
        rejects = try c.decodeIfPresent([String].self, forKey: .rejects) ?? []
        ignores = try c.decodeIfPresent([String].self, forKey: .ignores) ?? []
        requiresAll = try c.decodeIfPresent(Bool.self, forKey: .requiresAll) ?? false
        dependsOn = try c.decodeIfPresent([UUID].self, forKey: .dependsOn) ?? []
        ecfAllowed = try c.decodeIfPresent(Bool.self, forKey: .ecfAllowed) ?? false
        maxTimeAwardable = try c.decodeIfPresent(Int.self, forKey: .maxTimeAwardable)
        topic = try c.decodeIfPresent(Topic.self, forKey: .topic) ?? .unknown
        gradingMode = try c.decodeIfPresent(GradingMode.self, forKey: .gradingMode) ?? .automatic
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        msRowText = try c.decodeIfPresent(String.self, forKey: .msRowText)
    }
}
