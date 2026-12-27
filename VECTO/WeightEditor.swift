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
                    .font(.system(size: compact ? 14.5 : 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if editable {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(VectoTheme.mute)
                }
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 36)
            .background(VectoTheme.pillFill, in: Capsule())
            .overlay(Capsule().strokeBorder(VectoTheme.pillLine, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!editable)
        .accessibilityLabel(editable ? "Изменить остаток \(quantity.display) \(unit)" : "Остаток \(quantity.display) \(unit)")
    }
}

struct QuickWeightEditor: View {
    let row: Material
    let product: Bool
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var draft: QuickWeightDraft
    @State private var saving = false
    @State private var problem = ""
    @State private var chipTick = 0
    @State private var selectAll = true
    @State private var request = UUID()

    init(row: Material, product: Bool, data: Workspace.Snapshot) {
        self.row = row
        self.product = product
        self.data = data
        var start = QuickWeightDraft(original: row, product: product)
        start.input = row.quantity.fieldText
        _draft = State(initialValue: start)
    }

    private var live: Material {
        let rows = product ? (store.data?.products ?? data.products ?? []) : (store.data?.stock ?? data.stock)
        return rows.first { $0.id == row.id } ?? row
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                header
                quantityRow
                chipRow
                if !problem.isEmpty {
                    Text(problem).font(.system(size: 13, weight: .medium)).foregroundStyle(VectoTheme.danger)
                }
                if store.stale {
                    Label("Нет связи со складом", systemImage: "wifi.slash")
                        .font(.system(size: 13, weight: .medium))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Backdrop())
            .toolbar(.hidden, for: .navigationBar)
            .vectoKeyboard(submitTitle: "Готово") {
                Task { await save() }
            }
        }
        .onAppear { selectAll = true }
        .sensoryFeedback(.impact(weight: .light), trigger: chipTick)
        .presentationDetents([.height(270)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(1)
                Text("Сейчас: \(live.quantity.display) \(row.unit)")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(VectoTheme.mute)
            }
            Spacer(minLength: 8)
            Button("Закрыть") { dismiss() }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(VectoTheme.mute)
                .disabled(saving)
        }
    }

    private var quantityRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                SelectAllDecimalField(text: $draft.input, selectAll: $selectAll)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                Text(row.unit)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(VectoTheme.mute)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(VectoTheme.stoneDeep, in: Capsule())
                if !draft.input.isEmpty {
                    Button {
                        draft.input = ""
                        selectAll = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(VectoTheme.muteSoft)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Очистить")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(VectoTheme.stone, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(VectoTheme.lineStrong, lineWidth: 1)
            )
            Button {
                Task { await save() }
            } label: {
                Text(saving ? "…" : "Сохранить")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(VectoTheme.ink, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(saving || store.stale || draft.correction(for: live) == nil)
            .opacity(saving || store.stale || draft.correction(for: live) == nil ? 0.38 : 1)
        }
    }

    private var chipRow: some View {
        HStack(spacing: 8) {
            ForEach(QuickWeightDraft.quickAdjustments, id: \.self) { step in
                chip(step > 0 ? "+\(step.display)" : step.display) {
                    applyChip(step)
                }
            }
            chip("0") { applyZero() }
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(VectoTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(VectoTheme.pillFill, in: Capsule())
                .overlay(Capsule().strokeBorder(VectoTheme.pillLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(saving || store.stale)
    }

    private func applyChip(_ step: Decimal) {
        chipTick += 1
        VectoHaptic.tap()
        var next = QuickWeightDraft(original: live, product: product)
        next.input = (Decimal.input(draft.input) ?? live.quantity).fieldText
        draft = next.applying(step)
        Task { await save() }
    }

    private func applyZero() {
        chipTick += 1
        VectoHaptic.tap()
        var next = QuickWeightDraft(original: live, product: product)
        draft = next.zeroed()
        Task { await save() }
    }

    private func save() async {
        guard let change = draft.correction(for: live), !saving else { return }
        if draft.target == live.quantity {
            dismiss()
            return
        }
        saving = true
        defer { saving = false }
        VectoHaptic.confirm()
        dismiss()
        do {
            try await store.correct(change, product: product, key: request)
            VectoHaptic.success()
        } catch let err {
            if case StockError.changed = err { store.alert = SyncPolicy.conflictFallback }
            else if case StockError.conflict(let message) = err { store.alert = message }
            else if case StockError.forbidden = err { store.alert = "Для редактирования нужны права сотрудника." }
            else { store.alert = (err as? LocalizedError)?.errorDescription ?? "Сохранение не подтверждено. Проверьте остаток перед повтором." }
        }
    }
}

private struct SelectAllDecimalField: UIViewRepresentable {
    @Binding var text: String
    @Binding var selectAll: Bool

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, selectAll: $selectAll) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .decimalPad
        field.font = .monospacedDigitSystemFont(ofSize: 25, weight: .semibold)
        field.textColor = UIColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1)
        field.adjustsFontSizeToFitWidth = true
        field.minimumFontSize = 18
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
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
            text.wrappedValue = field.text ?? ""
        }
    }
}
