import Foundation

/// The engine's answer to "did I get this mark?".
///
/// `unclear` is the load-bearing case: it is what lets the app abstain instead of
/// asserting a false zero, which is the single fastest way to lose a student's trust.
public enum MPVerdict: String, Codable, CaseIterable, Sendable {
    /// The machine verified it. Counts toward topic mastery.
    case earned
    /// The machine verified its absence. Counts toward topic mastery.
    case notEarned
    /// The machine cannot tell — the student decides.
    case unclear
    /// The student ticked it themselves, after being shown the mark scheme.
    case selfAssessed
    /// Nothing was written for this part.
    case notAttempted

    public var isVerified: Bool { self == .earned || self == .notEarned }
    public var countsAsMark: Bool { self == .earned || self == .selfAssessed }
    /// Only machine decisions feed the revision advice.
    public var marksTheStudentMissed: Bool { self == .notEarned }
}

public enum MarkingSource: String, Codable, Sendable {
    case practice
    case exam
    case drill
}

/// One marking point, decided.
public struct MarkingPointResult: Identifiable, Codable, Hashable, Sendable {
    /// Distinct from the marking point's own id, so one result row per decision.
    public let id: UUID
    public var markingPointID: UUID
    public var code: String
    public var statement: String
    public var marks: Int
    public var awarded: Int
    public var verdict: MPVerdict
    public var topic: Topic
    public var gradingMode: GradingMode

    /// The fragment of the student's own answer the engine keyed on — shown on
    /// missed rows so the verdict is checkable rather than mysterious.
    public var evidence: String?
    /// Plain-English reason, e.g. "unit dimension was mass/volume, expected energy/mol".
    public var reason: String?
    /// Why the engine abstained, when it did.
    public var abstainReason: String?
    /// The verbatim mark-scheme row, always available for audit.
    public var msRowText: String?
    public var notes: String?

    public init(
        id: UUID = UUID(),
        markingPointID: UUID,
        code: String,
        statement: String,
        marks: Int,
        awarded: Int,
        verdict: MPVerdict,
        topic: Topic,
        gradingMode: GradingMode,
        evidence: String? = nil,
        reason: String? = nil,
        abstainReason: String? = nil,
        msRowText: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.markingPointID = markingPointID
        self.code = code
        self.statement = statement
        self.marks = marks
        self.awarded = awarded
        self.verdict = verdict
        self.topic = topic
        self.gradingMode = gradingMode
        self.evidence = evidence
        self.reason = reason
        self.abstainReason = abstainReason
        self.msRowText = msRowText
        self.notes = notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        markingPointID = try c.decodeIfPresent(UUID.self, forKey: .markingPointID) ?? UUID()
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? "1"
        statement = try c.decodeIfPresent(String.self, forKey: .statement) ?? ""
        marks = try c.decodeIfPresent(Int.self, forKey: .marks) ?? 1
        awarded = try c.decodeIfPresent(Int.self, forKey: .awarded) ?? 0
        verdict = try c.decodeIfPresent(MPVerdict.self, forKey: .verdict) ?? .unclear
        topic = try c.decodeIfPresent(Topic.self, forKey: .topic) ?? .unknown
        gradingMode = try c.decodeIfPresent(GradingMode.self, forKey: .gradingMode) ?? .automatic
        evidence = try c.decodeIfPresent(String.self, forKey: .evidence)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        abstainReason = try c.decodeIfPresent(String.self, forKey: .abstainReason)
        msRowText = try c.decodeIfPresent(String.self, forKey: .msRowText)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }
}

/// A part's tally. Verified and self-assessed marks are kept apart on purpose —
/// a student who self-ticked five marks must not see them pooled with marks the
/// machine actually checked.
public struct PartMark: Codable, Hashable, Sendable {
    public var autoEarned: Int
    public var autoPossible: Int
    public var selfEarned: Int
    public var selfPossible: Int
    public var unclearMarks: Int
    public var unclearCount: Int

    public init(autoEarned: Int = 0, autoPossible: Int = 0,
                selfEarned: Int = 0, selfPossible: Int = 0,
                unclearMarks: Int = 0, unclearCount: Int = 0) {
        self.autoEarned = autoEarned
        self.autoPossible = autoPossible
        self.selfEarned = selfEarned
        self.selfPossible = selfPossible
        self.unclearMarks = unclearMarks
        self.unclearCount = unclearCount
    }

    /// Machine-verified marks only — the number topic mastery trusts.
    public var verifiedEarned: Int { autoEarned }
    public var verifiedPossible: Int { autoPossible }

    /// What is printed as `3/7`.
    public var displayedEarned: Int { autoEarned + selfEarned }

    /// Marks still owed to the student's own decision.
    public var unresolvedMarks: Int { unclearMarks }

    /// True while the score is not final — the UI must say so.
    public var isProvisional: Bool { unclearCount > 0 }

