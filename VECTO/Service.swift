import Foundation
import Security
import CryptoKit

struct WebAccount: Codable {
    let id: Int64
    let username: String
    let role: String
    let fullName: String?
}

struct WebSession {
    let token: String
    let account: WebAccount
}

// Keep the warehouse session on this device. Passwords and verification codes never go into Keychain.
enum SessionKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "uz.vectoapp.warehouse.stable",
         kSecAttrAccount as String: "active"]
    }
    private struct Saved: Codable {
        let token: String
        let displayName: String?
        var account: WebAccount? = nil
    }
    private static func readEntry() -> Saved? {
        var request = query
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        if let saved = try? JSONDecoder().decode(Saved.self, from: data) { return saved }
        return String(data: data, encoding: .utf8).map { Saved(token: $0, displayName: nil) }
    }
    static func read() -> String? { readEntry()?.token }
    static func displayName() -> String? { readEntry()?.displayName }
    static func account() -> WebAccount? { readEntry()?.account }
    static func save(_ token: String, name: String?, account: WebAccount? = nil) throws {
        try clear()
        var entry = query
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        entry[kSecValueData as String] = try JSONEncoder().encode(Saved(token: token, displayName: name, account: account))
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw StockError.failed }
    }
    static func clear() throws {
        let result = SecItemDelete(query as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw StockError.failed }
    }
}

