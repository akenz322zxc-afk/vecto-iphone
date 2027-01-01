import SwiftUI
import UIKit

struct RemovableDocument: Identifiable {
    var id: String { kind + recordId }
    let kind: String
    let recordId: String
    let title: String
    let permission: String
}

@main
@MainActor
struct VectoApp: App {
    @StateObject private var store = Workspace()
    @ObservedObject private var crashes = CrashReporter.shared
    @AppStorage(Workspace.faceIDKey) private var faceID = false
    @State private var attemptedUnlock = false
    @State private var backgroundedAt: Date?
    @State private var hideSensitive = false
    @State private var swipeOpen = SwipeOpenState()
    @Environment(\.scenePhase) private var phase

    init() {
        CrashReporter.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Backdrop()
                Group {
                    if store.data != nil || UITestLaunch.preview {
                        MainTabs()
                            .task { if !store.uiTesting { await store.follow() } }
                            .task { if !store.uiTesting { await store.monitorConnectivity() } }
                            .task {
                                while !Task.isCancelled {
                                    try? await Task.sleep(for: .seconds(45))
                                    if !Task.isCancelled, !store.uiTesting { await store.pollIfDisconnected() }
                                }
                            }
                    } else if store.restoring || (store.busy && store.hasSavedSession && !store.locked) {
                        LaunchSplash(text: "Открываем склад…")
                    } else {
                        SignInView()
                    }
                }
                if hideSensitive {
                    LaunchSplash(text: "VECTO")
                }
                if UITestLaunch.enabled {
                    ViewSizeProbeLabel()
                }
            }
            .environmentObject(store)
            .environment(\.swipeOpenState, swipeOpen)
            .environment(\.locale, Locale(identifier: "ru_RU"))
            .preferredColorScheme(.light)
            .persistentSystemOverlays(.visible)
            .tint(VectoTheme.accent)
            .alert("VECTO", isPresented: Binding(get: { store.alert != nil && store.data != nil }, set: { if !$0 { store.alert = nil } })) {
                Button("Понятно", role: .cancel) {}
            } message: { Text(store.alert ?? "") }
            .overlay(alignment: .bottom) {
                if let toast = store.toast, store.data != nil {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .vectoGlass(Capsule(), interactive: false)
                        .padding(.bottom, 108)
                        .accessibilityIdentifier("release.toast")
                        .allowsHitTesting(false)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.22), value: store.toast)
            .task(id: store.toast) {
                guard store.toast != nil else { return }
                VectoHaptic.success()
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { store.toast = nil }
            }
            .sheet(isPresented: Binding(
                get: { crashes.launchReport != nil && !UITestLaunch.enabled },
                set: { if !$0 { crashes.dismissLaunchReport() } }
            )) {
                if let report = crashes.launchReport {
                    CrashReportLaunchSheet(report: report) { crashes.dismissLaunchReport() }
                }
            }
            .task {
                if UITestLaunch.enabled {
                    store.installUITestDemo()
                } else if UITestLaunch.preview {
                    store.installPreviewSample()
                } else {
                    await store.prepareLaunch()
                    autoUnlock()
                }
            }
            .onChange(of: store.locked) { _, locked in
                if locked { autoUnlock() }
            }
            .onChange(of: phase) { old, next in
                if next == .background {
                    backgroundedAt = Date()
                    hideSensitive = true
                    attemptedUnlock = false
                } else if next == .inactive {
                    hideSensitive = store.data != nil
                } else if next == .active {
                    hideSensitive = false
                    resumeFromBackground(previous: old)
                    autoUnlock()
                }
            }
        }
    }

    private func resumeFromBackground(previous: ScenePhase) {
        // Face ID sheet only moves the scene through inactive. Never treat that as a new lock.
        guard previous != .inactive || backgroundedAt != nil else { return }
        let elapsed = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
        backgroundedAt = nil
        if faceID, store.hasSavedSession, store.data != nil, elapsed >= Workspace.lockTimeout {
            store.lock()
        }
        if store.data == nil, store.hasSavedSession, !faceID {
            Task { await store.restoreSession() }
        } else if faceID, store.locked, store.data == nil {
            autoUnlock()
        }
    }

    private func autoUnlock() {
        guard faceID, !attemptedUnlock, store.locked, !store.busy else { return }
        guard UIApplication.shared.applicationState == .active else {
            attemptedUnlock = false
            return
        }
        attemptedUnlock = true
        Task { await store.unlock() }
    }
}

struct LaunchSplash: View {
    var text: String
    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 16) {
                Image("Mark").resizable().frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text("VECTO").font(.title.bold()).tracking(1.6)
                ProgressView().tint(Color.copper)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

extension Color {
    static let stockOK = VectoTheme.ok
    static let actionInk = Color.white
    static let copper = VectoTheme.accent
}

extension View {
    @ViewBuilder func vectoAction() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent).tint(VectoTheme.accent).foregroundStyle(Color.actionInk)
        } else {
            self.buttonStyle(.borderedProminent).tint(VectoTheme.accent)
        }
        #else
        self.buttonStyle(.borderedProminent).tint(VectoTheme.accent)
        #endif
    }
}

struct SignInView: View {
    @EnvironmentObject private var store: Workspace
    @AppStorage(Workspace.faceIDKey) private var faceID = false
    @State private var company = ""
    @State private var name = ""
    @State private var password = ""
    @State private var code = ""
    @State private var reveal = false
    @Environment(\.scenePhase) private var phase
    @FocusState private var focus: Field?

    private enum Field { case company, name, password, code }

    var body: some View {
        NavigationStack {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 14) {
                        Image("Mark").resizable().frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.copper.opacity(0.35), lineWidth: 0.8))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("VECTO").font(.title.weight(.bold)).tracking(1.8)
                            Text("Склад, касса и команда").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.top, 36)
                    Text(store.locked ? "С возвращением" : "Вход на склад")
                        .font(.largeTitle.weight(.semibold))
                        .tracking(-0.6)
                        .foregroundStyle(VectoTheme.ink)
                    if let message = store.loginError, !message.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(VectoTheme.danger)
                            Text(message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button("Закрыть") { store.loginError = nil }.font(.caption.weight(.semibold))
                        }
                        .padding(14)
                        .background(VectoTheme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    if store.locked {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Сеанс сохранён на этом iPhone. Подтвердите Face ID, чтобы открыть склад.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            if faceID {
                                HoneyButton(title: "Открыть с Face ID", icon: "faceid", busy: store.busy) {
                                    Task { await store.unlock() }
                                }
                            }
                            Button("Войти заново") { Task { await store.logout() } }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.panel()
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            if store.challenge == nil {
                                ChainGlassField(title: "Код компании", hint: "Если есть", text: $company,
                                                focus: $focus, equals: .company, submit: .next) { focus = .name }
                                ChainGlassField(title: "Логин", text: $name, focus: $focus, equals: .name, submit: .next) { focus = .password }
                                    .textContentType(.username)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Пароль").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    HStack {
                                        Group {
                                            if reveal { TextField("Пароль", text: $password) }
                                            else { SecureField("Пароль", text: $password) }
                                        }
                                        .textContentType(.password)
                                        .focused($focus, equals: .password)
                                        .submitLabel(.go)
                                        .onSubmit { submitLogin() }
                                        Button {
                                            reveal.toggle()
                                        } label: {
                                            Image(systemName: reveal ? "eye.slash" : "eye")
                                                .foregroundStyle(.secondary)
                                                .frame(width: 36, height: 36)
                                        }.buttonStyle(PressableStyle())
                                        .accessibilityLabel(reveal ? "Скрыть пароль" : "Показать пароль")
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 46)
                                    .vectoGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
                                }
                            } else {
                                Text("Введите код из приложения-аутентификатора")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                ChainGlassField(title: "Код подтверждения", text: $code, keyboard: .numberPad,
                                                focus: $focus, equals: .code, submit: .go) { submitLogin() }
                                    .textContentType(.oneTimeCode)
                            }
                        }
                        .textInputAutocapitalization(.never).autocorrectionDisabled().panel()
                        HoneyButton(title: store.busy ? "Входим…" : "Войти", icon: "arrow.right", busy: store.busy) {
                            submitLogin()
                        }
                        .disabled(store.busy || (store.challenge == nil ? name.isEmpty || password.isEmpty : code.isEmpty))
                        if faceID && store.hasSavedSession {
                            Button {
                                Task { await store.unlock() }
                            } label: {
                                Label("Войти с Face ID", systemImage: "faceid")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(PressableStyle()).foregroundStyle(Color.copper)
                        }
                        if store.challenge != nil { Button("Назад ко входу") { store.lock() } }
                    }
                    Label("sklad.vectoapp.uz", systemImage: "lock.shield").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .vectoKeyboardChrome()
        }
        .onChange(of: phase) { _, next in
            if next == .background { password = ""; code = "" }
        }
        .onAppear {
            if store.challenge != nil { focus = .code }
        }
        .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func submitLogin() {
        guard !store.busy else { return }
        if store.challenge == nil {
            guard !name.isEmpty, !password.isEmpty else { return }
        } else if code.isEmpty {
            return
        }
        let secret = password
        let answer = code
        password = ""
        code = ""
        focus = nil
        Keyboard.dismiss()
        Task { await store.login(name: name, password: secret, company: company, code: answer) }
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
    var filledIcon: String { icon + ".fill" }
}

private enum Filter: String, CaseIterable {
    case all = "Все", open = "В работе", finished = "Готово"
}

private enum StockScope: String, CaseIterable {
    case all, inStock, low, empty, attention
}

private enum DockInk {
    static let active = Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255) // #111111
    static let idle = Color(red: 74 / 255, green: 69 / 255, blue: 63 / 255) // #4A453F
    static let pill = Color.black.opacity(0.085)
}

private struct DockCapsuleGlass: ViewModifier {
    var glassID: String
    var namespace: Namespace.ID
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        if opaque {
            content
                .background(Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(VectoTheme.line, lineWidth: 0.5).allowsHitTesting(false))
        } else {
            liquid(content)
        }
    }

    @ViewBuilder private func liquid(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
                .glassEffectID(glassID, in: namespace)
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.58), lineWidth: 0.5).allowsHitTesting(false))
                .shadow(color: Color.black.opacity(0.10), radius: 16, y: 6)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.white.opacity(0.42))
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.92), lineWidth: 0.6).allowsHitTesting(false))
            .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5).allowsHitTesting(false))
            .shadow(color: Color.black.opacity(0.10), radius: 16, y: 6)
    }
}

private struct WarehouseDock: View {
    let tabs: [SectionTab]
    let selected: SectionTab
    let purchases: Int
    let jobs: Int
    let offersActions: Bool
    let menuActive: Bool
    @ObservedObject var chrome: DockChromeState
    let choose: (SectionTab) -> Void
    let create: () -> Void
    let more: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @GestureState private var touch: CGFloat?
    @Namespace private var glassNS
    @Namespace private var pillNS
    @State private var bounceTick: [String: Int] = [:]

    private var compact: Bool { chrome.compact }
    private var dockHeight: CGFloat { compact ? VectoTheme.dockCompactHeight : VectoTheme.dockExpandedHeight }
    private var iconSide: CGFloat { compact ? 18 : 22 }
    private var actionHit: CGFloat { compact ? 36 : 46 }
    private var rowSpacing: CGFloat { compact ? 8 : 10 }
    private var selectedIndex: Int { tabs.firstIndex(of: selected) ?? 0 }
    private var tabSlide: Animation { .spring(response: 0.28, dampingFraction: 0.84, blendDuration: 0.1) }
    private var pillFade: Animation { .easeOut(duration: 0.18) }
    private var shrinkSpring: Animation { .interactiveSpring(response: 0.30, dampingFraction: 0.86, blendDuration: 0.12) }

