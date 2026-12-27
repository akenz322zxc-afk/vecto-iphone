import SwiftUI

struct SectionGlyph: View {
    let symbol: String
    var hue: Color = .copper
    var body: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .medium))
            .foregroundStyle(hue).frame(width: 36, height: 36)
            .background(hue.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct InventorySummary: View {
    let data: Workspace.Snapshot
    let show: () -> Void
    let shortage: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @State private var supplier: Int64?
    var body: some View {
        let stock = StockSummary(data.stock, minimum: data.minimum)
        let valuation = InventoryValuation(stock: data.stock, lots: data.stockLots, supplier: supplier)
        let parties = (data.partners ?? []).filter { partner in
            data.stockLots?.items.contains { item in item.lots.contains { $0.partyId?.value == String(partner.id) } } == true
        }
        VStack(spacing: 14) {
            Button(action: show) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Стоимость сырья").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        if let total = valuation.total {
                            Text("\(total.display) \(data.currency)")
                                .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                                .minimumScaleFactor(0.78).fixedSize(horizontal: false, vertical: true)
                            Text(valuation.unpriced > 0 ? "Без цены · \(String(valuation.unpriced)) поз." :
                                 (supplier == nil ? "По средним ценам партий" : "По партиям поставщика"))
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("Нет оценки").font(.title2.bold())
                        }
                    }
                    Spacer(minLength: 0)
                    if !type.isAccessibilitySize && stock.total > 0 {
                        stockRing(Double(stock.inStock) / Double(stock.total))
                    }
                }.contentShape(Rectangle())
            }
            if !parties.isEmpty {
                Picker("Стоимость по", selection: $supplier) {
                    Text("Все поставщики · средняя").tag(nil as Int64?)
                    ForEach(parties, id: \.id) { party in Text(party.name).tag(Optional(party.id)) }
                }
                .tint(.copper).padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: parties.map(\.id)) { _, ids in
                    if let supplier, !ids.contains(supplier) { self.supplier = nil }
                }
            }
            Divider()
            HStack(spacing: 8) {
                Button(action: show) { stat("В наличии", "\(stock.inStock) из \(stock.total)", .primary) }
                Divider().frame(height: 32)
                Button(action: shortage) { stat("Ниже нормы", String(stock.low - stock.empty), .copper) }
                Divider().frame(height: 32)
                Button(action: shortage) { stat("Нет запаса", String(stock.empty), stock.empty > 0 ? .red : .secondary) }
            }
        }.buttonStyle(.plain).panel()
    }
    private func stockRing(_ ratio: Double) -> some View {
        let percent = Int((ratio * 100).rounded())
        return ZStack {
            Circle().stroke(VectoTheme.ringTrack, lineWidth: 7)
            Circle().trim(from: 0, to: CGFloat(ratio))
                .stroke(
                    LinearGradient(colors: [Color(red: 0.153, green: 0.153, blue: 0.165), VectoTheme.ink],
                                   startPoint: .bottomLeading, endPoint: .topTrailing),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Text("\(percent)%")
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(VectoTheme.ink)
        }
        .frame(width: 64, height: 64)
        .padding(4)
        .accessibilityLabel("Доля позиций в наличии \(percent)%")
    }
    private func stat(_ name: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(name).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }
}