    public static func tally(of results: [MarkingPointResult]) -> PartMark {
        var out = PartMark()
        for r in results {
            switch r.verdict {
            case .earned:
                out.autoPossible += r.marks
                out.autoEarned += r.awarded
            case .notEarned:
                out.autoPossible += r.marks
            case .selfAssessed:
                out.selfPossible += r.marks
                out.selfEarned += r.awarded
            case .unclear:
                out.unclearMarks += r.marks
                out.unclearCount += 1
            case .notAttempted:
                break
            }
        }
        return out
    }
}

/// One marked attempt at one part. This is what persists.
public struct MarkResult: Identifiable, Codable, Sendable {
    public let id: UUID
    public var paperID: UUID
    public var questionNumber: Int
    public var partID: UUID
    public var partLabel: String
    public var marksAvailable: Int

    /// Exactly what was graded, so a re-mark later can be compared to this one.
    public var answerText: String
    public var pointResults: [MarkingPointResult]

    /// After caps (`MAX 2`, part `marks`, dead `dependsOn` branches).
    public var awarded: Int
    /// Un-capped sum of awarded marking points, kept so a cap can be shown as a cap.
    public var awardedBeforeCaps: Int
    public var stats: PartMark

    public var advice: [String]
    public var source: MarkingSource
    public var submittedAt: Date
    public var engineVersion: Int

    public init(
        id: UUID = UUID(),
        paperID: UUID,
        questionNumber: Int,
        partID: UUID,
        partLabel: String,
        marksAvailable: Int,
        answerText: String,
        pointResults: [MarkingPointResult],
        awarded: Int,
        awardedBeforeCaps: Int,
        stats: PartMark,
        advice: [String] = [],
        source: MarkingSource = .practice,
        submittedAt: Date = Date(),
        engineVersion: Int = MarkResult.currentEngineVersion
    ) {
        self.id = id
        self.paperID = paperID
        self.questionNumber = questionNumber
        self.partID = partID
        self.partLabel = partLabel
        self.marksAvailable = marksAvailable
        self.answerText = answerText
        self.pointResults = pointResults
        self.awarded = awarded
        self.awardedBeforeCaps = awardedBeforeCaps
        self.stats = stats
        self.advice = advice
        self.source = source
        self.submittedAt = submittedAt
        self.engineVersion = engineVersion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        paperID = try c.decodeIfPresent(UUID.self, forKey: .paperID) ?? UUID()
        questionNumber = try c.decodeIfPresent(Int.self, forKey: .questionNumber) ?? 0
        partID = try c.decodeIfPresent(UUID.self, forKey: .partID) ?? UUID()
        partLabel = try c.decodeIfPresent(String.self, forKey: .partLabel) ?? ""
        marksAvailable = try c.decodeIfPresent(Int.self, forKey: .marksAvailable) ?? 0
        answerText = try c.decodeIfPresent(String.self, forKey: .answerText) ?? ""
        pointResults = try c.decodeIfPresent([MarkingPointResult].self, forKey: .pointResults) ?? []
        awarded = try c.decodeIfPresent(Int.self, forKey: .awarded) ?? 0
        awardedBeforeCaps = try c.decodeIfPresent(Int.self, forKey: .awardedBeforeCaps) ?? awarded
        stats = try c.decodeIfPresent(PartMark.self, forKey: .stats) ?? PartMark.tally(of: pointResults)
        advice = try c.decodeIfPresent([String].self, forKey: .advice) ?? []
        source = try c.decodeIfPresent(MarkingSource.self, forKey: .source) ?? .practice
        submittedAt = try c.decodeIfPresent(Date.self, forKey: .submittedAt) ?? Date()
        engineVersion = try c.decodeIfPresent(Int.self, forKey: .engineVersion) ?? 1
    }

    /// Bump whenever grading semantics change, so old attempts can be flagged
    /// "marked by an older engine" rather than silently reinterpreted.
    public static let currentEngineVersion = 1

    /// The student's answer to a `?` row. Records the decision without pretending
    /// the machine verified it.
    ///
    /// Keyed on the marking point's id, not the result row's: the row's own id is
    /// minted fresh on every mark, so it is the point — the thing being decided —
    /// that has a stable name.
    public func applyingSelfAssessment(markingPointID: UUID, earned: Bool) -> MarkResult {
        var copy = self
        copy.pointResults = copy.pointResults.map { r in
            guard r.markingPointID == markingPointID, r.verdict == .unclear else { return r }
            var m = r
            m.verdict = .selfAssessed
            m.awarded = earned ? r.marks : 0
            m.abstainReason = nil
            return m
        }
        copy.recomputeTotals()
        return copy
    }

    /// Recompute caps and tallies from the point results. Called after any
    /// self-assessment lands, since a newly-earned point can hit the part ceiling.
    public mutating func recomputeTotals() {
        stats = PartMark.tally(of: pointResults)
        awardedBeforeCaps = pointResults.reduce(0) { $0 + $1.awarded }
        awarded = min(awardedBeforeCaps, marksAvailable)
    }

    public var missedPoints: [MarkingPointResult] {
        pointResults.filter { $0.verdict == .notEarned }
    }

    public var unresolvedPoints: [MarkingPointResult] {
        pointResults.filter { $0.verdict == .unclear }
    }
}

