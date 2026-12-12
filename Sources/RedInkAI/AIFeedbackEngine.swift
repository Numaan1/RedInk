import Foundation
import RedInkCore

/// Integration layer between the deterministic marking engine and AI feedback.
/// Called after marking completes to optionally generate AI feedback.
@MainActor
public final class AIFeedbackEngine {
    private let modelManager = ModelManager.shared
    private var currentProvider: (any ModelProvider)?
    
    public init() {}
    
    /// Generate AI feedback for a marked answer.
    /// Returns nil gracefully if no model is installed, loading fails, or inference fails.
    /// Never throws — all errors are logged and result in nil return.
    public func generateFeedback(
        for markResult: MarkResult,
        paper: WrittenPaper,
        question: StructuredQuestion,
        part: QuestionPart,
        studentAnswer: String,
        ocrText: String?
    ) async -> AIFeedback? {
        // Graceful degradation checks
        guard modelManager.isEnabled else { return nil }
        guard let modelID = modelManager.activeModelID else { return nil }
        guard let metadata = ModelManifest.bundled().model(for: modelID) else { return nil }
        
        // Ensure provider is loaded for this model
        if let cp = currentProvider {
            let cm = await cp.currentModel
            if cm?.id != modelID {
                await loadProvider(for: metadata)
            }
        } else {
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
            // Log error but never crash marking pipeline
            print("AI Feedback failed: \(error)")
            return nil
        }
    }
    
    /// Load or reload the provider for a model.
    private func loadProvider(for metadata: ModelMetadata) async {
        let providerID = await ModelProviderRegistry.shared.bestProviderID(for: metadata) ?? "mlx"
        guard let provider = await ModelProviderRegistry.shared.provider(for: providerID) else { return }
        
        let modelDir = ModelManager.shared.downloadDirectory.appendingPathComponent(metadata.id)
        let modelURL = modelDir.appendingPathComponent("model.safetensors")
        
        do {
            try await provider.loadModel(from: modelURL, metadata: metadata)
            currentProvider = provider
        } catch {
            print("Failed to load AI model \(metadata.id): \(error)")
            currentProvider = nil
        }
    }
    
    /// Unload the current provider (e.g., on memory pressure).
    public func unloadProvider() async {
        await currentProvider?.unloadModel()
        currentProvider = nil
    }
    
    /// Check if AI feedback is currently available.
    public var isAvailable: Bool {
        modelManager.isEnabled &&
        modelManager.activeModelID != nil &&
        modelManager.installedModels.contains(modelManager.activeModelID!)
    }
}