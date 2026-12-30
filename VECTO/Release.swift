import SwiftUI

struct ProductionCard: View {
    let task: Production
    let canRelease: Bool
    let release: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                SectionGlyph(symbol: "flask", hue: task.status == "completed" ? .stockOK : .copper)
                Text(task.name).font(.system(size: 16, weight: .semibold)).padding(.top, 6)
                Spacer()
                Text(task.status == "completed" ? "Готово" : task.status == "pending" ? "В работе" : "Другое")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(task.status == "completed" ? Color.stockOK : VectoTheme.warning)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(.primary.opacity(0.06), in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }
            let day = WarehouseDate.eventDay(task.date)
            let overdue = task.status == "pending" && day.count == 10 && day < WarehouseDate.key(Date())
            Text((overdue ? "С прошлых дней · " : "") + WarehouseDate.label(task.completedDate ?? task.date))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(overdue ? Color.red : Color.secondary)
            if task.status == "pending", let total = task.planQuantity, total > task.quantity, task.quantity > 0 {
                let done = total - task.quantity
                let ratio = NSDecimalNumber(decimal: done / total).doubleValue
                HStack {
                    Text("Выпущено \(done.display) из \(total.display) \(task.unit)")
                    Spacer()
                    Text("\(Int((ratio * 100).rounded()))%").foregroundStyle(VectoTheme.ink)
                }.font(.subheadline)
                ProgressView(value: ratio)
            }
            Divider()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.status == "completed" ? "Выпущено" : (task.planQuantity ?? task.quantity) > task.quantity ? "Осталось" : "План")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("\(task.quantity.display) \(task.unit)").font(.title3.bold()).monospacedDigit()
                }
                Spacer()
                if task.status == "pending" && canRelease {
                    ActionPill(title: "Выпустить", icon: "checkmark", filled: true, action: release)
                }
            }
        }.padding(15).solidCard()
    }
}

struct ProductionTable: View {
    let items: [Production]
    let canRelease: Bool
    var embedded = false
    let release: (Production) -> Void

    var body: some View {
        VectoTable(
            columns: [
                VectoTableColumn(id: "name", title: "Изделие", flexible: true),
                VectoTableColumn(id: "plan", title: "План / Факт", alignment: .trailing, width: 118)
            ],
            items: items,
            chrome: !embedded,
            onSelect: { row in
                if row.status == "pending" && canRelease { release(row) }
            },
            trailingSwipe: { row in
                row.status == "pending" && canRelease
                    ? [CardSwipeAction("Выпустить", icon: "checkmark", run: { release(row) })]
                    : []
            }
        ) { row, _ in
            productionRow(row)
        }
    }

    private func productionRow(_ row: Production) -> some View {
        let plan = row.planQuantity ?? row.quantity
        let fact = row.status == "completed" ? (row.planQuantity ?? row.quantity) : max(0, plan - row.quantity)
        let pending = row.status == "pending"
        return HStack(spacing: 10) {
            TableNameCell(title: row.name,
                          subtitle: pending ? "В работе" : "Готово",
                          tone: pending ? VectoTheme.warning : VectoTheme.ok)
            TableValueCell(text: "\(plan.display) / \(fact.display) \(row.unit)", width: 118)
        }
    }
}

struct ReleaseSheet: View {
    let task: Production
    let stock: [Material]
    var data: Workspace.Snapshot? = nil
    @State private var buying: [MaterialShortage] = []
    @State private var partial = false
    @State private var quantity = ""
    @State private var day = Date().addingTimeInterval(86400)
    @State private var confirmation: ReleasePlan?
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss

    private var preview: Result<ReleasePlan, Error> {
        Result {
            let amount = partial ? (Decimal.input(quantity) ?? 0) : task.quantity
            guard !partial || amount < task.quantity else { throw StockError.invalid }
            return try ReleasePlan(task: task, amount: amount, day: day, materials: stock)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        SectionGlyph(symbol: "flask")
                        Text(task.name).font(.headline)
                    }
                    LabeledContent("Остаток задания", value: "\(task.quantity.display) \(task.unit)")
                    Toggle("Выпустить часть", isOn: $partial)
                    if partial {
                        AmountField(title: "Выпустить сейчас, \(task.unit)", value: $quantity)
                        DatePicker("Продолжить", selection: $day, displayedComponents: .date)
                            .environment(\.timeZone, TimeZone(identifier: "Asia/Tashkent") ?? .current)
                            .environment(\.locale, Locale(identifier: "ru_RU"))
                    }
                }
                let amount = partial ? (Decimal.input(quantity) ?? 0) : task.quantity
                let gaps = ReleasePlan.shortages(task: task, amount: max(amount, 0), materials: stock)
                if !gaps.isEmpty, let data {
                    ShortageBanner(shortages: gaps, canBuy: data.access.allows("purchases")) { gap in
                        buying = [gap]
                    } buyAll: {
                        buying = gaps
                    }
                }
                switch preview {
                case .failure(let error):
                    Text(error.localizedDescription).foregroundStyle(.secondary)
                case .success(let plan):
                    Section("Результат") {
                        LabeledContent("На склад", value: "\(plan.amount.display) \(task.unit)")
                        if partial { LabeledContent("Останется", value: "\(plan.remaining.display) \(task.unit)") }
                    }
                    Section {
                        ForEach(plan.lines) { row in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(row.need.material).font(.headline)
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 12) {
                                        balance("Было", row.available, row.need.unit, .secondary)
                                        Divider()
                                        balance("Спишется", row.used, row.need.unit, .copper)
                                        Divider()
                                        balance("Останется", row.available - row.used, row.need.unit, .primary)
                                    }.fixedSize(horizontal: true, vertical: false)
                                    VStack(alignment: .leading, spacing: 8) {
                                        LabeledContent("Было", value: "\(row.available.display) \(row.need.unit)")
                                        LabeledContent("Спишется", value: "\(row.used.display) \(row.need.unit)").foregroundStyle(Color.copper)
                                        LabeledContent("Останется", value: "\((row.available - row.used).display) \(row.need.unit)")
                                    }
                                }
                                .padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                            }.monospacedDigit()
                        }
                    } header: { Text("Списание сырья") } footer: {
                        Text("Сначала спишутся старые партии. Склад проверит остатки ещё раз.")
                    }
                    Button { confirmation = plan } label: {
                        Text("Выпустить \(plan.amount.display) \(task.unit)").frame(maxWidth: .infinity)
                    }.vectoAction().buttonBorderShape(.capsule).controlSize(.regular).disabled(store.busy)
                }
            }
            .scrollContentBackground(.hidden).background(Backdrop())
            .vectoKeyboardChrome()
            .navigationTitle("Выпуск").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
            .sheet(isPresented: Binding(get: { !buying.isEmpty }, set: { if !$0 { buying = [] } })) {
                if let data {
                    ShortagePurchaseSheet(data: data, shortages: buying)
                        .environmentObject(store)
                        .vectoSheetChrome()
                }
            }
            .confirmationDialog("Подтвердить выпуск?", isPresented: Binding(
                get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
            ), titleVisibility: .visible, presenting: confirmation) { plan in
                Button("Выпустить \(plan.amount.display) \(task.unit)") {
                    dismiss()
                    Task { await store.issue(plan) }
                }
                Button("Отмена", role: .cancel) {}
            } message: { plan in
                Text(plan.remaining > 0 ? "Остаток \(plan.remaining.display) \(task.unit) на \(WarehouseDate.label(plan.day))" : "Задание будет завершено.")
            }
        }
    }
    private func balance(_ label: String, _ value: Decimal, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text("\(value.display) \(unit)").font(.subheadline.weight(.semibold)).foregroundStyle(color)
        }
    }

}
