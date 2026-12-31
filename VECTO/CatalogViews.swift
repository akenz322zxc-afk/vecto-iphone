import SwiftUI
import Charts
import UIKit

struct RecipesBoard: View {
    let data: Workspace.Snapshot
    var produce: ((Recipe) -> Void)? = nil
    @EnvironmentObject private var store: Workspace
    @State private var query = ""
    @State private var editing: Recipe?
    @State private var inspecting: Recipe?
    @State private var creating = false
    @State private var summaryOpen = false
    @State private var pendingDelete: Recipe?
    @AppStorage("vecto.viewMode") private var viewMode = VectoViewMode.cards.rawValue

    var body: some View {
        let rows = data.recipes ?? []
        let items = rows.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) || $0.ingredients.contains { $0.material.localizedStandardContains(query) }
        }
        VStack(alignment: .leading, spacing: 12) {
            PageHeader(title: "Рецепты", subtitle: "Состав продукции и выход готовых изделий",
                       actionTitle: data.access.allows("recipes") ? "Новый рецепт" : nil) { creating = true }
            GlassCluster(spacing: 8) {
                HStack(spacing: 8) {
                    SearchCapsule(prompt: "Найти рецепт или сырьё", text: $query)
                    ViewModeToggle(mode: $viewMode)
                }
            }
            SummaryToggle(expanded: $summaryOpen)
            if summaryOpen {
                recipeKpis(rows)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if data.recipes == nil {
                Text("Не удалось загрузить рецепты. Потяните вниз для обновления.").panel()
            } else if items.isEmpty {
                EmptyGlass(icon: "book", title: query.isEmpty ? "Рецептов нет" : "Ничего не найдено",
                           text: "Добавьте первый рецепт: выход и состав сырья.",
                           actionTitle: data.access.allows("recipes") ? "Новый рецепт" : nil) { creating = true }
            } else if (VectoViewMode(rawValue: viewMode) ?? .cards) == .table {
                recipeTable(items)
            } else {
                LazyVStack(spacing: VectoListMetrics.cardGap) {
                    ForEach(items) { recipe in
                        recipeCard(recipe)
                    }
                }
            }
        }
        .sheet(isPresented: $creating) { RecipeSheet(recipe: nil, stock: data.stock, products: data.products ?? []).vectoSheetChrome() }
        .sheet(item: $editing) { recipe in RecipeSheet(recipe: recipe, stock: data.stock, products: data.products ?? []).vectoSheetChrome() }
        .confirmationDialog("Удалить рецепт?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                guard let recipe = pendingDelete, let key = recipe.serverId else { return }
                pendingDelete = nil
                Task { await store.removeDocument(kind: "recipe", id: key, permission: "recipes") }
            }
            Button("Отмена", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("«\(pendingDelete?.name ?? "")» будет удалён.")
        }
        .sheet(item: $inspecting) { recipe in
            RecipeDetailSheet(recipe: recipe, data: data, produce: produce) {
                inspecting = nil
                editing = recipe
            }.vectoSheetChrome()
        }
    }

    private func recipeTable(_ items: [Recipe]) -> some View {
        VectoTable(
            columns: [
                VectoTableColumn(id: "name", title: "Рецепт", flexible: true),
                VectoTableColumn(id: "out", title: "Выход", alignment: .trailing, width: VectoTableMetrics.qty),
                VectoTableColumn(id: "cost", title: data.currency.isEmpty ? "Себест." : "Себест., \(data.currency)", alignment: .trailing, width: VectoTableMetrics.sum)
            ],
            items: items,
            onSelect: { inspecting = $0 },
            leadingSwipe: data.access.allows("production")
                ? { recipe in [CardSwipeAction("Выпуск", icon: "flask", run: { produce?(recipe) })] }
                : nil,
            trailingSwipe: { recipe in
                var actions = [CardSwipeAction("Изменить", icon: "pencil", run: { editing = recipe })]
                if data.access.allows("recipes"), recipe.serverId != nil {
                    actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                        pendingDelete = recipe
                    }))
                }
                return actions
            }
        ) { recipe, _ in
            HStack(spacing: 8) {
                TableNameCell(title: recipe.name, subtitle: RussianPlural.form(recipe.ingredients.count, "позиция", "позиции", "позиций") + " сырья")
                TableValueCell(text: "\(recipe.outputQuantity.display) \(recipe.outputUnit)", width: VectoTableMetrics.qty)
                TableValueCell(text: recipeCost(recipe)?.moneyDisplay(currency: data.currency) ?? "—", width: VectoTableMetrics.sum)
            }
        }
    }

    private func recipeKpis(_ rows: [Recipe]) -> some View {
        let costed = rows.compactMap { recipeCost($0) }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            kpi("Рецептов", "\(rows.count)", "В каталоге")
            kpi("Позиций сырья", "\(Set(rows.flatMap { $0.ingredients.map(\.material) }).count)", "Уникальные материалы")
            kpi("С оценкой", "\(costed.count)", "Себестоимость по складу")
            kpi("Средний выход", rows.isEmpty ? "—" : (rows.reduce(Decimal.zero) { $0 + $1.outputQuantity } / Decimal(rows.count)).display, "На один рецепт")
        }
    }

    private func kpi(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.9)
            Text(value).font(.system(size: 22, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(note).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }

    private func recipeCard(_ recipe: Recipe) -> some View {
        let cost = recipeCost(recipe)
        let price = recipe.price ?? data.products?.first { $0.name == recipe.name }?.price
        let ready = recipeReady(recipe)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VectoIconTile(symbol: "book.closed", tint: ready ? VectoTheme.ok : VectoTheme.warning)
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text("Выход \(recipe.outputQuantity.display) \(recipe.outputUnit) · " + RussianPlural.form(recipe.ingredients.count, "позиция", "позиции", "позиций") + " сырья")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    if let cost {
                        Text(cost.money(data.currency))
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    }
                    VectoStatusPill(text: ready ? "Хватает" : "Нехватка", tone: ready ? VectoTheme.ok : VectoTheme.warning)
                }
            }
            if cost != nil || price != nil {
                HStack(spacing: 12) {
                    if let cost {
                        metric("Себестоимость", cost.money(data.currency))
                    }
                    if let price {
                        metric("Цена", price.money(data.currency))
                    }
                    if let cost, let price, cost > 0 {
                        let margin = ((price - cost) / price * 100)
                        metric("Маржа", margin.percentDisplay)
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(recipe.ingredients.indices, id: \.self) { i in
                    let part = recipe.ingredients[i]
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(part.material)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text("\(part.quantity.display) \(part.unit)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 12)
                    if i < recipe.ingredients.count - 1 {
                        Rectangle().fill(Color(red: 0.937, green: 0.925, blue: 0.906)).frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 4)
            HStack(spacing: 8) {
                ActionPill(title: "Изменить", icon: "pencil") { editing = recipe }
                if data.access.allows("production") {
                    ActionPill(title: "Выпуск", icon: "flask", filled: true) { produce?(recipe) }
                }
                Spacer(minLength: 0)
            }
        }
        .vectoItemCard()
        .cardSwipe(
            rowID: recipe.id,
            leading: data.access.allows("production")
                ? [CardSwipeAction("Выпуск", icon: "flask", run: { produce?(recipe) })]
                : [],
            trailing: {
                var actions = [CardSwipeAction("Изменить", icon: "pencil", run: { editing = recipe })]
                if data.access.allows("recipes"), recipe.serverId != nil {
                    actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                        pendingDelete = recipe
                    }))
                }
                return actions
            }()
        )
    }

    private func recipeReady(_ recipe: Recipe) -> Bool {
        for part in recipe.ingredients {
            guard let row = data.stock.first(where: { $0.name == part.material }) else { return false }
            let need = converted(part.quantity, from: part.unit, to: row.unit) ?? part.quantity
            if row.quantity < need { return false }
        }
        return !recipe.ingredients.isEmpty
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recipeCost(_ recipe: Recipe) -> Decimal? {
        var total = Decimal.zero
        var priced = 0
        for part in recipe.ingredients {
            guard let row = data.stock.first(where: { $0.name == part.material }),
                  let price = row.basePrice ?? row.price else { continue }
            let quantity = converted(part.quantity, from: part.unit, to: row.unit) ?? part.quantity
            total += quantity * price
            priced += 1
        }
        guard priced == recipe.ingredients.count, recipe.outputQuantity > 0 else { return priced > 0 ? total / max(recipe.outputQuantity, 1) : nil }
        return (total / recipe.outputQuantity).moneyRounded
    }

    private func converted(_ quantity: Decimal, from: String, to: String) -> Decimal? {
        let a = from.lowercased(), b = to.lowercased()
        if a == b { return quantity }
        if a == "г" && b == "кг" { return quantity / 1000 }
        if a == "кг" && b == "г" { return quantity * 1000 }
        if a == "мл" && b == "л" { return quantity / 1000 }
        if a == "л" && b == "мл" { return quantity * 1000 }
        return nil
    }
}

