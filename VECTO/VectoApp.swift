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
                        .task { await store.follow() }
                        .task { await store.monitorConnectivity() }
                        .task {
                            while !Task.isCancelled {
                                try? await Task.sleep(for: .seconds(45))
                                if !Task.isCancelled { await store.reconcile() }
                            }
                        }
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
        let night = scheme == .dark
        ZStack {
            (night ? Color(red: 0.075, green: 0.070, blue: 0.067) : Color(red: 0.965, green: 0.95, blue: 0.93))
            RadialGradient(colors: [.copper.opacity(night ? 0.22 : 0.17), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color(red: 0.90, green: 0.53, blue: 0.27).opacity(night ? 0.32 : 0.36), .clear],
                           center: UnitPoint(x: 0.84, y: 1.06), startRadius: 0, endRadius: 260)
            RadialGradient(colors: [Color(red: 0.35, green: 0.52, blue: 0.54).opacity(night ? 0.18 : 0.24), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 250)
        }.ignoresSafeArea()
    }
}

// Keep data rows legible and reserve live refraction for controls.
private struct DataSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        let color = scheme == .dark ? Color(red: 0.16, green: 0.15, blue: 0.14) : Color.white
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(opaque ? 1 : 0.86), in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.075)).allowsHitTesting(false))
    }
}

private struct ControlGlass<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(tint ?? Color(uiColor: .secondarySystemBackground), in: shape)
        } else if #available(iOS 26.0, *) {
            let glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            if interactive && !reduced {
                content.glassEffect(glass.interactive(), in: shape)
            } else {
                content.glassEffect(glass, in: shape)
            }
        } else if let tint {
            content.background(tint, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        }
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
        modifier(DataSurface())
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

enum SectionTab: String, Hashable {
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

private struct WarehouseDock: View {
    let tabs: [SectionTab]
    let selected: SectionTab
    let purchases: Int
    let jobs: Int
    let offersActions: Bool
    let choose: (SectionTab) -> Void
    let create: () -> Void
    let more: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @GestureState private var touch: CGFloat?

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 4) { controls }
            } else {
                controls
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 540)
        .padding(.horizontal, 10).padding(.vertical, 5)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            GeometryReader { frame in
                let width = frame.size.width / CGFloat(tabs.count)
                let index = tabs.firstIndex(of: selected)
                let x = min(max(width / 2, touch ?? (CGFloat(index ?? 0) + 0.5) * width), frame.size.width - width / 2)
                ZStack(alignment: .leading) {
                    if index != nil || touch != nil {
                        Capsule().fill(Color.copper.opacity(touch == nil ? 0.14 : 0.23))
                            .frame(width: width, height: 46)
                            .allowsHitTesting(false)
                            .offset(x: x - width / 2)
                            .animation(reduced || touch != nil ? nil : .snappy(duration: 0.22), value: x)
                    }
                    HStack(spacing: 0) {
                        ForEach(tabs, id: \.self) { tab in
                            item(tab, width: width)
                        }
                    }
                }
                .coordinateSpace(name: "tabs")
                .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named("tabs"))
                    .updating($touch) { event, value, _ in
                        if !reduced && abs(event.translation.width) > abs(event.translation.height) { value = event.location.x }
                    }
                    .onEnded { event in
                        guard width > 0, abs(event.translation.width) > abs(event.translation.height),
                              abs(event.translation.height) < 48 else { return }
                        let target = min(tabs.count - 1, max(0, Int(event.location.x / width)))
                        if tabs[target] != selected { choose(tabs[target]) }
                    })
            }.frame(height: 46).padding(4)
                .modifier(ControlGlass(shape: Capsule(), interactive: true))
            if offersActions {
                Button(action: create) {
                    Image(systemName: "plus").font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(Color(red: 0.16, green: 0.09, blue: 0.04))
                        .frame(width: 48, height: 48).contentShape(Circle())
                }
                .modifier(ControlGlass(shape: Circle(), tint: Color(red: 1, green: 0.64, blue: 0.32), interactive: true))
                .accessibilityLabel("Быстрые действия")
            }
            Button(action: more) {
                Image(systemName: "square.grid.3x3.fill").font(.system(size: 18))
                    .foregroundStyle(tabs.contains(selected) ? Color.primary : Color.copper)
                    .frame(width: 48, height: 48).contentShape(Circle())
            }.modifier(ControlGlass(shape: Circle(), interactive: true))
                .accessibilityLabel("Все разделы")
        }
    }

    private func item(_ tab: SectionTab, width: CGFloat) -> some View {
        let count = tab == .purchases ? purchases : tab == .production ? jobs : 0
        return Button { if touch == nil { choose(tab) } } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.icon).font(.system(size: 18, weight: .medium))
                    .frame(height: 21)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count > 99 ? "99+" : String(count)).font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.black).padding(.horizontal, 3).frame(minWidth: 15, minHeight: 15)
                                .background(tab == .production ? Color(red: 1, green: 0.56, blue: 0.52) : .orange, in: Capsule())
                                .fixedSize().offset(x: 10, y: -6)
                        }
                    }
                if width >= 53 && !type.isAccessibilitySize {
                    Text(tab == .production ? "Выпуск" : tab.rawValue)
                        .font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                }
            }.foregroundStyle(tab == selected ? Color.copper : Color.primary)
                .frame(width: width, height: 46).contentShape(Rectangle())
        }.accessibilityLabel(tab.rawValue).accessibilityValue(count > 0 ? String(count) : "")
            .accessibilityAddTraits(tab == selected ? .isSelected : [])
    }
}

