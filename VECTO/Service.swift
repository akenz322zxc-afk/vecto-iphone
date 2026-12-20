import Foundation
import Security
import CryptoKit

// Keep the warehouse session on this device. Passwords and verification codes never go into Keychain.
enum SessionKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "uz.vectoapp.warehouse.stable",
         kSecAttrAccount as String: "active"]
    }
    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String) throws {
        try clear()
        var entry = query
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        entry[kSecValueData as String] = Data(token.utf8)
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
        }
        if let operation { request.setValue(operation.uuidString, forHTTPHeaderField: "Idempotency-Key") }
        let (data, response) = try await Self.connection.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw StockError.unavailable }
        switch http.statusCode {
        case 200...299: return try JSONDecoder().decode(T.self, from: data)
        case 401: throw token == nil ? StockError.credentials : StockError.expired
        case 403: throw StockError.forbidden
        case 409: throw StockError.changed
        case 400 where token == nil: throw StockError.credentials
        default: throw StockError.failed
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
    func access() async throws -> Access { try await request("auth/access") }
    func stock() async throws -> [Material] { try await request("materials") }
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

    func products() async throws -> [Material] { try await request("products") }
    func partners() async throws -> [Partner] { try await request("counterparties") }
    func settings() async throws -> SettingsSummary { try await request("settings") }

    func append(_ addition: PurchaseAddition) async throws {
        let result: Receipt = try await request("supply-purchases/\(addition.original.id)",
                                               body: JSONEncoder().encode(addition), operation: addition.operation, method: "PATCH")
        guard result.success else { throw StockError.failed }
    }

    func receive(_ plan: ReceivingPlan) async throws {
        let result: Receipt = try await request("supply-purchases/\(plan.purchase.id)/receive",
                                               body: Data("{}".utf8), operation: plan.operation)
        guard result.success else { throw StockError.failed }
    }

    func ship(_ plan: ShipmentPlan) async throws {
        let result: Receipt = try await request("product-sales/\(plan.sale.id)/ship",
                                               body: Data("{}".utf8), operation: plan.operation)
        guard result.success else { throw StockError.failed }
    }

    func issue(_ plan: ReleasePlan) async throws {
        let partial = plan.remaining > 0
        let payload = partial ? try JSONEncoder().encode(plan.payload) : Data("{}".utf8)
        let path = "production/" + plan.task.id + (partial ? "/partial" : "/complete")
        let result: Receipt = try await request(path, body: payload, operation: UUID())
        guard result.success else { throw StockError.failed }
    }
}

// Drafts belong to one authenticated session. No token or credential is stored in the file.
enum LocalLists {
    private static func location(_ kind: NewRecord, _ token: String) throws -> URL {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
        var directory = folder.appendingPathComponent("VectoDrafts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        let id = SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(id + "-" + kind.permission + ".json")
    }

    static func write(_ list: SavedList?, kind: NewRecord, token: String) throws {
        let path = try location(kind, token)
        if let list {
            try JSONEncoder().encode(list).write(to: path, options: [.atomic, .completeFileProtection])
        } else if FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
    }

    static func read(_ kind: NewRecord, token: String) throws -> SavedList? {
        let path = try location(kind, token)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        let list = try JSONDecoder().decode(SavedList.self, from: Data(contentsOf: path))
        guard list.records.first?.kind == kind else { throw StockError.invalid }
        _ = try DocumentBatch(list.records)
        return list
    }

    static func clear(_ token: String) {
        for kind in [NewRecord.purchase, .production, .sale] { try? write(nil, kind: kind, token: token) }
    }
}
