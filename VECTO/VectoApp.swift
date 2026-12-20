import SwiftUI
import WebKit
import LocalAuthentication

@main
@MainActor
struct VectoApp: App {
    @StateObject private var store = Workspace()
    @State private var fullERP = false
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
            .environment(\.openFullERP, { fullERP = true })
            .fullScreenCover(isPresented: $fullERP, onDismiss: {
                Task { await store.refresh() }
            }) { FullERPView() }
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
    static let stockOK = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.44, green: 0.86, blue: 0.69, alpha: 1)
            : UIColor(red: 0.04, green: 0.38, blue: 0.25, alpha: 1)
    })
    static let actionInk = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? .black : .white
    })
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

private struct DockSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.2)))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: Capsule())
            } else {
                frosted(content)
            }
            #else
            frosted(content)
            #endif
        }
    }

    private func frosted(_ content: Content) -> some View {
        content.background(.ultraThickMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.15)))
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }
}

extension View {
    @ViewBuilder func vectoAction() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent).foregroundStyle(Color.actionInk)
        } else {
            self.buttonStyle(.borderedProminent)
        }
        #else
        self.buttonStyle(.borderedProminent)
        #endif
    }

    func panel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(.primary.opacity(0.09)))
    }
}

private struct ERPAction: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

private extension EnvironmentValues {
    var openFullERP: () -> Void {
        get { self[ERPAction.self] }
        set { self[ERPAction.self] = newValue }
    }
}

private struct FullERPLink: View {
    @Environment(\.openFullERP) private var open
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.2x2.fill").foregroundStyle(Color.copper)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Полная версия VECTO").font(.headline)
                    Text("Касса, чат и управление · отдельный вход").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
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
                        }.vectoAction()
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
                        .vectoAction()
                        .disabled(store.challenge == nil ? name.isEmpty || password.isEmpty : code.isEmpty)
                        if store.challenge != nil { Button("Назад ко входу") { store.lock() } }
                    }
                    if store.challenge == nil { FullERPLink().panel() }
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
    case recipes = "Рецепты", sales = "Продажи", partners = "Контрагенты"
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .materials: return "building.2"
        case .purchases: return "truck.box"
        case .production: return "flask"
        case .products: return "shippingbox"
        case .sales: return "chart.line.uptrend.xyaxis"
        case .recipes: return "book"
        case .partners: return "person.2"
        }
    }
}

private enum Filter: String, CaseIterable {
    case all = "Все", open = "В работе", finished = "Готово"
}

struct MainTabs: View {
    let data: Workspace.Snapshot
    @State private var selected = SectionTab.overview
    @State private var queuedCreation: NewRecord?
    @State private var creation: NewRecord?
    @State private var exit = false
    @State private var actions = false
    @State private var menu = false
    @Environment(\.openFullERP) private var openFullERP
    @State private var showERP = false
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var job: Production?
    @State private var order: Purchase?
    @State private var shipment: ShipmentPlan?
    @EnvironmentObject private var store: Workspace
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var pill

