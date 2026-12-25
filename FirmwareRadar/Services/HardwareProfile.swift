import Foundation
import UIKit

/// 本机硬件快照。全部数据来自公开的系统接口，不包含 UDID 等不可获取的标识。
struct HardwareProfile: Equatable, Sendable {
    let modelIdentifier: String
    let marketingName: String?
    let chipName: String?
    let systemVersion: String
    let buildNumber: String
    let physicalMemory: Int64
    let storageTotal: Int64
    let storageAvailable: Int64
    let lowPowerMode: Bool
    let thermalRawValue: Int
    let batteryLevel: Float?
    let batteryCharging: Bool

    var displayName: String { marketingName ?? modelIdentifier }
    var category: DeviceCategory { DeviceCategory(identifier: modelIdentifier) }

    var formattedMemory: String {
        ByteCountFormatter.string(fromByteCount: physicalMemory, countStyle: .memory)
    }

    var formattedStorageTotal: String {
        ByteCountFormatter.string(fromByteCount: storageTotal, countStyle: .decimal)
    }

    var formattedStorageAvailable: String {
        ByteCountFormatter.string(fromByteCount: storageAvailable, countStyle: .decimal)
    }

    /// 已用比例，0…1；容量未知时返回 nil。
    var storageUsedFraction: Double? {
        guard storageTotal > 0 else { return nil }
        let used = max(0, storageTotal - storageAvailable)
        return min(1, Double(used) / Double(storageTotal))
    }

    var thermalTitle: String {
        switch ProcessInfo.ThermalState(rawValue: thermalRawValue) ?? .nominal {
        case .nominal: "温度正常"
        case .fair: "温度偏高"
        case .serious: "温度较高"
        case .critical: "温度过高"
        @unknown default: "温度未知"
        }
    }

    var isThermalConstrained: Bool { thermalRawValue >= ProcessInfo.ThermalState.serious.rawValue }

    var batteryTitle: String? {
        guard let batteryLevel, batteryLevel >= 0 else { return nil }
        let percent = Int((batteryLevel * 100).rounded())
        return batteryCharging ? "\(percent)% 充电中" : "\(percent)%"
    }

    var isLowBattery: Bool {
        guard let batteryLevel, batteryLevel >= 0, !batteryCharging else { return false }
        return batteryLevel < 0.2
    }
}

enum HardwareReader {
    @MainActor
    static func read() -> HardwareProfile {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        let identifier = modelIdentifier()
        return HardwareProfile(
            modelIdentifier: identifier,
            marketingName: HardwareCatalog.marketingName(for: identifier),
            chipName: HardwareCatalog.chipName(for: identifier),
            systemVersion: device.systemVersion,
            buildNumber: sysctlString("kern.osversion") ?? "未知",
            physicalMemory: Int64(ProcessInfo.processInfo.physicalMemory),
            storageTotal: storageTotal(),
            storageAvailable: storageAvailable(),
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermalRawValue: ProcessInfo.processInfo.thermalState.rawValue,
            batteryLevel: level >= 0 ? level : nil,
            batteryCharging: device.batteryState == .charging || device.batteryState == .full
        )
    }

    private static func modelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func storageTotal() -> Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey])
        return Int64(values?.volumeTotalCapacity ?? 0)
    }

    private static func storageAvailable() -> Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }
}

/// 机型标识到市场名称与芯片的映射。未收录的机型返回 nil，界面回退显示原始标识。
enum HardwareCatalog {
    static func marketingName(for identifier: String) -> String? {
        names[identifier]
    }

    static func chipName(for identifier: String) -> String? {
        chips[identifier]
    }

    static func isKnown(_ identifier: String) -> Bool {
        names[identifier] != nil
    }

