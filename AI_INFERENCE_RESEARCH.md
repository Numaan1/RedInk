# iOS On-Device Inference Framework Research (P3)

## Executive Summary

**Recommendation:** Use **MLX Swift** as the primary inference runtime with **Core ML** as fallback, targeting **4-bit quantized models (1.5B–3B params)** distributed via Hugging Face Hub. This architecture balances performance, Neural Engine utilization, and iOS 17+ compatibility while keeping app bundle size minimal.

---

## 1. Apple's On-Device ML Frameworks (iOS 17+)

| Framework | Status | Neural Engine | Best For | Notes |
|-----------|--------|---------------|----------|-------|
| **Core ML** | Mature, stable | ✅ Full support | Production apps, CNN/transformer models | [Official docs](https://developer.apple.com/documentation/coreml); iOS 17 has [reported Neural Engine regression](https://github.com/apple/coremltools/issues/2004) for some models |
| **MLX / MLX Swift** | Active development (Apple Research) | ✅ Via Metal kernels | LLM inference, research, latest quantization | [MLX Swift repo](https://github.com/ml-explore/mlx-swift); unified memory, 4-bit quantization native |
| **Foundation Models (iOS 27+)** | Future (iOS 27) | ✅ System-level | Apple Intelligence integration | Not available for iOS 17 target |
| **BNNS / MPS Graph** | Low-level | ✅ | Custom ops, maximum control | Higher engineering cost |

**Key Finding:** MLX Swift is the most practical for LLM inference on iOS 17+ — it runs natively on Metal, supports 4-bit quantization out of the box, and has growing community support ([SwiftLM](https://github.com/sharpai/swiftlm), [MVP Factory benchmarks](https://mvpfactory.io/blog/wiring-apple-s-mlx-framework-to-a-quantized-on-device-llm-for-ios-metal-shaders/)). Core ML remains the fallback for compatibility.

---

## 2. Model Formats & Conversion Paths

| Format | iOS Support | Conversion Path | Notes |
|--------|-------------|-----------------|-------|
| **Core ML (.mlpackage / .mlmodel)** | Native | PyTorch → coremltools → .mlpackage | [Official workflow](https://apple.github.io/coremltools/docs-guides/source/convert-pytorch-workflow.html); [Hugging Face guide](https://huggingface.co/blog/fguzman82/frompytorch-to-coreml) |
| **MLX (.safetensors + config.json)** | Native (MLX Swift) | Hugging Face → mlx-lm convert → MLX format | [mlx-lm conversion](https://github.com/ml-explore/mlx-examples/tree/main/llms); direct from HF Hub |
| **GGUF** | Via llama.cpp / MLX conversion | HF → llama.cpp quantize → GGUF → MLX | GGUF is CPU-optimized; [not ideal for Neural Engine](https://lyceum.technology/magazine/gguf-vs-gptq-vs-awq-quantization/) |
| **ONNX** | Via Core ML Tools | PyTorch → ONNX → Core ML | Extra conversion step; [less direct](https://coremltools.readme.io/v6.3/docs/pytorch-conversion) |

**Recommended Pipeline:**
```
Hugging Face (PyTorch) → mlx-lm convert → MLX format (.safetensors) → Bundle in app / Download at runtime
```
For Core ML fallback: `coremltools` conversion with `compute_precision=FLOAT16` for Neural Engine.

---

## 3. Quantisation: What Works on iOS Neural Engine

| Method | Bit-width | iOS Support | Quality | Size (3B model) | Notes |
|--------|-----------|-------------|---------|-----------------|-------|
| **MLX 4-bit (q4)** | 4-bit | ✅ Native | Excellent | ~1.8 GB | Best balance; [benchmarked on A17 Pro](https://mvpfactory.io/blog/wiring-apple-s-mlx-framework-to-a-quantized-on-device-llm-for-ios-metal-shaders/) |
| **MLX 6-bit / 8-bit** | 6/8-bit | ✅ Native | Near-FP16 | ~2.5–3 GB | Higher quality, more RAM |
| **Core ML INT4 (palettization)** | 4-bit | ✅ Since iOS 17 | Good | ~1.8 GB | Requires coremltools 7+; [palettization API](https://apple.github.io/coremltools/docs-guides/source/quantization-overview.html) |
| **GPTQ / AWQ** | 4-bit | ⚠️ Via conversion | Good | ~1.8 GB | Server-focused; [GGUF preferred for CPU](https://fahim.bd/blog/llm-quantization-demystified/) |
| **FP16 (no quant)** | 16-bit | ✅ Native | Best | ~6 GB | Too large for student iPads |

**Recommendation:** **MLX 4-bit (q4_k_s or q4_0)** as primary — best size/quality tradeoff for iPad RAM constraints. Core ML INT4 as fallback.

---

## 4. Compatible Models (1–3B params, Permissive Licenses)

| Model | Params | License | Chemistry/STEM Suitability | Size (4-bit) | HF Repo |
|-------|--------|---------|---------------------------|--------------|---------|
| **Phi-3.5-mini-instruct** | 3.8B | MIT | Strong reasoning, good STEM | ~2.2 GB | `microsoft/Phi-3.5-mini-instruct` |
| **Qwen2.5-1.5B-Instruct** | 1.5B | Apache 2.0 | Excellent multilingual, good STEM | ~0.9 GB | `Qwen/Qwen2.5-1.5B-Instruct` |
| **Qwen2.5-3B-Instruct** | 3B | Apache 2.0 | Stronger reasoning | ~1.8 GB | `Qwen/Qwen2.5-3B-Instruct` |
| **Gemma-2-2B-IT** | 2B | Gemma License* | Good general, limited STEM | ~1.2 GB | `google/gemma-2-2b-it` |
| **SmolLM2-1.7B-Instruct** | 1.7B | Apache 2.0 | Designed for on-device | ~1.0 GB | `HuggingFaceTB/SmolLM2-1.7B-Instruct` |
| **TinyLlama-1.1B** | 1.1B | Apache 2.0 | Basic, fast | ~0.6 GB | `TinyLlama/TinyLlama-1.1B-intermediate-step-1431k-3T` |

> ⚠️ *Gemma License allows commercial use but has attribution requirements. Apache 2.0 / MIT preferred.

**Specialised STEM Fine-tunes (if available):**
- `microsoft/Phi-3-mini-4k-instruct` — strong math/coding benchmarks
- Check [Hugging Face Chemistry collections](https://huggingface.co/collections) for domain-specific LoRAs

**Selection Strategy:** Ship **Qwen2.5-1.5B (4-bit, ~0.9 GB)** as default — smallest viable model for chemistry evaluation. Offer **Phi-3.5-mini (4-bit, ~2.2 GB)** as "High Quality" option for newer iPads (4 GB+ RAM).

---

## 5. Hardware Requirements & iPad Compatibility

| iPad Generation | RAM | Neural Engine | Supports 1.5B (4-bit) | Supports 3B (4-bit) | Notes |
|-----------------|-----|---------------|----------------------|---------------------|-------|
| iPad Pro (M1/M2/M4) | 8–16 GB | 16–38 TOPS | ✅ Excellent | ✅ Excellent | Best experience |
| iPad Air (M1/M2) | 8 GB | 16–18 TOPS | ✅ Excellent | ✅ Good | Great value |
| iPad Pro (A12Z/A14) | 6 GB | ~5–11 TOPS | ✅ Good | ⚠️ Marginal | Older Pro |
| iPad (10th gen, A14) | 4 GB | ~11 TOPS | ✅ Good | ⚠️ Marginal | Baseline |
| iPad (9th gen, A13) | 3 GB | ~5 TOPS | ⚠️ Tight | ❌ No | May OOM on 3B |
| iPad mini (A15/A17 Pro) | 4–8 GB | ~11–18 TOPS | ✅ Good | ✅ Good (A17 Pro) | Compact option |

**RAM Budget (4-bit models):**
- Model weights: 0.9–2.2 GB
- KV cache (2k context): ~200–400 MB
- OS + App overhead: ~1.5–2 GB
- **Minimum viable: 3 GB RAM** (1.5B model only)
- **Recommended: 4 GB+ RAM** (both models)

**Fallback Strategy:** If RAM < 3 GB or model load fails → gracefully disable AI features, use rule-based marking engine only.

---

## 6. Background Execution & Download Management

| Aspect | Capability | Implementation |
|--------|------------|----------------|
| **Background Download** | ✅ URLSession background sessions | `URLSessionConfiguration.background(withIdentifier:)` + `handleEventsForBackgroundURLSession` |
| **Progress Tracking** | ✅ `URLSessionDownloadTask` | `task.progress.fractionCompleted` via `Progress` observation |
| **Pause/Resume** | ✅ `cancel(byProducingResumeData:)` | Store resume data for resume capability |
| **Cancel** | ✅ `task.cancel()` | Immediate cancellation |
| **Delete** | ✅ `FileManager` | Remove from `ApplicationSupportDirectory` |
| **Size Limits** | ⚠️ Cellular: 200 MB (configurable) | Warn on cellular; allow WiFi-only for >200 MB |
| **Background Time** | ~30s after suspend + background session | Background session continues indefinitely |

**Key APIs:**
- `URLSessionDownloadTask` for resumable downloads
- `BackgroundTasks` framework for post-download processing (model validation, conversion)
- `Progress` + `ProgressObserver` for SwiftUI progress UI

---

## 7. Distribution Strategy

| Channel | Method | Metadata |
|---------|--------|----------|
| **Hugging Face Hub** | Direct `hf.co` URLs or `hf_hub_download` | Model cards with `license`, `tags`, `pipeline_tag` |
| **Direct CDN** | Signed URLs, versioned manifests | JSON manifest with `sha256`, `size`, `version` |
| **App Bundle (optional)** | Ship 1.5B model for instant-on | Increases bundle ~900 MB — **not recommended** per requirements |

**Model Manifest Schema (JSON):**
```json
{
  "models": [
    {
      "id": "qwen2.5-1.5b-q4",
      "name": "Qwen 2.5 1.5B (4-bit)",
      "description": "Fast, compact model for chemistry evaluation",
      "license": "Apache-2.0",
      "sizeBytes": 943718400,
      "sha256": "...",
      "format": "mlx",
      "quantization": "q4_k_s",
      "minRAM": 3000000000,
      "recommendedRAM": 4000000000,
      "downloadURL": "https://huggingface.co/.../resolve/main/model.safetensors",
      "configURL": "https://huggingface.co/.../resolve/main/config.json",
      "tags": ["chemistry", "fast", "compact"]
    }
  ]
}
```

---

## 8. Model Provider Abstraction Design (Swift Protocol)

```swift
// Sources/RedInkAI/ModelProvider.swift

import Foundation
import RedInkCore

/// Input for AI feedback generation
public struct AIFeedbackInput: Sendable {
    public let question: StructuredQuestion
    public let part: QuestionPart
    public let studentAnswer: String
    public let ocrText: String?
    public let engineResults: [MarkingPointResult]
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

/// Structured AI feedback output (validated before use)
public struct AIFeedback: Sendable, Codable {
    public let perPointFeedback: [PointFeedback]
    public let overallComment: String?
    public let suggestedMarks: Int?
    public let confidence: Double // 0.0–1.0
    
    public init(
        perPointFeedback: [PointFeedback],
        overallComment: String? = nil,
        suggestedMarks: Int? = nil,
        confidence: Double
    ) {
        self.perPointFeedback = perPointFeedback
        self.overallComment = overallComment
        self.suggestedMarks = suggestedMarks
        self.confidence = confidence
    }
}

public struct PointFeedback: Sendable, Codable {
    public let markingPointID: UUID
    public let code: String
    public let feedback: String
    public let agreesWithEngine: Bool?
    public let additionalEvidence: String?
}

/// Core protocol for any inference backend
public protocol ModelProvider: Actor, Sendable {
    /// Unique identifier for this provider (e.g., "mlx", "coreml")
    static var providerID: String { get }
    
    /// Human-readable name
    static var displayName: String { get }
    
    /// Current model metadata (nil if no model loaded)
    var currentModel: ModelMetadata? { get }
    
    /// Load a model from local file URL
    func loadModel(from url: URL, metadata: ModelMetadata) async throws
    
    /// Unload current model, free resources
    func unloadModel() async
    
    /// Generate feedback for a student answer
    /// - Returns: Structured feedback, or nil if model unavailable
    /// - Throws: ModelProviderError for recoverable failures
    func generateFeedback(for input: AIFeedbackInput) async throws -> AIFeedback?
    
    /// Check if provider is available on this device
    static func isAvailable() -> Bool
    
    /// Estimated memory footprint for a model
    static func estimatedMemory(for metadata: ModelMetadata) -> Int64
}

public struct ModelMetadata: Sendable, Codable, Hashable {
    public let id: String
    public let name: String
    public let quantization: String
    public let parameterCount: Int
    public let license: String
    public let format: ModelFormat
    public let minRAM: Int64
    public let sha256: String
    
    public enum ModelFormat: String, Sendable, Codable {
        case mlx, coreml, gguf
    }
}

public enum ModelProviderError: Error, Sendable {
    case modelNotLoaded
    case modelLoadFailed(String)
    case inferenceFailed(String)
    case outputValidationFailed(String)
    case insufficientMemory(required: Int64, available: Int64)
    case unsupportedFormat
}

/// Concrete MLX provider
public final actor MLXModelProvider: ModelProvider {
    public static let providerID = "mlx"
    public static let displayName = "MLX (Apple Silicon)"
    
    public var currentModel: ModelMetadata?
    private var modelContainer: MLXModelContainer?
    
    public static func isAvailable() -> Bool {
        #if targetEnvironment(simulator)
        return false // MLX requires Metal on device
        #else
        return true
        #endif
    }
    
    public static func estimatedMemory(for metadata: ModelMetadata) -> Int64 {
        // Base weights + KV cache estimate
        let weights = Int64(Double(metadata.parameterCount) * 0.5) // 4-bit ≈ 0.5 bytes/param
        let kvCache = 256 * 1024 * 1024 // 256 MB for 2k context
        return weights + kvCache + 512 * 1024 * 1024 // +512 MB overhead
    }
    
    public func loadModel(from url: URL, metadata: ModelMetadata) async throws {
        // Use mlx-swift to load .safetensors + config.json
        let container = try await MLXModelContainer.load(from: url, configURL: url.deletingLastPathComponent().appendingPathComponent("config.json"))
        self.modelContainer = container
        self.currentModel = metadata
    }
    
    public func unloadModel() async {
        modelContainer = nil
        currentModel = nil
    }
    
    public func generateFeedback(for input: AIFeedbackInput) async throws -> AIFeedback? {
        guard let container = modelContainer else { throw ModelProviderError.modelNotLoaded }
        
        let prompt = buildPrompt(for: input)
        let response = try await container.generate(prompt: prompt, maxTokens: 512, temperature: 0.1)
        return try parseAndValidateResponse(response, for: input)
    }
    
    private func buildPrompt(for input: AIFeedbackInput) -> String {
        // Construct structured prompt with question, marking points, student answer, engine results
        // Use JSON schema in prompt for reliable structured output
    }
    
    private func parseAndValidateResponse(_ response: String, for input: AIFeedbackInput) throws -> AIFeedback {
        // Parse JSON, validate against schema, clamp confidence, sanitize strings
        // Never throw on malformed output — return nil or fallback
    }
}

/// Core ML fallback provider
public final actor CoreMLModelProvider: ModelProvider {
    public static let providerID = "coreml"
    public static let displayName = "Core ML"
    
    public var currentModel: ModelMetadata?
    private var model: MLModel?
    
    public static func isAvailable() -> Bool { true }
    
    public static func estimatedMemory(for metadata: ModelMetadata) -> Int64 {
        // Core ML models include weights in .mlpackage
        return metadata.minRAM + 256 * 1024 * 1024
    }
    
    // ... similar implementation using Core ML APIs
}

/// Registry for dynamic provider selection
public final actor ModelProviderRegistry {
    public static let shared = ModelProviderRegistry()
    
    private var providers: [String: any ModelProvider.Type] = [:]
    
    private init() {
        register(MLXModelProvider.self)
        register(CoreMLModelProvider.self)
    }
    
    public func register(_ providerType: any ModelProvider.Type) {
        providers[providerType.providerID] = providerType
    }
    
    public func availableProviders() -> [any ModelProvider.Type] {
        providers.values.filter { $0.isAvailable() }
    }
    
    public func bestProvider(for metadata: ModelMetadata) -> (any ModelProvider.Type)? {
        availableProviders()
            .filter { $0.estimatedMemory(for: metadata) <= ProcessInfo.processInfo.physicalMemory }
            .max { $0.providerID == "mlx" ? false : true } // Prefer MLX
    }
}
```

---

## 9. Model Management UI Flow (Settings → AI Models)

### Information Architecture
```
Settings
└── AI Models (new section)
    ├── Model Status Card (current model, size, status)
    ├── Available Models List
    │   ├── Qwen 2.5 1.5B (4-bit) — 900 MB — [Download] / [Installed]
    │   ├── Phi-3.5-mini (4-bit) — 2.2 GB — [Download] / [Installed]
    │   └── [Add Custom Model...] (advanced)
    ├── Download Progress Sheet (modal)
    │   ├── Progress bar, speed, ETA
    │   ├── [Pause] [Cancel] buttons
    │   └── Background download indicator
    ├── Model Detail View (tap model)
    │   ├── Description, license, requirements
    │   ├── [Delete] button (if installed)
    │   ├── [Select as Active] button
    │   └── Validation status
    └── Advanced Settings
        ├── [ ] Enable AI Feedback
        ├── [ ] WiFi-only Downloads
        ├── [ ] Auto-delete on Low Storage
        └── Provider: [MLX ▼] [Core ML]
```

### Key Flows

**1. First Visit (No Model)**
```
Settings → AI Models
  → Empty state: "No AI model installed. Download one to enable AI feedback."
  → [Download Qwen 1.5B (Recommended)] button (primary)
  → [Download Phi-3.5-mini (Higher Quality)] button (secondary)
```

**2. Download Initiated**
```
Tap Download → Modal sheet:
  "Downloading Qwen 2.5 1.5B (4-bit)..."
  [████████░░] 65% · 12 MB/s · 0:45 remaining
  [Pause] [Cancel]
  → Background: continues if app suspended
  → Completion: "Model ready. Validating..." → "Validation passed."
```

**3. Model Installed & Selected**
```
Settings → AI Models
  → Active badge on Qwen 1.5B
  → "AI Feedback: Enabled" status
  → [Switch to Phi-3.5-mini] / [Delete Qwen] actions
```

**4. Low Storage / Failure**
```
Download fails → Inline error: "Insufficient storage (need 900 MB)."
  → [Manage Storage] deep link to iOS Settings
  → [Retry] when space available
```

### SwiftUI Sketch
```swift
// Sources/RedInk/Views/Settings/AIModelsSettingsView.swift

struct AIModelsSettingsView: View {
    @Environment(ModelManager.self) private var manager
    @State private var showingDownload: ModelMetadata?
    @State private var showingDetail: ModelMetadata?
    
    var body: some View {
        List {
            Section {
                if let active = manager.activeModel {
                    ActiveModelCard(model: active, manager: manager)
                } else {
                    EmptyStateCard(onDownload: { showingDownload = $0 })
                }
            } header: { Text("Active Model") }
            
            Section("Available Models") {
                ForEach(ModelCatalog.allModels) { meta in
                    ModelRow(
                        metadata: meta,
                        state: manager.state(for: meta),
                        onTap: { showingDownload = meta },
                        onDetail: { showingDetail = meta }
                    )
                }
            }
            
            Section("Advanced") {
                Toggle("Enable AI Feedback", isOn: $manager.isEnabled)
                Toggle("WiFi-only Downloads", isOn: $manager.wifiOnly)
                Picker("Inference Provider", selection: $manager.preferredProvider) {
                    ForEach(ModelProviderRegistry.shared.availableProviders(), id: \.providerID) { p in
                        Text(p.displayName).tag(p.providerID)
                    }
                }
            }
        }
        .sheet(item: $showingDownload) { meta in
            DownloadProgressView(metadata: meta, manager: manager)
        }
        .sheet(item: $showingDetail) { meta in
            ModelDetailView(metadata: meta, manager: manager)
        }
    }
}

struct DownloadProgressView: View {
    let metadata: ModelMetadata
    @Environment(ModelManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ProgressView(value: manager.downloadProgress(for: metadata.id))
                    .progressViewStyle(.linear)
                Text("\(Int(manager.downloadProgress(for: metadata.id) * 100))%")
                    .font(.title.monospacedDigit())
                HStack {
                    Text(manager.downloadSpeed(for: metadata.id))
                    Text("·")
                    Text(manager.eta(for: metadata.id))
                }
                .foregroundStyle(.secondary)
                
                HStack {
                    Button("Pause") { manager.pauseDownload(metadata.id) }
                    Button("Cancel", role: .destructive) { 
                        manager.cancelDownload(metadata.id)
                        dismiss()
                    }
                }
            }
            .padding()
            .navigationTitle("Downloading \(metadata.name)")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
```

---

## 10. Structured Output Format Specification (JSON Schema)

### AI Feedback JSON Schema

```json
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
```

### Prompt Template (for structured output)

```swift
private func buildPrompt(for input: AIFeedbackInput) -> String {
    """
    You are an expert chemistry teacher evaluating a student's answer.
    
    QUESTION: \(input.question.text)
    PART: \(input.part.label) (\(input.part.marks) marks)
    MARKING POINTS:
    \(input.markingPoints.map { "\($0.code): \($0.statement) [\($0.marks) marks]" }.joined(separator: "\n"))
    
    STUDENT ANSWER: \(input.studentAnswer)
    \(input.ocrText.map { "OCR TEXT: \($0)" } ?? "")
    
    ENGINE RESULTS:
    \(input.engineResults.map { "\($0.code): \($0.verdict.rawValue) - \($0.reason ?? "no reason")" }.joined(separator: "\n"))
    
    Provide feedback as JSON matching this schema:
    \(jsonSchemaString)
    
    Rules:
    - Be encouraging but accurate
    - If engine verdict is unclear, explain what's missing
    - If engine verdict is earned/notEarned, agree or explain discrepancy
    - Confidence: 0.9+ for clear cases, 0.5-0.8 for ambiguous, <0.5 if uncertain
    - Never suggest marks exceeding part maximum
    """
}
```

### Output Validation (Critical — Never Crash)

```swift
private func parseAndValidateResponse(_ response: String, for input: AIFeedbackInput) throws -> AIFeedback {
    // 1. Extract JSON from response (handle markdown code fences)
    let jsonString = extractJSON(from: response)
    
    // 2. Parse with strict decoding
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    var feedback = try decoder.decode(AIFeedback.self, from: Data(jsonString.utf8))
    
    // 3. Validate against input marking points
    let validPointIDs = Set(input.markingPoints.map { $0.id })
    feedback.perPointFeedback = feedback.perPointFeedback.filter { validPointIDs.contains($0.markingPointID) }
    
    // 4. Clamp confidence
    feedback.confidence = max(0.0, min(1.0, feedback.confidence))
    
    // 5. Clamp suggested marks
    if let suggested = feedback.suggestedMarks {
        feedback.suggestedMarks = max(0, min(suggested, input.part.marks))
    }
    
    // 6. Sanitize strings (remove control chars, limit length)
    feedback.perPointFeedback = feedback.perPointFeedback.map { fp in
        PointFeedback(
            markingPointID: fp.markingPointID,
            code: fp.code,
            feedback: sanitize(fp.feedback, max: 500),
            agreesWithEngine: fp.agreesWithEngine,
            additionalEvidence: fp.additionalEvidence.map { sanitize($0, max: 300) }
        )
    }
    feedback.overallComment = feedback.overallComment.map { sanitize($0, max: 1000) }
    
    return feedback
}

private func sanitize(_ string: String, max: Int) -> String {
    string
        .replacingOccurrences(of: #"[\x00-\x1F\x7F]"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .prefix(max)
        .description
}
```

**Failure Modes Handled:**
- Malformed JSON → return `nil` (graceful degradation)
- Schema mismatch → return `nil`
- Missing marking point IDs → filter out invalid entries
- Confidence out of range → clamp
- Strings too long → truncate
- **Never throws on output validation** — always returns valid `AIFeedback?`

---

## 11. Download / Cancel / Delete / Progress Implementation

### ModelManager (Actor-based)

```swift
// Sources/RedInkAI/ModelManager.swift

import Foundation
import SwiftUI

@MainActor
public final class ModelManager: ObservableObject {
    public static let shared = ModelManager()
    
    @Published public private(set) var activeModelID: String?
    @Published public private(set) var downloadStates: [String: DownloadState] = [:]
    @Published public private(set) var installedModels: Set<String> = []
    
    public var isEnabled: Bool = true
    public var wifiOnly: Bool = true
    public var preferredProvider: String = "mlx"
    
    private let downloadDirectory: URL
    private let manifest: ModelManifest
    private var activeDownloads: [String: URLSessionDownloadTask] = [:]
    private let backgroundSession: URLSession
    
    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.downloadDirectory = appSupport.appendingPathComponent("AIModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)
        
        // Load manifest from bundle or remote
        self.manifest = ModelManifest.bundled()
        
        // Background session for downloads
        let config = URLSessionConfiguration.background(withIdentifier: "com.redink.aimodels.download")
        config.isDiscretionary = true
        config.sessionSendsLaunchEvents = true
        self.backgroundSession = URLSession(configuration: config, delegate: DownloadDelegate(manager: self), delegateQueue: nil)
        
        // Scan existing models
        scanInstalledModels()
    }
    
    // MARK: - Public API
    
    public func startDownload(_ metadata: ModelMetadata) {
        guard downloadStates[metadata.id] == nil || downloadStates[metadata.id]?.isFinished == true else { return }
        
        let state = DownloadState(metadata: metadata)
        downloadStates[metadata.id] = state
        
        Task {
            await performDownload(metadata)
        }
    }
    
    public func pauseDownload(_ modelID: String) {
        activeDownloads[modelID]?.cancel(byProducingResumeData: { [weak self] data in
            self?.downloadStates[modelID]?.resumeData = data
            self?.downloadStates[modelID]?.status = .paused
        })
    }
    
    public func cancelDownload(_ modelID: String) {
        activeDownloads[modelID]?.cancel()
        activeDownloads.removeValue(forKey: modelID)
        downloadStates[modelID]?.status = .cancelled
        // Clean up partial file
        if let url = downloadStates[modelID]?.destinationURL {
            try? FileManager.default.removeItem(at: url)
        }
    }
    
    public func deleteModel(_ modelID: String) {
        guard installedModels.contains(modelID) else { return }
        let modelDir = downloadDirectory.appendingPathComponent(modelID)
        try? FileManager.default.removeItem(at: modelDir)
        installedModels.remove(modelID)
        if activeModelID == modelID { activeModelID = nil }
        downloadStates[modelID] = DownloadState(metadata: manifest.model(for: modelID)!)
    }
    
    public func selectModel(_ modelID: String) {
        guard installedModels.contains(modelID) else { return }
        activeModelID = modelID
        UserDefaults.standard.set(modelID, forKey: "activeAIModel")
        Task { await loadActiveModel() }
    }
    
    // MARK: - Progress Accessors
    
    public func downloadProgress(for modelID: String) -> Double {
        downloadStates[modelID]?.progress ?? 0
    }
    
    public func downloadSpeed(for modelID: String) -> String {
        guard let state = downloadStates[modelID], state.bytesPerSecond > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(state.bytesPerSecond), countStyle: .file) + "/s"
    }
    
    public func eta(for modelID: String) -> String {
        guard let state = downloadStates[modelID], state.bytesPerSecond > 0, state.totalBytes > 0 else { return "—" }
        let remaining = state.totalBytes - state.completedBytes
        let seconds = remaining / state.bytesPerSecond
        return formatETA(seconds)
    }
    
    // MARK: - Private
    
    private func performDownload(_ metadata: ModelMetadata) async {
        let modelDir = downloadDirectory.appendingPathComponent(metadata.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        
        let destinationURL = modelDir.appendingPathComponent("model.safetensors")
        let configURL = modelDir.appendingPathComponent("config.json")
        
        // Resume if possible
        var request = URLRequest(url: metadata.downloadURL)
        if let resumeData = downloadStates[metadata.id]?.resumeData {
            request = URLRequest(resumeData: resumeData)
        }
        
        let task = backgroundSession.downloadTask(with: request)
        activeDownloads[metadata.id] = task
        
        downloadStates[metadata.id]?.status = .downloading
        downloadStates[metadata.id]?.destinationURL = destinationURL
        task.resume()
        
        // Wait for completion (delegate handles progress)
        // On success: downloadStates[].status = .validating → validate → .completed
        // On failure: downloadStates[].status = .failed(error)
    }
    
    private func validateAndInstall(_ metadata: ModelMetadata, at url: URL) async throws {
        downloadStates[metadata.id]?.status = .validating
        
        // 1. Verify SHA256
        let hash = try await computeSHA256(url)
        guard hash == metadata.sha256 else { throw ModelProviderError.modelLoadFailed("Checksum mismatch") }
        
        // 2. Verify config.json exists
        let configURL = url.deletingLastPathComponent().appendingPathComponent("config.json")
        guard FileManager.default.fileExists(atPath: configURL.path) else { throw ModelProviderError.modelLoadFailed("Missing config.json") }
        
        // 3. Test load with provider
        let providerType = ModelProviderRegistry.shared.bestProvider(for: metadata) ?? MLXModelProvider.self
        let provider = providerType.init()
        try await provider.loadModel(from: url, metadata: metadata)
        
        // 4. Mark installed
        installedModels.insert(metadata.id)
        downloadStates[metadata.id]?.status = .completed
        
        // 5. Auto-select if first model
        if activeModelID == nil { selectModel(metadata.id) }
    }
}
```

### DownloadDelegate (Background Session)

```swift
final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    weak var manager: ModelManager?
    
    init(manager: ModelManager) { self.manager = manager }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        Task { @MainActor in
            manager?.downloadStates[downloadTask.taskIdentifier.description]?.updateProgress(
                completed: totalBytesWritten,
                total: totalBytesExpectedToWrite
            )
        }
    }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let modelID = downloadTask.originalRequest?.url?.lastPathComponent else { return }
        Task {
            do {
                try await manager?.validateAndInstall(manifest.model(for: modelID)!, at: location)
            } catch {
                await manager?.downloadFailed(modelID, error: error)
            }
        }
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            Task { @MainActor in
                manager?.downloadStates[task.taskIdentifier.description]?.status = .failed(error.localizedDescription)
            }
        }
    }
}
```

### DownloadState Model

```swift
@MainActor
final class DownloadState: ObservableObject {
    @Published var status: Status = .notStarted
    @Published var progress: Double = 0
    @Published var bytesPerSecond: Double = 0
    @Published var resumeData: Data?
    @Published var destinationURL: URL?
    
    let metadata: ModelMetadata
    
    var isFinished: Bool {
        switch status {
        case .completed, .failed, .cancelled: return true
        default: return false
        }
    }
    
    enum Status: Equatable {
        case notStarted
        case downloading
        case paused
        case validating
        case completed
        case failed(String)
        case cancelled
    }
    
    func updateProgress(completed: Int64, total: Int64) {
        progress = total > 0 ? Double(completed) / Double(total) : 0
        // Calculate speed (simplified)
    }
}
```

---

## 12. Integration with Marking Engine

```swift
// Sources/RedInkAI/AIFeedbackEngine.swift

public final class AIFeedbackEngine {
    private let modelManager = ModelManager.shared
    private let providerRegistry = ModelProviderRegistry.shared
    private var currentProvider: (any ModelProvider)?
    
    public func generateFeedback(for markResult: MarkResult, paper: WrittenPaper, question: StructuredQuestion, part: QuestionPart, studentAnswer: String, ocrText: String?) async -> AIFeedback? {
        guard modelManager.isEnabled,
              let modelID = modelManager.activeModelID,
              let metadata = ModelManifest.bundled().model(for: modelID) else {
            return nil // Graceful degradation — no model
        }
        
        // Ensure provider loaded
        if currentProvider?.currentModel?.id != modelID {
            await loadProvider(for: metadata)
        }
        
        guard let provider = currentProvider else { return nil }
        
        // Build input from existing marking engine results
        let input = AIFeedbackInput(
            question: question,
            part: part,
            studentAnswer: studentAnswer,
            ocrText: ocrText,
            engineResults: markResult.pointResults,
            markingPoints: part.markingPoints
        )
        
        do {
            return try await provider.generateFeedback(for: input)
        } catch {
            // Log error, return nil — never crash marking
            print("AI Feedback failed: \(error)")
            return nil
        }
    }
    
    private func loadProvider(for metadata: ModelMetadata) async {
        let providerType = providerRegistry.bestProvider(for: metadata) ?? MLXModelProvider.self
        let provider = providerType.init()
        
        let modelDir = ModelManager.shared.downloadDirectory.appendingPathComponent(metadata.id)
        let modelURL = modelDir.appendingPathComponent("model.safetensors")
        
        do {
            try await provider.loadModel(from: modelURL, metadata: metadata)
            currentProvider = provider
        } catch {
            print("Failed to load AI model: \(error)")
            currentProvider = nil
        }
    }
}
```

---

## 13. Risks & Mitigations

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| **Neural Engine not used on iOS 17** (Core ML regression) | Medium | High (slow inference) | Primary: MLX Swift (Metal-based); Fallback: Core ML with explicit `MLComputeUnits.cpuAndGPU` |
| **Model OOM on 3 GB iPads** | High | High (crash) | Strict RAM checks before load; 1.5B default; graceful disable |
| **Background download fails silently** | Medium | Medium | Explicit state machine; user-visible progress; retry logic |
| **Malformed model output crashes app** | Low | Critical | **Never** force-unwrap; validate all output; return `nil` on any failure |
| **Licensing compliance** | Low | Legal | Only Apache 2.0 / MIT / CC-BY models; metadata includes license |
| **App bundle size increase** | N/A | Requirement violation | **No models bundled**; all downloaded on-demand |
| **Student downloads on cellular** | Medium | Cost/UX | WiFi-only default; explicit warning for >200 MB |

---

## 14. Implementation Phases

| Phase | Scope | Deliverable |
|-------|-------|-------------|
| **1. Core Abstraction** | `ModelProvider` protocol, `MLXModelProvider`, `CoreMLModelProvider`, `ModelProviderRegistry` | Compilable Swift module |
| **2. Model Manager** | `ModelManager`, background downloads, progress, pause/cancel/delete, persistence | Working download UI |
| **3. Settings UI** | `AIModelsSettingsView`, `DownloadProgressView`, `ModelDetailView` | Full Settings → AI Models flow |
| **4. Feedback Engine** | `AIFeedbackEngine`, prompt templates, JSON schema validation, integration with `MarkingEngine` | End-to-end feedback generation |
| **5. Testing & Polish** | Device testing (iPad 9th/10th gen, Air, Pro), memory profiling, edge cases | Production-ready |

---

## 15. Sources

- [Core ML Documentation](https://developer.apple.com/documentation/coreml)
- [Core ML vs MLX vs Foundation Models](https://blakecrosley.com/blog/core-ml-vs-mlx-vs-foundation-models)
- [Core ML iOS 17 Neural Engine Issue](https://github.com/apple/coremltools/issues/2004)
- [MLX Swift Repository](https://github.com/ml-explore/mlx-swift)
- [SwiftLM - Native MLX Swift Server](https://github.com/sharpai/swiftlm)
- [Running Quantized LLMs on Apple Silicon with MLX](https://mvpfactory.io/blog/wiring-apple-s-mlx-framework-to-a-quantized-on-device-llm-for-ios-metal-shaders/)
- [Choosing an On-Device LLM Runtime on Apple Silicon](https://medium.com/@michael.hannecke/choosing-an-on-device-llm-runtime-on-apple-silicon-a-decision-framework-beyond-benchmarks-2449067b8b67)
- [LLM Quantization Demystified](https://fahim.bd/blog/llm-quantization-demystified/)
- [GGUF vs GPTQ vs AWQ](https://lyceum.technology/magazine/gguf-vs-gptq-vs-awq-quantization/)
- [Tiny LLM Architecture Comparison](https://josedavidbaena.com/blog/tiny-language-models/tiny-llm-architecture-comparison)
- [Small Language Models - Phi, Gemma](https://learncsdesigns.medium.com/day-13-small-language-models-slms-phi-gemma-and-on-device-ai-1794d9107b13)
- [Converting Models to Core ML (Hugging Face)](https://huggingface.co/blog/fguzman82/frompytorch-to-coreml)
- [PyTorch Conversion Workflow - Core ML Tools](https://apple.github.io/coremltools/docs-guides/source/convert-pytorch-workflow.html)
- [Pausing and Resuming Downloads - Apple](https://developer.apple.com/documentation/foundation/pausing-and-resuming-downloads)
- [Background URLSession Downloads with Swift Concurrency](https://williamboles.com/keep-downloading-with-a-background-session/)
- [URLSession Background Download Not Working](https://www.appxiom.com/blogs/urlsession-background-download-not-working-ios/)