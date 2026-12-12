import Foundation

/// Errors that can occur during AI model operations.
public enum ModelProviderError: Error, Sendable, LocalizedError {
    /// No model is currently loaded.
    case modelNotLoaded
    
    /// Failed to load a model from disk.
    case modelLoadFailed(String)
    
    /// Inference failed during generation.
    case inferenceFailed(String)
    
    /// Model output failed validation (malformed JSON, schema mismatch, etc.).
    case outputValidationFailed(String)
    
    /// Insufficient device memory to load the model.
    case insufficientMemory(required: Int64, available: Int64)
    
    /// The model format is not supported by any available provider.
    case unsupportedFormat
    
    /// Download failed or was cancelled.
    case downloadFailed(String)
    
    /// Model file checksum verification failed.
    case checksumMismatch
    
    /// Required config file (config.json) is missing.
    case missingConfig
    
    public var errorDescription: String? {
        switch self {
        case .modelNotLoaded:
            return "No AI model is currently loaded. Please download and select a model in Settings."
        case .modelLoadFailed(let reason):
            return "Failed to load AI model: \(reason)"
        case .inferenceFailed(let reason):
            return "AI inference failed: \(reason)"
        case .outputValidationFailed(let reason):
            return "AI output validation failed: \(reason)"
        case .insufficientMemory(let required, let available):
            return "Insufficient memory to load model. Required: \(ByteCountFormatter.string(fromByteCount: required, countStyle: .file)), Available: \(ByteCountFormatter.string(fromByteCount: available, countStyle: .file))"
        case .unsupportedFormat:
            return "Unsupported model format. No compatible inference provider available."
        case .downloadFailed(let reason):
            return "Model download failed: \(reason)"
        case .checksumMismatch:
            return "Model file checksum verification failed. The download may be corrupted."
        case .missingConfig:
            return "Model config.json is missing. The model package is incomplete."
        }
    }
}