import SwiftUI

@main
@MainActor
struct VectoApp: App {
    @StateObject private var store = Workspace()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let data = store.data {
                    MainTabs(data: data)
                } else {
                    SignInView()
                }
            }
            .environmentObject(store)
            .tint(Color.copper)
            .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
            .alert("VECTO", isPresented: Binding(get: { store.alert != nil }, set: { if !$0 { store.alert = nil } })) {
                Button("Понятно", role: .cancel) {}
            } message: { Text(store.alert ?? "") }
            .onChange(of: phase) { _, next in
                if next == .background { store.lock() }
            }
        }
    }
}

extension Color {
    static let copper = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.65, blue: 0.42, alpha: 1)
            : UIColor(red: 0.60, green: 0.27, blue: 0.10, alpha: 1)
    })
}

struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.085, green: 0.076, blue: 0.071) : Color(red: 0.98, green: 0.966, blue: 0.95))
            RadialGradient(colors: [.copper.opacity(0.24), .clear], center: .topTrailing, startRadius: 0, endRadius: 460)
        }.ignoresSafeArea()
    }
}

extension View {
    func panel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(.primary.opacity(0.09)))
    }
}

struct SignInView: View {
    @EnvironmentObject private var store: Workspace
    @State private var company = ""
    @State private var name = ""
    @State private var password = ""
    @State private var code = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 12) {
                        Image("Mark").resizable().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 15))
                        Text("VECTO").font(.title.bold()).tracking(1.5)
                    }.padding(.top, 50)
                    Text("Ваш склад").font(.largeTitle.bold())
                    if store.locked {
                        Button { Task { await store.unlock() } } label: {
                            Label("Открыть склад", systemImage: "lock.open").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                        Button("Войти заново") { Task { await store.logout() } }
                    } else {
                        VStack(spacing: 16) {
                            if store.challenge == nil {
                                TextField("Код компании, если есть", text: $company)
                                Divider()
                                TextField("Логин", text: $name).textContentType(.username)
                                Divider()
                                SecureField("Пароль", text: $password).textContentType(.password)
                            } else {
                                Text("Введите код из приложения-аутентификатора")
                                TextField("Код подтверждения", text: $code)
                                    .textContentType(.oneTimeCode).keyboardType(.numberPad)
                            }
                        }
                        .textInputAutocapitalization(.never).autocorrectionDisabled().panel()
                        Button {
                            let secret = password
                            let answer = code
                            password = ""
                            code = ""
                            Task { await store.login(name: name, password: secret, company: company, code: answer) }
                        } label: {
                            Text("Войти").fontWeight(.semibold).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.challenge == nil ? name.isEmpty || password.isEmpty : code.isEmpty)
                        if store.challenge != nil { Button("Назад ко входу") { store.lock() } }
                    }
                    if store.busy { ProgressView().frame(maxWidth: .infinity) }
                    Label("sklad.vectoapp.uz", systemImage: "lock.shield").font(.footnote).foregroundStyle(.secondary)
                }
                .controlSize(.large).disabled(store.busy).padding(24)
            }.scrollDismissesKeyboard(.interactively)
        }.onChange(of: phase) { _, next in
            if next == .background { password = ""; code = "" }
        }
    }
}

private enum SectionTab: String, Hashable {
    case overview = "Обзор", materials = "Склад", purchases = "Закупки", production = "Производство", products = "Продукция"
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .materials: return "building.2"
        case .purchases: return "truck.box"
        case .production: return "flask"
        case .products: return "shippingbox"
        }
    }
}

private enum Filter: String, CaseIterable {
    case all = "Все", open = "В работе", finished = "Готово"
}

struct MainTabs: View {
    let data: Workspace.Snapshot
    @State private var selected = SectionTab.overview
    @State private var exit = false
    @State private var actions = false
    @State private var menu = false
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var job: Production?
    @State private var order: Purchase?
    @EnvironmentObject private var store: Workspace
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var pill

    private var tabs: [SectionTab] {
        var result: [SectionTab] = [.overview]
        if data.access.allows("materials") { result.append(.materials) }
        if data.access.allows("purchases") { result.append(.purchases) }
        if data.access.allows("production") { result.append(.production) }
        if data.access.allows("products") { result.append(.products) }
        return result
    }

