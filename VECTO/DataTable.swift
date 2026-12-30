import SwiftUI

enum VectoViewMode: String {
    case table
    case cards
}

enum VectoTableMetrics {
    static let qty: CGFloat = 98
    static let sum: CGFloat = 88
    static let stockQty: CGFloat = 92
    static let stockSum: CGFloat = 84
    static let pill: CGFloat = 94
    static let kind: CGFloat = 96
    static let balance: CGFloat = 92
}

struct ViewModeToggle: View {
    @Binding var mode: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pillIndex = 0

    private let halfWidth: CGFloat = 38
    private let pillHeight: CGFloat = 30

    private var currentIndex: Int {
        (VectoViewMode(rawValue: mode) ?? .table) == .cards ? 1 : 0
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(VectoTheme.ink)
                .frame(width: halfWidth, height: pillHeight)
                .offset(x: CGFloat(pillIndex) * halfWidth)
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: pillIndex)
            HStack(spacing: 0) {
                modeButton(.table, icon: "tablecells", label: "Таблица", index: 0)
                modeButton(.cards, icon: "rectangle.grid.1x2", label: "Карточки", index: 1)
            }
        }
        .padding(3)
        .frame(width: halfWidth * 2 + 6, height: pillHeight + 6)
        .vectoGlass(Capsule(), interactive: true)
        .sensoryFeedback(.selection, trigger: pillIndex)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Вид списка")
        .accessibilityIdentifier("view.mode")
        .onAppear { pillIndex = currentIndex }
        .onChange(of: mode) { _, _ in
            if pillIndex != currentIndex { pillIndex = currentIndex }
        }
    }

    private func modeButton(_ value: VectoViewMode, icon: String, label: String, index: Int) -> some View {
        Button {
            guard pillIndex != index else { return }
            pillIndex = index
            Task { @MainActor in
                mode = value.rawValue
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(pillIndex == index ? Color.white : VectoTheme.toggleIdle)
                .frame(width: halfWidth, height: pillHeight)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(value == .table ? "view.mode.table" : "view.mode.cards")
        .accessibilityAddTraits(pillIndex == index ? .isSelected : [])
    }
}

struct VectoTableColumn: Identifiable {
    let id: String
    let title: String
    var alignment: Alignment = .leading
    var width: CGFloat? = nil
    var flexible = false
}

struct VectoTable<Item: Identifiable, RowContent: View>: View {
    let columns: [VectoTableColumn]
    let items: [Item]
    var horizontal = false
    var minWidth: CGFloat = 0
    var chrome = true
    var onSelect: ((Item) -> Void)? = nil
    var leadingSwipe: ((Item) -> [CardSwipeAction])? = nil
    var trailingSwipe: ((Item) -> [CardSwipeAction])? = nil
    @ViewBuilder var row: (Item, Int) -> RowContent

    var body: some View {
        Group {
            if horizontal {
                ScrollView(.horizontal, showsIndicators: false) {
                    tableBody.frame(minWidth: max(minWidth, 1), alignment: .leading)
                }
            } else {
                tableBody
            }
        }
        .modifier(TableChrome(enabled: chrome))
    }

    private var tableBody: some View {
        LazyVStack(spacing: 0) {
            header
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                tableRow(item, index: index)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ForEach(columns) { column in
                Text(column.title)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .textCase(.uppercase)
                    .tracking(0.1)
                    .foregroundStyle(VectoTheme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: column.flexible ? .infinity : nil, alignment: column.alignment)
                    .frame(width: column.width, alignment: column.alignment)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            ListHairline(inset: 0)
        }
    }

    @ViewBuilder private func tableRow(_ item: Item, index: Int) -> some View {
        VStack(spacing: 0) {
            Button {
                onSelect?(item)
            } label: {
                row(item, index)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(TableRowPressStyle())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .cardSwipe(
                leading: leadingSwipe?(item) ?? [],
                trailing: trailingSwipe?(item) ?? []
            )
            if index < items.count - 1 {
                ListHairline()
            }
        }
    }
}

private struct TableRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(configuration.isPressed ? 0.05 : 0))
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

private struct TableChrome: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.panel(0) }
        else { content }
    }
}

struct TableNameCell: View {
    let title: String
    var subtitle: String? = nil
    var tone: Color? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let tone {
                Circle().fill(tone).frame(width: 6, height: 6)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(VectoTheme.mute)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
    }
}