struct MainTabs: View {
    let data: Workspace.Snapshot
    @State private var selected = SectionTab.overview
    @State private var queuedCreation: NewRecord?
    @State private var creation: NewRecord?
    @State private var exit = false
    @State private var actions = false
    @State private var notices = false
    @State private var menu = false
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var job: Production?
    @State private var order: Purchase?
    @State private var shipment: ShipmentPlan?
    @EnvironmentObject private var store: Workspace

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

    private var primary: [SectionTab] {
        tabs.filter { [.overview, .materials, .purchases, .production].contains($0) }
    }

    private var offersActions: Bool {
        !store.drafts.isEmpty || canCreate(.purchase) || canCreate(.production) || canCreate(.sale) || tabs.contains(.purchases)
            || (tabs.contains(.production) && tabs.contains(.materials))
    }

    var body: some View {
        page
        .safeAreaInset(edge: .bottom, spacing: 0) {
            WarehouseDock(tabs: primary, selected: selected, purchases: data.waiting.count,
                          jobs: data.pending.count, offersActions: offersActions,
                          choose: { open($0, $0 == .production || $0 == .purchases ? .open : .all) },
                          create: { actions = true }, more: { menu = true })
        }
        .sheet(isPresented: $menu) { sections }
        .sheet(isPresented: $notices) {
            NoticeCenter { section in
                notices = false
                open(section, .open)
            }
        }
        .task(id: store.chatPulse) { await store.refreshUnread() }
        .tint(Color.copper)
        .onChange(of: tabs) { _, available in
            if !available.contains(selected) { open(.overview) }
            if !available.contains(.purchases) { order = nil }
            if !available.contains(.sales) || !available.contains(.products) { shipment = nil }
            if !available.contains(.production) || !available.contains(.materials) { job = nil }
        }
    }

