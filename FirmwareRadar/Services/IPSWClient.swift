import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 统一的网络重试策略，独立出来便于测试。
enum RetryPolicy {
    static let maxAttempts = 3

    /// 指数退避：0.5s、1s，最多 4s。
    static func delay(forAttempt attempt: Int) -> TimeInterval {
        let exponent = max(0, attempt - 1)
        return min(4, 0.5 * pow(2, Double(exponent)))
    }

    static func shouldRetry(statusCode: Int) -> Bool {
        statusCode == 429 || (500...599).contains(statusCode)
    }

    static func shouldRetry(error: Error) -> Bool {
        if error is CancellationError { return false }
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else { return false }
        switch nsError.code {
        case NSURLErrorTimedOut,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorCannotFindHost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorNotConnectedToInternet,
             NSURLErrorSecureConnectionFailed:
            return true
        default:
            return false
        }
    }

    static func sleep(attempt: Int) async throws {
        let seconds = delay(forAttempt: attempt)
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

actor IPSWClient {
    private let baseURL = URL(string: "https://api.ipsw.me/v4")!
    private let session: URLSession
    private var allowsCellular: Bool
    private var inflight: [String: Task<Data, Error>] = [:]

    init(session: URLSession? = nil, allowsCellular: Bool = true) {
        self.allowsCellular = allowsCellular
        self.session = session ?? Self.makeSession()
    }

    /// 由设置页控制是否允许走蜂窝数据。
    func setAllowsCellular(_ value: Bool) {
        allowsCellular = value
    }

    func devices(kind: FirmwareKind) async throws -> [Device] {
        let data = try await payload(path: "devices", kind: kind)
        return try decode([Device].self, from: data)
    }

    func device(_ identifier: String, kind: FirmwareKind) async throws -> Device {
        let escaped = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? identifier
        let data = try await payload(path: "device/\(escaped)", kind: kind)
        return try decode(Device.self, from: data)
    }

    /// 相同请求并发时合并为一次网络访问，避免监控多台设备时重复拉取同一接口。
    private func payload(path: String, kind: FirmwareKind) async throws -> Data {
        let key = "\(path)|\(kind.rawValue)"
        if let existing = inflight[key] {
            return try await existing.value
        }
        let request = makeRequest(path: path, kind: kind)
        let session = self.session
        let task = Task<Data, Error> {
            try await Self.load(request: request, session: session)
        }
        inflight[key] = task
        defer { inflight[key] = nil }
        return try await task.value
    }

    private func makeRequest(path: String, kind: FirmwareKind) -> URLRequest {
        var components = URLComponents(string: "\(baseURL.absoluteString)/\(path)")!
        components.queryItems = [URLQueryItem(name: "type", value: kind.rawValue)]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadRevalidatingCacheData
        request.allowsCellularAccess = allowsCellular
        request.setValue("FirmwareRadar/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try CodingSupport.decoder.decode(T.self, from: data)
        } catch {
            throw APIError(message: "固件数据格式暂时无法解析，请稍后重试。")
        }
    }

    private static func load(request: URLRequest, session: URLSession) async throws -> Data {
        var attempt = 1
        while true {
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw APIError(message: "服务器返回了无效响应。")
                }
                if 200..<300 ~= http.statusCode {
                    return data
                }
                guard RetryPolicy.shouldRetry(statusCode: http.statusCode), attempt < RetryPolicy.maxAttempts else {
                    throw APIError(message: "数据服务暂时不可用（HTTP \(http.statusCode)）。")
                }
                try await RetryPolicy.sleep(attempt: attempt)
                attempt += 1
            } catch {
                guard attempt < RetryPolicy.maxAttempts, RetryPolicy.shouldRetry(error: error) else {
                    throw error
                }
                try await RetryPolicy.sleep(attempt: attempt)
                attempt += 1
            }
        }
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 60
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.requestCachePolicy = .reloadRevalidatingCacheData
        configuration.urlCache = URLCache(
            memoryCapacity: 8 * 1_024 * 1_024,
            diskCapacity: 32 * 1_024 * 1_024,
            diskPath: "firmware-api"
        )
        return URLSession(configuration: configuration)
    }
}

struct CacheEntry<Value: Codable & Sendable>: Codable, Sendable {
    let storedAt: Date
    let value: Value
}

actor FirmwareCache {
    private let fileManager = FileManager.default
    private let root: URL

    init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("FirmwareRadar/Cache", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableRoot = root
        try? mutableRoot.setResourceValues(values)
    }

    func catalog() -> CacheEntry<[Device]>? {
        read(CacheEntry<[Device]>.self, at: root.appendingPathComponent("catalog.json"))
    }

    func saveCatalog(_ devices: [Device], date: Date = .now) {
        write(CacheEntry(storedAt: date, value: devices), at: root.appendingPathComponent("catalog.json"))
    }

    func device(_ identifier: String, kind: FirmwareKind) -> CacheEntry<Device>? {
        read(CacheEntry<Device>.self, at: url(for: identifier, kind: kind))
    }

    func saveDevice(_ device: Device, kind: FirmwareKind, date: Date = .now) {
        write(CacheEntry(storedAt: date, value: device), at: url(for: device.identifier, kind: kind))
    }

    /// 缓存目录当前占用的磁盘字节数。
    func sizeInBytes() -> Int64 {
        guard let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    /// 清空目录与固件缓存，收藏、历史与下载文件不受影响。
    func clear() {
        guard let items = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for url in items {
            try? fileManager.removeItem(at: url)
        }
    }

    private func url(for identifier: String, kind: FirmwareKind) -> URL {
        let safeName = identifier.replacingOccurrences(of: "/", with: "_")
        return root.appendingPathComponent("\(safeName)-\(kind.rawValue).json")
    }

    private func read<T: Codable & Sendable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? CodingSupport.decoder.decode(T.self, from: data)
    }

    private func write<T: Codable & Sendable>(_ value: T, at url: URL) {
        guard let data = try? CodingSupport.encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

enum CodingSupport {
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = ISO8601DateFormatter.withFractionalSeconds.date(from: value) {
                return date
            }
            if let date = ISO8601DateFormatter.standard.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO-8601 date: \(value)")
        }
        return decoder
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

private extension ISO8601DateFormatter {
    static let standard = ISO8601DateFormatter()
    static let withFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