    var body: some View {
        controls
        .buttonStyle(PressableStyle())
        .frame(maxWidth: 540)
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.top, compact ? 6 : 8)
        .padding(.bottom, 4)
        .animation(reduced ? nil : shrinkSpring, value: compact)
        .sensoryFeedback(.selection, trigger: selectedIndex)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(compact ? "dock.compact" : "dock.expanded")
        .accessibilityValue(compact ? "compact" : "expanded")
        .onChange(of: selected) { _, tab in
            bounceTick[tab.rawValue, default: 0] += 1
        }
    }

    private var controls: some View {
        GlassCluster(spacing: rowSpacing) {
            HStack(alignment: .center, spacing: rowSpacing) {
                GeometryReader { frame in
                    let span = frame.size.width.isFinite ? max(frame.size.width, 0) : 0
                    let width = span / CGFloat(max(tabs.count, 1))
                    HStack(spacing: 0) {
                        ForEach(tabs, id: \.self) { tab in
                            item(tab)
                                .frame(maxWidth: .infinity)
                                .background {
                                    if tab == selected && !menuActive {
                                        selectionPill
                                            .padding(.horizontal, 3)
                                            .padding(.vertical, compact ? 3 : 4)
                                            .matchedGeometryEffect(id: "dock.selection", in: pillNS)
                                            .accessibilityIdentifier("dock.pill")
                                    }
                                }
                        }
                    }
                    .coordinateSpace(name: "tabs")
                    .animation(reduced || touch != nil ? nil : tabSlide, value: selectedIndex)
                    .animation(reduced ? nil : pillFade, value: menuActive)
                    .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named("tabs"))
                        .updating($touch) { event, value, _ in
                            if !reduced && abs(event.translation.width) > abs(event.translation.height) { value = event.location.x }
                        }
                        .onEnded { event in
                            guard width > 0, abs(event.translation.width) > abs(event.translation.height),
                                  abs(event.translation.height) < 48 else { return }
                            let target = min(tabs.count - 1, max(0, Int(event.location.x / width)))
                            if tabs.indices.contains(target), tabs[target] != selected { choose(tabs[target]) }
                        })
                }
                .frame(height: dockHeight)
                .padding(.horizontal, 4)
                .modifier(DockCapsuleGlass(glassID: "dock.tabs", namespace: glassNS))

                actionPill
            }
        }
        .frame(height: dockHeight)
    }

    private var selectionPill: some View {
        Capsule()
            .fill(DockInk.pill)
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.70), Color.white.opacity(0.16)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.6
                )
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(Color.white.opacity(0.38))
                    .frame(height: 1)
                    .padding(.horizontal, 12)
                    .padding(.top, 1.5)
            }
    }

    private var actionPill: some View {
        HStack(spacing: 0) {
            if offersActions {
                Button {
                    create()
                } label: {
                    Image(systemName: "plus")
                        .font(compact ? .body.weight(.semibold) : .headline.weight(.semibold))
                        .foregroundStyle(DockInk.active)
                        .frame(width: actionHit, height: dockHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DockPressStyle())
                .accessibilityLabel("Быстрые действия")
                .accessibilityIdentifier("dock.create")

                Rectangle()
                    .fill(Color.black.opacity(0.10))
                    .frame(width: 1, height: compact ? 16 : 22)
                    .allowsHitTesting(false)
            }
            Button {
                more()
            } label: {
                Image(systemName: menuActive ? "square.grid.3x3.fill" : "square.grid.3x3")
                    .font(compact ? .body.weight(.semibold) : .headline.weight(.semibold))
                    .foregroundStyle(DockInk.active)
                    .frame(width: actionHit, height: dockHeight)
                    .background {
                        selectionPill
                            .padding(.horizontal, 4)
                            .padding(.vertical, compact ? 4 : 5)
                            .opacity(menuActive ? 1 : 0)
                            .animation(reduced ? nil : pillFade, value: menuActive)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(DockPressStyle())
            .accessibilityLabel("Меню")
            .accessibilityIdentifier("dock.menu")
            .accessibilityAddTraits(menuActive ? .isSelected : [])
        }
        .frame(height: dockHeight)
        .modifier(DockCapsuleGlass(glassID: "dock.actions", namespace: glassNS))
    }

    private func item(_ tab: SectionTab) -> some View {
        let count = tab == .purchases ? purchases : tab == .production ? jobs : 0
        let active = tab == selected && !menuActive
        let showLabel = !compact && !type.isAccessibilitySize
        return Button { if touch == nil { choose(tab) } } label: {
            VStack(spacing: compact ? 0 : 2) {
                Image(systemName: active ? tab.filledIcon : tab.icon)
                    .font(compact ? .body : .title3)
                    .symbolEffect(.bounce, value: reduced ? 0 : (bounceTick[tab.rawValue] ?? 0))
                    .frame(width: iconSide, height: compact ? 18 : 20)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count > 99 ? "99+" : String(count))
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(DockInk.active, in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
                                .fixedSize()
                                .offset(x: 11, y: compact ? -6 : -7)
                        }
                    }
                Text(tab == .production ? "Выпуск" : tab.rawValue)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity)
                    .opacity(showLabel ? 1 : 0)
                    .frame(height: showLabel ? 13 : 0)
                    .clipped()
                    .accessibilityHidden(!showLabel)
            }
            .foregroundStyle(active ? DockInk.active : DockInk.idle)
            .frame(maxWidth: .infinity)
            .frame(height: dockHeight)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(tab == .production ? "Выпуск" : tab.rawValue)
        .accessibilityIdentifier("dock.tab.\(tab.rawValue)")
        .accessibilityValue(count > 0 ? String(count) : "")
        .accessibilityAddTraits(tab == selected ? .isSelected : [])
    }
}

struct MainTabs: View {
    @EnvironmentObject private var store: Workspace
    private var data: Workspace.Snapshot {
        store.data ?? Workspace.Snapshot(access: Access(sections: []), stock: [], purchases: [], production: [], products: nil, partners: nil, settings: nil, recipes: nil, sales: nil)
    }
    @State private var selected = UITestLaunch.preview ? UITestLaunch.previewTab : SectionTab.overview
    @State private var queuedCreation: NewRecord?
    @State private var creation: NewRecord?
    @State private var profile = false
    @State private var editing: Material?
    @State private var bulkPurchase = false
    @State private var queuedBulk = false
    @State private var bulkSale = false
    @State private var queuedSale = false
    @State private var bulkProduction = false
    @State private var queuedProduction = false
    @State private var removing: RemovableDocument?
    @State private var summaryOpen = true
    @State private var produceRecipe: Recipe?
    @AppStorage("vecto.board") private var layout = 0
    @AppStorage("vecto.viewMode") private var viewMode = VectoViewMode.cards.rawValue
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var actions = false
    @State private var notices = false
    @State private var noticeSize: PresentationDetent = .height(366)
    @State private var menu = false
    @State private var filter = Filter.all
    @State private var filterPinned = false
    @State private var listScrolled = false
    @State private var query = ""
    @State private var job: Production?
    @State private var order: Purchase?
    @State private var shipment: ShipmentPlan?
    @State private var overviewGroup = 0
    @State private var stockScope = StockScope.all
    @State private var lastPrimary = SectionTab.overview
    @State private var weighingRow: Material?
    @State private var stockEditTick = 0
    @State private var deleteTick = 0
    @State private var dateGroupBulk = DateGroupBulkCommand.idle
    @State private var dateGroupsExpandedAll = false
    @State private var showOrders = false
    @StateObject private var dockChrome = DockChromeState()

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

    private func open(_ tab: SectionTab, _ scope: Filter? = nil) {
        CrashReporter.shared.breadcrumb("tab.\(tab.rawValue)")
        actions = false
        if menu { CrashReporter.shared.breadcrumb("menu.close") }
        menu = false
        query = ""
        dockChrome.setCompact(false)
        selected = tabs.contains(tab) ? tab : .overview
        if primary.contains(selected) { lastPrimary = selected }
        if tab == .materials || tab == .products {
            filter = .all
            filterPinned = false
            stockScope = scope == .open ? .attention : .all
        } else if let scope {
            filter = scope
            filterPinned = true
            stockScope = .all
        } else {
            filterPinned = false
            filter = defaultFilter(for: selected)
            stockScope = .all
        }
    }

    private func defaultFilter(for tab: SectionTab) -> Filter {
        RegisterDefaults.scope(activeCount: activeCount(for: tab)) == .open ? .open : .all
    }

    private func activeCount(for tab: SectionTab) -> Int {
        switch tab {
        case .purchases: return data.waiting.count
        case .production: return data.pending.count
        case .sales: return data.attention.shipments
        default: return 0
        }
    }

    private func refreshSmartFilter() {
        guard !filterPinned else { return }
        filter = defaultFilter(for: selected)
    }

    private var menuSheetPresented: Binding<Bool> {
        Binding(
            get: { menu && !CrashReporter.shared.useSafeMenuPresentation },
            set: { next in
                if !next, menu { CrashReporter.shared.breadcrumb("menu.close") }
                menu = next
            }
        )
    }

    private var menuCoverPresented: Binding<Bool> {
        Binding(
            get: { menu && CrashReporter.shared.useSafeMenuPresentation },
            set: { next in
                if !next, menu { CrashReporter.shared.breadcrumb("menu.close") }
                menu = next
            }
        )
    }

    private var primary: [SectionTab] {
        tabs.filter { [.overview, .materials, .purchases, .production].contains($0) }
    }

    private var offersActions: Bool {
        !store.drafts.isEmpty || canCreate(.purchase) || canCreate(.production) || canCreate(.sale) || tabs.contains(.purchases)
            || (tabs.contains(.production) && tabs.contains(.materials))
    }

