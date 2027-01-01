import SwiftUI
import UserNotifications

struct SignedBadge: View {
    let signed: Bool
    var compact = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: signed ? "checkmark.seal.fill" : "xmark.seal.fill")
                .font(.system(size: compact ? 9 : 10, weight: .bold))
            Text(signed ? "开放签名" : "停止签名")
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 3 : 5)
        .background((signed ? Color.green : Color.secondary).opacity(signed ? 0.14 : 0.10), in: Capsule())
        .foregroundStyle(signed ? Color.green : Color.secondary)
        .accessibilityLabel(signed ? "当前开放签名" : "已停止签名")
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
    var onRetry: (() -> Void)?

    var body: some View {
        Button {
            onRetry?()
        } label: {
            HStack(spacing: 10) {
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
                Spacer(minLength: 8)
                if onRetry != nil {
                    Text("重试")
                        .font(.caption.weight(.semibold))
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(onRetry == nil)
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
                    Haptics.success()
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

// MARK: - 视觉规范

enum Layout {
    static let cardRadius: CGFloat = 20
    static let innerRadius: CGFloat = 14
    static let pageSpacing: CGFloat = 20
}

/// 轻量触感反馈。
enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// 骨架占位块，用于加载中的列表与卡片，替代纯转圈提示。
struct SkeletonBlock: View {
    var cornerRadius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .overlay {
                LinearGradient(
                    colors: [.white.opacity(0), .white.opacity(0.16), .white.opacity(0)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .mask(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
    }
}

/// 设备列表的骨架行。
struct SkeletonDeviceRow: View {
    var body: some View {
        HStack(spacing: 12) {
            SkeletonBlock(cornerRadius: 12)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 7) {
                SkeletonBlock(cornerRadius: 5)
                    .frame(height: 13)
                    .frame(maxWidth: 150)
                SkeletonBlock(cornerRadius: 4)
                    .frame(height: 10)
                    .frame(maxWidth: 110)
                SkeletonBlock(cornerRadius: 4)
                    .frame(height: 10)
                    .frame(maxWidth: 70)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }
}

/// 固件卡片的骨架行。
struct SkeletonFirmwareCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SkeletonBlock(cornerRadius: 5)
                    .frame(width: 72, height: 18)
                SkeletonBlock(cornerRadius: 8)
                    .frame(width: 44, height: 16)
                Spacer()
                SkeletonBlock(cornerRadius: 9)
                    .frame(width: 62, height: 18)
            }
            SkeletonBlock(cornerRadius: 4)
                .frame(height: 11)
                .frame(maxWidth: 200)
            HStack(spacing: 8) {
                SkeletonBlock(cornerRadius: 8).frame(width: 64, height: 26)
                SkeletonBlock(cornerRadius: 8).frame(width: 56, height: 26)
                SkeletonBlock(cornerRadius: 8).frame(width: 60, height: 26)
            }
        }
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }
}

/// 液态玻璃底层：材质模糊 + 顶部高光 + 渐变描边，兼容 iOS 17 起。
struct GlassLayer: View {
    var radius: CGFloat = Layout.cardRadius
    var tint: Color? = nil

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.ultraThinMaterial)

            if let tint {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(tint.opacity(0.16))
            }

            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.22), location: 0),
                            .init(color: .white.opacity(0.05), location: 0.32),
                            .init(color: .white.opacity(0), location: 0.6),
                            .init(color: .black.opacity(0.05), location: 1)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.10), .white.opacity(0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }
}

/// 小面积玻璃面板：iOS 26 起使用系统液态玻璃，旧系统沿用自绘玻璃。
struct InnerGlass: ViewModifier {
    var radius: CGFloat = Layout.innerRadius
    var tint: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                tint.map { Glass.regular.tint($0) } ?? .regular,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
        } else {
            content
                .background { GlassLayer(radius: radius, tint: tint) }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }
}

struct CardSurface: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                // iOS 26 起交由系统的液态玻璃渲染，跟随背景与环境光变化。
                content
                    .padding(padding)
                    .glassEffect(
                        .regular,
                        in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                    )
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.08), radius: 12, y: 5)
            } else {
                content
                    .padding(padding)
                    .background { GlassLayer() }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.10), radius: 16, y: 6)
            }
        }
    }
}

