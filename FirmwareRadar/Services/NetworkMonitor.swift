import Foundation
import Network

enum NetworkInterface: String, Sendable {
    case wifi
    case cellular
    case wired
    case other

    var title: String {
        switch self {
        case .wifi: "无线局域网"
        case .cellular: "蜂窝网络"
        case .wired: "有线网络"
        case .other: "其他网络"
        }
    }

    var shortTitle: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .cellular: "蜂窝"
        case .wired: "有线"
        case .other: "网络"
        }
    }

    var systemImage: String {
        switch self {
        case .wifi: "wifi"
        case .cellular: "antenna.radiowaves.left.and.right"
        case .wired: "cable.connector"
        case .other: "network"
        }
    }
}

struct NetworkSnapshot: Equatable, Sendable {
    enum Status: String, Sendable {
        case waiting
        case online
        case offline
    }

    var status: Status = .waiting
    var interface: NetworkInterface?
    var isExpensive = false
    var isConstrained = false

    static let waiting = NetworkSnapshot()

    var isOnline: Bool { status == .online }

    var title: String {
        switch status {
        case .waiting: "正在检测网络"
        case .offline: "网络不可用"
        case .online: interface?.title ?? "已连接"
        }
    }

    /// 需要提示用户的附加限制，例如个人热点、低数据模式。
    var restrictionNote: String? {
        if isConstrained { return "低数据模式开启" }
        if isExpensive, interface == .cellular { return "正在使用蜂窝数据" }
        return nil
    }

    var systemImage: String {
        switch status {
        case .waiting: "network"
        case .offline: "wifi.slash"
        case .online: interface?.systemImage ?? "wifi"
        }
    }
}

/// 基于 Network.framework 的实时链路状态。只观察本机连通性，不做局域网扫描。
@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var snapshot: NetworkSnapshot = .waiting

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.firmwareRadar.network-monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let next = NetworkSnapshot(
                status: Self.status(for: path),
                interface: Self.interface(for: path),
                isExpensive: path.isExpensive,
                isConstrained: path.isConstrained
            )
            Task { @MainActor in
                self?.apply(next)
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }

    private func apply(_ next: NetworkSnapshot) {
        guard next != snapshot else { return }
        snapshot = next
    }

    private nonisolated static func status(for path: NWPath) -> NetworkSnapshot.Status {
        switch path.status {
        case .satisfied: .online
        case .requiresConnection: .waiting
        case .unsatisfied: .offline
        @unknown default: .waiting
        }
    }

    private nonisolated static func interface(for path: NWPath) -> NetworkInterface? {
        if path.usesInterfaceType(.wifi) { return .wifi }
        if path.usesInterfaceType(.cellular) { return .cellular }
        if path.usesInterfaceType(.wiredEthernet) { return .wired }
        if path.usesInterfaceType(.other) { return .other }
        return nil
    }
}
