import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    hero
                    if model.isOffline {
                        OfflineBanner(date: model.lastUpdated)
                    }
                    networkBanner
                    hardwareSection
                    statistics
                    watchedSection
                    recentEvents
                    safetyNote
                }
                .padding()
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

    private var hero: some View {
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(colors: [.indigo, .blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.12)).frame(width: 180).offset(x: -12, y: 40)
            Circle().stroke(.white.opacity(0.18), lineWidth: 22).frame(width: 120).offset(x: -35, y: 25)
            VStack(alignment: .leading, spacing: 10) {
                Label("FIRMWARE RADAR", systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption.weight(.bold))
                    .tracking(1.4)
                Text("每一次签名变化，\n都不错过。")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(model.lastUpdated.map { "数据更新于 \($0.preciseDate)" } ?? "正在准备固件数据…")
                    .font(.caption)
                    .opacity(0.82)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .frame(minHeight: 190)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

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
            .background((snapshot.status == .offline ? Color.orange : Color.blue).opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    hardwareMetric("芯片", model.hardware.chipName ?? "未知", "cpu")
                    hardwareMetric("内存", model.hardware.formattedMemory, "memorychip")
                    hardwareMetric("系统版本", model.currentSystemVersion, "square.stack.3d.up")
                    hardwareMetric("可用存储", model.hardware.formattedStorageAvailable, "internaldrive")
                }

                if let used = model.hardware.storageUsedFraction {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: used)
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
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .task(id: model.currentDeviceIdentifier) { await model.prepareCurrentDevice() }
        }
    }

    private func hardwareMetric(_ title: String, _ value: String, _ systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func statusChip(_ title: String, systemImage: String, warning: Bool) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background((warning ? Color.orange : Color.secondary).opacity(0.12), in: Capsule())
            .foregroundStyle(warning ? Color.orange : Color.secondary)
    }

    private var statistics: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            StatCard(title: "收录设备", value: "\(model.devices.count)", systemImage: "cpu.fill", color: .blue)
            StatCard(title: "签名监控", value: "\(model.watched.count)", systemImage: "bell.badge.fill", color: .orange)
            StatCard(title: "变化记录", value: "\(model.events.count)", systemImage: "clock.arrow.circlepath", color: .purple)
            StatCard(title: "待对比版本", value: "\(model.comparison.count)/3", systemImage: "rectangle.split.3x1.fill", color: .mint)
        }
    }

    @ViewBuilder
    private var watchedSection: some View {
        if !model.watched.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "正在监控", subtitle: model.monitoringEnabled ? "自动" : "已暂停")
                ForEach(model.watched.prefix(3)) { watched in
                    if let device = model.devices.first(where: { $0.id == watched.id }) {
                        NavigationLink {
                            DeviceDetailView(device: device)
                        } label: {
                            HStack {
                                DeviceSymbol(category: device.category)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(watched.name).font(.headline)
                                    Text(watched.lastChecked.map { "检查于 \($0.preciseDate)" } ?? "等待首次检查")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.isMonitoring {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            }
                            .padding()
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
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
        Label {
            VStack(alignment: .leading, spacing: 5) {
                Text("恢复系统前，请先备份")
                    .font(.headline)
                Text("签名状态会随时改变。仅开放签名的版本可按常规方式恢复，操作前请再次确认设备标识与 Build。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "externaldrive.badge.checkmark")
                .font(.title2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
    }
}
