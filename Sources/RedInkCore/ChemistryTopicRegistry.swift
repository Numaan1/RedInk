import Foundation

/// Chemistry topic registry for Cambridge International AS & A Level Chemistry (9701).
///
/// This registry wraps the existing `Topic` enum to provide a subject-independent
/// interface via `TopicRegistry`. All topic definitions remain in the `Topic`
/// enum — this registry is a thin adapter that exposes them through the
/// `TopicRegistry` protocol.
public struct ChemistryTopicRegistry: TopicRegistry {

    public let subjectIdentifier = "chemistry"
    public let subjectName = "Chemistry"
    public let syllabusCode = "9701"

    /// All Chemistry topics as portable entries.
    public var allTopics: [TopicEntry] {
        Topic.allCases.map { $0.toTopicEntry() }
    }

    /// Groups topics by their conceptual category.
    public var groupedTopics: [TopicGroup: [TopicEntry]] {
        Dictionary(grouping: allTopics, by: { $0.group })
            .mapValues { $0.sorted { $0.title < $1.title } }
            .reduce(into: [TopicGroup: [TopicEntry]]()) { result, pair in
                let group = TopicGroup(identifier: pair.key, title: pair.key.capitalized)
                result[group] = pair.value
            }
    }

    /// All Chemistry topics as portable entries.
    public static let allTopics: [TopicEntry] = Topic.allCases.map { $0.toTopicEntry() }

    /// Group Chemistry topics by their conceptual category.
    public static var groupedTopics: [TopicGroup: [TopicEntry]] {
        Dictionary(grouping: allTopics, by: { $0.group })
            .mapValues { $0.sorted { $0.title < $1.title } }
            .reduce(into: [TopicGroup: [TopicEntry]]()) { result, pair in
                let group = TopicGroup(identifier: pair.key, title: pair.key.capitalized)
                result[group] = pair.value
            }
    }

    public func topic(for identifier: String) -> TopicEntry? {
        allTopics.first { $0.identifier == identifier }
    }

    public func topic(forRawValue rawValue: String) -> TopicEntry? {
        Topic(rawValue: rawValue)?.toTopicEntry()
    }

    public let unknownTopic: TopicEntry = TopicEntry(
        identifier: "unknown",
        title: "Uncategorised",
        group: "Unknown"
    )
}

/// Convenience access to the shared Chemistry registry.
public let chemistryTopicRegistry = ChemistryTopicRegistry()