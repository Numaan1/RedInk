import Foundation

/// A match outcome with the answer text that produced it, so every verdict on the
/// mark sheet is checkable against the student's own words.
public enum ClauseMatch: Hashable, Sendable {
    /// All the content words of the required phrase appeared, in one clause,
    /// with agreeing polarity.
    case matched(evidence: String, clause: String)
    /// The phrase appeared but written the opposite way round — "no white
    /// precipitate" against a scheme asking for one.
    case contradicted(clause: String)
    /// Some of the phrase appeared. Not enough to award, enough to abstain.
    case partial(found: [String], missing: [String])
    case absent
}

/// Decides whether a mark scheme's wording is present in a student's answer.
///
/// Two deliberate choices shape this:
/// - **clause scoping**: all the words of a required phrase must land in the same
///   clause, so an answer that mentions "white" about a precipitate and "blue" about
///   a flame does not get credit for "white and blue precipitate".
/// - **polarity agreement**: a scheme asking for "change" is *not* earned by
///   "no change", and a scheme asking for "no change" is earned by exactly that.
public enum PhraseMatcher {

    public static let stopwords: Set<String> = [
        "a", "an", "the", "is", "are", "was", "were", "be", "been", "being",
        "of", "and", "or", "to", "in", "on", "at", "by", "for", "with", "from",
        "into", "that", "this", "these", "those", "it", "its", "as", "than",
        "more", "most", "some", "any", "one", "two", "shown", "seen", "given",
        "when", "which", "there", "their", "has", "have", "had", "do", "does",
        "if", "no", "not", "correct", "both", "each", "only", "also", "may",
        "must", "should", "would", "could", "note", "use", "used", "using",
    ]

    /// Words whose presence in a clause flips its polarity.
    public static let negators: [String] = [
        "no", "not", "none", "never", "without", "neither", "nor", "absent",
        "doesnt", "doesn't", "don't", "cannot", "cant", "isnt", "isn't", "wasnt",
        "less", "fails", "hardly", "rarely", "nothing",
    ]

    /// True when a phrase asks for an absence rather than a presence.
    public static func phraseIsNegated(_ phrase: String) -> Bool {
        containsNegator(AnswerNormaliser.normalise(phrase))
    }

    /// The scheme writes exclusions as "NOT ionic". Stripping the negation turns the
    /// exclusion into the thing whose presence would void the mark.
    public static func stripLeadingNegation(_ phrase: String) -> String {
        let lowered = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        for head in ["not ", "no ", "none ", "never ", "without ", "does not ", "doesn't ", "do not ", "ignore "]
        where lowered.hasPrefix(head) {
            return String(lowered.dropFirst(head.count))
        }
        return lowered
    }

    /// Clause delimiters. Semicolons and commas are how a mark scheme separates
    /// its own points, so they separate the student's too.
    /// "there is no change because the moles are equal on both sides" is one
    /// sentence with two assertions of opposite polarity.
    private static let clauseSeparators = [",", ";", ".", " but ", " so ", " then ", " and also ",
                                           " because ", " since ", " therefore ", " due to ",
                                           " hence ", " which means ", " as a result "]

    public static func clauses(of canonicalisedText: String) -> [String] {
        var parts = [canonicalisedText]
        for sep in clauseSeparators {
            parts = parts.flatMap { $0.components(separatedBy: sep) }
        }
        return parts
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The words that carry meaning in a required phrase: content words, minus the
    /// things the scheme says to ignore, minus negation (handled as polarity).
    public static func requiredWords(phrase: String, ignores: [String]) -> [String] {
        let canonical = ChemistryLexicon.canonicalise(AnswerNormaliser.normalise(phrase))
        var words = canonical.split(separator: " ").map(String.init)
        let ignoreSet = Set(ignores.flatMap { AnswerNormaliser.normalise($0).split(separator: " ").map(String.init) })
        words = words.filter { word in
            guard word.count > 1 || word.hasPrefix("[") else { return false }
            if stopwords.contains(word) { return false }
            let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if ignoreSet.contains(word) || ignoreSet.contains(bare) { return false }
            return true
        }
        var seen = Set<String>()
        var unique: [String] = []
        for word in words where !seen.contains(word) {
            seen.insert(word)
            unique.append(word)
        }
        return unique
    }

    private static func isNegated(_ clause: String) -> Bool {
        containsNegator(clause)
    }

    /// Whole-word only: "another" contains "no" and must not read as a negation.
    static func containsNegator(_ s: String) -> Bool {
        let padded = " " + s + " "
        return negators.contains { padded.contains(" " + $0 + " ") }
    }

    /// Light stemming, so a scheme's "forms" is satisfied by an answer's "formed".
    /// Canonical tokens in brackets are left alone — they are already exact.
    static func stem(_ word: String) -> String {
        guard !word.hasPrefix("["), word.count >= 5 else { return word }
        for suffix in ["ings", "ing", "edly", "es", "ed", "s"] where word.hasSuffix(suffix) && word.count - suffix.count >= 4 {
            return String(word.dropLast(suffix.count))
        }
        return word
    }

    static func containsWord(_ clause: String, _ word: String) -> Bool {
        clause.contains(word) || (stem(word) != word && clause.contains(stem(word)))
    }

    public static func match(phrase: String, ignores: [String], in canonicalAnswer: String) -> ClauseMatch {
        let needsNegation = phraseIsNegated(phrase)
        let words = requiredWords(phrase: phrase, ignores: ignores)
        let answerClauses = clauses(of: canonicalAnswer)

        if words.isEmpty {
            // Nothing but stopwords to go on — fall back to whole-phrase containment.
            let needle = AnswerNormaliseGuard.canonical(phrase)
            for clause in answerClauses where clause.contains(needle) {
                return polarity(needsNegation: needsNegation, clauseNegated: isNegated(clause), clause: clause)
            }
            return .absent
        }

        var bestPartial: (found: [String], missing: [String])?
        var contradiction: String?

        for clause in answerClauses {
            let found = words.filter { containsWord(clause, $0) }
            if found.count == words.count {
                let result = polarity(needsNegation: needsNegation, clauseNegated: isNegated(clause), clause: clause)
                switch result {
                case .matched: return result
                case .contradicted: if contradiction == nil { contradiction = clause }
                default: break
                }
            } else if !found.isEmpty {
                let missing = words.filter { !found.contains($0) }
                if bestPartial == nil || found.count > bestPartial!.found.count {
                    bestPartial = (found, missing)
                }
            }
        }

        if let contradiction {
            return .contradicted(clause: contradiction)
        }
        if let partial = bestPartial {
            return .partial(found: partial.found, missing: partial.missing)
        }
        return .absent
    }

    private static func polarity(needsNegation: Bool, clauseNegated: Bool, clause: String) -> ClauseMatch {
        if needsNegation == clauseNegated {
            return .matched(evidence: clause, clause: clause)
        }
        return .contradicted(clause: clause)
    }
}

/// Small internal helpers kept out of the public surface.
enum AnswerNormaliseGuard {
    static func canonical(_ phrase: String) -> String {
        let normalised = AnswerNormaliser.normalise(phrase)
        let stripped = normalise_KeepStopwords(normalised)
        return stripped
    }
    /// A containment needle should not depend on articles, since a student copying
    /// the scheme carefully and a student writing shorthand both have to match.
    private static func normalise_KeepStopwords(_ s: String) -> String {
        s.split(separator: " ")
            .filter { !PhraseMatcher.stopwords.contains(String($0)) }
            .joined(separator: " ")
    }
}
