import SwiftUI

enum VectoViewMode: String {
    case table
    case cards
}

struct ViewModeToggle: View {
    @AppStorage("vecto.viewMode") private var stored = VectoViewMode.table.rawValue

    var body: some View {
        GlassCluster(spacing: 4) {
            HStack(spacing: 2) {
                modeButton(.table, icon: "tablecells", label: "Таблица")
                modeButton(.cards, icon: "rectangle.grid.1x2", label: "Карточки")
            }
            .padding(3)
        }
        .vectoGlass(Capsule(), interactive: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Вид списка")
    }

    private func modeButton(_ mode: VectoViewMode, icon: String, label: String) -> some View {
        let selected = (VectoViewMode(rawValue: stored) ?? .table) == mode
        return Button {
            VectoHaptic.tap()
            stored = mode.rawValue
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(selected ? Color.white : VectoTheme.mute)
                .frame(width: 36, height: 32)
                .background {
                    if selected { Capsule().fill(VectoTheme.ink) }
                }
                .contentShape(Rectangle())
                .frame(minWidth: 44, minHeight: 44)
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
        .panel(0)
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
        HStack(spacing: 8) {
            ForEach(columns) { column in
                Text(column.title)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(VectoTheme.mute)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: column.flexible || column.width == nil ? .infinity : nil, alignment: column.alignment)
                    .frame(width: column.flexible ? nil : column.width, alignment: column.alignment)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(VectoTheme.line).frame(height: 0.5)
        }
    }

    @ViewBuilder private func tableRow(_ item: Item, index: Int) -> some View {
        let content = row(item, index)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(index.isMultiple(of: 2) ? Color.clear : VectoTheme.stone)
            .contentShape(Rectangle())
            .onTapGesture { onSelect?(item) }
        VStack(spacing: 0) {
            content.cardSwipe(
                leading: leadingSwipe?(item) ?? [],
                trailing: trailingSwipe?(item) ?? []
            )
            if index < items.count - 1 {
                Rectangle().fill(VectoTheme.line).frame(height: 0.5)
                    .padding(.leading, 12)
            }
        }
    }
}

struct TableNameCell: View {
    let title: String
    var subtitle: String? = nil
    var tone: Color? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let tone { StatusDot(tone: tone) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(VectoTheme.muteSoft)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TableValueCell: View {
    let text: String
    var mono = true
    var tone: Color = .primary
    var width: CGFloat? = nil
    var alignment: Alignment = .trailing

    var body: some View {
        Text(text)
            .font(mono ? .subheadline.weight(.medium).monospacedDigit() : .subheadline.weight(.regular))
            .foregroundStyle(tone)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: width, alignment: alignment)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: alignment)
    }
}
