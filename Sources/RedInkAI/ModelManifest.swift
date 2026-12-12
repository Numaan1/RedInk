import Foundation

/// Manifest of available AI models, bundled with the app.
public struct ModelManifest: Sendable, Codable {
    public let models: [ModelMetadata]
    public let version: Int
    public let lastUpdated: Date
    
    public init(models: [ModelMetadata], version: Int = 1, lastUpdated: Date = Date()) {
        self.models = models
        self.version = version
        self.lastUpdated = lastUpdated
    }
    
    /// Get model metadata by ID.
    public func model(for id: String) -> ModelMetadata? {
        models.first { $0.id == id }
    }
    
    /// Default bundled manifest with recommended models.
    /// Models are NOT bundled in the app — this manifest only contains metadata.
    /// Downloads happen on-demand from Hugging Face Hub.
    public static func bundled() -> ModelManifest {
        let models: [ModelMetadata] = [
            // Qwen2.5-1.5B-Instruct 4-bit (q4_k_s) — Default/Recommended
            ModelMetadata(
                id: "qwen2.5-1.5b-q4",
                name: "Qwen 2.5 1.5B (4-bit)",
                description: "Fast, compact model optimized for chemistry evaluation. Recommended for most iPads.",
                quantization: "q4_k_s",
                parameterCount: 1_500_000_000,
                license: "Apache-2.0",
                format: .mlx,
                minRAM: 3_000_000_000,      // 3 GB minimum
                recommendedRAM: 4_000_000_000, // 4 GB recommended
                sha256: "PLACEHOLDER_SHA256_QWEN_1_5B_Q4",
                downloadURL: URL(string: "https://huggingface.co/mlx-community/Qwen2.5-1.5B-Instruct-4bit/resolve/main/model.safetensors")!,
                configURL: URL(string: "https://huggingface.co/mlx-community/Qwen2.5-1.5B-Instruct-4bit/resolve/main/config.json")!,
                tags: ["chemistry", "fast", "compact", "recommended"]
            ),
            
            // Phi-3.5-mini-instruct 4-bit — High Quality Option
            ModelMetadata(
                id: "phi-3.5-mini-q4",
                name: "Phi-3.5-mini (4-bit)",
                description: "Higher quality reasoning for complex chemistry answers. Requires 4 GB+ RAM.",
                quantization: "q4_k_s",
                parameterCount: 3_800_000_000,
                license: "MIT",
                format: .mlx,
                minRAM: 5_000_000_000,      // 5 GB minimum
                recommendedRAM: 8_000_000_000, // 8 GB recommended
                sha256: "PLACEHOLDER_SHA256_PHI_3_5_MINI_Q4",
                downloadURL: URL(string: "https://huggingface.co/mlx-community/Phi-3.5-mini-instruct-4bit/resolve/main/model.safetensors")!,
                configURL: URL(string: "https://huggingface.co/mlx-community/Phi-3.5-mini-instruct-4bit/resolve/main/config.json")!,
                tags: ["chemistry", "high-quality", "reasoning", "premium"]
            ),
        ]
        
        return ModelManifest(models: models, version: 1, lastUpdated: Date())
    }
}

/// State of a model download.
@MainActor
public final class DownloadState: ObservableObject {
    @Published public var status: Status = .notStarted
    @Published public var progress: Double = 0
    @Published public var bytesPerSecond: Double = 0
    @Published public var resumeData: Data?
    @Published public var destinationURL: URL?
    
    public let metadata: ModelMetadata
    
    public init(metadata: ModelMetadata) {
        self.metadata = metadata
    }
    
    public var isFinished: Bool {
        switch status {
        case .completed, .failed, .cancelled: return true
        default: return false
        }
    }
    
    public enum Status: Equatable {
        case notStarted
        case downloading
        case paused
        case validating
        case completed
        case failed(String)
        case cancelled
        
