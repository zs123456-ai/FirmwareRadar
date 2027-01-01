import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @State private var shareURL: IdentifiableURL?
    @State private var confirmDeleteAll = false

    private var activeCount: Int {
        downloads.items.filter { $0.state == .downloading }.count
    }

    private var resumableCount: Int {
        downloads.items.filter { $0.state == .paused || $0.state == .failed }.count
    }

    private var completedCount: Int {
        downloads.items.filter { $0.state == .completed }.count
    }

    /// 已完成且已知官方 SHA-256 的任务数量，用于批量校验。
    private var verifiableCount: Int {
        downloads.items.filter { $0.state == .completed && $0.expectedSHA256 != nil }.count
    }

    private static let speedFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// 所有进行中任务的速度之和，让用户知道整体下载占用。
    private var totalSpeed: Double {
        downloads.items
            .filter { $0.state == .downloading }
            .reduce(0) { $0 + (downloads.speed(for: $1.id) ?? 0) }
    }

    /// 已完成文件占用的磁盘空间。
    private var completedBytes: Int64 {
        downloads.items
            .filter { $0.state == .completed }
            .reduce(0) { $0 + $1.downloadedBytes }
    }

    var body: some View {
        NavigationStack {
            Group {
                if downloads.items.isEmpty {
                    ContentUnavailableView(
                        "还没有下载任务",
                        systemImage: "arrow.down.circle",
                        description: Text("在设备详情中选择固件下载。文件会保存在本机，并可分享给其他应用。")
                    )
                } else {
                    List {
                        Section {
                            summaryCard
                        }
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 10, trailing: 16))
                        .listRowBackground(Color.clear)

                        Section {
                            ForEach(downloads.items) { item in
                                DownloadRow(
                                    item: item,
                                    isVerifying: downloads.verifying.contains(item.id),
                                    result: downloads.verificationResults[item.id],
                                    onShare: { if let url = item.localURL { shareURL = IdentifiableURL(url: url) } }
                                )
                                .swipeActions(edge: .trailing) {
                                    Button("删除", role: .destructive) { downloads.remove(item) }
                                }
                                .contextMenu {
                                    if let sha = item.expectedSHA256 {
                                        Button {
                                            UIPasteboard.general.string = sha
                                            Haptics.success()
                                        } label: {
                                            Label("复制官方 SHA-256", systemImage: "doc.on.doc")
                                        }
                                    }
                                    Button {
                                        UIPasteboard.general.string = item.url.absoluteString
                                        Haptics.success()
                                    } label: {
                                        Label("复制下载地址", systemImage: "link")
                                    }
                                    if let url = item.localURL {
                                        Button {
                                            UIPasteboard.general.string = url.path
                                            Haptics.success()
                                        } label: {
                                            Label("复制文件路径", systemImage: "folder")
                                        }
                                    }
                                    if item.state == .completed, item.expectedSHA256 != nil {
                                        Button {
                                            downloads.verify(item)
                                        } label: {
                                            Label("重新校验文件", systemImage: "checkmark.shield")
                                        }
                                    }
                                }
                            }
                        } footer: {
                            Text("支持后台下载、暂停与恢复。固件可能超过 10 GB，请确保电量和存储空间充足；SHA-256 校验会需要一些时间。")
                        }
                    }
                }
            }
            .navigationTitle("下载中心")
            .toolbar {
                if !downloads.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                for item in downloads.items where item.state == .downloading {
                                    downloads.pause(item)
                                }
                            } label: {
                                Label("全部暂停", systemImage: "pause.circle")
                            }
                            .disabled(activeCount == 0)

                            Button {
                                for item in downloads.items where item.state == .paused || item.state == .failed {
                                    downloads.resume(item)
                                }
                            } label: {
                                Label("全部继续", systemImage: "play.circle")
                            }
                            .disabled(resumableCount == 0)

                            Button {
                                downloads.clearCompleted()
                            } label: {
                                Label("清除已完成", systemImage: "checkmark.circle.badge.xmark")
                            }
                            .disabled(completedCount == 0)

                            Button {
                                for item in downloads.items
                                where item.state == .completed && item.expectedSHA256 != nil {
                                    downloads.verify(item)
                                }
                            } label: {
                                Label("校验全部已完成", systemImage: "checkmark.shield")
                            }
                            .disabled(verifiableCount == 0 || !downloads.verifying.isEmpty)

                            Divider()

                            Button(role: .destructive) {
                                confirmDeleteAll = true
                            } label: {
                                Label("删除全部记录", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("批量操作")
                    }
                }
            }
            .firmwareSheet(item: $shareURL)
            .alert("下载提示", isPresented: alertPresented) {
                Button("好") { downloads.errorMessage = nil }
            } message: {
                Text(downloads.errorMessage ?? "")
            }
            .confirmationDialog("删除全部下载记录？", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("删除记录与本地文件", role: .destructive) {
                    for item in downloads.items {
                        downloads.remove(item)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只会删除本机的下载记录与文件，不影响 Apple 服务器上的固件。")
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                summaryMetric("\(activeCount)", title: "进行中", tint: .blue)
                summaryMetric("\(resumableCount)", title: "待继续", tint: .orange)
                summaryMetric("\(completedCount)", title: "已完成", tint: .green)
            }

            if totalSpeed > 1_024 {
                Label("总速度 \(Self.speedFormatter.string(fromByteCount: Int64(totalSpeed))) / 秒", systemImage: "speedometer")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if completedBytes > 0 {
                Label("已下载占用 \(Self.speedFormatter.string(fromByteCount: completedBytes))", systemImage: "internaldrive")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: 10) {
                Button {
                    for item in downloads.items where item.state == .downloading {
                        downloads.pause(item)
                    }
                } label: {
                    Label("全部暂停", systemImage: "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(activeCount == 0)

                Button {
                    for item in downloads.items where item.state == .paused || item.state == .failed {
                        downloads.resume(item)
                    }
                } label: {
                    Label("全部继续", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(resumableCount == 0)
            }
            .controlSize(.small)
            .font(.caption)
        }
        .cardSurface()
    }

    private func summaryMetric(_ value: String, title: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.title3.bold())
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var alertPresented: Binding<Bool> {
        Binding(get: { downloads.errorMessage != nil }, set: { if !$0 { downloads.errorMessage = nil } })
    }
}

private struct DownloadRow: View {
    @EnvironmentObject private var downloads: DownloadManager
    let item: DownloadItem
    let isVerifying: Bool
    let result: VerificationResult?
    let onShare: () -> Void

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private func formatted(_ bytes: Int64) -> String {
        Self.byteFormatter.string(fromByteCount: bytes)
    }

    private func formattedSpeed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0 else { return "—" }
        return Self.byteFormatter.string(fromByteCount: Int64(bytesPerSecond))
    }

    private func remainingText(speed: Double) -> String {
        let remaining = max(0, item.expectedBytes - item.downloadedBytes)
        guard speed > 1_024, remaining > 0 else { return "估算中" }
        let seconds = Double(remaining) / speed
        if seconds < 60 { return "剩余不到 1 分钟" }
        if seconds < 3_600 { return "剩余约 \(Int((seconds / 60).rounded())) 分钟" }
        return "剩余约 \(String(format: "%.1f", seconds / 3_600)) 小时"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: item.kind == .ipsw ? "shippingbox.fill" : "arrow.triangle.2.circlepath.circle.fill")
                    .font(.title3)
                    .foregroundStyle(item.kind == .ipsw ? .indigo : .teal)
                    .frame(width: 40, height: 40)
                    .background(
                        (item.kind == .ipsw ? Color.indigo : Color.teal).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.deviceName).font(.headline)
                    Text("\(item.kind.title) \(item.version) · \(item.build)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                statusLabel
            }

            if item.state == .downloading || item.state == .paused {
                ProgressView(value: item.progress)
                    .tint(item.state == .paused ? .secondary : .accentColor)
                HStack {
                    Text("\(formatted(item.downloadedBytes)) / \(formatted(item.expectedBytes))")
                    Spacer()
                    Text("\(Int(item.progress * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if item.state == .downloading, let speed = downloads.speed(for: item.id) {
                    HStack {
                        Label("\(formattedSpeed(speed)) / 秒", systemImage: "speedometer")
                        Spacer()
                        Text(remainingText(speed: speed))
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }

            if let error = item.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if isVerifying {
                Label("正在读取文件并计算 SHA-256…", systemImage: "lock.shield")
                    .font(.caption)
            } else if let result {
                Label(result.matches ? "SHA-256 校验通过" : "校验不一致，请删除后重新下载", systemImage: result.matches ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(result.matches ? .green : .red)
                Text(result.actualSHA256)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            HStack {
                switch item.state {
                case .downloading:
                    Button { downloads.pause(item) } label: { Label("暂停", systemImage: "pause.fill") }
                case .paused, .failed:
                    Button { downloads.resume(item) } label: { Label("继续", systemImage: "play.fill") }
                case .completed:
                    Button(action: onShare) { Label("分享文件", systemImage: "square.and.arrow.up") }
                    if item.expectedSHA256 != nil {
                        Button { downloads.verify(item) } label: { Label("校验", systemImage: "checkmark.shield") }
                            .disabled(isVerifying)
                    }
                    if result?.matches == false {
                        Button(role: .destructive) {
                            downloads.remove(item)
                        } label: {
                            Label("删除文件", systemImage: "trash")
                        }
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.caption)
        }
        .padding(.vertical, 6)
    }

    private var statusLabel: some View {
        let title: String
        let color: Color
        switch item.state {
        case .downloading:
            title = "下载中"
            color = .blue
        case .paused:
            title = "已暂停"
            color = .secondary
        case .completed:
            title = "已完成"
            color = .green
        case .failed:
            title = "失败"
            color = .red
        }
        return Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
            .foregroundStyle(color)
    }
}