private struct RecipeDetailSheet: View {
    let recipe: Recipe
    let data: Workspace.Snapshot
    var produce: ((Recipe) -> Void)? = nil
    let edit: () -> Void
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var batch = ""
    @State private var buying: [MaterialShortage] = []
    @State private var confirmDelete = false

    private var amount: Decimal { Decimal.input(batch) ?? recipe.outputQuantity }
    private var gaps: [MaterialShortage] { recipe.shortages(for: amount, stock: data.stock) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: recipe.name, subtitle: "Выход \(recipe.outputQuantity.display) \(recipe.outputUnit)")
                    GlassField(title: "Партия, \(recipe.outputUnit)", text: $batch, keyboard: .decimalPad)
                    ingredientTable
                    ShortageBanner(shortages: gaps, canBuy: data.access.allows("purchases")) { gap in
                        buying = [gap]
                    } buyAll: {
                        buying = gaps
                    }
                    HStack(spacing: 8) {
                        ActionPill(title: "Изменить", icon: "pencil") {
                            dismiss()
                            edit()
                        }
                        if data.access.allows("production") {
                            ActionPill(title: "Выпуск", icon: "flask", filled: true) {
                                dismiss()
                                produce?(recipe)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    if data.access.allows("recipes"), recipe.serverId != nil {
                        Button("Удалить рецепт", role: .destructive) { confirmDelete = true }
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .padding(16)
            }
            .background(Backdrop())
            .navigationTitle("Рецепт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .onAppear { if batch.isEmpty { batch = recipe.outputQuantity.editText } }
            .sheet(isPresented: Binding(get: { !buying.isEmpty }, set: { if !$0 { buying = [] } })) {
                ShortagePurchaseSheet(data: data, shortages: buying)
                    .environmentObject(store)
                    .vectoSheetChrome()
            }
            .confirmationDialog("Удалить рецепт?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    guard let key = recipe.serverId else { return }
                    Task {
                        await store.removeDocument(kind: "recipe", id: key, permission: "recipes")
                        dismiss()
                    }
                }
                Button("Отмена", role: .cancel) {}
            } message: { Text("«\(recipe.name)» будет удалён.") }
        }
    }

    private var ingredientTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Сырьё").font(.system(size: 12, weight: .semibold, design: .monospaced)).textCase(.uppercase).tracking(0.5).foregroundStyle(VectoTheme.mute)
                Spacer()
                Text("Кол-во").font(.system(size: 12, weight: .semibold, design: .monospaced)).textCase(.uppercase).tracking(0.5).foregroundStyle(VectoTheme.mute)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            ForEach(recipe.ingredients.indices, id: \.self) { index in
                let part = recipe.ingredients[index]
                HStack {
                    Text(part.material).font(.subheadline.weight(.medium)).foregroundStyle(VectoTheme.ink)
                    Spacer()
                    let need = (part.quantity * amount / max(recipe.outputQuantity, 1))
                    Text("\(need.display) \(part.unit)")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(VectoTheme.mute)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 46)
                if index < recipe.ingredients.count - 1 {
                    ListHairline()
                }
            }
        }
        .panel(0)
    }
}