    private var page: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                VStack(spacing: 0) {
                    if store.stale {
                        Button { Task { await store.refresh() } } label: {
                            Label("Нет свежих данных · повторить", systemImage: "wifi.slash")
                                .font(.footnote.bold()).padding(.vertical, 8)
                        }
                    }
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
                    Button { notices = true } label: {
                        Image(systemName: "bell")
                            .overlay(alignment: .topTrailing) {
                                if !store.stale && (data.attention.total > 0 || (store.unread ?? 0) > 0) {
                                    Circle().fill(Color.copper).frame(width: 9, height: 9).offset(x: 2, y: -2)
                                }
                            }
                    }.accessibilityLabel("Уведомления")
                    Button("Все разделы", systemImage: "person.crop.circle") { menu = true }
                }
            }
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
                Section("Рабочее место") {
                    if data.access.allows("sales") {
                        NavigationLink { CustomerOrders(data: data) } label: {
                            Label("Заказы покупателей", systemImage: "doc.text")
                        }
                    }
                    if data.access.allows("sales") && data.access.allows("products") && data.access.allows("materials") {
                        NavigationLink { TillView(currency: data.currency) } label: { Label("Касса", systemImage: "creditcard") }
                    }
                    if data.access.hiddenSections?.contains("chat") != true {
                        NavigationLink { ChatView() } label: { Label("Чат команды", systemImage: "bubble.left.and.bubble.right") }
                    }
                    if data.access.role == "admin" {
                        NavigationLink { StaffView() } label: { Label("Сотрудники", systemImage: "person.2.badge.gearshape") }
                    }
                }
                Section("Приложение") {
                    LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                }
                Section {
                    Button("Выйти из аккаунта", role: .destructive) { exit = true }
                        .disabled(store.busy)
                        .confirmationDialog("Выйти из VECTO и удалить черновики этого сеанса?", isPresented: $exit, titleVisibility: .visible) {
                            Button("Выйти", role: .destructive) { Task { await store.logout() } }
                        }
                }
            }.scrollContentBackground(.hidden).navigationTitle("Все разделы")
                .navigationBarTitleDisplayMode(.inline)
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private var shortcuts: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                if !store.drafts.isEmpty {
                    Text("На этом iPhone").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(store.drafts, id: \.savedAt) { list in
                        if let kind = list.records.first?.kind {
                            Button { queuedCreation = kind; actions = false } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: list.uncertain ? "exclamationmark.triangle" : "doc.text")
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(kind.rawValue + " · " + String(list.records.count) + " стр.").font(.headline)
                                        Text(list.uncertain ? "Сверить с сервером" : "Черновик · не отправлен")
                                            .font(.footnote).foregroundStyle(Color.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                }.panel()
                            }.buttonStyle(.plain).disabled(store.busy)
                        }
                    }
                }
                ForEach([NewRecord.purchase, .production, .sale].filter { kind in
                    canCreate(kind) && !store.drafts.contains { $0.records.first?.kind == kind }
                }) { kind in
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }

    @ViewBuilder private var overview: some View {
        HStack {
            Text(data.settings?.companyName ?? "VECTO").font(.headline)
            Spacer()
            Text(data.refreshed, style: .time).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
        if store.draftReadFailed {
            Button { Task { await store.refresh() } } label: {
                Label("Черновики недоступны · повторить проверку", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(Color.copper)
            }
        }
        if !store.drafts.isEmpty {
            Button { actions = true } label: {
                HStack {
                    Label("На iPhone · \(store.drafts.reduce(0) { $0 + $1.records.count }) стр.", systemImage: "doc.on.doc")
                    Spacer()
                    Text(store.drafts.contains(where: \.uncertain) ? "Сверить" : "Черновики")
                    Image(systemName: "chevron.right")
                }.font(.subheadline.bold()).panel()
            }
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
            ForEach(data.pending.prefix(3)) { row in productionCard(row) }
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
                            LabeledContent("В пути", value: String(data.index.inTransit[String(partner.id), default: 0]))
                        }
                        if data.sales != nil {
                            LabeledContent("К отгрузке", value: String(data.index.toShip[String(partner.id), default: 0]))
                        }
                    }.panel()
                }
            } else { failedPage }
        } else if selected == .sales {
            if let rows = data.sales {
                let items = rows.filter { row in
                    (filter == .all || row.shipped == (filter == .finished)) &&
                    (matches(row.productName) || matches(customer(row)))
                }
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
        return data.index.partnerNames[id] ?? "Покупатель №\(id)"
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
        if selected == .sales {
            NavigationLink { CustomerOrders(data: data) } label: {
                HStack {
                    Label("Заказы покупателей", systemImage: "doc.text")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }.font(.subheadline.bold()).panel()
            }
        }
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(selected == .purchases ? "Материал или поставщик" : "Поиск по названию", text: $query)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button("Очистить", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
            }
        }.padding(.horizontal, 14).frame(minHeight: 46)
            .modifier(ControlGlass(shape: Capsule()))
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
            let orders = query.isEmpty && filter == .all ? data.purchases : data.purchases.filter { row in
                (filter == .all || row.received == (filter == .finished)) &&
                    (matches(row.materialName) || matches(data.supplier(row)))
            }
            resultCount(orders.count)
            ForEach(orders) { row in purchaseCard(row) }
        case .production:
            let items = query.isEmpty && filter == .all ? data.production : data.production.filter { matches($0.name) && (filter == .all ||
                $0.status == (filter == .open ? "pending" : "completed")) }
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
                    let orders = data.index.byMaterial[row.name, default: []]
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
                    Text("Не удалось открыть или сохранить черновик. Проверьте связь и свободное место на iPhone.").foregroundStyle(.red)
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
                        Button(store.stale ? "Оставить на iPhone" : "Подтвердить список") {
                            if store.stale { if persist(records) { dismiss() } }
                            else { confirmation = try? DocumentBatch(records) }
                        }
                            .disabled(!name.isEmpty || store.busy || uncertain || storageError)
                        if !uncertain && name.isEmpty && !store.stale {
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
                        AmountField(title: "Количество, \(unit)", value: $quantity)
                        if kind != .production {
                            AmountField(title: "Цена за \(unit), \(data.currency)", value: $price)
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
                        if store.stale {
                            Label("Нет связи. Сохраните на iPhone и проверьте список перед отправкой.", systemImage: "wifi.slash")
                                .font(.footnote)
                        } else {
                            Button { confirmation = try? DocumentBatch(records + [draft]) } label: {
                                Text(records.isEmpty ? "Проверить и создать" : "Подтвердить вместе со списком").frame(maxWidth: .infinity)
                            }.vectoAction().controlSize(.large).disabled(store.busy)
                        }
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
                        guard persist(batch.records) else { return }
                        dismiss()
                        Task { await store.submit(batch, addition: addition) }
                    }
                }
                Button(additionFor(batch) == nil ? "Создать · \(batch.records.count)" : "Отдельный заказ") {
                    guard persist(batch.records) else { return }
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

struct DocumentChoices<Key: Hashable>: View {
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

struct ChatView: View {
    @EnvironmentObject private var store: Workspace
    @State private var rows: [TeamMessage] = []
    @State private var message = ""
    @State private var sending = false
    @State private var error = ""
    @State private var uncertain = false

    var body: some View {
        VStack(spacing: 10) {
            if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(Color.copper) }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(rows) { row in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(row.author_name ?? "Сотрудник").bold().foregroundStyle(Color.copper)
                                    Spacer()
                                    Text(WarehouseDate.label(row.created)).foregroundStyle(.secondary)
                                }.font(.footnote)
                                Text(row.body).textSelection(.enabled)
                            }.panel().id(row.id)
                                .onAppear {
                                    guard row.id == rows.last?.id else { return }
                                    Task { await store.readChat(through: row.id) }
                                }
                        }
                    }.padding(.horizontal)
                }.refreshable { await fetch() }
                    .onChange(of: rows.last?.id) { before, after in
                        if let after, before == nil || sending { proxy.scrollTo(after, anchor: .bottom) }
                    }
            }
            if uncertain {
                Button("Я сверил сообщения") { uncertain = false; error = "" }
            }
            HStack {
                TextField("Сообщение в общий чат", text: $message, axis: .vertical)
                    .lineLimit(1...4).padding(12)
                    .modifier(ControlGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
                    .disabled(sending)
                Button { Task { await send() } } label: {
                    Image(systemName: "arrow.up").frame(width: 32, height: 34)
                }.accessibilityLabel("Отправить").vectoAction()
                    .disabled(sending || uncertain || clean.isEmpty || clean.count > 2000)
            }.padding(.horizontal).padding(.bottom, 8)
        }.background(Backdrop()).navigationTitle("Общий чат").navigationBarTitleDisplayMode(.inline)
            .task(id: store.chatPulse) { await fetch() }
    }
    private var clean: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        do {
            let latest = try await api.messages()
            if !Task.isCancelled { rows = latest; if !uncertain { error = "" } }
        } catch { if !Task.isCancelled { self.error = "Чат недоступен. Проверьте связь и настройки команды." } }
    }
    private func send() async {
        guard !sending, !uncertain, let api = store.sessionAPI else { return }
        sending = true
        defer { sending = false }
        do {
            let sent = try await api.sendMessage(clean)
            if !rows.contains(where: { $0.id == sent.id }) { rows.append(sent) }
            message = ""
            error = ""
        } catch {
            uncertain = true
            await fetch()
            self.error = "Проверьте чат перед повторной отправкой."
        }
    }
}

