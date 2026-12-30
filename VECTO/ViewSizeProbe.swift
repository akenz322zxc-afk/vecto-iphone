import SwiftUI

enum ViewSizeProbe {
    static let menuSheetLimit = 512

    @MainActor
    static func report() -> String {
        var presented = false
        let presentedBinding = Binding(get: { presented }, set: { presented = $0 })
        let menu = MenuSheet(presented: presentedBinding, onOpenTab: { _ in })
        let presenter = MenuPresenter(presented: presentedBinding, safeCover: false, onOpenTab: { _ in })
        let root = MainTabs()
        let crash = CrashReportLaunchSheet(
            report: CrashReport(url: URL(fileURLWithPath: "/tmp/probe.txt"), text: "probe"),
            close: {}
        )
        let release = ReleaseSheet(task: probeTask)
        let lines = [
            "MenuSheet \(MemoryLayout.size(ofValue: menu))",
            "MenuSheet.body \(MemoryLayout.size(ofValue: menu.body))",
            "MenuPresenter \(MemoryLayout.size(ofValue: presenter))",
            "MainTabs \(MemoryLayout.size(ofValue: root))",
            "CrashReportLaunchSheet \(MemoryLayout.size(ofValue: crash))",
            "ReleaseSheet \(MemoryLayout.size(ofValue: release))",
            "Snapshot \(MemoryLayout<Workspace.Snapshot>.size)",
            "LegacyInlineMenu \(MemoryLayout<LegacyInlineMenu>.size)",
            "LegacyInlineMenu.body \(MemoryLayout.size(ofValue: legacyGiantMenuBody(data: probeSnapshot)))",
            "LegacyMainTabsSnapshot \(MemoryLayout<LegacySnapshotHost>.size)"
        ]
        return lines.joined(separator: " | ")
    }

    @MainActor
    static func menuSheetSize() -> Int {
        var presented = false
        let menu = MenuSheet(presented: Binding(get: { presented }, set: { presented = $0 }), onOpenTab: { _ in })
        return MemoryLayout.size(ofValue: menu)
    }

    private static var probeTask: Production {
        let json = Data(#"{"id":1,"name":"Проба","quantity":1,"unit":"кг","status":"pending","date":"2026-12-18T07:00:00Z","ingredients":[]}"#.utf8)
        return try! JSONDecoder().decode(Production.self, from: json)
    }

    private static var probeSnapshot: Workspace.Snapshot {
        Workspace.Snapshot(access: Access(sections: ["sales", "products", "materials", "purchases", "production", "recipes", "counterparties", "reports"]), stock: [], purchases: [], production: [], products: [], partners: [], settings: nil, recipes: [], sales: [])
    }
}

/// Builds the pre-split inline Menu tree so we can measure the giant sheet body type.
@MainActor
private func legacyGiantMenuBody(data: Workspace.Snapshot) -> some View {
    NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(data.settings?.companyName ?? "VECTO").font(.system(size: 22, weight: .semibold))
                        HStack {
                            Text(roleName(data.access.role))
                            Text("На связи")
                        }
                    }
                    Spacer()
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    NavigationLink(destination: TillView(currency: data.currency)) { Label("Касса", systemImage: "creditcard").frame(maxWidth: .infinity).frame(height: 38) }
                    NavigationLink(destination: CustomerOrders(data: data)) { Label("Заказы", systemImage: "doc.text").frame(maxWidth: .infinity).frame(height: 38) }
                    Button {} label: { Label("Склад", systemImage: "building.2").frame(maxWidth: .infinity).frame(height: 38) }
                    NavigationLink(destination: TasksView()) { Label("Задачи", systemImage: "checklist").frame(maxWidth: .infinity).frame(height: 38) }
                }
                legacyGroup("Операции") {
                    NavigationLink(destination: TillView(currency: data.currency)) { Text("Касса") }
                    NavigationLink(destination: CustomerOrders(data: data)) { Text("Заказы") }
                    Button("Продажи") {}
                    Button("Закупки") {}
                    Button("Производство") {}
                    NavigationLink(destination: MovementView(data: data)) { Text("Движение") }
                }
                legacyGroup("Склад и каталог") {
                    Button("Склад") {}
                    Button("Продукция") {}
                    Button("Рецепты") {}
                    Button("Контрагенты") {}
                }
                legacyGroup("Команда") {
                    NavigationLink(destination: ChatView()) { Text("Чат") }
                    NavigationLink(destination: TasksView()) { Text("Задачи") }
                    NavigationLink(destination: CalendarBoard()) { Text("Календарь") }
                    NavigationLink(destination: StaffView()) { Text("Сотрудники") }
                }
                legacyGroup("Аналитика и управление") {
                    NavigationLink(destination: ReportsHub(data: data)) { Text("Отчёты") }
                    NavigationLink(destination: TillHistory(currency: data.currency)) { Text("История кассы") }
                    NavigationLink(destination: WarehouseSettings(data: data)) { Text("Настройки склада") }
                    NavigationLink(destination: AccountPane()) { Text("Профиль") }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .navigationTitle("Меню")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") {} } }
    }
}

@ViewBuilder
private func legacyGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title)
        VStack(spacing: 0) { content() }
    }
}

/// Pre-split stand-in: MainTabs used to store the whole warehouse snapshot by value.
private struct LegacySnapshotHost: View {
    let data: Workspace.Snapshot
    var body: some View { Text(data.settings?.companyName ?? "VECTO") }
}

/// Pre-split stand-in: the Menu sheet used to live on MainTabs and capture the snapshot.
private struct LegacyInlineMenu: View {
    let data: Workspace.Snapshot
    var body: some View { Text(data.settings?.companyName ?? "VECTO") }
}

struct ViewSizeProbeLabel: View {
    var body: some View {
        Text(ViewSizeProbe.report())
            .font(.system(size: 1))
            .opacity(0.02)
            .accessibilityIdentifier("view.sizes")
            .accessibilityLabel(ViewSizeProbe.report())
    }
}