private final class SameOrigin: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct WarehouseAPI {
    struct Login: Decodable {
        struct Account: Decodable {
            let fullName: String?
            let username: String?
            let role: String?
            let id: Int64?
            enum CodingKeys: String, CodingKey { case fullName, username, role, id }
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                fullName = try fields.decodeIfPresent(String.self, forKey: .fullName)
                username = try fields.decodeIfPresent(String.self, forKey: .username)
                role = try fields.decodeIfPresent(String.self, forKey: .role)
                id = (try? fields.decode(Int64.self, forKey: .id)) ??
                    (try? fields.decode(String.self, forKey: .id)).flatMap { Int64($0) }
            }
        }
        let user: Account?
        let success: Bool
        let token: String?
        let mfaRequired: Bool?
        let challenge: String?
    }
    private struct Receipt: Decodable { let success: Bool }
    private static let connection: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.httpCookieStorage = nil
        settings.timeoutIntervalForRequest = 25
        return URLSession(configuration: settings, delegate: SameOrigin(), delegateQueue: nil)
    }()

    let token: String?
    private func request<T: Decodable>(_ path: String, body: Data? = nil, operation: UUID? = nil, method: String = "POST") async throws -> T {
        guard let url = URL(string: "https://sklad.vectoapp.uz/api/" + path) else { throw StockError.invalid }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = method
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if method != "POST" {
            request.httpMethod = method
        }
        if let operation { request.setValue(operation.uuidString, forHTTPHeaderField: "Idempotency-Key") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.connection.data(for: request)
        } catch {
            throw Self.mapTransport(error)
        }
        guard let http = response as? HTTPURLResponse else { throw StockError.unavailable }
        if path.hasPrefix("orders"), [400, 404, 409].contains(http.statusCode),
           let notice = try? JSONDecoder().decode(OrderNotice.self, from: data) { throw notice }
        switch http.statusCode {
        case 200...299:
            if http.statusCode == 204 || data.isEmpty {
                if let receipt = Receipt(success: true) as? T { return receipt }
                if data.isEmpty { throw StockError.failed }
            }
            if T.self == PartnerList.self, let decoded = try? Partner.decodeList(from: data) as? T { return decoded }
            if let decoded = try? JSONDecoder().decode(T.self, from: data) { return decoded }
            if T.self == Receipt.self, let receipt = Receipt(success: true) as? T { return receipt }
            return try JSONDecoder().decode(T.self, from: data)
        case 401: throw token == nil ? StockError.credentials : StockError.expired
        case 403: throw StockError.forbidden
        case 409: throw Self.conflictError(from: data)
        case 400 where token == nil: throw StockError.credentials
        default: throw Self.serverError(from: data, status: http.statusCode)
        }
    }
    func signIn(username: String, password: String, company: String) async throws -> Login {
        var fields = ["username": username, "password": password]
        if !company.isEmpty { fields["company"] = company }
        return try await request("auth/login", body: JSONEncoder().encode(fields))
    }
    func verify(challenge: String, code: String) async throws -> Login {
        try await request("auth/login/mfa", body: JSONEncoder().encode(["challenge": challenge, "code": code]))
    }
    func signOut() async throws {
        let _: Receipt = try await request("auth/logout", body: Data("{}".utf8))
    }
    func phoneWorkspace() async throws -> PhoneWorkspace { try await request("phone/session") }
    func access() async throws -> Access { try await request("auth/access") }
    func stock() async throws -> [Material] { try await request("materials?revisions=1") }
    func correct(_ payload: StockCorrection, product: Bool, key: UUID) async throws {
        let body = try JSONEncoder().encode(payload)
        if product {
            let _: Material = try await request("products", body: body, operation: key)
        } else {
            let result: Receipt = try await request("materials/update", body: body, operation: key)
            guard result.success else { throw StockError.failed }
        }
    }
    func supplierPrices() async throws -> [String: [String: Decimal]] { try await request("supplier-prices") }
    func stockLots() async throws -> StockLots { try await request("materials/lots") }
    func setSupplierPrice(material: String, supplier: Int64, price: Decimal, key: UUID) async throws {
        struct Fields: Encodable {
            let materialName: String
            let counterpartyId: Int64
            let price: Decimal
        }
        let body = try JSONEncoder().encode(Fields(materialName: material, counterpartyId: supplier, price: price))
        let result: Receipt = try await request("supplier-prices", body: body, operation: key)
        guard result.success else { throw StockError.failed }
    }
    func purchases() async throws -> [Purchase] { try await request("supply-purchases") }
    func production() async throws -> [Production] { try await request("production") }

    func recipes() async throws -> [Recipe] { try await request("recipes") }
    func sales() async throws -> [Sale] { try await request("product-sales") }

    func create(_ batch: DocumentBatch) async throws -> DocumentBatch.Receipt {
        guard let kind = batch.records.first?.kind else { throw StockError.invalid }
        let endpoint: String
        switch kind {
        case .purchase: endpoint = "supply-purchases/batch"
        case .production: endpoint = "production/batch"
        case .sale: endpoint = "product-sales/batch"
        }
        let body = try JSONEncoder().encode(["items": batch.records.map(\.payload)])
        return try await request(endpoint, body: body, operation: batch.operation)
    }

    func create(_ draft: RecordDraft) async throws {
        let body = try JSONEncoder().encode(draft.payload)
        switch draft.kind {
        case .production:
            let _: Production = try await request("production", body: body, operation: draft.operation)
        case .purchase:
            let _: Purchase = try await request("supply-purchases", body: body, operation: draft.operation)
        case .sale:
            let _: Sale = try await request("product-sales", body: body, operation: draft.operation)
        }
    }

    func products() async throws -> [Material] { try await request("products?revisions=1") }
    func partners() async throws -> [Partner] {
        let list: PartnerList = try await request("counterparties")
        return list.rows
    }
    func settings() async throws -> SettingsSummary { try await request("settings") }

    func append(_ addition: PurchaseAddition) async throws {
        let result: Receipt = try await request("supply-purchases/\(addition.original.id)",
                                               body: JSONEncoder().encode(addition), operation: addition.operation, method: "PATCH")
        guard result.success else { throw StockError.failed }
    }

    func receive(_ plan: ReceivingPlan, operation: UUID? = nil) async throws {
        let result: Receipt = try await request("supply-purchases/\(plan.purchase.id)/receive",
                                               body: Data("{}".utf8), operation: operation ?? plan.operation)
        guard result.success else { throw StockError.failed }
    }

    func ship(_ plan: ShipmentPlan, operation: UUID? = nil) async throws {
        let result: Receipt = try await request("product-sales/\(plan.sale.id)/ship",
                                               body: Data("{}".utf8), operation: operation ?? plan.operation)
        guard result.success else { throw StockError.failed }
    }

    func issue(_ plan: ReleasePlan, operation: UUID? = nil) async throws {
        let partial = plan.remaining > 0
        let payload = partial ? try JSONEncoder().encode(plan.payload) : Data("{}".utf8)
        let path = "production/" + plan.task.id + (partial ? "/partial" : "/complete")
        let result: Receipt = try await request(path, body: payload, operation: operation ?? plan.operation)
        guard result.success else { throw StockError.failed }
    }
}