    var body: some View {
        retainedTabs
        .safeAreaInset(edge: .bottom, spacing: 0) {
            WarehouseDock(
                tabs: primary,
                selected: primary.contains(selected) ? selected : lastPrimary,
                purchases: data.waiting.count,
                jobs: data.pending.count,
                offersActions: offersActions,
                menuActive: menu || !primary.contains(selected),
                chrome: dockChrome,
                choose: { open($0) },
                create: {
                    CrashReporter.shared.breadcrumb("sheet.actions")
                    actions = true
                },
                more: {
                    CrashReporter.shared.breadcrumb("menu.open")
                    menu = true
                }
            )
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: menuSheetPresented) {
            MenuSheet(presented: $menu, onOpenTab: { open($0) })
                .presentationDetents([.large])
                .vectoSheetChrome()
        }
        .fullScreenCover(isPresented: menuCoverPresented) {
            MenuSheet(presented: $menu, onOpenTab: { open($0) })
        }
        .sheet(isPresented: $actions, onDismiss: dismissActionSheet) { shortcuts }
        .sheet(item: $creation) { kind in
            CreateDocument(kind: kind, startWithList: false, recipeName: produceRecipe?.name)
                .vectoSheetChrome()
        }
        .sheet(isPresented: $bulkPurchase) {
            CreateDocument(kind: .purchase, startWithList: true)
                .vectoSheetChrome()
        }
        .sheet(isPresented: $bulkSale) {
            BulkSaleSheet().vectoSheetChrome()
        }
        .sheet(isPresented: $bulkProduction) {
            BulkProductionSheet().vectoSheetChrome()
        }
        .sheet(item: $job) { row in
            ReleaseSheet(task: row).vectoSheetChrome()
        }
        .sheet(isPresented: $profile) {
            NavigationStack {
                AccountPane().toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Готово") { profile = false } }
                }
            }.presentationDetents([.height(460), .large]).vectoSheetChrome()
        }
        .sheet(item: $editing) { row in
            StockEditor(row: row, product: selected == .products)
                .presentationDetents([.large]).vectoSheetChrome()
        }
        .sheet(item: $weighingRow, onDismiss: { stockEditTick += 1 }) { row in
            InlineStockEditor(current: row, items: selected == .products ? (data.products ?? [row]) : data.stock, product: selected == .products, data: data)
        }
        .sheet(isPresented: $notices) {
            NoticeCenter(size: $noticeSize) { section in
                notices = false
                open(section, .open)
            }.presentationDetents([.height(366), .large], selection: $noticeSize).vectoSheetChrome()
        }
        .task(id: store.chatPulse) { await store.refreshUnread() }
        .tint(VectoTheme.accent)
        .sensoryFeedback(.success, trigger: stockEditTick)
        .sensoryFeedback(.warning, trigger: deleteTick)
        .onChange(of: tabs) { _, available in
            if !available.contains(selected) { editing = nil; open(.overview) }
            if !available.contains(.purchases) { order = nil }
            if !available.contains(.sales) || !available.contains(.products) { shipment = nil }
            if !available.contains(.production) || !available.contains(.materials) { job = nil }
        }
    }

    private func primaryBulkTitle(for section: SectionTab) -> String? {
        switch section {
        case .purchases:
            return data.access.allows("purchases") && !data.waiting.isEmpty ? "Принять все" : nil
        case .production:
            return data.access.allows("materials") && !data.pending.isEmpty ? "Выпустить готовые" : nil
        case .sales:
            return data.access.allows("sales") && data.products != nil && data.sales?.contains(where: { !$0.shipped }) == true ? "Отгрузить все" : nil
        default:
            return nil
        }
    }

    private func primaryBulkIcon(for section: SectionTab) -> String? {
        switch section {
        case .purchases: return "checkmark"
        case .production: return "flask"
        case .sales: return "truck.box"
        default: return nil
        }
    }

    private func runPrimaryBulk(for section: SectionTab) {
        switch section {
        case .purchases:
            Task { await store.receiveAll(data.waiting) }
        case .production:
            Task { await releaseReadyJobs() }
        case .sales:
            if let products = data.products {
                Task { await store.shipAll(data.sales ?? [], products: products) }
            }
        default:
            break
        }
    }

    private func releaseReadyJobs() async {
        for job in data.pending {
            guard let plan = try? ReleasePlan(task: job, amount: job.quantity, day: Date(), materials: data.stock) else { continue }
            await store.issue(plan)
            if store.stale { break }
        }
    }

    private var retainedTabs: some View {
        tabHost
        .environment(\.vectoDockChrome, dockChrome)
        .vectoDynamicTypeCap()
    }

    @ViewBuilder private var tabHost: some View {
        ZStack {
            ForEach(primary, id: \.self) { tab in
                if tabIsShowing(tab) {
                    tabPage(tab)
                }
            }
        }
        .transaction { $0.animation = nil }
    }

    private func tabIsShowing(_ tab: SectionTab) -> Bool {
        if primary.contains(selected) { return selected == tab }
        return tab == lastPrimary
    }

    private func tabPage(_ tab: SectionTab) -> some View {
        NavigationStack {
            pageRoot(for: visibleSection(on: tab))
        }
    }

    private func visibleSection(on tab: SectionTab) -> SectionTab {
        if selected == tab { return tab }
        if !primary.contains(selected), tab == lastPrimary { return selected }
        return tab
    }

    private var page: some View {
        NavigationStack {
            pageRoot(for: selected)
        }
    }

    private func pageRoot(for section: SectionTab) -> some View {
        pagePresented(for: section)
            .navigationTitle(pageTitle(for: section))
            .navigationBarTitleDisplayMode(.large)
            .modifier(NativeSubtitle(text: pageSubtitle(for: section)))
            .toolbarBackground(.automatic, for: .navigationBar)
            .enableInteractivePop()
            .toolbar { pageToolbar }
            .navigationDestination(isPresented: $showOrders) {
                CustomerOrders(data: data)
            }
            .onAppear { settlePreviewRoute() }
    }

    private func pagePresented(for section: SectionTab) -> some View {
        pageDialogs(for: section)
    }

    private func pageDialogs(for section: SectionTab) -> some View {
        pageCanvas(for: section)
            .confirmationDialog("Удалить запись?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { item in
                Button("Удалить", role: .destructive) {
                    deleteTick += 1
                    Task { await store.removeDocument(kind: item.kind, id: item.recordId, permission: item.permission) }
                }
                .accessibilityIdentifier("dialog.delete")
                Button("Отмена", role: .cancel) {}
                .accessibilityIdentifier("dialog.cancel")
            } message: { item in
                Text("«\(item.title)» будет удалена.")
            }
            .confirmationDialog("Отгрузить продукцию?", isPresented: Binding(
                get: { shipment != nil }, set: { if !$0 { shipment = nil } }
            ), titleVisibility: .visible, presenting: shipment) { plan in
                Button("Отгрузить \(plan.sale.quantity.display) \(plan.sale.unit ?? "")") {
                    Task { await store.ship(plan) }
                }
                Button("Отмена", role: .cancel) {}
            } message: { plan in
                Text(shipmentDialogMessage(plan))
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
                Text(receiveDialogMessage(row))
            }
    }

    private func pageCanvas(for section: SectionTab) -> some View {
        VStack(spacing: 0) {
            staleBanner
            pageScroll(for: section)
        }
        .background(Backdrop())
        .modifier(RegisterPinnedBar(enabled: showsPinnedFilters(for: section)) {
            pinnedRegisterChrome(for: section)
        })
    }

    private func showsPinnedFilters(for section: SectionTab) -> Bool {
        switch section {
        case .materials, .products, .purchases, .production, .sales: return true
        default: return false
        }
    }

    @ViewBuilder private func pinnedRegisterChrome(for section: SectionTab) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if section == .materials || section == .products {
                stockFilters
                if showingTable && listScrolled {
                    stockColumnHeader(product: section == .products)
                }
            } else if section == .purchases || section == .production || section == .sales {
                SegmentedTrack(options: filterOptions, value: Binding(
                    get: { filter },
                    set: { filter = $0; filterPinned = true }
                ))
            }
        }
        .padding(.horizontal, VectoTheme.pageInset)
        .padding(.vertical, 6)
    }

    private func stockColumnHeader(product: Bool) -> some View {
        let currency = Decimal.displayCurrency(data.currency)
        return HStack {
            Text(product ? "ПРОДУКЦИЯ" : "МАТЕРИАЛ")
            Spacer()
            Text("ОСТАТОК").frame(width: VectoTableMetrics.stockQty, alignment: .trailing)
            Text(currency.isEmpty ? "СУММА" : "СУММА, \(currency)")
                .frame(width: VectoTableMetrics.stockSum, alignment: .trailing)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.trailing, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("warehouse.columns")
    }

    @ViewBuilder private var staleBanner: some View {
        if store.stale {
            Button { Task { await store.refresh() } } label: {
                Label("Нет свежих данных · повторить", systemImage: "wifi.slash")
                    .font(.footnote.bold()).padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder private func pageScroll(for section: SectionTab) -> some View {
        Group {
            if section == .recipes || section == .partners {
                register(for: section)
            } else {
                List {
                    pageScrollBody(for: section)
                }
                .vectoInsetList()
                .vectoKeyboardChrome()
                .vectoTrackListScroll($listScrolled)
            }
        }
        .refreshable { await store.refresh() }
        .onAppear { refreshSmartFilter() }
        .onChange(of: selected) { _, _ in
            listScrolled = false
            refreshSmartFilter()
        }
        .onChange(of: data.waiting.count) { _, _ in refreshSmartFilter() }
        .onChange(of: data.pending.count) { _, _ in refreshSmartFilter() }
        .onChange(of: data.attention.shipments) { _, _ in refreshSmartFilter() }
    }

    @ViewBuilder private func pageScrollBody(for section: SectionTab) -> some View {
        if section == .overview {
            overview
        } else {
            Section {
                registerControls
                    .vectoClearListRow()
            }
            register(for: section)
        }
    }

    private var listOverflowActions: [ListOverflowAction] {
        var items: [ListOverflowAction] = []
        if let title = bulkActionTitle, let action = bulkAction {
            items.append(ListOverflowAction(id: "bulk", title: title, icon: "square.stack.3d.up", run: action))
        }
        if selected == .purchases, data.access.allows("purchases"), !data.waiting.isEmpty {
            items.append(ListOverflowAction(id: "receive-all", title: "Принять все", icon: "checkmark", disabled: store.busy || store.stale) {
                Task { await store.receiveAll(data.waiting) }
            })
        }
        if selected == .production, data.access.allows("materials"), !data.pending.isEmpty {
            items.append(ListOverflowAction(id: "release-ready", title: "Выпустить готовые", icon: "flask", disabled: store.busy || store.stale) {
                Task { await releaseReadyJobs() }
            })
        }
        if selected == .sales {
            items.append(ListOverflowAction(id: "orders", title: "Заказы покупателей", icon: "doc.text") {
                showOrders = true
            })
            if data.access.allows("sales"), let products = data.products,
               data.sales?.contains(where: { !$0.shipped }) == true {
                items.append(ListOverflowAction(id: "ship-all", title: "Отгрузить все", icon: "truck.box", disabled: store.busy || store.stale) {
                    Task { await store.shipAll(data.sales ?? [], products: products) }
                })
            }
        }
        if selected == .purchases || selected == .production || selected == .sales {
            items.append(ListOverflowAction(
                id: "toggle-groups",
                title: dateGroupsExpandedAll ? "Свернуть все" : "Развернуть все",
                icon: dateGroupsExpandedAll ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
            ) {
                dateGroupBulk = dateGroupsExpandedAll ? .collapse : .expand
                dateGroupsExpandedAll.toggle()
            })
        }
        return items
    }

    @ToolbarContentBuilder private var pageToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { open(.overview) } label: {
                Image("Mark").resizable().frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 9))
            }.accessibilityLabel("Обзор склада")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if store.busy {
                ProgressView()
                    .accessibilityLabel("Сохраняем")
            }
            Button {
                CrashReporter.shared.breadcrumb("sheet.notices")
                noticeSize = .height(366)
                notices = true
            } label: {
                Image(systemName: "bell")
                    .overlay(alignment: .topTrailing) {
                        if !store.stale && (data.attention.total > 0 || (store.unread ?? 0) > 0) {
                            Circle().fill(Color.red).frame(width: 8, height: 8).offset(x: 2, y: -2)
                        }
                    }
            }
            .accessibilityLabel("Уведомления")
            Button("Мой профиль", systemImage: "person.crop.circle") {
                CrashReporter.shared.breadcrumb("sheet.profile")
                profile = true
            }
        }
    }

    private var pageToolbarTrailing: some View {
        GlassCluster(spacing: 8) {
            HStack(spacing: 10) {
                if store.busy { ProgressView() }
                Button {
                    CrashReporter.shared.breadcrumb("sheet.notices")
                    noticeSize = .height(366)
                    notices = true
                } label: {
                    Image(systemName: "bell")
                        .overlay(alignment: .topTrailing) {
                            if !store.stale && (data.attention.total > 0 || (store.unread ?? 0) > 0) {
                                Circle().fill(Color.copper).frame(width: 9, height: 9).offset(x: 2, y: -2)
                            }
                        }
                }.accessibilityLabel("Уведомления")
                Button("Мой профиль", systemImage: "person.crop.circle.fill") {
                    CrashReporter.shared.breadcrumb("sheet.profile")
                    profile = true
                }
            }
        }
    }

    private func dismissActionSheet() {
        if queuedBulk { queuedBulk = false; bulkPurchase = true }
        else if queuedSale { queuedSale = false; bulkSale = true }
        else if queuedProduction { queuedProduction = false; bulkProduction = true }
        else if let next = queuedCreation { queuedCreation = nil; creation = next }
    }

    private func shipmentDialogMessage(_ plan: ShipmentPlan) -> String {
        let row = plan.sale
        return "\(row.productName) · \(customer(row))\nСумма \(money(row.price.map { $0 * row.quantity }))\nОстаток \(plan.available.display) → \(plan.remaining.display) \(row.unit ?? "")"
    }

    private func receiveDialogMessage(_ row: Purchase) -> String {
        "\(row.materialName) · \(data.supplier(row))\nЗаказ от \(WarehouseDate.label(row.date))\nСумма \(money(row.amount))"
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
                            }.buttonStyle(PressableStyle()).disabled(store.busy)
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
                if canCreate(.purchase) {
                    Button {
                        queuedBulk = true
                        actions = false
                    } label: {
                        HStack(spacing: 12) {
                            SectionGlyph(symbol: "cart.badge.plus")
                            Text("Заказ сырья списком").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.panel()
                    }.buttonStyle(PressableStyle()).disabled(store.busy)
                }
                if canCreate(.sale) {
                    Button {
                        queuedSale = true
                        actions = false
                    } label: {
                        HStack(spacing: 12) {
                            SectionGlyph(symbol: "cart")
                            Text("Продажа списком").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.panel()
                    }.buttonStyle(PressableStyle()).disabled(store.busy)
                }
                if canCreate(.production) {
                    Button {
                        queuedProduction = true
                        actions = false
                    } label: {
                        HStack(spacing: 12) {
                            SectionGlyph(symbol: "flask")
                            Text("Массовое производство").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.panel()
                    }.buttonStyle(PressableStyle()).disabled(store.busy)
                }
                if tabs.contains(.purchases) { tile(.purchases, "Принять поставку", data.waiting.count, .open) }
                if tabs.contains(.production) && tabs.contains(.materials) {
                    tile(.production, "Выпустить продукцию", data.pending.count, .open)
                }
                }.padding()
            }.scrollDismissesKeyboard(.interactively)
            .navigationTitle("Быстрые действия")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") { actions = false }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .enableInteractivePop()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.presentationDetents([.height(520), .large]).vectoSheetChrome()
    }

    @ViewBuilder private var overview: some View {
        overviewHeader
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        CompactSummaryToggle(expanded: $summaryOpen)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
        if summaryOpen {
            if layout == 1 && tabs.contains(.materials) {
                analytics
            } else if layout == 2 {
                compactBoard
            } else if tabs.contains(.materials) {
                InventorySummary(data: data, show: { open(.materials) }, shortage: { open(.materials, .open) })
            }
            overviewKpis
        }
        if layout != 2 {
            SegmentedTrack(options: [(0, "Сейчас"), (1, "Операции"), (2, "Склад")], value: $overviewGroup)
            if overviewGroup == 0 { attentionBoard }
            else if overviewGroup == 1 { operationsBoard }
            else { stockBoard }
        }
        if store.draftReadFailed {
            Button { Task { await store.refresh() } } label: {
                Label("Повторить загрузку черновиков", systemImage: "exclamationmark.triangle")
            }
        }
        if !store.drafts.isEmpty {
            Button { actions = true } label: {
                HStack {
                    Label("Черновики · \(String(store.drafts.count))", systemImage: "doc.on.doc")
                    Spacer()
                    Text(store.drafts.contains(where: \.uncertain) ? "Сверить" : "Открыть")
                    Image(systemName: "chevron.right")
                }.font(.subheadline.bold()).frame(minHeight: 44)
            }
        }
        if layout != 2 && !data.pending.isEmpty {
            overviewPending
        }
        if layout != 2 && tabs.contains(.products) { tile(.products, "Готовая продукция", data.products?.count, .all) }
        if tabs.count == 1 { Text("Нет доступных разделов. Уточните доступ у администратора.").panel() }
    }

    private var overviewHeader: some View {
        HStack(spacing: 8) {
            companyStatusPill
            Spacer(minLength: 8)
            ActionPill(title: "Склад", icon: "building.2") { open(.materials) }
        }
    }

    private var companyStatusPill: some View {
        HStack(spacing: 6) {
            Text(data.settings?.companyName ?? "VECTO")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Image(systemName: store.stale ? "wifi.slash" : "checkmark.circle.fill")
                .foregroundStyle(store.stale ? Color.copper : Color.stockOK)
            Text(WarehouseDate.clock(data.refreshed))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .vectoGlass(Capsule())
    }

    private var overviewPending: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Производство").font(.headline)
                Spacer()
                Button("Все задания") { open(.production) }.font(.subheadline.weight(.medium))
            }
            ProductionTable(items: Array(data.pending.prefix(4)),
                            canRelease: data.access.allows("materials") && !store.busy && !store.stale,
                            release: { job = $0 })
        }
    }

    private var overviewKpis: some View {
        let valuation = InventoryValuation(stock: data.stock, lots: data.stockLots, supplier: nil)
        let transitSum = data.waiting.compactMap(\.amount).reduce(Decimal.zero, +)
        return VStack(alignment: .leading, spacing: 10) {
            if let total = valuation.total {
                kpi("Стоимость склада", total.money(data.currency),
                    valuation.unpriced > 0 ? "По текущим ценам · Без цены: \(valuation.unpriced)" : "По текущим ценам",
                    hero: true) { open(.materials) }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                kpi("На складе", "\(data.stock.count)", data.products.map { "Каталог · продукция \($0.count)" } ?? "Каталог материалов") { open(.materials) }
                if tabs.contains(.partners) {
                    kpi("Контрагентов", "\(data.partners?.count ?? 0)", "Поставщики и покупатели") { open(.partners) }
                } else if tabs.contains(.products) {
                    kpi("Продукция", "\(data.products?.count ?? 0)", "Готовая продукция") { open(.products) }
                }
                if tabs.contains(.purchases) {
                    kpi("Закупки в пути", "\(data.waiting.count)",
                        data.waiting.isEmpty ? "Ожидают приёмки" : "На \(transitSum.money(data.currency))") { open(.purchases, .open) }
                }
                if tabs.contains(.materials) {
                    kpi("Мало и нет", "\(data.attention.shortages)",
                        data.attention.shortages == 0 ? "Все остатки в норме" : "Ниже нормы или нет запаса",
                        warn: data.attention.shortages > 0) { open(.materials, .open) }
                }
            }
        }
    }

    private func kpi(_ title: String, _ value: String, _ note: String, warn: Bool = false, hero: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.2)))
                }
                Text(value).font(hero ? .title.weight(.semibold).monospacedDigit() : .title2.weight(.semibold).monospacedDigit()).foregroundStyle(warn ? VectoTheme.warning : VectoTheme.accent)
                    .minimumScaleFactor(0.7).lineLimit(1)
                Spacer(minLength: 4)
                Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, minHeight: hero ? 88 : 96, maxHeight: .infinity, alignment: .topLeading)
            .glassCard()
        }.buttonStyle(PressableStyle())
    }

    private var attentionBoard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Требует внимания").font(.headline)
            VectoInsetGroup {
                if tabs.contains(.materials) {
                    workRow(.materials, "Нужно закупить", data.attention.shortages, data.attention.shortages > 0 ? VectoTheme.warning : .secondary)
                }
                if tabs.contains(.production) {
                    workRow(.production, "Незавершённое производство", data.pending.count, .stockOK)
                }
                if tabs.contains(.purchases) {
                    workRow(.purchases, "Ожидает приёмки", data.waiting.count, .copper)
                }
                if tabs.contains(.sales) {
                    workRow(.sales, "Ожидает отгрузки", data.sales == nil ? nil : data.attention.shipments, .copper)
                }
            }
            Text("Быстрые действия").font(.headline)
            GlassCluster(spacing: 8) {
                HStack(spacing: 8) {
                    if canCreate(.production) { quick("Производство") { creation = .production } }
                    if canCreate(.purchase) { quick("Закупка") { creation = .purchase } }
                    if canCreate(.sale) { quick("Продажа") { creation = .sale } }
                    Spacer(minLength: 0)
                }
            }
            if tabs.contains(.materials) {
                overviewLowStock
            }
        }
    }

    private var overviewLowStock: some View {
        let low = data.stock.filter { $0.needsStock(data.minimum) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Низкие остатки").font(.headline)
                Spacer()
                if !low.isEmpty {
                    ActionPill(title: "Открыть склад") { open(.materials, .open) }
                }
            }
            if low.isEmpty {
                Label("Все остатки в норме", systemImage: "checkmark.circle")
                    .foregroundStyle(Color.stockOK)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .padding(.horizontal, 12)
                    .panel(0)
            } else {
                VectoTable(
                    columns: [
                        VectoTableColumn(id: "name", title: "Материал", flexible: true),
                        VectoTableColumn(id: "qty", title: "Остаток", alignment: .trailing, width: VectoTableMetrics.qty)
                    ],
                    items: Array(low.prefix(6)),
                    onSelect: { _ in open(.materials, .open) }
                ) { row, _ in
                    HStack(spacing: 8) {
                        TableNameCell(title: row.name, tone: row.quantity <= 0 ? VectoTheme.danger : VectoTheme.warning)
                        TableValueCell(text: "\(row.quantity.display) \(row.unit)",
                                       tone: row.quantity <= 0 ? VectoTheme.danger : VectoTheme.warning,
                                       width: VectoTableMetrics.qty)
                    }
                }
            }
        }
    }

    private func quick(_ title: String, action: @escaping () -> Void) -> some View {
        ActionPill(title: title, icon: "plus", action: action)
    }

    private var operationsBoard: some View {
        let recent = recentOperations
        return VStack(alignment: .leading, spacing: 8) {
            Text("Недавние операции").font(.headline)
            if recent.isEmpty {
                Text("Операций пока нет").foregroundStyle(.secondary).panel()
            } else {
                LazyVStack(spacing: VectoListMetrics.cardGap) {
                    ForEach(recent, id: \.id) { item in
                        Button { open(item.tab, item.open ? .open : .all) } label: {
                            VectoListRowLabel(
                                title: item.name,
                                subtitle: "\(item.kind) · \(WarehouseDate.label(item.date))",
                                icon: item.tab.icon,
                                iconTint: item.open ? VectoTheme.warning : VectoTheme.ok,
                                pill: item.status,
                                pillTone: item.open ? VectoTheme.warning : VectoTheme.ok,
                                chevron: true
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .vectoItemCard(padding: 12)
                    }
                }
            }
        }
    }

    private func statusPill(_ title: String, open: Bool) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(open ? Color(red: 0.545, green: 0.271, blue: 0.012) : Color(red: 0.106, green: 0.478, blue: 0.239))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(open ? Color(red: 0.996, green: 0.953, blue: 0.886) : Color(red: 0.922, green: 0.969, blue: 0.933), in: Capsule())
    }

    private var recentOperations: [(id: String, kind: String, name: String, date: String, status: String, open: Bool, tab: SectionTab)] {
        var rows: [(String, String, String, String, String, Bool, SectionTab)] = []
        if tabs.contains(.purchases) {
            rows += data.purchases.prefix(6).map { ("p\($0.id)", "Закупка", $0.materialName, $0.eventDate.isEmpty ? $0.date : $0.eventDate, $0.received ? "Принято" : "В пути", !$0.received, .purchases) }
        }
        if tabs.contains(.sales), let sales = data.sales {
            rows += sales.prefix(6).map { ("s\($0.id)", "Продажа", $0.productName, $0.shippedDate ?? $0.date, $0.shipped ? "Отгружено" : "К отгрузке", !$0.shipped, .sales) }
        }
        if tabs.contains(.production) {
            rows += data.production.prefix(6).map { ("j\($0.id)", "Производство", $0.name, $0.completedDate ?? $0.date, $0.status == "completed" ? "Готово" : "В работе", $0.status != "completed", .production) }
        }
        return Array(rows.sorted { $0.3 > $1.3 }.prefix(6)).map { (id: $0.0, kind: $0.1, name: $0.2, date: $0.3, status: $0.4, open: $0.5, tab: $0.6) }
    }

    private var stockBoard: some View {
        let preview = Array(data.stock.prefix(8))
        let valuation = InventoryValuation(stock: data.stock, lots: data.stockLots, supplier: nil)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Остатки на складе").font(.headline)
                Spacer()
                Button("Все позиции") { open(.materials) }.font(.subheadline)
            }
            VectoTable(
                columns: [
                    VectoTableColumn(id: "name", title: "Материал", flexible: true),
                    VectoTableColumn(id: "qty", title: "Остаток", alignment: .trailing, width: VectoTableMetrics.qty)
                ],
                items: preview,
                onSelect: { _ in open(.materials) }
            ) { row, _ in
                HStack(spacing: 8) {
                    TableNameCell(title: row.name, tone: row.quantity <= 0 ? VectoTheme.danger : (row.needsStock(data.minimum) ? VectoTheme.warning : VectoTheme.ok))
                    TableValueCell(text: "\(row.quantity.display) \(row.unit)", width: VectoTableMetrics.qty)
                }
            }
            if let total = valuation.total {
                LabeledContent("Стоимость всех позиций", value: total.money(data.currency))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 4)
            }
        }
    }

    private func workRow(_ tab: SectionTab, _ label: String, _ count: Int?, _ hue: Color) -> some View {
        Button { open(tab, .open) } label: {
            HStack(spacing: 12) {
                SectionGlyph(symbol: tab.icon, hue: hue)
                Text(label).font(.headline)
                Spacer(minLength: 0)
                Text(count.map { String($0) } ?? "—").font(.headline.weight(.semibold).monospacedDigit())
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
        }.buttonStyle(PressableStyle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5).padding(.leading, 66)
        }
    }

    private var groupedDivider: some View {
        Rectangle().fill(Color(red: 0.937, green: 0.925, blue: 0.906))
            .frame(height: 1)
            .padding(.horizontal, 16)
    }

    @ViewBuilder private var analytics: some View {
        let priced = data.stock.filter { $0.quantity > 0 && ($0.price ?? 0) > 0 }
        let values: [(String, Decimal)] = priced.map { ($0.name, $0.quantity * ($0.price ?? 0)) }.sorted { $0.1 > $1.1 }
        let sum = values.reduce(Decimal.zero) { $0 + $1.1 }
        Button { open(.materials) } label: {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Label("Сырьё по средним ценам", systemImage: "chart.bar.xaxis")
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }.font(.subheadline).foregroundStyle(.secondary)
                Text(sum > 0 ? money(sum) : "Нет оценки").font(.title.bold().monospacedDigit())
                ForEach(0..<min(4, values.count), id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(values[i].0)
                            Spacer()
                            Text(values[i].1.display).monospacedDigit().bold()
                        }.font(.subheadline)
                        ProgressView(value: NSDecimalNumber(decimal: values[i].1 / sum).doubleValue)
                            .tint(i == 0 ? Color.copper : Color.stockOK)
                    }
                }
                Text("В оценке \(values.count) из \(RussianPlural.form(data.stock.count, "позиция", "позиции", "позиций"))").font(.caption).foregroundStyle(.secondary)
            }.panel()
        }.buttonStyle(PressableStyle())
        tile(.materials, "Мало или нет в наличии", data.attention.shortages, .open)
    }

    private var compactBoard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(tabs.filter { $0 != .overview }, id: \.self) { tab in
                Button { open(tab, [.purchases, .production, .sales].contains(tab) ? .open : .all) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: tab.icon).foregroundStyle(Color.copper).frame(width: 22)
                        Text(compactLabel(tab)).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(sectionCount(tab).map { String($0) } ?? "—").monospacedDigit().font(.headline)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.frame(minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(PressableStyle())
                if tab != tabs.last { Divider().padding(.leading, 34) }
            }
        }.panel()
    }

    private func sectionCount(_ tab: SectionTab) -> Int? {
        switch tab {
        case .purchases: return data.waiting.count
        case .production: return data.pending.count
        case .sales: return data.sales == nil ? nil : data.attention.shipments
        case .materials: return data.stock.count
        case .products: return data.products?.count
        case .partners: return data.partners?.count
        case .recipes: return data.recipes?.count
        case .overview: return nil
        }
    }

    private func compactLabel(_ tab: SectionTab) -> String {
        switch tab {
        case .purchases: return "Закупки в пути"
        case .production: return "В производстве"
        case .sales: return "К отгрузке"
        case .materials: return "Материалы"
        default: return tab.rawValue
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
        }.buttonStyle(PressableStyle())
    }


    private func pageTitle(for section: SectionTab) -> String {
        switch section {
        case .overview: return "Обзор склада"
        case .materials: return "Склад"
        case .purchases: return "Закупки"
        case .production: return "Производство"
        case .products: return "Продукция"
        case .recipes: return "Рецепты"
        case .sales: return "Продажи"
        case .partners: return "Контрагенты"
        }
    }

    private func pageSubtitle(for section: SectionTab) -> String {
        switch section {
        case .overview: return "Текущая стоимость, остатки и дела склада"
        case .materials: return "Материалы, остатки и стоимость запасов"
        case .purchases: return "Заказы поставщикам, поставки в пути и приёмка"
        case .production: return "План выпуска, обеспеченность сырьём и завершение задач"
        case .products: return "Готовая продукция, остатки и цены"
        case .recipes: return "Состав продукции и выход готовых изделий"
        case .sales: return "Продажи, отгрузки и заказы покупателей"
        case .partners: return "Поставщики и покупатели"
        }
    }

    private func canCreate(_ kind: NewRecord) -> Bool {
        guard data.access.allows(kind.permission) else { return false }
        switch kind {
        case .production: return !data.stock.isEmpty && data.recipes?.isEmpty == false
        case .sale: return data.products?.isEmpty == false && data.partners != nil && !data.currency.isEmpty
        case .purchase: return !data.stock.isEmpty && data.partners != nil && !data.currency.isEmpty
        }
    }

    @ViewBuilder private func otherPages(for section: SectionTab) -> some View {
        if section == .recipes {
            RecipesBoard(data: data) { recipe in
                produceRecipe = recipe
                creation = .production
            }
        } else if section == .partners {
            PartnersBoard(data: data)
        } else if section == .sales {
            salesRegister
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
        return value.money(data.currency)
    }

    private func matches(_ value: String) -> Bool {
        query.isEmpty || value.localizedCaseInsensitiveContains(query)
    }

    private var inventory: Bool { selected == .materials || selected == .products }

    private var searchPrompt: String {
        switch selected {
        case .materials: return "Найти материал"
        case .products: return "Найти продукцию"
        case .purchases: return "Найти закупку"
        case .production: return "Найти изделие"
        case .sales: return "Найти продажу"
        default: return "Найти в разделе"
        }
    }

    private var registerControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            ListControlRow(prompt: searchPrompt, query: $query, viewMode: $viewMode, overflow: listOverflowActions)
            if inventory {
                warehouseSummary
            }
        }
    }

    private var warehouseSummary: some View {
        let rows = selected == .products ? (data.products ?? []) : data.stock
        let threshold = selected == .materials ? data.minimum : nil
        let summary = StockSummary(rows, minimum: threshold)
        let valuation = selected == .products
            ? rows.compactMap { item -> Decimal? in item.price.map { item.quantity * $0 } }.reduce(Decimal.zero, +)
            : (InventoryValuation(stock: data.stock, lots: data.stockLots, supplier: nil).total ?? 0)
        return CompactStatStrip(
            leading: valuation.money(data.currency),
            mid: "\(rows.count) поз.",
            trailing: summary.low > 0 ? "Мало и нет \(summary.low)" : nil,
            trailingWarn: summary.low > 0
        ) {
            stockScope = stockScope == .attention ? .all : .attention
        }
    }

    private var stockFilters: some View {
        SegmentedTrack(options: [
            (.all, "Все"),
            (.inStock, "В наличии"),
            (.low, "Мало \(stockCount(.low))"),
            (.empty, "Нет \(stockCount(.empty))")
        ], value: $stockScope)
    }

    private func stockCount(_ scope: StockScope) -> Int {
        let rows = selected == .products ? (data.products ?? []) : data.stock
        let threshold = selected == .materials ? data.minimum : nil
        return rows.filter { row in
            switch scope {
            case .low: return row.quantity > 0 && row.needsStock(threshold)
            case .empty: return row.quantity <= 0
            default: return false
            }
        }.count
    }

    private var bulkActionTitle: String? {
        switch selected {
        case .materials, .purchases: return canCreate(.purchase) ? "Массово" : nil
        case .production: return canCreate(.production) ? "Массово" : nil
        case .sales, .products: return canCreate(.sale) ? "Массово" : nil
        default: return nil
        }
    }

    private var bulkAction: (() -> Void)? {
        guard bulkActionTitle != nil else { return nil }
        return {
            switch selected {
            case .materials, .purchases: bulkPurchase = true
            case .production: bulkProduction = true
            case .sales, .products: bulkSale = true
            default: break
            }
        }
    }

    private func settlePreviewRoute() {
        let screen = ProcessInfo.processInfo.arguments.last ?? ""
        if UITestLaunch.preview {
            selected = UITestLaunch.previewTab
            if screen == "Действия" { actions = true }
            if screen == "Уведомления" { notices = true }
            if screen == "Профиль" { profile = true }
        }
        if screen == "Меню" { menu = true }
        if screen == "Аналитика" {
            selected = .overview
            layout = 1
            summaryOpen = true
        }
        if screen == "Задание" { creation = .production }
        if screen == "Компактный" { layout = 2 }
        if screen == "Карточка" {
            selected = .materials
            UserDefaults.standard.set(VectoViewMode.cards.rawValue, forKey: "vecto.viewMode")
        }
        if screen == "Приёмка" {
            selected = .purchases
            filter = .open
            filterPinned = true
            order = data.waiting.first
        }
        if screen == "Правка" {
            selected = .materials
            editing = data.stock.first
        }
        if screen == "Выпуск" || screen == "Частично" {
            selected = .production
            job = data.pending.first
        }
    }

    private var filterOptions: [(Filter, String)] {
        var options: [(Filter, String)] = [(.all, "Все")]
        if inventory {
            options.append((.open, selected == .materials && data.minimum != nil ? "Мало или нет" : "Нет в наличии"))
            options.append((.finished, "В наличии"))
        } else if selected == .sales {
            options.append((.open, "К отгрузке"))
            options.append((.finished, "Отгружено"))
        } else {
            options.append((.open, selected == .purchases ? "В пути" : "В работе"))
            options.append((.finished, selected == .purchases ? "Принято" : "Готово"))
        }
        return options
    }

    private var showingTable: Bool { (VectoViewMode(rawValue: viewMode) ?? .cards) == .table }

    @ViewBuilder private func register(for section: SectionTab) -> some View {
        switch section {
        case .products, .materials:
            if let rows = section == .products ? data.products : Optional(data.stock) {
                let threshold = section == .materials ? data.minimum : nil
                let items = rows.filter { matches($0.name) && stockVisible($0, threshold) }
                if items.isEmpty {
                    resultCount(0)
                } else {
                    Section {
                        if showingTable {
                            StockTable(items: items, data: data, product: section == .products,
                                       canEdit: { row in !store.stale && !store.busy && row.revision?.isEmpty == false },
                                       open: { editing = $0 },
                                       weigh: { weighingRow = $0 },
                                       remove: store.uiTesting ? { row in
                                           removing = RemovableDocument(
                                            kind: section == .products ? "product" : "material",
                                            recordId: row.id,
                                            title: row.name,
                                            permission: section == .products ? "products" : "materials"
                                           )
                                       } : nil)
                        } else {
                            ForEach(items) { row in
                                materialCard(row, threshold, product: section == .products)
                            }
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 6) {
                            listSectionHeader(count: items.count, section: section)
                            if showingTable {
                                stockColumnHeader(product: section == .products)
                                    .opacity(listScrolled ? 0 : 1)
                                    .accessibilityHidden(listScrolled)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            } else {
                Text("Не удалось загрузить продукцию. Потяните вниз для обновления.").panel()
            }
        case .purchases:
            let orders = query.isEmpty && filter == .all ? data.purchases : data.purchases.filter { row in
                (filter == .all || row.received == (filter == .finished)) &&
                    (matches(row.materialName) || matches(data.supplier(row)))
            }
            if orders.isEmpty {
                resultCount(0)
            } else {
                listSectionHeader(count: orders.count, section: .purchases)
                    .vectoClearListRow()
                DateGroupedBoard(
                    items: orders,
                    date: { $0.date },
                    pending: { !$0.received },
                    total: { rows in
                        let sum = rows.compactMap(\.amount).reduce(Decimal.zero, +)
                        return sum.money(data.currency)
                    },
                    pendingTitle: "В пути",
                    bulkCommand: dateGroupBulk,
                    onBulkConsumed: { dateGroupBulk = .idle }
                ) { rows in
                    if showingTable { purchaseTable(rows, embedded: true) }
                    else { groupedCards(rows) { purchaseCard($0, embedded: true) } }
                }
            }
        case .production:
            let overdue = data.pending.filter { WarehouseDate.eventDay($0.date) < WarehouseDate.key(Date()) }.count
            if overdue > 0 {
                Button { filter = .open } label: {
                    Label("Не завершено с прошлых дней: \(RussianPlural.form(overdue, "задача", "задачи", "задач"))", systemImage: "clock")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.red)
                }
            }
            let items = query.isEmpty && filter == .all ? data.production : data.production.filter { matches($0.name) && (filter == .all ||
                $0.status == (filter == .open ? "pending" : "completed")) }
            if items.isEmpty {
                resultCount(0)
            } else {
                listSectionHeader(count: items.count, section: .production)
                    .vectoClearListRow()
                DateGroupedBoard(
                    items: items,
                    date: { $0.date },
                    pending: { $0.status == "pending" },
                    total: { rows in
                        let units = Set(rows.map(\.unit))
                        guard units.count == 1, let unit = units.first else { return RussianPlural.form(rows.count, "позиция", "позиции", "позиций") }
                        let sum = rows.reduce(Decimal.zero) { $0 + ($1.planQuantity ?? $1.quantity) }
                        return "\(sum.display) \(unit)"
                    },
                    pendingTitle: "В работе",
                    bulkCommand: dateGroupBulk,
                    onBulkConsumed: { dateGroupBulk = .idle }
                ) { rows in
                    if showingTable {
                        ProductionTable(items: rows,
                                        canRelease: data.access.allows("materials") && !store.busy && !store.stale,
                                        embedded: true,
                                        release: { job = $0 },
                                        remove: { row in
                                            removing = RemovableDocument(kind: "production", recordId: row.id, title: row.name, permission: "production")
                                        })
                    } else {
                        groupedCards(rows) { productionCard($0) }
                    }
                }
            }
        case .recipes, .sales, .partners: otherPages(for: section)
        case .overview: EmptyView()
        }
    }

    @ViewBuilder private func resultCount(_ count: Int) -> some View {
        if count == 0 {
            ContentUnavailableView(query.isEmpty ? "Нет записей" : "Ничего не найдено", systemImage: selected.icon)
        } else {
            listSectionHeader(count: count, section: selected)
        }
    }

    private func listSectionHeader(count: Int, section: SectionTab) -> some View {
        ListCountHeader(
            count: count,
            time: WarehouseDate.clock(data.refreshed),
            stale: store.stale,
            actionTitle: primaryBulkTitle(for: section),
            actionIcon: primaryBulkIcon(for: section),
            actionFilled: section == .purchases || section == .sales,
            actionDisabled: store.busy || store.stale,
            action: primaryBulkTitle(for: section) == nil ? nil : { runPrimaryBulk(for: section) }
        )
        .textCase(nil)
    }

    private func productionCard(_ row: Production) -> some View {
        ProductionCard(task: row, canRelease: data.access.allows("materials") && !store.busy && !store.stale, release: { job = row }, remove: {
            removing = RemovableDocument(kind: "production", recordId: row.id, title: row.name, permission: "production")
        })
    }

    private func materialCard(_ row: Material, _ threshold: Decimal?, product: Bool) -> some View {
        let low = row.needsStock(product ? nil : threshold)
        let price = product ? row.price : (row.basePrice ?? row.price)
        let sum = price.map { row.quantity * $0 }
        return HStack(spacing: 8) {
            Button {
                editing = row
            } label: {
                VectoNativeRow(
                    title: row.name,
                    subtitle: price.map { $0.unitPrice(data.currency, unit: row.unit) } ?? "Без цены",
                    status: row.quantity <= 0 ? VectoTheme.danger : (low ? VectoTheme.warning : VectoTheme.ok),
                    chevron: false
                ) {
                    EmptyView()
                }
            }
            .buttonStyle(.plain)
            WeightPill(quantity: row.quantity, unit: row.unit, editable: !store.stale && !store.busy && row.revision?.isEmpty == false, compact: true) {
                weighingRow = row
            }
            Button {
                editing = row
            } label: {
                VectoTrailingValue(text: (sum == nil || sum == 0) ? "—" : (sum?.moneyDisplay(currency: data.currency) ?? "—"))
                    .frame(minWidth: 64, alignment: .trailing)
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("list.row.\(row.id)")
        .vectoSwipe(
            leading: (!store.stale && !store.busy && row.revision?.isEmpty == false) ? [CardSwipeAction("Остаток", icon: "pencil", run: { weighingRow = row })] : [],
            trailing: {
                var actions: [CardSwipeAction] = []
                if !store.stale && !store.busy && row.revision?.isEmpty == false {
                    actions.append(CardSwipeAction("Правка", icon: "slider.horizontal.3", run: { editing = row }))
                }
                if store.uiTesting {
                    actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                        removing = RemovableDocument(
                            kind: product ? "product" : "material",
                            recordId: row.id,
                            title: row.name,
                            permission: product ? "products" : "materials"
                        )
                    }))
                }
                return actions
            }()
        )
    }

    private func purchaseQuantity(_ row: Purchase) -> some View {
        let count = "\(row.quantity.display) \(row.unit ?? "")"
        return Text(row.price.map { count + " × " + $0.unitPriceAmount(data.currency) } ?? count)
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }

    private func stockVisible(_ row: Material, _ threshold: Decimal?) -> Bool {
        switch stockScope {
        case .all: return true
        case .inStock: return row.quantity > 0
        case .low: return row.quantity > 0 && row.needsStock(threshold)
        case .empty: return row.quantity <= 0
        case .attention: return row.needsStock(threshold)
        }
    }

    private func groupedCards<Item: Identifiable, Card: View>(_ items: [Item], @ViewBuilder card: @escaping (Item) -> Card) -> some View {
        ForEach(items) { item in
            card(item)
        }
    }

    private func purchaseCard(_ row: Purchase) -> some View {
        purchaseCard(row, embedded: false)
    }

    private func purchaseCard(_ row: Purchase, embedded: Bool) -> some View {
        Button {
            if row.canReceive && !store.busy && !store.stale { order = row }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                VectoNativeRow(
                    title: row.materialName,
                    subtitle: "\(data.supplier(row)) · \(row.quantity.display) \(row.unit ?? "")",
                    chevron: row.canReceive
                ) {
                    VectoTrailingValue(text: row.amount?.moneyDisplay(currency: data.currency) ?? "—")
                }
                VectoStatusCapsule(text: row.received ? "Принято" : "В пути", tone: row.received ? VectoTheme.ok : VectoTheme.warning)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("list.row.purchase-\(row.id)")
        .vectoSwipe(trailing: purchaseSwipe(row))
    }

    private func purchaseSwipe(_ row: Purchase) -> [CardSwipeAction] {
        var actions: [CardSwipeAction] = []
        if row.canReceive && !store.busy && !store.stale {
            actions.append(CardSwipeAction("Принять", icon: "checkmark", run: { order = row }))
        }
        if data.access.allows("purchases") {
            actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                removing = RemovableDocument(kind: "purchase", recordId: String(row.id), title: row.materialName, permission: "purchases")
            }))
        }
        return actions
    }

    @ViewBuilder private var salesRegister: some View {
        if let rows = data.sales {
            let items = rows.filter { row in
                (filter == .all || row.shipped == (filter == .finished)) &&
                (matches(row.productName) || matches(customer(row)))
            }
            if items.isEmpty {
                resultCount(0)
            } else {
                listSectionHeader(count: items.count, section: .sales)
                    .vectoClearListRow()
                DateGroupedBoard(
                    items: items,
                    date: { $0.date },
                    pending: { !$0.shipped },
                    total: { rows in
                        let sum = rows.compactMap { row in row.price.map { $0 * row.quantity } }.reduce(Decimal.zero, +)
                        return sum.money(data.currency)
                    },
                    pendingTitle: "К отгрузке",
                    bulkCommand: dateGroupBulk,
                    onBulkConsumed: { dateGroupBulk = .idle }
                ) { rows in
                    if showingTable { saleTable(rows, embedded: true) }
                    else { groupedCards(rows) { saleCard($0, embedded: true) } }
                }
            }
        } else { failedPage }
    }

    private func saleCard(_ row: Sale) -> some View {
        saleCard(row, embedded: false)
    }

    private func saleCard(_ row: Sale, embedded: Bool) -> some View {
        Button {
            if !row.shipped, let products = data.products, let plan = try? ShipmentPlan(sale: row, products: products) {
                shipment = plan
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                VectoNativeRow(
                    title: row.productName,
                    subtitle: "\(customer(row)) · \(row.quantity.display) \(row.unit ?? "")",
                    chevron: !row.shipped
                ) {
                    VectoTrailingValue(text: row.price.map { ($0 * row.quantity).moneyDisplay(currency: data.currency) } ?? "—")
                }
                VectoStatusCapsule(text: row.shipped ? "Отгружено" : "К отгрузке", tone: row.shipped ? VectoTheme.ok : VectoTheme.warning)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("list.row.sale-\(row.id)")
        .vectoSwipe(trailing: saleSwipe(row))
    }

    private func saleSwipe(_ row: Sale) -> [CardSwipeAction] {
        var actions: [CardSwipeAction] = []
        if !row.shipped, let products = data.products, (try? ShipmentPlan(sale: row, products: products)) != nil {
            actions.append(CardSwipeAction("Отгрузить", icon: "truck.box", run: {
                if let plan = try? ShipmentPlan(sale: row, products: products) { shipment = plan }
            }))
        }
        if data.access.allows("sales") {
            actions.append(CardSwipeAction("Удалить", icon: "trash", destructive: true, run: {
                removing = RemovableDocument(kind: "sale", recordId: String(row.id), title: row.productName, permission: "sales")
            }))
        }
        return actions
    }

    private func purchaseTable(_ orders: [Purchase], embedded: Bool = false) -> some View {
        ForEach(orders) { row in
            purchaseCard(row, embedded: embedded)
        }
    }

    private func saleTable(_ items: [Sale], embedded: Bool = false) -> some View {
        ForEach(items) { row in
            saleCard(row, embedded: embedded)
        }
    }
}

private struct CreateDocument: View {
    let kind: NewRecord
    let startWithList: Bool
    var recipeName: String? = nil
    @State private var pickingMaterials = false
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    private var data: Workspace.Snapshot {
        store.data ?? Workspace.Snapshot(access: Access(sections: []), stock: [], purchases: [], production: [], products: nil, partners: nil, settings: nil, recipes: nil, sales: nil)
    }
    @State private var name = ""
    @State private var party: Int64?
    @State private var quantity = ""
    @State private var price = ""
    @State private var totalMode = false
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
        try? RecordDraft(kind: kind, item: item, recipe: recipe, quantity: quantity, price: (kind == .production ? "" : unitPrice?.fieldText ?? ""), party: party, stock: data.stock, replacements: replacements)
    }
    private var unitPrice: Decimal? {
        Decimal.unitPrice(quantity: quantity, amount: price, totalMode: totalMode)
    }
    private var quote: SupplierQuote? {
        guard kind == .purchase, let item else { return nil }
        return SupplierQuote.find(item: item, party: party, prices: data.supplierPrices ?? [:], purchases: data.purchases)
    }
    private func applyQuote() {
        price = quote?.price.fieldText ?? (kind == .sale ? item?.price?.fieldText ?? "" : "")
        totalMode = false
    }
    private func changePriceMode(_ mode: Bool) {
        guard mode != totalMode else { return }
        let old = unitPrice
        totalMode = mode
        if let old, let count = Decimal.input(quantity), count > 0 {
            price = (mode ? old * count : old).fieldText
        } else if mode { price = "" }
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
                if kind == .purchase && !uncertain && !storageError && name.isEmpty && records.count < 100 {
                    Button { pickingMaterials = true } label: {
                        Label(records.isEmpty ? "Заказ списком" : "Добавить материалы", systemImage: "cart.badge.plus")
                    }
                }
                if !records.isEmpty {
                    Section("В списке · \(String(records.count)) из 100") {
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
                        if kind == .purchase {
                            let total = records.reduce(Decimal.zero) { $0 + ($1.payload.quantity * ($1.payload.price ?? 0)).moneyRounded }
                            LabeledContent("Итого", value: total.money(data.currency)).font(.headline.monospacedDigit())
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
                    .onChange(of: name) { _, _ in quantity = ""; replacements = [:]; applyQuote() }
                    if kind != .production {
                        let partyTitle = kind == .sale ? "Покупатель" : "Поставщик"
                        NavigationLink {
                            DocumentChoices(title: partyTitle, partners: data.partners ?? [], selection: $party)
                        } label: {
                            LabeledContent(partyTitle, value: partyName)
                        }
                        .onChange(of: party) { _, _ in applyQuote() }
                    }
                }
                if !name.isEmpty {
                    Section {
                        AmountField(title: "Количество, \(unit)", value: $quantity)
                        if kind != .production {
                            Picker("Ввод стоимости", selection: Binding(get: { totalMode }, set: changePriceMode)) {
                                Text("За единицу").tag(false)
                                Text("Общая сумма").tag(true)
                            }.pickerStyle(.segmented)
                            AmountField(title: totalMode ? "Общая сумма, \(Decimal.displayCurrency(data.currency))" : "Цена за \(unit), \(Decimal.displayCurrency(data.currency))", value: $price)
                            if let quote {
                                Button { applyQuote() } label: {
                                    LabeledContent(quote.source, value: quote.price.unitPrice(data.currency, unit: unit))
                                }
                            }
                            if let value = unitPrice, let count = Decimal.input(quantity), count > 0 {
                                LabeledContent(totalMode ? "Цена за \(unit)" : "Итого",
                                    value: "\((totalMode ? value : (count * value).moneyRounded).money(data.currency))")
                                    .font(.subheadline.weight(.medium).monospacedDigit())
                            }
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
                                LabeledContent("Сумма", value: "\((amount * value).moneyRounded.money(data.currency))")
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
                            }.vectoAction().controlSize(.regular).disabled(store.busy)
                        }
                    } else if !quantity.isEmpty && (kind == .production || !price.isEmpty) {
                        Text(kind == .production ? "Проверьте количество, состав и единицы сырья на складе." : "Проверьте количество, цену и данные позиции.").foregroundStyle(Color.copper)
                    }
                }
                }
            }
            .vectoKeyboardChrome()
            .scrollContentBackground(.hidden).background(Backdrop())
            .navigationTitle(startWithList ? "Закупка списком" : kind.rawValue).navigationBarTitleDisplayMode(.inline)
            .enableInteractivePop()
            .navigationDestination(isPresented: $pickingMaterials) {
                BulkPurchaseEditor(data: data, limit: 100 - records.count, party: $party) { additions in
                    guard !uncertain, !storageError, persist(records + additions) else { return false }
                    records += additions
                    return true
                }
            }
            .onAppear {
                guard !restored else { return }
                restored = true
                do {
                    if let saved = try store.savedList(kind) {
                        records = saved.records
                        uncertain = saved.uncertain
                    } else if kind == .purchase && startWithList {
                        pickingMaterials = true
                    }
                } catch { storageError = true }
                if name.isEmpty, let recipeName, kind == .production { name = recipeName }
            }
            .interactiveDismissDisabled(!name.isEmpty || pickingMaterials)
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
                Button(additionFor(batch) == nil ? "Создать · \(String(batch.records.count))" : "Отдельный заказ") {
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
            line += " · \(label) · \((item.quantity * cost).moneyRounded.money(data.currency))"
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
        var line = RussianPlural.form(orders.count, "позиция", "позиции", "позиций")
        if orders.count == 1, let entry = orders.first {
            line = (entry.payload.name ?? entry.payload.materialName ?? entry.payload.productName ?? "") + "\n" + detail(entry)
        } else if kind != .production {
            let total = orders.reduce(Decimal.zero) { $0 + ($1.payload.quantity * ($1.payload.price ?? 0)).moneyRounded }
            line += "\nВсего \(total.money(data.currency))"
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
            }.buttonStyle(PressableStyle())
                .accessibilityAddTraits(choice.id == selection ? .isSelected : [])
        }
        .overlay { if visible.isEmpty { ContentUnavailableView.search(text: term) } }
        .scrollContentBackground(.hidden).background(Backdrop())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск по названию")
        .autocorrectionDisabled()
        .enableInteractivePop()
    }
}

