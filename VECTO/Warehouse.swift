import Foundation

struct Access: Decodable {
    let sections: [String]
    let hiddenSections: [String]?
    func allows(_ section: String) -> Bool {
        sections.contains(section) && !(hiddenSections ?? []).contains(section)
    }
}

struct SettingsSummary: Decodable {
    let companyName: String?
    let currency: String?
    let lowStockThreshold: Decimal?
}

struct Partner: Decodable {
    let id: Int64
    let name: String
}

struct Material: Decodable, Identifiable {
    let itemId: String?
    let name: String
    let unit: String
    let quantity: Decimal
    let price: Decimal?
    var id: String { itemId ?? name }
    func needsStock(_ minimum: Decimal?) -> Bool {
        quantity <= 0 || minimum.map { quantity < $0 } == true
    }
}

struct Purchase: Decodable, Identifiable, Equatable {
    let id: Int64
    let received: Bool
    let receivedDate: String?
    let materialName: String
    let quantity: Decimal
    let unit: String?
    let date: String
    let price: Decimal?
    let counterpartyId: PartnerID?
    var canReceive: Bool { !received && id > 0 && quantity > 0 && (price ?? -1) >= 0 }
    var total: Decimal? { price.map { $0 * quantity } }
    var eventDate: String { received ? (receivedDate ?? "") : date }

    struct PartnerID: Decodable, Equatable {
        let value: String
        init(from decoder: Decoder) throws {
            let field = try decoder.singleValueContainer()
            if let number = try? field.decode(Int64.self) { value = String(number) }
            else { value = try field.decode(String.self) }
        }
    }
}

struct ReceivingPlan {
    let purchase: Purchase
    let operation = UUID()

    func check(_ latest: [Purchase]) throws {
        guard purchase.canReceive, latest.filter({ $0.id == purchase.id }) == [purchase]
        else { throw StockError.changed }
    }
}

struct StockSummary {
    let total: Int
    let empty: Int
    let low: Int
    var inStock: Int { total - empty }
    init(_ items: [Material], minimum: Decimal?) {
        total = items.count
        empty = items.filter { $0.quantity <= 0 }.count
        low = items.filter { $0.needsStock(minimum) }.count
    }
}

struct Production: Decodable, Identifiable {
    struct Ingredient: Codable, Equatable {
        let material: String
        let quantity: Decimal
    }
    let id: String
    let name: String
    let unit: String
    let quantity: Decimal
    let planQuantity: Decimal?
    let date: String
    let completedDate: String?
    let status: String
    let ingredients: [Ingredient]

    private enum CodingKeys: String, CodingKey {
        case id, name, unit, quantity, planQuantity, date, completedDate, status, ingredients
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? values.decode(Int64.self, forKey: .id) {
            id = String(number)
        } else {
            id = try values.decode(String.self, forKey: .id)
        }
        name = try values.decode(String.self, forKey: .name)
        unit = try values.decode(String.self, forKey: .unit)
        quantity = try values.decode(Decimal.self, forKey: .quantity)
        planQuantity = try values.decodeIfPresent(Decimal.self, forKey: .planQuantity)
        date = try values.decode(String.self, forKey: .date)
        completedDate = try values.decodeIfPresent(String.self, forKey: .completedDate)
        status = try values.decode(String.self, forKey: .status)
        ingredients = try values.decode([Ingredient].self, forKey: .ingredients)
    }
}

enum StockError: LocalizedError {
    case invalid, short(String), changed, expired, forbidden, unavailable, credentials, failed
    var errorDescription: String? {
        switch self {
        case .invalid: return "Проверьте количество и дату продолжения."
        case .short(let name): return "Не хватает сырья. Проверьте «\(name)»."
        case .changed: return "Данные изменились. Проверьте обновлённый список."
        case .expired: return "Сеанс завершён. Войдите снова."
        case .forbidden: return "Для этой операции нет доступа."
        case .credentials: return "Проверьте данные входа и код подтверждения."
        case .unavailable: return "Не удалось связаться со складом."
        case .failed: return "Склад не подтвердил действие. Обновите список."
        }
    }
}

