import CryptoKit
import SwiftUI

struct DownloadItem: Codable, Identifiable, Hashable {
    enum State: String, Codable {
        case downloading
        case paused
        case completed
        case failed
    }

    let id: String
    let deviceName: String
    let version: String
    let build: String
    let kind: FirmwareKind
    let url: URL
    let fileName: String
    let expectedSHA256: String?
    var expectedBytes: Int64
    var downloadedBytes: Int64
    var state: State
    var resumeData: Data?
    var localPath: String?
    var errorMessage: String?

    var progress: Double {
        guard expectedBytes > 0 else { return 0 }
        return min(1, Double(downloadedBytes) / Double(expectedBytes))
    }

    var localURL: URL? {
        guard let localPath else { return nil }
        return DownloadManager.downloadsDirectory.appendingPathComponent(localPath)
    }
}

struct VerificationResult: Hashable {
    let matches: Bool
    let actualSHA256: String
}

final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()
    static let sessionIdentifier = "com.firmwareRadar.downloads"

    /// 设置页「仅 Wi-Fi 下载」写入的偏好。
    static var wifiOnly: Bool {
        UserDefaults.standard.bool(forKey: "network.wifiOnly")
    }

    @Published private(set) var items: [DownloadItem] = []
    @Published private(set) var verifying: Set<String> = []
    @Published private(set) var verificationResults: [String: VerificationResult] = [:]
    @Published var errorMessage: String?

    private var session: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var backgroundCompletion: (() -> Void)?
    private let defaults = UserDefaults.standard
    private let itemsKey = "downloads.items"

    /// 进度回调可能每秒触发几十次，节流后再刷新界面，避免列表整体重绘。
    private var lastProgressTick: [String: Date] = [:]
    /// 最近 5 秒的字节采样，用于估算实时速度与剩余时间。
    private var speedSamples: [String: [(date: Date, bytes: Int64)]] = [:]

    /// 该任务当前的下载速度（字节/秒），数据不足时返回 nil。
    func speed(for id: String) -> Double? {
        guard let samples = speedSamples[id], let first = samples.first, let last = samples.last, samples.count >= 2 else {
            return nil
        }
        let elapsed = last.date.timeIntervalSince(first.date)
        guard elapsed >= 0.8 else { return nil }
        let bytes = last.bytes - first.bytes
        guard bytes > 0 else { return nil }
        return Double(bytes) / elapsed
    }

    private func recordSpeedSample(id: String, bytes: Int64, now: Date) {
        var samples = speedSamples[id] ?? []
        samples.append((now, bytes))
        let cutoff = now.addingTimeInterval(-5)
        samples.removeAll { $0.date < cutoff }
        if samples.count > 16 { samples.removeFirst(samples.count - 16) }
        speedSamples[id] = samples
    }

    static var downloadsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FirmwareRadar", isDirectory: true)
    }

    private override init() {
        super.init()
        if let data = defaults.data(forKey: itemsKey),
           let stored = try? CodingSupport.decoder.decode([DownloadItem].self, from: data) {
            items = stored
        }

        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.waitsForConnectivity = true
        configuration.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        reconnectTasks()
    }

    func captureBackgroundCompletion(identifier: String, completion: @escaping () -> Void) {
        guard identifier == Self.sessionIdentifier else {
            completion()
            return
        }
        DispatchQueue.main.async { self.backgroundCompletion = completion }
    }

    func start(deviceName: String, kind: FirmwareKind, firmware: Firmware) {
        let id = "\(kind.rawValue)|\(firmware.id)"
        if let existing = items.first(where: { $0.id == id }) {
            if existing.state == .paused || existing.state == .failed {
                resume(existing)
            } else if existing.state == .completed {
                errorMessage = "该固件已下载，可在下载中心分享或校验。"
            }
            return
        }

        guard hasEnoughSpace(for: firmware.filesize ?? 0) else { return }
        let pathExtension = firmware.url.pathExtension.isEmpty ? kind.rawValue : firmware.url.pathExtension
        let baseName = "\(firmware.identifier)-\(firmware.displayVersion)-\(firmware.buildid)-\(kind.rawValue)"
            .replacingOccurrences(of: "/", with: "-")
        let item = DownloadItem(
            id: id,
            deviceName: deviceName,
            version: firmware.displayVersion,
            build: firmware.buildid,
            kind: kind,
            url: firmware.url,
            fileName: "\(baseName).\(pathExtension)",
            expectedSHA256: firmware.sha256sum,
            expectedBytes: firmware.filesize ?? 0,
            downloadedBytes: 0,
            state: .downloading,
            resumeData: nil,
            localPath: nil,
            errorMessage: nil
        )
        items.insert(item, at: 0)
        beginTask(for: item, resumeData: nil)
        persist()
    }

    func pause(_ item: DownloadItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].state = .paused
        items[index].errorMessage = nil
        guard let task = tasks[item.id] else {
            persist()
            return
        }
        task.cancel(byProducingResumeData: { data in
            DispatchQueue.main.async {
                if let current = self.items.firstIndex(where: { $0.id == item.id }) {
                    self.items[current].resumeData = data
                    self.persist()
                }
                self.tasks.removeValue(forKey: item.id)
            }
        })
        persist()
    }

    func resume(_ item: DownloadItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        guard hasEnoughSpace(for: max(0, items[index].expectedBytes - items[index].downloadedBytes)) else { return }
        items[index].state = .downloading
        items[index].errorMessage = nil
        let resumeData = items[index].resumeData
        items[index].resumeData = nil
        if resumeData == nil { items[index].downloadedBytes = 0 }
        beginTask(for: items[index], resumeData: resumeData)
        persist()
    }

    func remove(_ item: DownloadItem) {
        tasks[item.id]?.cancel()
        tasks.removeValue(forKey: item.id)
        if let url = item.localURL {
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { $0.id == item.id }
        verificationResults.removeValue(forKey: item.id)
        lastProgressTick.removeValue(forKey: item.id)
        speedSamples.removeValue(forKey: item.id)
        persist()
    }

    func clearCompleted() {
        for item in items where item.state == .completed {
            if let url = item.localURL { try? FileManager.default.removeItem(at: url) }
        }
        items.removeAll { $0.state == .completed }
        persist()
    }

    func verify(_ item: DownloadItem) {
        guard let expected = item.expectedSHA256, let url = item.localURL, !verifying.contains(item.id) else { return }
        verifying.insert(item.id)
        verificationResults.removeValue(forKey: item.id)
        Task.detached(priority: .utility) {
            do {
                let actual = try Self.sha256(of: url)
                DispatchQueue.main.async {
                    self.verifying.remove(item.id)
                    self.verificationResults[item.id] = VerificationResult(matches: actual.caseInsensitiveCompare(expected) == .orderedSame, actualSHA256: actual)
                }
            } catch {
                DispatchQueue.main.async {
                    self.verifying.remove(item.id)
                    self.errorMessage = "校验失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func beginTask(for item: DownloadItem, resumeData: Data?) {
        tasks[item.id]?.cancel()
        let task: URLSessionDownloadTask
        if let resumeData {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            var request = URLRequest(url: item.url)
            request.timeoutInterval = 60
            request.allowsCellularAccess = !Self.wifiOnly
            task = session.downloadTask(with: request)
        }
        task.taskDescription = item.id
        tasks[item.id] = task
        task.resume()
    }

    private func reconnectTasks() {
        session.getAllTasks { sessionTasks in
            DispatchQueue.main.async {
                let downloadTasks = sessionTasks.compactMap { $0 as? URLSessionDownloadTask }
                for task in downloadTasks {
                    guard let id = task.taskDescription else { continue }
                    self.tasks[id] = task
                }
                for index in self.items.indices where self.items[index].state == .downloading {
                    if self.tasks[self.items[index].id] == nil {
                        self.items[index].state = .paused
                    }
                }
                self.persist()
            }
        }
    }

    private func hasEnoughSpace(for requiredBytes: Int64) -> Bool {
        guard requiredBytes > 0 else { return true }
        do {
            let values = try FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            let available = values.volumeAvailableCapacityForImportantUsage ?? 0
            let reserve: Int64 = 500 * 1_024 * 1_024
            guard available >= requiredBytes + reserve else {
                errorMessage = "可用空间不足。除固件本身外，还需保留约 500 MB 空间。"
                return false
            }
            return true
        } catch {
            return true
        }
    }

    private func complete(_ id: String, temporaryURL: URL) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        do {
            try FileManager.default.createDirectory(at: Self.downloadsDirectory, withIntermediateDirectories: true)
            let destination = Self.downloadsDirectory.appendingPathComponent(items[index].fileName)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableDestination = destination
            try? mutableDestination.setResourceValues(values)
            items[index].downloadedBytes = max(items[index].expectedBytes, items[index].downloadedBytes)
            items[index].expectedBytes = max(items[index].expectedBytes, items[index].downloadedBytes)
            items[index].localPath = items[index].fileName
            items[index].state = .completed
            items[index].resumeData = nil
            tasks.removeValue(forKey: id)
            lastProgressTick.removeValue(forKey: id)
            speedSamples.removeValue(forKey: id)
            persist()
        } catch {
            items[index].state = .failed
            items[index].errorMessage = error.localizedDescription
            persist()
        }
    }

    private func persist() {
        guard let data = try? CodingSupport.encoder.encode(items) else { return }
        defaults.set(data, forKey: itemsKey)
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let data = try autoreleasepool { try handle.read(upToCount: 4 * 1_024 * 1_024) }
            guard let data, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription else { return }
        DispatchQueue.main.async {
            guard let index = self.items.firstIndex(where: { $0.id == id }) else { return }
            let now = Date()
            let isFinalChunk = totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
            if !isFinalChunk, let last = self.lastProgressTick[id], now.timeIntervalSince(last) < 0.25 {
                return
            }
            self.lastProgressTick[id] = now
            self.recordSpeedSample(id: id, bytes: totalBytesWritten, now: now)
            self.items[index].downloadedBytes = totalBytesWritten
            self.items[index].errorMessage = nil
            if totalBytesExpectedToWrite > 0 {
                self.items[index].expectedBytes = totalBytesExpectedToWrite
            }
        }
    }

    func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        guard let id = task.taskDescription else { return }
        DispatchQueue.main.async {
            guard let index = self.items.firstIndex(where: { $0.id == id }) else { return }
            self.items[index].errorMessage = Self.wifiOnly
                ? "已开启仅 Wi-Fi 下载，正在等待无线局域网。"
                : "正在等待网络连接，恢复后会自动继续。"
            self.persist()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        DispatchQueue.main.sync {
            self.complete(id, temporaryURL: location)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription else { return }
        DispatchQueue.main.async {
            guard let index = self.items.firstIndex(where: { $0.id == id }) else { return }
            if self.items[index].state == .paused { return }
            if let error {
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
                self.items[index].state = .failed
                self.items[index].errorMessage = error.localizedDescription
                self.tasks.removeValue(forKey: id)
                self.persist()
            }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
