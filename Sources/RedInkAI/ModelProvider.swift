import Foundation
import RedInkCore

#if canImport(CoreML)
import CoreML
#endif

#if canImport(MLX)
import MLX
import MLXLMCommon
#endif

/// Metadata describing an AI model.
public struct ModelMetadata: Sendable, Codable, Hashable {
    public let id: String
    public let name: String
    public let description: String
    public let quantization: String
    public let parameterCount: Int
    public let license: String
    public let format: ModelFormat
    public let minRAM: Int64
    public let recommendedRAM: Int64
    public let sha256: String
    public let downloadURL: URL
    public let configURL: URL
    public let tags: [String]
    
    public enum ModelFormat: String, Sendable, Codable {
        case mlx, coreml, gguf
    }
    
    public init(
        id: String,
        name: String,
        description: String,
        quantization: String,
        parameterCount: Int,
        license: String,
        format: ModelFormat,
        minRAM: Int64,
        recommendedRAM: Int64,
        sha256: String,
        downloadURL: URL,
        configURL: URL,
        tags: [String] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.quantization = quantization
        self.parameterCount = parameterCount
        self.license = license
        self.format = format
        self.minRAM = minRAM
        self.recommendedRAM = recommendedRAM
        self.sha256 = sha256
        self.downloadURL = downloadURL
        self.configURL = configURL
        self.tags = tags
    }
}

/// Core protocol for any on-device inference backend.
public protocol ModelProvider: Actor, Sendable {
    /// Unique identifier for this provider (e.g., "mlx", "coreml").
    static var providerID: String { get }
    
    /// Human-readable name for UI display.
    static var displayName: String { get }
    
    /// Currently loaded model metadata, or nil if none loaded.
    var currentModel: ModelMetadata? { get }
    
    /// Load a model from local file URL.
    /// - Parameters:
    ///   - url: URL to the model weights file (e.g., model.safetensors or .mlpackage)
    ///   - metadata: Model metadata including config URL
    /// - Throws: ModelProviderError on failure
    func loadModel(from url: URL, metadata: ModelMetadata) async throws
    
    /// Unload the current model and free all resources.
    func unloadModel() async
    
    /// Generate structured feedback for a student answer.
    /// - Returns: Validated AIFeedback, or nil if model unavailable/invalid output
    /// - Throws: ModelProviderError for recoverable failures (OOM, etc.)
    func generateFeedback(for input: AIFeedbackInput) async throws -> AIFeedback?
    
    /// Check if this provider is available on the current device.
    static func isAvailable() -> Bool
    
    /// Estimate memory footprint for a model.
    /// Returns required bytes (weights + KV cache + overhead).
    static func estimatedMemory(for metadata: ModelMetadata) -> Int64
}

/// Registry for dynamic provider selection based on device capabilities.
public final actor ModelProviderRegistry {
    public static let shared = ModelProviderRegistry()
    
    private var providers: [String: any ModelProvider.Type] = [:]
    
    private init() {
        // Register built-in providers
        providers["mlx"] = MLXModelProvider.self
        providers["coreml"] = CoreMLModelProvider.self
    }
    
    /// Register a provider type (actor-isolated for thread safety).
    public func register(_ providerType: any ModelProvider.Type) {
        providers[providerType.providerID] = providerType
    }
    
    /// Get all providers available on this device.
    public func availableProviders() async -> [any ModelProvider.Type] {
        providers.values.filter { $0.isAvailable() }
    }
    
    /// Select the best provider ID for a model based on availability and RAM.
    /// Prefers MLX on Apple Silicon, falls back to Core ML.
    public func bestProviderID(for metadata: ModelMetadata) async -> String? {
        let available = providers.values.filter { $0.isAvailable() }
        let physicalMemory = ProcessInfo.processInfo.physicalMemory
        
        return available
            .filter { $0.estimatedMemory(for: metadata) <= physicalMemory }
            .max { lhs, rhs in
                // Prefer MLX over Core ML
                let lhsPref = lhs.providerID == "mlx" ? 1 : 0
                let rhsPref = rhs.providerID == "mlx" ? 1 : 0
                return lhsPref < rhsPref
            }?.providerID
    }
    
    /// Instantiate a provider by ID.
    public func provider(for id: String) -> (any ModelProvider)? {
        switch id {
        case "mlx": return MLXModelProvider()
        case "coreml": return CoreMLModelProvider()
        default: return nil
        }
    }
}