struct MovementView: View {
    let data: Workspace.Snapshot
    @EnvironmentObject private var store: Workspace
    @State private var days = 7

    var body: some View {
        let report = MovementReport(days: days, now: data.refreshed, purchases: data.purchases,
                                    sales: data.sales ?? [], jobs: data.production)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Период", selection: $days) {
                    Text("Сегодня").tag(1)
                    Text(RussianPlural.form(7, "день", "дня", "дней")).tag(7)
                    Text(RussianPlural.form(30, "день", "дня", "дней")).tag(30)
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
                Text("По загруженным документам на дату приёмки, отгрузки или выпуска. Без даты исключено: \(String(report.missingDates)).")
                    .font(.footnote).foregroundStyle(.secondary)
            }.monospacedDigit().padding()
        }.scrollDismissesKeyboard(.interactively)
            .background(Backdrop()).navigationTitle("Движение").navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.refresh() }
            .enableInteractivePop()
    }

    private func metric(_ label: String, _ item: MovementReport.Metric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(label, value: "\(item.count) док.").font(.headline)
            if item.missing == 0 && !data.currency.isEmpty {
                Text("\(item.value.money(data.currency))").font(.title2.bold().monospacedDigit())
            } else {
                Text("Недостаточно данных для суммы").foregroundStyle(.secondary)
            }
        }.panel()
    }
}

