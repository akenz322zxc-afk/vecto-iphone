import SwiftUI
import UIKit

enum VectoTheme {
    static let honey = Color(red: 0.965, green: 0.698, blue: 0.420)
    static let honeyInk = Color(red: 0.133, green: 0.086, blue: 0.039)
    static let night = Color(red: 0.043, green: 0.047, blue: 0.059)
    static let porcelain = Color(red: 0.973, green: 0.969, blue: 0.961)
    static let cream = porcelain
    static let warning = Color(red: 1.0, green: 0.824, blue: 0.478)
    static let danger = Color(red: 1.0, green: 0.541, blue: 0.502)
    static let cardRadius: CGFloat = 22
    static let hairline: CGFloat = 0.5
}

enum VectoHaptic {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func confirm() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let night = scheme == .dark
        ZStack {
            night ? VectoTheme.night : VectoTheme.porcelain
            RadialGradient(
                colors: [Color.copper.opacity(night ? 0.28 : 0.16), .clear],
                center: UnitPoint(x: 0.92, y: 0.04),
                startRadius: 0,
                endRadius: 380
            )
            RadialGradient(
                colors: [
                    (night ? Color(red: 0.42, green: 0.50, blue: 0.58) : Color(red: 0.86, green: 0.90, blue: 0.94))
                        .opacity(night ? 0.22 : 0.55),
                    .clear
                ],
                center: UnitPoint(x: 0.08, y: 0.92),
                startRadius: 0,
                endRadius: 340
            )
            RadialGradient(
                colors: [Color(red: 0.90, green: 0.53, blue: 0.27).opacity(night ? 0.16 : 0.12), .clear],
                center: UnitPoint(x: 0.78, y: 1.04),
                startRadius: 0,
                endRadius: 240
            )
        }
        .ignoresSafeArea()
    }
}

struct GlassCluster<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

struct GlassRim: View {
    var cornerRadius: CGFloat = VectoTheme.cardRadius
    var capsule = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let night = scheme == .dark
        let stroke = Color.white.opacity(night ? 0.18 : 0.55)
        Group {
            if capsule {
                Capsule().strokeBorder(stroke, lineWidth: VectoTheme.hairline)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(stroke, lineWidth: VectoTheme.hairline)
            }
        }
        .allowsHitTesting(false)
    }
}

struct GlassFill: View {
    var cornerRadius: CGFloat = VectoTheme.cardRadius
    var capsule = false
    var tint: Color? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let night = scheme == .dark
        let fill: AnyShapeStyle = opaque
            ? AnyShapeStyle(night ? Color(red: 0.12, green: 0.13, blue: 0.15) : Color.white)
            : AnyShapeStyle(.ultraThinMaterial)
        Group {
            if capsule {
                Capsule().fill(fill)
                    .overlay {
                        if let tint { Capsule().fill(tint.opacity(opaque ? 0.16 : 0.10)) }
                    }
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(tint.opacity(opaque ? 0.16 : 0.10))
                        }
                    }
            }
        }
    }
}

