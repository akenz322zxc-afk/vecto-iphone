import SwiftUI

struct RecipesBoard: View {
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @State private var query = ""
    @State private var editing: Recipe?
    @State private var creating = false

    var body: some View {
        let rows = data.recipes ?? []
        let items = rows.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) || $0.ingredients.contains { $0.material.localizedStandardContains(query) }
        }
        VStack(alignment: .leading, spacing: 12) {
            PageHeader(title: "Рецепты", subtitle: "Состав продукции и выход готовых изделий",
                       actionTitle: data.access.allows("recipes") ? "Новый рецепт" : nil) { creating = true }
            TextField("Найти рецепт", text: $query)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(.primary.opacity(0.08), in: Capsule())
            if data.recipes == nil {
                Text("Не удалось загрузить рецепты. Потяните вниз для обновления.").panel()
            } else if items.isEmpty {
                EmptyGlass(icon: "book", title: "Рецептов нет", text: "Добавьте первый рецепт: выход и состав сырья.")
            } else {
                ForEach(items) { recipe in
                    Button { editing = recipe } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                SectionGlyph(symbol: "book.closed")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(recipe.name).font(.headline).foregroundStyle(.primary)
                                    Text("Выход \(recipe.outputQuantity.display) \(recipe.outputUnit) · \(recipe.ingredients.count) поз.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            ForEach(recipe.ingredients.indices, id: \.self) { i in
                                let part = recipe.ingredients[i]
                                LabeledContent(part.material, value: "\(part.quantity.display) \(part.unit)")
                                    .font(.subheadline.monospacedDigit())
                            }
                        }.panel()
                    }.buttonStyle(.plain)
                }
            }
        }
        .sheet(isPresented: $creating) { RecipeSheet(recipe: nil, stock: data.stock) }
        .sheet(item: $editing) { recipe in RecipeSheet(recipe: recipe, stock: data.stock) }
    }
}

private struct RecipeSheet: View {
    let recipe: Recipe?
    let stock: [Material]
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var unit = "шт"
    @State private var output = "1"
    @State private var parts: [PartLine] = [PartLine()]
    @State private var problem = ""
    @State private var working = false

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
                    GlassField(title: "Название", text: $name)
                    GlassField(title: "Единица выхода", text: $unit)
                    GlassField(title: "Выход", text: $output)
                    Text("Состав").font(.headline)
                    ForEach($parts) { $part in
                        VStack(alignment: .leading, spacing: 8) {
                            GlassField(title: "Сырьё", text: $part.material)
                            HStack {
                                GlassField(title: "Количество", text: $part.quantity)
                                GlassField(title: "Ед.", text: $part.unit)
                            }
                        }.panel()
                    }
                    Button("Добавить сырьё") { parts.append(PartLine()) }
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .background(Backdrop())
            .navigationTitle(recipe == nil ? "Новый рецепт" : "Рецепт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }.disabled(working || store.stale)
                }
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

    private func save() async {
        guard let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            let draft = try RecipeDraft(name: name, outputUnit: unit, outputQuantity: output,
                                        ingredients: parts.map { ($0.material, $0.quantity, $0.unit) })
            try await api.saveRecipe(draft, existing: recipe)
            await store.refresh()
            dismiss()
        } catch { problem = "Проверьте название, выход и состав." }
    }
}

struct PartnersBoard: View {
    let data: Workspace.Snapshot
    @State private var query = ""
    @State private var creating = false

    var body: some View {
        let rows = data.partners ?? []
        let items = rows.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        VStack(alignment: .leading, spacing: 12) {
            PageHeader(title: "Контрагенты", subtitle: "Поставщики и покупатели",
                       actionTitle: data.access.allows("counterparties") ? "Добавить контрагента" : nil) { creating = true }
            TextField("Найти контрагента", text: $query)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(.primary.opacity(0.08), in: Capsule())
            if data.partners == nil {
                Text("Не удалось загрузить контрагентов. Потяните вниз для обновления.").panel()
            } else if items.isEmpty {
                EmptyGlass(icon: "person.2", title: "Контрагентов нет", text: "Добавьте поставщика или покупателя.")
            } else {
                ForEach(items, id: \.id) { partner in
                    HStack(spacing: 12) {
                        Text(String(partner.name.prefix(1)).uppercased())
                            .font(.headline).foregroundStyle(VectoTheme.honey).frame(width: 42, height: 42)
                            .background(VectoTheme.honey.opacity(0.13), in: Circle())
                        VStack(alignment: .leading, spacing: 6) {
                            Text(partner.name).font(.headline)
                            HStack(spacing: 14) {
                                if data.access.allows("purchases") {
                                    Label("В пути \(data.index.inTransit[String(partner.id), default: 0])", systemImage: "truck.box")
                                }
                                if data.sales != nil {
                                    Label("К отгрузке \(data.index.toShip[String(partner.id), default: 0])", systemImage: "arrow.up.right")
                                }
                            }.font(.caption).foregroundStyle(.secondary)
                        }
                    }.panel()
                }
            }
        }
        .sheet(isPresented: $creating) { PartnerSheet() }
    }
}

