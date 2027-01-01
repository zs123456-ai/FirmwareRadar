import SwiftUI
import UserNotifications

private enum EventFilter: String, CaseIterable, Identifiable {
    case all
    case opened
    case closed
    case newRelease

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部"
        case .opened: "重新开放"
        case .closed: "停止签名"
        case .newRelease: "新版本"
        }
    }

    var systemImage: String? {
        switch self {
        case .all: nil
        case .opened: "checkmark.seal.fill"
        case .closed: "xmark.seal.fill"
        case .newRelease: "sparkles"
        }
    }

    /// 对应的变化类型，`all` 不过滤。
    var eventKind: SigningEvent.Kind? {
        switch self {
        case .all: nil
        case .opened: .opened
        case .closed: .closed
        case .newRelease: .newRelease
        }
    }
}

struct MonitorView: View {
    @EnvironmentObject private var model: AppModel
    @State private var shareURL: IdentifiableURL?
    @State private var exportError: String?
    @State private var eventFilter = EventFilter.all

    private var filteredEvents: [SigningEvent] {
        guard let kind = eventFilter.eventKind else { return model.events }
        return model.events.filter { $0.eventKind == kind }
    }

    private func count(for filter: EventFilter) -> Int {
        guard let kind = filter.eventKind else { return model.events.count }
        return model.events.reduce(0) { $0 + ($1.eventKind == kind ? 1 : 0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            Image(systemName: model.monitoringEnabled ? "bell.badge.fill" : "bell.slash.fill")
                                .font(.title3)
                                .foregroundStyle(model.monitoringEnabled ? .orange : .secondary)
                                .frame(width: 42, height: 42)
                                .background(
                                    (model.monitoringEnabled ? Color.orange : Color.secondary).opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(model.monitoringEnabled ? "自动监控已开启" : "自动监控已暂停")
                                    .font(.headline)
                                Text(model.monitoringEnabled ? "iOS 会在合适的后台时机检查变化" : "仍可使用手动检查")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if model.isMonitoring {
                                ProgressView().controlSize(.small)
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task { await model.refreshWatched(notify: false) }
                            } label: {
                                Label("立即检查", systemImage: "arrow.triangle.2.circlepath")
                                    .frame(maxWidth: .infinity)
                            }
                            .adaptiveProminentButton()
                            .disabled(model.watched.isEmpty || model.isMonitoring)

                            NavigationLink {
                                SettingsView()
                            } label: {
                                Label("监控设置", systemImage: "gearshape")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .font(.subheadline)
                    }
                    .padding(.vertical, 4)
                } footer: {
                    Text("首次收藏仅建立签名基线，不会把历史状态当作变化推送。后台检查由系统调度，并非固定时间轮询。")
                }

                Section("收藏设备 · \(model.watched.count)") {
                    if model.watched.isEmpty {
                        Text("在设备库点击星标，即可开始监控。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.watched) { watched in
                            if let device = model.devices.first(where: { $0.id == watched.id }) {
                                NavigationLink {
                                    DeviceDetailView(device: device)
                                } label: {
                                    WatchedRow(watched: watched)
                                }
                            } else {
                                WatchedRow(watched: watched)
                            }
                        }
                        .onDelete(perform: model.removeWatched)
                    }
                }

                Section {
                    if !model.events.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(EventFilter.allCases) { item in
                                    FilterChip(
                                        title: item.title,
                                        count: count(for: item),
                                        systemImage: item.systemImage,
                                        isSelected: eventFilter == item
                                    ) {
                                        withAnimation(.snappy) { eventFilter = item }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    ForEach(filteredEvents) { event in
                        SigningEventRow(event: event)
                            .padding(.vertical, 3)
                    }
                    if model.events.isEmpty {
                        Text("还没有签名变化记录。")
                            .foregroundStyle(.secondary)
                    } else if filteredEvents.isEmpty {
                        Text("没有「\(eventFilter.title)」类型的变化记录。")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    HStack {
                        Text("变化历史")
                        Spacer()
                        if !model.events.isEmpty {
                            Button("清空") { model.clearHistory() }
                        }
                    }
                } footer: {
                    Text("最多保留最近 500 条记录，所有数据仅保存在本机。")
                }

                Section {
                    Button {
                        exportLibrary()
                    } label: {
                        Label("导出收藏与历史（JSON）", systemImage: "square.and.arrow.up")
                    }
                    .disabled(model.watched.isEmpty && model.events.isEmpty)
                }
            }
            .navigationTitle("监控")
            .refreshable { await model.refreshWatched(notify: false) }
            .toolbar {
                NavigationLink {
                    SettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
            }
            .firmwareSheet(item: $shareURL)
            .alert("导出失败", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    private func exportLibrary() {
        do {
            shareURL = IdentifiableURL(url: try ExportCenter.libraryJSON(watched: model.watched, events: model.events))
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct WatchedRow: View {
    @EnvironmentObject private var model: AppModel
    let watched: WatchedDevice

    private var openCount: Int { watched.states.values.filter { $0 }.count }

    var body: some View {
        HStack(spacing: 12) {
            DeviceSymbol(category: DeviceCategory(identifier: watched.id), size: 38)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(watched.name).font(.headline)
                    Spacer(minLength: 6)
                    Text("\(openCount)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.green.opacity(0.12), in: Capsule())
                        .foregroundStyle(.green)
                        .accessibilityLabel("\(openCount) 个开放签名版本")
                }
                Text(watched.id)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                Text(watched.lastChecked.map { "上次检查：\($0.formatted(.relative(presentation: .named)))" } ?? "等待建立基线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button {
                UIPasteboard.general.string = watched.id
                Haptics.success()
            } label: {
                Label("复制设备标识", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                model.removeWatched(id: watched.id)
            } label: {
                Label("取消监控", systemImage: "star.slash")
            }
        }
    }
}

struct SigningEventRow: View {
    let event: SigningEvent

    private var color: Color {
        switch event.eventKind {
        case .opened: .green
        case .closed: .red
        case .newRelease: .blue
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: event.eventKind.systemImage)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.eventKind.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color)
                Text("\(event.deviceName) · \(event.kind.title) \(event.version)")
                    .font(.subheadline)
                Text("Build \(event.build) · \(event.date.preciseDate)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contextMenu {
            Button {
                UIPasteboard.general.string = event.build
                Haptics.success()
            } label: {
                Label("复制 Build", systemImage: "doc.on.doc")
            }
            Button {
                UIPasteboard.general.string = event.deviceID
                Haptics.success()
            } label: {
                Label("复制设备标识", systemImage: "number")
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @AppStorage("appearance") private var appearance = AppTheme.system
    @AppStorage("accent") private var accent = AccentChoice.indigo
    @State private var notificationStatus = UNAuthorizationStatus.notDetermined
    @State private var confirmClearCache = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.monitoringEnabled) {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("自动签名监控")
                            Text("后台按建议间隔检查收藏设备")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.orange)
                    }
                }
                if model.monitoringEnabled {
                    Picker("建议检查间隔", selection: $model.refreshInterval) {
                        Text("30 分钟").tag(TimeInterval(1_800))
                        Text("1 小时").tag(TimeInterval(3_600))
                        Text("3 小时").tag(TimeInterval(10_800))
                        Text("6 小时").tag(TimeInterval(21_600))
                    }
                    Toggle("同时监控 OTA 签名", isOn: $model.monitorOTA)
                }
            } footer: {
                Text("30 分钟是最短建议间隔，不代表保证执行时间。iOS 会根据电量、网络和应用使用情况安排后台刷新；收藏过多时检查会分批完成。")
            }

            Section {
                HStack {
                    Label(notificationTitle, systemImage: notificationStatus == .authorized ? "bell.fill" : "bell.slash")
                    Spacer()
                    if notificationStatus == .notDetermined {
                        Button("开启") {
                            Task {
                                _ = await NotificationService.shared.requestAuthorization()
                                notificationStatus = await NotificationService.shared.authorizationStatus()
                            }
                        }
                    } else if notificationStatus == .denied {
                        Button("前往设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
            } header: {
                Text("本地通知")
            } footer: {
                Text("签名变化通过设备本地通知提醒，不需要账号，也不会经过第三方推送服务器。")
            }

            Section {
                Toggle("使用蜂窝网络获取数据", isOn: $model.allowsCellular)
                Toggle("仅 Wi-Fi 下载固件", isOn: $model.wifiOnlyDownloads)
                LabeledContent("当前网络", value: model.networkSnapshot.title)
            } header: {
                Text("网络")
            } footer: {
                Text("关闭蜂窝数据后，仅在无线局域网下更新固件目录与签名状态。启用仅 Wi-Fi 下载可避免大体积固件消耗流量，等待网络恢复后会自动继续。")
            }

            Section("外观") {
                Picker("颜色模式", selection: $appearance) {
                    ForEach(AppTheme.allCases) { item in Text(item.title).tag(item) }
                }
                Picker("强调色", selection: $accent) {
                    ForEach(AccentChoice.allCases) { item in Text(item.title).tag(item) }
                }
                HStack(spacing: 16) {
                    ForEach(AccentChoice.allCases) { item in
                        Button {
                            withAnimation(.snappy(duration: 0.2)) { accent = item }
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(item.color)
                                        .frame(width: 28, height: 28)
                                    if accent == item {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .overlay {
                                    Circle()
                                        .strokeBorder(item.color.opacity(0.35), lineWidth: accent == item ? 2 : 0)
                                        .padding(-4)
                                }
                                Text(item.title)
                                    .font(.caption2)
                                    .foregroundStyle(accent == item ? Color.primary : Color.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Label("自动缓存设备目录和已查看固件", systemImage: "externaldrive")
                Label("收藏、对比和下载记录保存在本机", systemImage: "lock.fill")
                Link(destination: URL(string: "https://ipsw.me")!) {
                    Label("固件数据来源：IPSW.me", systemImage: "link")
                }
            } header: {
                Text("离线与数据")
            } footer: {
                Text("缓存文件不进入 iCloud 备份。离线状态会显示数据时间，网络恢复后可下拉刷新。")
            }

            Section {
                LabeledContent("离线缓存占用", value: cacheText)
                Button(role: .destructive) {
                    confirmClearCache = true
                } label: {
                    Label("清除离线缓存", systemImage: "trash")
                }
                .disabled(model.cacheBytes == 0)
            } header: {
                Text("存储")
            } footer: {
                Text("只删除设备目录与已查看固件的缓存，收藏、变化历史与已下载文件都会保留。")
            }

            Section("恢复提示") {
                Text("开放签名只代表 Apple 当前允许常规验证，并不保证每次恢复成功。操作前请备份数据，确认设备标识、Build 和工具兼容性。停止签名的版本无法通过常规 iTunes/Finder 恢复。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 14) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .background(
                            LinearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text("固件雷达").font(.headline)
                        Text("Firmware Radar · \(versionText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)

                Text("独立设计，不隶属于 Apple 或 IPSW.me。Apple、iPhone、iPad 等名称仅用于标识兼容设备。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("关于")
            }
        }
        .navigationTitle("设置")
        .task {
            notificationStatus = await NotificationService.shared.authorizationStatus()
            await model.refreshCacheUsage()
        }
        .confirmationDialog("清除离线缓存？", isPresented: $confirmClearCache, titleVisibility: .visible) {
            Button("清除缓存", role: .destructive) {
                Task { await model.clearCache() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("下次进入设备库或详情时会重新从服务器获取数据。")
        }
    }

    private var cacheText: String {
        guard model.cacheBytes > 0 else { return "无缓存" }
        return ByteCountFormatter.string(fromByteCount: model.cacheBytes, countStyle: .file)
    }

    private var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "版本 \(short) (\(build))"
    }

    private var notificationTitle: String {
        switch notificationStatus {
        case .authorized: "通知已开启"
        case .denied: "通知已关闭"
        case .provisional: "临时通知已开启"
        case .ephemeral: "App Clip 通知已开启"
        case .notDetermined: "尚未设置通知"
        @unknown default: "通知状态未知"
        }
    }
}
