import SwiftUI

struct CompareView: View {
    @EnvironmentObject private var model: AppModel
    @State private var shareURL: IdentifiableURL?
    @State private var exportError: String?

    private let valueWidth: CGFloat = 190

    var body: some View {
        NavigationStack {
            Group {
                if model.comparison.isEmpty {
                    ContentUnavailableView(
                        "选择最多 3 个版本",
                        systemImage: "rectangle.split.3x1.fill",
                        description: Text("进入设备详情，点击固件下方的“对比”。这里会并排展示签名、体积、日期、哈希与下载地址。")
                    )
                } else {
                    List {
                        Section {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: summaryIcon)
                                    .font(.title3)
                                    .foregroundStyle(summaryTint)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(summaryTitle)
                                        .font(.subheadline.weight(.semibold))
                                    Text(summaryNote)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                        }

                        Section("已选版本") {
                            ForEach(model.comparison) { item in
                                if let device = model.devices.first(where: { $0.identifier == item.deviceID }) {
                                    NavigationLink {
                                        DeviceDetailView(device: device)
                                    } label: {
                                        comparisonRow(item)
                                    }
                                } else {
                                    comparisonRow(item)
                                }
                            }
                            .onDelete(perform: model.removeComparison)
                        }

                        Section("参数对比") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 16) {
                                    GridRow {
                                        Text("项目").font(.caption.bold()).foregroundStyle(.secondary)
                                        ForEach(model.comparison) { item in
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(item.firmware.displayVersion).font(.headline)
                                                Text(item.deviceName).font(.caption).foregroundStyle(.secondary)
                                            }
                                            .frame(width: valueWidth, alignment: .leading)
                                        }
                                    }
                                    textRow("设备标识") { $0.deviceID }
                                    textRow("固件类型") { $0.kind.title }
                                    textRow("Build") { $0.firmware.buildid }
                                    GridRow {
                                        Text("签名状态").font(.caption).foregroundStyle(.secondary)
                                        ForEach(model.comparison) { item in
                                            SignedBadge(signed: item.firmware.signed)
                                                .frame(width: valueWidth, alignment: .leading)
                                        }
                                    }
                                    textRow("发布日期") { $0.firmware.releasedate?.firmwareDate ?? "未知" }
                                    textRow("文件大小") { $0.firmware.formattedSize }
                                    textRow("与最小体积差", value: sizeDelta)
                                    textRow("SHA-256", monospace: true) { $0.firmware.sha256sum ?? "未提供" }
                                    GridRow {
                                        Text("下载").font(.caption).foregroundStyle(.secondary)
                                        ForEach(model.comparison) { item in
                                            Link("Apple CDN", destination: item.firmware.url)
                                                .frame(width: valueWidth, alignment: .leading)
                                        }
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                        }

                        Section {
                            Button {
                                exportComparison()
                            } label: {
                                Label("导出 CSV 对比表", systemImage: "tablecells.badge.ellipsis")
                            }
                        } footer: {
                            Text("CSV 使用 UTF-8 编码，可用 Excel、Numbers 或其他表格工具打开。")
                        }
                    }
                }
            }
            .navigationTitle("固件对比")
            .task { await model.bootstrap() }
            .toolbar {
                if !model.comparison.isEmpty {
                    Button("清空") { model.clearComparison() }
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

    private func comparisonRow(_ item: ComparedFirmware) -> some View {
        HStack {
            Image(systemName: item.kind == .ipsw ? "shippingbox" : "arrow.triangle.2.circlepath")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.deviceName).font(.headline)
                Text("\(item.kind.title) \(item.firmware.displayVersion) · \(item.firmware.buildid)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            SignedBadge(signed: item.firmware.signed)
        }
    }

    private var signedCount: Int {
        model.comparison.filter(\.firmware.signed).count
    }

    private var summaryIcon: String {
        if signedCount == model.comparison.count { return "checkmark.seal.fill" }
        if signedCount == 0 { return "xmark.seal.fill" }
        return "exclamationmark.triangle.fill"
    }

    private var summaryTint: Color {
        if signedCount == model.comparison.count { return .green }
        if signedCount == 0 { return .secondary }
        return .orange
    }

    private var summaryTitle: String {
        "\(model.comparison.count) 个版本中 \(signedCount) 个仍可签名"
    }

    private var summaryNote: String {
        if signedCount == model.comparison.count {
            return "所选版本当前均开放签名，可按常规方式恢复。"
        }
        if signedCount == 0 {
            return "所选版本均已停止签名，只能作为资料参考。"
        }
        return "存在停止签名的版本，恢复前请确认目标 Build。"
    }

    @ViewBuilder
    private func textRow(_ title: String, monospace: Bool = false, value: @escaping (ComparedFirmware) -> String) -> some View {
        GridRow {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(model.comparison) { item in
                Text(value(item))
                    .font(monospace ? Font.caption.monospaced() : Font.caption)
                    .textSelection(.enabled)
                    .frame(width: valueWidth, alignment: .leading)
            }
        }
    }

    private func sizeDelta(for item: ComparedFirmware) -> String {
        guard let size = item.firmware.filesize else { return "未知" }
        let sizes = model.comparison.compactMap { $0.firmware.filesize }
        guard let minimum = sizes.min() else { return "未知" }
        let difference = size - minimum
        if difference == 0 { return "基准" }
        return "+" + ByteCountFormatter.string(fromByteCount: difference, countStyle: .file)
    }

    private func exportComparison() {
        do {
            shareURL = IdentifiableURL(url: try ExportCenter.comparisonCSV(model.comparison))
        } catch {
            exportError = error.localizedDescription
        }
    }
}
