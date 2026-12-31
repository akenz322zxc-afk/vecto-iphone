import SwiftUI

/// Tiny sheet host. Stored properties stay small: a binding, a flag, and a tab callback.
struct MenuPresenter: View {
    @Binding var presented: Bool
    var safeCover: Bool
    var onOpenTab: (SectionTab) -> Void
    @State private var detent: PresentationDetent = .large

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(isPresented: sheetPresented) {
                MenuSheet(presented: $presented, onOpenTab: onOpenTab)
                    .presentationDetents([.medium, .large], selection: $detent)
                    .vectoSheetChrome()
                    .onAppear { detent = .large }
            }
            .fullScreenCover(isPresented: coverPresented) {
                MenuSheet(presented: $presented, onOpenTab: onOpenTab)
            }
    }

    private var sheetPresented: Binding<Bool> {
        Binding(
            get: { presented && !safeCover },
            set: { next in
                if !next, presented { CrashReporter.shared.breadcrumb("menu.close") }
                presented = next
            }
        )
    }

    private var coverPresented: Binding<Bool> {
        Binding(
            get: { presented && safeCover },
            set: { next in
                if !next, presented { CrashReporter.shared.breadcrumb("menu.close") }
                presented = next
            }
        )
    }
}

/// Sheet root. No warehouse snapshot is stored here.
struct MenuSheet: View {
    @Binding var presented: Bool
    var onOpenTab: (SectionTab) -> Void

    var body: some View {
        AnyView(
            MenuSheetChrome(presented: $presented, onOpenTab: onOpenTab)
        )
    }
}

private struct MenuSheetChrome: View {
    @Binding var presented: Bool
    var onOpenTab: (SectionTab) -> Void

    var body: some View {
        NavigationStack {
            MenuScrollBody(presented: $presented, onOpenTab: onOpenTab)
                .navigationTitle("Меню")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") {
                            CrashReporter.shared.breadcrumb("menu.close")
                            presented = false
                        }
                    }
                }
                .enableInteractivePop()
        }
        .environment(\.locale, Locale(identifier: "ru_RU"))
    }
}

private struct MenuScrollBody: View {
    @Binding var presented: Bool
    var onOpenTab: (SectionTab) -> Void
    @EnvironmentObject private var store: Workspace

    var body: some View {
        List {
            Section { MenuHeader() }
            Section { MenuQuickActions(onOpenTab: openTab) }
            MenuOperationsSection(onOpenTab: openTab)
            MenuCatalogSection(onOpenTab: openTab)
            MenuTeamSection(onOpenTab: openTab)
            MenuManageSection()
        }
        .vectoInsetList()
        .scrollDismissesKeyboard(.interactively)
    }

    private func openTab(_ tab: SectionTab) {
        presented = false
        onOpenTab(tab)
    }
}

struct MenuHeader: View {
    @EnvironmentObject private var store: Workspace

    var body: some View {
        let data = store.data
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(companyName(data))
                    .font(.title2.weight(.semibold))
                    .tracking(-0.4)
                    .foregroundStyle(VectoTheme.ink)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text(roleName(data?.access.role))
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(VectoTheme.stone, in: Capsule())
                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.stale ? VectoTheme.warning : VectoTheme.ok)
                            .frame(width: 7, height: 7)
                        Text(store.stale ? "Нет связи" : "На связи")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(VectoTheme.mute)
                    }
                }
            }
            Spacer(minLength: 8)
        }
    }

    private func companyName(_ data: Workspace.Snapshot?) -> String {
        let name = data?.settings?.companyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "VECTO" : name
    }
}

struct MenuQuickActions: View {
    var onOpenTab: (SectionTab) -> Void
    @EnvironmentObject private var store: Workspace