    private var tabs: [SectionTab] {
        var result: [SectionTab] = [.overview]
        if data.access.allows("materials") { result.append(.materials) }
        if data.access.allows("purchases") { result.append(.purchases) }
        if data.access.allows("production") { result.append(.production) }
        if data.access.allows("products") { result.append(.products) }
        if data.access.allows("recipes") { result.append(.recipes) }
        if data.access.allows("sales") { result.append(.sales) }
        if data.access.allows("counterparties") { result.append(.partners) }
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
                VStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if selected == .overview { overview }
                            else { register }
                        }.padding(.horizontal, 16).padding(.vertical, 12)
                    }
                    .id(selected)
                    .scrollDismissesKeyboard(.interactively)
                    .refreshable { await store.refresh() }
                    dock
                }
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
            .sheet(isPresented: $menu, onDismiss: {
                if showERP { showERP = false; openFullERP() }
            }) { sections }
            .sheet(isPresented: $actions, onDismiss: {
                if let next = queuedCreation { queuedCreation = nil; creation = next }
            }) { shortcuts }
            .sheet(item: $creation) { kind in CreateDocument(kind: kind, data: data) }
            .sheet(item: $job) { row in ReleaseSheet(task: row, stock: data.stock) }
            .confirmationDialog("Отгрузить продукцию?", isPresented: Binding(
                get: { shipment != nil }, set: { if !$0 { shipment = nil } }
            ), titleVisibility: .visible, presenting: shipment) { plan in
                Button("Отгрузить \(plan.sale.quantity.display) \(plan.sale.unit ?? "")") {
                    Task { await store.ship(plan) }
                }
                Button("Отмена", role: .cancel) {}
            } message: { plan in
                let row = plan.sale
                Text("\(row.productName) · \(customer(row))\nСумма \(money(row.price.map { $0 * row.quantity }))\nОстаток \(plan.available.display) → \(plan.remaining.display) \(row.unit ?? "")")
            }
            .confirmationDialog("Принять на склад?", isPresented: Binding(
                get: { order != nil }, set: { if !$0 { order = nil } }
            ), titleVisibility: .visible, presenting: order) { row in
                Button("Принять \(row.quantity.display) \(row.unit ?? "")") {
                    let plan = ReceivingPlan(purchase: row)
                    Task { await store.receive(plan) }
                }
                Button("Отмена", role: .cancel) {}
            } message: { row in
                Text("\(row.materialName) · \(data.supplier(row))\nЗаказ от \(WarehouseDate.label(row.date))\nСумма \(money(row.amount))")
            }
        }
        .onChange(of: tabs) { _, available in
            if !available.contains(selected) { open(.overview) }
            if !available.contains(.purchases) { order = nil }
            if !available.contains(.sales) || !available.contains(.products) { shipment = nil }
            if !available.contains(.production) || !available.contains(.materials) { job = nil }
        }
    }

    private var dock: some View {
        HStack(spacing: 2) {
            ForEach(tabs.filter { [.overview,.purchases,.materials,.production].contains($0) }, id: \.self) { tab in
                dockItem(tab)
            }
            if tabs.contains(.purchases) || canCreate(.sale) || canCreate(.production) || (tabs.contains(.production) && tabs.contains(.materials)) {
                Button { actions = true } label: {
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.black).frame(width: 44, height: 44)
                        .background(Color(red: 0.91, green: 0.61, blue: 0.4), in: Circle())
                }.accessibilityLabel("Быстрые действия")
            }
            Button { menu = true } label: {
                Image(systemName: "square.grid.3x3.fill").frame(width: 44, height: 44)
                    .background(Color.primary.opacity([SectionTab.products,.recipes,.sales,.partners].contains(selected) ? 0.15 : 0), in: Circle())
            }.accessibilityLabel("Все разделы")
        }
        .buttonStyle(.plain).padding(5).frame(maxWidth: 520)
        .modifier(DockSurface())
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
                .padding(.trailing, active && count > 0 ? 12 : 0)
                .frame(minWidth: 44, maxWidth: active || [.recipes, .products, .partners, .sales].contains(selected) ? .infinity : 44, minHeight: 44)
                .contentShape(Capsule())
                .background {
                    if active { Capsule().fill(Color(uiColor: .label)).matchedGeometryEffect(id: "page", in: pill) }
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
                if data.access.allows("reports") {
                    Section("Аналитика") {
                        NavigationLink {
                            MovementView(data: data)
                        } label: {
                            Label("Движение за период", systemImage: "chart.bar")
                        }
                    }
                }
                Section {
                    FullERPLink().environment(\.openFullERP, { showERP = true; menu = false })
                        .disabled(store.busy)
                }
                Section("Приложение") {
                    LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                    if let url = URL(string: "https://github.com/akenz322zxc-afk/vecto-iphone/releases") {
                        Link("Выпуски iPhone в GitHub", destination: url)
                    }
                }
                Section {
                    Button("Выйти из аккаунта", role: .destructive) { exit = true }
                        .disabled(store.busy)
                        .confirmationDialog("Выйти из VECTO и удалить черновики этого сеанса?", isPresented: $exit, titleVisibility: .visible) {
                            Button("Выйти", role: .destructive) { Task { await store.logout() } }
                        }
                }
            }.scrollContentBackground(.hidden).background(Backdrop()).navigationTitle("Все разделы")
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private var shortcuts: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                ForEach([NewRecord.purchase, .production, .sale].filter(canCreate)) { kind in
                    Button { queuedCreation = kind; actions = false } label: {
                        HStack(spacing: 12) {
                            Image(systemName: kind == .purchase ? "truck.box" : kind == .sale ? "cart" : "flask")
                                .frame(width: 36, height: 36).background(Color.copper.opacity(0.12), in: Circle())
                            Text(kind == .production ? "Задание на выпуск" : kind.rawValue)
                                .font(.headline).foregroundStyle(Color.primary)
                            Spacer()
                            Image(systemName: "plus")
                        }.panel()
                    }.disabled(store.busy)
                }
                if tabs.contains(.purchases) { tile(.purchases, "Принять поставку", data.waiting.count, .open) }
                if tabs.contains(.production) && tabs.contains(.materials) {
                    tile(.production, "Выпустить продукцию", data.pending.count, .open)
                }
                }.padding()
            }.navigationTitle("Быстрые действия")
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


    private func canCreate(_ kind: NewRecord) -> Bool {
        guard data.access.allows(kind.permission) else { return false }
        switch kind {
        case .production: return !data.stock.isEmpty && data.recipes?.isEmpty == false
        case .sale: return data.products?.isEmpty == false && data.partners != nil && !data.currency.isEmpty
        case .purchase: return !data.stock.isEmpty && data.partners != nil && !data.currency.isEmpty
        }
    }

    @ViewBuilder private var otherPages: some View {
        if selected == .recipes {
            if let rows = data.recipes {
                let items = rows.filter { matches($0.name) || $0.ingredients.contains { matches($0.material) } }
                resultCount(items.count)
                ForEach(items) { recipe in
                    DisclosureGroup {
                        ForEach(recipe.ingredients.indices, id: \.self) { i in
                            let part = recipe.ingredients[i]
                            LabeledContent(part.material, value: "\(part.quantity.display) \(part.unit)")
                                .font(.subheadline.monospacedDigit()).padding(.vertical, 4)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(recipe.name).font(.headline)
                            Text("Выход \(recipe.outputQuantity.display) \(recipe.outputUnit)").foregroundStyle(.secondary)
                        }
                    }.panel()
                }
            } else { failedPage }
        } else if selected == .partners {
            if let rows = data.partners {
                let items = rows.filter { matches($0.name) }
                resultCount(items.count)
                ForEach(items, id: \.id) { partner in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(partner.name, systemImage: "person.2").font(.headline)
                        if tabs.contains(.purchases) {
                            LabeledContent("В пути", value: String(data.waiting.filter { $0.counterpartyId?.value == String(partner.id) }.count))
                        }
                        if let sales = data.sales {
                            LabeledContent("К отгрузке", value: String(sales.filter { !$0.shipped && $0.counterpartyId?.value == String(partner.id) }.count))
                        }
                    }.panel()
                }
            } else { failedPage }
        } else if selected == .sales {
            if let rows = data.sales {
                let items = rows.filter { row in
                    (filter == .all || row.shipped == (filter == .finished)) &&
                    (matches(row.productName) || matches(customer(row)))
                }.sorted { $0.date > $1.date }
                resultCount(items.count)
                ForEach(items) { row in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(row.productName).font(.headline)
                        Text(customer(row)).foregroundStyle(.secondary)
                        LabeledContent("\(row.quantity.display) \(row.unit ?? "")", value: money(row.price.map { $0 * row.quantity }))
                            .font(.headline.monospacedDigit())
                        Text(row.shipped ? "Отгружено · \(row.shippedDate.map(WarehouseDate.label) ?? "дата не указана")" :
                                "К отгрузке · \(WarehouseDate.label(row.date))")
                            .font(.subheadline).foregroundStyle(row.shipped ? Color.stockOK : Color.copper)
                        if !row.shipped, let products = data.products {
                            if let plan = try? ShipmentPlan(sale: row, products: products) {
                                Button { shipment = plan } label: {
                                    Label("Отгрузить", systemImage: "truck.box").frame(maxWidth: .infinity)
                                }.vectoAction().controlSize(.large).disabled(store.busy)
                            } else {
                                Text("Проверьте остаток продукции, единицу и цену.").font(.footnote)
                            }
                        }
                    }.panel()
                }
            } else { failedPage }
        }
    }

    private var failedPage: some View {
        Text("Не удалось загрузить раздел. Потяните вниз для обновления.").panel()
    }

    private func customer(_ row: Sale) -> String {
        guard let id = row.counterpartyId?.value, !id.isEmpty, id != "0" else { return "Без покупателя" }
        return data.partners?.first { String($0.id) == id }?.name ?? "Покупатель №\(id)"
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
        if selected != .partners && selected != .recipes {
        Picker("Статус", selection: $filter) {
            Text("Все").tag(Filter.all)
            if inventory {
                Text(selected == .materials && data.minimum != nil ? "Мало или нет" : "Нет в наличии").tag(Filter.open)
                Text("В наличии").tag(Filter.finished)
            } else if selected == .sales {
                Text("К отгрузке").tag(Filter.open)
                Text("Отгружено").tag(Filter.finished)
            } else {
                Text(selected == .purchases ? "В пути" : "В работе").tag(Filter.open)
                Text(selected == .purchases ? "Принято" : "Готово").tag(Filter.finished)
            }
        }.pickerStyle(.segmented)
        }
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
        case .recipes, .sales, .partners: otherPages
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
        Text(title).font(.caption.bold()).foregroundStyle(low ? Color.copper : Color.stockOK)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background((low ? Color.copper : Color.stockOK).opacity(0.12), in: Capsule())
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
                    LabeledContent("Сумма", value: money(row.amount)).fontWeight(.semibold)
                }
            }.font(.subheadline.monospacedDigit()).padding(12)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
            Text(row.received ? "Принято · \(row.receivedDate.map(WarehouseDate.label) ?? "дата не указана")" :
                    "В пути · \(WarehouseDate.label(row.date))")
                .font(.subheadline.weight(.medium)).foregroundStyle(row.received ? Color.stockOK : Color.copper)
            if row.canReceive {
                Button { order = row } label: {
                    Label("Принять", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 32)
                }.disabled(store.busy).vectoAction().buttonBorderShape(.capsule)
            }
        }.panel()
    }
}