private struct StaffView: View {
    @EnvironmentObject private var store: Workspace
    @State private var rows: [StaffMember] = []
    @State private var selected: StaffMember?
    @State private var newRole: String?
    private let roles = ["manager": "Менеджер", "storekeeper": "Кладовщик", "admin": "Администратор", "technologist": "Технолог"]
    @State private var query = ""
    @State private var status = ""
    @State private var working = false

    var body: some View {
        List {
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(Color.copper) }
            ForEach(rows.filter { query.isEmpty || $0.username.localizedStandardContains(query) }) { person in
                VStack(alignment: .leading, spacing: 8) {
                    Text(person.username).font(.headline)
                    Label(person.disabled == true ? "Доступ закрыт" : "Активен",
                          systemImage: person.disabled == true ? "lock" : "checkmark.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        if person.role == "admin" {
                            Text("Администратор")
                        } else {
                            Menu(roles[person.role] ?? person.role) {
                                ForEach(["manager", "storekeeper", "technologist"], id: \.self) { role in
                                    Button(roles[role] ?? role) {
                                        newRole = role
                                        selected = person
                                    }.disabled(person.role == role)
                                }
                            }
                        }
                        Spacer()
                        Button(person.disabled == true ? "Вернуть доступ" : "Закрыть доступ") {
                            newRole = nil
                            selected = person
                        }
                    }.font(.subheadline).buttonStyle(.bordered).disabled(working)
                }.padding(.vertical, 6)
            }
        }.scrollContentBackground(.hidden).background(Backdrop()).navigationTitle("Сотрудники")
            .searchable(text: $query, prompt: "Логин")
            .task(id: store.pulse) { await fetch() }.refreshable { await fetch() }
            .confirmationDialog("Изменить доступ сотрудника?", isPresented: Binding(
                get: { selected != nil }, set: { if !$0 { selected = nil } }
            ), titleVisibility: .visible, presenting: selected) { person in
                if let role = newRole {
                    Button("Назначить · \(roles[role] ?? role)") { Task { await update(person, role: role) } }
                } else {
                    Button(person.disabled == true ? "Вернуть доступ" : "Закрыть доступ", role: .destructive) {
                        Task { await update(person) }
                    }
                }
            } message: { person in
                Text(person.username + (person.disabled == true ? "" : " · Активные сеансы будут завершены."))
            }
    }
    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        do {
            let accounts = try await api.staff()
            if !Task.isCancelled { rows = accounts.filter { $0.deleted != true } }
        } catch { if !Task.isCancelled { rows = []; status = "Список сотрудников недоступен" } }
    }
    private func update(_ person: StaffMember, role: String? = nil) async {
        guard !working, let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            if let role { try await api.setRole(role, for: person) }
            else { try await api.setDisabled(person) }
            status = "Доступ изменён"
        }
        catch { status = "Изменение не подтверждено. Сверьте статус." }
        await fetch()
    }
}