// Keep drafts isolated by workspace, data generation and account. No credential goes into the file.
enum LocalLists {
    private static func location(_ kind: NewRecord?, _ owner: String) throws -> URL {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
        var directory = folder.appendingPathComponent("VectoDrafts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        let id = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(id + "-" + (kind?.permission ?? "till") + ".json")
    }

    static func adoptSessionDrafts(_ session: String, owner: String) throws {
        for kind: NewRecord? in [.purchase, .production, .sale, nil] {
            let legacy = try location(kind, session)
            guard FileManager.default.fileExists(atPath: legacy.path) else { continue }
            let target = try location(kind, owner)
            guard !FileManager.default.fileExists(atPath: target.path) else { throw StockError.changed }
            try FileManager.default.moveItem(at: legacy, to: target)
        }
    }

    static func write(_ list: SavedList?, kind: NewRecord, owner: String) throws {
        let path = try location(kind, owner)
        if let list {
            try JSONEncoder().encode(list).write(to: path, options: [.atomic, .completeFileProtection])
        } else if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
    }

    static func read(_ kind: NewRecord, owner: String) throws -> SavedList? {
        let path = try location(kind, owner)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        let list = try JSONDecoder().decode(SavedList.self, from: Data(contentsOf: path))
        guard list.records.first?.kind == kind else { throw StockError.invalid }
        _ = try DocumentBatch(list.records)
        return list
    }

    static func till(_ owner: String) throws -> TillDraft? {
        let url = try location(nil, owner)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(TillDraft.self, from: Data(contentsOf: url))
    }

    static func saveTill(_ draft: TillDraft?, owner: String) throws {
        let url = try location(nil, owner)
        if let draft {
            try JSONEncoder().encode(draft).write(to: url, options: [.atomic, .completeFileProtection])
        } else if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    static func pendingOrder(_ owner: String) throws -> PendingOrder? {
        let url = try location(nil, owner).deletingPathExtension().appendingPathExtension("order")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(PendingOrder.self, from: Data(contentsOf: url))
    }

    static func reserveOrder(_ draft: NewOrder, owner: String) throws -> PendingOrder {
        if let current = try pendingOrder(owner) {
            guard current.draft == draft, current.mayRetry(at: Date()) else { throw StockError.changed }
            return current
        }
        let saved = PendingOrder(draft: draft, key: UUID(), created: Date())
        let url = try location(nil, owner).deletingPathExtension().appendingPathExtension("order")
        try JSONEncoder().encode(saved).write(to: url, options: [.atomic, .completeFileProtection])
        return saved
    }

    static func resolveOrder(_ order: PendingOrder, owner: String) throws {
        guard try pendingOrder(owner)?.key == order.key else { return }
        let url = try location(nil, owner).deletingPathExtension().appendingPathExtension("order")
        try FileManager.default.removeItem(at: url)
    }

    static func clear(_ owner: String) {
        if let pending = try? pendingOrder(owner) { try? resolveOrder(pending, owner: owner) }
        try? saveTill(nil, owner: owner)
        for kind in [NewRecord.purchase, .production, .sale] { try? write(nil, kind: kind, owner: owner) }
    }
}

extension WarehouseAPI {
    private struct EventTicket: Decodable { let ticket: String }
    func events() async throws -> URLSession.AsyncBytes {
        let key: EventTicket = try await request("auth/events-ticket", body: Data("{}".utf8))
        var parts = URLComponents(string: "https://sklad.vectoapp.uz/api/events")
        parts?.queryItems = [URLQueryItem(name: "ticket", value: key.ticket)]
        guard let url = parts?.url else { throw StockError.unavailable }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 65)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await Self.connection.bytes(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.mimeType == "text/event-stream"
        else { bytes.task.cancel(); throw StockError.unavailable }
        return bytes
    }

    func unreadGeneral() async throws -> Int {
        let result: ChatPeople = try await request(TeamAPI.chatPeople)
        return max(result.general.unread, 0)
    }
    func chatPeople() async throws -> ChatPeople {
        try await request(TeamAPI.chatPeople)
    }
    func readGeneral(through id: Int64, peer: String? = nil) async throws {
        guard id > 0 else { throw StockError.invalid }
        struct Mark: Encodable { let lastId: Int64; let with: String? }
        let _: Receipt = try await request(TeamAPI.chatRead, body: JSONEncoder().encode(Mark(lastId: id, with: peer)))
    }
    func messages(peer: String? = nil, after: Int64? = nil) async throws -> [TeamMessage] {
        try await request(TeamAPI.chatQuery(peer: peer, after: after))
    }
    func sendMessage(_ body: String, peer: String? = nil) async throws -> TeamMessage {
        struct Outgoing: Encodable { let body: String; let to: String? }
        return try await request(TeamAPI.chat, body: JSONEncoder().encode(Outgoing(body: body, to: peer)), operation: UUID())
    }
    func deleteMessage(_ id: Int64) async throws {
        guard id > 0 else { throw StockError.invalid }
        try await delete(TeamAPI.message(id))
    }
    func tasks() async throws -> [TeamTask] { try await request(TeamAPI.tasks) }
    func saveTask(_ draft: TaskDraft, id: Int64?) async throws {
        struct Body: Encodable {
            let title: String
            let note: String?
            let due: String?
            let assignee: String?
        }
        let body = try JSONEncoder().encode(Body(title: draft.title, note: draft.note, due: draft.due, assignee: draft.assignee))
        if let id { try await acknowledge(TeamAPI.task(id), body: body, method: "PATCH") }
        else { try await acknowledge(TeamAPI.tasks, body: body, operation: UUID()) }
    }
    func setTask(_ task: TeamTask, done: Bool) async throws {
        try await acknowledge(TeamAPI.task(task.id), body: JSONEncoder().encode(["status": done ? "done" : "open"]), method: "PATCH")
    }
    func deleteTask(_ id: Int64) async throws { try await delete(TeamAPI.task(id)) }
    func events(from: String, to: String) async throws -> [CalendarEvent] {
        try await request("\(TeamAPI.calendar)?from=\(from)&to=\(to)")
    }
    func plans(from: String, to: String) async throws -> [PlanItem] {
        try await request("\(TeamAPI.plans)?from=\(from)&to=\(to)")
    }
    func saveEvent(_ draft: EventDraft, id: Int64?) async throws {
        struct Body: Encodable {
            let title: String
            let day: String
            let time: String?
            let kind: String
            let note: String?
        }
        let body = try JSONEncoder().encode(Body(title: draft.title, day: draft.day, time: draft.time, kind: draft.kind, note: draft.note))
        if let id { try await acknowledge(TeamAPI.event(id), body: body, method: "PATCH") }
        else { try await acknowledge(TeamAPI.calendar, body: body, operation: UUID()) }
    }
    func deleteEvent(_ id: Int64) async throws { try await delete(TeamAPI.event(id)) }
    func reports() async throws -> ReportCatalog { try await request("reports") }
    func report(_ id: String, period: String) async throws -> ReportTable {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await request("reports/\(encoded)?period=\(period)&format=json&detail=1")
    }
    func deleteRecipe(_ id: String) async throws { try await delete("recipes/\(id)") }
    func deletePartner(_ id: Int64) async throws { try await delete("counterparties/\(id)") }
    func updatePartner(_ id: Int64, draft: PartnerDraft) async throws {
        struct Body: Encodable {
            let name: String
            let kind: String
            let city: String?
            let address: String?
            let phones: [String]?
        }
        try await acknowledge("counterparties/\(id)", body: JSONEncoder().encode(
            Body(name: draft.name, kind: draft.kind, city: draft.city, address: draft.address, phones: draft.phones)
        ), method: "PUT")
    }
    func addPayment(partner: Int64, amount: Decimal, note: String?, paidOut: Bool, key: UUID) async throws {
        struct Body: Encodable {
            let amount: Decimal
            let note: String?
            let direction: String?
        }
        try await acknowledge("counterparties/\(partner)/payments", body: JSONEncoder().encode(
            Body(amount: amount, note: note, direction: paidOut ? "paid" : nil)
        ), operation: key)
    }
    func deletePurchase(_ id: Int64) async throws { try await delete("supply-purchases/\(id)") }
    func deleteSale(_ id: Int64) async throws { try await delete("product-sales/\(id)") }
    func deleteProduction(_ id: String) async throws { try await delete("production/\(id)") }

    func saveRecipe(_ draft: RecipeDraft, existing: Recipe?) async throws {
        struct Body: Encodable {
            let id: Int64?
            let name: String
            let outputUnit: String
            let outputQuantity: Decimal
            let ingredients: [Recipe.Part]
            let created: String
            let price: Decimal?
        }
        let created = existing?.created ?? WarehouseDate.key(Date())
        if let existing, let key = existing.serverId {
            let body = Body(id: Int64(key), name: draft.name, outputUnit: draft.outputUnit,
                            outputQuantity: draft.outputQuantity, ingredients: draft.ingredients,
                            created: created, price: existing.price)
            try await acknowledge("recipes/\(key)", body: JSONEncoder().encode(body), method: "PUT")
        } else {
            let stamp = Int64(Date().timeIntervalSince1970 * 1000)
            let body = Body(id: stamp, name: draft.name, outputUnit: draft.outputUnit,
                            outputQuantity: draft.outputQuantity, ingredients: draft.ingredients,
                            created: created, price: nil)
            try await acknowledge("recipes", body: JSONEncoder().encode(body), operation: UUID())
        }
    }
    func addPartner(_ draft: PartnerDraft) async throws {
        struct Body: Encodable {
            let name: String
            let kind: String
            let city: String?
            let address: String?
            let phones: [String]?
        }
        try await acknowledge("counterparties", body: JSONEncoder().encode(
            Body(name: draft.name, kind: draft.kind, city: draft.city, address: draft.address, phones: draft.phones)
        ), operation: UUID())
    }
    func saveSettings(_ draft: SettingsDraft) async throws {
        struct Body: Encodable {
            let companyName: String
            let currency: String
            let lowStockThreshold: Decimal
        }
        try await acknowledge("settings", body: JSONEncoder().encode(
            Body(companyName: draft.companyName, currency: draft.currency, lowStockThreshold: draft.lowStockThreshold)
        ), method: "PUT")
    }

    private func acknowledge(_ path: String, body: Data, operation: UUID? = nil, method: String = "POST") async throws {
        guard let url = URL(string: "https://sklad.vectoapp.uz/api/" + path) else { throw StockError.invalid }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let operation { request.setValue(operation.uuidString, forHTTPHeaderField: "Idempotency-Key") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.connection.data(for: request)
        } catch {
            throw Self.mapTransport(error)
        }
        guard let http = response as? HTTPURLResponse else { throw StockError.unavailable }
        switch http.statusCode {
        case 200...299: return
        case 401: throw token == nil ? StockError.credentials : StockError.expired
        case 403: throw StockError.forbidden
        case 409: throw Self.conflictError(from: data)
        default: throw Self.serverError(from: data, status: http.statusCode)
        }
    }

    private func delete(_ path: String) async throws {
        guard let url = URL(string: "https://sklad.vectoapp.uz/api/" + path) else { throw StockError.invalid }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.connection.data(for: request)
        } catch {
            throw Self.mapTransport(error)
        }
        guard let http = response as? HTTPURLResponse else { throw StockError.unavailable }
        switch http.statusCode {
        case 200...299: return
        case 401: throw token == nil ? StockError.credentials : StockError.expired
        case 403: throw StockError.forbidden
        case 409: throw Self.conflictError(from: data)
        default: throw Self.serverError(from: data, status: http.statusCode)
        }
    }

    private static func mapTransport(_ error: Error) -> Error {
        if error is CancellationError { return CancellationError() }
        if let url = error as? URLError {
            if url.code == .cancelled { return CancellationError() }
            return StockError.unavailable
        }
        return error
    }

    private static func conflictError(from data: Data) -> StockError {
        if case .server(let message) = serverError(from: data) { return .conflict(message) }
        return .changed
    }

    private static func serverError(from data: Data, status: Int? = nil) -> StockError {
        struct Notice: Decodable {
            let error: String?
            let message: String?
            let detail: String?
        }
        if let notice = try? JSONDecoder().decode(Notice.self, from: data) {
            let text = [notice.error, notice.message, notice.detail]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            if let text { return .server(text) }
        }
        if let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty, text.count < 240, !text.hasPrefix("{") {
            return .server(text)
        }
        if let status {
            return .server("Склад ответил с кодом \(status). Повторите попытку.")
        }
        return .failed
    }
    func staff() async throws -> [StaffMember] { try await request("users") }
    func addEmployee(username: String, fullName: String, role: String) async throws {
        let login = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !login.isEmpty, !login.contains(where: \.isWhitespace),
              ["storekeeper", "manager", "technologist"].contains(role) else { throw StockError.invalid }
        struct Body: Encodable {
            let username: String
            let employeeInvite: Bool
            let fullName: String?
            let role: String
        }
        struct Reply: Decodable { let success: Bool?; let error: String? }
        let name = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let reply: Reply = try await request("auth/register", body: JSONEncoder().encode(
            Body(username: login, employeeInvite: true, fullName: name.isEmpty ? nil : name, role: role)
        ), operation: UUID())
        if reply.success == false { throw StockError.failed }
    }
    func setRole(_ role: String, for member: StaffMember) async throws {
        guard member.role != "admin", role != member.role, ["storekeeper", "manager", "technologist"].contains(role),
              let fresh = try await staff().first(where: { $0.id == member.id }),
              fresh.username == member.username, fresh.role == member.role, fresh.deleted != true,
              fresh.disabled == member.disabled else { throw StockError.changed }
        let reply: Receipt = try await request("users/\(member.id)/role",
            body: JSONEncoder().encode(["role": role]), operation: UUID(), method: "PUT")
        guard reply.success else { throw StockError.failed }
    }
    func setDisabled(_ member: StaffMember) async throws {
        let list = try await staff()
        guard let fresh = list.first(where: { $0.id == member.id }), fresh.username == member.username,
              fresh.role == member.role, fresh.disabled == member.disabled, fresh.deleted != true else { throw StockError.changed }
        let reply: Receipt = try await request("users/\(member.id)/disabled",
            body: JSONEncoder().encode(["disabled":member.disabled != true]), operation: UUID(), method: "PUT")
        guard reply.success else { throw StockError.failed }
    }

    func tillStock() async throws -> [Material] {
        struct Level: Decodable {
            let itemId: String
            let collection: String
            let name: String
            let quantity: Decimal
            let unit: String
            private enum CodingKeys: String, CodingKey { case itemId, collection, name, quantity, unit }
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                itemId = Flex.string(values, .itemId) ?? ""
                collection = Flex.string(values, .collection) ?? ""
                name = Flex.string(values, .name) ?? ""
                quantity = Flex.decimalIfPresent(values, .quantity) ?? 0
                unit = Flex.string(values, .unit) ?? ""
            }
        }
        async let inventory: [Level] = request("warehouses/stock?warehouse=main")
        async let prices = products()
        let (levels, items) = try await (inventory, prices)
        let catalog = Dictionary(grouping: items, by: \.name)
        return levels.compactMap { row in
            guard row.collection == "products", let matches = catalog[row.name], matches.count == 1,
                  let product = matches.first, product.unit == row.unit else { return nil }
            return Material(itemId: row.itemId, name: row.name, unit: row.unit, quantity: row.quantity, price: product.price)
        }
    }

