import SwiftUI
import UniformTypeIdentifiers

struct LibraryExport: Codable {
    let exportedAt: Date
    let watchedDevices: [WatchedDevice]
    let signingEvents: [SigningEvent]
}

enum ExportCenter {
    static func comparisonCSV(_ items: [ComparedFirmware]) throws -> URL {
        var rows = ["设备,设备标识,类型,系统版本,Build,签名状态,发布日期,文件大小（字节）,SHA-256,下载地址"]
        for item in items {
            let firmware = item.firmware
            let values = [
                item.deviceName,
                item.deviceID,
                item.kind.title,
                firmware.displayVersion,
                firmware.buildid,
                firmware.signed ? "开放签名" : "停止签名",
                firmware.releasedate?.ISO8601Format() ?? "",
                firmware.filesize.map(String.init) ?? "",
                firmware.sha256sum ?? "",
                firmware.url.absoluteString
            ]
            rows.append(values.map(csvEscape).joined(separator: ","))
        }
        let content = "\u{FEFF}" + rows.joined(separator: "\r\n")
        return try write(content.utf8, name: "固件对比-\(timestamp()).csv")
    }

    static func libraryJSON(watched: [WatchedDevice], events: [SigningEvent]) throws -> URL {
        let payload = LibraryExport(exportedAt: .now, watchedDevices: watched, signingEvents: events)
        let encoder = CodingSupport.encoder
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        let name = "固件雷达数据-\(timestamp()).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func csvEscape(_ value: String) -> String {
        let sanitized = if let first = value.first, "=+-@".contains(first) { "'" + value } else { value }
        let escaped = sanitized.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    private static func write<C: Collection>(_ content: C, name: String) throws -> URL where C.Element == UInt8 {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try Data(content).write(to: url, options: .atomic)
        return url
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: .now)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

extension Date {
    var firmwareDate: String {
        formatted(date: .abbreviated, time: .omitted)
    }

    var preciseDate: String {
        formatted(date: .abbreviated, time: .shortened)
    }
}

extension View {
    @ViewBuilder
    func firmwareSheet(item: Binding<IdentifiableURL?>) -> some View {
        sheet(item: item) { value in
            ShareSheet(items: [value.url])
                .ignoresSafeArea()
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case indigo
    case cyan
    case mint
    case orange
    case pink

    var id: String { rawValue }
    var title: String {
        switch self {
        case .indigo: "靛蓝"
        case .cyan: "青蓝"
        case .mint: "薄荷"
        case .orange: "橙色"
        case .pink: "粉色"
        }
    }

    var color: Color {
        switch self {
        case .indigo: Color(red: 0.38, green: 0.36, blue: 0.94)
        case .cyan: Color(red: 0.04, green: 0.65, blue: 0.82)
        case .mint: Color(red: 0.08, green: 0.65, blue: 0.48)
        case .orange: Color(red: 0.94, green: 0.45, blue: 0.18)
        case .pink: Color(red: 0.88, green: 0.27, blue: 0.53)
        }
    }
}
