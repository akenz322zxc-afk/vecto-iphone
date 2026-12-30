import SwiftUI
import UIKit

enum VectoTheme {
    static let ink = Color(red: 0.043, green: 0.043, blue: 0.047)
    static let canvas = Color(red: 0.949, green: 0.953, blue: 0.961) // #F2F3F5
    static let canvasSoft = Color(red: 0.925, green: 0.933, blue: 0.945) // #ECEEF1
    static let stone = Color(red: 0.961, green: 0.953, blue: 0.945)
    static let stoneDeep = Color(red: 0.922, green: 0.910, blue: 0.894)
    static let pearl = Color(red: 0.961, green: 0.973, blue: 1.0)
    static let line = Color(red: 0.878, green: 0.875, blue: 0.867)
    static let lineStrong = Color(red: 0.843, green: 0.824, blue: 0.800)
    static let pillFill = Color(red: 0.961, green: 0.953, blue: 0.945) // #F5F3F1
    static let pillLine = Color(red: 0.839, green: 0.831, blue: 0.816) // #D6D4D0
    static let mute = Color(red: 0.467, green: 0.443, blue: 0.412)
    static let muteSoft = Color(red: 0.647, green: 0.624, blue: 0.592)
    static let muteInk = Color(red: 0.478, green: 0.455, blue: 0.424) // #7A746C
    static let toggleIdle = Color(red: 0.420, green: 0.396, blue: 0.369) // #6B655E
    static let cardLine = Color(red: 0.910, green: 0.894, blue: 0.871) // #E8E4DE
    static let fieldFill = Color(red: 0.961, green: 0.953, blue: 0.945) // #F5F3F1
    static let fieldLine = Color(red: 0.886, green: 0.867, blue: 0.839) // #E2DDD6
    static let disabledFill = Color(red: 0.925, green: 0.918, blue: 0.902) // #ECEAE6
    static let honey = ink
    static let honeyInk = Color.white
    static let night = ink
    static let porcelain = canvasSoft
    static let cream = canvasSoft
    static let warning = Color(red: 0.851, green: 0.467, blue: 0.024)
    static let danger = Color(red: 0.882, green: 0.114, blue: 0.282)
    static let ok = Color(red: 0.086, green: 0.639, blue: 0.290)
    static let info = Color(red: 0.169, green: 0.498, blue: 1.0)
    static let cardRadius: CGFloat = 20
    static let controlRadius: CGFloat = 14
    static let hairline: CGFloat = 0.5
    static let hairlineColor = Color.black.opacity(0.06)
    static let dockClearance: CGFloat = 128
    static let ringTrack = Color(red: 0.922, green: 0.914, blue: 0.902)
    static let pageInset: CGFloat = 16
    static let space4: CGFloat = 4
    static let space8: CGFloat = 8
    static let space12: CGFloat = 12
    static let space16: CGFloat = 16
    static let space24: CGFloat = 24
}

enum VectoType {
    static let largeTitle = Font.system(size: 32, weight: .semibold)
    static let title = Font.system(size: 22, weight: .semibold)
    static let headline = Font.system(size: 16, weight: .semibold)
    static let body = Font.system(size: 15, weight: .medium)
    static let caption = Font.system(size: 12.5, weight: .medium)
}

enum VectoHaptic {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let notice = UINotificationFeedbackGenerator()

    static func tap() {
        light.impactOccurred()
    }
    static func confirm() {
        medium.impactOccurred()
    }
    static func success() {
        notice.notificationOccurred(.success)
    }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [VectoTheme.canvas, VectoTheme.canvasSoft],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.white.opacity(0.62), .clear],
                center: UnitPoint(x: 0.50, y: -0.04),
                startRadius: 0,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color(red: 0.78, green: 0.84, blue: 0.94).opacity(0.28), .clear],
                center: UnitPoint(x: 0.92, y: 0.08),
                startRadius: 0,
                endRadius: 280
            )
            RadialGradient(
                colors: [Color(red: 0.82, green: 0.86, blue: 0.90).opacity(0.34), .clear],
                center: UnitPoint(x: 0.08, y: 0.96),
                startRadius: 0,
                endRadius: 300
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

    var body: some View {
        Group {
            if capsule {
                Capsule().strokeBorder(VectoTheme.line, lineWidth: VectoTheme.hairline)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(VectoTheme.line, lineWidth: VectoTheme.hairline)
            }
        }
        .allowsHitTesting(false)
    }
}

