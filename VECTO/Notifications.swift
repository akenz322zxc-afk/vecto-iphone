import SwiftUI
import UserNotifications

// The lock screen never contains amounts, company names or stale document counts.
enum DailyReminder {
    private static let identifier = "uz.vectoapp.warehouse.daily"
    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
    static func time() async -> Date? {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let trigger = requests.first { $0.identifier == identifier }?.trigger as? UNCalendarNotificationTrigger
        return trigger?.nextTriggerDate()
    }
    static func schedule(at time: Date) async throws -> Bool {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Сводка VECTO"
        content.body = "Откройте приложение, чтобы сверить дела на сегодня."
        content.sound = .default
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return true
    }
}

struct NoticeCenter: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @Binding var size: PresentationDetent
    let open: (SectionTab) -> Void
    @State private var overdue: Int?
    @State private var checking = false

    var body: some View {
        NavigationStack {
            List {
                if store.stale {
                    Section {
                        Label("Нет связи со складом", systemImage: "wifi.slash")
                        Button("Проверить снова") { Task { await store.reconcile() } }
                    }
                } else if let data = store.data {
                    inbox(data)
                }
                if size == .large {
                    ReminderSettings()
                }
            }
            .navigationTitle("Уведомления")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background(Backdrop())
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Настройки", systemImage: "slider.horizontal.3") { size = .large }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task(id: store.pulse) {
                guard let api = store.sessionAPI, store.data?.access.allows("sales") == true else { overdue = nil; return }
                checking = true
                let list = try? await api.orders()
                if !Task.isCancelled {
                    overdue = list?.filter { $0.overdue == true && $0.due > 0 }.count
                    checking = false
                }
            }
            .refreshable { await store.reconcile() }
        }
    }

    @ViewBuilder private func inbox(_ data: Workspace.Snapshot) -> some View {
        let count = data.attention
        Section {
            if count.total == 0 {
                Label("Нет ожидающих операций", systemImage: "checkmark.circle")
            }
            task("В пути", "truck.box", count.transit, .purchases)
            task("Задания в работе", "shippingbox", count.production, .production)
            task("К отгрузке", "arrow.up.right.square", count.shipments, .sales)
            task("Мало или нет сырья", "exclamationmark.triangle", count.shortages, .materials)
            if data.access.allows("sales") {
                NavigationLink { CustomerOrders(data: data).onAppear { size = .large } } label: {
                    HStack {
                        Label("Просроченные заказы", systemImage: "calendar.badge.clock")
                        Spacer()
                        if checking { ProgressView() }
                        else { Text(overdue.map { String($0) } ?? "—").monospacedDigit() }
                    }
                }
            }
            if data.access.hiddenSections?.contains("chat") != true {
                NavigationLink { ChatView().onAppear { size = .large } } label: {
                    HStack {
                        Label("Общий чат", systemImage: "bubble.left.and.bubble.right")
                        Spacer()
                        Text(store.unread.map { String($0) } ?? "—").monospacedDigit()
                    }
                }
            }
        } header: {
            HStack { Text("На контроле"); Spacer(); Text(WarehouseDate.clock(data.refreshed)) }
        }.listRowBackground(Color.primary.opacity(0.035))
    }

    @ViewBuilder private func task(_ title: String, _ icon: String, _ count: Int, _ tab: SectionTab) -> some View {
        if count > 0 {
            Button { open(tab) } label: {
                HStack {
                    Label(title, systemImage: icon)
                    Spacer()
                    Text(String(count)).font(.headline.monospacedDigit())
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ReminderSettings: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var current: Date?
    @State private var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var denied = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        Section {
            if denied {
                Button("Разрешить уведомления в iOS") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            } else {
                DatePicker("Каждый день", selection: $time, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                if current == nil || !Calendar.current.isDate(time, equalTo: current ?? time, toGranularity: .minute) {
                    Button {
                        Task { await save() }
                    } label: {
                        Text(current == nil ? "Включить напоминание" : "Сохранить время")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .frame(height: 36)
                            .background(VectoTheme.ink, in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                } else { Label("Напоминание включено", systemImage: "checkmark.circle") }
            }
            if current != nil {
                Button("Отключить", role: .destructive) {
                    DailyReminder.cancel()
                    current = nil
                    error = ""
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
        } header: { Text("Напоминание на iPhone") } footer: { Text("По местному времени. На заблокированном экране скрыты суммы, названия и остатки.") }
        .disabled(busy)
        .task(id: phase) {
            guard phase == .active, !busy else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            denied = settings.authorizationStatus == .denied
            current = await DailyReminder.time()
            if let current { time = current }
        }
    }

    private func save() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = ""
        do {
            let allowed = try await DailyReminder.schedule(at: time)
            denied = !allowed
            current = await DailyReminder.time()
            if allowed && current == nil { error = "iOS не подтвердила напоминание." }
        } catch { self.error = "Не удалось сохранить время. Проверьте разрешения iPhone." }
    }
}