private struct CreateDocument: View {
    let kind: NewRecord
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var party: Int64?
    @State private var quantity = ""
    @State private var price = ""
    @State private var confirmation: DocumentBatch?
    @State private var records: [RecordDraft] = []
    @State private var replacements: [Int: String] = [:]
    @State private var discard = false
    @State private var uncertain = false
    @State private var restored = false
    @State private var storageError = false

    private var inventory: [Material] { kind == .sale ? (data.products ?? []) : data.stock }
    private var item: Material? { inventory.first { $0.name == name } }
    private var recipe: Recipe? { data.recipes?.first { $0.name == name } }
    private var names: [String] {
        let list = kind == .production ? (data.recipes ?? []).map(\.name) : inventory.map(\.name)
        return Array(Set(list)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    private var unit: String {
        kind == .production ? (recipe?.outputUnit ?? "") : (item?.unit ?? "")
    }
    private var draft: RecordDraft? {
        try? RecordDraft(kind: kind, item: item, recipe: recipe, quantity: quantity, price: price, party: party, stock: data.stock, replacements: replacements)
    }
    private var partyName: String {
        guard let party, let partner = data.partners?.first(where: { $0.id == party }) else { return "Без контрагента" }
        let duplicate = data.partners?.contains { $0.id != party && $0.name == partner.name } == true
        return duplicate ? "\(partner.name) · №\(party)" : partner.name
    }

    var body: some View {
        NavigationStack {
            Form {
                if storageError {
                    Text("Не удалось открыть или сохранить черновик на iPhone. Проверьте доступное место.").foregroundStyle(.red)
                }
                if uncertain {
                    Section("Нет подтверждения") {
                        Text("Сравните эти строки с документами на сервере. Повторная отправка заблокирована.")
                        Button("Сверено · удалить локальную копию", role: .destructive) { discard = true }
                    }
                }
                if !records.isEmpty {
                    Section("В списке · \(records.count) из 100") {
                        ForEach(records, id: \.operation) { entry in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.payload.name ?? entry.payload.materialName ?? entry.payload.productName ?? "").font(.headline)
                                Text(detail(entry)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .deleteDisabled(uncertain)
                        }.onDelete { offsets in
                            var kept = records
                            kept.remove(atOffsets: offsets)
                            if persist(kept) { records = kept }
                        }
                        Button("Подтвердить список") { confirmation = try? DocumentBatch(records) }
                            .disabled(!name.isEmpty || store.busy || uncertain || storageError)
                        if !uncertain && name.isEmpty {
                            Button("Оставить в черновиках") { if persist(records) { dismiss() } }
                        }
                        if !name.isEmpty {
                            Button("Сбросить текущую строку") { name = "" }
                        }
                    }
                }
                if records.count < 100 && !uncertain && !storageError {
                Section {
                    let title = kind == .production ? "Рецепт" : kind == .sale ? "Продукция" : "Материал"
                    NavigationLink {
                        DocumentChoices(title: title, values: names, selection: $name)
                    } label: {
                        LabeledContent(title, value: name.isEmpty ? "Выбрать" : name)
                    }
                    .onChange(of: name) { _, _ in price = ""; quantity = ""; replacements = [:] }
                    if kind != .production {
                        let partyTitle = kind == .sale ? "Покупатель" : "Поставщик"
                        NavigationLink {
                            DocumentChoices(title: partyTitle, partners: data.partners ?? [], selection: $party)
                        } label: {
                            LabeledContent(partyTitle, value: partyName)
                        }
                        .onChange(of: party) { _, _ in price = "" }
                    }
                }
                if !name.isEmpty {
                    Section {
                        TextField("Количество, \(unit)", text: $quantity).keyboardType(.decimalPad)
                        if kind != .production {
                            TextField("Цена за \(unit), \(data.currency)", text: $price).keyboardType(.decimalPad)
                        }
                    }
                    if let recipe, kind == .production {
                        substitutionSection(recipe)
                    }
                    if let draft {
                        let amount = draft.payload.quantity
                        Section("Проверка") {
                            LabeledContent(name, value: "\(amount.display) \(unit)")
                            if let value = draft.payload.price {
                                LabeledContent("Сумма", value: "\((amount * value).display) \(data.currency)")
                                if value == 0 { Text("Документ с нулевой ценой").foregroundStyle(Color.copper) }
                            }
                            if let ingredients = draft.payload.ingredients {
                                ForEach(ingredients.indices, id: \.self) { i in
                                    let part = ingredients[i]
                                    let stockUnit = data.stock.first { $0.name == part.material }?.unit ?? ""
                                    LabeledContent(part.material, value: "\(part.quantity.display) \(stockUnit)")
                                }
                                Text("Сырьё спишется при выпуске.").font(.footnote)
                            }
                            if data.waiting.contains(where: { draft.sameOrder($0) }) {
                                Text("Такая закупка уже в пути. Проверьте совпадение перед подтверждением.")
                                    .foregroundStyle(Color.copper)
                            }
                        }.monospacedDigit()
                        Button("Добавить в список") {
                            guard persist(records + [draft]) else { return }
                            records.append(draft)
                            name = ""
                            quantity = ""
                            price = ""
                        }
                        Button("Сохранить на iPhone") {
                            if persist(records + [draft]) { dismiss() }
                        }
                        Button { confirmation = try? DocumentBatch(records + [draft]) } label: {
                            Text(records.isEmpty ? "Проверить и создать" : "Подтвердить вместе со списком").frame(maxWidth: .infinity)
                        }.vectoAction().controlSize(.large).disabled(store.busy)
                    } else if !quantity.isEmpty && (kind == .production || !price.isEmpty) {
                        Text(kind == .production ? "Проверьте количество, состав и единицы сырья на складе." : "Проверьте количество, цену и данные позиции.").foregroundStyle(Color.copper)
                    }
                }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden).background(Backdrop())
            .navigationTitle(kind.rawValue).navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !restored else { return }
                restored = true
                do {
                    if let saved = try store.savedList(kind) {
                        records = saved.records
                        uncertain = saved.uncertain
                    }
                } catch { storageError = true }
            }
            .interactiveDismissDisabled(!name.isEmpty)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Отмена") {
                    if name.isEmpty { dismiss() } else { discard = true }
                }.confirmationDialog(uncertain ? "Удалить только локальную копию?" : "Закрыть без сохранения текущей строки?", isPresented: $discard, titleVisibility: .visible) {
                    Button(uncertain ? "Удалить копию" : "Закрыть", role: .destructive) {
                        if !uncertain || persist([]) { dismiss() }
                    }
                }
            } }
            .confirmationDialog("Подтвердить создание?", isPresented: Binding(
                get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
            ), titleVisibility: .visible, presenting: confirmation) { batch in
                if let addition = additionFor(batch) {
                    Button("Добавить к заказу") {
                        dismiss()
                        Task { await store.submit(batch, addition: addition) }
                    }
                }
                Button(additionFor(batch) == nil ? "Создать · \(batch.records.count)" : "Отдельный заказ") {
                    dismiss()
                    Task { await store.submit(batch) }
                }
                Button("Отмена", role: .cancel) {}
            } message: { batch in
                Text(summary(batch))
            }
        }
    }

    private func persist(_ entries: [RecordDraft]) -> Bool {
        do {
            let list = entries.isEmpty ? nil : try SavedList(records: entries)
            try store.saveList(list, kind: kind)
            return true
        } catch {
            storageError = true
            return false
        }
    }

    private func substitutionSection(_ recipe: Recipe) -> some View {
        Section {
            ForEach(recipe.ingredients.indices, id: \.self) { index in
                let original = recipe.ingredients[index].material
                let alternatives = recipe.alternatives(for: index, stock: data.stock)
                let selection = Binding<String>(
                    get: { replacements[index] ?? original },
                    set: { replacements[index] = $0 == original ? nil : $0 }
                )
                NavigationLink {
                    DocumentChoices(title: "Вместо «\(original)»", values: [original] + alternatives, selection: selection)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(original)
                        if let substitute = replacements[index] {
                            Label(substitute, systemImage: "arrow.turn.down.right").foregroundStyle(Color.copper)
                        } else {
                            Text(alternatives.isEmpty ? "Нет совместимого сырья" : "По рецепту")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }.disabled(alternatives.isEmpty && replacements[index] == nil)
            }
            if !replacements.isEmpty { Button("Вернуть состав рецепта") { replacements = [:] } }
        } header: { Text("Замена в этой партии") } footer: { Text("Замена 1 к 1 с пересчётом единиц. Исходный рецепт сохранится.") }
    }

    private func detail(_ entry: RecordDraft) -> String {
        let item = entry.payload
        var line = "\(item.quantity.display) \(item.unit)"
        if let cost = item.price {
            let partner = data.partners?.first { $0.id == item.counterpartyId }
            let label = partner.map { "\($0.name) №\($0.id)" } ?? "Без контрагента"
            line += " · \(label) · \((item.quantity * cost).display) \(data.currency)"
        }
        if let recipe = entry.recipe {
            for index in entry.replacements.keys.sorted() {
                line += "\n\(recipe.ingredients[index].material) → \(entry.replacements[index] ?? "")"
            }
        }
        return line
    }

    private func additionFor(_ batch: DocumentBatch) -> PurchaseAddition? {
        guard batch.records.count == 1, let first = batch.records.first else { return nil }
        return PurchaseAddition(first, orders: data.waiting)
    }

    private func summary(_ batch: DocumentBatch) -> String {
        let orders = batch.records
        var line = "Позиций: \(orders.count)"
        if orders.count == 1, let entry = orders.first {
            line = (entry.payload.name ?? entry.payload.materialName ?? entry.payload.productName ?? "") + "\n" + detail(entry)
        } else if kind != .production {
            let total = orders.reduce(Decimal.zero) { $0 + $1.payload.quantity * ($1.payload.price ?? 0) }
            line += "\nВсего \(total.display) \(data.currency)"
        }
        if let addition = additionFor(batch) {
            line += "\nЗаказ №\(addition.original.id)\nБыло \(addition.original.quantity.display) → станет \(addition.after.display) \(addition.original.unit ?? "")"
        } else if orders.contains(where: { entry in data.waiting.contains { entry.sameOrder($0) } }) {
            line += "\nЕсть совпадения с закупками в пути. Будут созданы отдельные заказы."
        }
        return line
    }
}