/// MLX Swift provider (primary for Apple Silicon).
/// Requires `#if canImport(MLX)` guard — MLX only runs on device, not simulator.
public final actor MLXModelProvider: ModelProvider {
    public static let providerID = "mlx"
    public static let displayName = "MLX (Apple Silicon)"
    
    public private(set) var currentModel: ModelMetadata?
    private var modelContainer: MLXModelContainer?
    
    public static func isAvailable() -> Bool {
        #if targetEnvironment(simulator)
        return false // MLX requires Metal on physical device
        #else
        return true
        #endif
    }
    
    public static func estimatedMemory(for metadata: ModelMetadata) -> Int64 {
        // 4-bit quantization ≈ 0.5 bytes per parameter
        let weights = Int64(Double(metadata.parameterCount) * 0.5)
        let kvCache: Int64 = 256 * 1024 * 1024 // 256 MB for ~2k context
        let overhead: Int64 = 512 * 1024 * 1024 // 512 MB system overhead
        return weights + kvCache + overhead
    }
    
    public func loadModel(from url: URL, metadata: ModelMetadata) async throws {
        #if canImport(MLX)
        // MLX loading implementation
        let configURL = url.deletingLastPathComponent().appendingPathComponent("config.json")
        let container = try await MLXModelContainer.load(from: url, configURL: configURL)
        self.modelContainer = container
        self.currentModel = metadata
        #else
        throw ModelProviderError.unsupportedFormat
        #endif
    }
    
    public func unloadModel() async {
        modelContainer = nil
        currentModel = nil
    }
    
    public func generateFeedback(for input: AIFeedbackInput) async throws -> AIFeedback? {
        #if canImport(MLX)
        guard let container = modelContainer else { throw ModelProviderError.modelNotLoaded }
        
        let prompt = buildPrompt(for: input)
        let response = try await container.generate(prompt: prompt, maxTokens: 512, temperature: 0.1)
        return try AIFeedbackSchema.parseAndValidate(response, for: input)
        #else
        return nil
        #endif
    }
}

/// Core ML provider (fallback for compatibility).
public final actor CoreMLModelProvider: ModelProvider {
    public static let providerID = "coreml"
    public static let displayName = "Core ML"
    
    public private(set) var currentModel: ModelMetadata?
    private var model: MLModel?
    
    public static func isAvailable() -> Bool {
        true
    }
    
    public static func estimatedMemory(for metadata: ModelMetadata) -> Int64 {
        // Core ML models include weights in .mlpackage
        return metadata.minRAM + Int64(256 * 1024 * 1024)
    }
    
    public func loadModel(from url: URL, metadata: ModelMetadata) async throws {
        #if canImport(CoreML)
        let compiledURL = try await MLModel.compileModel(at: url)
        let model = try MLModel(contentsOf: compiledURL)
        self.model = model
        self.currentModel = metadata
        #else
        throw ModelProviderError.unsupportedFormat
        #endif
    }
    
    public func unloadModel() async {
        model = nil
        currentModel = nil
    }
    
    public func generateFeedback(for input: AIFeedbackInput) async throws -> AIFeedback? {
        #if canImport(CoreML)
        guard let model = model else { throw ModelProviderError.modelNotLoaded }

        let prompt = buildPrompt(for: input)

        // Build a feature provider from the prompt. Core ML LLM packages typically
        // expose a single string input; try the common feature names.
        let inputFeatures: [String: MLFeatureValue] = [
            "prompt": MLFeatureValue(string: prompt),
            "input_ids": MLFeatureValue(string: prompt),
            "text": MLFeatureValue(string: prompt),
        ]
        let inputProvider = MLDictionaryFeatureProvider(dictionary: inputFeatures)

        let options = MLPredictionOptions()
        let output = try model.prediction(from: inputProvider, options: options)

        // Extract the generated text from the first string-valued output feature.
        var generatedText: String?
        for featureName in ["output", "generated_text", "text", "completion"] {
            if let feature = output.featureNamed(featureName),
               case .string(let value) = feature.featureValue {
                generatedText = value
                break
            }
        }
        guard let generatedText, !generatedText.isEmpty else {
            throw ModelProviderError.inferenceFailed("Core ML model returned no generated text.")
        }

        return try AIFeedbackSchema.parseAndValidate(generatedText, for: input)
        #else
        throw ModelProviderError.unsupportedFormat
        #endif
    }
}

/// Build the AI feedback prompt from marking input.
/// Shared by both MLXModelProvider and CoreMLModelProvider.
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
    \(AIFeedbackSchema.jsonSchemaString)
    
    Rules:
    - Be encouraging but accurate
    - If engine verdict is unclear, explain what's missing
    - If engine verdict is earned/notEarned, agree or explain discrepancy
    - Confidence: 0.9+ for clear cases, 0.5-0.8 for ambiguous, <0.5 if uncertain
    - Never suggest marks exceeding part maximum
    """
}

/// Placeholder for MLX model container (replace with actual MLX Swift API).
#if canImport(MLX)
public final class MLXModelContainer: Sendable {
    let model: LLMModel
    let tokenizer: Tokenizer
    
    static func load(from url: URL, configURL: URL) async throws -> MLXModelContainer {
        // Implementation depends on MLX Swift API
        fatalError("MLX integration pending")
    }
    
    func generate(prompt: String, maxTokens: Int, temperature: Float) async throws -> String {
        // Implementation depends on MLX Swift API
        fatalError("MLX integration pending")
    }
}
#else
/// Stub for non-MLX platforms (simulator, Linux host).
public final class MLXModelContainer: Sendable {
    static func load(from url: URL, configURL: URL) async throws -> MLXModelContainer {
        throw ModelProviderError.unsupportedFormat
    }
    
    func generate(prompt: String, maxTokens: Int, temperature: Float) async throws -> String {
        throw ModelProviderError.unsupportedFormat
    }
}
#endif