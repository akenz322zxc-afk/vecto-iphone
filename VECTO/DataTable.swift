import SwiftUI

enum DateGroupBulkCommand: Equatable {
    case idle
    case expand
    case collapse
}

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
    @Namespace private var pillNS

    private let halfWidth: CGFloat = 38
    private let pillHeight: CGFloat = 30

    private var current: VectoViewMode {
        VectoViewMode(rawValue: mode) ?? .cards
    }

    var body: some View {
        HStack(spacing: 0) {
            modeButton(.table, icon: "tablecells", label: "Таблица")
            modeButton(.cards, icon: "rectangle.grid.1x2", label: "Карточки")
        }
        .padding(3)
        .frame(width: halfWidth * 2 + 6, height: pillHeight + 6)
        .vectoGlass(Capsule(), interactive: true)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: current)
        .sensoryFeedback(.selection, trigger: current)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Вид списка")
        .accessibilityIdentifier("view.mode")
    }

    private func modeButton(_ value: VectoViewMode, icon: String, label: String) -> some View {
        let selected = current == value
        return Button {
            guard mode != value.rawValue else { return }
            mode = value.rawValue
        } label: {
            Image(systemName: icon)
                .font(.footnote.weight(.medium))
                .foregroundStyle(selected ? Color.white : VectoTheme.toggleIdle)
                .frame(width: halfWidth, height: pillHeight)
                .background {
                    if selected {
                        Capsule()
                            .fill(VectoTheme.ink)
                            .matchedGeometryEffect(id: "view.mode.pill", in: pillNS)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(value == .table ? "view.mode.table" : "view.mode.cards")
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
        VStack(spacing: 0) {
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
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: column.flexible ? .infinity : nil, alignment: column.alignment)
                    .frame(width: column.width, alignment: column.alignment)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 18)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            ListHairline(inset: 0)
        }
    }

    @ViewBuilder private func tableRow(_ item: Item, index: Int) -> some View {
        VStack(spacing: 0) {
            row(item, index)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { onSelect?(item) }
                .accessibilityIdentifier("list.row.\(String(describing: item.id))")
                .vectoSwipe(
                    leading: leadingSwipe?(item) ?? [],
                    trailing: trailingSwipe?(item) ?? []
                )
            if index < items.count - 1 {
                Divider()
                    .padding(.leading, 16)
            }
        }
        .background(Color(.secondarySystemGroupedBackground))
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
        if enabled {
            content
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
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
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.tail)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .allowsTightening(true)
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
            .font(mono ? .body.monospacedDigit() : .body)
            .foregroundStyle(tone == VectoTheme.ink ? Color.primary : tone)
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

struct DateGroupHeader: View {
    let info: DateGroupInfo
    var expanded: Bool
    var pendingTitle: String = "В работе"

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(info.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .textCase(nil)
                HStack(spacing: 6) {
                    Text(info.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    VectoStatusCapsule(text: info.pending ? pendingTitle : "Готово", tone: info.pending ? VectoTheme.warning : VectoTheme.ok)
                }
            }
            Spacer(minLength: 8)
            if let total = info.total, !total.isEmpty {
                Text(total)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(info.title), \(info.subtitle)")
        .accessibilityValue(expanded ? "Развёрнуто" : "Свёрнуто")
        .accessibilityIdentifier("date.group.header.\(info.id)")
    }
}

struct DateGroupedBoard<Item: Identifiable, Rows: View>: View {
    let items: [Item]
    let date: (Item) -> String
    let pending: (Item) -> Bool
    let total: ([Item]) -> String?
    var pendingTitle: String = "В работе"
    var bulkCommand: DateGroupBulkCommand = .idle
    var onBulkConsumed: (() -> Void)? = nil
    @ViewBuilder var rows: ([Item]) -> Rows
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var expanded: Set<String> = []
    @State private var primed = false

    private var groups: [(key: String, items: [Item])] {
        WarehouseDate.grouped(items, date: date)
    }

    var body: some View {
        let grouped = groups
        let keys = grouped.map(\.key)
        let pendingKeys = Set(grouped.filter { $0.items.contains(where: pending) }.map(\.key))
        Section {
            ForEach(grouped, id: \.key) { group in
                let info = DateGroupInfo(
                    id: group.key,
                    title: WarehouseDate.sectionTitle(group.key),
                    count: group.items.count,
                    pendingCount: group.items.filter(pending).count,
                    total: total(group.items),
                    pending: group.items.contains(where: pending)
                )
                let isOpen = expanded.contains(group.key)
                Button {
                    toggle(group.key)
                } label: {
                    DateGroupHeader(info: info, expanded: isOpen, pendingTitle: pendingTitle)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("date.group.header.\(group.key)")
                .accessibilityValue(isOpen ? "Развёрнуто" : "Свёрнуто")
                .listRowInsets(EdgeInsets(top: 4, leading: VectoTheme.pageInset, bottom: 4, trailing: VectoTheme.pageInset))
                if isOpen {
                    rows(group.items)
                }
            }
        }
        .onAppear { prime(keys: keys, pending: pendingKeys) }
        .onChange(of: keys) { _, next in
            if !primed { prime(keys: next, pending: pendingKeys) }
        }
        .onChange(of: bulkCommand) { _, command in
            apply(command, keys: keys)
        }
    }

    private func toggle(_ key: String) {
        let update = {
            if expanded.contains(key) { expanded.remove(key) }
            else { expanded.insert(key) }
        }
        if reduceMotion { update() }
        else { withAnimation(.snappy(duration: 0.22), update) }
    }

    private func apply(_ command: DateGroupBulkCommand, keys: [String]) {
        switch command {
        case .idle:
            return
        case .expand:
            expanded = Set(keys)
        case .collapse:
            expanded = []
        }
        onBulkConsumed?()
    }

    private func prime(keys: [String], pending: Set<String>) {
        guard !primed, !keys.isEmpty else { return }
        expanded = WarehouseDate.defaultExpandedDates(keys: keys, pending: pending)
        primed = true
    }
}