private struct DocumentChoices<Key: Hashable>: View {
    private struct Choice: Identifiable {
        let id: Key
        let title: String
    }
    let title: String
    private let choices: [Choice]
    @Binding private var selection: Key
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    init(title: String, values: [String], selection: Binding<Key>) where Key == String {
        self.title = title
        self._selection = selection
        choices = values.map { Choice(id: $0, title: $0) }
    }

    init(title: String, partners: [Partner], selection: Binding<Key>) where Key == Int64? {
        self.title = title
        self._selection = selection
        let names = Dictionary(grouping: partners, by: \.name)
        choices = [Choice(id: nil, title: "Без контрагента")] + partners.map { partner in
            let suffix = (names[partner.name]?.count ?? 0) > 1 ? " · №\(partner.id)" : ""
            return Choice(id: partner.id, title: partner.name + suffix)
        }
    }

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = choices.filter { term.isEmpty || $0.title.localizedStandardContains(term) }
        List(visible) { choice in
            Button {
                selection = choice.id
                dismiss()
            } label: {
                HStack {
                    Text(choice.title).foregroundStyle(.primary)
                    Spacer()
                    if choice.id == selection {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.copper)
                    }
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityAddTraits(choice.id == selection ? .isSelected : [])
        }
        .overlay { if visible.isEmpty { ContentUnavailableView.search(text: term) } }
        .scrollContentBackground(.hidden).background(Backdrop())
        .navigationTitle(title)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск по названию")
        .autocorrectionDisabled()
    }
}