struct InventoryValue: View {
    let row: Material
    let data: Workspace.Snapshot
    var product = false
    @Binding var supplier: Int64?
    private var lots: StockLots.Item? { data.stockLots?.items.first { $0.name == row.name } }
    private var selected: (quantity: Decimal, value: Decimal?, average: Decimal?) {
        if !product, let lots { return lots.selection(supplier) }
        return (row.quantity, row.price.map { row.quantity * $0 }, row.price)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !product, let lots, !lots.lots.isEmpty {
                Picker("Оценка остатка", selection: $supplier) {
                    Text("Все партии · средняя").tag(nil as Int64?)
                    ForEach(data.partners?.filter { partner in
                        lots.lots.contains { $0.partyId?.value == String(partner.id) }
                    } ?? [], id: \.id) { party in
                        Text(party.name).tag(Optional(party.id))
                    }
                }.tint(.copper)
            }
            HStack(alignment: .top, spacing: 12) {
                metric("Остаток", "\(selected.quantity.display) \(row.unit)")
                Spacer(minLength: 0)
                metric(product ? "Цена" : "Средняя цена", selected.average.map { "\($0.display) \(data.currency)" } ?? "—")
            }
            Divider()
            HStack {
                Text("Стоимость остатка").font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(selected.value.map { "\($0.display) \(data.currency)" } ?? "—")
                    .font(.headline.monospacedDigit()).multilineTextAlignment(.trailing)
            }
            if !product, let lots, let supplier {
                ForEach(Array(lots.lots.enumerated().filter { $0.element.partyId?.value == String(supplier) }), id: \.offset) { entry in
                    HStack {
                        Text("\(entry.element.quantity.display) \(row.unit)").font(.subheadline)
                        Spacer()
                        Text(entry.element.price.map { "\($0.display) \(data.currency) / \(row.unit)" } ?? "—")
                            .foregroundStyle(.secondary).font(.caption.monospacedDigit())
                    }
                }
            }
        }.panel()
    }
    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit()).fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum StockEditField: Hashable {
    case quantity, price, supplierPrice
}

