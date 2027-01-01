import SwiftUI
import UIKit

struct WeightPill: View {
    let quantity: Decimal
    let unit: String
    var editable = true
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text("\(quantity.display) \(unit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if editable {
                    Image(systemName: "pencil")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(VectoTheme.mute)
                }
            }
            .padding(.horizontal, 10)
            .frame(minWidth: compact ? 80 : nil, minHeight: 36)
            .background(VectoTheme.pillFill, in: Capsule())
            .overlay(Capsule().strokeBorder(VectoTheme.pillLine, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!editable)
        .accessibilityLabel(editable ? "Изменить остаток \(quantity.display) \(unit)" : "Остаток \(quantity.display) \(unit)")
        .accessibilityIdentifier("stock.pill")
    }
}

struct QuickWeightEditor: View {
    let row: Material
    let product: Bool
    let data: Workspace.Snapshot
    var items: [Material] = []

    var body: some View {
        InlineStockEditor(current: row, items: items.isEmpty ? [row] : items, product: product, data: data)
    }
}

struct InlineStockEditor: View {
    let items: [Material]
    let product: Bool
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var current: Material
    @State private var input: String
    @State private var saving = false
    @State private var problem = ""
    @State private var chipTick = 0
    @State private var savedTick = 0
    @State private var selectAll = true
    @State private var request = UUID()
    @FocusState private var focused: Bool

    init(current: Material, items: [Material], product: Bool, data: Workspace.Snapshot) {
        self.items = items
        self.product = product
        self.data = data
        _current = State(initialValue: current)
        _input = State(initialValue: current.quantity.editText)
    }

    private var live: Material {
        let rows = product ? (store.data?.products ?? data.products ?? []) : (store.data?.stock ?? data.stock)
        return rows.first { $0.id == current.id } ?? current
    }

    private var parsed: Decimal? { Decimal.input(input) }
    private var changed: Bool { parsed != nil && parsed != live.quantity }
    private var canSave: Bool { !saving && !store.stale && parsed != nil && changed && live.revision?.isEmpty == false }
    private var nextItem: Material? {
        guard let index = items.firstIndex(where: { $0.id == current.id }), index + 1 < items.count else { return nil }
        return items[index + 1]
    }

    private var deltaText: String? {
        guard let next = parsed, next != live.quantity else { return nil }
        let delta = next - live.quantity
        let sign = delta > 0 ? "+" : "−"
        return "→ \(next.display) \(current.unit) (\(sign)\(abs(delta).display) \(current.unit))"
    }