struct GlassFill: View {
    var cornerRadius: CGFloat = VectoTheme.cardRadius
    var capsule = false
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let fill: AnyShapeStyle = opaque
            ? AnyShapeStyle(Color.white)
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

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content
                .background(Color.white, in: shape)
                .overlay(shape.strokeBorder(VectoTheme.line, lineWidth: 0.5).allowsHitTesting(false))
        } else {
            liquid(content)
        }
    }

    @ViewBuilder private func liquid(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            Group {
                if interactive && !reduced {
                    content.glassEffect(glass.interactive(), in: shape)
                } else {
                    content.glassEffect(glass, in: shape)
                }
            }
            .overlay(shape.strokeBorder(Color.white.opacity(0.55), lineWidth: 0.5).allowsHitTesting(false))
            .shadow(color: Color.black.opacity(interactive ? 0.04 : 0.08), radius: interactive ? 8 : 12, y: 3)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder private func fallback(_ content: Content) -> some View {
        content
            .background {
                shape.fill(.ultraThinMaterial)
                if let tint { shape.fill(tint) }
            }
            .overlay(
                shape.strokeBorder(Color.white.opacity(0.70), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 10, y: 3)
    }
}

private struct DataSurface: ViewModifier {
    var padding: CGFloat
    var interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: VectoTheme.cardRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(shape)
            .modifier(ControlGlass(shape: shape, interactive: interactive))
            .overlay {
                if opaque {
                    shape.strokeBorder(VectoTheme.line, lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
    }
}

struct EmbeddedCardChrome: ViewModifier {
    let embedded: Bool
    func body(content: Content) -> some View {
        if embedded { content }
        else { content.panel() }
    }
}

struct SolidCardChrome: ViewModifier {
    var radius: CGFloat = 16
    var padding: CGFloat = 0

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: shape)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

struct DockPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

extension View {
    func panel(_ padding: CGFloat = 15, interactive: Bool = false) -> some View {
        modifier(SolidCardChrome(radius: VectoTheme.cardRadius, padding: padding))
    }

    func glassCard(_ padding: CGFloat = 15) -> some View {
        modifier(DataSurface(padding: padding, interactive: false))
    }

    func solidCard(radius: CGFloat = 16, padding: CGFloat = 0) -> some View {
        modifier(SolidCardChrome(radius: radius, padding: padding))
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
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    init(title: String, subtitle: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
        self.secondaryTitle = nil
        self.secondaryAction = nil
    }

    init(
        title: String,
        subtitle: String? = nil,
        secondaryTitle: String,
        secondaryAction: @escaping () -> Void,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.secondaryTitle = secondaryTitle
        self.secondaryAction = secondaryAction
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(VectoType.largeTitle)
                .tracking(-0.6)
                .foregroundStyle(VectoTheme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(VectoTheme.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if secondaryTitle != nil || actionTitle != nil {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if let secondaryTitle, let secondaryAction {
                        ActionPill(title: secondaryTitle, icon: "square.stack.3d.up", filled: false, action: secondaryAction)
                            .fixedSize()
                    }
                    if let actionTitle, let action {
                        ActionPill(title: compactAction(actionTitle), icon: "plus", filled: true, action: action)
                            .fixedSize()
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    private func compactAction(_ title: String) -> String {
        if title.hasPrefix("Новый") || title.hasPrefix("Новое") || title.hasPrefix("Новая") {
            return "Новый"
        }
        if title.hasPrefix("Добавить") {
            return "Добавить"
        }
        return title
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
            Text(title).font(.system(size: 16, weight: .semibold)).tracking(-0.3)
            Text(text).font(.system(size: 13.5)).foregroundStyle(VectoTheme.mute)
                .multilineTextAlignment(.center).frame(maxWidth: 280)
            if let actionTitle, let action {
                ActionPill(title: actionTitle, action: action)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct ActionPill: View {
    let title: String
    var icon: String? = nil
    var filled = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button {
            VectoHaptic.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(labelColor)
            .padding(.horizontal, 15)
            .frame(height: 40)
            .background {
                if filled || !enabled {
                    Capsule().fill(fillColor)
                }
            }
            .overlay {
                if !enabled {
                    Capsule().strokeBorder(Color(red: 0.831, green: 0.824, blue: 0.808), lineWidth: 1)
                }
            }
            .contentShape(Capsule())
        }
        .modifier(ActionPillPress(filled: filled || !enabled))
        .modifier(ActionPillChrome(filled: filled, enabled: enabled))
        .frame(minHeight: 44)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var labelColor: Color {
        if !enabled { return Color(red: 0.443, green: 0.443, blue: 0.478) } // #71717A
        return filled ? Color.white : VectoTheme.ink
    }

    private var fillColor: Color {
        if !enabled { return Color(red: 0.925, green: 0.918, blue: 0.902) } // #ECEAE6
        return VectoTheme.ink
    }
}

private struct ActionPillPress: ViewModifier {
    let filled: Bool
    func body(content: Content) -> some View {
        if filled {
            content.buttonStyle(PressableStyle())
        } else {
            content.buttonStyle(.plain)
        }
    }
}

private struct ActionPillChrome: ViewModifier {
    let filled: Bool
    var enabled = true

    func body(content: Content) -> some View {
        if filled || !enabled {
            content
        } else {
            content.vectoGlass(Capsule(), interactive: true)
        }
    }
}

struct HoneyButton: View {
    let title: String
    var icon: String? = nil
    var busy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button {
            VectoHaptic.confirm()
            action()
        } label: {
            HStack(spacing: 7) {
                if busy { ProgressView().tint(.white) }
                else if let icon { Image(systemName: icon).font(.system(size: 15, weight: .medium)) }
                Text(title).font(.system(size: 15.5, weight: .medium))
            }
            .foregroundStyle(enabled && !busy ? Color.white : VectoTheme.muteInk)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(enabled && !busy ? VectoTheme.ink : VectoTheme.disabledFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(PressableStyle()).disabled(busy)
    }
}

struct SegmentedTrack<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pillIndex = 0
    @State private var trackWidth: CGFloat = 0

    private var selectedIndex: Int {
        options.firstIndex(where: { $0.0 == value }) ?? 0
    }

    var body: some View {
        let count = max(options.count, 1)
        let inner = max(trackWidth - 6, 0)
        let slot = inner / CGFloat(count)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(VectoTheme.ink)
                .frame(width: max(slot, 0), height: 34)
                .offset(x: CGFloat(pillIndex) * slot)
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: pillIndex)
            HStack(spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    Button {
                        guard pillIndex != index else { return }
                        pillIndex = index
                        Task { @MainActor in
                            value = option.0
                        }
                    } label: {
                        Text(option.1)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(pillIndex == index ? Color.white : VectoTheme.mute)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(3)
        .frame(minHeight: 40)
        .background {
            GeometryReader { frame in
                Color.clear
                    .onAppear { remember(frame.size.width) }
                    .onChange(of: frame.size.width) { _, width in remember(width) }
            }
        }
        .vectoGlass(Capsule(), interactive: true)
        .sensoryFeedback(.selection, trigger: pillIndex)
        .onAppear { pillIndex = selectedIndex }
        .onChange(of: value) { _, _ in
            if pillIndex != selectedIndex { pillIndex = selectedIndex }
        }
    }

    private func remember(_ width: CGFloat) {
        guard width.isFinite, width > 0 else { return }
        if abs(width - trackWidth) > 0.5 { trackWidth = width }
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
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 13)
                .frame(height: 40)
                .foregroundStyle(selected ? Color.white : VectoTheme.ink)
                .background {
                    if selected { Capsule().fill(VectoTheme.ink) }
                }
        }
        .buttonStyle(.plain)
        .vectoGlass(Capsule(), interactive: true)
    }
}

struct StatusBadge: View {
    let text: String
    var tone: Color = VectoTheme.ink

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .textCase(.uppercase)
            .tracking(0.4)
            .foregroundStyle(readable)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tone.opacity(0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(readable.opacity(0.18), lineWidth: 0.5))
            .fixedSize(horizontal: true, vertical: false)
    }

    private var readable: Color {
        if tone == VectoTheme.ok { return Color(red: 0.047, green: 0.369, blue: 0.173) }
        if tone == VectoTheme.warning { return Color(red: 0.545, green: 0.271, blue: 0.012) }
        if tone == VectoTheme.danger { return Color(red: 0.557, green: 0.047, blue: 0.157) }
        return VectoTheme.ink
    }
}

struct StatusDot: View {
    var tone: Color
    var body: some View {
        Circle().fill(tone).frame(width: 6, height: 6)
    }
}

struct InlineField: View {
    let title: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .decimalPad

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VectoTheme.mute)
            TextField("0", text: $text)
                .keyboardType(keyboard)
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .submitLabel(.done)
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(VectoTheme.fieldLine, lineWidth: 1)
                )
                .accessibilityLabel(title)
        }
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
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(VectoTheme.mute)
            TextField(hint ?? title, text: $text, axis: axis)
                .font(.system(size: 16))
                .keyboardType(keyboard)
                .submitLabel(submit)
                .onSubmit { onSubmit?() }
                .padding(.horizontal, 13)
                .frame(minHeight: 46)
                .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(VectoTheme.fieldLine, lineWidth: 1))
        }
    }
}

struct SearchCapsule: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Color(red: 0.443, green: 0.443, blue: 0.478)))
                .font(.system(size: 15))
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
        .frame(height: 40)
        .vectoGlass(Capsule(), interactive: true)
    }
}

