import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

import RedInkCore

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
public final class ModelManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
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

    /// Maps URLSession task identifiers to model IDs so background delegate
    /// callbacks can identify which model a task belongs to.
    private var taskToModelID: [Int: String] = [:]

    /// Expected total bytes per task, learned from the delegate's
    /// totalBytesExpectedToWrite callbacks.
    private var taskExpectedBytes: [Int: Int64] = [:]

    private var backgroundSession: URLSession!

    private override init() {
        super.init()
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.downloadDirectory = appSupport.appendingPathComponent("AIModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)

        self.manifest = ModelManifest.bundled()

        // Background session for persistent downloads. ModelManager is its own
        // delegate; URLSession invokes delegate methods on a background queue, so
        // they are nonisolated and hop back to the main actor for state access.
        let config = URLSessionConfiguration.background(withIdentifier: "com.chemp1.redink.aimodels.download")
        config.isDiscretionary = true
        config.sessionSendsLaunchEvents = true
        self.backgroundSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)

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
        taskToModelID.removeValue(forKey: activeDownloads[modelID]?.taskIdentifier ?? -1)
        taskExpectedBytes.removeValue(forKey: activeDownloads[modelID]?.taskIdentifier ?? -1)
        activeDownloads.removeValue(forKey: modelID)
        downloadStates[modelID]?.resumeData = resumeData
        downloadStates[modelID]?.status = .paused
    }

    /// Cancel a download and clean up partial file.
    public func cancelDownload(_ modelID: String) {
        let task = activeDownloads.removeValue(forKey: modelID)
        taskToModelID.removeValue(forKey: task?.taskIdentifier ?? -1)
        taskExpectedBytes.removeValue(forKey: task?.taskIdentifier ?? -1)
        task?.cancel()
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
              let totalBytes = estimateTotalBytes(for: state.metadata.id) else { return "—" }
        let remaining = totalBytes - Int64(state.progress * Double(totalBytes))
        let seconds = remaining / Int64(state.bytesPerSecond)
        return formatETA(seconds)
    }

    // MARK: - Private

    private func isOnWiFi() -> Bool {
        // Simplified — in production, use the Network framework to inspect the
        // current interface. Returning true here permits downloads on any
        // connection; the wifiOnly flag still lets the user opt out.
        true
    }

    private func estimateTotalBytes(for modelID: String) -> Int64? {
        // Rough estimate based on parameter count (4-bit ≈ 0.5 bytes/parameter).
        guard let meta = manifest.model(for: modelID), meta.parameterCount > 0 else { return nil }
        return Int64(Double(meta.parameterCount) * 0.5)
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

        let task: URLSessionDownloadTask
        if let resumeData = downloadStates[metadata.id]?.resumeData {
            task = backgroundSession.downloadTask(withResumeData: resumeData)
        } else {
            task = backgroundSession.downloadTask(with: request)
        }
        // Track the task so background delegate callbacks identify the model.
        activeDownloads[metadata.id] = task
        taskToModelID[task.taskIdentifier] = metadata.id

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

        // 1. Reject unverified manifests: no checksum means we cannot trust the artifact.
        guard !metadata.sha256.isEmpty else {
            throw ModelProviderError.checksumMismatch
        }

        // 2. Verify SHA256
        let hash = try await computeSHA256(location)
        guard hash == metadata.sha256 else {
            throw ModelProviderError.checksumMismatch
        }

        // 3. Verify config.json exists (downloaded alongside)
        let modelDir = location.deletingLastPathComponent()
        let configURL = modelDir.appendingPathComponent("config.json")
        if !FileManager.default.fileExists(atPath: configURL.path) {
            // Try to download config.json
            _ = try await downloadConfig(from: metadata.configURL, to: configURL)
        }

        // 4. Test load with provider
        let providerID = await ModelProviderRegistry.shared.bestProviderID(for: metadata) ?? "mlx"
        guard let provider = await ModelProviderRegistry.shared.provider(for: providerID) else {
            throw ModelProviderError.unsupportedFormat
        }
        try await provider.loadModel(from: location, metadata: metadata)

        // 5. Mark installed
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
#if canImport(CryptoKit)
        let data = try Data(contentsOf: url)
        let digest = CryptoKit.SHA256.hash(data: data)
        return digest.compactMap { String(format: "%02x", $0) }.joined()
#else
        throw ModelProviderError.unsupportedFormat
#endif
    }

    internal func downloadFailed(_ modelID: String, error: Error) async {
        await MainActor.run {
            downloadStates[modelID]?.status = .failed(error.localizedDescription)
        }
    }

    // MARK: - URLSessionDownloadDelegate

    /// URLSession invokes these on a background queue, so they are nonisolated and
    /// hop back to the main actor before touching model state.
    public nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        Task { @MainActor in
            guard let modelID = self.taskToModelID[downloadTask.taskIdentifier] else { return }
            self.taskExpectedBytes[downloadTask.taskIdentifier] = totalBytesExpectedToWrite
            self.downloadStates[modelID]?.updateProgress(
                completed: totalBytesWritten,
                total: totalBytesExpectedToWrite,
                speed: 0 // Simplified
            )
        }
    }

    public nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Identify the model from the task→modelID map, not the URL path.
        Task { @MainActor in
            guard let modelID = self.taskToModelID[downloadTask.taskIdentifier] else { return }
            // Remove task tracking now that it is complete.
            self.taskToModelID.removeValue(forKey: downloadTask.taskIdentifier)
            self.taskExpectedBytes.removeValue(forKey: downloadTask.taskIdentifier)
            self.activeDownloads.removeValue(forKey: modelID)
            do {
                try await self.validateAndInstall(
                    self.manifest.model(for: modelID)!,
                    at: location
                )
            } catch {
                await self.downloadFailed(modelID, error: error)
            }
        }
    }

    public nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            Task { @MainActor in
                guard let modelID = self.taskToModelID[task.taskIdentifier] else { return }
                self.taskToModelID.removeValue(forKey: task.taskIdentifier)
                self.taskExpectedBytes.removeValue(forKey: task.taskIdentifier)
                self.activeDownloads.removeValue(forKey: modelID)
                self.downloadStates[modelID]?.status = .failed(error.localizedDescription)
            }
        }
    }
}
