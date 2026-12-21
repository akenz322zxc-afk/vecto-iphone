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
    var body: some View {
        let stock = StockSummary(data.stock, minimum: data.minimum)
        let priced = data.stock.filter { $0.quantity > 0 && ($0.basePrice ?? $0.price ?? 0) > 0 }
        let total = priced.reduce(Decimal.zero) { $0 + $1.quantity * ($1.basePrice ?? $1.price ?? 0) }
        let missing = stock.inStock - priced.count
        VStack(spacing: 14) {
            Button(action: show) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(priced.isEmpty ? "Сырьё на складе" : "Стоимость сырья").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        if priced.isEmpty {
                            Text("\(stock.inStock) из \(stock.total)").font(.title.bold())
                            Text("В наличии").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("\(total.display) \(data.currency)")
                                .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                                .minimumScaleFactor(0.78).fixedSize(horizontal: false, vertical: true)
                            Text(missing > 0 ? "По базе · без цены \(missing)" : "По базовым ценам")
                                .font(.footnote).foregroundStyle(.secondary)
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

struct StockEditor: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    let row: Material
    let product: Bool
    let currency: String
    @State private var quantity = ""
    @State private var amount = ""
    @State private var request = UUID()
    @State private var confirm = false
    @State private var saving = false
    @State private var problem = ""
    @State private var stopped = false

    private var oldPrice: Decimal? { product ? row.price : (row.basePrice ?? row.price) }
    private var change: StockCorrection? {
        StockCorrection(row: row, product: product, quantity: quantity, amount: amount)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        SectionGlyph(symbol: product ? "shippingbox" : "square.3.layers.3d")
                        Text(row.name).font(.title3.bold())
                    }
                    field("Фактический остаток", row.quantity, row.unit, $quantity)
                    if let oldPrice {
                        field(product ? "Цена" : "Базовая цена", oldPrice, "\(currency) / \(row.unit)", $amount)
                        if !product {
                            Text("Цены уже принятых партий сохранятся. Среднюю цену склад пересчитает сам.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if let change {
                        VStack(spacing: 10) {
                            if let delta = change.change {
                                LabeledContent("Остаток", value: "\(row.quantity.display) → \((row.quantity + delta).display) \(row.unit)")
                            }
                            if let next = change.price ?? change.basePrice, let oldPrice {
                                LabeledContent("Цена", value: "\(oldPrice.display) → \(next.display) \(currency)")
                            }
                        }.font(.subheadline.weight(.medium).monospacedDigit()).panel()
                    }
                    if !problem.isEmpty { Text(problem).font(.callout).foregroundStyle(.red) }
                    if store.stale { Label("Нет связи со складом", systemImage: "wifi.slash").font(.callout) }
                }.padding(18)
            }.scrollDismissesKeyboard(.interactively).background(Backdrop())
            .navigationTitle("Исправить данные").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.disabled(saving) }
            }
            .safeAreaInset(edge: .bottom) {
                Button { confirm = true } label: {
                    Text(saving ? "Сохраняем…" : "Сохранить").frame(maxWidth: .infinity, minHeight: 32)
                }.vectoAction().controlSize(.large).padding(.horizontal, 18).padding(.bottom, 8)
                    .disabled(change == nil || saving || store.busy || store.stale || stopped)
            }
            .alert("Сохранить изменения?", isPresented: $confirm) {
                Button("Сохранить") { Task { await save() } }
                Button("Отмена", role: .cancel) {}
            } message: { Text(row.name) }
        }.interactiveDismissDisabled(saving || change != nil)
    }

    private func field(_ label: String, _ old: Decimal, _ suffix: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            HStack {
                TextField(old.display, text: text).font(.title2.bold().monospacedDigit())
                    .keyboardType(.decimalPad).accessibilityLabel(label).disabled(saving || stopped)
                Text(suffix).font(.callout).foregroundStyle(.secondary)
            }
            if !text.wrappedValue.isEmpty && Decimal.input(text.wrappedValue) == nil {
                Text("Введите число от нуля, до 6 знаков после запятой").font(.footnote).foregroundStyle(.red)
            } else { Text("Сейчас \(old.display) \(suffix)").font(.footnote).foregroundStyle(.secondary) }
        }.panel()
    }

    private func save() async {
        guard let change, !saving, !stopped else { return }
        saving = true
        defer { saving = false }
        do {
            try await store.correct(change, product: product, key: request)
            dismiss()
        } catch {
            stopped = true
            if case StockError.changed = error { problem = "Данные изменились. Закройте форму и сверьте остаток перед правкой." }
            else if case StockError.forbidden = error { problem = "Для редактирования нужны права сотрудника." }
            else { problem = "Сохранение не подтверждено. Проверьте данные на складе перед повтором." }
        }
    }
}