struct StaffView: View {
    @EnvironmentObject private var store: Workspace
    @State private var rows: [StaffMember] = []
    @State private var selected: StaffMember?
    @State private var newRole: String?
    private let roles = ["manager": "Менеджер", "storekeeper": "Кладовщик", "admin": "Администратор", "technologist": "Технолог"]
    @State private var query = ""
    @State private var status = ""
    @State private var working = false
    @State private var creating = false
    @State private var editing: StaffMember?

    private var visible: [StaffMember] {
        rows.filter { query.isEmpty || $0.username.localizedStandardContains(query) || $0.displayName.localizedStandardContains(query) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Сотрудники", subtitle: "Роли, доступ и приглашения",
                           actionTitle: "Добавить сотрудника") { creating = true }
                SearchCapsule(prompt: "Имя или логин", text: $query)
                if !status.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(status).font(.footnote).foregroundStyle(Color.copper)
                        Button("Повторить") { Task { await fetch() } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.copper)
                    }.panel()
                }
                if rows.isEmpty && status.isEmpty { LoadingGlass(text: "Загружаем сотрудников") }
                else if visible.isEmpty {
                    EmptyGlass(icon: "person.2", title: "Сотрудников нет", text: "Добавьте первого сотрудника склада.")
                }
                ForEach(visible) { person in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            AvatarMark(name: person.displayName, size: 42)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(person.displayName).font(.headline.weight(.semibold))
                                Text(person.username).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StatusBadge(text: person.disabled == true ? "Закрыт" : "Активен",
                                        tone: person.disabled == true ? VectoTheme.danger : Color.stockOK)
                        }
                        HStack {
                            if person.role == "admin" {
                                Text("Администратор").font(.subheadline.weight(.semibold))
                            } else {
                                Button(roles[person.role] ?? person.role) { editing = person }
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.copper)
                            }
                            Spacer()
                            Toggle("Активен", isOn: Binding(
                                get: { person.disabled != true },
                                set: { _ in newRole = nil; selected = person }
                            ))
                            .labelsHidden()
                            .disabled(working || person.role == "admin")
                        }
                    }.panel()
                }
            }.padding(16)
        }
        .vectoKeyboardChrome()
        .background(Backdrop()).navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .enableInteractivePop()
        .task(id: store.pulse) { await fetch() }.refreshable { await fetch() }
        .sheet(isPresented: $creating) { StaffEditor(member: nil) { await fetch() }.vectoSheetChrome() }
        .sheet(item: $editing) { person in StaffEditor(member: person) { await fetch() }.vectoSheetChrome() }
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
            if !Task.isCancelled { rows = accounts.filter { $0.deleted != true }; status = "" }
        } catch { if !Task.isCancelled { status = "Список сотрудников недоступен. Проверьте связь." } }
    }
    private func update(_ person: StaffMember, role: String? = nil) async {
        guard !working, let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        VectoHaptic.confirm()
        do {
            if let role { try await api.setRole(role, for: person) }
            else { try await api.setDisabled(person) }
            status = "Доступ изменён"
        } catch { status = "Изменение не подтверждено. Сверьте статус." }
        await fetch()
    }
}