private struct RecipeSheet: View {
    let recipe: Recipe?
    let stock: [Material]
    let products: [Material]
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var unit = "шт"
    @State private var output = "1"
    @State private var parts: [PartLine] = [PartLine()]
    @State private var problem = ""
    @State private var working = false
    @State private var pickingProduct = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, output }

    private struct PartLine: Identifiable {
        let id = UUID()
        var material = ""
        var quantity = ""
        var unit = "кг"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { pickingProduct = true } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Продукция").font(.caption).foregroundStyle(.secondary)
                                Text(name.isEmpty ? "Выбрать или ввести название" : name).font(.headline)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }.panel()
                    }.buttonStyle(PressableStyle())
                    ChainGlassField(title: "Название, если нет в каталоге", text: $name, focus: $focus, equals: .name, submit: .next) { focus = .output }
                    HStack(alignment: .top, spacing: 10) {
                        ChainGlassField(title: "Выход", text: $output, keyboard: .decimalPad, focus: $focus, equals: .output, submit: .done) { focus = nil }
                        MenuField(title: "Единица", value: unit) {
                            ForEach(units, id: \.self) { item in
                                Button(item) { unit = item }
                            }
                        }
                    }
                    Text("Состав").font(.headline)
                    ForEach($parts) { $part in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Сырьё").font(.system(size: 13, weight: .semibold)).foregroundStyle(VectoTheme.mute)
                                Spacer()
                                if parts.count > 1 {
                                    Button("Убрать", role: .destructive) {
                                        parts.removeAll { $0.id == part.id }
                                    }.font(.caption.weight(.semibold))
                                }
                            }
                            MenuField(title: "Сырьё", value: part.material) {
                                Button("Выбрать") { part.material = "" }
                                ForEach(materialChoices(part.material), id: \.self) { item in
                                    Button(item) { part.material = item }
                                }
                            }
                            HStack(alignment: .bottom, spacing: 10) {
                                GlassField(title: "Количество", text: $part.quantity, keyboard: .decimalPad, submit: .done)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Ед.").font(.system(size: 13, weight: .medium)).foregroundStyle(VectoTheme.mute)
                                    Text(part.unit)
                                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(VectoTheme.ink)
                                        .frame(maxWidth: .infinity, minHeight: 46)
                                        .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(VectoTheme.fieldLine, lineWidth: 1))
                                }.frame(width: 88)
                            }
                        }
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(VectoTheme.cardLine, lineWidth: 1))
                        .onChange(of: part.material) { _, material in
                            if let row = stock.first(where: { $0.name == material }) {
                                part.unit = row.unit
                            }
                        }
                    }
                    ActionPill(title: "Добавить сырьё", icon: "plus") {
                        parts.append(PartLine())
                    }
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle(recipe == nil ? "Новый рецепт" : "Рецепт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                StickySaveBar(title: "Сохранить", busy: working, enabled: !store.stale) {
                    Task { await save() }
                }
            }
            .sheet(isPresented: $pickingProduct) {
                NavigationStack {
                    List(productNames, id: \.self) { item in
                        Button(item) {
                            name = item
                            if let product = products.first(where: { $0.name == item }) { unit = product.unit }
                            pickingProduct = false
                        }
                    }
                    .navigationTitle("Продукция")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { pickingProduct = false } } }
                }.vectoSheetChrome()
            }
            .onAppear {
                guard let recipe else { return }
                name = recipe.name
                unit = recipe.outputUnit
                output = recipe.outputQuantity.fieldText
                parts = recipe.ingredients.map {
                    var line = PartLine()
                    line.material = $0.material
                    line.quantity = $0.quantity.fieldText
                    line.unit = $0.unit
                    return line
                }
            }
        }
    }

    private var productNames: [String] {
        Array(Set(products.map(\.name) + (recipe.map { [$0.name] } ?? []))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    private var stockNames: [String] {
        Array(Set(stock.map(\.name))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    private func materialChoices(_ current: String) -> [String] {
        var names = stockNames
        if !current.isEmpty && !names.contains(current) { names.insert(current, at: 0) }
        return names
    }
    private var units: [String] {
        Array(Set(["шт", "кг", "г", "л", "мл", unit] + products.map(\.unit) + stock.map(\.unit))).sorted()
    }

    private func save() async {
        guard let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            let draft = try RecipeDraft(name: name, outputUnit: unit, outputQuantity: output,
                                        ingredients: parts.map { ($0.material, $0.quantity, $0.unit) })
            try await api.saveRecipe(draft, existing: recipe)
            dismiss()
            store.refreshSoon()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Проверьте название, выход и состав."
        }
    }
}

struct PartnersBoard: View {
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @State private var query = ""
    @State private var creating = false
    @State private var summaryOpen = false
    @State private var kindFilter = "all"
    @State private var editingPartner: Partner?
    @State private var pendingDelete: Partner?
    @AppStorage("vecto.viewMode") private var viewMode = VectoViewMode.cards.rawValue

    var body: some View {
        let rows = data.partners ?? []
        let items = rows.filter { partner in
            let matchesQuery = query.isEmpty || partner.name.localizedStandardContains(query) || (partner.phone ?? "").localizedStandardContains(query)
            let kind = (partner.kind ?? "").lowercased()
            let matchesKind = kindFilter == "all"
                || (kindFilter == "buyer" && ["buyer", "customer", "покупатель", "both", "оба"].contains(kind))
                || (kindFilter == "supplier" && ["supplier", "поставщик", "both", "оба"].contains(kind))
            return matchesQuery && matchesKind
        }
        VStack(alignment: .leading, spacing: 12) {
            PageHeader(title: "Контрагенты", subtitle: "Поставщики и покупатели",
                       actionTitle: data.access.allows("counterparties") ? "Добавить контрагента" : nil) { creating = true }
            GlassCluster(spacing: 8) {
                HStack(spacing: 8) {
                    SearchCapsule(prompt: "Найти контрагента", text: $query)
                    ViewModeToggle(mode: $viewMode)
                }
            }
            SegmentedTrack(options: [("all", "Все"), ("buyer", "Покупатели"), ("supplier", "Поставщики")], value: $kindFilter)
            SummaryToggle(expanded: $summaryOpen)
            if summaryOpen {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    partnerKpi("Контрагентов", "\(rows.count)")
                    partnerKpi("В пути", "\(data.waiting.count)")
                    partnerKpi("К отгрузке", "\(data.attention.shipments)")
                    partnerKpi("Найдено", "\(items.count)")
                }
            }
            if let partnersError = data.partnersError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(partnersError)
                    Button("Повторить") { Task { await store.refresh() } }
                        .font(.subheadline.weight(.semibold))
                }.panel()
            }
            if data.partners == nil && data.partnersError == nil {
                Text("Не удалось загрузить контрагентов. Потяните вниз для обновления.").panel()
            } else if items.isEmpty && data.partners != nil {
                EmptyGlass(icon: "person.2", title: "Контрагентов нет", text: "Добавьте поставщика или покупателя.")
            } else if (VectoViewMode(rawValue: viewMode) ?? .cards) == .table {
                partnerTable(items)
            } else {
                LazyVStack(spacing: VectoListMetrics.cardGap) {
                    ForEach(items) { partner in
                        partnerCard(partner)
                    }
                }
            }
        }
        .confirmationDialog("Удалить контрагента?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                guard let partner = pendingDelete else { return }
                pendingDelete = nil
                Task { await store.removeDocument(kind: "partner", id: String(partner.id), permission: "counterparties") }
            }
            Button("Отмена", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("«\(pendingDelete?.name ?? "")» будет удалён.")
        }
        .sheet(isPresented: $creating) { PartnerSheet().vectoSheetChrome() }
        .sheet(item: $editingPartner) { partner in PartnerSheet(partner: partner).vectoSheetChrome() }
    }

    private func partnerKpi(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.9)
            Spacer(minLength: 4)
            Text(value).font(.system(size: 22, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }

    private func partnerTable(_ items: [Partner]) -> some View {
        VectoTable(
            columns: [
                VectoTableColumn(id: "name", title: "Контрагент", flexible: true),
                VectoTableColumn(id: "kind", title: "Тип", alignment: .trailing, width: VectoTableMetrics.kind),
                VectoTableColumn(id: "balance", title: "Баланс", alignment: .trailing, width: VectoTableMetrics.balance)
            ],
            items: items,
            onSelect: { editingPartner = $0 },
            trailingSwipe: { partner in
                [
                    CardSwipeAction("Изменить", icon: "pencil", run: { editingPartner = partner }),
                    CardSwipeAction("Скопировать", icon: "doc.on.doc", run: {
                        UIPasteboard.general.string = partner.name
                        VectoHaptic.success()
                    }),
                    CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                        pendingDelete = partner
                    })
                ]
            }
        ) { partner, _ in
            HStack(spacing: 8) {
                TableNameCell(title: partner.name, subtitle: partner.phone)
                TableValueCell(text: partner.kindLabel, mono: false, width: 96)
                TableValueCell(text: partner.balanceLabel, width: 92)
            }
        }
    }

    private func partnerCard(_ partner: Partner) -> some View {
        HStack(spacing: 12) {
            AvatarMark(name: partner.name, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(partner.name).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text([partner.kindLabel, partner.phone].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(partner.balanceLabel)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(VectoTheme.ink)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VectoTheme.muteSoft)
        }
        .vectoItemCard()
        .onTapGesture { editingPartner = partner }
        .cardSwipe(rowID: "partner-\(partner.id)", trailing: [
            CardSwipeAction("Изменить", icon: "pencil", run: { editingPartner = partner }),
            CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                pendingDelete = partner
            })
        ])
    }

    private func partnerKind(_ partner: Partner) -> String {
        let transit = data.index.inTransit[String(partner.id), default: 0]
        let ship = data.index.toShip[String(partner.id), default: 0]
        if transit > 0 && ship > 0 { return "Оба" }
        if transit > 0 { return "Поставщик" }
        if ship > 0 { return "Покупатель" }
        return "Контрагент"
    }

    private func partnerBalance(_ partner: Partner) -> String {
        let transit = data.index.inTransit[String(partner.id), default: 0]
        let ship = data.index.toShip[String(partner.id), default: 0]
        if transit == 0 && ship == 0 { return "—" }
        return "\(transit) / \(ship)"
    }
}