enum WarehouseDate {
    static func formatter(_ pattern: String) -> DateFormatter {
        let value = DateFormatter()
        value.locale = Locale(identifier: "ru_RU")
        value.calendar = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Tashkent")
        value.dateFormat = pattern
        return value
    }
    static func key(_ date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }

    static func instant(_ source: String) -> Date? {
        let iso = ISO8601DateFormatter()
        let basic = iso.date(from: source)
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return basic ?? iso.date(from: source)
    }

    static func eventDay(_ source: String) -> String {
        if let time = instant(source) { return key(time) }
        return String(source.prefix(10))
    }

    static func label(_ source: String) -> String {
        if let date = instant(source) {
            return formatter("d MMM · HH:mm").string(from: date)
        }
        if let date = formatter("yyyy-MM-dd").date(from: String(source.prefix(10))) {
            return formatter("d MMM yyyy").string(from: date)
        }
        return "—"
    }
}

extension Decimal {
    var display: String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 9
        let value = NSDecimalNumber(decimal: self)
        return f.string(from: value) ?? value.stringValue
    }

    static func input(_ value: String) -> Decimal? {
        let normalized = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard normalized.range(of: #"^[0-9]{1,15}(\.[0-9]{1,6})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct ReleasePlan {
    struct Need: Encodable {
        let material: String
        let required: Decimal
        let unit: String
    }
    struct Line: Identifiable {
        let need: Need
        let available: Decimal
        let used: Decimal
        var id: String { need.material }
    }
    struct Payload: Encodable {
        let amount: Decimal
        let expected: Decimal
        let day: String
        let name: String
        let unit: String
        let needs: [Need]
    }
    let task: Production
    let amount: Decimal
    let day: String
    let lines: [Line]
    var remaining: Decimal { task.quantity - amount }
    var payload: Payload {
        Payload(amount: amount, expected: task.quantity, day: day, name: task.name, unit: task.unit, needs: lines.map(\.need))
    }

    init(task: Production, amount: Decimal, day: Date, materials: [Material], now: Date = Date()) throws {
        guard task.status == "pending", Int64(task.id) != nil, amount > 0, amount <= task.quantity,
              amount == task.quantity || WarehouseDate.key(day) >= WarehouseDate.key(now) else { throw StockError.invalid }
        guard !task.ingredients.isEmpty else { throw StockError.changed }
        self.task = task
        self.amount = amount
        self.day = WarehouseDate.key(day)
        let stock = Dictionary(grouping: materials, by: \.name)
        let grouped = Dictionary(grouping: task.ingredients, by: \.material)
        lines = try grouped.keys.sorted().map { name in
            guard let candidates = stock[name], candidates.count == 1, let row = candidates.first,
                  let items = grouped[name], items.allSatisfy({ $0.quantity > 0 }) else { throw StockError.changed }
            let total = items.reduce(Decimal.zero) { $0 + $1.quantity }
            let used = amount == task.quantity ? total : total * amount / task.quantity
            guard used > 0, row.quantity >= used else { throw StockError.short(name) }
            return Line(need: Need(material: name, required: total, unit: row.unit), available: row.quantity, used: used)
        }
    }
}

struct Recipe: Decodable, Equatable, Identifiable {
    struct Part: Decodable, Equatable {
        let material: String
        let quantity: Decimal
        let unit: String
    }
    let name: String
    let outputUnit: String
    let outputQuantity: Decimal
    let ingredients: [Part]
    var id: String { name }
}

struct Sale: Decodable, Identifiable {
    let id: Int64
    let productName: String
    let unit: String?
    let price: Decimal?
    let quantity: Decimal
    let counterpartyId: Purchase.PartnerID?
    let date: String
    let shipped: Bool
    let shippedDate: String?
}

enum NewRecord: String, Identifiable {
    case purchase = "Закупка", production = "Задание", sale = "Продажа"
    var id: String { rawValue }
    var permission: String {
        switch self {
        case .purchase: return "purchases"
        case .production: return "production"
        case .sale: return "sales"
        }
    }
}

// Mirrors quantityUnits.js for the output unit selected by the recipe.
extension Recipe {
    private static func unitScale(_ unit: String) -> (String, Decimal) {
        var normalized = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.hasSuffix(".") { normalized.removeLast() }
        switch normalized {
        case "kg", "кг": return ("кг", 1)
        case "g", "г", "гр": return ("кг", Decimal(1) / 1000)
        case "mg", "мг": return ("кг", Decimal(1) / 1000000)
        case "t", "т": return ("кг", 1000)
        case "l", "л", "litre", "liter": return ("л", 1)
        case "ml", "мл": return ("л", Decimal(1) / 1000)
        case "pcs", "pc", "шт": return ("шт", 1)
        default: return (normalized, 1)
        }
    }

    func requirements(for amount: Decimal, stock: [Material]) throws -> [Production.Ingredient] {
        guard amount > 0, outputQuantity > 0, !ingredients.isEmpty else { throw StockError.changed }
        let rows = Dictionary(grouping: stock, by: \.name)
        return try ingredients.map { part in
            guard let matches = rows[part.material], matches.count == 1, let row = matches.first else {
                throw StockError.changed
            }
            let source = Self.unitScale(part.unit)
            let target = Self.unitScale(row.unit)
            guard !source.0.isEmpty, source.0 == target.0 else { throw StockError.changed }
            let quantity = (part.quantity * source.1 / target.1) * amount / outputQuantity
            guard quantity > 0 else { throw StockError.invalid }
            return Production.Ingredient(material: part.material, quantity: quantity)
        }
    }
}

struct RecordDraft {
    struct Payload: Encodable {
        var ingredients: [Production.Ingredient]? = nil
        let materialName: String?
        let productName: String?
        let name: String?
        let unit: String
        let quantity: Decimal
        let counterpartyId: Int64?
        let price: Decimal?
    }
    let operation = UUID()
    let kind: NewRecord
    let payload: Payload
    let recipe: Recipe?

    init(kind: NewRecord, item: Material?, recipe: Recipe?, quantity: String, price: String, party: Int64?, stock: [Material] = []) throws {
        guard let amount = Decimal.input(quantity), amount > 0 else { throw StockError.invalid }
        self.kind = kind
        if kind == .production {
            guard let recipe, recipe.outputQuantity > 0, !recipe.outputUnit.isEmpty, !recipe.name.isEmpty,
                  !recipe.ingredients.isEmpty, recipe.ingredients.allSatisfy({ $0.quantity > 0 && !$0.material.isEmpty })
            else { throw StockError.changed }
            self.recipe = recipe
            payload = Payload(ingredients: try recipe.requirements(for: amount, stock: stock),
                              materialName: nil, productName: nil, name: recipe.name, unit: recipe.outputUnit,
                              quantity: amount, counterpartyId: nil, price: nil)
        } else {
            guard let item, !item.name.isEmpty, !item.unit.isEmpty,
                  let value = Decimal.input(price), value >= 0,
                  amount * value <= Decimal(9_007_199_254_740_991) else { throw StockError.invalid }
            self.recipe = nil
            payload = Payload(materialName: kind == .purchase ? item.name : nil,
                              productName: kind == .sale ? item.name : nil, name: nil,
                              unit: item.unit, quantity: amount, counterpartyId: party, price: value)
        }
    }

    func sameOrder(_ row: Purchase, now: Date = Date()) -> Bool {
        let supplier = row.counterpartyId?.value ?? ""
        return kind == .purchase && !row.received && row.materialName == payload.materialName &&
            row.price == payload.price && row.unit == payload.unit &&
            (supplier == "0" ? "" : supplier) == (payload.counterpartyId.map { String($0) } ?? "") &&
            WarehouseDate.eventDay(row.date) == WarehouseDate.key(now)
    }
}
