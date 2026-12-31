import SwiftUI

struct BulkSaleSheet: View {
    @EnvironmentObject private var store: Workspace
    private var data: Workspace.Snapshot {
        store.data ?? Workspace.Snapshot(access: Access(sections: []), stock: [], purchases: [], production: [], products: nil, partners: nil, settings: nil, recipes: nil, sales: nil)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var party: Int64?
    @State private var query = ""
    @State private var lines: [SaleCartLine] = []
    @State private var problem = ""
    @State private var saving = false
    @State private var confirm = false

    private struct SaleCartLine: Identifiable {
        let id: String
        let item: Material
        var quantity: String
        var price: String
    }

    private var products: [Material] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (data.products ?? []).filter {
            $0.quantity > 0 && (term.isEmpty || $0.name.localizedStandardContains(term))
        }
    }

    private var drafts: [RecordDraft]? {
        let rows = lines.compactMap { line -> RecordDraft? in
            try? RecordDraft(kind: .sale, item: line.item, recipe: nil, quantity: line.quantity, price: line.price, party: party)
        }
        return rows.count == lines.count && !rows.isEmpty ? rows : nil
    }

    private var total: Decimal {
        lines.reduce(Decimal.zero) { sum, line in
            guard let quantity = Decimal.input(line.quantity), let price = Decimal.input(line.price) else { return sum }
            return sum + (quantity * price).moneyRounded
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    customerPicker
                    catalogSection
                    cartSection
                    problemBanner
                }.padding(16)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle("Продажа списком")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.disabled(saving) } }
            .safeAreaInset(edge: .bottom) { checkoutBar }
            .confirmationDialog("Создать продажу на \(total.money(data.currency))?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Создать") { Task { await submit() } }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    private var header: some View {
        PageHeader(title: "Продажа списком", subtitle: "Несколько позиций, покупатель и сумма до подтверждения")
    }

    private var customerPicker: some View {
        NavigationLink {
            DocumentChoices(title: "Покупатель", partners: data.partners ?? [], selection: $party)
        } label: {
            HStack {
                Text("Покупатель").foregroundStyle(.secondary)
                Spacer()
                Text(data.partners?.first { $0.id == party }?.name ?? "Без покупателя")
                    .foregroundStyle(Color.copper)
                Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 44)
        }.buttonStyle(PressableStyle()).panel()
    }

    @ViewBuilder private var catalogSection: some View {
        SearchCapsule(prompt: "Найти продукцию", text: $query)
        ForEach(products) { row in
            productRow(row)
        }
        if products.isEmpty {
            EmptyGlass(icon: "shippingbox", title: "Нет продукции", text: "На складе нет позиций для продажи.")
        }
    }

    private func productRow(_ row: Material) -> some View {
        let selected = lines.contains { $0.id == row.id }
        return Button { toggle(row) } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.copper : Color.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.name).font(.headline).foregroundStyle(.primary)
                    Text("\(row.quantity.display) \(row.unit) · \((row.price ?? 0).money(data.currency))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
            }.panel()
        }.buttonStyle(PressableStyle())
    }

    @ViewBuilder private var cartSection: some View {
        if !lines.isEmpty {
            Text("Корзина · \(String(lines.count))").font(.headline)
            ForEach($lines) { $line in
                cartLine($line)
            }
            LabeledContent("Итого", value: total.money(data.currency)).monospacedDigit()
                .font(.headline.monospacedDigit()).panel()
        }
    }

    private func cartLine(_ line: Binding<SaleCartLine>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(line.wrappedValue.item.name).font(.headline)
            HStack(spacing: 10) {
                stepper(line.quantity, unit: line.wrappedValue.item.unit)
                GlassField(title: "Цена", text: line.price, keyboard: .decimalPad)
            }
            if Decimal.input(line.wrappedValue.quantity) == nil || Decimal.input(line.wrappedValue.price) == nil {
                Text("Проверьте количество и цену. Можно писать 12,5 или 12.5.")
                    .font(.footnote).foregroundStyle(VectoTheme.danger)
            }
        }.panel()
        .cardSwipe(rowID: "bulk-sale-\(line.wrappedValue.id)", trailing: [CardSwipeAction("Убрать", icon: "trash", destructive: true, run: {
            lines.removeAll { $0.id == line.wrappedValue.id }
        })])
    }

    @ViewBuilder private var problemBanner: some View {
        if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
    }

    private var checkoutBar: some View {
        StickySaveBar(title: "Подтвердить продажу", busy: saving, enabled: drafts != nil && !store.stale && !store.busy) {
            confirm = true
        }
    }

    private func stepper(_ quantity: Binding<String>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Количество, \(unit)").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
            HStack {
                Button {
                    bump(quantity, -1)
                } label: { Image(systemName: "minus").frame(width: 36, height: 36) }
                TextField("0", text: quantity)
                    .keyboardType(.decimalPad)
                    .submitLabel(.done)
                    .multilineTextAlignment(.center)
                    .font(.headline.monospacedDigit())
                Button {
                    bump(quantity, 1)
                } label: { Image(systemName: "plus").frame(width: 36, height: 36) }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 46)
            .vectoGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
        }
    }

    private func bump(_ quantity: Binding<String>, _ delta: Decimal) {
        let current = Decimal.input(quantity.wrappedValue) ?? 0
        quantity.wrappedValue = max(0, current + delta).fieldText
        VectoHaptic.tap()
    }

    private func toggle(_ row: Material) {
        if let index = lines.firstIndex(where: { $0.id == row.id }) {
            lines.remove(at: index)
        } else {
            lines.append(SaleCartLine(id: row.id, item: row, quantity: "1", price: row.price?.fieldText ?? ""))
        }
        VectoHaptic.tap()
    }

    private func submit() async {
        guard let drafts, !saving, let batch = try? DocumentBatch(drafts) else {
            problem = "Проверьте количество, цену и остатки."
            return
        }
        saving = true
        defer { saving = false }
        VectoHaptic.confirm()
        await store.submit(batch)
        dismiss()
    }
}