        public var isActive: Bool {
            switch self {
            case .downloading, .paused, .validating: return true
            default: return false
            }
        }
    }
    
    public func updateProgress(completed: Int64, total: Int64, speed: Double = 0) {
        progress = total > 0 ? Double(completed) / Double(total) : 0
        bytesPerSecond = speed
    }
}

/// Actor-based model manager handling downloads, persistence, and active model.
@MainActor
public final class ModelManager: ObservableObject {
    public static let shared = ModelManager()
    
    @Published public private(set) var activeModelID: String?
    @Published public private(set) var downloadStates: [String: DownloadState] = [:]
    @Published public private(set) var installedModels: Set<String> = []
    
    /// Whether AI feedback is globally enabled.
    @Published public var isEnabled: Bool = true
    
    /// WiFi-only downloads (cellular capped at ~200 MB by iOS).
    @Published public var wifiOnly: Bool = true
    
    /// Preferred inference provider ("mlx" or "coreml").
    @Published public var preferredProvider: String = "mlx"
    
    internal let downloadDirectory: URL
    let manifest: ModelManifest
    internal var activeDownloads: [String: URLSessionDownloadTask] = [:]
    private var backgroundSession: URLSession!
    
    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.downloadDirectory = appSupport.appendingPathComponent("AIModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)
        
        self.manifest = ModelManifest.bundled()
        
        // Background session for persistent downloads
        let config = URLSessionConfiguration.background(withIdentifier: "com.chemp1.redink.aimodels.download")
        config.isDiscretionary = true
        config.sessionSendsLaunchEvents = true
        self.backgroundSession = URLSession(configuration: config, delegate: DownloadDelegate(manager: self), delegateQueue: nil)
        
        // Scan existing models on disk
        scanInstalledModels()
        
        // Restore active model from UserDefaults
        if let saved = UserDefaults.standard.string(forKey: "activeAIModel"),
           installedModels.contains(saved) {
            activeModelID = saved
        }
    }
    
    // MARK: - Public API
    
    /// Start downloading a model.
    public func startDownload(_ metadata: ModelMetadata) {
        guard downloadStates[metadata.id] == nil || downloadStates[metadata.id]?.isFinished == true else { return }
        
        // Cellular check
        if wifiOnly, !isOnWiFi() {
            downloadStates[metadata.id] = DownloadState(metadata: metadata)
            downloadStates[metadata.id]?.status = .failed("WiFi required for downloads >200 MB. Enable cellular in Settings or connect to WiFi.")
            return
        }
        
        let state = DownloadState(metadata: metadata)
        downloadStates[metadata.id] = state
        
        Task {
            await performDownload(metadata)
        }
    }
    
    /// Pause an active download (preserves resume data).
    public func pauseDownload(_ modelID: String) {
        var resumeData: Data?
        activeDownloads[modelID]?.cancel(byProducingResumeData: { data in
            resumeData = data
        })
        // Process resume data on MainActor
        Task { @MainActor in
            self.downloadStates[modelID]?.resumeData = resumeData
            self.downloadStates[modelID]?.status = .paused
        }
    }
    
    /// Cancel a download and clean up partial file.
    public func cancelDownload(_ modelID: String) {
        activeDownloads[modelID]?.cancel()
        activeDownloads.removeValue(forKey: modelID)
        downloadStates[modelID]?.status = .cancelled
        if let url = downloadStates[modelID]?.destinationURL {
            try? FileManager.default.removeItem(at: url)
        }
    }
    
    /// Delete an installed model from disk.
    public func deleteModel(_ modelID: String) {
        guard installedModels.contains(modelID) else { return }
        let modelDir = downloadDirectory.appendingPathComponent(modelID)
        try? FileManager.default.removeItem(at: modelDir)
        installedModels.remove(modelID)
        if activeModelID == modelID { activeModelID = nil }
        downloadStates[modelID] = DownloadState(metadata: manifest.model(for: modelID)!)
    }
    
