import SwiftUI

enum VectoListRowMetrics {
    static let minHeight: CGFloat = 48
    static let verticalPadding: CGFloat = 8
}

struct VectoNativeRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var status: Color? = nil
    var chevron = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let status {
                Circle()
                    .fill(status)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.tail)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: VectoListRowMetrics.minHeight, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension VectoNativeRow where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, status: Color? = nil, chevron: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.status = status
        self.chevron = chevron
        self.trailing = { EmptyView() }
    }
}

struct VectoStatusCapsule: View {
    let text: String
    var tone: Color = VectoTheme.ink

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(readable)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tone.opacity(0.16), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
    }

    private var readable: Color {
        if tone == VectoTheme.ok { return Color(red: 0.047, green: 0.369, blue: 0.173) }
        if tone == VectoTheme.warning { return Color(red: 0.545, green: 0.271, blue: 0.012) }
        if tone == VectoTheme.danger { return Color(red: 0.557, green: 0.047, blue: 0.157) }
        return Color.primary
    }
}

struct VectoProgressTrack: View {
    var ratio: Double
    var tint: Color

    var body: some View {
        GeometryReader { frame in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.quaternaryLabel))
                Capsule()
                    .fill(tint)
                    .frame(width: max(ratio > 0 ? 6 : 0, frame.size.width * min(max(ratio, 0), 1)))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct ProductionListRow: View {
    let task: Production
    var canRelease = false
    var release: (() -> Void)? = nil

    var body: some View {
        let plan = task.planQuantity ?? task.quantity
        let fact = task.status == "completed" ? (task.planQuantity ?? task.quantity) : max(0, plan - task.quantity)
        let pending = task.status == "pending"
        let ratio = plan > 0 ? min(1, max(0, NSDecimalNumber(decimal: fact / plan).doubleValue)) : 0
        let percent = Int((ratio * 100).rounded())
        let tone = pending ? VectoTheme.warning : VectoTheme.ok
        Button {
            if pending && canRelease { release?() }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(task.name)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(fact.display)
                                .font(.body.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text("из \(plan.display) \(task.unit)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text("\(percent)%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    VectoStatusCapsule(text: pending ? "В работе" : (task.status == "completed" ? "Готово" : "Другое"), tone: tone)
                    Text(WarehouseDate.label(task.completedDate ?? task.date))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                VectoProgressTrack(ratio: ratio, tint: tone)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("list.row.production-\(task.id)")
        .accessibilityLabel("\(task.name), \(pending ? "В работе" : "Готово"), \(fact.display) из \(plan.display) \(task.unit)")
    }
}

struct VectoTrailingValue: View {
    let text: String
    var tone: Color = Color.primary

    var body: some View {
        Text(text)
            .font(.body.monospacedDigit())
            .foregroundStyle(tone)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.trailing)
    }
}

struct VectoListSwipe: ViewModifier {
    var leading: [CardSwipeAction] = []
    var trailing: [CardSwipeAction] = []

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading, allowsFullSwipe: leading.contains(where: { !$0.destructive })) {
                ForEach(leading) { action in
                    Button(role: action.destructive ? .destructive : nil) {
                        action.run()
                    } label: {
                        Label(action.title, systemImage: action.icon)
                    }
                    .tint(action.destructive ? VectoTheme.danger : action.tint)
                    .accessibilityIdentifier("swipe.action.\(action.title)")
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: trailing.contains(where: \.destructive)) {
                ForEach(trailing) { action in
                    Button(role: action.destructive ? .destructive : nil) {
                        action.run()
                    } label: {
                        Label(action.title, systemImage: action.icon)
                    }
                    .tint(action.destructive ? VectoTheme.danger : action.tint)
                    .accessibilityIdentifier((action.destructive || action.title == "Удалить") ? "swipe.delete" : "swipe.action.\(action.title)")
                }
            }
    }
}

extension View {
    func vectoSwipe(leading: [CardSwipeAction] = [], trailing: [CardSwipeAction] = []) -> some View {
        modifier(VectoListSwipe(leading: leading, trailing: trailing))
    }

    func vectoInsetList() -> some View {
        listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .contentMargins(.bottom, 76, for: .scrollContent)
            .vectoScrollEdges()
            .vectoDynamicTypeCap()
    }

    func vectoListRowChrome() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparatorTint(Color(.separator))
            .alignmentGuide(.listRowSeparatorLeading) { dimensions in
                dimensions[.leading]
            }
    }
}

struct NativeTabChrome: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

struct NativeSubtitle: ViewModifier {
    let text: String
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.navigationSubtitle(text)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

struct TabAccessoryHost: ViewModifier {
    var offersActions: Bool
    var menuActive: Bool
    var create: () -> Void
    var more: () -> Void

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.tabViewBottomAccessory {
                TabAccessoryButtons(offersActions: offersActions, menuActive: menuActive, create: create, more: more)
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            TabAccessoryButtons(offersActions: offersActions, menuActive: menuActive, create: create, more: more)
                .padding(.trailing, 16)
                .padding(.bottom, 88)
        }
    }
}

struct TabAccessoryButtons: View {
    var offersActions: Bool
    var menuActive: Bool
    var create: () -> Void
    var more: () -> Void

    var body: some View {
        GlassCluster(spacing: 10) {
            HStack(spacing: 10) {
                if offersActions {
                    Button(action: create) {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .frame(width: 36, height: 36)
                    }
                    .modifier(GlassCircleButton())
                    .accessibilityLabel("Быстрые действия")
                    .accessibilityIdentifier("dock.create")
                }
                Button(action: more) {
                    Image(systemName: menuActive ? "square.grid.3x3.fill" : "square.grid.3x3")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                }
                .modifier(GlassCircleButton())
                .accessibilityLabel("Меню")
                .accessibilityIdentifier("dock.menu")
                .accessibilityAddTraits(menuActive ? .isSelected : [])
            }
        }
    }
}

private struct GlassCircleButton: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content
                .buttonStyle(.plain)
                .vectoGlass(Circle(), interactive: true)
        }
        #else
        content
            .buttonStyle(.plain)
            .vectoGlass(Circle(), interactive: true)
        #endif
    }
}

struct VectoSectionHeader: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .textCase(nil)
    }
}