private struct PartnerSheet: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind = "both"
    @State private var city = ""
    @State private var address = ""
    @State private var phone = ""
    @State private var problem = ""
    @State private var working = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GlassField(title: "Название", text: $name)
                    Picker("Тип", selection: $kind) {
                        Text("Покупатель").tag("buyer")
                        Text("Поставщик").tag("supplier")
                        Text("Оба").tag("both")
                    }.pickerStyle(.segmented)
                    GlassField(title: "Город", hint: "Необязательно", text: $city)
                    GlassField(title: "Адрес", hint: "Необязательно", text: $address)
                    GlassField(title: "Телефон", hint: "Необязательно", text: $phone)
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .background(Backdrop())
            .navigationTitle("Новый контрагент")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }.disabled(working || store.stale)
                }
            }
        }
    }

    private func save() async {
        guard let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            try await api.addPartner(try PartnerDraft(name: name, kind: kind, city: city, address: address, phone: phone))
            await store.refresh()
            dismiss()
        } catch { problem = "Введите название контрагента" }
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Отчёты", subtitle: "Остатки, закупки, продажи, прибыль и производство")
                MovementSummary(data: data)
                if loading && catalog.isEmpty { ProgressView() }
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
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }.panel()
                    }.buttonStyle(.plain)
                }
            }.padding(16)
        }
        .background(Backdrop())
        .navigationTitle("Отчёты").navigationBarTitleDisplayMode(.inline)
        .task { await loadCatalog() }
        .sheet(item: $selected) { item in
            NavigationStack {
                reportBody(item)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { selected = nil } } }
            }
        }
    }

    @ViewBuilder private func reportBody(_ item: ReportCatalog.Item) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(title: item.title, subtitle: item.description)
                Picker("Период", selection: $period) {
                    Text("30 дней").tag("30d")
                    Text("Месяц").tag("month")
                    Text("Всё время").tag("all")
                }.pickerStyle(.segmented)
                    .onChange(of: period) { _, _ in Task { await open(item) } }
                if loading { ProgressView() }
                if let table {
                    ForEach(table.groups.indices, id: \.self) { index in
                        let group = table.groups[index]
                        VStack(alignment: .leading, spacing: 8) {
                            if let label = group.label { Text(label).font(.headline) }
                            ForEach(group.rows.indices, id: \.self) { row in
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(table.columns) { column in
                                        LabeledContent(column.label, value: group.rows[row][column.id]?.display ?? "—")
                                            .font(.subheadline)
                                    }
                                }.panel()
                            }
                        }
                    }
                    if table.groups.isEmpty { Text("За выбранный период строк нет").foregroundStyle(.secondary) }
                }
            }.padding(16)
        }.background(Backdrop())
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
                Text("7 дней").tag(7)
                Text("30 дней").tag(30)
            }.pickerStyle(.segmented)
            if data.access.allows("purchases") {
                LabeledContent("Принято", value: "\(report.received.count) док. · \(report.received.value.display) \(data.currency)")
            }
            if data.access.allows("sales") {
                LabeledContent("Отгружено", value: "\(report.shipped.count) док. · \(report.shipped.value.display) \(data.currency)")
            }
            if data.access.allows("production") {
                ForEach(report.production.keys.sorted(), id: \.self) { unit in
                    LabeledContent("Выпущено", value: "\((report.production[unit] ?? 0).display) \(unit)")
                }
            }
        }.panel()
    }
}

struct WarehouseSettings: View {
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @State private var company = ""
    @State private var currency = ""
    @State private var threshold = ""
    @State private var problem = ""
    @State private var saved = false
    @State private var working = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Настройки склада", subtitle: "Название, валюта и порог низкого остатка")
                GlassField(title: "Компания", text: $company)
                GlassField(title: "Валюта", text: $currency)
                GlassField(title: "Порог низкого остатка", text: $threshold)
                if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                if saved { Label("Сохранено", systemImage: "checkmark.circle").foregroundStyle(Color.stockOK) }
                HoneyButton(title: "Сохранить", icon: "checkmark", busy: working) { Task { await save() } }
                    .disabled(store.stale || data.access.role != "admin")
                if data.access.role != "admin" {
                    Text("Изменять настройки склада может администратор.").font(.footnote).foregroundStyle(.secondary)
                }
            }.padding(16)
        }
        .background(Backdrop())
        .navigationTitle("Настройки").navigationBarTitleDisplayMode(.inline)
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
            try await api.saveSettings(try SettingsDraft(companyName: company, currency: currency, threshold: threshold))
            await store.refresh()
            saved = true
            problem = ""
        } catch { problem = "Проверьте название, валюту и порог." }
    }
}