struct StockEditor: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    let row: Material
    let product: Bool
    let data: Workspace.Snapshot
    @FocusState private var focused: StockEditField?
    @State private var quantity = ""
    @State private var amount = ""
    @State private var supplierAmount = ""
    @State private var supplier: Int64?
    @State private var priceParty: Int64?
    @State private var supplierMode = true
    @State private var request = UUID()
    @State private var confirm = false
    @State private var saving = false
    @State private var problem = ""
    @State private var stopped = false

    private var oldPrice: Decimal? { product ? row.price : (row.basePrice ?? row.price) }
    private var change: StockCorrection? {
        StockCorrection(row: row, product: product, quantity: quantity, amount: amount)
    }
    private var supplierQuote: SupplierQuote? {
        guard let priceParty else { return nil }
        return SupplierQuote.find(item: row, party: priceParty, prices: data.supplierPrices ?? [:], purchases: data.purchases)
    }
    private var newSupplierPrice: Decimal? {
        guard let priceParty, data.supplierPrices != nil, let value = Decimal.input(supplierAmount),
              value != data.supplierPrices?[String(priceParty)]?[row.name] else { return nil }
        return value
    }
    private var valid: Bool { supplierMode ? newSupplierPrice != nil : change != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        SectionGlyph(symbol: product ? "shippingbox" : "square.3.layers.3d")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.name).font(.title3.bold())
                            Text(product ? "Продукция" : "Сырьё · \(row.unit)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    InventoryValue(row: row, data: data, product: product, supplier: $supplier)
                    if !product, data.supplierPrices != nil, data.partners?.isEmpty == false {
                        Picker("Редактирование", selection: $supplierMode) {
                            Text("Остаток и цена").tag(false)
                            Text("Цена поставщика").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    if supplierMode {
                        VStack(alignment: .leading, spacing: 12) {
                            NavigationLink {
                                DocumentChoices(title: "Поставщик", partners: data.partners ?? [], selection: $priceParty)
                            } label: {
                                HStack {
                                    Label("Поставщик", systemImage: "truck.box")
                                    Spacer()
                                    Text(data.partners?.first { $0.id == priceParty }?.name ?? "Выбрать").foregroundStyle(Color.copper)
                                    Image(systemName: "chevron.right").font(.caption)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if let quote = supplierQuote {
                                LabeledContent(quote.source, value: "\(quote.price.display) \(data.currency)")
                            }
                        }.panel()
                        .onChange(of: priceParty) { _, _ in supplierAmount = supplierQuote?.price.fieldText ?? "" }
                        if priceParty != nil {
                            field("Новая закупочная цена", supplierQuote?.price, "\(data.currency) / \(row.unit)", $supplierAmount)
                            Text("Для следующих закупок. Стоимость принятых партий сохранится.").font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            field("Фактический остаток", row.quantity, row.unit, $quantity, focus: .quantity)
                            if oldPrice != nil {
                                Divider()
                                field(product ? "Цена" : "Базовая цена", oldPrice, "\(data.currency) / \(row.unit)", $amount, focus: .price)
                            }
                        }.panel()
                        if !product {
                            Text("Средняя цена рассчитывается по партиям. Правка общего остатка не является приёмкой от поставщика.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if let change {
                            VStack(spacing: 10) {
                                if let delta = change.change {
                                    LabeledContent("Остаток", value: "\(row.quantity.display) → \((row.quantity + delta).display) \(row.unit)")
                                }
                                if let next = change.price ?? change.basePrice, let oldPrice {
                                    LabeledContent("Цена", value: "\(oldPrice.display) → \(next.display) \(data.currency)")
                                }
                            }.font(.subheadline.weight(.medium).monospacedDigit()).panel()
                        }
                    }
                    if !problem.isEmpty { Text(problem).font(.callout).foregroundStyle(.red) }
                    if store.stale { Label("Нет связи со складом", systemImage: "wifi.slash").font(.callout) }
                }.padding(18)
            }.vectoKeyboardChrome().background(Backdrop())
            .navigationTitle("Настройки позиции").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() }.disabled(saving) }
            }
            .safeAreaInset(edge: .bottom, spacing: 8) {
                Button { confirm = true } label: {
                    Label(saving ? "Сохраняем…" : "Сохранить", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 30)
                }.vectoAction().controlSize(.regular).padding(.horizontal, 18).padding(.bottom, 8)
                    .disabled(!valid || saving || store.busy || store.stale || stopped)
                    .opacity((!valid || saving || store.busy || store.stale || stopped) ? 0.38 : 1)
            }
            .alert("Сохранить изменения?", isPresented: $confirm) {
                Button("Сохранить") { Task { await save() } }
                Button("Отмена", role: .cancel) {}
            } message: { Text(row.name) }
        }.interactiveDismissDisabled(saving || valid)
    }

    private func field(_ label: String, _ old: Decimal?, _ suffix: String, _ value: Binding<String>, focus: StockEditField = .supplierPrice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            HStack {
                TextField(old?.fieldText ?? "0", text: value).font(.title2.bold().monospacedDigit())
                    .keyboardType(.decimalPad).accessibilityLabel(label).disabled(saving || stopped)
                    .focused($focused, equals: focus)
                    .submitLabel(focus == .quantity && oldPrice != nil ? .next : .done)
                    .onSubmit {
                        if focus == .quantity, oldPrice != nil { focused = .price }
                        else { focused = nil; Keyboard.dismiss() }
                    }
                Text(suffix).font(.callout).foregroundStyle(.secondary)
            }.padding(12).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            if !value.wrappedValue.isEmpty && Decimal.input(value.wrappedValue) == nil {
                Text("Введите число от нуля, до 6 знаков после запятой").font(.footnote).foregroundStyle(.red)
            } else if let old {
                Text("Сейчас \(old.display) \(suffix)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func save() async {
        guard valid, !saving, !stopped else { return }
        saving = true
        defer { saving = false }
        do {
            if supplierMode, let party = priceParty, let price = newSupplierPrice {
                try await store.setSupplierPrice(material: row.name, supplier: party, price: price,
                    expected: data.supplierPrices?[String(party)]?[row.name], key: request)
            } else if let change {
                try await store.correct(change, product: product, key: request)
            }
            dismiss()
        } catch {
            stopped = true
            if case StockError.changed = error { problem = SyncPolicy.conflictFallback }
            else if case StockError.conflict(let message) = error { problem = message }
            else if case StockError.forbidden = error { problem = "Для редактирования нужны права сотрудника." }
            else { problem = "Сохранение не подтверждено. Проверьте данные перед повтором." }
        }
    }
}

struct BulkPurchaseEditor: View {
    let data: Workspace.Snapshot
    let limit: Int
    @Binding var party: Int64?
    let append: ([RecordDraft]) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [PurchaseLine] = []
    @State private var selecting = true
    @State private var query = ""
    @State private var lowOnly = false
    @State private var discard = false
    @State private var problem = false
    @State private var supplierChanged = false
    @State private var submitted = false

    private var available: [Material] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return data.stock.filter {
            (!lowOnly || $0.needsStock(data.minimum)) && (term.isEmpty || $0.name.localizedStandardContains(term))
        }
    }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    DocumentChoices(title: "Поставщик", partners: data.partners ?? [], selection: $party)
                } label: {
                    LabeledContent("Поставщик", value: data.partners?.first { $0.id == party }?.name ?? "Без поставщика")
                }
                if !lines.isEmpty && supplierChanged && !selecting {
                    Text("Поставщик изменён. Проверьте цены.").font(.footnote).foregroundStyle(Color.copper)
                }
            }
            if selecting {
                selection
            } else {
                Section {
                    Button { selecting = true } label: {
                        Label("Изменить состав · \(String(lines.count))", systemImage: "checklist")
                    }
                }
                ForEach($lines) { $line in
                    PurchaseLineFields(line: $line, currency: data.currency)
                }
                if problem {
                    Text("Не удалось сохранить список на iPhone. Проверьте свободное место.").foregroundStyle(.red)
                }
            }
        }
        .vectoKeyboardChrome()
        .scrollContentBackground(.hidden).background(Backdrop())
        .navigationTitle("Заказ списком").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .enableInteractivePop()
        .interactiveDismissDisabled(!lines.isEmpty)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Назад") {
                    if lines.isEmpty { dismiss() } else { discard = true }
                }.confirmationDialog("Убрать новые позиции?", isPresented: $discard, titleVisibility: .visible) {
                    Button("Убрать", role: .destructive) { dismiss() }
                    Button("Продолжить заказ", role: .cancel) {}
                }
            }
        }
        .safeAreaInset(edge: .bottom) { footer }
        .onChange(of: party) { _, _ in
            supplierChanged = !lines.isEmpty
            for index in lines.indices {
                let offer = quote(lines[index].item)
                lines[index].changeSupplier(to: offer)
            }
        }
    }

    private func quote(_ row: Material) -> SupplierQuote? {
        SupplierQuote.find(item: row, party: party, prices: data.supplierPrices ?? [:], purchases: data.purchases)
    }

    private var selection: some View {
        Section {
            TextField("Поиск сырья", text: $query).autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { Keyboard.dismiss() }
            Toggle("Только низкий остаток", isOn: $lowOnly).font(.subheadline)
            let choices = available
            if choices.isEmpty { Text("Нет совпадений").foregroundStyle(.secondary) }
            ForEach(choices) { row in
                let index = lines.firstIndex { $0.id == row.id }
                Button {
                    if let position = lines.firstIndex(where: { $0.id == row.id }) { lines.remove(at: position) }
                    else if lines.count < limit {
                        var line = PurchaseLine(item: row)
                        line.changeSupplier(to: quote(row))
                        lines.append(line)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: index == nil ? "circle" : "checkmark.circle.fill")
                            .foregroundStyle(index == nil ? Color.secondary : Color.copper)
                        Text(row.name).font(.subheadline.weight(.medium))
                        Spacer(minLength: 4)
                        Text("\(row.quantity.display) \(row.unit)").font(.footnote.monospacedDigit())
                            .foregroundStyle(row.needsStock(data.minimum) ? VectoTheme.warning : Color.secondary)
                            .accessibilityLabel("В наличии \(row.quantity.display) \(row.unit)")
                    }.frame(minHeight: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(index == nil && lines.count >= limit)
                    .accessibilityAddTraits(index == nil ? [] : .isSelected)
            }
        } header: { Text("Сырьё · остаток на складе") }
    }

    private var footer: some View {
        let totals: [Decimal] = selecting ? [] : lines.compactMap(\.total)
        let valid = totals.count == lines.count
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Выбрано \(String(lines.count)) из \(String(limit))").font(.caption).foregroundStyle(.secondary)
                if !selecting {
                    if valid {
                        let sum = totals.reduce(Decimal.zero, +)
                        Text("\(sum.display) \(data.currency)").font(.subheadline.bold().monospacedDigit())
                    } else {
                        Text("Проверьте строки").font(.footnote).foregroundStyle(Color.copper)
                    }
                }
            }
            Spacer(minLength: 0)
            Button {
                if selecting {
                    selecting = false
                    query = ""
                } else if let entries = try? lines.map({ try $0.record(party: party) }) {
                    guard !submitted else { return }
                    submitted = true
                    if append(entries) { dismiss() } else { problem = true; submitted = false }
                }
            } label: {
                Text(selecting ? "К количеству" : "В список").font(.subheadline.bold())
            }.vectoAction().disabled(lines.isEmpty || (!selecting && !valid))
        }.padding(.horizontal, 18).padding(.vertical, 10).background(.ultraThinMaterial)
    }
}

