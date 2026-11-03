import Foundation
import Observation
import RedInkCore
import RedInkDesk

/// The desk: the papers, the ink, and the marks given so far. One object owns the
/// three stores so a view can never read one without the others.
@Observable
final class Desk {
    let papers = PaperStore()
    let results = ResultStore()
    let drawings = DrawingStore()

    private let engine = MarkingEngine()

    func start() {
        DeskPaths.ensureFolders()
        reload()
    }

    /// A paper whose marks were never loaded reads as an empty desk, so the shelf
    /// and the progress are always refreshed together.
    func reload() {
        papers.refresh()
        for paper in papers.papers {
            results.load(paperID: paper.id)
        }
    }

    func paper(_ id: UUID) -> LoadedPaper? {
        papers.papers.first { $0.id == id }
    }

    func mark(paper: WrittenPaper, question: StructuredQuestion, part: QuestionPart, answer: String) -> MarkResult {
        let result = engine.mark(paper: paper, question: question, part: part, answer: answer)
        results.record(result)
        return result
    }

    /// Applied when the student ticks an `unclear` row themselves. The mark is
    /// theirs, but it is recorded as theirs, so a topic bar never claims the
    /// machine verified it.
    func selfAssess(markingPointID: UUID, earned: Bool, in result: MarkResult) {
        let updated = result.applyingSelfAssessment(markingPointID: markingPointID, earned: earned)
        results.record(updated)
    }

    func stats(for paper: LoadedPaper) -> WrittenPaperStats {
        WrittenPaperStats.rollup(paper: paper.paper, results: results.progress(paper.id).results)
    }

    /// Mastery summed across every paper on the desk, so a topic with two bad
    /// attempts on two papers surfaces before one good attempt.
    func topicRollup() -> [TopicMastery] {
        var merged: [Topic: TopicMastery] = [:]
        for loaded in papers.papers {
            for entry in stats(for: loaded).topicMastery {
                var total = merged[entry.topic] ?? entry
                if merged[entry.topic] == nil {
                    merged[entry.topic] = entry
                    continue
                }
                total.attempts += entry.attempts
                total.verifiedEarned += entry.verifiedEarned
                total.verifiedPossible += entry.verifiedPossible
                total.selfEarned += entry.selfEarned
                total.selfPossible += entry.selfPossible
                total.unclearMarks += entry.unclearMarks
                total.missedMarks += entry.missedMarks
                merged[entry.topic] = total
            }
        }
        return merged.values.sorted { a, b in
            let x = a.accuracy ?? 1.1
            let y = b.accuracy ?? 1.1
            if x != y { return x < y }
            return a.verifiedPossible > b.verifiedPossible
        }
    }

    func missedPoints(for topic: Topic) -> [MarkingPointResult] {
        var out: [MarkingPointResult] = []
        for loaded in papers.papers {
            out.append(contentsOf: stats(for: loaded).missedPoints.filter { $0.topic == topic })
        }
        return out
    }

    /// Re-runs the engine over the stored drafts — after an engine change, or when
    /// the student wants the machine's opinion again on the whole paper. Marks the
    /// student gave themselves are replayed, because a re-mark is a second opinion
    /// from the machine, not a erasure of their own.
    func reMark(_ paper: LoadedPaper) {
        let progress = results.progress(paper.id)
        for (partID, result) in progress.results {
            guard let entry = paper.paper.allParts.first(where: { $0.part.id == partID }) else { continue }
            var fresh = engine.mark(paper: paper.paper, question: entry.question, part: entry.part,
                                    answer: result.answerText)
            for row in result.pointResults where row.verdict == .selfAssessed {
                fresh = fresh.applyingSelfAssessment(markingPointID: row.markingPointID,
                                                     earned: row.awarded > 0)
            }
            results.record(fresh)
        }
    }
}