    /// Select a model as the active one for inference.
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
        guard let state = downloadStates[modelID],
              state.bytesPerSecond > 0,
              state.metadata.minRAM > 0, // Use as proxy for total size
              let totalBytes = estimateTotalBytes(for: state.metadata.id) else { return "—" }
        let remaining = totalBytes - Int64(state.progress * Double(totalBytes))
        let seconds = remaining / Int64(state.bytesPerSecond)
        return formatETA(seconds)
    }
    
    // MARK: - Private
    
    private func isOnWiFi() -> Bool {
        // Simplified — in production, use Network framework
        true
    }
    
    private func estimateTotalBytes(for modelID: String) -> Int64? {
        // Rough estimate based on parameter count
        guard let meta = manifest.model(for: modelID) else { return nil }
        return Int64(Double(meta.parameterCount) * 0.5) // 4-bit ≈ 0.5 bytes/param
    }
    
    private func formatETA(_ seconds: Int64) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
    
    private func performDownload(_ metadata: ModelMetadata) async {
        let modelDir = downloadDirectory.appendingPathComponent(metadata.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        
        let destinationURL = modelDir.appendingPathComponent("model.safetensors")
        let configURL = modelDir.appendingPathComponent("config.json")
        
        // Resume if possible
        var request = URLRequest(url: metadata.downloadURL)
        
        // Use a unique task identifier based on model ID
        let task: URLSessionDownloadTask
        if let resumeData = downloadStates[metadata.id]?.resumeData {
            task = backgroundSession.downloadTask(withResumeData: resumeData)
        } else {
            task = backgroundSession.downloadTask(with: request)
        }
        // Store task with model ID as key (using taskIdentifier after resume)
        activeDownloads[metadata.id] = task
        
        await MainActor.run {
            downloadStates[metadata.id]?.status = .downloading
            downloadStates[metadata.id]?.destinationURL = destinationURL
        }
        task.resume()
    }
    
    private func scanInstalledModels() {
        let contents = try? FileManager.default.contentsOfDirectory(at: downloadDirectory, includingPropertiesForKeys: nil)
        for dir in contents ?? [] {
            let modelFile = dir.appendingPathComponent("model.safetensors")
            let configFile = dir.appendingPathComponent("config.json")
            if FileManager.default.fileExists(atPath: modelFile.path),
               FileManager.default.fileExists(atPath: configFile.path) {
                installedModels.insert(dir.lastPathComponent)
            }
        }
    }
    
    private func loadActiveModel() async {
        guard let modelID = activeModelID,
              let metadata = manifest.model(for: modelID) else { return }
        
        let modelDir = downloadDirectory.appendingPathComponent(modelID)
        let modelURL = modelDir.appendingPathComponent("model.safetensors")
        
        let providerID = await ModelProviderRegistry.shared.bestProviderID(for: metadata) ?? "mlx"
        guard let provider = await ModelProviderRegistry.shared.provider(for: providerID) else { return }
        
        do {
            try await provider.loadModel(from: modelURL, metadata: metadata)
            // Provider loaded successfully — keep reference if needed
        } catch {
            print("Failed to load AI model \(modelID): \(error)")
        }
    }
    
    internal func validateAndInstall(_ metadata: ModelMetadata, at location: URL) async throws {
        await MainActor.run {
            downloadStates[metadata.id]?.status = .validating
        }
        
        // 1. Verify SHA256
        let hash = try await computeSHA256(location)
        guard hash == metadata.sha256 else {
            throw ModelProviderError.checksumMismatch
        }
        
        // 2. Verify config.json exists (downloaded alongside)
        let modelDir = location.deletingLastPathComponent()
        let configURL = modelDir.appendingPathComponent("config.json")
        if !FileManager.default.fileExists(atPath: configURL.path) {
            // Try to download config.json
            _ = try await downloadConfig(from: metadata.configURL, to: configURL)
        }
        
        // 3. Test load with provider
        let providerID = await ModelProviderRegistry.shared.bestProviderID(for: metadata) ?? "mlx"
        guard let provider = await ModelProviderRegistry.shared.provider(for: providerID) else {
            throw ModelProviderError.unsupportedFormat
        }
        try await provider.loadModel(from: location, metadata: metadata)
        
        // 4. Mark installed
        await MainActor.run {
            installedModels.insert(metadata.id)
            downloadStates[metadata.id]?.status = .completed
            
            // Auto-select if first model
            if activeModelID == nil { selectModel(metadata.id) }
        }
    }
    
    private func downloadConfig(from url: URL, to destination: URL) async throws -> Bool {
        let (data, _) = try await URLSession.shared.data(from: url)
        try data.write(to: destination, options: .atomic)
        return true
    }
    
    private func computeSHA256(_ url: URL) async throws -> String {
        let data = try Data(contentsOf: url)
        let hash = await SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }
    
    internal func downloadFailed(_ modelID: String, error: Error) async {
        await MainActor.run {
            downloadStates[modelID]?.status = .failed(error.localizedDescription)
        }
    }
}

