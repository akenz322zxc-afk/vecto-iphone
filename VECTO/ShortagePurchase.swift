import SwiftUI

struct ShortagePurchaseSheet: View {
    let data: Workspace.Snapshot
    let shortages: [MaterialShortage]
    var title = "Закупка нехватки"
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var party: Int64?
    @State private var lines: [Line]
    @State private var saving = false
    @State private var problem = ""
    @State private var pickingSupplier = false

    private struct Line: Identifiable {
        let id: String
        let item: Material
        var quantity: String
        var price: String
    }

    init(data: Workspace.Snapshot, shortages: [MaterialShortage], title: String = "Закупка нехватки") {
        self.data = data
        self.shortages = shortages
        self.title = title
        let prepared = shortages.compactMap { gap -> Line? in
            guard let item = data.stock.first(where: { $0.name == gap.material }) else { return nil }
            let quote = SupplierQuote.find(item: item, party: nil, prices: data.supplierPrices ?? [:], purchases: data.purchases)
            return Line(id: item.id, item: item, quantity: gap.deficit.editText, price: (quote?.price ?? item.basePrice ?? item.price)?.editText ?? "")
        }
        _lines = State(initialValue: prepared)
    }

    private var drafts: [RecordDraft]? {
        let rows = lines.compactMap { line -> RecordDraft? in
            try? RecordDraft(kind: .purchase, item: line.item, recipe: nil, quantity: line.quantity, price: line.price, party: party)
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
                    PageHeader(title: title, subtitle: "Количество уже заполнено по нехватке. Цену можно поправить.")
                    ChoiceField(title: "Поставщик", value: data.partners?.first { $0.id == party }?.name ?? "", placeholder: "Без поставщика") {
                        pickingSupplier = true
                    }
                    ForEach($lines) { $line in
                        lineCard($line)
                    }
                    if lines.isEmpty {
                        EmptyGlass(icon: "cart", title: "Нечего закупать", text: "Сырьё из нехватки не найдено на складе.")
                    }
                    LabeledContent("Итого", value: total.money(data.currency)).monospacedDigit()
                        .font(.headline.monospacedDigit())
                        .panel()
                    if !problem.isEmpty {
                        Text(problem).foregroundStyle(VectoTheme.danger)
                    }
                }
                .padding(16)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.disabled(saving) } }
            .safeAreaInset(edge: .bottom) {
                StickySaveBar(title: "Создать закупку", busy: saving, enabled: drafts != nil && !store.stale && !store.busy && data.access.allows("purchases")) {
                    Task { await submit() }
                }
            }
            .sheet(isPresented: $pickingSupplier) {
                NavigationStack {
                    DocumentChoices(title: "Поставщик", partners: data.partners ?? [], selection: $party)
                }.vectoSheetChrome()
            }
            .onChange(of: party) { _, next in
                for index in lines.indices {
                    let quote = SupplierQuote.find(item: lines[index].item, party: next, prices: data.supplierPrices ?? [:], purchases: data.purchases)
                    if let price = quote?.price { lines[index].price = price.editText }
                }
            }
        }
    }

    private func lineCard(_ line: Binding<Line>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(line.wrappedValue.item.name)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(VectoTheme.ink)
            Text("Не хватает \(line.wrappedValue.quantity) \(line.wrappedValue.item.unit)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VectoTheme.warning)
            HStack(alignment: .top, spacing: 10) {
                GlassField(title: "Количество, \(line.wrappedValue.item.unit)", text: line.quantity, keyboard: .decimalPad)
                GlassField(title: "Цена, \(data.currency)", text: line.price, keyboard: .decimalPad)
            }
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(VectoTheme.cardLine, lineWidth: 1))
    }

    private func submit() async {
        guard let drafts, !saving, let batch = try? DocumentBatch(drafts) else {
            problem = "Проверьте количество и цену. Можно писать 12,5 или 12.5."
            return
        }
        saving = true
        defer { saving = false }
        VectoHaptic.confirm()
        await store.submit(batch)
        if store.alert == nil || store.alert?.contains("создан") == true || store.alert?.contains("Сохранено") == true {
            store.alert = "Закупка создана"
        }
        dismiss()
    }
}

struct ShortageBanner: View {
    let shortages: [MaterialShortage]
    var canBuy: Bool
    let buyOne: (MaterialShortage) -> Void
    let buyAll: () -> Void

    var body: some View {
        if !shortages.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Не хватает сырья")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(VectoTheme.ink)
                ForEach(shortages) { gap in
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(gap.material)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(VectoTheme.ink)
                            Text("Не хватает \(gap.deficit.display) \(gap.unit)")
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(VectoTheme.warning)
                        }
                        Spacer(minLength: 8)
                        if canBuy {
                            Button("Закупить") { buyOne(gap) }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(VectoTheme.ink, in: Capsule())
                                .buttonStyle(PressableStyle())
                        }
                    }
                }
                if canBuy {
                    Button(action: buyAll) {
                        Text(shortages.count == 1 ? "Закупить нехватку" : "Закупить всю нехватку")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(VectoTheme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(VectoTheme.cardLine, lineWidth: 1))
        }
    }
}