private struct PartnerSheet: View {
    var partner: Partner? = nil
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind = "both"
    @State private var city = ""
    @State private var address = ""
    @State private var phone = ""
    @State private var problem = ""
    @State private var working = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, city, address, phone }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ChainGlassField(title: "Название", text: $name, focus: $focus, equals: .name, submit: .next) { focus = .city }
                    Picker("Тип", selection: $kind) {
                        Text("Покупатель").tag("buyer")
                        Text("Поставщик").tag("supplier")
                        Text("Оба").tag("both")
                    }.pickerStyle(.segmented)
                    ChainGlassField(title: "Город", hint: "Необязательно", text: $city, focus: $focus, equals: .city, submit: .next) { focus = .address }
                    ChainGlassField(title: "Адрес", hint: "Необязательно", text: $address, focus: $focus, equals: .address, submit: .next) { focus = .phone }
                    ChainGlassField(title: "Телефон", hint: "Необязательно", text: $phone, keyboard: .phonePad, focus: $focus, equals: .phone, submit: .done) { focus = nil }
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle(partner == nil ? "Новый контрагент" : "Контрагент")
            .onAppear {
                guard let partner else { return }
                name = partner.name
                kind = ["buyer", "supplier", "both"].contains(partner.kind ?? "") ? (partner.kind ?? "both") : "both"
                phone = partner.phone ?? ""
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                StickySaveBar(title: "Сохранить", busy: working, enabled: !store.stale) { Task { await save() } }
            }
        }
    }

    private func save() async {
        working = true
        defer { working = false }
        do {
            try await store.savePartner(try PartnerDraft(name: name, kind: kind, city: city, address: address, phone: phone), id: partner?.id)
            dismiss()
            store.refreshSoon()
        } catch { problem = (error as? LocalizedError)?.errorDescription ?? "Введите название контрагента" }
    }
}

