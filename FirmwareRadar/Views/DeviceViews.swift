import SwiftUI

struct DeviceLibraryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var category = DeviceCategory.all

    private var categories: [DeviceCategory] {
        [.all] + DeviceCategory.allCases.dropFirst().filter { item in
            model.devices.contains { $0.category == item }
        }
    }

    private var filtered: [Device] {
        model.devices.filter { device in
            (category == .all || device.category == category) &&
            (search.isEmpty || device.name.localizedCaseInsensitiveContains(search) || device.identifier.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories) { item in
                            Button {
                                withAnimation(.snappy) { category = item }
                            } label: {
                                Label(item.title, systemImage: item.systemImage)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(category == item ? Color.accentColor : Color(.secondarySystemGroupedBackground), in: Capsule())
                                    .foregroundStyle(category == item ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
                .background(Color(.systemGroupedBackground))

                List {
                    if model.isOffline {
                        Section { OfflineBanner(date: model.lastUpdated).listRowInsets(EdgeInsets()) }
                    }
                    Section {
                        ForEach(filtered) { device in
                            HStack(spacing: 12) {
                                NavigationLink {
                                    DeviceDetailView(device: device)
                                } label: {
                                    HStack(spacing: 12) {
                                        DeviceSymbol(category: device.category)
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(device.name).font(.headline)
                                            Text(device.identifier)
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                            HStack(spacing: 5) {
                                                ForEach(device.availableSources) { kind in
                                                    Text(kind.title)
                                                        .font(.caption2.weight(.semibold))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(.quaternary, in: Capsule())
                                                }
                                            }
                                        }
                                    }
                                }
                                Button {
                                    model.toggleWatch(device)
                                } label: {
                                    Image(systemName: model.isWatched(device) ? "star.fill" : "star")
                                        .foregroundStyle(model.isWatched(device) ? .yellow : .secondary)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(model.isWatched(device) ? "取消监控" : "监控此设备")
                            }
                        }
                    } footer: {
                        Text("\(filtered.count) 台设备 · 收藏监控数量不设上限")
                    }
                }
                .listStyle(.insetGrouped)
                .overlay {
                    if model.devices.isEmpty && model.isLoadingCatalog {
                        ProgressView("正在载入设备目录…")
                    } else if filtered.isEmpty && !model.devices.isEmpty {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("设备库")
            .searchable(text: $search, prompt: "搜索名称或设备标识")
            .task { await model.bootstrap() }
            .refreshable { await model.loadDevices(force: true) }
        }
    }
}

private enum FirmwareFilter: String, CaseIterable, Identifiable {
    case signed
    case unsigned
    case all

    var id: String { rawValue }
    var title: String {
        switch self {
        case .signed: "开放"
        case .unsigned: "关闭"
        case .all: "全部"
        }
    }
}

struct DeviceDetailView: View {
    @EnvironmentObject private var model: AppModel
    let device: Device
    @State private var kind: FirmwareKind
    @State private var filter = FirmwareFilter.signed
    @State private var versionSearch = ""
    @State private var expandedID: String?

    init(device: Device) {
        self.device = device
        _kind = State(initialValue: device.availableSources.first ?? .ipsw)
    }

    private var kinds: [FirmwareKind] {
        device.availableSources.isEmpty ? FirmwareKind.allCases : device.availableSources
    }

    private var detail: Device? { model.detail(for: device, kind: kind) }

    private var firmware: [Firmware] {
        (detail?.firmwares ?? []).filter { item in
            let matchesFilter: Bool
            switch filter {
            case .signed: matchesFilter = item.signed
            case .unsigned: matchesFilter = !item.signed
            case .all: matchesFilter = true
            }
            return matchesFilter && (versionSearch.isEmpty || item.displayVersion.localizedCaseInsensitiveContains(versionSearch) || item.buildid.localizedCaseInsensitiveContains(versionSearch))
        }
    }

    private var latestSigned: Firmware? {
        detail?.firmwares?.filter(\.signed).max {
            VersionNumber($0.displayVersion) < VersionNumber($1.displayVersion)
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        DeviceSymbol(category: device.category, size: 58)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(device.name).font(.title2.bold())
                            Text(device.identifier).font(.subheadline.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                    if let latestSigned {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("最新开放签名").font(.caption).foregroundStyle(.secondary)
                                Text("\(latestSigned.displayVersion) · \(latestSigned.buildid)")
                                    .font(.headline)
                                    .foregroundStyle(.green)
                            }
                            Spacer()
                            SignedBadge(signed: true)
                        }
                    }
                    HStack {
                        if let board = device.boardconfig, !board.isEmpty {
                            Label(board, systemImage: "memorychip")
                        }
                        if let cpid = device.cpid {
                            Text("CPID \(String(cpid, radix: 16).uppercased())")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            Section {
                if kinds.count > 1 {
                    Picker("固件类型", selection: $kind) {
                        ForEach(kinds) { item in Text(item.title).tag(item) }
                    }
                    .pickerStyle(.segmented)
                }
                Picker("签名筛选", selection: $filter) {
                    ForEach(FirmwareFilter.allCases) { item in Text(item.title).tag(item) }
                }
                .pickerStyle(.segmented)
            }
            .listRowSeparator(.hidden)

            if model.isLoading(device, kind: kind) && detail == nil {
                Section { HStack { Spacer(); ProgressView("正在读取固件…"); Spacer() } }
            } else if detail == nil {
                Section {
                    ContentUnavailableView("暂无 \(kind.title) 数据", systemImage: "tray", description: Text("下拉重试，或切换到其他固件类型。"))
                }
            } else {
                Section {
                    ForEach(firmware) { item in
                        FirmwareCard(
                            device: device,
                            kind: kind,
                            firmware: item,
                            isExpanded: expandedID == item.id,
                            onToggle: { expandedID = expandedID == item.id ? nil : item.id }
                        )
                    }
                } header: {
                    Text("\(firmware.count) 个版本")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let date = model.detailDate(for: device, kind: kind) {
                            Text("数据时间：\(date.preciseDate)")
                        }
                        Text("下载前请核对设备标识和 Build。停止签名的固件不能通过常规方式恢复。")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(device.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $versionSearch, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索版本或 Build")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    model.toggleWatch(device)
                } label: {
                    Image(systemName: model.isWatched(device) ? "star.fill" : "star")
                }
                .accessibilityLabel(model.isWatched(device) ? "取消监控" : "监控此设备")
                Button {
                    Task { await model.loadDevice(device, kind: kind, force: true) }
                } label: {
                    if model.isLoading(device, kind: kind) { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                }
                .disabled(model.isLoading(device, kind: kind))
            }
        }
        .task(id: kind) { await model.loadDevice(device, kind: kind) }
        .refreshable { await model.loadDevice(device, kind: kind, force: true) }
    }
}

private struct FirmwareCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: DownloadManager
    let device: Device
    let kind: FirmwareKind
    let firmware: Firmware
    let isExpanded: Bool
    let onToggle: () -> Void

    private var comparisonItem: ComparedFirmware {
        ComparedFirmware(deviceID: device.identifier, deviceName: device.name, kind: kind, firmware: firmware)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onToggle) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(firmware.displayVersion).font(.title3.bold())
                            if let release = firmware.releaseLabel {
                                Text(release)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(.orange.opacity(0.12), in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                        }
                        Text("Build \(firmware.buildid) · \(firmware.formattedSize)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    SignedBadge(signed: firmware.signed)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                Button {
                    downloads.start(deviceName: device.name, kind: kind, firmware: firmware)
                } label: {
                    Label("下载", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    model.toggleComparison(comparisonItem)
                } label: {
                    Label(model.isCompared(comparisonItem) ? "已对比" : "对比", systemImage: model.isCompared(comparisonItem) ? "checkmark" : "rectangle.split.3x1")
                }
                .buttonStyle(.bordered)
                .tint(model.isCompared(comparisonItem) ? .green : .accentColor)

                Link(destination: firmware.url) {
                    Label("Safari", systemImage: "safari")
                }
                .buttonStyle(.bordered)
            }
            .font(.caption)

            if isExpanded {
                VStack(spacing: 10) {
                    DetailLine(title: "发布日期", value: firmware.releasedate?.firmwareDate ?? "未知")
                    DetailLine(title: "上传日期", value: firmware.uploaddate?.firmwareDate ?? "未知")
                    DetailLine(title: "文件大小", value: firmware.filesize.map { "\(firmware.formattedSize) · \($0) 字节" } ?? "未知")
                    if let prerequisite = firmware.prerequisiteversion, !prerequisite.isEmpty {
                        DetailLine(title: "前置版本", value: prerequisite)
                    }
                    if let prerequisite = firmware.prerequisitebuildid, !prerequisite.isEmpty {
                        DetailLine(title: "前置 Build", value: prerequisite)
                    }
                    if let sha256 = firmware.sha256sum {
                        DetailLine(title: "SHA-256", value: sha256, monospace: true, copyable: true)
                    }
                    if let sha1 = firmware.sha1sum {
                        DetailLine(title: "SHA-1", value: sha1, monospace: true, copyable: true)
                    }
                    if let md5 = firmware.md5sum {
                        DetailLine(title: "MD5", value: md5, monospace: true, copyable: true)
                    }
                    if firmware.sha256sum == nil && firmware.sha1sum == nil && firmware.md5sum == nil {
                        Label("此 OTA 数据源未提供校验哈希", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    DetailLine(title: "官方地址", value: firmware.url.absoluteString, monospace: true, copyable: true)
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 6)
    }
}