private struct StaffEditor: View {
    let member: StaffMember?
    let saved: () async -> Void
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var fullName = ""
    @State private var role = "storekeeper"
    @State private var problem = ""
    @State private var working = false
    private let roles = [("storekeeper", "Кладовщик"), ("manager", "Менеджер"), ("technologist", "Технолог")]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if member == nil {
                        GlassField(title: "Логин", hint: "Без пробелов", text: $username, submit: .next)
                    } else {
                        LabeledContent("Логин", value: member?.username ?? "")
                    }
                    GlassField(title: "Имя", hint: "Необязательно", text: $fullName, submit: .done)
                    Picker("Роль", selection: $role) {
                        ForEach(roles, id: \.0) { Text($0.1).tag($0.0) }
                    }.pickerStyle(.segmented)
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle(member == nil ? "Новый сотрудник" : "Сотрудник")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                StickySaveBar(title: "Сохранить", busy: working, enabled: !working) { Task { await save() } }
            }
            .onAppear {
                username = member?.username ?? ""
                fullName = member?.fullName ?? ""
                role = ["storekeeper", "manager", "technologist"].contains(member?.role ?? "") ? (member?.role ?? "storekeeper") : "storekeeper"
            }
        }
    }

    private func save() async {
        guard !working, let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            if let member {
                if member.role != role { try await api.setRole(role, for: member) }
            } else {
                try await api.addEmployee(username: username, fullName: fullName, role: role)
            }
            await saved()
            dismiss()
        } catch {
            problem = member == nil ? "Проверьте логин и роль. Логин должен быть свободным." : "Не удалось сохранить роль."
        }
    }
}