struct AmountField: View {
    let title: String
    @Binding var value: String

    var body: some View {
        LabeledContent(title) {
            TextField("0", text: $value).keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).monospacedDigit()
                .frame(minWidth: 92).accessibilityLabel(title)
        }
    }
}

private struct TillHistory: View {
    @EnvironmentObject private var store: Workspace
    let currency: String
    @State private var date = Date()
    @State private var entries: [TillHistoryEntry] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = UUID()

    var body: some View {
        List {
            DatePicker("Дата чека", selection: $date, displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: "Asia/Tashkent") ?? .current)
            if loading { ProgressView() }
            else if failed {
                Button("Не удалось загрузить · повторить") { attempt = UUID() }
            } else if entries.isEmpty { Text("За этот день чеков нет").foregroundStyle(.secondary) }
            ForEach(entries) { entry in
                DisclosureGroup {
                    ForEach(entry.lines.indices, id: \.self) { i in
                        let line = entry.lines[i]
                        LabeledContent(line.name ?? line.itemId,
                                       value: "\(line.quantity.display) × \(line.price.display)")
                    }
                    if entry.discount > 0 { LabeledContent("Скидка", value: entry.discount.display) }
                    ForEach(entry.payments.indices, id: \.self) { i in
                        let part = entry.payments[i]
                        let names = ["cash":"Наличные", "card":"Карта", "transfer":"Перевод", "credit":"В долг", "other":"Прочее"]
                        LabeledContent(names[part.method] ?? part.method, value: part.amount.display)
                    }
                    Text(entry.id).font(.caption2.monospaced()).textSelection(.enabled)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text((entry.isReturn ? "Возврат" : "Чек") + " №" + (entry.number ?? "—")).font(.headline)
                        Text(entry.date.map(WarehouseDate.label) ?? "").font(.caption).foregroundStyle(.secondary)
                        Text("\(entry.total.display) \(currency)").bold().monospacedDigit()
                    }
                }
            }
        }.navigationTitle("История чеков").scrollContentBackground(.hidden).background(Backdrop())
            .task(id: WarehouseDate.key(date) + attempt.uuidString + String(store.pulse)) {
                guard let api = store.sessionAPI else { return }
                loading = true
                failed = false
                entries = []
                do {
                    let result = try await api.receiptHistory(day: WarehouseDate.key(date))
                    guard !Task.isCancelled else { return }
                    entries = Array(result.reversed())
                } catch {
                    guard !Task.isCancelled else { return }
                    failed = true
                }
                loading = false
            }
    }
}