struct ReportsHub: View {
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @State private var catalog: [ReportCatalog.Item] = []
    @State private var selected: ReportCatalog.Item?
    @State private var table: ReportTable?
    @State private var period = "30d"
    @State private var loading = false
    @State private var error = ""
    @State private var shareURL: URL?
    @State private var summaryOpen = true

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Отчёты", subtitle: "Остатки, закупки, продажи, прибыль и производство")
                SummaryToggle(expanded: $summaryOpen)
                if summaryOpen {
                    MovementSummary(data: data)
                    reportChart
                }
                if loading && catalog.isEmpty { LoadingGlass(text: "Загружаем отчёты") }
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(VectoTheme.honey) }
                ForEach(catalog) { item in
                    Button {
                        selected = item
                        Task { await open(item) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline).foregroundStyle(.primary)
                                if let description = item.description {
                                    Text(description).font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }.panel()
                    }.buttonStyle(PressableStyle())
                }
                HoneyButton(title: "Поделиться сводкой", icon: "square.and.arrow.up") {
                    shareURL = exportSummary()
                }
            }.padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await loadCatalog(); await store.refresh() }
        .enableInteractivePop()
        .task { await loadCatalog() }
        .sheet(item: $selected) { item in
            NavigationStack {
                reportBody(item)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Поделиться") { shareURL = exportTable(item) }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Готово") { selected = nil } }
                    }
            }.vectoSheetChrome()
        }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL {
                VStack(spacing: 16) {
                    Text("Файл отчёта готов").font(.headline)
                    ShareLink(item: shareURL) {
                        Label("Поделиться файлом", systemImage: "square.and.arrow.up")
                            .font(.headline)
                    }
                }
                .padding()
                .presentationDetents([.height(180)])
                .vectoSheetChrome()
            }
        }
    }

    private var reportChart: some View {
        let report = MovementReport(days: 7, now: data.refreshed, purchases: data.purchases,
                                    sales: data.sales ?? [], jobs: data.production)
        let bars: [(String, Double)] = [
            ("Принято", NSDecimalNumber(decimal: report.received.value).doubleValue),
            ("Отгружено", NSDecimalNumber(decimal: report.shipped.value).doubleValue)
        ]
        return VStack(alignment: .leading, spacing: 10) {
            Text("Движение за \(RussianPlural.form(7, "день", "дня", "дней"))").font(.headline)
            Chart(bars, id: \.0) { item in
                BarMark(x: .value("Показатель", item.0), y: .value("Сумма", item.1))
                    .foregroundStyle(item.0 == "Принято" ? Color.copper : Color.stockOK)
                    .cornerRadius(6)
            }
            .frame(height: 160)
            .chartYAxis { AxisMarks(position: .leading) }
        }.panel()
    }

    @ViewBuilder private func reportBody(_ item: ReportCatalog.Item) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(title: item.title, subtitle: item.description)
                Picker("Период", selection: $period) {
                    Text(RussianPlural.form(30, "день", "дня", "дней")).tag("30d")
                    Text("Месяц").tag("month")
                    Text("Всё время").tag("all")
                }.pickerStyle(.segmented)
                    .onChange(of: period) { _, _ in Task { await open(item) } }
                if loading { ProgressView() }
                if let table {
                    tableChart(table)
                    ForEach(table.groups.indices, id: \.self) { index in
                        let group = table.groups[index]
                        VStack(alignment: .leading, spacing: 8) {
                            if let label = group.label { Text(label).font(.headline) }
                            if let subtotal = group.subtotal {
                                LabeledContent("Итого", value: subtotal.moneyDisplay(currency: table.currency ?? ""))
                                    .font(.footnote.weight(.semibold).monospacedDigit())
                            }
                            ForEach(group.rows.indices, id: \.self) { row in
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(table.columns) { column in
                                        LabeledContent(column.label, value: group.rows[row][column.id]?.display(columnType: column.type, currency: table.currency) ?? "—")
                                            .font(.subheadline.monospacedDigit())
                                    }
                                }.panel()
                            }
                        }
                    }
                    if let subtotal = table.subtotal {
                        LabeledContent("Итого", value: table.currency.map { subtotal.money($0) } ?? subtotal.moneyDisplay())
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .panel()
                    }
                    if table.groups.isEmpty { Text("За выбранный период строк нет").foregroundStyle(.secondary) }
                }
            }.padding(16)
        }.background(Backdrop())
            .refreshable { await open(item) }
    }

    @ViewBuilder private func tableChart(_ table: ReportTable) -> some View {
        let points = chartPoints(table)
        if points.count >= 2 {
            Chart(points, id: \.label) { point in
                BarMark(x: .value("Строка", point.label), y: .value("Значение", point.value))
                    .foregroundStyle(Color.copper)
                    .cornerRadius(5)
            }
            .frame(height: 180)
            .panel()
        }
    }

    private func chartPoints(_ table: ReportTable) -> [(label: String, value: Double)] {
        guard let numeric = table.columns.first(where: { $0.type == "money" || $0.type == "number" || $0.type == "count" }) ?? table.columns.dropFirst().first,
              let labelCol = table.columns.first else { return [] }
        return table.groups.flatMap(\.rows).prefix(8).compactMap { row in
            let label = row[labelCol.id]?.display ?? "—"
            guard case .number(let value) = row[numeric.id] else { return nil }
            return (String(label.prefix(12)), NSDecimalNumber(decimal: value).doubleValue)
        }
    }

    private func loadCatalog() async {
        guard let api = store.sessionAPI else { return }
        loading = true
        do {
            catalog = try await api.reports().reports
            error = ""
        } catch { self.error = "Серверные отчёты недоступны. Ниже — движение по загруженным документам." }
        loading = false
    }

    private func open(_ item: ReportCatalog.Item) async {
        guard let api = store.sessionAPI else { return }
        loading = true
        do { table = try await api.report(item.id, period: period); error = "" }
        catch { table = nil; self.error = "Не удалось построить отчёт" }
        loading = false
    }

    private func exportSummary() -> URL? {
        let report = MovementReport(days: 30, now: data.refreshed, purchases: data.purchases,
                                    sales: data.sales ?? [], jobs: data.production)
        var lines = ["VECTO · сводка склада", data.settings?.companyName ?? "VECTO", ""]
        lines.append("Принято: \(report.received.count) док. · \(report.received.value.money(data.currency))")
        lines.append("Отгружено: \(report.shipped.count) док. · \(report.shipped.value.money(data.currency))")
        for unit in report.production.keys.sorted() {
            lines.append("Выпущено: \((report.production[unit] ?? 0).display) \(unit)")
        }
        return writeTemp(lines.joined(separator: "\n"), name: "vecto-svodka.txt")
    }

    private func exportTable(_ item: ReportCatalog.Item) -> URL? {
        guard let table else { return exportSummary() }
        var csv = table.columns.map(\.label).joined(separator: ",") + "\n"
        for group in table.groups {
            for row in group.rows {
                csv += table.columns.map { csvEscape(row[$0.id]?.display ?? "") }.joined(separator: ",") + "\n"
            }
        }
        return writeTemp(csv, name: "vecto-\(item.id).csv")
    }

    private func csvEscape(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private func writeTemp(_ text: String, name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }
}

