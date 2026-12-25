import SwiftUI
import UIKit

enum VectoTheme {
    static let honey = Color(red: 0.965, green: 0.698, blue: 0.420)
    static let honeyInk = Color(red: 0.133, green: 0.086, blue: 0.039)
    static let night = Color(red: 0.122, green: 0.102, blue: 0.086)
    static let cream = Color(red: 0.957, green: 0.933, blue: 0.906)
    static let warning = Color(red: 1.0, green: 0.824, blue: 0.478)
    static let danger = Color(red: 1.0, green: 0.541, blue: 0.502)
    static let cardRadius: CGFloat = 22
    static let hairline: CGFloat = 0.85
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

struct GlassRim: View {
    var cornerRadius: CGFloat = VectoTheme.cardRadius
    var capsule = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let night = scheme == .dark
        let gradient = LinearGradient(
            colors: [
                Color.white.opacity(night ? 0.42 : 0.92),
                Color.white.opacity(night ? 0.12 : 0.38),
                Color.copper.opacity(night ? 0.22 : 0.18),
                Color.primary.opacity(night ? 0.08 : 0.06)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        Group {
            if capsule {
                Capsule().strokeBorder(gradient, lineWidth: VectoTheme.hairline)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(gradient, lineWidth: VectoTheme.hairline)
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
        let shapeFill: AnyShapeStyle = opaque
            ? AnyShapeStyle(night ? Color(red: 0.16, green: 0.15, blue: 0.14) : Color.white)
            : AnyShapeStyle(.ultraThinMaterial)
        Group {
            if capsule {
                Capsule().fill(shapeFill)
                    .overlay(Capsule().fill((tint ?? Color.copper).opacity(opaque ? 0.08 : (night ? 0.10 : 0.06))))
                    .overlay(Capsule().fill((night ? VectoTheme.night : Color.white).opacity(opaque ? 0 : (night ? 0.22 : 0.28))))
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(shapeFill)
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill((tint ?? Color.copper).opacity(opaque ? 0.08 : (night ? 0.10 : 0.06))))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill((night ? VectoTheme.night : Color.white).opacity(opaque ? 0 : (night ? 0.22 : 0.28))))
            }
        }
    }
}

struct PageHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let actionTitle, let action {
                Button {
                    VectoHaptic.tap()
                    action()
                } label: {
                    Label(actionTitle, systemImage: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(VectoTheme.honeyInk)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 50)
                        .background(VectoTheme.honey, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background { GlassFill(cornerRadius: 22) }
        .overlay(GlassRim(cornerRadius: 22))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        .padding(.top, 2)
        .padding(.bottom, 4)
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
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: VectoTheme.hairline))
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 280)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(GlassRim(capsule: true))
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
                        .foregroundStyle(value == option.0 ? Color.black.opacity(0.86) : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(value == option.0 ? Color.white.opacity(0.95) : Color.clear, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .background { GlassFill(capsule: true) }
        .overlay(GlassRim(capsule: true))
        .clipShape(Capsule())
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
                .background {
                    if selected { Capsule().fill(VectoTheme.honey) }
                    else { GlassFill(capsule: true) }
                }
                .overlay(GlassRim(capsule: true).opacity(selected ? 0 : 1))
        }.buttonStyle(.plain)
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
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(GlassRim(cornerRadius: 14))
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
        .background { GlassFill(capsule: true) }
        .overlay(GlassRim(capsule: true))
        .clipShape(Capsule())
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
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color.white.opacity(0.35), Color.clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 10)
                    .allowsHitTesting(false)
            }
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