/// A topic's rolling score. Verified marks alone move `accuracy`; everything the
/// machine could not check is a separate grey segment.
public struct TopicMastery: Identifiable, Codable, Hashable, Sendable {
    public var id: Topic { topic }
    public var topic: Topic

    public var verifiedEarned: Int
    public var verifiedPossible: Int
    public var selfEarned: Int
    public var selfPossible: Int
    public var unclearMarks: Int
    public var attempts: Int

    /// Marks per missed point, so the dashboard can rank by weight rather than count.
    public var missedMarks: Int

    public init(topic: Topic, verifiedEarned: Int = 0, verifiedPossible: Int = 0,
                selfEarned: Int = 0, selfPossible: Int = 0, unclearMarks: Int = 0,
                attempts: Int = 0, missedMarks: Int = 0) {
        self.topic = topic
        self.verifiedEarned = verifiedEarned
        self.verifiedPossible = verifiedPossible
        self.selfEarned = selfEarned
        self.selfPossible = selfPossible
        self.unclearMarks = unclearMarks
        self.attempts = attempts
        self.missedMarks = missedMarks
    }

    /// nil when nothing has been machine-verified — "0%" would be a lie, since the
    /// student may never have been graded here at all.
    public var accuracy: Double? {
        guard verifiedPossible > 0 else { return nil }
        return Double(verifiedEarned) / Double(verifiedPossible)
    }

    /// Grey-segment share of the bar, for the unverified marks.
    public var unverifiedShare: Double {
        let total = verifiedPossible + selfPossible + unclearMarks
        guard total > 0 else { return 0 }
        return Double(selfPossible + unclearMarks) / Double(total)
    }

    public var isMeasured: Bool { verifiedPossible > 0 }
}

/// Whole-paper rollup, for `PaperResultsView` and the topic dashboard.
public struct WrittenPaperStats: Codable, Hashable, Sendable {
    public var paperID: UUID
    public var marksAvailable: Int
    public var autoEarned: Int
    public var autoPossible: Int
    public var selfEarned: Int
    public var unclearMarks: Int
    public var partsMarked: Int
    public var partsTotal: Int
    public var topicMastery: [TopicMastery]
    public var missedPoints: [MarkingPointResult]

    public init(paperID: UUID, marksAvailable: Int = 0, autoEarned: Int = 0,
                autoPossible: Int = 0, selfEarned: Int = 0, unclearMarks: Int = 0,
                partsMarked: Int = 0, partsTotal: Int = 0,
                topicMastery: [TopicMastery] = [], missedPoints: [MarkingPointResult] = []) {
        self.paperID = paperID
        self.marksAvailable = marksAvailable
        self.autoEarned = autoEarned
        self.autoPossible = autoPossible
        self.selfEarned = selfEarned
        self.unclearMarks = unclearMarks
        self.partsMarked = partsMarked
        self.partsTotal = partsTotal
        self.topicMastery = topicMastery
        self.missedPoints = missedPoints
    }

    public var displayedEarned: Int { autoEarned + selfEarned }
    public var hasUnresolved: Bool { unclearMarks > 0 }

    /// Weakest measured topics first; unmeasured ones last, so the advice never
    /// invents confidence about a topic it has not graded.
    public var weakestTopics: [TopicMastery] {
        topicMastery.sorted { a, b in
            let x = a.accuracy ?? 1.1
            let y = b.accuracy ?? 1.1
            if x != y { return x < y }
            return a.verifiedPossible > b.verifiedPossible
        }
    }

    public static func rollup(paper: WrittenPaper, results: [UUID: MarkResult]) -> WrittenPaperStats {
        var out = WrittenPaperStats(paperID: paper.id, marksAvailable: paper.totalMarks,
                                    partsTotal: paper.allParts.count)
        var byTopic: [Topic: TopicMastery] = [:]
        var missed: [MarkingPointResult] = []

        for entry in paper.allParts {
            guard let r = results[entry.part.id] else { continue }
            out.partsMarked += 1
            out.autoEarned += r.stats.autoEarned
            out.autoPossible += r.stats.autoPossible
            out.selfEarned += r.stats.selfEarned
            out.unclearMarks += r.stats.unclearMarks

            for p in r.pointResults {
                var m = byTopic[p.topic] ?? TopicMastery(topic: p.topic)
                m.attempts += 1
                switch p.verdict {
                case .earned:
                    m.verifiedEarned += p.awarded
                    m.verifiedPossible += p.marks
                case .notEarned:
                    m.verifiedPossible += p.marks
                    m.missedMarks += p.marks
                    missed.append(p)
                case .selfAssessed:
                    m.selfPossible += p.marks
                    m.selfEarned += p.awarded
                case .unclear:
                    m.unclearMarks += p.marks
                case .notAttempted:
                    break
                }
                byTopic[p.topic] = m
            }
        }

        out.missedPoints = missed.sorted { $0.topic.rawValue < $1.topic.rawValue }
        out.topicMastery = Array(byTopic.values).sorted { $0.topic.rawValue < $1.topic.rawValue }
        return out
    }
}