struct AmountField: View {
    let title: String
    @Binding var value: String

    var body: some View {
        InlineField(title: title, text: $value)
    }
}

struct TillHistory: View {
    @EnvironmentObject private var store: Workspace
    let currency: String
    @State private var date = Date()
    @State private var entries: [TillHistoryEntry] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = UUID()

    var body: some View {
        List {
            Section {
                DatePicker("Дата чека", selection: $date, displayedComponents: .date)
                    .environment(\.timeZone, TimeZone(identifier: "Asia/Tashkent") ?? .current)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
            }
            if loading { LoadingGlass(text: "Загружаем чеки") }
            else if failed {
                ActionPill(title: "Повторить") { attempt = UUID() }
            } else if entries.isEmpty {
                EmptyGlass(icon: "receipt", title: "Чеков нет", text: "За этот день касса не проводила чеки.")
            } else {
                DateGroupedBoard(
                        items: entries,
                        date: { $0.date ?? "" },
                        pending: { $0.status != "paid" },
                        total: { rows in
                            let sum = rows.reduce(Decimal.zero) { $0 + $1.total }
                            return sum.money(currency)
                        }
                    ) { rows in
                        ForEach(rows) { entry in
                            receiptRow(entry)
                        }
                    }
            }
        }
        .vectoInsetList()
        .navigationTitle("История кассы")
        .navigationBarTitleDisplayMode(.large)
            .refreshable { attempt = UUID() }
            .enableInteractivePop()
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

    private func receiptRow(_ entry: TillHistoryEntry) -> some View {
        DisclosureGroup {
            ForEach(entry.lines.indices, id: \.self) { i in
                let line = entry.lines[i]
                LabeledContent(line.name ?? line.itemId,
                               value: "\(line.quantity.display) × \(line.price.unitPriceAmount(currency))")
                    .monospacedDigit()
            }
            if entry.discount > 0 { LabeledContent("Скидка", value: entry.discount.money(currency)).monospacedDigit() }
            ForEach(entry.payments.indices, id: \.self) { i in
                let part = entry.payments[i]
                let names = ["cash": "Наличные", "card": "Карта", "transfer": "Перевод", "credit": "В долг", "other": "Прочее"]
                LabeledContent(names[part.method] ?? part.method, value: part.amount.money(currency)).monospacedDigit()
            }
            Text(entry.id).font(.caption2.monospaced()).textSelection(.enabled)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((entry.isReturn ? "Возврат" : "Чек") + " №" + (entry.number ?? "—"))
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(VectoTheme.ink)
                    Text(entry.date.map(WarehouseDate.label) ?? "Без даты")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(VectoTheme.mute)
                }
                Spacer(minLength: 8)
                Text(entry.total.money(currency))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(VectoTheme.ink)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
    }
}

struct TillView: View {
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
    @State private var customer: Int64?
    @State private var recent: [TillHistoryEntry] = []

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
        customer = nil
    }
    @State private var version = UUID()
    @State private var checkoutKey = UUID()

