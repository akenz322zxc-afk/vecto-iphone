import SwiftUI

struct WeightPill: View {
    let quantity: Decimal
    let unit: String
    var editable = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("\(quantity.display) \(unit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if editable {
                    Image(systemName: "pencil")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.copper)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background {
                GlassFill(capsule: true, tint: Color.copper)
            }
            .overlay(GlassRim(capsule: true))
            .clipShape(Capsule())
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
                    HStack(spacing: 12) {
                        SectionGlyph(symbol: product ? "shippingbox" : "square.3.layers.3d")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.name).font(.title3.bold())
                            Text("Сейчас \(live.quantity.display) \(row.unit)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    SegmentedTrack(options: [(QuickWeightDraft.Mode.set, "Установить остаток"),
                                             (.delta, "Добавить / Списать")], value: $draft.mode)
                        .onChange(of: draft.mode) { _, mode in
                            draft.input = mode == .set ? live.quantity.fieldText : "0"
                        }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(draft.mode == .set ? "Новый остаток, \(row.unit)" : "Изменение, \(row.unit)")
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        TextField("0", text: $draft.input)
                            .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                            .keyboardType(draft.mode == .delta ? .numbersAndPunctuation : .decimalPad)
                            .focused($focused)
                            .submitLabel(.done)
                            .padding(14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(GlassRim(cornerRadius: 16))
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(QuickWeightDraft.steps(for: row.unit), id: \.self) { step in
                            Button {
                                VectoHaptic.tap()
                                draft = draft.applying(step)
                            } label: {
                                Text(stepLabel(step))
                                    .font(.headline.monospacedDigit())
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }
                    if let target = draft.target {
                        LabeledContent("Будет на складе", value: "\(target.display) \(row.unit)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .panel()
                    } else if !draft.input.isEmpty {
                        Text("Введите число. Остаток не может стать отрицательным.")
                            .font(.footnote).foregroundStyle(VectoTheme.danger)
                    }
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { noteOpen.toggle() }
                    } label: {
                        Label(noteOpen ? "Скрыть заметку" : "Заметка, если нужна", systemImage: "text.alignleft")
                            .font(.subheadline.weight(.medium))
                    }.buttonStyle(.plain).foregroundStyle(Color.copper)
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
            .onAppear {
                focused = true
            }
        }
        .presentationDetents([.medium, .large])
        .vectoSheetChrome()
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
