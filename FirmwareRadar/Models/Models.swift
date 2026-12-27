import Foundation

enum FirmwareKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case ipsw
    case ota

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
}

struct DeviceBoard: Codable, Hashable, Sendable {
    let boardconfig: String?
    let platform: String?
    let cpid: Int?
    let bdid: Int?
}

struct Device: Codable, Identifiable, Hashable, Sendable {
    let name: String
    let identifier: String
    let boards: [DeviceBoard]?
    let boardconfig: String?
    let platform: String?
    let cpid: Int?
    let bdid: Int?
    let firmwares: [Firmware]?
    var sources: [FirmwareKind]?

    var id: String { identifier }
    var availableSources: [FirmwareKind] { sources ?? [] }

    var category: DeviceCategory {
        DeviceCategory(identifier: identifier)
    }

    func supports(_ kind: FirmwareKind) -> Bool {
        availableSources.isEmpty || availableSources.contains(kind)
    }
}

struct Firmware: Codable, Identifiable, Hashable, Sendable {
    let identifier: String
    let version: String
    let buildid: String
    let sha1sum: String?
    let md5sum: String?
    let sha256sum: String?
    let filesize: Int64?
    let url: URL
    let releasedate: Date?
    let uploaddate: Date?
    let signed: Bool
    let prerequisitebuildid: String?
    let prerequisiteversion: String?
    let releasetype: String?
    let marketingversion: String?

    var id: String { "\(identifier)|\(buildid)|\(url.absoluteString)" }

    var displayVersion: String {
        if let marketingversion, !marketingversion.isEmpty {
            return marketingversion
        }
        if version.hasPrefix("9.9.") {
            return version.split(separator: ".").dropFirst(2).joined(separator: ".")
        }
        return version
    }

    var releaseLabel: String? {
        guard let releasetype, !releasetype.isEmpty else { return nil }
        return releasetype
    }

    var formattedSize: String {
        guard let filesize else { return "未知大小" }
        return ByteCountFormatter.string(fromByteCount: filesize, countStyle: .file)
    }
}

/// 固件列表的派生数据：按版本降序、签名数量与最新开放签名。
/// 只在固件数据变化时重建，避免展开卡片时反复排序。
struct FirmwareIndex {
    var sorted: [Firmware] = []
    var signedCount = 0
    var latestSigned: Firmware?

    var closedCount: Int { max(sorted.count - signedCount, 0) }

    static func build(_ items: [Firmware]?) -> FirmwareIndex {
        // 先解析一次版本号再排序，避免比较器内反复构造 VersionNumber。
        let sorted = (items ?? [])
            .map { (item: $0, version: VersionNumber($0.displayVersion)) }
            .sorted { $0.version > $1.version }
            .map { $0.item }
        var signedCount = 0
        var latestSigned: Firmware?
        for item in sorted where item.signed {
            signedCount += 1
            if latestSigned == nil { latestSigned = item }
        }
        return FirmwareIndex(sorted: sorted, signedCount: signedCount, latestSigned: latestSigned)
    }
}

enum DeviceCategory: String, CaseIterable, Identifiable, Sendable {
    case all
    case iPhone
    case iPad
    case watch
    case tv
    case homePod
    case vision
    case mac
    case airPods
    case iPod
    case other

    var id: String { rawValue }

    init(identifier: String) {
        let value = identifier.lowercased()
        if value.hasPrefix("iphone") { self = .iPhone }
        else if value.hasPrefix("ipad") { self = .iPad }
        else if value.hasPrefix("watch") { self = .watch }
        else if value.hasPrefix("appletv") { self = .tv }
        else if value.hasPrefix("audioaccessory") || value.hasPrefix("homeaccessory") { self = .homePod }
        else if value.hasPrefix("realitydevice") { self = .vision }
        else if value.hasPrefix("mac") || value.hasPrefix("virtualmac") || value.hasPrefix("imac") || value.hasPrefix("macbook") || value.hasPrefix("macmini") || value.hasPrefix("macpro") { self = .mac }
        else if value.hasPrefix("airpods") || value.hasPrefix("airpod") { self = .airPods }
        else if value.hasPrefix("ipod") { self = .iPod }
        else { self = .other }
    }