private struct MovementView: View {
    let data: Workspace.Snapshot
    @State private var days = 7

    var body: some View {
        let report = MovementReport(days: days, now: data.refreshed, purchases: data.purchases,
                                    sales: data.sales ?? [], jobs: data.production)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Период", selection: $days) {
                    Text("Сегодня").tag(1)
                    Text("7 дней").tag(7)
                    Text("30 дней").tag(30)
                }.pickerStyle(.segmented)
                Text("\(WarehouseDate.label(report.first)) — \(WarehouseDate.label(report.last)) · Ташкент")
                    .font(.footnote).foregroundStyle(.secondary)
                if data.access.allows("purchases") { metric("Принято", report.received) }
                if data.access.allows("sales") {
                    if data.sales != nil { metric("Отгружено", report.shipped) }
                    else { Text("Продажи не загрузились").panel() }
                }
                if data.access.allows("production") {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Выпущено", systemImage: "flask").font(.headline)
                        if report.production.isEmpty { Text("Нет завершённых заданий").foregroundStyle(.secondary) }
                        ForEach(report.production.keys.sorted(), id: \.self) { unit in
                            Text("\((report.production[unit] ?? 0).display) \(unit)").font(.title2.bold())
                        }
                    }.panel()
                }
                Text("По загруженным документам на дату приёмки, отгрузки или выпуска. Без даты исключено: \(report.missingDates).")
                    .font(.footnote).foregroundStyle(.secondary)
            }.monospacedDigit().padding()
        }.background(Backdrop()).navigationTitle("Движение").navigationBarTitleDisplayMode(.inline)
    }

    private func metric(_ label: String, _ item: MovementReport.Metric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(label, value: "\(item.count) док.").font(.headline)
            if item.missing == 0 && !data.currency.isEmpty {
                Text("\(item.value.display) \(data.currency)").font(.title2.bold())
            } else {
                Text("Недостаточно данных для суммы").foregroundStyle(.secondary)
            }
        }.panel()
    }
}

