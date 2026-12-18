import Foundation
import RedInkCore

// MARK: - TopicRegistry Tests

func runTopicRegistryTests() {
    let registry = chemistryTopicRegistry

    print("TopicRegistry")

    // Test 1: Registry has 48 topics
    if registry.allTopics.count == 48 {
        print("  ok   registry has 48 topics")
    } else {
        print("  FAIL registry has 48 topics (\(registry.allTopics.count))")
    }

    // Test 2: Registry metadata
    if registry.subjectIdentifier == "chemistry" {
        print("  ok   registry subject identifier")
    } else {
        print("  FAIL registry subject identifier (\(registry.subjectIdentifier))")
    }

    if registry.subjectName == "Chemistry" {
        print("  ok   registry subject name")
    } else {
        print("  FAIL registry subject name (\(registry.subjectName))")
    }

    if registry.syllabusCode == "9701" {
        print("  ok   registry syllabus code")
    } else {
        print("  FAIL registry syllabus code (\(registry.syllabusCode))")
    }

    // Test 3: Unknown topic
    if registry.unknownTopic.identifier == "unknown" {
        print("  ok   unknown topic exists")
    } else {
        print("  FAIL unknown topic exists (\(registry.unknownTopic.identifier))")
    }

    if registry.unknownTopic.title == "Uncategorised" {
        print("  ok   unknown topic title")
    } else {
        print("  FAIL unknown topic title (\(registry.unknownTopic.title))")
    }

    if registry.unknownTopic.group == "Unknown" {
        print("  ok   unknown topic group")
    } else {
        print("  FAIL unknown topic group (\(registry.unknownTopic.group))")
    }

    // Test 3: Known topics resolve
    if let atomic = registry.topic(for: "atomic_structure") {
        if atomic.title == "Atomic structure" {
            print("  ok   atomic_structure resolves")
        } else {
            print("  FAIL atomic_structure resolves (\(atomic.title))")
        }
        if atomic.group == "physical" {
            print("  ok   atomic_structure group")
        } else {
            print("  FAIL atomic_structure group (\(atomic.group))")
        }
    } else {
        print("  FAIL atomic_structure resolves (nil)")
    }

    if let stoichiometry = registry.topic(for: "stoichiometry") {
        if stoichiometry.group == "physical" {
            print("  ok   stoichiometry group")
        } else {
            print("  FAIL stoichiometry group (\(stoichiometry.group))")
        }
    } else {
        print("  FAIL stoichiometry resolves (nil)")
    }

    if let qualitative = registry.topic(for: "qualitative_tests") {
        if qualitative.group == "analytical" {
            print("  ok   qualitative_tests group")
        } else {
            print("  FAIL qualitative_tests group (\(qualitative.group))")
        }
    } else {
        print("  FAIL qualitative_tests resolves (nil)")
    }

    // Test 4: Unknown topics return nil
    if registry.topic(for: "nonexistent_topic") == nil {
        print("  ok   unknown topic returns nil")
    } else {
        print("  FAIL unknown topic returns nil")
    }

    // Test 5: rawValue lookup
    if let atomic = registry.topic(forRawValue: "atomic_structure") {
        if atomic.title == "Atomic structure" {
            print("  ok   unknown topic via rawValue")
        } else {
            print("  FAIL unknown topic via rawValue (\(atomic.title))")
        }
    } else {
        print("  FAIL unknown topic via rawValue (nil)")
    }

    if registry.topic(forRawValue: "nonexistent") == nil {
        print("  ok   unknown topic via rawValue returns nil")
    } else {
        print("  FAIL unknown topic via rawValue returns nil")
    }

    // Test 6: Unknown topic entry
    let unknown = registry.unknownTopic
    if unknown.identifier == "unknown" && unknown.title == "Uncategorised" && unknown.group == "Unknown" {
        print("  ok   unknown topic entry")
    } else {
        print("  FAIL unknown topic entry (\(unknown.identifier) \(unknown.title) \(unknown.group))")
    }

    // Test 7: Grouped topics
    let grouped = registry.groupedTopics
    if grouped.count >= 5 {
        print("  ok   grouped topics has 5 groups (\(grouped.count))")
    } else {
        print("  FAIL grouped topics has 5 groups (\(grouped.count))")
    }

    let physicalGroup = TopicGroup(identifier: "physical", title: "Physical")
    if grouped[physicalGroup] != nil {
        print("  ok   grouped topics include physical")
    } else {
        print("  FAIL grouped topics include physical")
    }

    let organicGroup = TopicGroup(identifier: "organic", title: "Organic")
    if grouped[organicGroup] != nil {
        print("  ok   grouped topics include organic")
    } else {
        print("  FAIL grouped topics include organic")
    }

    let analyticalGroup = TopicGroup(identifier: "analytical", title: "Analytical")
    if grouped[analyticalGroup] != nil {
        print("  ok   grouped topics include analytical")
    } else {
        print("  FAIL grouped topics include analytical")
    }

    let unknownGroup = TopicGroup(identifier: "unknown", title: "Unknown")
    if grouped[unknownGroup] != nil {
        print("  ok   grouped topics include unknown")
    } else {
        print("  FAIL grouped topics include unknown")
    }

    // Test 8: Topic.toTopicEntry conversion
    let entry = Topic.atomicStructure.toTopicEntry()
    if entry.identifier == "atomic_structure" && entry.title == "Atomic structure" && entry.group == "physical" {
        print("  ok   Topic.toTopicEntry conversion")
    } else {
        print("  FAIL Topic.toTopicEntry conversion (\(entry.identifier) \(entry.title) \(entry.group))")
    }

    print("All TopicRegistry tests completed!")
}
