import Foundation
import RedInkCore

/// Input for AI feedback generation, containing all context from the marking pipeline.
public struct AIFeedbackInput: Sendable {
    /// The full question being answered.
    public let question: StructuredQuestion
    
    /// The specific part being evaluated.
    public let part: QuestionPart
    
    /// The student's final edited answer (after OCR corrections).
    public let studentAnswer: String
    
    /// The raw OCR transcription, if different from studentAnswer.
    /// Included so the AI can see what the OCR originally read.
    public let ocrText: String?
    
    /// The deterministic marking engine's per-point results.
    public let engineResults: [MarkingPointResult]
    
    /// All marking points defined for this part.
    public let markingPoints: [MarkingPoint]
    
    public init(
        question: StructuredQuestion,
        part: QuestionPart,
        studentAnswer: String,
        ocrText: String?,
        engineResults: [MarkingPointResult],
        markingPoints: [MarkingPoint]
    ) {
        self.question = question
        self.part = part
        self.studentAnswer = studentAnswer
        self.ocrText = ocrText
        self.engineResults = engineResults
        self.markingPoints = markingPoints
    }
}

/// Per-point AI feedback aligned to a marking point.
public struct PointFeedback: Sendable, Codable, Hashable, Identifiable {
    /// The marking point this feedback corresponds to.
    public let markingPointID: UUID
    
    /// The marking point code (e.g., "B1", "T1").
    public let code: String
    
    /// Encouraging, specific feedback on this point.
    public let feedback: String
    
    /// Whether the AI agrees with the engine's verdict.
    /// nil = engine was unclear/self-assessed; AI cannot definitively agree/disagree.
    public let agreesWithEngine: Bool?
    
    /// Additional evidence the AI found that the engine may have missed.
    public let additionalEvidence: String?
    
    public var id: UUID { markingPointID }
    
    public init(
        markingPointID: UUID,
        code: String,
        feedback: String,
        agreesWithEngine: Bool? = nil,
        additionalEvidence: String? = nil
    ) {
        self.markingPointID = markingPointID
        self.code = code
        self.feedback = feedback
        self.agreesWithEngine = agreesWithEngine
        self.additionalEvidence = additionalEvidence
    }
}

/// Complete AI feedback for a student's answer.
public struct AIFeedback: Sendable, Codable, Hashable {
    /// Feedback for each marking point, aligned by markingPointID.
    public var perPointFeedback: [PointFeedback]
    
    /// Overall encouraging comment on the answer.
    public var overallComment: String?
    
    /// AI's suggested total marks for this part (clamped to part maximum).
    public var suggestedMarks: Int?
    
    /// Confidence in this feedback (0.0 = uncertain, 1.0 = highly confident).
    public var confidence: Double
    
    public init(
        perPointFeedback: [PointFeedback],
        overallComment: String? = nil,
        suggestedMarks: Int? = nil,
        confidence: Double
    ) {
        self.perPointFeedback = perPointFeedback
        self.overallComment = overallComment
        self.suggestedMarks = suggestedMarks
        self.confidence = max(0.0, min(1.0, confidence))
    }
}

/// JSON Schema for AIFeedback (used in prompts for structured output).
public struct AIFeedbackSchema {
    public static let jsonSchemaString = """
    {
      "$schema": "http://json-schema.org/draft-07/schema#",
      "title": "AIFeedback",
      "type": "object",
      "additionalProperties": false,
      "required": ["perPointFeedback", "confidence"],
      "properties": {
        "perPointFeedback": {
          "type": "array",
          "minItems": 1,
          "maxItems": 20,
          "items": {
            "type": "object",
            "required": ["markingPointID", "code", "feedback", "agreesWithEngine"],
            "additionalProperties": false,
            "properties": {
              "markingPointID": { "type": "string", "format": "uuid" },
              "code": { "type": "string", "maxLength": 10 },
              "feedback": { "type": "string", "maxLength": 500 },
              "agreesWithEngine": { "type": ["boolean", "null"] },
              "additionalEvidence": { "type": ["string", "null"], "maxLength": 300 }
            }
          }
        },
        "overallComment": { "type": ["string", "null"], "maxLength": 1000 },
        "suggestedMarks": { "type": ["integer", "null"], "minimum": 0, "maximum": 100 },
        "confidence": { "type": "number", "minimum": 0.0, "maximum": 1.0 }
      }
    }
    """
    
    /// Extract JSON from a response that may contain markdown code fences.
    public static func extractJSON(from response: String) -> String {
        var text = response.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Handle markdown code fences
        if text.hasPrefix("```") {
            let lines = text.components(separatedBy: .newlines)
            var inJSON = false
            var jsonLines: [String] = []
            for line in lines {
                if line.hasPrefix("```") {
                    if inJSON { break }
                    inJSON = true
                    continue
                }
                if inJSON { jsonLines.append(line) }
            }
            if !jsonLines.isEmpty {
                text = jsonLines.joined(separator: "\n")
            }
        }
        
        // Find first { and last }
        if let first = text.firstIndex(of: "{"),
           let last = text.lastIndex(of: "}") {
            return String(text[first...last])
        }
        
        return text
    }
    
    /// Parse and validate AI response into structured AIFeedback.
    /// Never throws — returns nil on any validation failure (graceful degradation).
    public static func parseAndValidate(
        _ response: String,
        for input: AIFeedbackInput
    ) -> AIFeedback? {
        let jsonString = extractJSON(from: response)
        
        guard let data = jsonString.data(using: .utf8) else { return nil }
        
        let decoder = JSONDecoder()
        var feedback: AIFeedback
        do {
            feedback = try decoder.decode(AIFeedback.self, from: data)
        } catch {
            return nil
        }
        
        // Validate against input marking points
        let validPointIDs = Set(input.markingPoints.map { $0.id })
        feedback.perPointFeedback = feedback.perPointFeedback.filter { validPointIDs.contains($0.markingPointID) }
        
        // Clamp confidence to [0, 1]
        feedback.confidence = max(0.0, min(1.0, feedback.confidence))
        
        // Clamp suggested marks to part maximum
        if let suggested = feedback.suggestedMarks {
            feedback.suggestedMarks = max(0, min(suggested, input.part.marks))
        }
        
        // Sanitize strings
        feedback.perPointFeedback = feedback.perPointFeedback.map { fp in
            PointFeedback(
                markingPointID: fp.markingPointID,
                code: sanitize(fp.code, max: 10),
                feedback: sanitize(fp.feedback, max: 500),
                agreesWithEngine: fp.agreesWithEngine,
                additionalEvidence: fp.additionalEvidence.map { sanitize($0, max: 300) }
            )
        }
        feedback.overallComment = feedback.overallComment.map { sanitize($0, max: 1000) }
        
        // Must have at least one valid feedback point
        guard !feedback.perPointFeedback.isEmpty else { return nil }
        
        return feedback
    }
    
    private static func sanitize(_ string: String, max: Int) -> String {
        string
            .replacingOccurrences(of: #"[\x00-\x1F\x7F]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(max)
            .description
    }
}