// A separate in-memory website session. No native bearer, injected JavaScript or password bridge.
private struct FullERPView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var session = ERPBrowser()
    @State private var locked = false
    @State private var closing = false
    @State private var authenticating = false

    var body: some View {
        NavigationStack {
            ZStack {
                ERPContent(session: session)
                    .opacity(locked || phase != .active ? 0 : 1)
                    .allowsHitTesting(!locked && phase == .active)
                    .accessibilityHidden(locked || phase != .active)
                if locked || phase != .active {
                    Backdrop()
                    if phase == .active {
                        Button("Продолжить работу", systemImage: "lock.open") {
                            Task { await unlock() }
                        }.vectoAction().disabled(authenticating)
                    }
                } else if session.failed {
                    Backdrop()
                    ContentUnavailableView {
                        Label("Нет связи с VECTO", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("После входа проверьте последние операции перед повторной отправкой.")
                    } actions: {
                        Button("Открыть заново") { session.start() }.vectoAction()
                    }
                } else if session.loading { ProgressView().padding().background(.regularMaterial, in: Circle()) }
            }
            .navigationTitle("VECTO · ERP").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { closing = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Назад", systemImage: "chevron.backward") { session.web.goBack() }
                        .disabled(locked || !session.canGoBack)
                }
            }
            .confirmationDialog("Закрыть полную версию?", isPresented: $closing, titleVisibility: .visible) {
                Button("Закрыть", role: .destructive) { session.web.stopLoading(); dismiss() }
            } message: {
                Text("Вход в полную версию и несохранённые изменения на этом устройстве не сохранятся.")
            }
            .onChange(of: phase) { _, next in
                if next == .background { locked = true }
            }
        }.interactiveDismissDisabled()
    }

    private func unlock() async {
        guard !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        let success = try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Открыть полную версию VECTO")
        if success == true && phase != .background { locked = false }
    }
}

@MainActor
private final class ERPBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    @Published var failed = false
    @Published var loading = true
    @Published var canGoBack = false

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        start()
    }

    func start() {
        guard let url = URL(string: "https://\(ERPAddress.host)/#/dashboard") else { return }
        failed = false
        loading = true
        web.load(URLRequest(url: url, timeoutInterval: 30))
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, ERPAddress.allows(url) else {
            decisionHandler(.cancel)
            return
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            if action.request.httpMethod == "GET" { webView.load(action.request) }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        failed = false
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failed = true; loading = false }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFail: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed = true; loading = false }
}

private struct ERPContent: UIViewRepresentable {
    let session: ERPBrowser
    func makeUIView(context: Context) -> WKWebView { session.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
