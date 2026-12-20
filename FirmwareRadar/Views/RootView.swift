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
    }

    @ViewBuilder
    private var content: some View {
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                List(selection: $selectedSidebar) {
                    ForEach(AppSection.allCases) { section in
                        Label(section.title, systemImage: section.systemImage).tag(section)
                    }
                }
                .navigationTitle("固件雷达")
            } detail: {
                sectionView(selectedSidebar ?? .dashboard)
            }
        } else {
            TabView(selection: $selectedTab) {
                ForEach(AppSection.allCases) { section in
                    sectionView(section)
                        .tabItem { Label(section.title, systemImage: section.systemImage) }
                        .tag(section)
                }
            }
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
