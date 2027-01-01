import SwiftUI

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case dashboard
    case devices
    case compare
    case downloads
    case monitor

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dashboard: "概览"
        case .devices: "设备库"
        case .compare: "对比"
        case .downloads: "下载"
        case .monitor: "监控"
        }
    }
    var systemImage: String {
        switch self {
        case .dashboard: "dot.radiowaves.left.and.right"
        case .devices: "square.grid.2x2"
        case .compare: "rectangle.split.3x1"
        case .downloads: "arrow.down.circle"
        case .monitor: "bell.badge"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedTab = AppSection.dashboard
    @State private var selectedSidebar: AppSection? = .dashboard

    var body: some View {
        content
            .alert("固件雷达", isPresented: messagePresented) {
                Button("好") {
                    model.errorMessage = nil
                    model.infoMessage = nil
                }
            } message: {
                Text(model.errorMessage ?? model.infoMessage ?? "")
            }
            .sheet(item: $model.pendingDevice) { device in
                NavigationStack {
                    DeviceDetailView(device: device)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { model.pendingDevice = nil }
                            }
                        }
                }
            }
            .onChange(of: model.requestedSection) { _, section in
                guard let section else { return }
                selectedTab = section
                selectedSidebar = section
                model.requestedSection = nil
            }
    }

    @ViewBuilder
    private var content: some View {
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                List(selection: $selectedSidebar) {
                    Section("固件") {
                        ForEach([AppSection.dashboard, .devices, .compare]) { section in
                            sidebarRow(section)
                        }
                    }
                    Section("追踪") {
                        ForEach([AppSection.downloads, .monitor]) { section in
                            sidebarRow(section)
                        }
                    }
                }
                .navigationTitle("固件雷达")
                .navigationSplitViewColumnWidth(min: 220, ideal: 240)
            } detail: {
                sectionView(selectedSidebar ?? .dashboard)
            }
        } else {
            phoneTabs
        }
    }

    /// 手机布局：iOS 26 交给系统渲染液态玻璃标签栏，旧系统保留半透明材质。
    @ViewBuilder
    private var phoneTabs: some View {
        if #available(iOS 26.0, *) {
            TabView(selection: $selectedTab) { tabItems }
                .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            TabView(selection: $selectedTab) { tabItems }
                .toolbarBackground(.visible, for: .tabBar)
                .toolbarBackground(.ultraThinMaterial, for: .tabBar)
        }
    }

    private var tabItems: some View {
        ForEach(AppSection.allCases) { section in
            sectionView(section)
                .tabItem { Label(section.title, systemImage: section.systemImage) }
                .tag(section)
                .badge(badgeCount(for: section))
        }
    }

    private func sidebarRow(_ section: AppSection) -> some View {
        Label(section.title, systemImage: section.systemImage)
            .badge(badgeCount(for: section))
            .tag(section)
    }

    private func badgeCount(for section: AppSection) -> Int {
        switch section {
        case .compare:
            model.comparison.count
        case .downloads:
            downloads.items.filter { $0.state == .downloading || $0.state == .paused }.count
        default:
            0
        }
    }

    @ViewBuilder
    private func sectionView(_ section: AppSection) -> some View {
        switch section {
        case .dashboard: DashboardView()
        case .devices: DeviceLibraryView()
        case .compare: CompareView()
        case .downloads: DownloadsView()
        case .monitor: MonitorView()
        }
    }

    private var messagePresented: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil || model.infoMessage != nil },
            set: { visible in
                if !visible {
                    model.errorMessage = nil
                    model.infoMessage = nil
                }
            }
        )
    }
}
