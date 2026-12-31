import SwiftUI

struct ProductionCard: View {
    let task: Production
    let canRelease: Bool
    let release: () -> Void
    var remove: (() -> Void)? = nil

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
        }
        .vectoItemCard()
        .cardSwipe(rowID: "production-\(task.id)", trailing: {
            var actions: [CardSwipeAction] = []
            if task.status == "pending" && canRelease {
                actions.append(CardSwipeAction("Выпустить", icon: "checkmark", run: release))
            }
            if let remove {
                actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: remove))
            }
            return actions
        }())
    }
}

struct ProductionTable: View {
    let items: [Production]
    let canRelease: Bool
    var embedded = false
    let release: (Production) -> Void
    var remove: ((Production) -> Void)? = nil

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
                var actions: [CardSwipeAction] = []
                if row.status == "pending" && canRelease {
                    actions.append(CardSwipeAction("Выпустить", icon: "checkmark", run: { release(row) }))
                }
                if let remove {
                    actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: { remove(row) }))
                }
                return actions
            }
        ) { row, _ in
            productionRow(row)
        }
    }

    private func productionRow(_ row: Production) -> some View {
        let plan = row.planQuantity ?? row.quantity
        let fact = row.status == "completed" ? (row.planQuantity ?? row.quantity) : max(0, plan - row.quantity)
        let pending = row.status == "pending"
        let ratio = plan > 0 ? min(1, max(0, NSDecimalNumber(decimal: fact / plan).doubleValue)) : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TableNameCell(title: row.name,
                              subtitle: pending ? "В работе" : "Готово",
                              tone: pending ? VectoTheme.warning : VectoTheme.ok)
                HStack(spacing: 0) {
                    Text(plan.display)
                        .foregroundStyle(VectoTheme.ink)
                    Text(" / ")
                        .foregroundStyle(VectoTheme.mute)
                    Text(fact.display)
                        .foregroundStyle(VectoTheme.mute)
                    Text(" \(row.unit)")
                        .foregroundStyle(VectoTheme.mute)
                }
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 118, alignment: .trailing)
            }
            GeometryReader { frame in
                ZStack(alignment: .leading) {
                    Capsule().fill(VectoTheme.stoneDeep)
                    Capsule()
                        .fill(pending ? VectoTheme.warning : VectoTheme.ok)
                        .frame(width: max(4, frame.size.width * ratio))
                }
            }
            .frame(height: 3)
            .padding(.leading, 14)
        }
    }
}

struct ReleaseSheet: View {
    let task: Production
    @State private var buying: [MaterialShortage] = []
    @State private var partial = false
    @State private var quantity = ""
    @State private var day = Date().addingTimeInterval(86400)
    @State private var saving = false
    @State private var problem = ""
    @FocusState private var quantityFocused: Bool
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss

    private var stock: [Material] { store.data?.stock ?? [] }
    private var data: Workspace.Snapshot? { store.data }

    private var amount: Decimal {
        partial ? (Decimal.input(quantity) ?? 0) : task.quantity
    }

    private var lines: [ReleasePlan.Line] {
        ReleasePlan.previewLines(task: task, amount: max(amount, 0), materials: stock)
    }

    private var gaps: [MaterialShortage] {
        ReleasePlan.shortages(task: task, amount: max(amount, 0), materials: stock)
    }

    private var amountValid: Bool {
        amount > 0 && amount <= task.quantity
    }

    private var canSave: Bool {
        amountValid && gaps.isEmpty && !saving && !store.busy && !store.stale
    }