    var body: some View {
        let data = store.data
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            if data?.access.allows("purchases") == true {
                MenuActionTile(title: "Новая закупка", value: data.map { "\($0.waiting.count) в пути" } ?? "Закупка", icon: "truck.box", tint: VectoTheme.warning) {
                    onOpenTab(.purchases)
                }
            }
            if data?.access.allows("sales") == true {
                MenuActionTile(title: "Новая продажа", value: "Продажа", icon: "cart", tint: VectoTheme.info) {
                    onOpenTab(.sales)
                }
            }
            if data?.access.allows("production") == true {
                MenuActionTile(title: "Выпуск", value: data.map { "\($0.pending.count) в работе" } ?? "Выпуск", icon: "flask", tint: Color(red: 0.55, green: 0.36, blue: 0.18)) {
                    onOpenTab(.production)
                }
            }
            if data?.access.allows("purchases") == true {
                MenuActionTile(title: "Приёмка", value: data.map { "\($0.waiting.count) ждут" } ?? "Приёмка", icon: "checkmark.circle", tint: VectoTheme.ok) {
                    onOpenTab(.purchases)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct MenuActionTile: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(tint.opacity(0.16), in: Circle())
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(value)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .padding(10)
        }
        .buttonStyle(PressableStyle())
        .vectoGlass(RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
        .accessibilityIdentifier("menu.tile.\(title)")
    }
}

private struct MenuQuickLink: View {
    let title: String
    let icon: String
    let destination: () -> AnyView

    var body: some View {
        NavigationLink(destination: destination()) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
        }
        .buttonStyle(.plain)
        .foregroundStyle(VectoTheme.ink)
        .modifier(MenuChipChrome())
    }
}

private struct MenuQuickJump: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
        }
        .buttonStyle(.plain)
        .foregroundStyle(VectoTheme.ink)
        .modifier(MenuChipChrome())
    }
}

private struct MenuChipChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5).allowsHitTesting(false))
            .frame(maxWidth: .infinity)
    }
}

struct MenuSectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.7)
                .foregroundStyle(VectoTheme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(MenuCardChrome())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MenuCardChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
    }
}

struct MenuOperationsSection: View {
    var onOpenTab: (SectionTab) -> Void
    @EnvironmentObject private var store: Workspace

    var body: some View {
        let data = store.data
        Section("Операции") {
            if canTill(data) {
                MenuLinkRow(title: "Касса", subtitle: "Смена, чеки и оплата", icon: "creditcard") {
                    AnyView(TillView(currency: data?.currency ?? ""))
                }
            }
            if data?.access.allows("sales") == true {
                MenuLinkRow(title: "Заказы", subtitle: "Счета, отгрузка и оплата", icon: "doc.text") {
                    AnyView(CustomerOrders(data: data ?? fallbackSnapshot))
                }
            }
            if data?.access.allows("sales") == true {
                MenuJumpRow(title: "Продажи", subtitle: "Отгрузки готовой продукции", icon: "chart.line.uptrend.xyaxis", badge: data?.attention.shipments) {
                    onOpenTab(.sales)
                }
            }
            if data?.access.allows("purchases") == true {
                MenuJumpRow(title: "Закупки", subtitle: "Поставки в пути и приёмка", icon: "truck.box", badge: data?.waiting.count) {
                    onOpenTab(.purchases)
                }
            }
            if data?.access.allows("production") == true {
                MenuJumpRow(title: "Производство", subtitle: "План выпуска и задания", icon: "flask", badge: data?.pending.count) {
                    onOpenTab(.production)
                }
            }
            MenuLinkRow(title: "Движение", subtitle: "Приёмка, отгрузка и выпуск", icon: "arrow.left.arrow.right") {
                AnyView(MovementView(data: data ?? fallbackSnapshot))
            }
        }
    }
}

struct MenuCatalogSection: View {
    var onOpenTab: (SectionTab) -> Void
    @EnvironmentObject private var store: Workspace