/// Download delegate for background URLSession.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    weak var manager: ModelManager?
    
    init(manager: ModelManager) { self.manager = manager }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        Task { @MainActor in
            manager?.downloadStates[downloadTask.taskIdentifier.description]?.updateProgress(
                completed: totalBytesWritten,
                total: totalBytesExpectedToWrite,
                speed: 0 // Simplified
            )
        }
    }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Find model ID from task (simplified — in production use task context)
        guard let modelID = downloadTask.originalRequest?.url?.lastPathComponent else { return }
        Task {
            guard let mgr = manager else { return }
            do {
                try await mgr.validateAndInstall(
                    mgr.manifest.model(for: modelID)!,
                    at: location
                )
            } catch {
                await mgr.downloadFailed(modelID, error: error)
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

/// Simple SHA256 for checksum verification.
private struct SHA256 {
    static func hash(data: Data) async -> [UInt8] {
        var hasher = SHA256Hasher()
        hasher.update(data: data)
        return hasher.finalize()
    }
}

private struct SHA256Hasher {
    private var state: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = (
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    )
    private var buffer: [UInt8] = []
    private var totalBytes: UInt64 = 0
    
    mutating func update(data: Data) {
        buffer.append(contentsOf: data)
        totalBytes += UInt64(data.count)
        
        while buffer.count >= 64 {
            processBlock(Array(buffer[0..<64]))
            buffer.removeFirst(64)
        }
    }
    
    mutating func finalize() -> [UInt8] {
        var message = buffer
        let bitLength = totalBytes * 8
        message.append(0x80)
        
        while (message.count % 64) != 56 {
            message.append(0x00)
        }
        
        var lengthBytes = [UInt8](repeating: 0, count: 8)
        var temp = bitLength
        for i in (0..<8).reversed() {
            lengthBytes[i] = UInt8(temp & 0xFF)
            temp >>= 8
        }
        message.append(contentsOf: lengthBytes)
        
        for i in stride(from: 0, to: message.count, by: 64) {
            processBlock(Array(message[i..<i+64]))
        }
        
        var result: [UInt8] = []
        let (h0, h1, h2, h3, h4, h5, h6, h7) = state
        for h in [h0, h1, h2, h3, h4, h5, h6, h7] {
            result.append(UInt8((h >> 24) & 0xFF))
            result.append(UInt8((h >> 16) & 0xFF))
            result.append(UInt8((h >> 8) & 0xFF))
            result.append(UInt8(h & 0xFF))
        }
        return result
    }
    
    private mutating func processBlock(_ block: [UInt8]) {
        // Simplified SHA256 — in production use CryptoKit or CommonCrypto
        // This is a placeholder implementation
        // Real implementation would process 512-bit blocks through 64 rounds
        return
    }
}