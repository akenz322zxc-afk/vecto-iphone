import SwiftUI
import LocalAuthentication
import Network

@MainActor
final class Workspace: ObservableObject {
    struct Snapshot {
        let access: Access
        let stock: [Material]
        let index: WarehouseIndex
        let attention: WarehouseAttention
        var purchases: [Purchase] { index.purchases }
        var production: [Production] { index.production }
        let products: [Material]?
        let partners: [Partner]?
        let partnersError: String?
        let settings: SettingsSummary?
        let recipes: [Recipe]?
        let supplierPrices: [String: [String: Decimal]]?
        let stockLots: StockLots?
        var sales: [Sale]? { index.sales }

        init(access: Access, stock: [Material], purchases: [Purchase], production: [Production],
             products: [Material]?, partners: [Partner]?, settings: SettingsSummary?, recipes: [Recipe]?, sales: [Sale]?, supplierPrices: [String: [String: Decimal]]? = nil, stockLots: StockLots? = nil, partnersError: String? = nil) {
            self.access = access
            self.stock = stock
            self.products = products
            self.partners = partners
            self.partnersError = partnersError
            self.settings = settings
            self.recipes = recipes
            self.supplierPrices = supplierPrices
            self.stockLots = stockLots
            let viewIndex = WarehouseIndex(purchases: purchases, production: production, sales: sales, partners: partners)
            index = viewIndex
            attention = WarehouseAttention(viewIndex, stock: stock, minimum: settings?.lowStockThreshold)
        }

        nonisolated static func prepare(access: Access, stock: [Material], purchases: [Purchase], production: [Production],
                                        products: [Material]?, partners: [Partner]?, settings: SettingsSummary?, recipes: [Recipe]?, sales: [Sale]?, supplierPrices: [String: [String: Decimal]]? = nil, stockLots: StockLots? = nil, partnersError: String? = nil) async -> Snapshot {
            Snapshot(access: access, stock: stock, purchases: purchases, production: production, products: products,
                     partners: partners, settings: settings, recipes: recipes, sales: sales, supplierPrices: supplierPrices, stockLots: stockLots, partnersError: partnersError)
        }
        let refreshed = Date()
        var currency: String { settings?.currency ?? "" }
        var minimum: Decimal? { settings?.lowStockThreshold }
        var waiting: [Purchase] { index.waiting }
        var pending: [Production] { index.pending }

        func supplier(_ order: Purchase) -> String {
            guard let id = order.counterpartyId?.value, !id.isEmpty, id != "0" else { return "Без поставщика" }
            return index.partnerNames[id] ?? "Поставщик №\(id)"
        }

        func replacing(stock: [Material]? = nil, products: [Material]? = nil) -> Snapshot {
            Snapshot(access: access, stock: stock ?? self.stock, purchases: purchases, production: production,
                     products: products ?? self.products, partners: partners, settings: settings, recipes: recipes,
                     sales: sales, supplierPrices: supplierPrices, stockLots: stockLots, partnersError: partnersError)
        }

        func removing(kind: String, id: String) -> Snapshot {
            switch kind {
            case "material":
                return replacing(stock: stock.filter { $0.id != id })
            case "product":
                return replacing(products: (products ?? []).filter { $0.id != id })
            case "purchase":
                return Snapshot(access: access, stock: stock, purchases: purchases.filter { String($0.id) != id },
                                production: production, products: products, partners: partners, settings: settings,
                                recipes: recipes, sales: sales, supplierPrices: supplierPrices, stockLots: stockLots,
                                partnersError: partnersError)
            case "sale":
                return Snapshot(access: access, stock: stock, purchases: purchases, production: production,
                                products: products, partners: partners, settings: settings, recipes: recipes,
                                sales: sales?.filter { String($0.id) != id }, supplierPrices: supplierPrices,
                                stockLots: stockLots, partnersError: partnersError)
            case "production":
                return Snapshot(access: access, stock: stock, purchases: purchases,
                                production: production.filter { $0.id != id }, products: products, partners: partners,
                                settings: settings, recipes: recipes, sales: sales, supplierPrices: supplierPrices,
                                stockLots: stockLots, partnersError: partnersError)
            case "recipe":
                return Snapshot(access: access, stock: stock, purchases: purchases, production: production,
                                products: products, partners: partners, settings: settings,
                                recipes: recipes?.filter { $0.serverId != id && $0.id != id && $0.id != "recipe:\(id)" },
                                sales: sales, supplierPrices: supplierPrices, stockLots: stockLots, partnersError: partnersError)
            case "partner":
                return Snapshot(access: access, stock: stock, purchases: purchases, production: production,
                                products: products, partners: partners?.filter { String($0.id) != id }, settings: settings,
                                recipes: recipes, sales: sales, supplierPrices: supplierPrices, stockLots: stockLots,
                                partnersError: partnersError)
            default:
                return self
            }
        }

        func contains(kind: String, id: String) -> Bool {
            switch kind {
            case "material": return stock.contains { $0.id == id }
            case "product": return products?.contains { $0.id == id } == true
            case "purchase": return purchases.contains { String($0.id) == id }
            case "sale": return sales?.contains { String($0.id) == id } == true
            case "production": return production.contains { $0.id == id }
            case "recipe": return recipes?.contains { $0.serverId == id || $0.id == id || $0.id == "recipe:\(id)" } == true
            case "partner": return partners?.contains { String($0.id) == id } == true
            default: return false
            }
        }
    }

