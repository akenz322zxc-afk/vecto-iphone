import SwiftUI

struct ProductionCard: View {
    let task: Production
    let canRelease: Bool
    let release: () -> Void
    var remove: (() -> Void)? = nil

    var body: some View {
        ProductionListRow(task: task, canRelease: canRelease, release: release)
            .vectoSwipe(trailing: {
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
        ForEach(items) { row in
            ProductionListRow(task: row, canRelease: canRelease, release: { release(row) })
                .vectoSwipe(trailing: {
                    var actions: [CardSwipeAction] = []
                    if row.status == "pending" && canRelease {
                        actions.append(CardSwipeAction("Выпустить", icon: "checkmark", run: { release(row) }))
                    }
                    if let remove {
                        actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: { remove(row) }))
                    }
                    return actions
                }())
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                        .disabled(saving)
                }
                if saving {
                    ToolbarItem(placement: .confirmationAction) {
                        ProgressView()
                            .accessibilityLabel("Выпускаем")
                            .accessibilityIdentifier("release.saving")
                    }
                }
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
                        .font(.footnote.weight(.medium).monospacedDigit())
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
                .font(.headline)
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
                .font(.caption.weight(.semibold))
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
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.7)
                .foregroundStyle(VectoTheme.mute)
            Text("\(RussianPlural.form(lines.count, "позиция", "позиции", "позиций")) · спишется \(usedTotal.display) \(unit)")
                .font(.footnote.weight(.medium).monospacedDigit())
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
                Group {
                    if saving {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Выпустить \(amountValid ? amount.display : "") \(task.unit)")
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
            }
            .vectoAction()
            .disabled(!canSave && !saving)
            .accessibilityIdentifier("release.save")
            .accessibilityLabel(saving ? "Выпускаем" : "Выпустить")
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
            Text(value).font(.headline.weight(.semibold).monospacedDigit())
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
                .font(bold ? .footnote.bold().monospacedDigit() : .footnote.weight(.semibold).monospacedDigit())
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
                .font(.footnote.weight(.semibold))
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
            let saved = await store.issue(plan)
            if saved {
                VectoHaptic.success()
                dismiss()
            } else if let alert = store.alert {
                problem = alert
            } else {
                problem = "Не удалось выпустить"
            }
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Не удалось выпустить"
        }
    }
}