private struct TillView: View {
    @EnvironmentObject private var store: Workspace
    let currency: String
    @State private var stock: [Material] = []
    @State private var shift: TillShift?
    @State private var cash = ""
    @State private var lines: [TillReceipt.Line] = []
    @State private var selected = ""
    @State private var quantity = "1"
    @State private var method = "cash"
    @State private var status = ""
    @State private var ready = false
    @State private var working = false
    @State private var change = false
    @State private var pay = false
    @State private var uncertain: UUID?
    @State private var discount = ""
    @State private var cashPart = ""
    @State private var restored = false
    @State private var showShift = false
    @State private var confirmClear = false

    private var draft: TillDraft? {
        guard let shift, !lines.isEmpty else { return nil }
        return TillDraft(shift: shift.id, lines: lines, method: method, discount: discount, cashPart: cashPart, pending: uncertain)
    }

    private func clearCheck() {
        lines = []
        quantity = "1"
        selected = ""
        method = "cash"
        discount = ""
        cashPart = ""
        uncertain = nil
        pay = false
    }
    @State private var version = UUID()

    private var item: Material? { stock.first { $0.name == selected } }
    private var receipt: TillReceipt? {
        guard let reduction = Decimal.input(discount.isEmpty ? "0" : discount) else { return nil }
        return try? TillReceipt(lines: lines, method: method, stock: stock, discount: reduction,
                                cashPart: method == "split" ? Decimal.input(cashPart) : nil)
    }
    private var payable: Bool { ready && !store.stale && shift != nil && !working && !currency.isEmpty }
    private var updatedLines: [TillReceipt.Line]? {
        guard let row = item, let qty = Decimal.input(quantity) else { return nil }
        return try? TillReceipt.adding(row, quantity: qty, to: lines)
    }