    private func open(_ tab: SectionTab, _ scope: Filter = .all) {
        actions = false
        menu = false
        query = ""
        filter = scope
        selected = tabs.contains(tab) ? tab : .overview
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if selected == .overview { overview }
                        else { register }
                    }.padding(.horizontal, 16).padding(.vertical, 12)
                }
                .id(selected)
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await store.refresh() }
            }
            .navigationTitle(selected == .overview ? "Обзор склада" : selected.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { open(.overview) } label: {
                        Image("Mark").resizable().frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 9))
                    }.accessibilityLabel("Обзор склада")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.busy { ProgressView() }
                    else { Button("Обновить", systemImage: "arrow.clockwise") { Task { await store.refresh() } } }
                    Button("Все разделы", systemImage: "person.crop.circle") { menu = true }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
            .sheet(isPresented: $menu) { sections }
            .sheet(isPresented: $actions) { shortcuts }
            .sheet(item: $job) { row in ReleaseSheet(task: row, stock: data.stock) }
            .confirmationDialog("Принять на склад?", isPresented: Binding(
                get: { order != nil }, set: { if !$0 { order = nil } }
            ), titleVisibility: .visible, presenting: order) { row in
                Button("Принять \(row.quantity.display) \(row.unit ?? "")") {
                    let plan = ReceivingPlan(purchase: row)
                    Task { await store.receive(plan) }
                }
                Button("Отмена", role: .cancel) {}
            } message: { row in
                Text("\(row.materialName) · \(data.supplier(row))\nЗаказ от \(WarehouseDate.label(row.date))\nСумма \(money(row.total))")
            }
        }
        .onChange(of: tabs) { _, available in
            if !available.contains(selected) { open(.overview) }
            if !available.contains(.purchases) { order = nil }
            if !available.contains(.production) || !available.contains(.materials) { job = nil }
        }
    }

    private var dock: some View {
        HStack(spacing: 2) {
            ForEach(tabs.filter { $0 != .products }, id: \.self) { tab in
                dockItem(tab)
            }
            if tabs.contains(.purchases) || (tabs.contains(.production) && tabs.contains(.materials)) {
                Button { actions = true } label: {
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.black).frame(width: 44, height: 44)
                        .background(Color(red: 0.91, green: 0.61, blue: 0.4), in: Circle())
                }.accessibilityLabel("Быстрые действия")
            }
            Button { menu = true } label: {
                Image(systemName: "square.grid.3x3.fill").frame(width: 44, height: 44)
                    .background(Color.primary.opacity(selected == .products ? 0.15 : 0), in: Circle())
            }.accessibilityLabel("Все разделы")
        }
        .buttonStyle(.plain).padding(5).frame(maxWidth: 520)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.15)))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .animation(reduced ? nil : .snappy(duration: 0.24), value: selected)
    }

    private func dockItem(_ tab: SectionTab) -> some View {
        let active = tab == selected
        let count = tab == .purchases ? data.waiting.count : tab == .production ? data.pending.count : 0
        return Button {
            open(tab, (tab == .production || tab == .purchases) ? .open : .all)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.icon).font(.system(size: 18))
                if active {
                    ViewThatFits(in: .horizontal) {
                        Text(tab == .production ? "Выпуск" : tab.rawValue).font(.footnote.bold()).fixedSize()
                        Color.clear.frame(width: 0, height: 1)
                    }
                }
            }.foregroundStyle(active ? Color(uiColor: .systemBackground) : Color.primary)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .contentShape(Capsule())
                .background {
                    if active { Capsule().fill(.primary).matchedGeometryEffect(id: "page", in: pill) }
                }
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : String(count))
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                            .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                            .background(tab == .production ? Color(red: 1, green: 0.53, blue: 0.48) : Color.orange, in: Capsule())
                            .offset(y: -3)
                    }
                }
        }.layoutPriority(active ? 1 : 0)
            .accessibilityLabel(tab.rawValue).accessibilityValue(count > 0 ? String(count) : "")
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var sections: some View {
        NavigationStack {
            List {
                Section(data.settings?.companyName ?? "VECTO") {
                    ForEach(tabs, id: \.self) { tab in
                        Button { open(tab) } label: {
                            HStack {
                                Label(tab.rawValue, systemImage: tab.icon)
                                Spacer()
                                if selected == tab { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
                Section("Приложение") {
                    LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                    if let url = URL(string: "https://github.com/akenz322zxc-afk/vecto-iphone/releases") {
                        Link("Проверить выпуски в GitHub", destination: url)
                    }
                }
                Section {
                    Button("Выйти из аккаунта", role: .destructive) { exit = true }
                        .disabled(store.busy)
                        .confirmationDialog("Выйти из VECTO?", isPresented: $exit) {
                            Button("Выйти", role: .destructive) { Task { await store.logout() } }
                        }
                }
            }.scrollContentBackground(.hidden).background(Backdrop()).navigationTitle("Все разделы")
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private var shortcuts: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if tabs.contains(.purchases) { tile(.purchases, "Принять поставку", data.waiting.count, .open) }
                if tabs.contains(.production) && tabs.contains(.materials) {
                    tile(.production, "Выпустить продукцию", data.pending.count, .open)
                }
            }.padding().navigationTitle("Быстрые действия")
                .navigationBarTitleDisplayMode(.inline)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Backdrop())
        }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }

    @ViewBuilder private var overview: some View {
        HStack {
            Text(data.settings?.companyName ?? "VECTO").font(.headline)
            Spacer()
            Text(data.refreshed, style: .time).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
        if tabs.contains(.materials) {
            let summary = StockSummary(data.stock, minimum: data.minimum)
            Button { open(.materials) } label: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label("Сырьё на складе", systemImage: SectionTab.materials.icon)
                        Spacer()
                        Image(systemName: "arrow.up.right").foregroundStyle(Color.copper)
                    }.font(.headline)
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(summary.inStock)).font(.largeTitle.bold().monospacedDigit())
                        Text("из \(summary.total) в наличии").foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(summary.inStock), total: Double(max(1, summary.total))).tint(.copper)
                    HStack {
                        Text("Нет в наличии").font(.subheadline)
                        Spacer()
                        Text(String(summary.empty)).bold()
                    }
                }.panel()
            }.buttonStyle(.plain)
            if summary.low > 0 {
                tile(.materials, data.minimum == nil ? "Нет в наличии" : "Мало или нет в наличии", summary.low, .open)
            }
        }
        if tabs.contains(.purchases) { tile(.purchases, "Закупки в пути", data.waiting.count, .open) }
        if tabs.contains(.production) { tile(.production, "Задания в работе", data.pending.count, .open) }
        if tabs.contains(.products) { tile(.products, "Готовая продукция", data.products?.count, .all) }
        if tabs.count == 1 { Text("Нет доступных разделов. Уточните доступ у администратора.").panel() }
        if !data.pending.isEmpty {
            Text("Очередь производства").font(.title3.bold()).padding(.top, 8)
            ForEach(data.pending.sorted { $0.date < $1.date }.prefix(3)) { row in productionCard(row) }
        }
    }

    private func tile(_ tab: SectionTab, _ title: String, _ count: Int?, _ scope: Filter) -> some View {
        Button { open(tab, scope) } label: {
            HStack(spacing: 12) {
                Image(systemName: tab.icon).foregroundStyle(Color.copper)
                    .frame(width: 38, height: 38).background(Color.copper.opacity(0.12), in: Circle())
                Text(title).font(.headline)
                Spacer()
                Text(count.map { String($0) } ?? "—").font(.title2.bold()).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.panel()
        }.buttonStyle(.plain)
    }

    private func money(_ value: Decimal?) -> String {
        guard let value else { return "—" }
        return [value.display, data.currency].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func matches(_ value: String) -> Bool {
        query.isEmpty || value.localizedCaseInsensitiveContains(query)
    }

    private var inventory: Bool { selected == .materials || selected == .products }

    @ViewBuilder private var register: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(selected == .purchases ? "Материал или поставщик" : "Поиск по названию", text: $query)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button("Очистить", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
            }
        }.padding(.horizontal, 14).frame(minHeight: 46).background(.regularMaterial, in: Capsule())
        Picker("Статус", selection: $filter) {
            Text("Все").tag(Filter.all)
            if inventory {
                Text(selected == .materials && data.minimum != nil ? "Мало или нет" : "Нет в наличии").tag(Filter.open)
                Text("В наличии").tag(Filter.finished)
            } else {
                Text(selected == .purchases ? "В пути" : "В работе").tag(Filter.open)
                Text(selected == .purchases ? "Принято" : "Готово").tag(Filter.finished)
            }
        }.pickerStyle(.segmented)
        switch selected {
        case .products, .materials:
            if let rows = selected == .products ? data.products : Optional(data.stock) {
                let threshold = selected == .materials ? data.minimum : nil
                let items = rows.filter { matches($0.name) && (filter == .all ||
                    (filter == .open ? $0.needsStock(threshold) : $0.quantity > 0)) }
                resultCount(items.count)
                ForEach(items) { row in materialCard(row, threshold) }
            } else {
                Text("Не удалось загрузить продукцию. Потяните вниз для обновления.").panel()
            }
        case .purchases:
            let orders = data.purchases.filter { row in
                (filter == .all || row.received == (filter == .finished)) &&
                    (matches(row.materialName) || matches(data.supplier(row)))
            }.sorted { $0.eventDate > $1.eventDate }
            resultCount(orders.count)
            ForEach(orders) { row in purchaseCard(row) }
        case .production:
            let items = data.production.filter { matches($0.name) && (filter == .all ||
                $0.status == (filter == .open ? "pending" : "completed")) }
                .sorted { ($0.completedDate ?? $0.date) > ($1.completedDate ?? $1.date) }
            resultCount(items.count)
            ForEach(items) { row in productionCard(row) }
        case .overview: EmptyView()
        }
    }

    @ViewBuilder private func resultCount(_ count: Int) -> some View {
        if count == 0 {
            ContentUnavailableView(query.isEmpty ? "Нет записей" : "Ничего не найдено", systemImage: selected.icon)
        } else {
            Text("Найдено \(count)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
    }

    private func productionCard(_ row: Production) -> some View {
        ProductionCard(task: row, canRelease: data.access.allows("materials") && !store.busy) { job = row }
    }

    private func materialCard(_ row: Material, _ threshold: Decimal?) -> some View {
        let low = row.needsStock(threshold)
        let status = row.quantity <= 0 ? "Нет в наличии" : low ? "Ниже минимума" : "В наличии"
        return DisclosureGroup {
            VStack(spacing: 10) {
                Divider()
                if let threshold { LabeledContent("Минимум", value: "\(threshold.display) \(row.unit)") }
                LabeledContent("Остаток", value: "\(row.quantity.display) \(row.unit)")
                if let price = row.price {
                    LabeledContent(selected == .products ? "Цена" : "Базовая цена", value: money(price) + " / " + row.unit)
                }
                if selected == .materials && tabs.contains(.purchases) {
                    let orders = data.purchases.filter { $0.materialName == row.name }
                    LabeledContent("Поставок в пути", value: String(orders.filter { !$0.received }.count))
                    if let last = orders.filter(\.received).compactMap(\.receivedDate).max() {
                        LabeledContent("Последняя приёмка", value: WarehouseDate.label(last))
                    }
                }
            }.font(.subheadline.monospacedDigit())
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(row.name).font(.headline).foregroundStyle(.primary)
                ViewThatFits(in: .horizontal) {
                    HStack { stockValue(row).fixedSize(); Spacer(); stockStatus(status, low).fixedSize() }
                    VStack(alignment: .leading) { stockValue(row); stockStatus(status, low) }
                }
            }
        }.panel()
    }

    private func stockValue(_ item: Material) -> some View {
        Text("\(item.quantity.display) \(item.unit)").font(.title3.bold().monospacedDigit())
    }
    private func stockStatus(_ title: String, _ low: Bool) -> some View {
        Text(title).font(.caption.bold()).foregroundStyle(low ? Color.orange : Color.green)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background((low ? Color.orange : Color.green).opacity(0.12), in: Capsule())
    }

    private func purchaseCard(_ row: Purchase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(row.materialName).font(.headline)
            Text(data.supplier(row)).font(.subheadline).foregroundStyle(.secondary)
            VStack(spacing: 7) {
                LabeledContent("Количество", value: "\(row.quantity.display) \(row.unit ?? "")")
                if let price = row.price {
                    LabeledContent("Цена", value: money(price))
                    Divider()
                    LabeledContent("Сумма", value: money(row.total)).fontWeight(.semibold)
                }
            }.font(.subheadline.monospacedDigit()).padding(12)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
            Text(row.received ? "Принято · \(row.receivedDate.map(WarehouseDate.label) ?? "дата не указана")" :
                    "В пути · \(WarehouseDate.label(row.date))")
                .font(.subheadline.weight(.medium)).foregroundStyle(row.received ? Color.green : Color.copper)
            if row.canReceive {
                Button { order = row } label: {
                    Label("Принять", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 32)
                }.disabled(store.busy).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            }
        }.panel()
    }
}