struct SummaryToggle: View {
    @Binding var expanded: Bool

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) { expanded.toggle() }
        } label: {
            HStack {
                Text(expanded ? "Свернуть сводку" : "Показать сводку")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(VectoTheme.ink)
            .frame(minHeight: 44)
        }.buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: expanded)
    }
}

struct MenuField<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VectoTheme.mute)
            Menu {
                content()
            } label: {
                HStack(spacing: 8) {
                    Text(value.isEmpty ? "Выбрать" : value)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(value.isEmpty ? VectoTheme.mute : VectoTheme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VectoTheme.mute)
                }
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(VectoTheme.fieldLine, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
        }
    }
}

struct ChoiceField: View {
    let title: String
    let value: String
    var placeholder = "Выбрать"
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VectoTheme.mute)
            Button(action: action) {
                HStack(spacing: 8) {
                    Text(value.isEmpty ? placeholder : value)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(value.isEmpty ? VectoTheme.mute : VectoTheme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VectoTheme.mute)
                }
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(VectoTheme.fieldLine, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
        }
    }
}

struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        PressableStyle().makeBody(configuration: configuration)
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
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(VectoTheme.ink, in: Circle())
    }

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init)
        return letters.isEmpty ? "?" : letters.joined().uppercased()
    }
}