    var body: some View {
        let data = store.data
        Section("Склад и каталог") {
            if data?.access.allows("materials") == true {
                MenuJumpRow(title: "Склад", subtitle: "Сырьё, остатки и стоимость", icon: "building.2", badge: data?.attention.shortages) {
                    onOpenTab(.materials)
                }
            }
            if data?.access.allows("products") == true {
                MenuJumpRow(title: "Продукция", subtitle: "Готовые изделия и цены", icon: "shippingbox", badge: data?.products?.count) {
                    onOpenTab(.products)
                }
            }
            if data?.access.allows("recipes") == true {
                MenuJumpRow(title: "Рецепты", subtitle: "Состав и выход изделий", icon: "book", badge: data?.recipes?.count) {
                    onOpenTab(.recipes)
                }
            }
            if data?.access.allows("counterparties") == true {
                MenuJumpRow(title: "Контрагенты", subtitle: "Поставщики и покупатели", icon: "person.2", badge: data?.partners?.count) {
                    onOpenTab(.partners)
                }
            }
        }
    }
}

struct MenuTeamSection: View {
    var onOpenTab: (SectionTab) -> Void
    @EnvironmentObject private var store: Workspace

    var body: some View {
        let data = store.data
        Section("Команда") {
            if data?.access.hiddenSections?.contains("chat") != true {
                MenuLinkRow(title: "Чат", subtitle: "Сообщения команды", icon: "bubble.left.and.bubble.right", badge: store.unread) {
                    AnyView(ChatView())
                }
            }
            if data?.access.hiddenSections?.contains("tasks") != true {
                MenuLinkRow(title: "Задачи", subtitle: "Поручения и сроки", icon: "checklist") {
                    AnyView(TasksView())
                }
            }
            if data?.access.hiddenSections?.contains("calendar") != true {
                MenuLinkRow(title: "Календарь", subtitle: "Поставки, выпуск и напоминания", icon: "calendar") {
                    AnyView(CalendarBoard { tab in onOpenTab(tab) })
                }
            }
            if data?.access.role == "admin" {
                MenuLinkRow(title: "Сотрудники", subtitle: "Роли и доступ", icon: "person.crop.rectangle.stack") {
                    AnyView(StaffView())
                }
            }
        }
    }
}

struct MenuManageSection: View {
    @EnvironmentObject private var store: Workspace

    var body: some View {
        let data = store.data
        Section("Аналитика и управление") {
            if data?.access.allows("reports") == true {
                MenuLinkRow(title: "Отчёты", subtitle: "Остатки, продажи и прибыль", icon: "chart.bar") {
                    AnyView(ReportsHub(data: data ?? fallbackSnapshot))
                }
            }
            if canTill(data) {
                MenuLinkRow(title: "История кассы", subtitle: "Чеки выбранного дня", icon: "receipt") {
                    AnyView(TillHistory(currency: data?.currency ?? ""))
                }
            }
            MenuLinkRow(title: "Настройки склада", subtitle: "Компания, валюта и порог", icon: "slider.horizontal.3") {
                AnyView(WarehouseSettings(data: data ?? fallbackSnapshot))
            }
            MenuLinkRow(title: "Профиль", subtitle: store.displayName ?? roleName(data?.access.role), icon: "person.crop.circle") {
                AnyView(AccountPane())
            }
        }
    }
}

struct MenuJumpRow: View {
    let title: String
    let subtitle: String
    let icon: String
    var badge: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MenuRowLabel(title: title, subtitle: subtitle, icon: icon, badge: badge)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu.row.\(title)")
    }
}

struct MenuLinkRow: View {
    let title: String
    let subtitle: String
    let icon: String
    var badge: Int? = nil
    let destination: () -> AnyView

    var body: some View {
        NavigationLink(destination: destination()) {
            MenuRowLabel(title: title, subtitle: subtitle, icon: icon, badge: badge)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu.row.\(title)")
    }
}

struct MenuRowLabel: View {
    let title: String
    let subtitle: String
    let icon: String
    var badge: Int? = nil

