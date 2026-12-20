import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct IPSWClient: Sendable {
    private let baseURL = URL(string: "https://api.ipsw.me/v4")!
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func devices(kind: FirmwareKind) async throws -> [Device] {
        let request = request(path: "devices", kind: kind)
        return try await fetch([Device].self, request: request)
    }

    func device(_ identifier: String, kind: FirmwareKind) async throws -> Device {
        let escaped = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? identifier
        let request = request(path: "device/\(escaped)", kind: kind)
        return try await fetch(Device.self, request: request)
    }

    private func request(path: String, kind: FirmwareKind) -> URLRequest {
        var components = URLComponents(string: "\(baseURL.absoluteString)/\(path)")!
        components.queryItems = [URLQueryItem(name: "type", value: kind.rawValue)]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 30
        request.setValue("FirmwareRadar/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func fetch<T: Decodable>(_ type: T.Type, request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "服务器返回了无效响应。")
        }
        guard 200..<300 ~= http.statusCode else {
            throw APIError(message: "数据服务暂时不可用（HTTP \(http.statusCode)）。")
        }
        do {
            return try CodingSupport.decoder.decode(T.self, from: data)
        } catch {
            throw APIError(message: "固件数据格式暂时无法解析，请稍后重试。")
        }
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
