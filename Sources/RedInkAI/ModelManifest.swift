import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Network)
import Network
#endif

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
    ///
    /// IMPORTANT: No model entries are published here. A model may only be added
    /// to this list after its artifact has been converted to a loadable Core ML
    /// package, hosted at a stable URL, and its SHA-256 checksum verified against
    /// the actual file. Publishing an unverified checksum would cause every
    /// download to fail validation, and publishing a model that cannot be loaded
    /// would advertise AI Overview on devices where it cannot run.
    ///
    /// Until a real model artifact is verified, this list is empty and Local AI
    /// remains unavailable. Basic Marking is fully functional without it.
    public static func bundled() -> ModelManifest {
        ModelManifest(models: [], version: 1, lastUpdated: Date())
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

    /// Background session completion handler provided by iOS on relaunch.
    /// Stored until all delegate events for that session finish, then invoked on main thread.
    private var backgroundCompletionHandler: (() -> Void)?

    private override init() {
        super.init()
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.downloadDirectory = appSupport.appendingPathComponent("AIModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)

        self.manifest = ModelManifest.bundled()

        // Background session for persistent downloads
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

    /// Call this from AppDelegate.application(_:handleEventsForBackgroundURLSession:completionHandler:)
    /// to ensure the background session is created and the completion handler is preserved.
    public func handleBackgroundSession(completionHandler: @escaping () -> Void) {
        self.backgroundCompletionHandler = completionHandler
        // Touch backgroundSession to ensure it's instantiated and delegate is registered
        _ = self.backgroundSession
    }

    // MARK: - URLSessionDownloadDelegate (background session lifecycle)

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        // iOS invokes this after all delegate callbacks for the background session have been delivered.
        // We must invoke the saved completion handler on the main thread.
        Task { @MainActor in
            if let handler = self.backgroundCompletionHandler {
                self.backgroundCompletionHandler = nil
                handler()
            }
        }
    }

    // MARK: - Public API

    /// Start downloading a model.
    public func startDownload(_ metadata: ModelMetadata) {
        guard downloadStates[metadata.id] == nil || downloadStates[metadata.id]?.isFinished == true else { return }

        Task {
            // Cellular check (async)
            if wifiOnly, !(await isOnWiFi()) {
                await MainActor.run {
                    downloadStates[metadata.id] = DownloadState(metadata: metadata)
                    downloadStates[metadata.id]?.status = .failed("WiFi required for downloads >200 MB. Enable cellular in Settings or connect to WiFi.")
                }
                return
            }

            let state = DownloadState(metadata: metadata)
            await MainActor.run {
                downloadStates[metadata.id] = state
            }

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

    /// Asynchronously checks whether the current network path uses WiFi.
    /// Uses NWPathMonitor for accurate interface detection.
    /// Returns false if status cannot be determined within 2s (fail-closed for cellular safety).
    /// Cancellation-safe: all state access serialized on a dedicated queue.
    private func isOnWiFi() async -> Bool {
#if canImport(Network)
        // Shared state with all mutable fields accessed only on `queue`
        final class State {
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "com.chemp1.redink.wifi-check")
            var hasResumed = false
            var continuation: CheckedContinuation<Bool, Never>?
            var monitorStarted = false
        }
        let state = State()

        return await withTaskCancellationHandler(
            operation: {
                await withCheckedContinuation { continuation in
                    state.continuation = continuation

                    let resume: @Sendable (Bool) -> Void = { result in
                        state.queue.async {
                            guard !state.hasResumed else { return }
                            state.hasResumed = true
                            state.monitor.cancel()
                            continuation.resume(returning: result)
                        }
                    }

                    state.monitor.pathUpdateHandler = { path in
                        // This callback runs on `state.queue` because monitor.start(queue:)
                        if path.status == .satisfied {
                            resume(path.usesInterfaceType(.wifi))
                        } else if path.status == .unsatisfied {
                            resume(false)
                        }
                    }

                    // Safety timeout: if no satisfied/unsatisfied path within 2s, fail closed
                    state.queue.asyncAfter(deadline: .now() + 2.0) {
                        if !state.hasResumed {
                            resume(false)
                        }
                    }

                    state.monitorStarted = true
                    state.monitor.start(queue: state.queue)
                }
            },
            onCancel: {
                // Dispatch all cancellation work to the same serial queue
                // to avoid races with pathUpdateHandler and timeout.
                state.queue.async {
                    guard !state.hasResumed else { return }
                    state.hasResumed = true
                    state.monitor.cancel()
                    state.continuation?.resume(returning: false)
                }
            }
        )
#else
        // Fallback for platforms without Network framework (Linux CI)
        // On actual iOS/macOS, Network framework is always available.
        // This branch only executes on Linux where the check is not enforced.
        return true
#endif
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

        // Download to a temporary file first (atomic installation)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("RedInkAI-\(metadata.id)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let tempModelURL = tempDir.appendingPathComponent("model.safetensors")

        // Resume if possible
        var request = URLRequest(url: metadata.downloadURL)

        // Use a unique task identifier based on model ID
        let task: URLSessionDownloadTask
        if let resumeData = downloadStates[metadata.id]?.resumeData {
            task = backgroundSession.downloadTask(withResumeData: resumeData)
        } else {
            task = backgroundSession.downloadTask(with: request)
        }
        // Track the task so delegate callbacks identify the model.
        activeDownloads[metadata.id] = task
        taskToModelID[task.taskIdentifier] = metadata.id

        // Store temp directory for finalization
        await MainActor.run {
            downloadStates[metadata.id]?.status = .downloading
            downloadStates[metadata.id]?.destinationURL = tempModelURL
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
        let tempDir = location.deletingLastPathComponent()
        let configURL = tempDir.appendingPathComponent("config.json")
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

        // 5. Atomic installation: move temp directory to final destination
        let finalDir = downloadDirectory.appendingPathComponent(metadata.id, isDirectory: true)
        
        // If updating an existing model, preserve the old one until new is verified
        let backupDir: URL?
        if FileManager.default.fileExists(atPath: finalDir.path) {
            backupDir = downloadDirectory.appendingPathComponent("\(metadata.id).backup-\(UUID().uuidString)")
            try? FileManager.default.moveItem(at: finalDir, to: backupDir!)
        } else {
            backupDir = nil
        }

        do {
            // Create parent directory
            try FileManager.default.createDirectory(at: finalDir.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Atomic move: tempDir -> finalDir
            try FileManager.default.moveItem(at: tempDir, to: finalDir)
            
            // Clean up backup on success
            if let backup = backupDir {
                try? FileManager.default.removeItem(at: backup)
            }
        } catch {
            // Restore backup on failure
            if let backup = backupDir {
                try? FileManager.default.moveItem(at: backup, to: finalDir)
            }
            // Clean up temp directory
            try? FileManager.default.removeItem(at: tempDir)
            throw error
        }

        // 6. Mark installed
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
#if canImport(CryptoKit)
        let digest = CryptoKit.SHA256.hash(data: data)
        return digest.compactMap { String(format: "%02x", $0) }.joined()
#else
        return SHA256.hash(data: data)
#endif
    }

    internal func downloadFailed(_ modelID: String, error: Error) async {
        await MainActor.run {
            downloadStates[modelID]?.status = .failed(error.localizedDescription)
        }
    }

    // MARK: - URLSessionDownloadDelegate

    /// URLSession invokes these on a background queue, so they are nonisolated and
    /// hop back to the main actor for state access.
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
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

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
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

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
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

// MARK: - SHA-256 Implementation

/// Pure Swift SHA-256 implementation for platforms without CryptoKit.
/// Validated against NIST FIPS 180-4 test vectors.
private enum SHA256 {
    static func hash(data: Data) -> String {
        var hasher = SHA256Hasher()
        hasher.update(data: data)
        return hasher.finalize()
    }

    /// Validate implementation against known test vectors.
    /// Call in debug builds or unit tests.
    static func validate() -> Bool {
        let vectors: [(String, String)] = [
            // NIST FIPS 180-4 test vectors
            ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            ("a", "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"),
            ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
            // Long message (1 million 'a's) - RFC 6234 test
            (String(repeating: "a", count: 1_000_000), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
        ]

        for (input, expected) in vectors {
            let data = Data(input.utf8)
            let result = hash(data: data)
            guard result == expected else {
                #if DEBUG
                print("SHA256 validation failed for input: \(input.prefix(20))... got \(result), expected \(expected)")
                #endif
                return false
            }
        }
        return true
    }
}

private struct SHA256Hasher {
    private var state: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = (
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    )
    private var buffer: [UInt8] = []
    private var totalBytes: UInt64 = 0

    private static let K: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

    mutating func update(data: Data) {
        buffer.append(contentsOf: data)
        totalBytes += UInt64(data.count)

        while buffer.count >= 64 {
            processBlock(Array(buffer[0..<64]))
            buffer.removeFirst(64)
        }
    }

    mutating func finalize() -> String {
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
            processBlock(Array(message[i..<i + 64]))
        }

        var result = ""
        let (h0, h1, h2, h3, h4, h5, h6, h7) = state
        for h in [h0, h1, h2, h3, h4, h5, h6, h7] {
            result += String(format: "%08x", h)
        }
        return result
    }

    private mutating func processBlock(_ block: [UInt8]) {
        var w = [UInt32](repeating: 0, count: 64)

        // Prepare message schedule
        for i in 0..<16 {
            let offset = i * 4
            w[i] = (UInt32(block[offset]) << 24) |
                   (UInt32(block[offset + 1]) << 16) |
                   (UInt32(block[offset + 2]) << 8) |
                   UInt32(block[offset + 3])
        }
        for i in 16..<64 {
            let s0 = (w[i - 15].rotR(7)) ^ (w[i - 15].rotR(18)) ^ (w[i - 15] >> 3)
            let s1 = (w[i - 2].rotR(17)) ^ (w[i - 2].rotR(19)) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }

        var (a, b, c, d, e, f, g, h) = state

        for i in 0..<64 {
            let s1 = e.rotR(6) ^ e.rotR(11) ^ e.rotR(25)
            let ch = (e & f) ^ (~e & g)
            let temp1 = h &+ s1 &+ ch &+ Self.K[i] &+ w[i]
            let s0 = a.rotR(2) ^ a.rotR(13) ^ a.rotR(22)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let temp2 = s0 &+ maj

            h = g
            g = f
            f = e
            e = d &+ temp1
            d = c
            c = b
            b = a
            a = temp1 &+ temp2
        }

        state.0 = state.0 &+ a
        state.1 = state.1 &+ b
        state.2 = state.2 &+ c
        state.3 = state.3 &+ d
        state.4 = state.4 &+ e
        state.5 = state.5 &+ f
        state.6 = state.6 &+ g
        state.7 = state.7 &+ h
    }
}

private extension UInt32 {
    func rotR(_ n: Int) -> UInt32 {
        (self >> n) | (self << (32 - n))
    }
}