    private static let names: [String: String] = [
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE (第 2 代)",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13", "iPhone14,6": "iPhone SE (第 3 代)",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
        "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
        "iPad12,1": "iPad (第 9 代)", "iPad12,2": "iPad (第 9 代)",
        "iPad13,1": "iPad Air (第 4 代)", "iPad13,2": "iPad Air (第 4 代)",
        "iPad13,4": "iPad Pro 11 英寸 (第 3 代)", "iPad13,5": "iPad Pro 11 英寸 (第 3 代)",
        "iPad13,6": "iPad Pro 11 英寸 (第 3 代)", "iPad13,7": "iPad Pro 11 英寸 (第 3 代)",
        "iPad13,8": "iPad Pro 12.9 英寸 (第 5 代)", "iPad13,9": "iPad Pro 12.9 英寸 (第 5 代)",
        "iPad13,10": "iPad Pro 12.9 英寸 (第 5 代)", "iPad13,11": "iPad Pro 12.9 英寸 (第 5 代)",
        "iPad13,18": "iPad (第 10 代)", "iPad13,19": "iPad (第 10 代)",
        "iPad14,1": "iPad mini (第 6 代)", "iPad14,2": "iPad mini (第 6 代)",
        "iPad14,3": "iPad Pro 11 英寸 (第 4 代)", "iPad14,4": "iPad Pro 11 英寸 (第 4 代)",
        "iPad14,5": "iPad Pro 12.9 英寸 (第 6 代)", "iPad14,6": "iPad Pro 12.9 英寸 (第 6 代)",
        "iPad14,8": "iPad Air 11 英寸 (M2)", "iPad14,9": "iPad Air 11 英寸 (M2)",
        "iPad14,10": "iPad Air 13 英寸 (M2)", "iPad14,11": "iPad Air 13 英寸 (M2)",
        "iPad15,3": "iPad Air 11 英寸 (M3)", "iPad15,4": "iPad Air 11 英寸 (M3)",
        "iPad15,5": "iPad Air 13 英寸 (M3)", "iPad15,6": "iPad Air 13 英寸 (M3)",
        "iPad16,1": "iPad mini (A17 Pro)", "iPad16,2": "iPad mini (A17 Pro)",
        "iPad16,3": "iPad Pro 11 英寸 (M4)", "iPad16,4": "iPad Pro 11 英寸 (M4)",
        "iPad16,5": "iPad Pro 13 英寸 (M4)", "iPad16,6": "iPad Pro 13 英寸 (M4)"
    ]

    private static let chips: [String: String] = {
        var result: [String: String] = [:]
        func fill(_ chip: String, _ identifiers: [String]) {
            for identifier in identifiers { result[identifier] = chip }
        }
        fill("A13 仿生", ["iPhone12,1", "iPhone12,3", "iPhone12,5", "iPhone12,8", "iPad12,1", "iPad12,2"])
        fill("A14 仿生", ["iPhone13,1", "iPhone13,2", "iPhone13,3", "iPhone13,4", "iPad13,1", "iPad13,2", "iPad13,18", "iPad13,19"])
        fill("A15 仿生", ["iPhone14,2", "iPhone14,3", "iPhone14,4", "iPhone14,5", "iPhone14,6", "iPhone14,7", "iPhone14,8", "iPad14,1", "iPad14,2"])
        fill("A16 仿生", ["iPhone15,2", "iPhone15,3", "iPhone15,4", "iPhone15,5"])
        fill("A17 Pro", ["iPhone16,1", "iPhone16,2", "iPad16,1", "iPad16,2"])
        fill("A18", ["iPhone17,3", "iPhone17,4", "iPhone17,5"])
        fill("A18 Pro", ["iPhone17,1", "iPhone17,2"])
        fill("A19", ["iPhone18,3"])
        fill("A19 Pro", ["iPhone18,1", "iPhone18,2", "iPhone18,4"])
        fill("M1", ["iPad13,4", "iPad13,5", "iPad13,6", "iPad13,7", "iPad13,8", "iPad13,9", "iPad13,10", "iPad13,11"])
        fill("M2", ["iPad14,3", "iPad14,4", "iPad14,5", "iPad14,6", "iPad14,8", "iPad14,9", "iPad14,10", "iPad14,11"])
        fill("M3", ["iPad15,3", "iPad15,4", "iPad15,5", "iPad15,6"])
        fill("M4", ["iPad16,3", "iPad16,4", "iPad16,5", "iPad16,6"])
        return result
    }()
}
