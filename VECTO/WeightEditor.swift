import SwiftUI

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
                    .font(.system(size: compact ? 13.5 : 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if editable {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(VectoTheme.muteSoft)
                }
            }
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: compact ? 32 : 36)
            .background(VectoTheme.stone, in: Capsule())
            .overlay(Capsule().strokeBorder(VectoTheme.line, lineWidth: 0.5))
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
    @State private var noteOpen = false
    @State private var note = ""
    @State private var saving = false
    @State private var problem = ""
    @FocusState private var focused: Bool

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
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    SegmentedTrack(options: [(QuickWeightDraft.Mode.set, "Установить остаток"),
                                             (.delta, "Добавить / Списать")], value: $draft.mode)
                        .onChange(of: draft.mode) { _, mode in
                            draft.input = mode == .set ? live.quantity.fieldText : "0"
                        }
                    quantityField
                    stepGrid
                    preview
                    noteToggle
                    if noteOpen {
                        GlassField(title: "Заметка", hint: "Необязательно", text: $note, axis: .vertical)
                    }
                    if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(VectoTheme.danger) }
                    if store.stale { Label("Нет связи со складом", systemImage: "wifi.slash").font(.footnote) }
                }.padding(20)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle("Быстрый остаток")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.disabled(saving) }
            }
            .safeAreaInset(edge: .bottom) {
                StickySaveBar(title: "Сохранить", busy: saving, enabled: draft.correction(for: live) != nil && !store.stale) {
                    Task { await save() }
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
        .vectoSheetChrome()
    }

    private var header: some View {
        HStack(spacing: 12) {
            SectionGlyph(symbol: product ? "shippingbox" : "square.3.layers.3d")
            VStack(alignment: .leading, spacing: 3) {
                Text(row.name).font(.title3.bold())
                Text("Сейчас \(live.quantity.display) \(row.unit)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var quantityField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.mode == .set ? "Новый остаток, \(row.unit)" : "Изменение, \(row.unit)")
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            TextField("0", text: $draft.input)
                .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                .keyboardType(draft.mode == .delta ? .numbersAndPunctuation : .decimalPad)
                .focused($focused)
                .submitLabel(.done)
                .padding(14)
                .background(VectoTheme.stone, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(VectoTheme.line, lineWidth: 1))
        }
    }

    private var stepGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(QuickWeightDraft.steps(for: row.unit), id: \.self) { step in
                Button {
                    VectoHaptic.tap()
                    draft = draft.applying(step)
                } label: {
                    Text(stepLabel(step))
                        .font(.headline.monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(VectoTheme.stone, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VectoTheme.line, lineWidth: 0.5))
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let target = draft.target {
            LabeledContent("Будет на складе", value: "\(target.display) \(row.unit)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .panel()
        } else if !draft.input.isEmpty {
            Text("Введите число. Остаток не может стать отрицательным.")
                .font(.footnote).foregroundStyle(VectoTheme.danger)
        }
    }

    private var noteToggle: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { noteOpen.toggle() }
        } label: {
            Label(noteOpen ? "Скрыть заметку" : "Заметка, если нужна", systemImage: "text.alignleft")
                .font(.subheadline.weight(.medium))
        }.buttonStyle(.plain).foregroundStyle(VectoTheme.ink)
    }

    private func stepLabel(_ step: Decimal) -> String {
        let value = step.display
        return step > 0 ? "+\(value)" : value
    }

    private func save() async {
        guard let change = draft.correction(for: live), !saving else { return }
        saving = true
        defer { saving = false }
        VectoHaptic.confirm()
        do {
            try await store.correct(change, product: product, key: UUID())
            VectoHaptic.success()
            dismiss()
        } catch let err {
            if case StockError.changed = err { problem = "Запись изменилась. Откройте форму снова." }
            else if case StockError.forbidden = err { problem = "Для редактирования нужны права сотрудника." }
            else { problem = "Сохранение не подтверждено. Проверьте остаток перед повтором." }
        }
    }
}
