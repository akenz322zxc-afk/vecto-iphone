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
    case overview = "Обзор", materials = "Склад", purchases = "Закупки", production = "Выпуск"
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .materials: return "shippingbox"
        case .purchases: return "truck.box"
        case .production: return "gearshape.2"
        }
    }
}

struct MainTabs: View {
    let data: Workspace.Snapshot
    @State private var selected = SectionTab.overview
    @State private var exit = false
    @EnvironmentObject private var store: Workspace

    private var tabs: [SectionTab] {
        var result: [SectionTab] = [.overview]
        if data.access.allows("materials") { result.append(.materials) }
        if data.access.allows("purchases") { result.append(.purchases) }
        if data.access.allows("production") { result.append(.production) }
        return result
    }

    var body: some View {
        TabView(selection: $selected) {
            ForEach(tabs, id: \.self) { tab in
                NavigationStack {
                    ZStack {
                        Backdrop()
                        if tab == .overview { overview }
                        else { RegisterScreen(tab: tab, data: data) }
                    }
                    .navigationTitle(tab.rawValue)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Image("Mark").resizable().frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            if store.busy { ProgressView() }
                            else {
                                Button("Обновить", systemImage: "arrow.clockwise") { Task { await store.refresh() } }
                                Button("Выйти", systemImage: "person.crop.circle") { exit = true }
                            }
                        }
                    }
                    .confirmationDialog("Выйти из VECTO?", isPresented: $exit) {
                        Button("Выйти", role: .destructive) { Task { await store.logout() } }
                    }
                }
                .tabItem { Label(tab.rawValue, systemImage: tab.icon) }.tag(tab)
            }
        }
        .onChange(of: tabs) { _, available in if !available.contains(selected) { selected = .overview } }
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Обновлено в \(data.refreshed.formatted(date: .omitted, time: .shortened))")
                    .font(.footnote).foregroundStyle(.secondary)
                if tabs.contains(.production) {
                    tile(.production, "Задания в работе", data.production.filter { $0.status == "pending" }.count)
                }
                if tabs.contains(.purchases) {
                    tile(.purchases, "Закупки в пути", data.purchases.filter { !$0.received }.count)
                }
                if tabs.contains(.materials) { tile(.materials, "Материалы", data.stock.count) }
                if tabs.count == 1 { Text("Нет доступных разделов. Уточните доступ у администратора.").panel() }
            }.padding(16)
        }.refreshable { await store.refresh() }
    }

    private func tile(_ tab: SectionTab, _ title: String, _ count: Int) -> some View {
        Button { selected = tab } label: {
            HStack(spacing: 14) {
                Image(systemName: tab.icon).font(.title3).foregroundStyle(Color.copper)
                    .frame(width: 46, height: 46).background(Color.copper.opacity(0.12), in: Circle())
                Text(title).font(.headline)
                Spacer()
                Text(String(count)).font(.title2.bold()).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.panel()
        }.buttonStyle(.plain)
    }
}

private struct RegisterScreen: View {
    let tab: SectionTab
    let data: Workspace.Snapshot
    @State private var query = ""
    @State private var openOnly = true
    @State private var job: Production?
    @EnvironmentObject private var store: Workspace

    private func matches(_ value: String) -> Bool {
        query.isEmpty || value.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if tab != .materials {
                    Picker("Статус", selection: $openOnly) {
                        Text(tab == .purchases ? "В пути" : "В работе").tag(true)
                        Text("Все").tag(false)
                    }.pickerStyle(.segmented)
                }
                switch tab {
                case .materials:
                    let items = data.stock.filter { matches($0.name) }
                    if items.isEmpty { empty }
                    ForEach(items) { row in
                        HStack {
                            Text(row.name).font(.headline)
                            Spacer()
                            Text("\(row.quantity.display) \(row.unit)").monospacedDigit()
                        }.panel()
                    }
                case .purchases:
                    let items = data.purchases.filter { matches($0.materialName) && (!openOnly || !$0.received) }
                    if items.isEmpty { empty }
                    ForEach(items.sorted { $0.date > $1.date }) { row in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(row.materialName).font(.headline)
                            Text(row.quantity.display + " " + (row.unit ?? "")).monospacedDigit()
                            Text(row.received ? "Принято · \(row.receivedDate.map(WarehouseDate.label) ?? "дата не указана")" :
                                    "В пути · \(WarehouseDate.label(row.date))").font(.subheadline).foregroundStyle(.secondary)
                        }.panel()
                    }
                case .production:
                    let items = data.production.filter { matches($0.name) && (!openOnly || $0.status == "pending") }
                    if items.isEmpty { empty }
                    ForEach(items.sorted { $0.date > $1.date }) { row in
                        ProductionCard(task: row, canRelease: data.access.allows("materials") && !store.busy) { job = row }
                    }
                case .overview: EmptyView()
                }
            }.padding(16)
        }
        .refreshable { await store.refresh() }
        .searchable(text: $query, prompt: "Поиск по названию")
        .sheet(item: $job) { row in ReleaseSheet(task: row, stock: data.stock) }
    }

    private var empty: some View {
        ContentUnavailableView(query.isEmpty ? "Нет записей" : "Ничего не найдено", systemImage: tab.icon)
    }
}