    private var item: Material? { stock.first { $0.name == selected } }
    private var receipt: TillReceipt? {
        guard let reduction = Decimal.input(discount.isEmpty ? "0" : discount) else { return nil }
        return try? TillReceipt(lines: lines, method: method, stock: stock, discount: reduction,
                                cashPart: method == "split" ? Decimal.input(cashPart) : nil, opId: checkoutKey)
    }
    private var payable: Bool { ready && !store.stale && shift != nil && !working && !currency.isEmpty }
    private var updatedLines: [TillReceipt.Line]? {
        guard let row = item, let qty = Decimal.input(quantity) else { return nil }
        return try? TillReceipt.adding(row, quantity: qty, to: lines)
    }

    var body: some View {
        Form {
            if !status.isEmpty {
                Text(status).foregroundStyle(Color.copper)
                Button("Повторить") { Task { await fetch() } }
            }
            if store.stale {
                Label("Проведение чека доступно после синхронизации", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(Color.copper)
                Button("Повторить синхронизацию") { Task { await store.reconcile(); await fetch() } }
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
                            HStack {
                                Label(showShift ? "Скрыть смену" : "Управление сменой", systemImage: "cashregister")
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(VectoTheme.mute)
                            }
                        }
                    }
                    if shift == nil || showShift {
                    if let shift {
                        LabeledContent("Расчётная наличность", value: shift.report.expectedCash.money(currency))
                            .monospacedDigit()
                    }
                    AmountField(title: "Наличные в кассе", value: $cash)
                    Button(shift == nil ? "Открыть смену" : "Закрыть смену") { change = true }
                        .disabled(Decimal.input(cash) == nil || working || store.stale || !lines.isEmpty)
                        .confirmationDialog("Подтвердить сумму в кассе?", isPresented: $change, titleVisibility: .visible) {
                            Button(shift == nil ? "Открыть смену" : "Закрыть смену", role: .destructive) {
                                Task { await changeShift() }
                            }
                        } message: { Text("\(cash) \(Decimal.displayCurrency(currency))") }
                    }
                }
            } else if status.isEmpty { ProgressView() }
            Section {
                NavigationLink { TillHistory(currency: currency) } label: {
                    Label("История чеков", systemImage: "receipt")
                }
                ForEach(recent.prefix(5)) { entry in
                    LabeledContent((entry.isReturn ? "Возврат" : "Чек") + " №" + (entry.number ?? "—"),
                                   value: entry.total.money(currency))
                        .font(.subheadline.monospacedDigit())
                }
            } header: { Text("Последние чеки") }
        }
        .disabled(working)
        .scrollContentBackground(.hidden).background(Backdrop()).navigationTitle("Касса")
        .vectoKeyboardChrome()
        .enableInteractivePop()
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
                DocumentChoices(title: "Покупатель", partners: store.data?.partners ?? [], selection: $customer)
            } label: {
                LabeledContent("Покупатель", value: store.data?.partners?.first { $0.id == customer }?.name ?? "Без покупателя")
            }
            NavigationLink {
                DocumentChoices(title: "Продукция", values: Array(Set(stock.filter { $0.quantity > 0 }.map(\.name))).sorted(), selection: $selected)
            } label: { LabeledContent("Позиция", value: selected.isEmpty ? "Выбрать" : selected) }
            if let item {
                Text("Остаток \(item.quantity.display) \(item.unit)").font(.footnote)
                HStack {
                    Button { bumpQuantity(-1) } label: { Image(systemName: "minus.circle.fill") }
                    AmountField(title: "Количество, \(item.unit)", value: $quantity)
                    Button { bumpQuantity(1) } label: { Image(systemName: "plus.circle.fill") }
                }
                if let updatedLines, let result = updatedLines.first(where: { $0.itemId == item.itemId }) {
                    if let previous = lines.first(where: { $0.itemId == result.itemId }) {
                        LabeledContent("В чеке", value: "\(previous.quantity.display) → \(result.quantity.display) \(item.unit)")
                            .monospacedDigit()
                    }
                    Button("Добавить · в строке \((result.quantity * result.price).money(currency))") {
                        lines = updatedLines
                        selected = ""
                        quantity = "1"
                    }
                } else {
                    Text("Проверьте цену и доступный остаток с учётом чека. Можно писать 12,5 или 12.5.").foregroundStyle(Color.copper)
                }
            }
            if !selected.isEmpty {
                Button("Отменить выбор") { selected = ""; quantity = "1" }
            }
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 8) {
                    Text(stock.first { $0.itemId == line.itemId }?.name ?? "Позиция недоступна").font(.headline)
                    HStack {
                        Button { changeLine(line, -1) } label: { Image(systemName: "minus.circle") }
                        Text("\(line.quantity.display) × \(line.price.unitPriceAmount(currency)) · \((line.quantity * line.price).money(currency))")
                            .font(.subheadline.monospacedDigit())
                        Spacer()
                        Button { changeLine(line, 1) } label: { Image(systemName: "plus.circle") }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Убрать", role: .destructive) {
                        lines.removeAll { $0.itemId == line.itemId }
                        VectoHaptic.tap()
                    }
                }
            }.onDelete { lines.remove(atOffsets: $0) }
        }
        if !lines.isEmpty {
            Section("Оплата") {
                AmountField(title: "Скидка, \(Decimal.displayCurrency(currency))", value: $discount)
                Picker("Способ", selection: $method) {
                    Text("Наличные").tag("cash")
                    Text("Карта").tag("card")
                    Text("Перевод").tag("transfer")
                    Text("Наличные и карта").tag("split")
                }
                if method == "split" {
                    AmountField(title: "Наличные, \(Decimal.displayCurrency(currency))", value: $cashPart)
                    if let card = receipt?.payments.last {
                        LabeledContent("Карта", value: "\(card.amount.money(currency))").monospacedDigit()
                    }
                }
                if let receipt {
                Button { pay = true } label: {
                    Text("Провести · \(receipt.total.money(currency))").frame(maxWidth: .infinity)
                }.vectoAction().controlSize(.regular).disabled(!payable || !selected.isEmpty || working)
                    .confirmationDialog("Оплата получена?", isPresented: $pay, titleVisibility: .visible) {
                        Button("Провести чек") { Task { await checkout(receipt) } }
                    } message: { Text("\(receipt.total.money(currency)) · спишется со склада") }
                } else {
                    Text((try? TillReceipt(lines: lines, method: "cash", stock: stock)) == nil
                         ? "Проверьте цены и остатки в чеке."
                         : "Скидка должна быть меньше суммы. При смешанной оплате укажите часть наличными.")
                        .font(.footnote).foregroundStyle(Color.copper)
                }
            }
        }
    }

    private func bumpQuantity(_ delta: Decimal) {
        let current = Decimal.input(quantity) ?? 0
        quantity = max(1, current + delta).fieldText
        VectoHaptic.tap()
    }

    private func changeLine(_ line: TillReceipt.Line, _ delta: Decimal) {
        guard let row = stock.first(where: { $0.itemId == line.itemId }) else { return }
        let next = line.quantity + delta
        if next <= 0 {
            lines.removeAll { $0.itemId == line.itemId }
        } else if next <= row.quantity {
            if let index = lines.firstIndex(where: { $0.itemId == line.itemId }) {
                lines[index] = .init(itemId: line.itemId, quantity: next, price: line.price)
            }
        }
        VectoHaptic.tap()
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
                        status = "Оплата подтверждена · \(proof.total.money(currency))"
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
            recent = (try? await api.receiptHistory(day: WarehouseDate.key(Date()))) ?? recent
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
            checkoutKey = UUID()
            status = "Проведено · \(receipt.total.money(currency))"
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
