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
                            Text(valuation.unpriced > 0 ? "Без цены · \(valuation.unpriced) поз." :
                                 (supplier == nil ? "По средним ценам партий" : "По партиям поставщика"))
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("Нет оценки").font(.title2.bold())
                        }
                    }
                    Spacer(minLength: 0)
                    if !type.isAccessibilitySize && stock.total > 0 {
                        let ratio = Double(stock.inStock) / Double(stock.total)
                        ZStack {
                            Circle().stroke(Color.copper.opacity(0.13), lineWidth: 7)
                            Circle().trim(from: 0, to: CGFloat(ratio))
                                .stroke(LinearGradient(colors: [.copper, .orange], startPoint: .bottomLeading, endPoint: .topTrailing),
                                        style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text(ratio.formatted(.percent.precision(.fractionLength(0))))
                                .font(.headline.monospacedDigit()).minimumScaleFactor(0.75)
                        }.frame(width: 64, height: 64).padding(4)
                        .accessibilityLabel("Доля позиций в наличии")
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
    var startField: StockEditField? = nil
    @FocusState private var focused: StockEditField?
    @State private var quantity = ""
    @State private var amount = ""
    @State private var supplierAmount = ""
    @State private var supplier: Int64?
    @State private var priceParty: Int64?
    @State private var supplierMode = false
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
            }.scrollDismissesKeyboard(.interactively).background(Backdrop())
            .task {
                if let startField {
                    try? await Task.sleep(for: .milliseconds(250))
                    if !Task.isCancelled { focused = startField }
                }
            }
            .navigationTitle("Быстрое редактирование").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.disabled(saving) }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 8) {
                Button { confirm = true } label: {
                    Label(saving ? "Сохраняем…" : "Сохранить", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 30)
                }.vectoAction().controlSize(.large).padding(.horizontal, 18).padding(.bottom, 8)
                    .disabled(!valid || saving || store.busy || store.stale || stopped)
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
            if case StockError.changed = error { problem = "Запись изменилась. Откройте форму снова." }
            else if case StockError.forbidden = error { problem = "Для редактирования нужны права сотрудника." }
            else { problem = "Сохранение не подтверждено. Проверьте данные перед повтором." }
        }
    }
}

struct StockRegisterCard: View {
    let row: Material
    let data: Workspace.Snapshot
    let product: Bool
    let canEdit: Bool
    let edit: (StockEditField?) -> Void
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
                    Text(row.name).font(.headline)
                    HStack(spacing: 5) {
                        Circle().fill(low ? Color.copper : Color.stockOK).frame(width: 6, height: 6)
                        Text(status).font(.caption).foregroundStyle(low ? Color.copper : Color.stockOK)
                    }
                }
                Spacer(minLength: 2)
                Button { edit(nil) } label: {
                    Image(systemName: "pencil").font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Color.copper.opacity(0.12), in: Circle())
                }.buttonStyle(.plain).foregroundStyle(Color.copper).disabled(!canEdit)
                    .accessibilityLabel("Изменить \(row.name)")
            }
            HStack(alignment: .center, spacing: 8) {
                Button { edit(.quantity) } label: {
                    value("Остаток", "\(row.quantity.display) \(row.unit)", editable: canEdit)
                }.buttonStyle(.plain).disabled(!canEdit)
                    .accessibilityLabel("Изменить остаток \(row.name)")
                Divider().frame(height: 30)
                Button { edit(.price) } label: {
                    value(product ? "Цена" : "Средняя цена", row.price.map { "\($0.display) \(data.currency)" } ?? "—",
                          editable: canEdit && row.price != nil)
                }.buttonStyle(.plain).disabled(!canEdit || row.price == nil)
                    .accessibilityLabel("Изменить цену \(row.name)")
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(expanded ? "Свернуть сведения" : "Подробности")
            }.padding(8).foregroundStyle(Color.primary)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            if expanded {
                InventoryValue(row: row, data: data, product: product, supplier: $supplier)
                if !product, let price = row.basePrice {
                    LabeledContent("Базовая цена", value: "\(price.display) \(data.currency) / \(row.unit)")
                        .font(.footnote.monospacedDigit())
                }
            }
        }.panel()
    }
    private func value(_ title: String, _ amount: String, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if editable { Image(systemName: "pencil").font(.caption2).foregroundStyle(Color.copper) }
            }
            Text(amount).font(.subheadline.weight(.semibold).monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }
}
