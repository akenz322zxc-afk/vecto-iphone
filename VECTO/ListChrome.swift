import SwiftUI

enum VectoListMetrics {
    static let cardRadius: CGFloat = 18
    static let cardGap: CGFloat = 8
    static let rowMinHeight: CGFloat = 48
    static let innerPadding: CGFloat = 14
    static let iconTile: CGFloat = 32
}

extension VectoTheme {
    static let listCardRadius: CGFloat = VectoListMetrics.cardRadius
}

struct VectoListCardChrome: ViewModifier {
    var radius: CGFloat = VectoListMetrics.cardRadius
    var padding: CGFloat = VectoListMetrics.innerPadding

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: shape)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
    }
}

struct VectoIconTile: View {
    let symbol: String
    var tint: Color = VectoTheme.ink
    var size: CGFloat = VectoListMetrics.iconTile

    var body: some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

struct VectoStatusPill: View {
    let text: String
    var tone: Color = VectoTheme.ink

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(readable)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(tone.opacity(0.14), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
    }

    private var readable: Color {
        if tone == VectoTheme.ok { return Color(red: 0.047, green: 0.369, blue: 0.173) }
        if tone == VectoTheme.warning { return Color(red: 0.545, green: 0.271, blue: 0.012) }
        if tone == VectoTheme.danger { return Color(red: 0.557, green: 0.047, blue: 0.157) }
        return VectoTheme.ink
    }
}

struct VectoListRowLabel: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    var iconTint: Color = VectoTheme.ink
    var trailing: String? = nil
    var pill: String? = nil
    var pillTone: Color = VectoTheme.ink
    var chevron = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                VectoIconTile(symbol: icon, tint: iconTint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(VectoTheme.mute)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(.headline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let pill, !pill.isEmpty {
                VectoStatusPill(text: pill, tone: pillTone)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(VectoTheme.muteSoft)
            }
        }
        .frame(maxWidth: .infinity, minHeight: VectoListMetrics.rowMinHeight - 8, alignment: .leading)
    }
}

struct VectoItemCard<Content: View>: View {
    var padding: CGFloat = VectoListMetrics.innerPadding
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .modifier(VectoListCardChrome(padding: padding))
    }
}

struct VectoInsetGroup<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.7)
                    .foregroundStyle(VectoTheme.mute)
                    .padding(.horizontal, 4)
            }
            VStack(spacing: 0, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white, in: RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                        .allowsHitTesting(false)
                )
        }
    }
}

struct VectoInsetRow<Content: View>: View {
    var showDivider: Bool
    var inset: CGFloat = 66
    var action: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let action {
                    Button(action: action) {
                        padded
                    }
                    .buttonStyle(PressableStyle())
                } else {
                    padded
                }
            }
            if showDivider {
                Rectangle()
                    .fill(Color.black.opacity(0.06))
                    .frame(height: 0.5)
                    .padding(.leading, inset)
            }
        }
    }

    private var padded: some View {
        content()
            .padding(.horizontal, VectoListMetrics.innerPadding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: VectoListMetrics.rowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
    }
}

struct VectoGroupHeader: View {
    let title: String
    let subtitle: String
    var total: String? = nil
    var pending = false
    var expanded = true
    var collapsedCard = false
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(VectoTheme.ink)
                    HStack(spacing: 6) {
                        Text(subtitle)
                            .font(.footnote.weight(.medium).monospacedDigit())
                            .foregroundStyle(VectoTheme.muteInk)
                        VectoStatusPill(text: pending ? "В работе" : "Готово", tone: pending ? VectoTheme.warning : VectoTheme.ok)
                    }
                }
                Spacer(minLength: 8)
                if let total, !total.isEmpty {
                    Text(total)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(VectoTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .animation(.spring(response: 0.28, dampingFraction: 0.86), value: expanded)
            }
            .padding(.horizontal, VectoListMetrics.innerPadding)
            .frame(minHeight: collapsedCard ? 64 : 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .background(Color.white, in: RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                .allowsHitTesting(false)
        )
        .sensoryFeedback(.selection, trigger: expanded)
        .accessibilityLabel("\(title), \(subtitle)")
        .accessibilityValue(expanded ? "Развёрнуто" : "Свёрнуто")
    }
}

struct VectoListSkeleton: View {
    var rows = 6

    var body: some View {
        VStack(spacing: VectoListMetrics.cardGap) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(VectoTheme.canvasSoft)
                        .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(VectoTheme.canvasSoft).frame(height: 14)
                        RoundedRectangle(cornerRadius: 4).fill(VectoTheme.canvasSoft).frame(width: 120, height: 11)
                    }
                    Spacer()
                    RoundedRectangle(cornerRadius: 4).fill(VectoTheme.canvasSoft).frame(width: 52, height: 14)
                }
                .padding(VectoListMetrics.innerPadding)
                .frame(maxWidth: .infinity, minHeight: VectoListMetrics.rowMinHeight)
                .background(Color.white, in: RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: VectoListMetrics.cardRadius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                )
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Загружаем список")
    }
}

extension View {
    func vectoItemCard(padding: CGFloat = VectoListMetrics.innerPadding) -> some View {
        modifier(VectoListCardChrome(padding: padding))
    }
}
