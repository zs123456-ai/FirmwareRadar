import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @State private var shareURL: IdentifiableURL?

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
                            }
                        } footer: {
                            Text("支持后台下载、暂停与恢复。固件可能超过 10 GB，请确保电量和存储空间充足；SHA-256 校验会需要一些时间。")
                        }
                    }
                }
            }
            .navigationTitle("下载中心")
            .toolbar {
                if downloads.items.contains(where: { $0.state == .completed }) {
                    Button("清除已下载") { downloads.clearCompleted() }
                }
            }
            .firmwareSheet(item: $shareURL)
            .alert("下载提示", isPresented: alertPresented) {
                Button("好") { downloads.errorMessage = nil }
            } message: {
                Text(downloads.errorMessage ?? "")
            }
        }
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
                    Text("\(ByteCountFormatter.string(fromByteCount: item.downloadedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: item.expectedBytes, countStyle: .file))")
                    Spacer()
                    Text("\(Int(item.progress * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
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