private struct PurchaseLineFields: View {
    @Binding var line: PurchaseLine
    let currency: String

    var body: some View {
        Section {
            Text(line.item.name).font(.headline)
            AmountField(title: "Количество, \(line.item.unit)", value: $line.quantity)
            Picker("Ввод стоимости", selection: Binding(get: { line.totalMode }, set: { line.switchMode($0) })) {
                Text("За единицу").tag(false)
                Text("Общая сумма").tag(true)
            }.pickerStyle(.segmented)
            AmountField(title: line.totalMode ? "Сумма, \(currency)" : "Цена, \(currency)", value: $line.amount)
            if let total = line.total, let price = line.unitPrice {
                LabeledContent(line.totalMode ? "Цена за \(line.item.unit)" : "Сумма",
                               value: "\((line.totalMode ? price : total).display) \(currency)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(price == 0 ? Color.copper : Color.secondary)
            } else if !line.quantity.isEmpty {
                Text("Проверьте количество и стоимость").font(.footnote).foregroundStyle(.red)
            }
        } footer: {
            if let offer = line.offer, !line.totalMode {
                Text("\(offer.source) · \(offer.price.display) \(currency) / \(line.item.unit)")
            }
        }
    }
}

private struct InlineStockEditor: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dynamicTypeSize) private var type
    let current: Material
    let currency: String
    let start: StockEditField
    let finish: (Bool) -> Void
    @State private var draft: StockEditDraft
    @FocusState private var focus: StockEditField?
    @State private var saving = false
    @State private var request = UUID()
    @State private var problem: String?

    init(current: Material, product: Bool, currency: String, start: StockEditField, finish: @escaping (Bool) -> Void) {
        self.current = current
        self.currency = currency
        self.start = start
        self.finish = finish
        _draft = State(initialValue: StockEditDraft(original: current, product: product))
    }

    private var warning: String? {
        if let problem { return problem }
        if saving { return nil }
        if !draft.matches(current) { return "Данные изменились. Отмените правку и проверьте новые значения." }
        if store.stale { return "Нет связи. Обновите склад перед сохранением." }
        if [draft.quantity, draft.price].contains(where: { !$0.isEmpty && Decimal.input($0) == nil }) {
            return "Введите число от нуля, до 6 знаков после запятой."
        }
        return nil
    }

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("Отмена") { finish(false) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).frame(minHeight: 44).disabled(saving)
                Spacer(minLength: 0)
                Button {
                    guard !saving, warning == nil, !store.busy, let correction = draft.correction(for: current) else { return }
                    saving = true
                    focus = nil
                    Task { await save(correction) }
                } label: {
                    Label(saving ? "Сохраняем…" : "Сохранить", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 4)
                }.vectoAction().disabled(warning != nil || saving || store.busy || draft.correction(for: current) == nil)
            }
            if let warning { Text(warning).font(.footnote).foregroundStyle(.red) }
            layout {
                field(.quantity, "Остаток", draft.original.quantity, draft.original.unit, $draft.quantity)
                if let price = draft.oldPrice {
                    field(.price, draft.product ? "Цена" : "Базовая цена", price, currency, $draft.price)
                }
            }.disabled(saving || problem != nil || !draft.matches(current))
            if !draft.product, let average = draft.original.price {
                Text("Средняя по партиям · \(average.display) \(currency) / \(current.unit)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .task { await Task.yield(); if !Task.isCancelled { focus = start } }
        .vectoKeyboard()
    }

    private func field(_ key: StockEditField, _ title: String, _ old: Decimal, _ suffix: String, _ input: Binding<String>) -> some View {
        let active = focus == key
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(title) · \(suffix)").font(.caption).foregroundStyle(.secondary)
            TextField(old.fieldText, text: input)
                .font(.body.weight(.semibold).monospacedDigit()).keyboardType(.decimalPad)
                .focused($focus, equals: key).accessibilityLabel("\(title), \(suffix)")
                .submitLabel(key == .quantity && draft.oldPrice != nil ? .next : .done)
                .onSubmit {
                    if key == .quantity, draft.oldPrice != nil { focus = .price }
                    else { focus = nil; Keyboard.dismiss() }
                }
                .frame(minHeight: 32)
            Text("Было \(old.display)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.copper.opacity(active ? 0.11 : 0.035), in: shape)
        .overlay(shape.strokeBorder(active ? Color.copper : Color.primary.opacity(0.12), lineWidth: active ? 1.3 : 0.7))
        .contentShape(shape).onTapGesture { focus = key }
    }

    private func save(_ change: StockCorrection) async {
        defer { saving = false }
        do {
            try await store.correct(change, product: draft.product, key: request)
            request = UUID()
            finish(true)
        } catch {
            problem = (error as? StockError)?.errorDescription ?? "Нет подтверждения. Сверьте остаток и цену перед повтором."
        }
    }
}

struct StockRegisterCard: View {
    let row: Material
    let data: Workspace.Snapshot
    let product: Bool
    let canEdit: Bool
    let details: () -> Void
    @State private var editing: StockEditField?
    @State private var saved = false
    @State private var weighing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var supplier: Int64?
    private var low: Bool { row.needsStock(product ? nil : data.minimum) }
    private var status: String { row.quantity <= 0 ? "Нет в наличии" : low ? "Ниже минимума" : "В наличии" }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                SectionGlyph(symbol: product ? "shippingbox" : "square.3.layers.3d")
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name).font(.system(size: 16, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle().fill(low ? VectoTheme.warning : Color.stockOK).frame(width: 6, height: 6)
                        Text(status).font(.system(size: 13, weight: .medium)).foregroundStyle(low ? VectoTheme.warning : Color.stockOK)
                    }
                }
                Spacer(minLength: 2)
                if editing == nil {
                    if saved {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.stockOK)
                            .accessibilityLabel("Сохранено")
                    }
                    WeightPill(quantity: row.quantity, unit: row.unit, editable: canEdit) {
                        VectoHaptic.tap()
                        weighing = true
                    }
                }
            }
            if let editing {
                InlineStockEditor(current: row, product: product, currency: data.currency, start: editing) { success in
                    self.editing = nil
                    saved = success
                }
            } else {
                figures
            }
            if expanded && editing == nil {
                InventoryValue(row: row, data: data, product: product, supplier: $supplier)
                if canEdit && !product && data.supplierPrices != nil && data.access.allows("purchases") {
                    Button(action: details) {
                        Label("Настройки и цена поставщика", systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    }.buttonStyle(.plain).foregroundStyle(Color.copper)
                }
            }
        }.panel()
        .cardSwipe(
            leading: canEdit ? [CardSwipeAction("Остаток", icon: "pencil", run: {
                VectoHaptic.tap()
                weighing = true
            })] : [],
            trailing: canEdit ? [CardSwipeAction("Правка", icon: "slider.horizontal.3", run: { details() })] : []
        )
        .sensoryFeedback(.success, trigger: saved) { _, newValue in newValue }
        .sheet(isPresented: $weighing) {
            QuickWeightEditor(row: row, product: product, data: data)
        }
        .task(id: saved) {
            guard saved else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { saved = false }
        }
    }

    @ViewBuilder private var figures: some View {
        let price = product ? row.price : (row.basePrice ?? row.price)
        HStack(alignment: .center, spacing: 8) {
            Button { editing = .price } label: {
                value(product ? "Цена" : "Базовая цена", price.map { "\($0.display) \(data.currency)" } ?? "—",
                      editable: canEdit && price != nil)
            }.buttonStyle(.plain).disabled(!canEdit || price == nil)
                .accessibilityLabel("Изменить цену \(row.name)")
            if !product, let average = row.price {
                Divider().frame(height: 30)
                value("Средняя", "\(average.display) \(data.currency)", editable: false)
            }
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) { expanded.toggle() }
            } label: {
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(expanded ? "Свернуть сведения" : "Подробности")
        }.padding(8).foregroundStyle(Color.primary)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
    private func value(_ title: String, _ amount: String, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                if editable { Image(systemName: "pencil").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.copper) }
            }
            Text(amount).font(.system(size: 15, weight: .semibold).monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }
}

