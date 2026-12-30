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
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            modeButton(.table, icon: "tablecells", label: "Таблица")
            modeButton(.cards, icon: "rectangle.grid.1x2", label: "Карточки")
        }
        .padding(3)
        .background(VectoTheme.stone, in: Capsule())
        .overlay(Capsule().strokeBorder(VectoTheme.lineStrong, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Вид списка")
    }

    private func modeButton(_ value: VectoViewMode, icon: String, label: String) -> some View {
        let selected = (VectoViewMode(rawValue: mode) ?? .table) == value
        return Button {
            VectoHaptic.tap()
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                mode = value.rawValue
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.white : VectoTheme.toggleIdle)
                .frame(width: 38, height: 30)
                .background {
                    if selected {
                        Capsule()
                            .fill(VectoTheme.ink)
                            .matchedGeometryEffect(id: "viewModeSelection", in: selection)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                    .tracking(0.5)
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
            Rectangle().fill(VectoTheme.line).frame(height: 0.5)
        }
    }

    @ViewBuilder private func tableRow(_ item: Item, index: Int) -> some View {
        let content = row(item, index)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(index.isMultiple(of: 2) ? Color.white : VectoTheme.stone.opacity(0.72))
            .contentShape(Rectangle())
        VStack(spacing: 0) {
            content
            .onTapGesture { onSelect?(item) }
            .cardSwipe(
                leading: leadingSwipe?(item) ?? [],
                trailing: trailingSwipe?(item) ?? []
            )
            if index < items.count - 1 {
                Rectangle().fill(VectoTheme.line).frame(height: 0.5)
                    .padding(.leading, 14)
            }
        }
    }
}

private struct TableChrome: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.solidCard() }
        else { content }
    }
}

struct TableNameCell: View {
    let title: String
    var subtitle: String? = nil
    var tone: Color? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if let tone {
                Circle().fill(tone).frame(width: 6, height: 6)
                    .padding(.top, 6)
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

    var subtitle: String {
        let base = "\(count) поз."
        if pendingCount > 0 { return "\(base) · \(pendingCount) в работе" }
        return base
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
        .background(VectoTheme.stone, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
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
                Rectangle().fill(VectoTheme.line).frame(height: 0.5)
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    private var header: some View {
        Button {
            VectoHaptic.tap()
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
                        if info.pending {
                            Text("В работе")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(VectoTheme.warning)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(VectoTheme.warning.opacity(0.12), in: Capsule())
                                .accessibilityLabel("Есть открытые позиции")
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(VectoTheme.ok)
                                .accessibilityLabel("Все позиции завершены")
                        }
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
                    .animation(.snappy(duration: 0.24), value: expanded)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                    withAnimation(.spring(duration: 0.28, bounce: 0.08)) {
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
                        withAnimation(.spring(duration: 0.28, bounce: 0.08)) {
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