    private var deltaColor: Color {
        guard let next = parsed else { return VectoTheme.muteInk }
        return next >= live.quantity ? VectoTheme.ok : VectoTheme.warning
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            quantityRow
            chipRow
            if !problem.isEmpty {
                Text(problem).font(.footnote.weight(.medium)).foregroundStyle(VectoTheme.danger)
            }
            if store.stale {
                Label("Нет связи со складом", systemImage: "wifi.slash")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(VectoTheme.muteInk)
            }
            actionRow
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(Color.white)
        .onAppear {
            selectAll = true
            focused = true
        }
        .sensoryFeedback(.impact(weight: .light), trigger: chipTick)
        .sensoryFeedback(.success, trigger: savedTick)
        .presentationDetents([.height(268)])
        .presentationDragIndicator(.visible)
        .vectoSheetChrome()
        .vectoKeyboard(submitTitle: "Готово") {
            Task { await save(advance: false) }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(current.name)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text("Сейчас: \(live.quantity.display) \(current.unit)")
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(VectoTheme.muteInk)
                    if let deltaText {
                        Text(deltaText)
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(deltaColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            Spacer(minLength: 8)
            Button("Закрыть") { dismiss() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(VectoTheme.ink)
                .disabled(saving)
        }
    }

    private var quantityRow: some View {
        HStack(spacing: 8) {
            SelectAllDecimalField(text: $input, selectAll: $selectAll)
                .frame(maxWidth: .infinity, maxHeight: 52, alignment: .leading)
            Text(current.unit)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(VectoTheme.ink)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(VectoTheme.stoneDeep, in: Capsule())
            if !input.isEmpty {
                Button {
                    input = ""
                    selectAll = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(VectoTheme.muteSoft)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Очистить")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(focused ? VectoTheme.ink : VectoTheme.cardLine, lineWidth: 1)
        )
    }

    private var chipRow: some View {
        HStack(spacing: 8) {
            ForEach(QuickWeightDraft.quickAdjustments, id: \.self) { step in
                chip(step > 0 ? "+\(step.display)" : "−\(abs(step).display)") {
                    applyChip(step)
                }
            }
            chip("0") { applyZero() }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button {
                Task { await save(advance: false) }
            } label: {
                Text(saving ? "Сохраняем…" : "Сохранить")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(canSave ? Color.white : VectoTheme.muteInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(canSave ? VectoTheme.ink : VectoTheme.disabledFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .disabled(!canSave)

            if nextItem != nil {
                Button {
                    Task { await save(advance: true) }
                } label: {
                    Text(changed ? "Сохранить и дальше →" : "Дальше →")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(VectoTheme.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 48)
                        .background(VectoTheme.stone, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VectoTheme.fieldLine, lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
                .disabled(saving || store.stale || (changed && parsed == nil))
            }
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(VectoTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(VectoTheme.fieldLine, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .disabled(saving || store.stale)
    }

    private func applyChip(_ step: Decimal) {
        chipTick += 1
        VectoHaptic.tap()
        let base = Decimal.input(input) ?? live.quantity
        input = max(0, base + step).editText
        selectAll = true
    }

    private func applyZero() {
        chipTick += 1
        VectoHaptic.tap()
        input = Decimal.zero.editText
        selectAll = true
    }

    private func save(advance: Bool) async {
        if changed {
            guard let next = parsed, let revision = live.revision, !revision.isEmpty, !saving else { return }
            let draft = StockEditDraft(original: live, product: product, quantity: next.fieldText, price: "")
            guard let change = draft.correction(for: live) else { return }
            saving = true
            defer { saving = false }
            VectoHaptic.confirm()
            do {
                try await store.correct(change, product: product, key: request)
                request = UUID()
                savedTick += 1
                VectoHaptic.success()
            } catch is CancellationError {
                return
            } catch let err {
                if case StockError.changed = err { problem = SyncPolicy.conflictFallback }
                else if case StockError.conflict(let message) = err { problem = message }
                else if case StockError.forbidden = err { problem = "Для редактирования нужны права сотрудника." }
                else { problem = (err as? LocalizedError)?.errorDescription ?? "Сохранение не подтверждено. Проверьте остаток перед повтором." }
                return
            }
        }
        if advance, let next = nextItem {
            current = next
            input = next.quantity.editText
            selectAll = true
            focused = true
            problem = ""
            return
        }
        if !advance { dismiss() }
    }
}

private struct SelectAllDecimalField: UIViewRepresentable {
    @Binding var text: String
    @Binding var selectAll: Bool

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, selectAll: $selectAll) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .decimalPad
        field.font = .monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
        field.textColor = UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1)
        field.adjustsFontSizeToFitWidth = true
        field.minimumFontSize = 18
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        DispatchQueue.main.async {
            field.becomeFirstResponder()
            field.selectAll(nil)
        }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.selectAll = $selectAll
        if field.text != text { field.text = text }
        if !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
        if selectAll {
            DispatchQueue.main.async {
                field.selectAll(nil)
                if context.coordinator.selectAll.wrappedValue {
                    context.coordinator.selectAll.wrappedValue = false
                }
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var selectAll: Binding<Bool>
        init(text: Binding<String>, selectAll: Binding<Bool>) {
            self.text = text
            self.selectAll = selectAll
        }

        @objc func changed(_ field: UITextField) {
            let raw = field.text ?? ""
            let normalized = raw.replacingOccurrences(of: ".", with: ",")
            if field.text != normalized { field.text = normalized }
            text.wrappedValue = normalized
        }
    }
}

private func abs(_ value: Decimal) -> Decimal {
    value < 0 ? -value : value
}