extension View {
    func cardSurface(padding: CGFloat = 16) -> some View {
        modifier(CardSurface(padding: padding))
    }

    func innerGlass(radius: CGFloat = Layout.innerRadius, tint: Color? = nil) -> some View {
        modifier(InnerGlass(radius: radius, tint: tint))
    }

    /// 关键操作按钮：iOS 26 使用液态玻璃按钮，旧系统沿用实心描边样式。
    @ViewBuilder
    func adaptiveProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// 次要操作按钮：iOS 26 使用玻璃按钮，旧系统沿用描边样式。
    @ViewBuilder
    func adaptiveBorderedButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

/// 紧凑指标块，用于卡片内部的四宫格信息。
struct MetricTile: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: Layout.innerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Layout.innerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
        }
    }
}

/// 带数量角标的选择胶囊，用于分类与筛选。
struct FilterChip: View {
    let title: String
    var count: Int?
    var systemImage: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button {
                Haptics.tap()
                action()
            } label: {
                chipLabel
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.primary))
                    .glassEffect(
                        isSelected
                        ? Glass.regular.tint(Color.accentColor).interactive(true)
                        : Glass.regular.interactive(true),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .animation(.snappy(duration: 0.2), value: isSelected)
        } else {
            legacyBody
        }
    }

    private var chipLabel: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(title)
                .font(.subheadline.weight(.medium))
            if let count {
                Text("\(count)")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        (isSelected ? Color.white.opacity(0.24) : Color.primary.opacity(0.06)),
                        in: Capsule()
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var legacyBody: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            chipLabel
                .background {
                    Capsule()
                        .fill(
                            isSelected
                            ? AnyShapeStyle(LinearGradient(
                                colors: [Color.accentColor, Color.accentColor.opacity(0.82)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                            : AnyShapeStyle(Material.ultraThinMaterial)
                        )
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isSelected ? 0.5 : 0.4),
                                    .white.opacity(0.08),
                                    .white.opacity(0.18)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: .black.opacity(isSelected ? 0.12 : 0.05), radius: isSelected ? 8 : 4, y: 2)
                .foregroundStyle(isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.primary))
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

/// 浅色强调条，用于提示与说明。
struct NoticeBanner: View {
    let title: String
    let message: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                content
                    .padding(14)
                    .glassEffect(
                        .regular.tint(tint),
                        in: RoundedRectangle(cornerRadius: Layout.innerRadius, style: .continuous)
                    )
            } else {
                content
                    .padding(14)
                    .background { GlassLayer(radius: Layout.innerRadius, tint: tint) }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.innerRadius, style: .continuous))
            }
        }
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 通知权限引导卡片，未授权时出现，授权或稍后处理后自动隐藏。
struct NotificationPromptCard: View {
    @AppStorage("notifications.promptDismissed") private var dismissed = false
    @State private var status = UNAuthorizationStatus.notDetermined
    @Environment(\.openURL) private var openURL

    private var isVisible: Bool {
        !dismissed && (status == .notDetermined || status == .denied)
    }

    var body: some View {
        if isVisible {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "bell.badge.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(
                            LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(status == .denied ? "通知权限已关闭" : "开启签名变化提醒")
                            .font(.headline)
                        Text(status == .denied
                             ? "系统设置中关闭了通知，监控到签名变化时不会提醒你。"
                             : "收藏设备签名状态变化时，用本地通知第一时间告诉你。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.snappy) { dismissed = true }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(6)
                            .background(.quaternary.opacity(0.5), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("稍后再说")
                }

                HStack(spacing: 10) {
                    Button {
                        handlePrimaryAction()
                    } label: {
                        Label(status == .denied ? "前往设置" : "立即开启", systemImage: status == .denied ? "gearshape" : "bell.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveProminentButton()

                    Button("稍后") {
                        withAnimation(.snappy) { dismissed = true }
                    }
                    .adaptiveBorderedButton()
                }
                .controlSize(.small)
                .font(.caption)
            }
            .cardSurface()
            .task { status = await NotificationService.shared.authorizationStatus() }
        }
    }

    private func handlePrimaryAction() {
        if status == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } else {
            Task {
                _ = await NotificationService.shared.requestAuthorization()
                status = await NotificationService.shared.authorizationStatus()
            }
        }
    }
}