    func currentShift() async throws -> TillShift? { try await request("pos/shifts/current") }
    private struct Opened: Decodable { let id: String }
    func changeShift(_ shift: TillShift?, cash: Decimal) async throws {
        guard cash >= 0 else { throw StockError.invalid }
        let fresh = try await currentShift()
        guard fresh?.id == shift?.id, fresh?.report.expectedCash == shift?.report.expectedCash else { throw StockError.changed }
        if let shift {
            guard UUID(uuidString: shift.id) != nil else { throw StockError.invalid }
            let _: TillShift.Report = try await request("pos/shifts/\(shift.id)/close",
                body: JSONEncoder().encode(["countedCash":cash]), operation: UUID())
        } else {
            let _: Opened = try await request("pos/shifts", body: JSONEncoder().encode(["openingCash":cash]), operation: UUID())
        }
    }

    func receiptHistory(day: String) async throws -> [TillHistoryEntry] {
        try await request("pos/receipts?warehouse=main&from=\(day)&to=\(day)")
    }

    func receiptDetails(_ id: UUID) async throws -> TillHistoryEntry {
        try await request("pos/receipts/\(id.uuidString)")
    }

    private struct Paid: Decodable {
        let id: UUID
        let status: String?
        let total: Decimal?
        let repeated: Bool?
    }
    func checkPayment(_ receipt: TillReceipt, shift: TillShift) async throws {
        async let current = currentShift()
        async let catalog = tillStock()
        let (fresh, products) = try await (current, catalog)
        guard fresh?.id == shift.id, let payment = receipt.payments.first else { throw StockError.changed }
        _ = try TillReceipt(lines: receipt.lines, method: receipt.payments.count == 2 ? "split" : payment.method,
                            stock: products, discount: receipt.discount,
                            cashPart: receipt.payments.count == 2 ? payment.amount : nil)
    }

