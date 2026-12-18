import SwiftUI
import LocalAuthentication

@MainActor
final class Workspace: ObservableObject {
    struct Snapshot {
        let access: Access
        let stock: [Material]
        let purchases: [Purchase]
        let production: [Production]
        let refreshed = Date()
    }

    @Published private(set) var data: Snapshot?
    @Published private(set) var challenge: String?
    @Published private(set) var busy = false
    @Published private(set) var locked = SessionKey.read() != nil
    @Published var alert: String?
    private var token: String?
    private var generation = UUID()

    func login(name: String, password: String, company: String, code: String) async {
        guard !busy, token == nil else { return }
        busy = true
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
            try SessionKey.save(session)
            token = session
            locked = false
            try await load()
        } catch {
            if generation == stamp { handle(error) }
        }
    }

    func lock() {
        generation = UUID()
        challenge = nil
        if token != nil || data != nil {
            token = nil
            data = nil
            locked = true
            alert = nil
        }
    }

    func unlock() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let stamp = generation
        do {
            let allowed = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Открыть склад VECTO")
            guard allowed, stamp == generation else { return }
            guard let session = SessionKey.read() else { throw StockError.expired }
            token = session
            locked = false
            try await load()
        } catch is LAError {
            alert = "Подтвердите вход на iPhone или войдите заново."
        } catch {
            if stamp == generation { handle(error) }
        }
    }

    func logout() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let session = token ?? SessionKey.read()
        lock()
        do {
            try SessionKey.clear()
            locked = false
            if let session { try await WarehouseAPI(token: session).signOut() }
        } catch {
            alert = locked ? "Не удалось удалить сеанс с устройства." : "Вы вышли на iPhone. Завершение сеанса на сервере не подтверждено."
        }
    }

    private func handle(_ error: Error) {
        if case StockError.expired = error {
            try? SessionKey.clear()
            token = nil
            locked = false
        }
        if token != nil { locked = true; token = nil }
        data = nil
        alert = (error as? StockError)?.errorDescription ?? StockError.unavailable.errorDescription
    }

    private func load() async throws {
        guard let token else { throw StockError.expired }
        let stamp = generation
        let api = WarehouseAPI(token: token)
        let access = try await api.access()
        async let stock: [Material] = access.allows("materials") ? api.stock() : []
        async let orders: [Purchase] = access.allows("purchases") ? api.purchases() : []
        async let jobs: [Production] = access.allows("production") ? api.production() : []
        let snapshot = try await Snapshot(access: access, stock: stock, purchases: orders, production: jobs)
        guard stamp == generation else { return }
        data = snapshot
    }

    func refresh() async {
        guard !busy, token != nil else { return }
        busy = true
        defer { busy = false }
        let stamp = generation
        do { try await load() }
        catch { if stamp == generation { handle(error) } }
    }

    func issue(_ plan: ReleasePlan) async {
        guard !busy, let token else { return }
        busy = true
        defer { busy = false }
        let api = WarehouseAPI(token: token)
        let stamp = generation
        var confirmed = false
        do {
            // Re-read on approval. Never auto-retry a write after a transport failure.
            let jobs = try await api.production()
            guard stamp == generation else { return }
            guard let job = jobs.first(where: { $0.id == plan.task.id }),
                  job.quantity == plan.task.quantity, job.name == plan.task.name, job.unit == plan.task.unit,
                  job.status == "pending", job.ingredients == plan.task.ingredients else { throw StockError.changed }
            try await api.issue(plan)
            confirmed = true
            try await load()
            guard stamp == generation else { return }
            alert = "Выпущено \(plan.amount.display) \(job.unit)" +
                (plan.remaining > 0 ? "\nОсталось \(plan.remaining.display) \(job.unit) · \(WarehouseDate.label(plan.day))" : "")
        } catch {
            guard stamp == generation else { return }
            if case StockError.expired = error { handle(error); return }
            let message = confirmed ? "Выпуск сохранён. Не удалось обновить список." :
                ((error as? StockError)?.errorDescription ?? "Нет подтверждения. Проверьте список перед повтором.")
            do { try await load() } catch { if generation == stamp { handle(error) } }
            if generation == stamp { alert = message }
        }
    }
}
