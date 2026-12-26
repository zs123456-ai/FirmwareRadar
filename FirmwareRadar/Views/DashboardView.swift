import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.pageSpacing) {
                    hero
                    NotificationPromptCard()
                    quickActions
                    if model.isOffline {
                        OfflineBanner(date: model.lastUpdated) {
                            Task { await model.loadDevices(force: true) }
                        }
                    }
                    networkBanner
                    hardwareSection
                    watchedSection
                    recentEvents
                    safetyNote
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("概览")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.loadDevices(force: true) }
                    } label: {
                        if model.isLoadingCatalog {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(model.isLoadingCatalog)
                    .accessibilityLabel("刷新设备目录")
                }
            }
            .task { await model.bootstrap() }
            .refreshable { await model.loadDevices(force: true) }
        }
    }

    // MARK: - 顶部主视觉

    private var hero: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [Color(red: 0.28, green: 0.26, blue: 0.86), .blue, .cyan],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(.white.opacity(0.10))
                .frame(width: 220)
                .offset(x: 80, y: -90)
            Circle()
                .stroke(.white.opacity(0.14), lineWidth: 22)
                .frame(width: 150)
                .offset(x: -30, y: 70)

            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    Label("FIRMWARE RADAR", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption2.weight(.bold))
                        .tracking(1.6)
                        .opacity(0.9)
                    Text("每一次签名变化，\n都不错过。")
                        .font(.system(.title, design: .rounded).weight(.bold))
                        .lineSpacing(3)
                        .minimumScaleFactor(0.8)
                    Text(model.lastUpdated.map { "数据更新于 \($0.preciseDate)" } ?? "正在准备固件数据…")
                        .font(.caption)
                        .opacity(0.85)
                }

                HStack(spacing: 0) {
                    heroMetric("\(model.devices.count)", title: "收录设备")
                    heroDivider
                    heroMetric("\(model.watched.count)", title: "签名监控")
                    heroDivider
                    heroMetric("\(model.events.count)", title: "变化记录")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.22)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .combine)
    }

    private func heroMetric(_ value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(title)
                .font(.caption2)
                .opacity(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.22))
            .frame(width: 1, height: 26)
    }

    // MARK: - 快捷操作

    private var quickActions: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.tap()
                Task { await model.loadDevices(force: true) }
            } label: {
                Label("更新目录", systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(model.isLoadingCatalog)

            Button {
                Haptics.tap()
                Task {
                    await model.refreshWatched(notify: false)
                    Haptics.success()
                }
            } label: {
                if model.isMonitoring {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Label("检查签名", systemImage: "checkmark.seal")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.watched.isEmpty || model.isMonitoring)
        }
        .controlSize(.large)
        .font(.subheadline)
    }

    // MARK: - 网络提示

    @ViewBuilder
    private var networkBanner: some View {
        let snapshot = model.networkSnapshot
        if snapshot.status != .online || snapshot.restrictionNote != nil {
            HStack(spacing: 12) {
                Image(systemName: snapshot.systemImage)
                    .font(.title3)
                    .foregroundStyle(snapshot.status == .offline ? .orange : .blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot.title).font(.subheadline.weight(.semibold))
                    Text(networkNote(for: snapshot))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if snapshot.status == .offline {
                    Button("重试") {
                        Task { await model.loadDevices(force: true) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(
                (snapshot.status == .offline ? Color.orange : Color.blue).opacity(0.1),
                in: RoundedRectangle(cornerRadius: Layout.innerRadius, style: .continuous)
            )
        }
    }

    private func networkNote(for snapshot: NetworkSnapshot) -> String {
        if let note = snapshot.restrictionNote { return note }
        switch snapshot.status {
        case .offline: return "已保留离线缓存，网络恢复后会自动重新同步。"
        case .waiting: return "正在确认链路，稍后会自动重试。"
        case .online: return "当前链路正常。"
        }
    }

    // MARK: - 本机硬件

    @ViewBuilder
    private var hardwareSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "本机硬件", subtitle: model.hardware.chipName)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    DeviceSymbol(category: model.hardware.category, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.hardware.displayName).font(.headline)
                        Text("\(model.hardware.modelIdentifier) · iOS \(model.currentSystemVersion) (\(model.currentBuildNumber))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if let firmware = model.currentBuildFirmware {
                        SignedBadge(signed: firmware.signed)
                    }
                }

                LazyVGrid(columns: columns, spacing: 10) {
                    MetricTile(
                        title: "芯片",
                        value: model.hardware.chipName ?? "未知",
                        systemImage: "cpu",
                        tint: .indigo
                    )
                    MetricTile(
                        title: "内存",
                        value: model.hardware.formattedMemory,
                        systemImage: "memorychip",
                        tint: .teal
                    )
                    MetricTile(
                        title: "系统版本",
                        value: model.currentSystemVersion,
                        systemImage: "square.stack.3d.up",
                        tint: .blue
                    )
                    MetricTile(
                        title: "可用存储",
                        value: model.hardware.formattedStorageAvailable,
                        systemImage: "internaldrive",
                        tint: .orange
                    )
                }

                if let used = model.hardware.storageUsedFraction {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: used)
                            .tint(used > 0.9 ? .red : .orange)
                        Text("已用 \(Int((used * 100).rounded()))% · 总容量 \(model.hardware.formattedStorageTotal)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 8) {
                    statusChip(model.hardware.thermalTitle, systemImage: "thermometer.medium", warning: model.hardware.isThermalConstrained)
                    if model.hardware.lowPowerMode {
                        statusChip("低电量模式", systemImage: "battery.25", warning: true)
                    }
                    if let battery = model.hardware.batteryTitle {
                        statusChip(battery, systemImage: "battery.50", warning: model.hardware.isLowBattery)
                    }
                }

                if let firmware = model.currentBuildFirmware {
                    Text(firmware.signed
                         ? "当前 Build 仍可签名，可用 Finder 直接恢复同一版本。"
                         : "当前 Build 已停止签名，恢复前请确认目标版本的签名状态。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if model.currentDevice == nil {
                    Text("固件库暂未收录该机型，硬件信息仍可正常读取。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    let isWatched = model.currentDevice.map { model.isWatched($0) } ?? false
                    Button {
                        Task { await model.watchCurrentDevice() }
                    } label: {
                        Label(isWatched ? "已监控本机" : "监控本机", systemImage: isWatched ? "bell.badge.fill" : "bell.badge")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isWatched || model.currentDevice == nil)

                    if let device = model.currentDevice {
                        NavigationLink {
                            DeviceDetailView(device: device)
                        } label: {
                            Label("查看固件", systemImage: "list.bullet.rectangle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .cardSurface()
            .task(id: model.currentDeviceIdentifier) { await model.prepareCurrentDevice() }
        }
    }

    private func statusChip(_ title: String, systemImage: String, warning: Bool) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background((warning ? Color.orange : Color.secondary).opacity(0.12), in: Capsule())
            .foregroundStyle(warning ? Color.orange : Color.secondary)
    }

    // MARK: - 监控与动态

    @ViewBuilder
    private var watchedSection: some View {
        if !model.watched.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "正在监控", subtitle: model.monitoringEnabled ? "自动检查" : "已暂停")
                ForEach(model.watched.prefix(3)) { watched in
                    if let device = model.devices.first(where: { $0.id == watched.id }) {
                        NavigationLink {
                            DeviceDetailView(device: device)
                        } label: {
                            HStack(spacing: 12) {
                                DeviceSymbol(category: device.category)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(watched.name).font(.headline)
                                    Text(watched.lastChecked.map { "检查于 \($0.preciseDate)" } ?? "等待首次检查")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if model.isMonitoring {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .cardSurface(padding: 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var recentEvents: some View {
        if !model.events.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "最新动态", subtitle: "最近 3 条")
                ForEach(model.events.prefix(3)) { event in
                    SigningEventRow(event: event)
                }
            }
        }
    }

    private var safetyNote: some View {
        NoticeBanner(
            title: "恢复系统前，请先备份",
            message: "签名状态会随时改变。仅开放签名的版本可按常规方式恢复，操作前请再次确认设备标识与 Build。",
            systemImage: "externaldrive.badge.checkmark"
        )
    }
}
