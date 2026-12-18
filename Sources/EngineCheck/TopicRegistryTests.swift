import Foundation
import RedInkCore

// MARK: - TopicRegistry Tests

func runTopicRegistryTests() {
    let registry = chemistryTopicRegistry

    // Test 1: Registry has correct number of topics
    expect("registry has correct number of topics", registry.allTopics.count == Topic.allCases.count)

    // Test 2: Registry metadata
    expect("registry subject identifier", registry.subjectIdentifier == "chemistry")
    expect("registry subject name", registry.subjectName == "Chemistry")
    expect("registry syllabus code", registry.syllabusCode == "9701")

    // Test 2: Unknown topic
    expect("unknown topic exists", registry.unknownTopic.identifier == "unknown")
    expect("unknown topic title", registry.unknownTopic.title == "Uncategorised")
    expect("unknown topic group", registry.unknownTopic.group == "Unknown")

    // Test 3: Known topics resolve
    if let atomic = registry.topic(for: "atomic_structure") {
        expect("atomic_structure resolves", atomic.title == "Atomic structure")
        expect("atomic_structure group", atomic.group == "physical")
    } else {
        expect("atomic_structure resolves", false)
    }

    if let stoichiometry = registry.topic(for: "stoichiometry") {
        expect("stoichiometry group", stoichiometry.group == "physical")
    } else {
        expect("stoichiometry resolves", false)
    }

    if let qualitative = registry.topic(for: "qualitative_tests") {
        expect("qualitative_tests group", qualitative.group == "analytical")
    } else {
        expect("qualitative_tests resolves", false)
    }

    // Test 4: Unknown topics return nil
    expect("unknown topic returns nil", registry.topic(for: "nonexistent_topic") == nil)

    // Test 5: rawValue lookup
    if let atomic = registry.topic(forRawValue: "atomic_structure") {
        expect("unknown topic via rawValue", atomic.title == "Atomic structure")
    } else {
        expect("unknown topic via rawValue", false)
    }
    expect("unknown topic via rawValue returns nil", registry.topic(forRawValue: "nonexistent") == nil)

    // Test 6: Unknown topic entry
    let unknown = registry.unknownTopic
    expect("unknown topic entry", unknown.identifier == "unknown" && unknown.title == "Uncategorised" && unknown.group == "Unknown")

    // Test 7: Grouped topics
    let grouped = registry.groupedTopics
    expect("grouped topics has 5 groups", grouped.count >= 5)

    let physicalGroup = TopicGroup(identifier: "physical", title: "Physical")
    expect("grouped topics include physical", grouped[physicalGroup] != nil)

    let organicGroup = TopicGroup(identifier: "organic", title: "Organic")
    expect("grouped topics include organic", grouped[organicGroup] != nil)

    let analyticalGroup = TopicGroup(identifier: "analytical", title: "Analytical")
    expect("grouped topics include analytical", grouped[analyticalGroup] != nil)

    let unknownGroup = TopicGroup(identifier: "unknown", title: "Unknown")
    expect("grouped topics include unknown", grouped[unknownGroup] != nil)

    // Test 8: Topic.toTopicEntry conversion
    let entry = Topic.atomicStructure.toTopicEntry()
    expect("Topic.toTopicEntry conversion", entry.identifier == "atomic_structure" && entry.title == "Atomic structure" && entry.group == "physical")

    // Test 9: Mock registry for non-Chemistry subject
    let mockRegistry = MockTopicRegistry()
    expect("mock registry subject identifier", mockRegistry.subjectIdentifier == "mock")
    expect("mock registry has topics", mockRegistry.allTopics.count == 2)
    expect("mock registry topic resolves", mockRegistry.topic(for: "mock_topic_a")?.title == "Mock Topic A")
    expect("mock registry unknown topic", mockRegistry.unknownTopic.identifier == "unknown")
    expect("mock registry grouped topics", mockRegistry.groupedTopics.count == 2)
}

// MARK: - Mock TopicRegistry

/// Minimal mock TopicRegistry for testing protocol implementation without Chemistry
private struct MockTopicRegistry: TopicRegistry {
    let subjectIdentifier = "mock"
    let subjectName = "Mock Subject"
    let syllabusCode = "MOCK"

    let allTopics: [TopicEntry] = [
        TopicEntry(identifier: "mock_topic_a", title: "Mock Topic A", group: "Group A"),
        TopicEntry(identifier: "mock_topic_b", title: "Mock Topic B", group: "Group B"),
    ]

    var unknownTopic: TopicEntry {
        TopicEntry(identifier: "unknown", title: "Unknown", group: "Unknown")
    }

    func topic(for identifier: String) -> TopicEntry? {
        allTopics.first { $0.identifier == identifier }
    }

    func topic(forRawValue rawValue: String) -> TopicEntry? {
        allTopics.first { $0.rawValue == rawValue }
    }

    var groupedTopics: [TopicGroup: [TopicEntry]] {
        Dictionary(grouping: allTopics, by: { $0.group })
            .mapValues { $0.sorted { $0.title < $1.title } }
            .reduce(into: [TopicGroup: [TopicEntry]]()) { result, pair in
                result[TopicGroup(identifier: pair.key, title: pair.key.capitalized)] = pair.value
            }
    }
}