struct MovementSummary: View {
    let data: Workspace.Snapshot
    @State private var days = 7

    var body: some View {
        let report = MovementReport(days: days, now: data.refreshed, purchases: data.purchases,
                                    sales: data.sales ?? [], jobs: data.production)
        VStack(alignment: .leading, spacing: 12) {
            Text("Движение за период").font(.headline)
            Picker("Период", selection: $days) {
                Text("Сегодня").tag(1)
                Text(RussianPlural.form(7, "день", "дня", "дней")).tag(7)
                Text(RussianPlural.form(30, "день", "дня", "дней")).tag(30)
            }.pickerStyle(.segmented)
            if data.access.allows("purchases") {
                LabeledContent("Принято", value: "\(report.received.count) док. · \(report.received.value.money(data.currency))")
                    .monospacedDigit()
            }
            if data.access.allows("sales") {
                LabeledContent("Отгружено", value: "\(report.shipped.count) док. · \(report.shipped.value.money(data.currency))")
                    .monospacedDigit()
            }
            if data.access.allows("production") {
                ForEach(report.production.keys.sorted(), id: \.self) { unit in
                    LabeledContent("Выпущено", value: "\((report.production[unit] ?? 0).display) \(unit)")
                        .monospacedDigit()
                }
            }
        }.panel()
    }
}

