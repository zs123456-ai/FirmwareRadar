import SwiftUI

// MARK: - 设备库

private enum DeviceSort: String, CaseIterable, Identifiable {
    case name
    case identifier
    case watched

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: "按名称"
        case .identifier: "按标识"
        case .watched: "监控优先"
        }
    }

    var systemImage: String {
        switch self {
        case .name: "textformat.abc"
        case .identifier: "number"
        case .watched: "star.fill"
        }
    }
}

/// 固件类型筛选：只保留提供对应目录（IPSW / OTA）的设备。
private enum SourceFilter: String, CaseIterable, Identifiable {
    case all
    case ipsw
    case ota

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部类型"
        case .ipsw: "仅 IPSW"
        case .ota: "仅 OTA"
        }
    }

    var kind: FirmwareKind? {
        switch self {
        case .all: nil
        case .ipsw: .ipsw
        case .ota: .ota
        }
    }
}

struct DeviceLibraryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var debouncedSearch = ""
    @State private var category = DeviceCategory.all
    /// 排序方式、固件类型与「我的监控」筛选跟随用户选择保存，下次进入无需重设。
    @AppStorage("deviceLibrary.sort") private var sort = DeviceSort.name
    @AppStorage("deviceLibrary.watchedOnly") private var watchedOnly = false
    @AppStorage("deviceLibrary.source") private var sourceFilter = SourceFilter.all

    private var categories: [DeviceCategory] {
        [.all] + DeviceCategory.allCases.dropFirst().filter { item in
            model.devices.contains { $0.category == item }
        }
    }

    private var filtered: [Device] {
        let watchedIDs = Set(model.watched.map(\.id))
        let keyword = debouncedSearch
        let kind = sourceFilter.kind
        let base = model.devices.filter { device in
            (category == .all || device.category == category)
            && (kind.map { device.availableSources.contains($0) } ?? true)
            && (!watchedOnly || watchedIDs.contains(device.identifier))
            && (keyword.isEmpty
                || device.name.localizedCaseInsensitiveContains(keyword)
                || device.identifier.localizedCaseInsensitiveContains(keyword))
        }

        switch sort {
        case .name:
            return base.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .identifier:
            return base.sorted { $0.identifier.localizedStandardCompare($1.identifier) == .orderedAscending }
        case .watched:
            return base.sorted { lhs, rhs in
                let left = watchedIDs.contains(lhs.identifier)
                let right = watchedIDs.contains(rhs.identifier)
                if left != right { return left }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }

    var body: some View {
        let results = filtered

        NavigationStack {
            VStack(spacing: 0) {
                filterBar

                List {
                    if model.isOffline {
                        Section {
                            OfflineBanner(date: model.lastUpdated) {
                                Task { await model.loadDevices(force: true) }
                            }
                            .listRowInsets(EdgeInsets())
                        }
                    }

                    Section {
                        ForEach(results) { device in
                            DeviceRow(device: device)
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        model.toggleWatch(device)
                                    } label: {
                                        Label(
                                            model.isWatched(device) ? "取消监控" : "加入监控",
                                            systemImage: model.isWatched(device) ? "star.slash" : "star"
                                        )
                                    }
                                    .tint(.orange)
                                }
                        }
                    } footer: {
                        Text("\(results.count) 台设备 · 左右滑动可快速加入或取消监控")
                    }
                }
                .listStyle(.insetGrouped)
                .scrollDismissesKeyboard(.immediately)
                .overlay {
                    if model.devices.isEmpty && model.isLoadingCatalog {
                        skeletonList
                    } else if model.devices.isEmpty {
                        ContentUnavailableView {
                            Label("暂时无法载入设备目录", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text("检查网络连接后重试，已有缓存时仍可离线浏览。")
                        } actions: {
                            Button("重试") {
                                Haptics.tap()
                                Task { await model.loadDevices(force: true) }
                            }
                            .adaptiveProminentButton()
                        }
                    } else if results.isEmpty && !model.devices.isEmpty {
                        if debouncedSearch.isEmpty {
                            ContentUnavailableView(
                                "没有符合筛选条件的设备",
                                systemImage: "line.3.horizontal.decrease.circle",
                                description: Text("调整固件类型、分类或监控筛选后再试。")
                            )
                        } else {
                            ContentUnavailableView.search(text: debouncedSearch)
                        }
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("设备库")
            .searchable(text: $search, prompt: "搜索名称或设备标识")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("排序方式", selection: $sort) {
                            ForEach(DeviceSort.allCases) { item in
                                Label(item.title, systemImage: item.systemImage).tag(item)
                            }
                        }

                        Picker("固件类型", selection: $sourceFilter) {
                            ForEach(SourceFilter.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                    }
                    .accessibilityLabel("排序与筛选")
                }
            }
            .task { await model.bootstrap() }
            .task(id: search) {
                if search.isEmpty {
                    debouncedSearch = ""
                    return
                }
                try? await Task.sleep(nanoseconds: 220_000_000)
                if !Task.isCancelled { debouncedSearch = search }
            }
            .refreshable { await model.loadDevices(force: true) }
        }
    }

    private var skeletonList: some View {
        List {
            Section {
                ForEach(0..<7, id: \.self) { _ in
                    SkeletonDeviceRow()
                }
            }
        }
        .listStyle(.insetGrouped)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "我的监控",
                    count: model.watched.count,
                    systemImage: "star.fill",
                    isSelected: watchedOnly
                ) {
                    withAnimation(.snappy) { watchedOnly.toggle() }
                }

                Divider().frame(height: 22)

                ForEach(categories) { item in
                    FilterChip(
                        title: item.title,
                        systemImage: item.systemImage,
                        isSelected: category == item
                    ) {
                        withAnimation(.snappy) { category = item }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(.systemGroupedBackground))
    }
}

private struct DeviceRow: View {
    @EnvironmentObject private var model: AppModel
    let device: Device

    private var isWatched: Bool { model.isWatched(device) }

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                DeviceDetailView(device: device)
            } label: {
                HStack(spacing: 12) {
                    DeviceSymbol(category: device.category, size: 44)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(device.name)
                                .font(.headline)
                            if device.identifier == model.currentDeviceIdentifier {
                                Text("本机")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                            if isWatched {
                                Image(systemName: "bell.badge.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Text(device.identifier)
                            .font(.caption2.monospaced())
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
                Haptics.tap()
                withAnimation(.snappy) { model.toggleWatch(device) }
            } label: {
                Image(systemName: isWatched ? "star.fill" : "star")
                    .font(.subheadline)
                    .foregroundStyle(isWatched ? .yellow : .secondary)
                    .frame(width: 34, height: 34)
                    .background(.quaternary.opacity(isWatched ? 0.6 : 0), in: Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isWatched ? "取消监控" : "监控此设备")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button {
                UIPasteboard.general.string = device.identifier
                Haptics.success()
            } label: {
                Label("复制设备标识", systemImage: "doc.on.doc")
            }
            Button {
                Haptics.tap()
                withAnimation(.snappy) { model.toggleWatch(device) }
            } label: {
                Label(
                    isWatched ? "取消监控" : "加入监控",
                    systemImage: isWatched ? "star.slash" : "star"
                )
            }
        }
    }
}

// MARK: - 设备详情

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
    @State private var debouncedVersionSearch = ""
    @State private var expandedID: String?
    @State private var expandedGroups: Set<String> = []
    @State private var preparedGroups = false

    init(device: Device) {
        self.device = device
        _kind = State(initialValue: device.availableSources.first ?? .ipsw)
    }

    private var kinds: [FirmwareKind] {
        device.availableSources.isEmpty ? FirmwareKind.allCases : device.availableSources
    }

    private var detail: Device? { model.detail(for: device, kind: kind) }

    private func visible(_ index: FirmwareIndex) -> [Firmware] {
        let keyword = debouncedVersionSearch
        if filter == .all && keyword.isEmpty { return index.sorted }

        return index.sorted.filter { item in
            let matchesFilter: Bool
            switch filter {
            case .signed: matchesFilter = item.signed
            case .unsigned: matchesFilter = !item.signed
            case .all: matchesFilter = true
            }
            return matchesFilter
            && (keyword.isEmpty
                || item.displayVersion.localizedCaseInsensitiveContains(keyword)
                || item.buildid.localizedCaseInsensitiveContains(keyword))
        }
    }

    private func makeGroups(_ items: [Firmware]) -> [FirmwareGroup] {
        var order: [String] = []
        var buckets: [String: [Firmware]] = [:]
        var signedCounts: [String: Int] = [:]
        for item in items {
            let major = String(item.displayVersion.split(separator: ".").first ?? "其他")
            if buckets[major] == nil {
                order.append(major)
                buckets[major] = []
            }
            buckets[major]?.append(item)
            if item.signed { signedCounts[major, default: 0] += 1 }
        }
        return order.map { major in
            FirmwareGroup(
                key: major,
                title: kind == .ipsw ? "iOS \(major)" : "OTA \(major)",
                items: buckets[major] ?? [],
                signedCount: signedCounts[major] ?? 0
            )
        }
    }

    private func prepareGroupsIfNeeded(_ index: FirmwareIndex? = nil) {
        guard !preparedGroups else { return }
        let groups = makeGroups(visible(index ?? model.firmwareIndex(for: device, kind: kind)))
        guard !groups.isEmpty else { return }
        preparedGroups = true
        var initial = Set(groups.prefix(1).map(\.key))
        initial.formUnion(groups.filter { $0.signedCount > 0 }.map(\.key))
        expandedGroups = initial
    }

    private func expansionBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { !debouncedVersionSearch.isEmpty || expandedGroups.contains(key) },
            set: { isExpanded in
                if isExpanded {
                    expandedGroups.insert(key)
                } else {
                    expandedGroups.remove(key)
                }
            }
        )
    }

    private func groupLabel(_ group: FirmwareGroup) -> some View {
        HStack(spacing: 8) {
            Text(group.title)
                .font(.subheadline.weight(.semibold))
            if group.signedCount > 0 {
                Text("\(group.signedCount) 可签")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.green.opacity(0.14), in: Capsule())
                    .foregroundStyle(.green)
            }
            Spacer(minLength: 6)
            Text("\(group.items.count) 个")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    var body: some View {
        let index = model.firmwareIndex(for: device, kind: kind)
        let visibleFirmware = visible(index)
        let groupedFirmware = makeGroups(visibleFirmware)
        let currentBuild = device.identifier == model.currentDeviceIdentifier ? model.currentBuildNumber : nil

        List {
            Section {
                header(index: index)
                    .padding(.vertical, 6)
            }

            Section {
                if kinds.count > 1 {
                    horizontalChips {
                        ForEach(kinds) { item in
                            FilterChip(
                                title: item.title,
                                isSelected: kind == item
                            ) {
                                withAnimation(.snappy) { kind = item }
                            }
                        }
                    }
                }

                horizontalChips {
                    FilterChip(title: "开放", count: index.signedCount, isSelected: filter == .signed) {
                        withAnimation(.snappy) { filter = .signed }
                    }
                    FilterChip(
                        title: "关闭",
                        count: index.closedCount,
                        isSelected: filter == .unsigned
                    ) {
                        withAnimation(.snappy) { filter = .unsigned }
                    }
                    FilterChip(title: "全部", count: index.sorted.count, isSelected: filter == .all) {
                        withAnimation(.snappy) { filter = .all }
                    }
                }
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)

            if model.isLoading(device, kind: kind) && detail == nil {
                Section {
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonFirmwareCard()
                    }
                }
            } else if detail == nil {
                Section {
                    ContentUnavailableView(
                        "暂无 \(kind.title) 数据",
                        systemImage: "tray",
                        description: Text("下拉重试，或切换到其他固件类型。")
                    )
                }
            } else if visibleFirmware.isEmpty {
                Section {
                    ContentUnavailableView(
                        "没有匹配的版本",
                        systemImage: "magnifyingglass",
                        description: Text("调整筛选条件，或清空搜索关键词。")
                    )
                }
            } else {
                Section {
                    ForEach(groupedFirmware) { group in
                        DisclosureGroup(isExpanded: expansionBinding(group.key)) {
                            ForEach(group.items) { item in
                                FirmwareCard(
                                    device: device,
                                    kind: kind,
                                    firmware: item,
                                    isLatest: item.id == index.latestSigned?.id,
                                    isCurrent: currentBuild.map { $0 == item.buildid } ?? false,
                                    isExpanded: expandedID == item.id,
                                    onToggle: { expandedID = expandedID == item.id ? nil : item.id }
                                )
                            }
                        } label: {
                            groupLabel(group)
                        }
                    }
                } header: {
                    Text("\(visibleFirmware.count) 个版本 · \(groupedFirmware.count) 个大版本")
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
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(device.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $versionSearch,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "搜索版本或 Build"
        )
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    withAnimation(.snappy) { model.toggleWatch(device) }
                } label: {
                    Image(systemName: model.isWatched(device) ? "star.fill" : "star")
                        .foregroundStyle(model.isWatched(device) ? .yellow : .accentColor)
                }
                .accessibilityLabel(model.isWatched(device) ? "取消监控" : "监控此设备")

                Menu {
                    Button("展开全部") {
                        withAnimation(.snappy) { expandedGroups = Set(groupedFirmware.map(\.key)) }
                    }
                    Button("收起全部") {
                        withAnimation(.snappy) { expandedGroups.removeAll() }
                    }
                } label: {
                    Image(systemName: "rectangle.expand.vertical")
                }
                .accessibilityLabel("分组显示方式")

                Button {
                    Task { await model.loadDevice(device, kind: kind, force: true) }
                } label: {
                    if model.isLoading(device, kind: kind) {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(model.isLoading(device, kind: kind))
            }
        }
        .task(id: kind) {
            preparedGroups = false
            await model.loadDevice(device, kind: kind)
            prepareGroupsIfNeeded()
        }
        .onChange(of: index.sorted.count) { _, _ in prepareGroupsIfNeeded() }
        .task(id: versionSearch) {
            if versionSearch.isEmpty {
                debouncedVersionSearch = ""
                return
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            if !Task.isCancelled { debouncedVersionSearch = versionSearch }
        }
        .refreshable { await model.loadDevice(device, kind: kind, force: true) }
    }

    private func horizontalChips<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                content()
            }
            .padding(.vertical, 2)
        }
    }

    private func header(index: FirmwareIndex) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                DeviceSymbol(category: device.category, size: 60)

                VStack(alignment: .leading, spacing: 6) {
                    Text(device.name)
                        .font(.title2.bold())
                    Text(device.identifier)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        ForEach(device.availableSources) { item in
                            Text(item.title)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            if let latestSigned = index.latestSigned {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("最新开放签名")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("\(latestSigned.displayVersion) · \(latestSigned.buildid)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                    Spacer(minLength: 8)
                    SignedBadge(signed: true, compact: true)
                }
                .padding(12)
                .innerGlass(radius: 12, tint: .green)
            } else if detail != nil {
                HStack(spacing: 8) {
                    Image(systemName: "xmark.seal")
                        .foregroundStyle(.secondary)
                    Text("当前没有开放签名的版本")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .innerGlass(radius: 12)
            }

            HStack(spacing: 14) {
                if let board = device.boardconfig, !board.isEmpty {
                    Label(board, systemImage: "memorychip")
                }
                if let platform = device.platform, !platform.isEmpty {
                    Label(platform, systemImage: "cpu")
                }
                if let cpid = device.cpid {
                    Label("CPID \(String(cpid, radix: 16).uppercased())", systemImage: "number")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

private struct FirmwareGroup: Identifiable {
    let key: String
    let title: String
    let items: [Firmware]
    let signedCount: Int

    var id: String { key }
}

private struct FirmwareCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: DownloadManager
    let device: Device
    let kind: FirmwareKind
    let firmware: Firmware
    let isLatest: Bool
    let isCurrent: Bool
    let isExpanded: Bool
    let onToggle: () -> Void

    private var comparisonItem: ComparedFirmware {
        ComparedFirmware(deviceID: device.identifier, deviceName: device.name, kind: kind, firmware: firmware)
    }

    /// 该固件在本机的下载状态，用于把「下载」按钮变成进度或已下载提示。
    private var downloadItem: DownloadItem? {
        let expectedID = "\(kind.rawValue)|\(firmware.id)"
        return downloads.items.first { $0.id == expectedID }
    }

    @ViewBuilder
    private func downloadAction(_ item: DownloadItem?) -> some View {
        if let item {
            switch item.state {
            case .completed:
                Label("已下载", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.green.opacity(0.12), in: Capsule())
            case .downloading:
                Button {
                    downloads.pause(item)
                } label: {
                    Label("下载中 \(Int((item.progress * 100).rounded()))%", systemImage: "pause.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.blue)
            case .paused, .failed:
                Button {
                    Haptics.tap()
                    downloads.resume(item)
                } label: {
                    Label("继续下载", systemImage: "play.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.orange)
            }
        } else {
            Button {
                Haptics.tap()
                downloads.start(deviceName: device.name, kind: kind, firmware: firmware)
            } label: {
                Label("下载", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    var body: some View {
        let isCompared = model.isCompared(comparisonItem)
        let download = downloadItem

        return HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(firmware.signed ? Color.green : Color.secondary.opacity(0.3))
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 12) {
                Button(action: onToggle) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(firmware.displayVersion)
                                    .font(.title3.bold())
                                if isLatest {
                                    Text("最新")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(.green.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                                if isCurrent {
                                    Text("本机")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(.blue.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.blue)
                                }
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
                        Spacer(minLength: 6)
                        SignedBadge(signed: firmware.signed, compact: true)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    downloadAction(download)

                    Button {
                        Haptics.tap()
                        model.toggleComparison(comparisonItem)
                    } label: {
                        Label(
                            isCompared ? "已对比" : "对比",
                            systemImage: isCompared ? "checkmark" : "rectangle.split.3x1"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(isCompared ? .green : .accentColor)

                    Link(destination: firmware.url) {
                        Label("Safari", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .font(.caption)

                if isExpanded {
                    VStack(spacing: 10) {
                        DetailLine(title: "发布日期", value: firmware.releasedate?.firmwareDate ?? "未知")
                        DetailLine(title: "上传日期", value: firmware.uploaddate?.firmwareDate ?? "未知")
                        DetailLine(
                            title: "文件大小",
                            value: firmware.filesize.map { "\(firmware.formattedSize) · \($0) 字节" } ?? "未知"
                        )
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
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .padding(.vertical, 6)
        .animation(.snappy(duration: 0.22), value: isExpanded)
    }
}
