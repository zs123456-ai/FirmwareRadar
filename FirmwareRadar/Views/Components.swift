import SwiftUI

struct SignedBadge: View {
    let signed: Bool

    var body: some View {
        Label(signed ? "开放签名" : "停止签名", systemImage: signed ? "checkmark.seal.fill" : "xmark.seal.fill")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background((signed ? Color.green : Color.secondary).opacity(0.12), in: Capsule())
            .foregroundStyle(signed ? .green : .secondary)
    }
}

struct DeviceSymbol: View {
    let category: DeviceCategory
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: category.systemImage)
            .font(.system(size: size * 0.45, weight: .medium))
            .frame(width: size, height: size)
            .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .foregroundStyle(.tint)
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    var color: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(color)
            Text(value)
                .font(.title2.bold())
                .contentTransition(.numericText())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct OfflineBanner: View {
    let date: Date?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("正在使用离线数据")
                if let date {
                    Text("缓存于 \(date.preciseDate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: "wifi.slash")
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.orange)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct DetailLine: View {
    let title: String
    let value: String
    var monospace = false
    var copyable = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Group {
                if monospace {
                    Text(value).font(.caption.monospaced())
                } else {
                    Text(value)
                }
            }
            .multilineTextAlignment(.trailing)
            .textSelection(.enabled)
            if copyable {
                Button {
                    UIPasteboard.general.string = value
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("复制\(title)")
            }
        }
        .font(.subheadline)
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            Spacer()
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