struct ControlGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content
                .background(scheme == .dark ? Color(red: 0.12, green: 0.13, blue: 0.15) : Color.white, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5).allowsHitTesting(false))
        } else {
            liquid(content)
        }
    }

    @ViewBuilder private func liquid(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            if interactive && !reduced {
                content.glassEffect(glass.interactive(), in: shape)
            } else {
                content.glassEffect(glass, in: shape)
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder private func fallback(_ content: Content) -> some View {
        let night = scheme == .dark
        content
            .background {
                shape.fill(.ultraThinMaterial)
                if let tint { shape.fill(tint) }
            }
            .overlay(
                shape.strokeBorder(Color.white.opacity(night ? 0.20 : 0.58), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
    }
}

private struct DataSurface: ViewModifier {
    var padding: CGFloat
    var interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: VectoTheme.cardRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(ControlGlass(shape: shape, interactive: interactive))
            .overlay {
                if opaque {
                    shape.strokeBorder(
                        (scheme == .dark ? Color.white : Color.black).opacity(0.06),
                        lineWidth: 0.5
                    )
                    .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func panel(_ padding: CGFloat = 15, interactive: Bool = false) -> some View {
        modifier(DataSurface(padding: padding, interactive: interactive))
    }

    func vectoGlass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(ControlGlass(shape: shape, tint: tint, interactive: interactive))
    }
}

struct PageHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.largeTitle.bold())
                        .tracking(-0.6)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let actionTitle, let action {
                    Button {
                        VectoHaptic.tap()
                        action()
                    } label: {
                        Label(actionTitle, systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(VectoTheme.honeyInk)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                    .vectoGlass(Capsule(), tint: VectoTheme.honey, interactive: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }
}

struct EmptyGlass: View {
    let icon: String
    let title: String
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 24))
                .foregroundStyle(.secondary)
                .frame(width: 56, height: 56)
                .vectoGlass(Circle())
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 280)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .vectoGlass(Capsule(), interactive: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct HoneyButton: View {
    let title: String
    var icon: String? = nil
    var busy = false
    let action: () -> Void

    var body: some View {
        Button {
            VectoHaptic.confirm()
            action()
        } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(VectoTheme.honeyInk) }
                else if let icon { Image(systemName: icon) }
                Text(title).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(VectoTheme.honeyInk)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(VectoTheme.honey, in: Capsule())
        }.buttonStyle(.plain).disabled(busy)
    }
}

struct SegmentedTrack<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var value: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                Button {
                    VectoHaptic.tap()
                    value = option.0
                } label: {
                    Text(option.1)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(value == option.0 ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if value == option.0 {
                                Capsule().fill(Color.primary.opacity(0.10))
                            }
                        }
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .vectoGlass(Capsule(), interactive: true)
    }
}

struct FilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            VectoHaptic.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .foregroundStyle(selected ? VectoTheme.honeyInk : Color.primary)
        }
        .buttonStyle(.plain)
        .vectoGlass(Capsule(), tint: selected ? VectoTheme.honey : nil, interactive: true)
    }
}

struct StatusBadge: View {
    let text: String
    var tone: Color = VectoTheme.honey

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tone)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tone.opacity(0.14), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
    }
}

struct StatusDot: View {
    var tone: Color
    var body: some View {
        Circle().fill(tone).frame(width: 7, height: 7)
    }
}

struct GlassField: View {
    let title: String
    var hint: String? = nil
    @Binding var text: String
    var axis: Axis = .horizontal
    var keyboard: UIKeyboardType = .default
    var submit: SubmitLabel = .done
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
            TextField(hint ?? title, text: $text, axis: axis)
                .keyboardType(keyboard)
                .submitLabel(submit)
                .onSubmit { onSubmit?() }
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .vectoGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
        }
    }
}

struct SearchCapsule: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { Keyboard.dismiss() }
            if !text.isEmpty {
                Button("Очистить", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .vectoGlass(Capsule(), interactive: true)
    }
}

struct SummaryToggle: View {
    @Binding var expanded: Bool

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.24)) { expanded.toggle() }
            VectoHaptic.tap()
        } label: {
            HStack {
                Text(expanded ? "Свернуть сводку" : "Показать сводку")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(Color.copper)
            .frame(minHeight: 40)
        }.buttonStyle(.plain)
    }
}

struct StickySaveBar: View {
    let title: String
    var busy = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        HoneyButton(title: busy ? "Сохраняем…" : title, icon: "checkmark", busy: busy, action: action)
            .disabled(!enabled || busy)
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(.ultraThinMaterial)
    }
}

struct AvatarMark: View {
    let name: String
    var size: CGFloat = 32

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.36, weight: .bold))
            .foregroundStyle(VectoTheme.honeyInk)
            .frame(width: size, height: size)
            .background(VectoTheme.honey.opacity(0.9), in: Circle())
    }

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init)
        return letters.isEmpty ? "?" : letters.joined().uppercased()
    }
}

struct LoadingGlass: View {
    var text = "Загружаем…"
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .panel()
    }
}