    var body: some View {
        Form {
            if !status.isEmpty { Text(status).foregroundStyle(Color.copper) }
            if store.stale {
                Label("Проведение чека доступно после синхронизации", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(Color.copper)
            }
            if let pending = uncertain {
                Section("Нет подтверждения оплаты") {
                    Text("Сверьте чек с историей. Повторной оплаты не будет.")
                    Button("Проверить на сервере") { Task { await fetch() } }
                    Text(pending.uuidString).font(.caption.monospaced()).textSelection(.enabled)
                    Button("Сверено · очистить чек") { confirmClear = true }
                        .confirmationDialog("Вы сверили чек с историей кассы?", isPresented: $confirmClear, titleVisibility: .visible) {
                            Button("Очистить на iPhone", role: .destructive) {
                                guard let owner = store.draftKey else { return }
                                do {
                                    guard try LocalLists.till(owner)?.pending == pending else { throw StockError.changed }
                                    try LocalLists.saveTill(nil, owner: owner)
                                    clearCheck()
                                    status = ""
                                    Task { await fetch() }
                                } catch { status = "Не удалось очистить чек." }
                            }
                        }
                }
            } else if ready {
                if shift != nil { order }
                Section(shift == nil ? "Основной склад · новая смена" : "Основной склад · смена открыта") {
                    if shift != nil {
                        Button { showShift.toggle() } label: {
                            Label(showShift ? "Скрыть смену" : "Управление сменой", systemImage: "cashregister")
                        }
                    }
                    if shift == nil || showShift {
                    if let shift {
                        LabeledContent("Расчётная наличность", value: "\(shift.report.expectedCash.display) \(currency)")
                    }
                    AmountField(title: "Наличные в кассе", value: $cash)
                    Button(shift == nil ? "Открыть смену" : "Закрыть смену") { change = true }
                        .disabled(Decimal.input(cash) == nil || working || store.stale || !lines.isEmpty)
                        .confirmationDialog("Подтвердить сумму в кассе?", isPresented: $change, titleVisibility: .visible) {
                            Button(shift == nil ? "Открыть смену" : "Закрыть смену", role: .destructive) {
                                Task { await changeShift() }
                            }
                        } message: { Text("\(cash) \(currency)") }
                    }
                }
            } else if status.isEmpty { ProgressView() }
            Section {
                NavigationLink { TillHistory(currency: currency) } label: {
                    Label("История чеков", systemImage: "receipt")
                }
            }
        }
        .disabled(working)
        .scrollContentBackground(.hidden).background(Backdrop()).navigationTitle("Касса")
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: draft) { _, value in
            guard restored, !working, uncertain == nil, let owner = store.draftKey else { return }
            do {
                guard try LocalLists.till(owner)?.pending == nil else { return }
                try LocalLists.saveTill(value, owner: owner)
            }
            catch { status = "Не удалось сохранить черновик на iPhone." }
        }
        .task(id: store.pulse) { if !working { await fetch() } }
        .refreshable { if !working { await fetch() } }
    }