struct TableValueCell: View {
    let text: String
    var mono = true
    var tone: Color = VectoTheme.ink
    var width: CGFloat? = nil
    var alignment: Alignment = .trailing

    var body: some View {
        Text(text)
            .font(mono ? .system(size: 15, weight: .semibold).monospacedDigit() : .system(size: 15, weight: .semibold))
            .foregroundStyle(tone)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(width: width, alignment: alignment)
    }
}

struct DateGroupInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int
    let pendingCount: Int
    let total: String?
    let pending: Bool

    var subtitle: String { RussianPlural.form(count, "позиция", "позиции", "позиций") }

    var statusTitle: String {
        if pendingCount > 0 { return "\(pendingCount) в работе" }
        return "Готово"
    }
}

struct DateExpandToggle: View {
    let expandedAll: Bool
    let action: () -> Void

    var body: some View {
        Button {
            VectoHaptic.tap()
            action()
        } label: {
            Text(expandedAll ? "Свернуть все" : "Развернуть все")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(VectoTheme.ink)
                .padding(.horizontal, 12)
                .frame(height: 36)
        }
        .buttonStyle(.plain)
        .vectoGlass(Capsule(), interactive: true)
        .frame(minHeight: 44)
    }
}

struct DateGroupSection<Content: View>: View {
    let info: DateGroupInfo
    let expanded: Bool
    let toggle: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if expanded {
                ListHairline(inset: 0)
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .panel(0)
    }

    private var header: some View {
        Button {
            toggle()
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(VectoTheme.ink)
                    HStack(spacing: 6) {
                        Text(info.subtitle)
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(VectoTheme.muteInk)
                        Text(info.statusTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(info.pending ? VectoTheme.warning : VectoTheme.ok)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background((info.pending ? VectoTheme.warning : VectoTheme.ok).opacity(0.12), in: Capsule())
                            .accessibilityLabel(info.pending ? "Есть открытые позиции" : "Все позиции завершены")
                    }
                }
                Spacer(minLength: 8)
                if let total = info.total, !total.isEmpty {
                    Text(total)
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(VectoTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 72, alignment: .trailing)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(VectoTheme.muteInk)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .animation(.snappy(duration: 0.22), value: expanded)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: expanded)
        .accessibilityLabel("\(info.title), \(info.subtitle)")
        .accessibilityValue(expanded ? "Развёрнуто" : "Свёрнуто")
    }
}

struct DateGroupedBoard<Item: Identifiable, Rows: View>: View {
    let items: [Item]
    let date: (Item) -> String
    let pending: (Item) -> Bool
    let total: ([Item]) -> String?
    @ViewBuilder var rows: ([Item]) -> Rows

    @State private var expanded: Set<String> = []
    @State private var primed = false

    private var groups: [(key: String, items: [Item])] {
        WarehouseDate.grouped(items, date: date)
    }

    var body: some View {
        let grouped = groups
        let keys = grouped.map(\.key)
        let pendingKeys = Set(grouped.filter { $0.items.contains(where: pending) }.map(\.key))
        LazyVStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer(minLength: 0)
                DateExpandToggle(expandedAll: !keys.isEmpty && keys.allSatisfy { expanded.contains($0) }) {
                    withAnimation(.snappy(duration: 0.22)) {
                        if keys.allSatisfy({ expanded.contains($0) }) {
                            expanded = []
                        } else {
                            expanded = Set(keys)
                        }
                    }
                }
            }
            ForEach(grouped, id: \.key) { group in
                DateGroupSection(
                    info: DateGroupInfo(
                        id: group.key,
                        title: WarehouseDate.sectionTitle(group.key),
                        count: group.items.count,
                        pendingCount: group.items.filter(pending).count,
                        total: total(group.items),
                        pending: group.items.contains(where: pending)
                    ),
                    expanded: expanded.contains(group.key),
                    toggle: {
                        withAnimation(.snappy(duration: 0.22)) {
                            if expanded.contains(group.key) { expanded.remove(group.key) }
                            else { expanded.insert(group.key) }
                        }
                    }
                ) {
                    rows(group.items)
                }
            }
        }
        .onAppear { prime(keys: keys, pending: pendingKeys) }
        .onChange(of: keys) { _, next in
            if !primed { prime(keys: next, pending: pendingKeys) }
        }
    }

    private func prime(keys: [String], pending: Set<String>) {
        guard !primed, !keys.isEmpty else { return }
        expanded = WarehouseDate.defaultExpandedDates(keys: keys, pending: pending)
        primed = true
    }
}