struct ListHairline: View {
    var inset: CGFloat = 14
    var body: some View {
        Rectangle()
            .fill(VectoTheme.hairlineColor)
            .frame(height: VectoTheme.hairline)
            .padding(.leading, inset)
    }
}

struct ListCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel(0)
    }
}

struct ListRow<Content: View>: View {
    var showDivider: Bool
    var action: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let action {
                    Button(action: action) {
                        content()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                } else {
                    content()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                }
            }
            if showDivider { ListHairline() }
        }
    }
}

struct StatTile: View {
    let caption: String
    let value: String
    var warn = false
    var action: (() -> Void)? = nil

    var body: some View {
        let tile = VStack(alignment: .leading, spacing: 4) {
            Text(caption)
                .font(VectoType.caption)
                .foregroundStyle(VectoTheme.mute)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .foregroundStyle(warn ? VectoTheme.warning : VectoTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .vectoGlass(RoundedRectangle(cornerRadius: VectoTheme.controlRadius, style: .continuous), interactive: action != nil)

        if let action {
            Button(action: action) { tile }
                .buttonStyle(.plain)
        } else {
            tile
        }
    }
}

struct LoadingGlass: View {
    var text = "Загружаем…"
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).font(.subheadline).foregroundStyle(VectoTheme.mute)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .glassCard()
    }
}