    @Published private(set) var displayName: String?
    @Published private(set) var data: Snapshot?
    @Published private(set) var challenge: String?
    @Published private(set) var busy = false
    @Published private(set) var locked = false
    @Published private(set) var restoring = SessionKey.read() != nil
    @Published var alert: String?
    @Published var toast: String?
    @Published var loginError: String?
    @Published private(set) var stale = false
    @Published private(set) var live = false
    @Published private(set) var pulse = 0
    @Published private(set) var drafts: [SavedList] = []
    @Published private(set) var draftReadFailed = false
    private var loading = false
    private var authenticating = false
    private var biometrics: LAContext?
    private var unlockWork: Task<Void, Never>?
    private var stockWrite: Task<Void, Never>?
    private struct PendingStockWrite {
        let key: UUID
        let payload: StockCorrection
    }
    private var pendingStockWrites: [String: PendingStockWrite] = [:]
    static let faceIDKey = "vecto.faceid"
    static let faceIDTimeoutKey = FaceIDLockTimeout.storageKey
    static var lockTimeout: TimeInterval { FaceIDLockTimeout.seconds() }

    var faceIDEnabled: Bool { UserDefaults.standard.bool(forKey: Self.faceIDKey) }
    var hasSavedSession: Bool { SessionKey.read() != nil }
    private(set) var uiTesting = false
    private var pendingDeletes: Set<String> = []

    func installUITestDemo() {
        uiTesting = true
        restoring = false
        locked = false
        busy = false
        stale = false
        live = false
        displayName = UITestLaunch.sparse ? nil : "Демо склад"
        data = UITestLaunch.sparse ? Snapshot.uiTestSparse : Snapshot.uiTestDemo
        draftKey = "ui-test-demo"
    }

    func installPreviewSample() {
        uiTesting = true
        restoring = false
        locked = false
        busy = false
        stale = false
        live = false
        displayName = "Демо склад"
        data = Snapshot.uiTestDemo
        draftKey = "preview"
    }