struct StockTable: View {
    let items: [Material]
    let data: Workspace.Snapshot
    let product: Bool
    let canEdit: (Material) -> Bool
    let open: (Material) -> Void
    @State private var weighing: Material?

    var body: some View {
        VectoTable(
            columns: [
                VectoTableColumn(id: "name", title: product ? "Продукция" : "Материал", flexible: true),
                VectoTableColumn(id: "qty", title: "Остаток", alignment: .trailing),
                VectoTableColumn(id: "sum", title: data.currency.isEmpty ? "Сумма" : "Сумма, \(data.currency)", alignment: .trailing)
            ],
            items: items,
            onSelect: open,
            leadingSwipe: { row in
                canEdit(row) ? [CardSwipeAction("Остаток", icon: "pencil", run: {
                    VectoHaptic.tap()
                    weighing = row
                })] : []
            },
            trailingSwipe: { row in
                canEdit(row) ? [CardSwipeAction("Правка", icon: "slider.horizontal.3", run: { open(row) })] : []
            }
        ) { row, _ in
            stockRow(row)
        }
        .sheet(item: $weighing) { row in
            QuickWeightEditor(row: row, product: product, data: data)
        }
    }

    private func stockRow(_ row: Material) -> some View {
        let threshold = product ? nil : data.minimum
        let low = row.needsStock(threshold)
        let price = product ? row.price : (row.basePrice ?? row.price)
        let sum = price.map { row.quantity * $0 }
        let priceText = price.map { "\($0.display) / \(row.unit)" } ?? "Без цены"
        return HStack(alignment: .center, spacing: 10) {
            TableNameCell(
                title: row.name,
                subtitle: priceText,
                tone: row.quantity <= 0 ? VectoTheme.danger : (low ? VectoTheme.warning : VectoTheme.ok)
            )
            WeightPill(quantity: row.quantity, unit: row.unit, editable: canEdit(row), compact: true) {
                VectoHaptic.tap()
                weighing = row
            }
            TableValueCell(text: sum?.display ?? "—")
        }
    }
}
