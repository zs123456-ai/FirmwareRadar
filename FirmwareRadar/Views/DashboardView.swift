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
                    currentDevice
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
    private var currentDevice: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "我的设备", subtitle: model.currentSystemVersion)
            if let device = model.currentDevice {
                let detail = model.detail(for: device, kind: .ipsw)
                let latest = detail?.firmwares?.filter(\.signed).max { VersionNumber($0.displayVersion) < VersionNumber($1.displayVersion) }
                let downgrades = detail?.firmwares?.filter {
                    $0.signed && VersionNumber($0.displayVersion) < VersionNumber(model.currentSystemVersion)
                }.count ?? 0
                NavigationLink {
                    DeviceDetailView(device: device)
                } label: {
                    HStack(spacing: 14) {
                        DeviceSymbol(category: device.category, size: 52)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(device.name).font(.headline)
                            Text("\(device.identifier) · 当前 \(model.currentSystemVersion)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let latest {
                                Text("最新开放签名：\(latest.displayVersion) (\(latest.buildid))")
                                    .font(.subheadline)
                                    .foregroundStyle(.green)
                            } else {
                                Text("正在读取签名状态…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if downgrades > 0 {
                            VStack {
                                Text("\(downgrades)").font(.title3.bold())
                                Text("可降级").font(.caption2)
                            }
                            .foregroundStyle(.tint)
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                .task(id: device.identifier) { await model.loadDevice(device, kind: .ipsw) }
            } else {
                Label("当前设备 \(model.currentDeviceIdentifier) 尚未收录，系统版本为 \(model.currentSystemVersion)。", systemImage: "iphone")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            }
        }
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