    @ViewBuilder private var order: some View {
        Section("Чек · готовая продукция") {
            NavigationLink {
                DocumentChoices(title: "Продукция", values: Array(Set(stock.filter { $0.quantity > 0 }.map(\.name))).sorted(), selection: $selected)
            } label: { LabeledContent("Позиция", value: selected.isEmpty ? "Выбрать" : selected) }
            if let item {
                Text("Остаток \(item.quantity.display) \(item.unit)").font(.footnote)
                AmountField(title: "Количество, \(item.unit)", value: $quantity)
                if let updatedLines, let result = updatedLines.first(where: { $0.itemId == item.itemId }) {
                    if let previous = lines.first(where: { $0.itemId == result.itemId }) {
                        LabeledContent("В чеке", value: "\(previous.quantity.display) → \(result.quantity.display) \(item.unit)")
                            .monospacedDigit()
                    }
                    Button("Добавить · в строке \((result.quantity * result.price).display) \(currency)") {
                        lines = updatedLines
                        selected = ""
                        quantity = "1"
                    }
                } else {
                    Text("Проверьте цену и доступный остаток с учётом чека.").foregroundStyle(Color.copper)
                }
            }
            if !selected.isEmpty {
                Button("Отменить выбор") { selected = ""; quantity = "1" }
            }
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 5) {
                    Text(stock.first { $0.itemId == line.itemId }?.name ?? "Позиция недоступна").font(.headline)
                    Text("\(line.quantity.display) × \(line.price.display) · \((line.quantity * line.price).display) \(currency)")
                        .font(.subheadline.monospacedDigit())
                }
            }.onDelete { lines.remove(atOffsets: $0) }
        }
        if !lines.isEmpty {
            Section("Оплата") {
                AmountField(title: "Скидка, \(currency)", value: $discount)
                Picker("Способ", selection: $method) {
                    Text("Наличные").tag("cash")
                    Text("Карта").tag("card")
                    Text("Перевод").tag("transfer")
                    Text("Наличные и карта").tag("split")
                }
                if method == "split" {
                    AmountField(title: "Наличные, \(currency)", value: $cashPart)
                    if let card = receipt?.payments.last {
                        LabeledContent("Карта", value: "\(card.amount.display) \(currency)").monospacedDigit()
                    }
                }
                if let receipt {
                Button { pay = true } label: {
                    Text("Провести · \(receipt.total.display) \(currency)").frame(maxWidth: .infinity)
                }.vectoAction().controlSize(.large).disabled(!payable || !selected.isEmpty)
                    .confirmationDialog("Оплата получена?", isPresented: $pay, titleVisibility: .visible) {
                        Button("Провести чек") { Task { await checkout(receipt) } }
                    } message: { Text("\(receipt.total.display) \(currency) · спишется со склада") }
                } else {
                    Text((try? TillReceipt(lines: lines, method: "cash", stock: stock)) == nil
                         ? "Проверьте цены и остатки в чеке."
                         : "Скидка должна быть меньше суммы. При смешанной оплате укажите часть наличными.")
                        .font(.footnote).foregroundStyle(Color.copper)
                }
            }
        }
    }

    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        let key = UUID()
        version = key
        do {
            async let lookup = api.currentShift()
            async let items = api.tillStock()
            let (fresh, catalog) = try await (lookup, items)
            guard version == key, !Task.isCancelled else { return }
            guard let token = api.token, token == store.sessionAPI?.token,
                  let owner = store.draftKey else { throw StockError.unavailable }
            if !restored || fresh?.id != shift?.id || uncertain != nil {
                var saved = try LocalLists.till(owner)
                if let draft = saved, let pending = draft.pending {
                    let proof = try? await api.receiptDetails(pending)
                    guard version == key, !Task.isCancelled, store.sessionAPI?.token == token,
                          try LocalLists.till(owner) == draft else { return }
                    if let proof, proof.confirms(draft) {
                        try LocalLists.saveTill(nil, owner: owner)
                        saved = nil
                        status = "Оплата подтверждена · \(proof.total.display) \(currency)"
                        Task { await store.reconcile() }
                    } else {
                        status = "Чек не подтверждён. Сверьте его перед очисткой."
                    }
                }
                cash = ""
                change = false
                showShift = false
                clearCheck()
                if let saved {
                    if let pending = saved.pending { uncertain = pending }
                    else if saved.shift == fresh?.id {
                        lines = saved.lines
                        method = saved.method
                        discount = saved.discount
                        cashPart = saved.cashPart
                        status = "Чек восстановлен · проверьте позиции"
                    } else {
                        status = "Смена изменилась. Чек прошлой смены не перенесён."
                    }
                }
                restored = true
            }
            if status == "Касса недоступна. Проверьте права и связь." { status = "" }
            shift = fresh
            stock = catalog
            ready = true
        } catch {
            guard version == key, !Task.isCancelled else { return }
            ready = false
            status = "Касса недоступна. Проверьте права и связь."
        }
    }

    private func changeShift() async {
        guard !store.stale, let api = store.sessionAPI, let value = Decimal.input(cash), !working, lines.isEmpty else { return }
        working = true
        version = UUID()
        defer { working = false }
        do { try await api.changeShift(shift, cash: value); cash = ""; status = "" }
        catch { status = "Проверьте состояние смены перед повтором." }
        await fetch()
    }

    private func checkout(_ receipt: TillReceipt) async {
        guard let api = store.sessionAPI, let owner = store.draftKey, let shift,
              payable, uncertain == nil, var saved = draft, saved.lines == receipt.lines else { return }
        working = true
        version = UUID()
        defer { working = false }
        var submitted = false
        do {
            guard try LocalLists.till(owner)?.pending == nil else {
                restored = false
                await fetch()
                return
            }
            try LocalLists.saveTill(saved, owner: owner)
            try await api.checkPayment(receipt, shift: shift)
            guard store.sessionAPI?.token == api.token, store.draftKey == owner, !Task.isCancelled,
                  !store.stale, saved == draft, try LocalLists.till(owner) == saved else {
                throw StockError.changed
            }
            saved.pending = receipt.opId
            try LocalLists.saveTill(saved, owner: owner)
            submitted = true
            try await api.pay(receipt)
            guard try LocalLists.till(owner) == saved else { return }
            try LocalLists.saveTill(nil, owner: owner)
            clearCheck()
            status = "Проведено · \(receipt.total.display) \(currency)"
            await store.reconcile()
        } catch {
            if submitted {
                uncertain = receipt.opId
            } else if case StockError.changed = error {
                status = "Чек не отправлен. Проверьте смену, остатки и цены."
            } else {
                status = "Чек не отправлен. Проверьте связь и свободное место."
            }
        }
        if store.sessionAPI?.token == api.token { await fetch() }
    }
}
