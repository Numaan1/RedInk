import Foundation

/// Subject-independent topic registry protocol.
///
/// Each subject (Chemistry, Biology, Physics) provides its own registry
/// implementing this protocol. The registry is the authoritative source for
/// topic definitions, metadata, and lookup within that subject.
public protocol TopicRegistry: Sendable {

    /// Unique identifier for the subject this registry represents.
    var subjectIdentifier: String { get }

    /// Human-readable name of the subject (e.g., "Chemistry", "Biology").
    var subjectName: String { get }

    /// Syllabus or qualification code (e.g., "9701" for Cambridge Chemistry).
    var syllabusCode: String { get }

    /// All topics defined in this registry.
    var allTopics: [TopicEntry] { get }

    /// Resolve a topic entry by its stable identifier.
    /// Returns nil if the identifier is not recognised.
    func topic(for identifier: String) -> TopicEntry?

    /// Resolve a topic entry by its raw string value (e.g., "atomic_structure").
    /// Returns nil if the identifier is not recognised.
    func topic(forRawValue rawValue: String) -> TopicEntry?

    /// Default topic entry for unknown/unrecognised identifiers.
    var unknownTopic: TopicEntry { get }

    /// Group topics by their conceptual category (e.g., "Physical", "Organic").
    var groupedTopics: [TopicGroup: [TopicEntry]] { get }
}

/// A single topic entry within a registry.
///
/// This is the portable representation of a topic that works across all subjects.
/// Unlike the Chemistry-specific `Topic` enum, this is a struct that can be
/// constructed from any subject's topic definitions.
public struct TopicEntry: Identifiable, Hashable, Sendable {

    /// Stable identifier for this topic (e.g., "atomic_structure").
    public let identifier: String

    /// Human-readable display name (e.g., "Atomic structure").
    public let title: String

    /// Conceptual group this topic belongs to (e.g., "Physical", "Organic").
    public let group: String

    /// Optional syllabus section or paper reference (e.g., "Paper 2", "Paper 5").
    public let paperSection: String?

    /// Optional notes or description for this topic.
    public let description: String?

    /// The raw string value used for storage and serialization.
    /// For Chemistry, this matches the `Topic` enum rawValue.
    public var rawValue: String { identifier }

    public var id: String { identifier }

    public init(
        identifier: String,
        title: String,
        group: String,
        paperSection: String? = nil,
        description: String? = nil
    ) {
        self.identifier = identifier
        self.title = title
        self.group = group
        self.paperSection = paperSection
        self.description = description
    }
}

/// A conceptual group of topics (e.g., "Physical", "Inorganic", "Organic", "Analytical").
public struct TopicGroup: Hashable, Sendable {

    public let identifier: String
    public let title: String

    public init(identifier: String, title: String) {
        self.identifier = identifier
        self.title = title
    }
}

/// Default implementation for unknown/unrecognised topic entries.
public extension TopicRegistry {
    var unknownTopic: TopicEntry {
        TopicEntry(identifier: "unknown", title: "Uncategorised", group: "Unknown")
    }
}

/// Convert a Chemistry `Topic` enum value to a portable `TopicEntry`.
///
/// This is a convenience for gradual migration: existing code that has a
/// `Topic` enum can convert it to a `TopicEntry` for use with the registry.
extension Topic {
    public func toTopicEntry() -> TopicEntry {
        TopicEntry(
            identifier: rawValue,
            title: title,
            group: group.rawValue
        )
    }
}