    func pay(_ receipt: TillReceipt) async throws {
        let reply: Paid = try await request("pos/receipts", body: JSONEncoder().encode(receipt), operation: receipt.opId)
        guard reply.id == receipt.opId, reply.status == "paid", reply.total == receipt.total else { throw StockError.failed }
    }
}

struct OrderNotice: Decodable, LocalizedError {
    let error: String
    var errorDescription: String? { error }
}

extension WarehouseAPI {
    func orders() async throws -> [CustomerOrder] { try await request("orders?revisions=1") }
    func orderPolicy() async throws -> OrderPolicy { try await request("orders/credit-policy") }
    func createOrder(_ pending: PendingOrder) async throws -> CustomerOrder {
        guard pending.mayRetry(at: Date()) else { throw StockError.changed }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try await request("orders?revisions=1", body: encoder.encode(pending.draft), operation: pending.key)
    }
    func changeOrder(_ order: CustomerOrder, action: CustomerOrder.Action,
                     amount: Decimal?, key: UUID) async throws -> CustomerOrder {
        struct Change: Encodable { let expectedRevision: String; let amount: Decimal? }
        guard let revision = order.revision, order.permits(action, amount: amount) else { throw StockError.changed }
        let body = Change(expectedRevision: revision, amount: action == .pay ? amount : nil)
        return try await request("orders/\(order.id)/\(action.rawValue)?revisions=1",
                                 body: JSONEncoder().encode(body), operation: key)
    }
}