    var body: some View {
        HStack(spacing: 12) {
            VectoIconTile(symbol: icon, tint: menuTint(title))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline.weight(.semibold)).foregroundStyle(VectoTheme.ink)
                Text(subtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(VectoTheme.mute)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            if let badge, badge > 0 {
                Text(String(badge))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(VectoTheme.ink)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(VectoTheme.canvasSoft, in: Capsule())
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(VectoTheme.mute)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5).padding(.leading, 66)
        }
        .contentShape(Rectangle())
    }
}

private func menuTint(_ title: String) -> Color {
    switch title {
    case "Касса", "История кассы": return VectoTheme.ok
    case "Заказы", "Продажи": return VectoTheme.info
    case "Закупки": return VectoTheme.warning
    case "Производство": return Color(red: 0.55, green: 0.36, blue: 0.18)
    case "Склад", "Продукция": return VectoTheme.ink
    case "Рецепты": return Color(red: 0.45, green: 0.28, blue: 0.62)
    case "Контрагенты": return Color(red: 0.18, green: 0.42, blue: 0.55)
    case "Чат", "Задачи", "Календарь", "Сотрудники": return VectoTheme.info
    case "Отчёты": return VectoTheme.ok
    default: return VectoTheme.ink
    }
}

struct AccountPane: View {
    @EnvironmentObject private var store: Workspace
    @AppStorage(Workspace.faceIDKey) private var faceID = false
    @AppStorage(Workspace.faceIDTimeoutKey) private var faceIDTimeout = FaceIDLockTimeout.fiveMinutes.rawValue
    @AppStorage("vecto.board") private var layout = 0
    @State private var exit = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "person.fill").font(.title2).foregroundStyle(Color.copper)
                        .frame(width: 52, height: 52).background(Color.copper.opacity(0.13), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.displayName ?? roleName(store.data?.access.role)).font(.headline)
                        Text(store.data?.settings?.companyName ?? "VECTO").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Роль", value: roleName(store.data?.access.role))
                LabeledContent("Синхронизация", value: store.stale ? "Нет связи" : "Подключено")
            }
            Section {
                Picker("Обзор", selection: $layout) {
                    Text("Смена").tag(0)
                    Text("Аналитика").tag(1)
                    Text("Компактный").tag(2)
                }
                Toggle("Face ID", isOn: $faceID)
                FaceIDTimeoutPicker(seconds: $faceIDTimeout, enabled: faceID)
                Text(faceID ? "\(FaceIDLockTimeout.resolved(faceIDTimeout).lockFootnote) Face ID не спрашивается при каждом открытии." : "Сеанс открывается сразу. Face ID можно включить здесь.")
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledContent("Версия", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—") + ")")
            }
            Section {
                Button("Выйти из аккаунта", role: .destructive) { exit = true }
                    .disabled(store.busy)
                    .confirmationDialog("Выйти и удалить местные черновики этого аккаунта?", isPresented: $exit, titleVisibility: .visible) {
                        Button("Выйти", role: .destructive) { Task { await store.logout() } }
                        Button("Отмена", role: .cancel) {}
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Мой профиль")
        .navigationBarTitleDisplayMode(.inline)
    }
}

func roleName(_ role: String?) -> String {
    switch role {
    case "admin": return "Администратор"
    case "storekeeper": return "Кладовщик"
    case "technologist": return "Технолог"
    case "manager": return "Менеджер"
    default: return "Сотрудник"
    }
}

private func canTill(_ data: Workspace.Snapshot?) -> Bool {
    guard let data else { return false }
    return data.access.allows("sales") && data.access.allows("products") && data.access.allows("materials")
}

private var fallbackSnapshot: Workspace.Snapshot {
    storeFallback()
}

private func storeFallback() -> Workspace.Snapshot {
    Workspace.Snapshot(
        access: Access(sections: []),
        stock: [],
        purchases: [],
        production: [],
        products: nil,
        partners: nil,
        settings: nil,
        recipes: nil,
        sales: nil
    )
}