    var title: String {
        switch self {
        case .all: "全部"
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .watch: "Watch"
        case .tv: "Apple TV"
        case .homePod: "HomePod"
        case .vision: "Vision"
        case .mac: "Mac"
        case .airPods: "AirPods"
        case .iPod: "iPod"
        case .other: "其他"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.grid.2x2"
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .watch: "applewatch"
        case .tv: "appletv"
        case .homePod: "homepod.fill"
        case .vision: "visionpro"
        case .mac: "macbook"
        case .airPods: "airpodspro"
        case .iPod: "ipod"
        case .other: "cpu"
        }
    }
}

struct WatchedDevice: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var addedAt: Date
    var lastChecked: Date?
    var states: [String: Bool]

    init(device: Device, states: [String: Bool] = [:]) {
        id = device.identifier
        name = device.name
        addedAt = .now
        lastChecked = nil
        self.states = states
    }
}

struct ComparedFirmware: Codable, Identifiable, Hashable, Sendable {
    let deviceID: String
    let deviceName: String
    let kind: FirmwareKind
    let firmware: Firmware
    var id: String { "\(kind.rawValue)|\(firmware.id)" }
}

struct SigningEvent: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case opened
        case closed
        case newRelease

        var title: String {
            switch self {
            case .opened: "重新开放签名"
            case .closed: "停止签名"
            case .newRelease: "发现新签名版本"
            }
        }

        var systemImage: String {
            switch self {
            case .opened: "checkmark.seal.fill"
            case .closed: "xmark.seal.fill"
            case .newRelease: "sparkles"
            }
        }
    }

    let id: UUID
    let deviceID: String
    let deviceName: String
    let kind: FirmwareKind
    let eventKind: Kind
    let version: String
    let build: String
    let date: Date

    init(device: Device, kind: FirmwareKind, eventKind: Kind, firmware: Firmware, date: Date = .now) {
        id = UUID()
        deviceID = device.identifier
        deviceName = device.name
        self.kind = kind
        self.eventKind = eventKind
        version = firmware.displayVersion
        build = firmware.buildid
        self.date = date
    }
}

enum SigningTracker {
    static func key(for kind: FirmwareKind, firmware: Firmware) -> String {
        "\(kind.rawValue)|\(firmware.id)"
    }

    static func events(previous: [String: Bool], device: Device, kind: FirmwareKind, date: Date = .now) -> [SigningEvent] {
        let prefix = "\(kind.rawValue)|"
        guard previous.keys.contains(where: { $0.hasPrefix(prefix) }) else { return [] }

        return (device.firmwares ?? []).compactMap { firmware in
            let stateKey = key(for: kind, firmware: firmware)
            if let oldValue = previous[stateKey] {
                if oldValue == firmware.signed { return nil }
                return SigningEvent(
                    device: device,
                    kind: kind,
                    eventKind: firmware.signed ? .opened : .closed,
                    firmware: firmware,
                    date: date
                )
            }
            guard firmware.signed else { return nil }
            return SigningEvent(device: device, kind: kind, eventKind: .newRelease, firmware: firmware, date: date)
        }
    }

    static func mergedStates(previous: [String: Bool], device: Device, kind: FirmwareKind) -> [String: Bool] {
        let prefix = "\(kind.rawValue)|"
        var result = previous.filter { !$0.key.hasPrefix(prefix) }
        for firmware in device.firmwares ?? [] {
            result[key(for: kind, firmware: firmware)] = firmware.signed
        }
        return result
    }
}

struct VersionNumber: Comparable, Sendable {
    let components: [Int]

    init(_ value: String) {
        components = value.split(separator: ".").map { part in
            Int(part.prefix(while: { $0.isNumber })) ?? 0
        }
    }

    static func < (lhs: VersionNumber, rhs: VersionNumber) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}