    func monitorConnectivity() async {
        guard !uiTesting, token != nil else { return }
        let monitor = NWPathMonitor()
        let stream = AsyncStream<Bool>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            monitor.pathUpdateHandler = { path in continuation.yield(path.status == .satisfied) }
        }
        monitor.start(queue: DispatchQueue(label: "uz.vectoapp.reachability"))
        defer { monitor.cancel() }
        let stamp = generation
        var disconnected = false
        for await online in stream {
            guard stamp == generation, !Task.isCancelled else { return }
            if !online {
                disconnected = true
                stale = true
            } else if disconnected || stale {
                disconnected = false
                schedule(chat: true)
                schedule(chat: false)
            }
        }
    }

    private func refreshDrafts() {
        var loaded: [SavedList] = []
        var failed = false
        if let draftKey, let access = data?.access {
            for kind in [NewRecord.purchase, .production, .sale] where access.allows(kind.permission) {
                do {
                    if let saved = try LocalLists.read(kind, owner: draftKey) { loaded.append(saved) }
                } catch { failed = true }
            }
        }
        drafts = loaded
        draftReadFailed = failed || draftKey == nil
    }
    @Published private(set) var chatPulse = 0
    @Published private(set) var unread: Int?
    private var unreadID = UUID()

    func refreshUnread() async {
        guard let api = sessionAPI, let access = data?.access,
              access.hiddenSections?.contains("chat") != true else { unread = nil; return }
        let ticket = UUID()
        unreadID = ticket
        let stamp = generation
        do {
            let count = try await api.unreadGeneral()
            if ticket == unreadID && stamp == generation && !Task.isCancelled { unread = count }
        } catch {
            if case StockError.expired = error, stamp == generation { handle(error) }
        }
    }

    private func tolerate<T>(_ work: () async throws -> T) async throws -> T? {
        do { return try await work() }
        catch {
            if case StockError.expired = error { throw error }
            if case StockError.credentials = error { throw error }
            return nil
        }
    }

    func readChat(through id: Int64, peer: String? = nil) async {
        guard let api = sessionAPI, let access = data?.access,
              access.hiddenSections?.contains("chat") != true else { return }
        let stamp = generation
        do {
            try await api.readGeneral(through: id, peer: peer)
            if stamp == generation { await refreshUnread() }
        } catch { /* Keep the server count until the next refresh. */ }
    }

    private var scheduled: Task<Void, Never>?
    private var needsStock = false
    private var needsChat = false

    private func schedule(chat: Bool) {
        if chat { needsChat = true } else { needsStock = true }
        guard scheduled == nil else { return }
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(SyncPolicy.sseDebounceMilliseconds))
            guard let self, !Task.isCancelled else { return }
            scheduled = nil
            if needsChat { needsChat = false; chatPulse &+= 1 }
            guard needsStock else { return }
            if busy || loading { schedule(chat: false); return }
            needsStock = false
            await reconcile()
        }
    }
    private var token: String?
    private var webAccount: WebAccount?
    var webSession: WebSession? {
        guard let token, let account = webAccount, let role = data?.access.role else { return nil }
        return WebSession(token: token, account: WebAccount(id: account.id, username: account.username,
            role: role, fullName: account.fullName))
    }

    private(set) var draftKey: String?
    var sessionAPI: WarehouseAPI? { token.map { WarehouseAPI(token: $0) } }

    // Coalesce refreshes. An event never acknowledges or replays a write.
    func follow() async {
        guard !uiTesting, let api = sessionAPI else { return }
        let stamp = generation
        while !Task.isCancelled && generation == stamp {
            do {
                let bytes = try await api.events()
                live = true
                defer { bytes.task.cancel(); live = false }
                for try await line in bytes.lines {
                    guard !Task.isCancelled, generation == stamp else { return }
                    guard line.hasPrefix("data:") || line.hasPrefix(": connected") else { continue }
                    schedule(chat: line.contains("\"chat\""))
                }
            } catch {
                live = false
                guard !Task.isCancelled && generation == stamp else { return }
                if case StockError.expired = error { handle(error); return }
            }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled && generation == stamp { await reconcile() }
        }
    }

    func pollIfDisconnected() async {
        guard !uiTesting, !live else { return }
        await reconcile()
    }

    func refreshSoon() {
        schedule(chat: false)
    }

    func reconcile() async {
        guard !uiTesting, data != nil, !Task.isCancelled else { return }
        if busy || loading {
            needsStock = true
            return
        }
        let stamp = generation
        loading = true
        defer {
            loading = false
            if needsStock {
                needsStock = false
                schedule(chat: false)
            }
        }
        do {
            try await load()
            if generation == stamp { pulse &+= 1; chatPulse &+= 1 }
        } catch {
            guard stamp == generation, !Task.isCancelled else { return }
            if case StockError.expired = error { handle(error) }
            else if case StockError.forbidden = error { handle(error) }
            else { stale = true }
        }
    }

    private var flights: Set<String> = []
    private var writeKeys: [String: UUID] = [:]

    private func claim(_ flight: String) -> Bool {
        flights.insert(flight).inserted
    }

    private func release(_ flight: String) {
        flights.remove(flight)
    }

    private func stableKey(_ flight: String, fallback: UUID) -> UUID {
        if let existing = writeKeys[flight] { return existing }
        writeKeys[flight] = fallback
        return fallback
    }

    private func finishWrite(_ flight: String, conflict: Bool, success: Bool) {
        if success || conflict { writeKeys[flight] = nil }
    }

    private func conflictText(_ error: Error) -> String? {
        if case StockError.conflict(let message) = error { return message }
        if case StockError.changed = error { return SyncPolicy.conflictFallback }
        return nil
    }

    private func recoverConflict(_ error: Error, rollback: (() -> Void)? = nil) async -> Bool {
        guard let message = conflictText(error) else { return false }
        rollback?()
        loadID = UUID()
        do { try await load() }
        catch {
            if case StockError.expired = error { handle(error) }
            else { stale = true }
        }
        alert = message
        return true
    }

    private var generation = UUID()
    private var loadID = UUID()

    func restoreSession() async {
        guard !busy, token == nil, data == nil, let session = SessionKey.read() else {
            restoring = false
            return
        }
        restoring = true
        busy = true
        defer { busy = false; restoring = false }
        let stamp = generation
        displayName = SessionKey.displayName()
        webAccount = SessionKey.account()
        token = session
        locked = false
        loginError = nil
        do {
            try await load()
        } catch is CancellationError {
            return
        } catch {
            if generation == stamp { handle(error) }
        }
    }

    func login(name: String, password: String, company: String, code: String) async {
        guard !busy, token == nil else { return }
        loadID = UUID()
        busy = true
        loginError = nil
        defer { busy = false }
        let api = WarehouseAPI(token: nil)
        let stamp = generation
        do {
            let response: WarehouseAPI.Login
            if let challenge {
                response = try await api.verify(challenge: challenge, code: code)
            } else {
                response = try await api.signIn(username: name, password: password, company: company)
            }
            guard generation == stamp else { return }
            if response.mfaRequired == true, let next = response.challenge {
                challenge = next
                return
            }
            guard response.success, let session = response.token, !session.isEmpty else { throw StockError.credentials }
            challenge = nil
            let fullName = response.user?.fullName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = fullName.isEmpty ? response.user?.username ?? name : fullName
            if let id = response.user?.id, id > 0, let username = response.user?.username, let role = response.user?.role {
                webAccount = WebAccount(id: id, username: username, role: role, fullName: response.user?.fullName)
            }
            try SessionKey.save(session, name: label, account: webAccount)
            displayName = label
            token = session
            locked = false
            try await load()
        } catch {
            if generation == stamp {
                loginError = (error as? StockError)?.errorDescription ?? "Не удалось войти. Проверьте логин, пароль и связь."
                handle(error)
            }
        }
    }

    func lock() {
        biometrics?.invalidate()
        biometrics = nil
        webAccount = nil
        unread = nil
        displayName = nil
        draftKey = nil
        drafts = []
        draftReadFailed = false
        generation = UUID()
        scheduled?.cancel()
        scheduled = nil
        needsStock = false
        needsChat = false
        challenge = nil
        if token != nil || data != nil {
            token = nil
            data = nil
            locked = faceIDEnabled && SessionKey.read() != nil
            alert = nil
        }
    }

    func unlock() async {
        if let unlockWork {
            await unlockWork.value
            return
        }
        let work = Task { @MainActor in
            await self.runUnlock()
        }
        unlockWork = work
        await work.value
        if unlockWork == work { unlockWork = nil }
    }

    private func runUnlock() async {
        guard !busy, !authenticating else { return }
        authenticating = true
        loadID = UUID()
        busy = true
        defer {
            busy = false
            authenticating = false
            biometrics = nil
        }
        let stamp = generation
        do {
            let context = LAContext()
            biometrics = context
            context.localizedCancelTitle = "Отмена"
            var policyError: NSError?
            // Face ID with automatic passcode fallback so a failed scan never locks the user out.
            _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &policyError)
            let allowed = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Открыть склад VECTO")
            guard allowed, stamp == generation else { return }
            guard let session = SessionKey.read() else { throw StockError.expired }
            displayName = SessionKey.displayName()
            webAccount = SessionKey.account()
            token = session
            loginError = nil
            locked = false
            restoring = true
            try await finishUnlockLoad(stamp: stamp)
            restoring = false
        } catch is CancellationError {
            restoring = false
            if data == nil, SessionKey.read() != nil {
                token = nil
                locked = faceIDEnabled
            }
        } catch let err as LAError {
            restoring = false
            if err.code != .userCancel && err.code != .appCancel && err.code != .systemCancel {
                loginError = "Не удалось подтвердить Face ID. Попробуйте ещё раз или войдите заново."
            }
        } catch {
            restoring = false
            if stamp == generation { handleUnlockFailure(error) }
        }
    }

    private func finishUnlockLoad(stamp: UUID) async throws {
        var lastError: Error?
        for round in 0..<2 {
            do {
                try await load()
                guard stamp == generation else { return }
                if data != nil { return }
            } catch is CancellationError {
                lastError = CancellationError()
                if round == 0 { continue }
                throw CancellationError()
            } catch {
                lastError = error
                if case StockError.expired = error { throw error }
                if round == 0 && isTransientLoadFailure(error) { continue }
                throw error
            }
        }
        if stamp == generation && data == nil {
            throw lastError ?? StockError.unavailable
        }
    }

    private func isTransientLoadFailure(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if case StockError.unavailable = error { return true }
        if let url = error as? URLError { return url.code != .cancelled }
        return false
    }

    private func handleUnlockFailure(_ error: Error) {
        if error is CancellationError { return }
        if case StockError.expired = error {
            handle(error)
            return
        }
        token = nil
        data = nil
        restoring = false
        locked = faceIDEnabled && SessionKey.read() != nil
        let message = (error as? StockError)?.errorDescription ?? StockError.unavailable.errorDescription
        if loginError == nil { loginError = message }
    }

    func prepareLaunch() async {
        if uiTesting { return }
        if faceIDEnabled, hasSavedSession {
            locked = true
            restoring = false
            return
        }
        await restoreSession()
    }

    func logout() async {
        guard !busy else { return }
        loadID = UUID()
        busy = true
        defer { busy = false }
        let session = token ?? SessionKey.read()
        let owner = draftKey
        DailyReminder.cancel()
        lock()
        do {
            try SessionKey.clear()
            if let owner { LocalLists.clear(owner) }
            locked = false
            if let session { try await WarehouseAPI(token: session).signOut() }
        } catch {
            alert = locked ? "Не удалось удалить сеанс с устройства." : "Вы вышли на iPhone. Завершение сеанса на сервере не подтверждено."
        }
    }

    private func handle(_ error: Error) {
        webAccount = nil
        displayName = nil
        draftKey = nil
        drafts = []
        draftReadFailed = false
        if case StockError.expired = error {
            try? SessionKey.clear()
            token = nil
            locked = false
        }
        if token != nil { locked = faceIDEnabled; token = nil }
        data = nil
        restoring = false
        let message = (error as? StockError)?.errorDescription ?? StockError.unavailable.errorDescription
        if loginError == nil { loginError = message }
        alert = message
    }

    private func load() async throws {
        guard let token else { throw StockError.expired }
        let attempt = UUID()
        loadID = attempt
        let stamp = generation
        let api = WarehouseAPI(token: token)
        let access = try await api.access()
        if draftKey == nil || webAccount == nil {
            let profile = try await tolerate { try await api.phoneWorkspace() }
            guard stamp == generation, attempt == loadID else { return }
            if draftKey == nil, let key = profile?.draftKey {
                try LocalLists.adoptSessionDrafts(token, owner: key)
                draftKey = key
            }
            if webAccount == nil, let id = profile?.userID, let role = access.role {
                let name = displayName ?? "Сотрудник"
                webAccount = WebAccount(id: id, username: name, role: role, fullName: name)
            }
        }
        async let stock: [Material] = access.allows("materials") ? api.stock() : []
        async let orders: [Purchase] = access.allows("purchases") ? api.purchases() : []
        async let jobs: [Production] = access.allows("production") ? api.production() : []
        async let settings = tolerate { try await api.settings() }
        async let products: [Material]? = access.allows("products") ? tolerate { try await api.products() } : nil
        async let recipes: [Recipe]? = access.allows("recipes") ? tolerate { try await api.recipes() } : nil
        async let supplierPrices = access.allows("purchases") ? tolerate { try await api.supplierPrices() } : nil
        async let stockLots = access.allows("materials") ? tolerate { try await api.stockLots() } : nil
        async let sales: [Sale]? = access.allows("sales") ? tolerate { try await api.sales() } : nil
        var partners: [Partner]? = access.allows("counterparties") ? data?.partners : nil
        var partnersError: String? = nil
        if access.allows("counterparties") {
            do {
                partners = try await api.partners()
            } catch {
                if case StockError.expired = error { throw error }
                if case StockError.credentials = error { throw error }
                partnersError = (error as? LocalizedError)?.errorDescription ?? "Не удалось загрузить контрагентов."
                if partners == nil { partners = data?.partners }
            }
        }
        let snapshot = try await Snapshot.prepare(access: access, stock: stock, purchases: orders, production: jobs,
                                          products: products, partners: partners, settings: settings, recipes: recipes, sales: sales, supplierPrices: supplierPrices, stockLots: stockLots, partnersError: partnersError)
        guard stamp == generation, attempt == loadID else { return }
        stale = false
        let permissionsChanged = data?.access.sections != snapshot.access.sections || data?.access.hiddenSections != snapshot.access.hiddenSections
        let firstLoad = data == nil
        data = reconcilePendingDeletes(snapshot)
        if firstLoad || permissionsChanged || draftReadFailed { refreshDrafts() }
    }

    func refresh() async { await reconcile() }

    func applyOptimisticStock(_ payload: StockCorrection, product: Bool) -> Material? {
        guard let snapshot = data else { return nil }
        if product {
            guard var rows = snapshot.products, let index = rows.firstIndex(where: { $0.name == payload.name }) else { return nil }
            let previous = rows[index]
            rows[index] = previous.replacing(quantity: payload.change.map { previous.quantity + $0 }, price: payload.price)
            data = snapshot.replacing(products: rows)
            return previous
        }
        var rows = snapshot.stock
        guard let index = rows.firstIndex(where: { $0.name == payload.name }) else { return nil }
        let previous = rows[index]
        rows[index] = previous.replacing(quantity: payload.change.map { previous.quantity + $0 }, price: payload.basePrice ?? payload.price)
        data = snapshot.replacing(stock: rows)
        return previous
    }

    func rollbackStock(_ previous: Material, product: Bool) {
        guard let snapshot = data else { return }
        if product {
            guard var rows = snapshot.products, let index = rows.firstIndex(where: { $0.name == previous.name }) else { return }
            rows[index] = previous
            data = snapshot.replacing(products: rows)
        } else {
            var rows = snapshot.stock
            guard let index = rows.firstIndex(where: { $0.name == previous.name }) else { return }
            rows[index] = previous
            data = snapshot.replacing(stock: rows)
        }
    }

    func correct(_ payload: StockCorrection, product: Bool, key: UUID) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let task = Task { @MainActor in
                do {
                    try await self.performCorrect(payload, product: product, key: key)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            stockWrite = task
        }
    }

    private func performCorrect(_ payload: StockCorrection, product: Bool, key: UUID) async throws {
        let flight = "stock:\(product ? "p" : "m"):\(payload.name)"
        guard claim(flight) else { throw StockError.unavailable }
        defer { release(flight) }
        if uiTesting {
            guard data?.access.allows(product ? "products" : "materials") == true else { throw StockError.unavailable }
            _ = applyOptimisticStock(payload, product: product)
            return
        }
        guard !stale, let api = sessionAPI, let data,
              data.access.allows(product ? "products" : "materials") else { throw StockError.unavailable }
        let stamp = generation
        loadID = UUID()
        let previous = applyOptimisticStock(payload, product: product)
        let operation = stockOperationKey(flight, payload: payload, fallback: key)
        do {
            try await api.correct(payload, product: product, key: operation)
            pendingStockWrites[flight] = nil
            finishWrite(flight, conflict: false, success: true)
        } catch is CancellationError {
            if generation == stamp, let previous { rollbackStock(previous, product: product) }
            throw CancellationError()
        } catch {
            if generation == stamp, let previous { rollbackStock(previous, product: product) }
            if isAmbiguousWriteFailure(error) {
                await refreshStockRevisions(product: product)
            }
            if await recoverConflict(error, rollback: nil) {
                pendingStockWrites[flight] = nil
                finishWrite(flight, conflict: true, success: false)
            }
            throw error
        }
        guard generation == stamp else { return }
        refreshSoon()
    }

    private func stockOperationKey(_ flight: String, payload: StockCorrection, fallback: UUID) -> UUID {
        if let pending = pendingStockWrites[flight], pending.payload == payload {
            return pending.key
        }
        let key = pendingStockWrites[flight] == nil ? fallback : UUID()
        pendingStockWrites[flight] = PendingStockWrite(key: key, payload: payload)
        return key
    }

    private func isAmbiguousWriteFailure(_ error: Error) -> Bool {
        if case StockError.unavailable = error { return true }
        if let url = error as? URLError {
            switch url.code {
            case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                return true
            default:
                return false
            }
        }
        return false
    }

    private func refreshStockRevisions(product: Bool) async {
        guard let api = sessionAPI else { return }
        do {
            if product {
                let rows = try await api.products()
                guard let snapshot = data else { return }
                data = snapshot.replacing(products: rows)
            } else {
                let rows = try await api.stock()
                guard let snapshot = data else { return }
                data = snapshot.replacing(stock: rows)
            }
        } catch {
            if case StockError.expired = error { handle(error) }
            else { stale = true }
        }
    }

    func setSupplierPrice(material: String, supplier: Int64, price: Decimal, expected: Decimal?, key: UUID) async throws {
        let flight = "price:\(supplier):\(material)"
        guard claim(flight) else { throw StockError.unavailable }
        defer { release(flight) }
        guard !busy, !stale, let api = sessionAPI, data?.access.allows("purchases") == true else { throw StockError.unavailable }
        busy = true
        let stamp = generation
        loadID = UUID()
        defer { busy = false }
        let latest = try await api.supplierPrices()
        guard generation == stamp, latest[String(supplier)]?[material] == expected else {
            _ = await recoverConflict(StockError.changed)
            throw StockError.changed
        }
        let operation = stableKey(flight, fallback: key)
        do {
            try await api.setSupplierPrice(material: material, supplier: supplier, price: price, key: operation)
            finishWrite(flight, conflict: false, success: true)
        } catch {
            if await recoverConflict(error) { finishWrite(flight, conflict: true, success: false) }
            throw error
        }
        if generation == stamp {
            do { try await load() } catch { stale = true; alert = "Цена сохранена. Обновите список при появлении связи." }
        }
    }

    func savedList(_ kind: NewRecord) throws -> SavedList? {
        guard let draftKey, data?.access.allows(kind.permission) == true else { throw StockError.forbidden }
        return try LocalLists.read(kind, owner: draftKey)
    }

    func saveList(_ list: SavedList?, kind: NewRecord) throws {
        guard let draftKey, !busy, data?.access.allows(kind.permission) == true else { throw StockError.forbidden }
        try LocalLists.write(list, kind: kind, owner: draftKey)
        refreshDrafts()
    }

    func submit(_ batch: DocumentBatch, addition: PurchaseAddition? = nil) async {
        guard let draft = batch.records.first else { return }
        guard !busy, let token, let draftKey, data?.access.allows(draft.kind.permission) == true else { return }
        let api = WarehouseAPI(token: token)
        let stamp = generation
        loadID = UUID()
        busy = true
        defer {
            busy = false
            if generation == stamp { refreshDrafts() }
        }
        var sent = false
        var confirmation: String?
        do {
            guard try LocalLists.read(draft.kind, owner: draftKey)?.uncertain != true else {
                alert = "Сначала сверьте предыдущую отправку."
                return
            }
            let saved = try SavedList(records: batch.records)
            try LocalLists.write(saved, kind: draft.kind, owner: draftKey)
            if stale {
                alert = "Сохранено на iPhone · \(batch.records.count) стр. Проверьте список после восстановления связи."
                return
            }
            var rejected: SavedList?
            if draft.kind == .production {
                async let recipeRequest = api.recipes()
                async let stockRequest = api.stock()
                let (recipes, stock) = try await (recipeRequest, stockRequest)
                for record in batch.records {
                    guard let recipe = record.recipe else { throw StockError.changed }
                    let matches = recipes.filter { $0.name.caseInsensitiveCompare(recipe.name) == .orderedSame }
                    guard matches == [recipe] else { throw StockError.changed }
                    let required = try recipe.requirements(for: record.payload.quantity, stock: stock, replacements: record.replacements)
                    let units = required.map { part in stock.first { $0.name == part.material }?.unit ?? "" }
                    guard required == record.payload.ingredients, units == record.stockUnits else { throw StockError.changed }
                }
            }
            guard stamp == generation else { return }
            guard !stale else {
                alert = "Связь прервалась. Список сохранён на iPhone."
                return
            }
            if let addition {
                guard batch.records.count == 1, draft.sameOrder(addition.original),
                      draft.payload.quantity == addition.appendQuantity else { throw StockError.changed }
            }
            try LocalLists.write(SavedList(records: batch.records, uncertain: true), kind: draft.kind, owner: draftKey)
            sent = true
            if let addition {
                try await api.append(addition)
                confirmation = "Заказ обновлён · \(addition.after.display) \(addition.original.unit ?? "")"
            } else if batch.records.count == 1 {
                try await api.create(draft)
                confirmation = draft.kind == .production ? "Задание создано" : "Заказ создан"
            } else {
                let receipt = try await api.create(batch)
                confirmation = try batch.summary(receipt)
                rejected = try saved.remaining(after: receipt)
            }
            try LocalLists.write(rejected, kind: draft.kind, owner: draftKey)
            if rejected != nil { confirmation = (confirmation ?? "") + "\nОтклонённые строки оставлены в черновике." }
            if generation == stamp { alert = confirmation }
            refreshSoon()
        } catch {
            guard generation == stamp else { return }
            if case StockError.expired = error { handle(error); return }
            if let confirmation { alert = confirmation + "\nОбновите список вручную."; return }
            if case StockError.forbidden = error { alert = StockError.forbidden.errorDescription; return }
            if await recoverConflict(error) { return }
            let message = sent ? "Нет подтверждения. Сверьте документы перед новой отправкой." : "Не удалось подготовить документы. Проверьте черновик и связь."
            do { try await load() } catch {
                if case StockError.expired = error, generation == stamp { handle(error); return }
            }
            if generation == stamp { alert = message }
        }
    }

    func receive(_ plan: ReceivingPlan) async {
        CrashReporter.shared.breadcrumb("save.receive")
        if uiTesting {
            applyLocalReceive(plan.purchase)
            return
        }
        guard !stale else {
            alert = "Сначала обновите данные. Операция не отправлена."
            return
        }
        let flight = "purchase:\(plan.purchase.id)"
        guard claim(flight) else { return }
        defer { release(flight) }
        guard !busy, let token, data?.access.allows("purchases") == true else { return }
        let api = WarehouseAPI(token: token)
        let stamp = generation
        loadID = UUID()
        busy = true
        defer { busy = false }
        var sent = false
        let operation = stableKey(flight, fallback: plan.operation)
        do {
            let fresh = try await api.purchases()
            guard generation == stamp else { return }
            try plan.check(fresh)
            sent = true
            try await api.receive(plan, operation: operation)
            finishWrite(flight, conflict: false, success: true)
        } catch {
            guard stamp == generation else { return }
            if case StockError.expired = error { handle(error); return }
            if case StockError.forbidden = error { alert = StockError.forbidden.errorDescription; return }
            if await recoverConflict(error) {
                finishWrite(flight, conflict: true, success: false)
                return
            }
            if !sent {
                do { try await load() } catch { if stamp == generation { handle(error) }; return }
                if stamp == generation { alert = "Не удалось сверить закупку. Проверьте список перед приёмкой." }
                return
            }
        }
        // A successful response can be a no-op. Reconcile without repeating the POST.
        do {
            try await load()
            guard stamp == generation else { return }
            if let row = data?.purchases.first(where: { $0.id == plan.purchase.id }), row.received {
                alert = "Принято · \(row.materialName)\n\(row.quantity.display) \(row.unit ?? "") · \(WarehouseDate.label(row.eventDate))"
            } else {
                alert = "Приёмка не подтверждена. Обновите закупки перед повтором."
            }
        } catch {
            guard stamp == generation else { return }
            if case StockError.expired = error { handle(error); return }
            alert = "Не удалось проверить приёмку. Обновите закупки перед повтором."
        }
    }

    private func applyLocalReceive(_ purchase: Purchase) {
        guard var snapshot = data, purchase.canReceive else { return }
        let purchases = snapshot.purchases.map { row in
            row.id == purchase.id
                ? Purchase(id: row.id, received: true, receivedDate: row.date, materialName: row.materialName, quantity: row.quantity, unit: row.unit, date: row.date, price: row.price, counterpartyId: row.counterpartyId, total: row.total)
                : row
        }
        let stock = snapshot.stock.map { item in
            item.name == purchase.materialName ? item.replacing(quantity: item.quantity + purchase.quantity, price: item.price) : item
        }
        data = Snapshot(access: snapshot.access, stock: stock, purchases: purchases, production: snapshot.production,
                        products: snapshot.products, partners: snapshot.partners, settings: snapshot.settings, recipes: snapshot.recipes,
                        sales: snapshot.sales, supplierPrices: snapshot.supplierPrices, stockLots: snapshot.stockLots, partnersError: snapshot.partnersError)
    }

    func ship(_ plan: ShipmentPlan) async {
        CrashReporter.shared.breadcrumb("save.ship")
        guard !stale else {
            alert = "Сначала обновите данные. Операция не отправлена."
            return
        }
        let flight = "sale:\(plan.sale.id)"
        guard claim(flight) else { return }
        defer { release(flight) }
        guard !busy, let token, let access = data?.access,
              access.allows("sales"), access.allows("products") else { return }
        loadID = UUID()
        busy = true
        defer { busy = false }
        let stamp = generation
        let api = WarehouseAPI(token: token)
        var attempted = false
        let operation = stableKey(flight, fallback: plan.operation)
        do {
            async let sales = api.sales()
            async let products = api.products()
            try await plan.check(sales, products: products)
            guard generation == stamp else { return }
            attempted = true
            try await api.ship(plan, operation: operation)
            finishWrite(flight, conflict: false, success: true)
        } catch {
            guard generation == stamp else { return }
            if case StockError.expired = error { handle(error); return }
            if case StockError.forbidden = error { alert = StockError.forbidden.errorDescription; return }
            if await recoverConflict(error) {
                finishWrite(flight, conflict: true, success: false)
                return
            }
        }
        do {
            try await load()
            guard generation == stamp else { return }
            if let row = data?.sales?.first(where: { $0.id == plan.sale.id }), row.shipped {
                alert = "Отгружено · \(row.productName)\n\(row.quantity.display) \(row.unit ?? "")"
            } else {
                alert = attempted ? "Нет подтверждения отгрузки. Проверьте продажу перед повтором." :
                    "Не удалось сверить продажу и остаток. Проверьте обновлённые данные."
            }
        } catch {
            guard generation == stamp else { return }
            if case StockError.expired = error { handle(error); return }
            alert = "Проверьте статус продажи перед повторной отгрузкой."
        }
    }

    func removeDocument(kind: String, id: String, permission: String) async {
        guard data?.access.allows(permission) == true, let snapshot = data else { return }
        let token = "\(kind):\(id)"
        pendingDeletes.insert(token)
        data = snapshot.removing(kind: kind, id: id)
        if uiTesting { return }
        guard !stale, !busy, let api = sessionAPI else {
            pendingDeletes.remove(token)
            data = snapshot
            alert = "Не удалось удалить запись."
            return
        }
        busy = true
        defer { busy = false }
        do {
            switch kind {
            case "recipe": try await api.deleteRecipe(id)
            case "partner":
                guard let partner = Int64(id) else { throw StockError.invalid }
                try await api.deletePartner(partner)
            case "purchase":
                guard let purchase = Int64(id) else { throw StockError.invalid }
                try await api.deletePurchase(purchase)
            case "sale":
                guard let sale = Int64(id) else { throw StockError.invalid }
                try await api.deleteSale(sale)
            case "production": try await api.deleteProduction(id)
            case "material", "product":
                break
            default: throw StockError.invalid
            }
            try await load()
            if data?.contains(kind: kind, id: id) != true {
                pendingDeletes.remove(token)
            }
            alert = "Запись удалена"
        } catch {
            pendingDeletes.remove(token)
            data = snapshot
            if case StockError.expired = error { handle(error); return }
            alert = (error as? LocalizedError)?.errorDescription ?? "Не удалось удалить запись."
        }
    }

    func reconcilePendingDeletes(_ snapshot: Snapshot) -> Snapshot {
        var next = snapshot
        for token in pendingDeletes {
            let parts = token.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if next.contains(kind: parts[0], id: parts[1]) {
                next = next.removing(kind: parts[0], id: parts[1])
            } else {
                pendingDeletes.remove(token)
            }
        }
        return next
    }

    func savePartner(_ draft: PartnerDraft, id: Int64?) async throws {
        guard let api = sessionAPI else { throw StockError.unavailable }
        if let id { try await api.updatePartner(id, draft: draft) }
        else { try await api.addPartner(draft) }
        refreshSoon()
    }

    func recordPayment(partner: Int64, amount: Decimal, note: String?, paidOut: Bool, key: UUID) async throws {
        guard let api = sessionAPI else { throw StockError.unavailable }
        try await api.addPayment(partner: partner, amount: amount, note: note, paidOut: paidOut, key: key)
        refreshSoon()
    }

    func receiveAll(_ rows: [Purchase]) async {
        let pending = rows.filter(\.canReceive)
        guard !pending.isEmpty else { return }
        for row in pending {
            await receive(ReceivingPlan(purchase: row))
            if stale { break }
        }
        if pending.count > 1 { alert = "Приёмка списка завершена. Проверьте закупки." }
    }

    func shipAll(_ rows: [Sale], products: [Material]) async {
        let pending = rows.filter { !$0.shipped }
        guard !pending.isEmpty else { return }
        for row in pending {
            guard let plan = try? ShipmentPlan(sale: row, products: products) else { continue }
            await ship(plan)
            if stale { break }
        }
        if pending.count > 1 { alert = "Отгрузка списка завершена. Проверьте продажи." }
    }

    @discardableResult
    func issue(_ plan: ReleasePlan) async -> Bool {
        CrashReporter.shared.breadcrumb("save.issue")
        if uiTesting {
            busy = true
            try? await Task.sleep(for: .milliseconds(700))
            busy = false
            toast = "Выпущено \(plan.amount.display) \(plan.task.unit)"
            return true
        }
        guard !stale else {
            alert = "Сначала обновите данные. Операция не отправлена."
            return false
        }
        let flight = "production:\(plan.task.id)"
        guard claim(flight) else { return false }
        defer { release(flight) }
        guard !busy, let token else { return false }
        loadID = UUID()
        busy = true
        defer { busy = false }
        let api = WarehouseAPI(token: token)
        let stamp = generation
        var confirmed = false
        let operation = stableKey(flight, fallback: plan.operation)
        do {
            // Re-read on approval. Never auto-retry a write after a transport failure.
            let jobs = try await api.production()
            guard stamp == generation else { return false }
            guard let job = jobs.first(where: { $0.id == plan.task.id }),
                  job.quantity == plan.task.quantity, job.name == plan.task.name, job.unit == plan.task.unit,
                  job.status == "pending", job.ingredients == plan.task.ingredients else { throw StockError.changed }
            try await api.issue(plan, operation: operation)
            finishWrite(flight, conflict: false, success: true)
            confirmed = true
            try await load()
            guard stamp == generation else { return true }
            toast = "Выпущено \(plan.amount.display) \(job.unit)" +
                (plan.remaining > 0 ? " · осталось \(plan.remaining.display) \(job.unit)" : "")
            return true
        } catch {
            guard stamp == generation else { return confirmed }
            if case StockError.expired = error { handle(error); return confirmed }
            if await recoverConflict(error) {
                finishWrite(flight, conflict: true, success: false)
                return false
            }
            let message = confirmed ? "Выпуск сохранён. Не удалось обновить список." :
                ((error as? StockError)?.errorDescription ?? "Нет подтверждения. Проверьте список перед повтором.")
            do { try await load() } catch { if generation == stamp { handle(error) } }
            if generation == stamp { alert = message }
            return confirmed
        }
    }
}