    private var disableReason: String? {
        if store.stale { return "Нет связи со складом" }
        if !amountValid { return partial ? "Укажите количество больше 0 и не больше остатка задания" : nil }
        if let gap = gaps.first { return "Не хватает \(gap.deficit.display) \(gap.unit) · \(gap.material)" }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        headerCard
                        partialCard
                        resultCard
                        writeOffCard
                        if !gaps.isEmpty, let data {
                            ShortageBanner(shortages: gaps, canBuy: data.access.allows("purchases")) { gap in
                                buying = [gap]
                            } buyAll: {
                                buying = gaps
                            }
                        }
                        if !problem.isEmpty {
                            Text(problem).font(.footnote).foregroundStyle(VectoTheme.danger)
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 148)
                }
                .vectoKeyboardChrome()
                .onChange(of: quantityFocused) { _, focused in
                    if focused { proxy.scrollTo("release.qty", anchor: .center) }
                }
            }
            .background(Backdrop())
            .navigationTitle("Выпуск")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveBar
            }
            .sheet(isPresented: Binding(get: { !buying.isEmpty }, set: { if !$0 { buying = [] } })) {
                if let data {
                    ShortagePurchaseSheet(data: data, shortages: buying)
                        .environmentObject(store)
                        .vectoSheetChrome()
                }
            }
        }
        .accessibilityIdentifier("release.sheet")
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                SectionGlyph(symbol: "flask")
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.name).font(VectoType.headline).foregroundStyle(VectoTheme.ink)
                    Text("Остаток задания \(task.quantity.display) \(task.unit)")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(VectoTheme.mute)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
        }
        .panel(0)
    }

    private var partialCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Выпустить часть", isOn: $partial.animation(.snappy(duration: 0.22)))
                .font(.system(size: 16, weight: .medium))
                .tint(VectoTheme.ink)
                .accessibilityIdentifier("release.partial")
                .onChange(of: partial) { _, on in
                    if on, quantity.isEmpty {
                        quantity = (task.quantity / 2).fieldText
                    }
                }
            if partial {
                VStack(alignment: .leading, spacing: 10) {
                    AmountField(title: "Выпустить сейчас, \(task.unit)", value: $quantity)
                        .focused($quantityFocused)
                        .id("release.qty")
                    HStack(spacing: 8) {
                        chip("25%") { setFraction(Decimal(string: "0.25") ?? 0.25) }
                        chip("50%") { setFraction(Decimal(string: "0.5") ?? 0.5) }
                        chip("Всё") { quantity = task.quantity.fieldText }
                    }
                    HStack(spacing: 8) {
                        chip("−") { nudge(-1) }
                        chip("+") { nudge(1) }
                    }
                    DatePicker("Продолжить", selection: $day, displayedComponents: .date)
                        .environment(\.timeZone, TimeZone(identifier: "Asia/Tashkent") ?? .current)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .panel(0)
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Результат")
                .font(.system(size: 12.5, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.7)
                .foregroundStyle(VectoTheme.mute)
            VStack(spacing: 0) {
                resultRow("На склад", "\(amountValid ? amount.display : "—") \(task.unit)")
                if partial {
                    ListHairline()
                    resultRow("Останется", "\((task.quantity - max(amount, 0)).display) \(task.unit)")
                }
            }
            .panel(0)
        }
    }

    private var writeOffCard: some View {
        let usedTotal = lines.reduce(Decimal.zero) { $0 + $1.used }
        let unit = lines.first?.need.unit ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            Text("Списание сырья")
                .font(.system(size: 12.5, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.7)
                .foregroundStyle(VectoTheme.mute)
            Text("\(RussianPlural.form(lines.count, "позиция", "позиции", "позиций")) · спишется \(usedTotal.display) \(unit)")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(VectoTheme.mute)
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, row in
                    materialRow(row)
                    if index < lines.count - 1 { ListHairline() }
                }
            }
            .panel(0)
            Text("Сначала спишутся старые партии. Склад проверит остатки ещё раз.")
                .font(.footnote)
                .foregroundStyle(VectoTheme.mute)
        }
    }

    private var saveBar: some View {
        VStack(spacing: 6) {
            if let disableReason, !canSave {
                Text(disableReason)
                    .font(.caption)
                    .foregroundStyle(VectoTheme.danger)
                    .frame(maxWidth: .infinity)
            }
            Button {
                Task { await save() }
            } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(.white) }
                    Text(saving ? "Выпускаем…" : "Выпустить \(amountValid ? amount.display : "") \(task.unit)")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(canSave ? VectoTheme.ink : VectoTheme.disabledFill, in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .disabled(!canSave)
            .accessibilityIdentifier("release.save")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
        }
        .vectoGlass(RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: false)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private func resultRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(VectoTheme.mute)
            Spacer()
            Text(value).font(.system(size: 16, weight: .semibold).monospacedDigit())
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
    }

    private func materialRow(_ row: ReleasePlan.Line) -> some View {
        let left = row.available - row.used
        let minimum = data?.minimum
        let short = left < 0
        let low = !short && (minimum.map { left <= $0 } ?? false)
        return VStack(alignment: .leading, spacing: 8) {
            Text(row.need.material).font(VectoType.headline)
            HStack(spacing: 0) {
                metric("Было", "\(row.available.display) \(row.need.unit)", VectoTheme.mute)
                Rectangle().fill(VectoTheme.hairlineColor).frame(width: 0.5, height: 36)
                metric("Спишется", "−\(row.used.display) \(row.need.unit)", VectoTheme.ink)
                Rectangle().fill(VectoTheme.hairlineColor).frame(width: 0.5, height: 36)
                metric("Останется", "\(left.display) \(row.need.unit)", short ? VectoTheme.danger : (low ? VectoTheme.warning : VectoTheme.ink), bold: true)
            }
            if short {
                Text("Не хватает \((row.used - row.available).display) \(row.need.unit)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(VectoTheme.danger)
            }
        }
        .padding(14)
    }

    private func metric(_ title: String, _ value: String, _ color: Color, bold: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(VectoTheme.mute)
            Text(value)
                .font(.system(size: 13, weight: bold ? .bold : .semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 36)
        }
        .buttonStyle(PressableStyle())
        .vectoGlass(Capsule(), interactive: true)
    }

    private func setFraction(_ fraction: Decimal) {
        quantity = (task.quantity * fraction).fieldText
    }

    private func nudge(_ delta: Decimal) {
        let current = Decimal.input(quantity) ?? 0
        quantity = min(task.quantity, max(0, current + delta)).fieldText
    }

    private func save() async {
        guard canSave else { return }
        do {
            let plan = try ReleasePlan(task: task, amount: amount, day: day, materials: stock)
            saving = true
            defer { saving = false }
            await store.issue(plan)
            if store.uiTesting || store.alert?.hasPrefix("Выпущено") == true {
                VectoHaptic.success()
                dismiss()
            } else if let alert = store.alert {
                problem = alert
            }
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Не удалось выпустить"
        }
    }
}
