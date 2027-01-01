import BackgroundTasks
import Combine
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    /// 通知点击后待展示的设备详情，由 RootView 用弹层打开。
    @Published var pendingDevice: Device?
    /// 通知点击希望切换到的标签页。
    @Published var requestedSection: AppSection?
    /// 设备目录就绪后再解析通知里的设备标识，避免冷启动时丢事件。
    private var pendingDeviceID: String?
    @Published private(set) var devices: [Device] = [] {
        didSet { resolvePendingDevice() }
    }
    @Published private(set) var details: [String: Device] = [:]
    @Published private(set) var detailDates: [String: Date] = [:]
    @Published private(set) var loadingDetails: Set<String> = []
    /// 已构建的固件派生数据（排序、签名统计），数据更新时失效，避免展开卡片反复排序。
    private var firmwareIndexes: [String: FirmwareIndex] = [:]
    @Published private(set) var watched: [WatchedDevice] = []
    @Published private(set) var events: [SigningEvent] = []
    @Published private(set) var comparison: [ComparedFirmware] = []
    @Published private(set) var isLoadingCatalog = false
    @Published private(set) var isMonitoring = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isOffline = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    @Published private(set) var hardware: HardwareProfile
    @Published private(set) var networkSnapshot: NetworkSnapshot = .waiting
    /// 离线缓存（设备目录与已查看固件）占用的磁盘空间。
    @Published private(set) var cacheBytes: Int64 = 0

    /// 是否允许通过蜂窝网络获取目录与监控数据。
    @Published var allowsCellular: Bool {
        didSet {
            defaults.set(allowsCellular, forKey: DefaultsKey.allowsCellular)
            let value = allowsCellular
            Task { await client.setAllowsCellular(value) }
        }
    }

    /// 是否只在 Wi-Fi 下下载固件包。
    @Published var wifiOnlyDownloads: Bool {
        didSet { defaults.set(wifiOnlyDownloads, forKey: DefaultsKey.wifiOnlyDownloads) }
    }

    let network: NetworkMonitor

    @Published var monitoringEnabled: Bool {
        didSet {
            defaults.set(monitoringEnabled, forKey: DefaultsKey.monitoringEnabled)
            updateBackgroundSchedule()
        }
    }

    @Published var monitorOTA: Bool {
        didSet { defaults.set(monitorOTA, forKey: DefaultsKey.monitorOTA) }
    }

    @Published var refreshInterval: TimeInterval {
        didSet {
            defaults.set(refreshInterval, forKey: DefaultsKey.refreshInterval)
            updateBackgroundSchedule()
        }
    }

    let client: IPSWClient
    private let cache: FirmwareCache
    private let defaults: UserDefaults
    private var cancellables: Set<AnyCancellable> = []
    private var didBootstrap = false
    private var lastAutomaticCheck: Date?
    private var wasOffline = false

    init(client: IPSWClient = IPSWClient(), cache: FirmwareCache = FirmwareCache(), defaults: UserDefaults = .standard) {
        self.client = client
        self.cache = cache
        self.defaults = defaults
        self.network = NetworkMonitor()
        self.hardware = HardwareReader.read()
        monitoringEnabled = defaults.object(forKey: DefaultsKey.monitoringEnabled) as? Bool ?? true
        monitorOTA = defaults.object(forKey: DefaultsKey.monitorOTA) as? Bool ?? false
        allowsCellular = defaults.object(forKey: DefaultsKey.allowsCellular) as? Bool ?? true
        wifiOnlyDownloads = defaults.object(forKey: DefaultsKey.wifiOnlyDownloads) as? Bool ?? false
        let storedInterval = defaults.double(forKey: DefaultsKey.refreshInterval)
        refreshInterval = storedInterval >= 900 ? storedInterval : 1_800

        if let data = defaults.data(forKey: DefaultsKey.watched),
           let value = try? CodingSupport.decoder.decode([WatchedDevice].self, from: data) {
            watched = value
        }
        if let data = defaults.data(forKey: DefaultsKey.events),
           let value = try? CodingSupport.decoder.decode([SigningEvent].self, from: data) {
            events = value
        }
        if let data = defaults.data(forKey: DefaultsKey.comparison),
           let value = try? CodingSupport.decoder.decode([ComparedFirmware].self, from: data) {
            comparison = value
        }

        network.$snapshot
            .removeDuplicates()
            .sink { snapshot in
                Task { @MainActor [weak self] in
                    self?.applyNetwork(snapshot)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: NotificationService.tapNotification)
            .sink { note in
                let payload = note.userInfo ?? [:]
                Task { @MainActor [weak self] in
                    self?.handleNotificationTap(payload)
                }
            }
            .store(in: &cancellables)

        // 冷启动点开通知时，广播可能早于这里的订阅，先取一次暂存的负载。
        if let payload = NotificationService.shared.consumePendingPayload() {
            handleNotificationTap(payload)
        }
    }

    private func handleNotificationTap(_ payload: [AnyHashable: Any]) {
        if let identifier = payload["deviceID"] as? String {
            pendingDeviceID = identifier
            requestedSection = .devices
            resolvePendingDevice()
            if pendingDevice == nil {
                Task { await loadDevices() }
            }
        } else {
            requestedSection = .monitor
        }
    }

    /// 目录就绪后把待打开的标识解析成设备；离线且无缓存时保持等待。
    private func resolvePendingDevice() {
        guard let identifier = pendingDeviceID else { return }
        guard let device = devices.first(where: { $0.identifier == identifier }) else { return }
        pendingDeviceID = nil
        pendingDevice = device
    }

    var currentDeviceIdentifier: String { hardware.modelIdentifier }
    var currentSystemVersion: String { hardware.systemVersion }
    var currentBuildNumber: String { hardware.buildNumber }
    var currentDevice: Device? { devices.first { $0.identifier == hardware.modelIdentifier } }

    /// 当前系统 Build 对应的固件条目，用于判断「本机版本是否仍可签名」。
    var currentBuildFirmware: Firmware? {
        guard let device = currentDevice else { return nil }
        return detail(for: device, kind: .ipsw)?.firmwares?.first { $0.buildid == hardware.buildNumber }
    }

    func refreshHardware() {
        hardware = HardwareReader.read()
    }

    func prepareCurrentDevice() async {
        guard let device = currentDevice else { return }
        await loadDevice(device, kind: .ipsw)
    }

    func watchCurrentDevice() async {
        guard let device = currentDevice else { return }
        await loadDevice(device, kind: .ipsw)
        guard !isWatched(device) else { return }
        toggleWatch(device)
    }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await client.setAllowsCellular(allowsCellular)
        refreshHardware()
        await loadDevices()
    }

    private func applyNetwork(_ snapshot: NetworkSnapshot) {
        networkSnapshot = snapshot
        let offline = snapshot.status == .offline
        if wasOffline, !offline, isOffline {
            infoMessage = "网络已恢复，正在重新同步固件数据。"
            Task { await loadDevices(force: true) }
        }
        wasOffline = offline
    }

    func loadDevices(force: Bool = false) async {
        guard !isLoadingCatalog else { return }
        if !force, let cached = await cache.catalog() {
            devices = sorted(cached.value)
            lastUpdated = cached.storedAt
            // 先用缓存渲染但不标记离线，只有请求失败时才切换离线提示，避免启动时横幅闪烁。
        }

        isLoadingCatalog = true
        defer { isLoadingCatalog = false }

        async let ipswDevices = try? client.devices(kind: .ipsw)
        async let otaDevices = try? client.devices(kind: .ota)
        let (ipsw, ota) = await (ipswDevices, otaDevices)

        guard ipsw != nil || ota != nil else {
            isOffline = !devices.isEmpty
            errorMessage = devices.isEmpty ? "无法连接固件数据服务，请检查网络后重试。" : "更新失败，当前显示离线缓存。"
            return
        }

        var merged: [String: Device] = [:]
        for (kind, list) in [(FirmwareKind.ipsw, ipsw), (.ota, ota)] {
            for device in list ?? [] {
                if var existing = merged[device.identifier] {
                    var sources = existing.sources ?? []
                    if !sources.contains(kind) { sources.append(kind) }
                    existing.sources = sources.sorted { $0.rawValue < $1.rawValue }
                    merged[device.identifier] = existing
                } else {
                    var copy = device
                    copy.sources = [kind]
                    merged[device.identifier] = copy
                }
            }
        }

        devices = sorted(Array(merged.values))
        lastUpdated = .now
        isOffline = false
        await cache.saveCatalog(devices)
        cacheBytes = await cache.sizeInBytes()
        if ipsw == nil || ota == nil {
            infoMessage = "部分固件目录暂时不可用，已保留可用的数据。"
        }
    }

    func refreshCacheUsage() async {
        cacheBytes = await cache.sizeInBytes()
    }

    /// 只清空离线缓存，收藏、变化历史与已下载文件都保留。
    func clearCache() async {
        await cache.clear()
        cacheBytes = 0
        infoMessage = "离线缓存已清除，下次进入会重新获取固件目录。"
    }

    func detail(for device: Device, kind: FirmwareKind) -> Device? {
        details[Self.detailKey(device.identifier, kind: kind)]
    }

    /// 设备详情页使用的固件派生数据，首次访问时构建并缓存。
    func firmwareIndex(for device: Device, kind: FirmwareKind) -> FirmwareIndex {
        let key = Self.detailKey(device.identifier, kind: kind)
        if let cached = firmwareIndexes[key] { return cached }
        let index = FirmwareIndex.build(details[key]?.firmwares)
        if firmwareIndexes.count >= 8 { firmwareIndexes.removeAll(keepingCapacity: true) }
        firmwareIndexes[key] = index
        return index
    }

    private func storeDetail(_ device: Device, key: String) {
        details[key] = device
        firmwareIndexes[key] = nil
    }

    func detailDate(for device: Device, kind: FirmwareKind) -> Date? {
        detailDates[Self.detailKey(device.identifier, kind: kind)]
    }

    func isLoading(_ device: Device, kind: FirmwareKind) -> Bool {
        loadingDetails.contains(Self.detailKey(device.identifier, kind: kind))
    }

    func loadDevice(_ device: Device, kind: FirmwareKind, force: Bool = false) async {
        let key = Self.detailKey(device.identifier, kind: kind)
        if !force, details[key] != nil { return }

        if !force, let cached = await cache.device(device.identifier, kind: kind) {
            var cachedDevice = cached.value
            cachedDevice.sources = device.sources
            storeDetail(cachedDevice, key: key)
            detailDates[key] = cached.storedAt
        }

        guard !loadingDetails.contains(key) else { return }
        loadingDetails.insert(key)
        defer { loadingDetails.remove(key) }

        do {
            var fresh = try await client.device(device.identifier, kind: kind)
            fresh.sources = device.sources
            storeDetail(fresh, key: key)
            detailDates[key] = .now
            isOffline = false
            await cache.saveDevice(fresh, kind: kind)
        } catch {
            if details[key] == nil {
                errorMessage = error.localizedDescription
            } else {
                isOffline = true
                infoMessage = "网络不可用，正在显示 \(device.name) 的离线数据。"
            }
        }
    }

    func isWatched(_ device: Device) -> Bool {
        watched.contains { $0.id == device.identifier }
    }

    func toggleWatch(_ device: Device) {
        if let index = watched.firstIndex(where: { $0.id == device.identifier }) {
            watched.remove(at: index)
        } else {
            var states: [String: Bool] = [:]
            for kind in FirmwareKind.allCases {
                if let detail = detail(for: device, kind: kind) {
                    states = SigningTracker.mergedStates(previous: states, device: detail, kind: kind)
                }
            }
            watched.append(WatchedDevice(device: device, states: states))
            sortWatched()
            if monitoringEnabled { updateBackgroundSchedule() }
        }
        persistWatched()
    }

    func removeWatched(at offsets: IndexSet) {
        watched.remove(atOffsets: offsets)
        persistWatched()
        updateBackgroundSchedule()
    }

    /// 从长按菜单直接取消单个收藏。
    func removeWatched(id: String) {
        watched.removeAll { $0.id == id }
        persistWatched()
        updateBackgroundSchedule()
    }

    func clearHistory() {
        events = []
        persistEvents()
    }

    func refreshWatched(notify: Bool, force: Bool = true) async {
        guard !isMonitoring, !watched.isEmpty else { return }
        if !force, let lastAutomaticCheck, Date.now.timeIntervalSince(lastAutomaticCheck) < 300 { return }
        guard networkSnapshot.status != .offline else {
            if force { infoMessage = "当前处于离线状态，已跳过本次检查。" }
            return
        }
        lastAutomaticCheck = .now
        isMonitoring = true
        defer { isMonitoring = false }

        let targets = watched
        let kinds = FirmwareKind.allCases.filter { $0 == .ipsw || monitorOTA }
        let jobs: [(id: String, kind: FirmwareKind)] = targets.flatMap { target in
            kinds.map { (target.id, $0) }
        }
        guard !jobs.isEmpty else { return }

        // 逐台串行等待会让多台收藏的检查时间线性增长，改为分批并发拉取。
        let client = self.client
        let batchSize = 4
        var fetched: [String: Device] = [:]
        fetched.reserveCapacity(jobs.count)

        var cursor = 0
        while cursor < jobs.count {
            if Task.isCancelled { break }
            let batch = Array(jobs[cursor..<min(cursor + batchSize, jobs.count)])
            cursor += batch.count
            await withTaskGroup(of: (String, FirmwareKind, Device?).self) { group in
                for job in batch {
                    group.addTask {
                        let device = try? await client.device(job.id, kind: job.kind)
                        return (job.id, job.kind, device)
                    }
                }
                for await (id, kind, device) in group {
                    if let device { fetched[Self.detailKey(id, kind: kind)] = device }
                }
            }
        }

        let sourcesByID = Dictionary(devices.map { ($0.id, $0.sources) }, uniquingKeysWith: { first, _ in first })
        var collected: [SigningEvent] = []
        var failedRequests = 0

        for job in jobs {
            let key = Self.detailKey(job.id, kind: job.kind)
            guard var fresh = fetched[key] else {
                failedRequests += 1
                continue
            }
            fresh.sources = sourcesByID[job.id] ?? fresh.sources
            storeDetail(fresh, key: key)
            detailDates[key] = .now
            await cache.saveDevice(fresh, kind: job.kind)

            guard let index = watched.firstIndex(where: { $0.id == job.id }) else { continue }
            let previous = watched[index].states
            collected.append(contentsOf: SigningTracker.events(previous: previous, device: fresh, kind: job.kind))
            watched[index].states = SigningTracker.mergedStates(previous: previous, device: fresh, kind: job.kind)
            watched[index].lastChecked = .now
        }

        if !collected.isEmpty {
            events = Array((collected + events).prefix(500))
            persistEvents()
            if notify {
                NotificationService.shared.send(events: collected)
            }
        }
        persistWatched()
        lastUpdated = .now
        if failedRequests > 0 {
            infoMessage = "本次监控有 \(failedRequests) 个请求未完成，将在下次自动重试。"
        }
    }

    func isCompared(_ item: ComparedFirmware) -> Bool {
        comparison.contains(item)
    }

    func toggleComparison(_ item: ComparedFirmware) {
        if let index = comparison.firstIndex(of: item) {
            comparison.remove(at: index)
        } else if comparison.count < 3 {
            comparison.append(item)
        } else {
            infoMessage = "最多同时对比 3 个固件，请先移除一个版本。"
            return
        }
        persistComparison()
    }

    func removeComparison(at offsets: IndexSet) {
        comparison.remove(atOffsets: offsets)
        persistComparison()
    }

    func clearComparison() {
        comparison = []
        persistComparison()
    }

    func updateBackgroundSchedule() {
        guard monitoringEnabled, !watched.isEmpty else {
            BackgroundRefreshCoordinator.cancel()
            return
        }
        BackgroundRefreshCoordinator.schedule(after: refreshInterval)
    }

    private func sorted(_ devices: [Device]) -> [Device] {
        // 目录可能包含上千台设备。分类由标识解析而来、监控状态需扫描数组，
        // 若放进比较器会重复成千上万次，先统一算好再排序。
        let watchedIDs = Set(watched.map(\.id))
        let decorated = devices.map { device in
            (device: device, category: device.category, isWatched: watchedIDs.contains(device.identifier))
        }
        return decorated
            .sorted { left, right in
                if left.isWatched != right.isWatched { return left.isWatched }
                if left.category != right.category { return left.category.rawValue < right.category.rawValue }
                return left.device.name.localizedStandardCompare(right.device.name) == .orderedAscending
            }
            .map { $0.device }
    }

    private func sortWatched() {
        watched.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func persistWatched() {
        guard let data = try? CodingSupport.encoder.encode(watched) else { return }
        defaults.set(data, forKey: DefaultsKey.watched)
    }

    private func persistEvents() {
        guard let data = try? CodingSupport.encoder.encode(events) else { return }
        defaults.set(data, forKey: DefaultsKey.events)
    }

    private func persistComparison() {
        guard let data = try? CodingSupport.encoder.encode(comparison) else { return }
        defaults.set(data, forKey: DefaultsKey.comparison)
    }

    private static func detailKey(_ identifier: String, kind: FirmwareKind) -> String {
        "\(identifier)|\(kind.rawValue)"
    }
}

private enum DefaultsKey {
    static let watched = "library.watched"
    static let events = "library.events"
    static let comparison = "library.comparison"
    static let monitoringEnabled = "monitor.enabled"
    static let monitorOTA = "monitor.ota"
    static let refreshInterval = "monitor.interval"
    static let allowsCellular = "network.allowsCellular"
    static let wifiOnlyDownloads = "network.wifiOnly"
}