struct FaceIDTimeoutPicker: View {
    @Binding var seconds: Int
    var enabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Блокировка через")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(enabled ? VectoTheme.ink : VectoTheme.mute)
            SegmentedTrack(
                options: FaceIDLockTimeout.allCases.map { ($0.rawValue, $0.title) },
                value: Binding(
                    get: { FaceIDLockTimeout.resolved(seconds).rawValue },
                    set: { seconds = FaceIDLockTimeout.resolved($0).rawValue }
                )
            )
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityElement(children: .contain)
    }
}

struct WarehouseSettings: View {
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @AppStorage(Workspace.faceIDKey) private var faceID = false
    @AppStorage(Workspace.faceIDTimeoutKey) private var faceIDTimeout = FaceIDLockTimeout.fiveMinutes.rawValue
    @State private var company = ""
    @State private var currency = ""
    @State private var threshold = ""
    @State private var problem = ""
    @State private var saved = false
    @State private var working = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case company, currency, threshold }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Настройки склада", subtitle: "Название, валюта и порог низкого остатка")
                ChainGlassField(title: "Компания", text: $company, focus: $focus, equals: .company, submit: .next) { focus = .currency }
                ChainGlassField(title: "Валюта", text: $currency, focus: $focus, equals: .currency, submit: .next) { focus = .threshold }
                ChainGlassField(title: "Порог низкого остатка, ед.", text: $threshold, keyboard: .decimalPad, focus: $focus, equals: .threshold, submit: .done) {
                    focus = nil
                    Task { await save() }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                if saved { Label("Сохранено", systemImage: "checkmark.circle").foregroundStyle(Color.stockOK) }
                HoneyButton(title: "Сохранить", icon: "checkmark", busy: working) { Task { await save() } }
                    .disabled(store.stale || data.access.role != "admin")
                if data.access.role != "admin" {
                    Text("Изменять настройки склада может администратор.").font(.footnote).foregroundStyle(.secondary)
                }
                VectoInsetGroup(title: "Безопасность") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Face ID", isOn: $faceID)
                        FaceIDTimeoutPicker(seconds: $faceIDTimeout, enabled: faceID)
                        Text(faceID ? "\(FaceIDLockTimeout.resolved(faceIDTimeout).lockFootnote) Face ID не спрашивается при каждом открытии." : "Сеанс открывается сразу. Face ID можно включить здесь.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .frame(minHeight: 60, alignment: .leading)
                }
                NavigationLink {
                    CrashReportsView()
                } label: {
                    HStack {
                        Text("Отчёты об ошибках")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(VectoTheme.ink)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(VectoTheme.mute)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(PressableStyle())
                .vectoItemCard()
            }.padding(16)
        }
        .vectoKeyboardChrome()
        .background(Backdrop())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .enableInteractivePop()
        .onAppear {
            company = data.settings?.companyName ?? ""
            currency = data.settings?.currency ?? ""
            threshold = data.settings?.lowStockThreshold?.fieldText ?? "10"
        }
    }

    private func save() async {
        guard let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            CrashReporter.shared.breadcrumb("save.settings")
            try await api.saveSettings(try SettingsDraft(companyName: company, currency: currency, threshold: threshold))
            store.refreshSoon()
            saved = true
            problem = ""
        } catch { problem = (error as? LocalizedError)?.errorDescription ?? "Проверьте название, валюту и порог." }
    }
}
