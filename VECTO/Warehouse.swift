import Foundation

enum Flex {
    static func decimal<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K) throws -> Decimal {
        if let value = try? values.decode(Decimal.self, forKey: key) { return value }
        if let value = try? values.decode(Double.self, forKey: key) {
            guard value.isFinite else { throw StockError.invalid }
            return Decimal(value)
        }
        if let value = try? values.decode(Int64.self, forKey: key) { return Decimal(value) }
        if let text = try? values.decode(String.self, forKey: key) {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            if ["nan", "inf", "-inf", "+inf"].contains(normalized.lowercased()) { throw StockError.invalid }
            if let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), !value.isNaN { return value }
        }
        throw StockError.invalid
    }

    static func decimalIfPresent<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K) -> Decimal? {
        if (try? values.decodeNil(forKey: key)) == true { return nil }
        return try? decimal(values, key)
    }

    static func int64<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K) throws -> Int64 {
        if let value = try? values.decode(Int64.self, forKey: key) { return value }
        if let value = try? values.decode(Int.self, forKey: key) { return Int64(value) }
        if let text = try? values.decode(String.self, forKey: key), let value = Int64(text.trimmingCharacters(in: .whitespaces)) {
            return value
        }
        throw StockError.invalid
    }

    static func int64IfPresent<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K) -> Int64? {
        if (try? values.decodeNil(forKey: key)) == true { return nil }
        return try? int64(values, key)
    }

    static func bool<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K, fallback: Bool = false) -> Bool {
        if let value = try? values.decode(Bool.self, forKey: key) { return value }
        if let value = try? values.decode(Int.self, forKey: key) { return value != 0 }
        if let text = try? values.decode(String.self, forKey: key) {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if ["true", "1", "yes", "да"].contains(normalized) { return true }
            if ["false", "0", "no", "нет"].contains(normalized) { return false }
        }
        return fallback
    }

    static func string<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K) -> String? {
        if let text = try? values.decode(String.self, forKey: key) { return text }
        if let number = try? values.decode(Int64.self, forKey: key) { return String(number) }
        if let number = try? values.decode(Double.self, forKey: key) { return String(number) }
        return nil
    }
}

struct Access: Decodable {
    var role: String? = nil
    let sections: [String]
    let hiddenSections: [String]?
    func allows(_ section: String) -> Bool {
        sections.contains(section) && !(hiddenSections ?? []).contains(section)
    }

    init(role: String? = nil, sections: [String], hiddenSections: [String]? = nil) {
        self.role = role
        self.sections = sections
        self.hiddenSections = hiddenSections
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        role = Flex.string(values, .role)
        sections = (try? values.decodeIfPresent([String].self, forKey: .sections)) ?? []
        hiddenSections = try? values.decodeIfPresent([String].self, forKey: .hiddenSections)
    }

    private enum CodingKeys: String, CodingKey { case role, sections, hiddenSections }
}

enum FaceIDLockTimeout: Int, CaseIterable, Identifiable {
    case thirtySeconds = 30
    case oneMinute = 60
    case fiveMinutes = 300

    static let storageKey = "vecto.faceid.timeout"
    static let fallback = FaceIDLockTimeout.fiveMinutes

    var id: Int { rawValue }
    var interval: TimeInterval { TimeInterval(rawValue) }

    var title: String {
        switch self {
        case .thirtySeconds: "30 сек"
        case .oneMinute: "1 мин"
        case .fiveMinutes: "5 мин"
        }
    }

    var lockFootnote: String {
        switch self {
        case .thirtySeconds: "Склад закрывается после 30 секунд в фоне."
        case .oneMinute: "Склад закрывается после 1 минуты в фоне."
        case .fiveMinutes: "Склад закрывается после 5 минут в фоне."
        }
    }

    static func resolved(_ stored: Int?) -> FaceIDLockTimeout {
        guard let stored, let value = FaceIDLockTimeout(rawValue: stored) else { return fallback }
        return value
    }

    static func stored(in defaults: UserDefaults = .standard) -> FaceIDLockTimeout {
        resolved(defaults.object(forKey: storageKey) as? Int)
    }

    static func seconds(in defaults: UserDefaults = .standard) -> TimeInterval {
        stored(in: defaults).interval
    }
}

struct SettingsSummary: Decodable {
    let companyName: String?
    let currency: String?
    let lowStockThreshold: Decimal?
    var businessType: String? = nil

    private enum CodingKeys: String, CodingKey { case companyName, currency, lowStockThreshold, businessType }

    init(companyName: String?, currency: String?, lowStockThreshold: Decimal?, businessType: String? = nil) {
        self.companyName = companyName
        self.currency = currency
        self.lowStockThreshold = lowStockThreshold
        self.businessType = businessType
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        companyName = Flex.string(values, .companyName)
        currency = Flex.string(values, .currency)
        lowStockThreshold = Flex.decimalIfPresent(values, .lowStockThreshold)
        businessType = Flex.string(values, .businessType)
    }
}

struct Partner: Decodable, Identifiable {
    let id: Int64
    let name: String
    let kind: String?
    let phone: String?
    let balance: Decimal?

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, type, phone, phones, balance, debt
    }

    init(id: Int64, name: String, kind: String? = nil, phone: String? = nil, balance: Decimal? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.phone = phone
        self.balance = balance
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try Partner.decodeID(values)
        let rawName = (Flex.string(values, .name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        name = rawName.isEmpty ? "Контрагент" : rawName
        let rawKind = (Flex.string(values, .kind) ?? Flex.string(values, .type) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        kind = rawKind.isEmpty ? nil : rawKind
        phone = Partner.decodePhone(values)
        balance = Flex.decimalIfPresent(values, .balance) ?? Flex.decimalIfPresent(values, .debt)
    }

    var kindLabel: String {
        switch (kind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "supplier", "поставщик": return "Поставщик"
        case "buyer", "customer", "покупатель": return "Покупатель"
        case "both", "оба": return "Оба"
        case "": return "Контрагент"
        default: return kind ?? "Контрагент"
        }
    }

    var balanceLabel: String {
        guard let balance else { return "—" }
        return balance.moneyDisplay()
    }

    static func decodeList(from data: Data) throws -> [Partner] {
        try JSONDecoder().decode(PartnerList.self, from: data).rows
    }

    private static func decodeID(_ values: KeyedDecodingContainer<CodingKeys>) throws -> Int64 {
        if let value = Flex.int64IfPresent(values, .id) { return value }
        if let text = Flex.string(values, .id)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return Partner.stableID(text)
        }
        let fallback = (Flex.string(values, .name) ?? "Контрагент") + "|" + (Flex.string(values, .phone) ?? "")
        return Partner.stableID(fallback)
    }

    private static func decodePhone(_ values: KeyedDecodingContainer<CodingKeys>) -> String? {
        if let phone = Flex.string(values, .phone)?.trimmingCharacters(in: .whitespacesAndNewlines), !phone.isEmpty {
            return phone
        }
        if let phones = try? values.decode([String].self, forKey: .phones) {
            let first = phones.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
            if let first { return first }
        }
        if let phone = Flex.string(values, .phones)?.trimmingCharacters(in: .whitespacesAndNewlines), !phone.isEmpty {
            return phone
        }
        return nil
    }

    private static func stableID(_ text: String) -> Int64 {
        var hash: UInt64 = 5381
        for byte in text.utf8 { hash = ((hash << 5) &+ hash) &+ UInt64(byte) }
        let value = Int64(bitPattern: hash == 0 ? 1 : hash)
        return value == 0 ? 1 : value
    }
}

struct PartnerList: Decodable {
    let rows: [Partner]

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            rows = PartnerList.drain(&unkeyed)
            return
        }
        let keyed = try decoder.container(keyedBy: PartnerListKey.self)
        for name in ["counterparties", "partners", "items", "data"] {
            if let key = PartnerListKey(stringValue: name), var nested = try? keyed.nestedUnkeyedContainer(forKey: key) {
                rows = PartnerList.drain(&nested)
                return
            }
        }
        rows = []
    }

    private static func drain(_ container: inout UnkeyedDecodingContainer) -> [Partner] {
        var rows: [Partner] = []
        while !container.isAtEnd {
            if let partner = try? container.decode(Partner.self) {
                rows.append(partner)
            } else if (try? container.decode(SkipJSON.self)) == nil {
                break
            }
        }
        return rows
    }
}

private struct PartnerListKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private struct SkipJSON: Decodable {
    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd { _ = try? unkeyed.decode(SkipJSON.self) }
            return
        }
        if let keyed = try? decoder.container(keyedBy: PartnerListKey.self) {
            for key in keyed.allKeys { _ = try? keyed.decode(SkipJSON.self, forKey: key) }
            return
        }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() { return }
        if (try? single.decode(Bool.self)) != nil { return }
        if (try? single.decode(Double.self)) != nil { return }
        _ = try? single.decode(String.self)
    }
}

struct Material: Decodable, Identifiable {
    let itemId: String?
    let name: String
    let unit: String
    let quantity: Decimal
    let price: Decimal?
    var basePrice: Decimal? = nil
    var revision: String? = nil
    var id: String {
        if let itemId, !itemId.isEmpty { return itemId }
        return "\(name)|\(unit)"
    }
    func needsStock(_ minimum: Decimal?) -> Bool {
        quantity <= 0 || minimum.map { quantity < $0 } == true
    }

    private enum CodingKeys: String, CodingKey { case itemId, name, unit, quantity, price, basePrice, revision }

    init(itemId: String?, name: String, unit: String, quantity: Decimal, price: Decimal?,
         basePrice: Decimal? = nil, revision: String? = nil) {
        self.itemId = itemId
        self.name = name
        self.unit = unit
        self.quantity = quantity
        self.price = price
        self.basePrice = basePrice
        self.revision = revision
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        itemId = Flex.string(values, .itemId)
        name = Flex.string(values, .name) ?? ""
        unit = Flex.string(values, .unit) ?? ""
        quantity = Flex.decimalIfPresent(values, .quantity) ?? 0
        price = Flex.decimalIfPresent(values, .price)
        basePrice = Flex.decimalIfPresent(values, .basePrice)
        revision = Flex.string(values, .revision)
        guard !name.isEmpty else { throw StockError.invalid }
    }

    func replacing(quantity: Decimal?, price: Decimal?) -> Material {
        Material(itemId: itemId, name: name, unit: unit, quantity: quantity ?? self.quantity,
                 price: price ?? self.price, basePrice: price ?? basePrice, revision: revision)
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
    var total: Decimal? = nil
    var amount: Decimal? { total ?? price.map { ($0 * quantity).moneyRounded } }
    var eventDate: String { received ? (receivedDate ?? "") : date }

    private enum CodingKeys: String, CodingKey {
        case id, received, receivedDate, materialName, quantity, unit, date, price, counterpartyId, total
    }

    init(id: Int64, received: Bool, receivedDate: String?, materialName: String, quantity: Decimal,
         unit: String?, date: String, price: Decimal?, counterpartyId: PartnerID?, total: Decimal? = nil) {
        self.id = id
        self.received = received
        self.receivedDate = receivedDate
        self.materialName = materialName
        self.quantity = quantity
        self.unit = unit
        self.date = date
        self.price = price
        self.counterpartyId = counterpartyId
        self.total = total
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try Flex.int64(values, .id)
        received = Flex.bool(values, .received)
        receivedDate = Flex.string(values, .receivedDate)
        materialName = Flex.string(values, .materialName) ?? ""
        quantity = try Flex.decimal(values, .quantity)
        unit = Flex.string(values, .unit)
        date = Flex.string(values, .date) ?? ""
        price = Flex.decimalIfPresent(values, .price)
        counterpartyId = try values.decodeIfPresent(PartnerID.self, forKey: .counterpartyId)
        total = Flex.decimalIfPresent(values, .total)
        guard !materialName.isEmpty else { throw StockError.invalid }
    }

    struct PartnerID: Codable, Equatable {
        let numeric: Bool
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
        func encode(to encoder: Encoder) throws {
            var field = encoder.singleValueContainer()
            if numeric, let number = Int64(value) { try field.encode(number) }
            else { try field.encode(value) }
        }
        let value: String
        init(from decoder: Decoder) throws {
            let field = try decoder.singleValueContainer()
            if let number = try? field.decode(Int64.self) { value = String(number); numeric = true }
            else { value = try field.decode(String.self); numeric = false }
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

        private enum CodingKeys: String, CodingKey { case material, quantity }

        init(material: String, quantity: Decimal) {
            self.material = material
            self.quantity = quantity
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            material = Flex.string(values, .material) ?? ""
            quantity = try Flex.decimal(values, .quantity)
        }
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
        name = Flex.string(values, .name) ?? ""
        unit = Flex.string(values, .unit) ?? ""
        quantity = try Flex.decimal(values, .quantity)
        planQuantity = Flex.decimalIfPresent(values, .planQuantity)
        date = Flex.string(values, .date) ?? ""
        completedDate = Flex.string(values, .completedDate)
        status = Flex.string(values, .status) ?? "pending"
        ingredients = (try? values.decode([Ingredient].self, forKey: .ingredients)) ?? []
        guard !name.isEmpty else { throw StockError.invalid }
    }
}

enum StockError: LocalizedError {
    case invalid, short(String), changed, expired, forbidden, unavailable, credentials, failed
    case server(String)
    case conflict(String)
    var errorDescription: String? {
        switch self {
        case .invalid: return "Проверьте количество и дату продолжения."
        case .short(let name): return "Не хватает сырья. Проверьте «\(name)»."
        case .changed: return SyncPolicy.conflictFallback
        case .expired: return "Сеанс завершён. Войдите снова."
        case .forbidden: return "Для этой операции нет доступа."
        case .credentials: return "Проверьте данные входа и код подтверждения."
        case .unavailable: return "Не удалось связаться со складом."
        case .failed: return "Склад не подтвердил действие. Обновите список."
        case .server(let message): return message
        case .conflict(let message): return message
        }
    }

    var isConflict: Bool {
        switch self {
        case .changed, .conflict: return true
        default: return false
        }
    }
}

enum SyncPolicy {
    static let sseDebounceMilliseconds = 500
    static let conflictFallback = "Данные уже изменил другой сотрудник — экран обновлён."
}

enum WarehouseDate {
    private static var formatterCache: [String: DateFormatter] = [:]

    static func formatter(_ pattern: String) -> DateFormatter {
        if let cached = formatterCache[pattern] { return cached }
        let value = DateFormatter()
        value.locale = Locale(identifier: "ru_RU")
        value.calendar = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Tashkent")
        value.dateFormat = pattern
        formatterCache[pattern] = value
        return value
    }
    private static let dayKey = formatter("yyyy-MM-dd")
    private static let dateLabel = formatter("d MMM yyyy")
    private static let timeLabel = formatter("d MMM · HH:mm")
    private static let clockLabel = formatter("HH:mm")
    private static let basic = ISO8601DateFormatter()
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static func key(_ date: Date) -> String { dayKey.string(from: date) }

    static func clock(_ date: Date) -> String { clockLabel.string(from: date) }

    static func instant(_ source: String) -> Date? {
        guard source.count > 10 else { return nil }
        return basic.date(from: source) ?? fractional.date(from: source)
    }

    static func eventDay(_ source: String) -> String {
        if let cached = dayCache[source] { return cached }
        let value = instant(source).map(key) ?? String(source.prefix(10))
        dayCache[source] = value
        return value
    }

    static func label(_ source: String) -> String {
        if let cached = labelCache[source] { return cached }
        let value: String
        if let date = instant(source) {
            value = timeLabel.string(from: date)
        } else if let date = dayKey.date(from: String(source.prefix(10))) {
            value = dateLabel.string(from: date)
        } else {
            value = "—"
        }
        labelCache[source] = value
        return value
    }

    private static var labelCache: [String: String] = [:]
    private static var dayCache: [String: String] = [:]
    private static let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Tashkent") ?? .gmt
        value.locale = Locale(identifier: "ru_RU")
        return value
    }()
    private static let monthDay = formatter("d MMMM")
    private static let monthDayYear = formatter("d MMM yyyy")

    static func groupKey(_ source: String) -> String {
        let day = eventDay(source)
        guard day.count == 10, dayKey.date(from: day) != nil else { return "" }
        return day
    }

    static func sectionTitle(_ day: String, now: Date = Date()) -> String {
        guard !day.isEmpty, let date = dayKey.date(from: String(day.prefix(10))) else { return "Без даты" }
        if day == key(now) { return "Сегодня" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), day == key(yesterday) {
            return "Вчера"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return monthDay.string(from: date)
        }
        return monthDayYear.string(from: date).replacingOccurrences(of: ".", with: "")
    }

    static func grouped<Item>(_ items: [Item], date: (Item) -> String) -> [(key: String, items: [Item])] {
        var buckets: [String: [Item]] = [:]
        for item in items {
            buckets[groupKey(date(item)), default: []].append(item)
        }
        let dated = buckets.keys.filter { !$0.isEmpty }.sorted(by: >)
        var result = dated.map { (key: $0, items: buckets[$0] ?? []) }
        if let undated = buckets[""], !undated.isEmpty {
            result.append((key: "", items: undated))
        }
        return result
    }

    static func defaultExpandedDates(keys: [String], pending: Set<String>) -> Set<String> {
        Set(keys.filter { pending.contains($0) })
    }
}

enum RegisterScope: String, Equatable {
    case all, open, finished
}

enum RegisterDefaults {
    /// Open the active filter only when something is actually waiting; otherwise show every record.
    static func scope(activeCount: Int) -> RegisterScope {
        activeCount > 0 ? .open : .all
    }
}

extension Decimal {
    private static func displayFormatter(min: Int, max: Int, decimalSeparator: String = ",") -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.numberStyle = .decimal
        f.minimumFractionDigits = min
        f.maximumFractionDigits = max
        f.roundingMode = .halfUp
        f.usesGroupingSeparator = true
        f.groupingSeparator = " "
        f.decimalSeparator = decimalSeparator
        f.groupingSize = 3
        return f
    }

    private static let quantityFormatter = displayFormatter(min: 0, max: 3, decimalSeparator: ".")
    private static let moneyCentsFormatter = displayFormatter(min: 2, max: 2, decimalSeparator: ".")
    private static let wholeMoneyFormatter = displayFormatter(min: 0, max: 0, decimalSeparator: ".")
    private static let unitPriceFormatter = displayFormatter(min: 2, max: 2, decimalSeparator: ".")
    private static let unitPriceFineFormatter = displayFormatter(min: 0, max: 3, decimalSeparator: ".")
    private static let percentFormatter = displayFormatter(min: 0, max: 1, decimalSeparator: ".")
    private static let unsignedInput = try! NSRegularExpression(pattern: #"^[0-9]{1,15}(\.[0-9]{1,6})?$"#)

    private static func matches(_ text: String, _ regex: NSRegularExpression) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private func formatted(_ formatter: NumberFormatter) -> String {
        let value = NSDecimalNumber(decimal: self)
        return formatter.string(from: value) ?? value.stringValue
    }

    /// Weights, quantities and other non-money figures: at most 3 decimals, trailing zeros trimmed, dot separator.
    var display: String {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 3, .plain)
        return rounded.formatted(Self.quantityFormatter)
    }

    static func isWholeUnitCurrency(_ currency: String) -> Bool {
        let key = currency.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        if ["uzs", "сум", "sum", "som", "сўм", "сум.", "so'm", "so‘m", "soum"].contains(key) { return true }
        return key.contains("сум") || key.contains("so'm") || key.contains("so‘m")
    }

    static func isDollarCurrency(_ currency: String) -> Bool {
        let key = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return key == "USD" || key == "$" || key == "US$"
    }

    /// Display symbol. USD is shown as `$`.
    static func displayCurrency(_ currency: String) -> String {
        let symbol = currency.trimmingCharacters(in: .whitespacesAndNewlines)
        if isDollarCurrency(symbol) { return "$" }
        return symbol
    }

    func moneyDisplay(currency: String = "") -> String {
        if Self.isWholeUnitCurrency(currency) {
            var value = self
            var rounded = Decimal()
            NSDecimalRound(&rounded, &value, 0, .plain)
            return rounded.formatted(Self.wholeMoneyFormatter)
        }
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        var whole = Decimal()
        var copy = rounded
        NSDecimalRound(&whole, &copy, 0, .plain)
        if whole == rounded {
            return rounded.formatted(Self.wholeMoneyFormatter)
        }
        return rounded.formatted(Self.moneyCentsFormatter)
    }

    func money(_ currency: String) -> String {
        let amount = moneyDisplay(currency: currency)
        let symbol = Self.displayCurrency(currency)
        return symbol.isEmpty ? amount : "\(amount) \(symbol)"
    }

    var unitPriceDisplay: String {
        var value = self
        var fine = Decimal()
        NSDecimalRound(&fine, &value, 3, .plain)
        var standard = fine
        var coarse = Decimal()
        NSDecimalRound(&coarse, &standard, 2, .plain)
        if coarse == fine {
            return coarse.formatted(Self.unitPriceFormatter)
        }
        return fine.formatted(Self.unitPriceFineFormatter)
    }

    func unitPriceAmount(_ currency: String) -> String {
        if Self.isWholeUnitCurrency(currency) || Self.isDollarCurrency(currency) {
            return moneyDisplay(currency: currency)
        }
        return unitPriceDisplay
    }

    func unitPrice(_ currency: String, unit: String) -> String {
        let price = unitPriceAmount(currency)
        let symbol = Self.displayCurrency(currency)
        if symbol.isEmpty { return "\(price) / \(unit)" }
        return "\(price) \(symbol) / \(unit)"
    }

    var percentDisplay: String {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 1, .plain)
        return "\(rounded.formatted(Self.percentFormatter))%"
    }

    static func input(_ value: String) -> Decimal? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard Self.matches(normalized, Self.unsignedInput) else { return nil }
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), !value.isNaN, value >= 0 else { return nil }
        return value
    }
}

struct MaterialShortage: Identifiable, Equatable {
    var id: String { material }
    let material: String
    let unit: String
    let required: Decimal
    let available: Decimal
    var deficit: Decimal {
        let gap = required - available
        return gap > 0 ? gap : 0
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
    let operation = UUID()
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

    static func previewLines(task: Production, amount: Decimal, materials: [Material]) -> [Line] {
        guard amount > 0, task.quantity > 0 else { return [] }
        let stock = Dictionary(grouping: materials, by: \.name)
        let grouped = Dictionary(grouping: task.ingredients, by: \.material)
        return grouped.keys.sorted().compactMap { name in
            guard let items = grouped[name] else { return nil }
            let total = items.reduce(Decimal.zero) { $0 + $1.quantity }
            let used = amount == task.quantity ? total : total * amount / task.quantity
            let row = stock[name]?.count == 1 ? stock[name]?.first : nil
            return Line(
                need: Need(material: name, required: total, unit: row?.unit ?? ""),
                available: row?.quantity ?? 0,
                used: used
            )
        }
    }

    static func shortages(task: Production, amount: Decimal, materials: [Material]) -> [MaterialShortage] {
        guard amount > 0, task.quantity > 0 else { return [] }
        let stock = Dictionary(grouping: materials, by: \.name)
        let grouped = Dictionary(grouping: task.ingredients, by: \.material)
        return grouped.keys.sorted().compactMap { name in
            guard let items = grouped[name] else { return nil }
            let total = items.reduce(Decimal.zero) { $0 + $1.quantity }
            let used = amount == task.quantity ? total : total * amount / task.quantity
            let row = stock[name]?.count == 1 ? stock[name]?.first : nil
            let available = row?.quantity ?? 0
            let unit = row?.unit ?? ""
            guard used > available else { return nil }
            return MaterialShortage(material: name, unit: unit, required: used, available: available)
        }
    }
}

struct Recipe: Codable, Equatable, Identifiable {
    struct Part: Codable, Equatable {
        let material: String
        let quantity: Decimal
        let unit: String

        private enum CodingKeys: String, CodingKey { case material, quantity, unit }

        init(material: String, quantity: Decimal, unit: String) {
            self.material = material
            self.quantity = quantity
            self.unit = unit
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            material = Flex.string(values, .material) ?? ""
            quantity = try Flex.decimal(values, .quantity)
            unit = Flex.string(values, .unit) ?? ""
            guard !material.isEmpty, !unit.isEmpty else { throw StockError.invalid }
        }
    }
    var serverId: String? = nil
    let name: String
    let outputUnit: String
    let outputQuantity: Decimal
    let ingredients: [Part]
    var created: String? = nil
    var price: Decimal? = nil
    var id: String {
        if let serverId, !serverId.isEmpty { return "recipe:\(serverId)" }
        return "recipe:\(name)|\(created ?? "")|\(outputUnit)|\(outputQuantity)"
    }

    private enum CodingKeys: String, CodingKey {
        case serverId = "id", name, outputUnit, outputQuantity, ingredients, created, price
    }

    init(name: String, outputUnit: String, outputQuantity: Decimal, ingredients: [Part],
         serverId: String? = nil, created: String? = nil, price: Decimal? = nil) {
        self.serverId = serverId
        self.name = name
        self.outputUnit = outputUnit
        self.outputQuantity = outputQuantity
        self.ingredients = ingredients
        self.created = created
        self.price = price
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? values.decode(Int64.self, forKey: .serverId) { serverId = String(number) }
        else { serverId = try values.decodeIfPresent(String.self, forKey: .serverId) }
        name = try values.decode(String.self, forKey: .name)
        outputUnit = try values.decode(String.self, forKey: .outputUnit)
        outputQuantity = try Flex.decimal(values, .outputQuantity)
        ingredients = try values.decodeIfPresent([Part].self, forKey: .ingredients) ?? []
        created = Flex.string(values, .created)
        price = Flex.decimalIfPresent(values, .price)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(serverId, forKey: .serverId)
        try values.encode(name, forKey: .name)
        try values.encode(outputUnit, forKey: .outputUnit)
        try values.encode(outputQuantity, forKey: .outputQuantity)
        try values.encode(ingredients, forKey: .ingredients)
        try values.encodeIfPresent(created, forKey: .created)
        try values.encodeIfPresent(price, forKey: .price)
    }
}

struct Sale: Decodable, Identifiable, Equatable {
    let id: Int64
    let productName: String
    let unit: String?
    let price: Decimal?
    let quantity: Decimal
    let counterpartyId: Purchase.PartnerID?
    let date: String
    let shipped: Bool
    let shippedDate: String?

    private enum CodingKeys: String, CodingKey {
        case id, productName, unit, price, quantity, counterpartyId, date, shipped, shippedDate
    }

    init(id: Int64, productName: String, unit: String?, price: Decimal?, quantity: Decimal,
         counterpartyId: Purchase.PartnerID?, date: String, shipped: Bool, shippedDate: String?) {
        self.id = id
        self.productName = productName
        self.unit = unit
        self.price = price
        self.quantity = quantity
        self.counterpartyId = counterpartyId
        self.date = date
        self.shipped = shipped
        self.shippedDate = shippedDate
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try Flex.int64(values, .id)
        productName = Flex.string(values, .productName) ?? ""
        unit = Flex.string(values, .unit)
        price = Flex.decimalIfPresent(values, .price)
        quantity = try Flex.decimal(values, .quantity)
        counterpartyId = try values.decodeIfPresent(Purchase.PartnerID.self, forKey: .counterpartyId)
        date = Flex.string(values, .date) ?? ""
        shipped = Flex.bool(values, .shipped)
        shippedDate = Flex.string(values, .shippedDate)
        guard !productName.isEmpty else { throw StockError.invalid }
    }
}

enum NewRecord: String, Identifiable, Codable {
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

    func alternatives(for index: Int, stock: [Material]) -> [String] {
        guard ingredients.indices.contains(index) else { return [] }
        let part = ingredients[index]
        let dimension = Self.unitScale(part.unit).0
        return Dictionary(grouping: stock, by: \.name).compactMap { name, rows -> String? in
            guard !dimension.isEmpty, !name.isEmpty, name != part.material, rows.count == 1,
                  let row = rows.first, Self.unitScale(row.unit).0 == dimension else { return nil }
            return name
        }.sorted()
    }

    func requirements(for amount: Decimal, stock: [Material], replacements: [Int: String] = [:]) throws -> [Production.Ingredient] {
        guard amount > 0, outputQuantity > 0, !ingredients.isEmpty else { throw StockError.changed }
        let rows = Dictionary(grouping: stock, by: \.name)
        guard replacements.keys.allSatisfy(ingredients.indices.contains) else { throw StockError.changed }
        return try ingredients.enumerated().map { index, part in
            let material = replacements[index] ?? part.material
            guard !material.isEmpty, let matches = rows[material], matches.count == 1, let row = matches.first else {
                throw StockError.changed
            }
            let source = Self.unitScale(part.unit)
            let target = Self.unitScale(row.unit)
            guard !source.0.isEmpty, source.0 == target.0 else { throw StockError.changed }
            let quantity = (part.quantity * source.1 / target.1) * amount / outputQuantity
            guard quantity > 0 else { throw StockError.invalid }
            return Production.Ingredient(material: material, quantity: quantity)
        }
    }

    func shortages(for amount: Decimal, stock: [Material], replacements: [Int: String] = [:]) -> [MaterialShortage] {
        guard amount > 0, outputQuantity > 0, !ingredients.isEmpty else { return [] }
        if let needs = try? requirements(for: amount, stock: stock, replacements: replacements) {
            let rows = Dictionary(grouping: stock, by: \.name)
            return needs.compactMap { need in
                let row = rows[need.material]?.count == 1 ? rows[need.material]?.first : nil
                let available = row?.quantity ?? 0
                guard need.quantity > available else { return nil }
                return MaterialShortage(material: need.material, unit: row?.unit ?? "", required: need.quantity, available: available)
            }
        }
        return ingredients.enumerated().compactMap { index, part in
            let material = replacements[index] ?? part.material
            let required = (part.quantity * amount / outputQuantity).weightRounded
            let matches = stock.filter { $0.name == material }
            let row = matches.count == 1 ? matches.first : nil
            let available = row?.quantity ?? 0
            guard required > available else { return nil }
            return MaterialShortage(material: material, unit: row?.unit ?? part.unit, required: required, available: available)
        }
    }
}

struct RecordDraft: Codable {
    struct Payload: Codable {
        var ingredients: [Production.Ingredient]? = nil
        var fixedIngredients: Bool? = nil
        let materialName: String?
        let productName: String?
        let name: String?
        let unit: String
        let quantity: Decimal
        let counterpartyId: Int64?
        let price: Decimal?
    }
    let operation: UUID
    let kind: NewRecord
    let payload: Payload
    let recipe: Recipe?
    let replacements: [Int: String]
    let stockUnits: [String]

    init(kind: NewRecord, item: Material?, recipe: Recipe?, quantity: String, price: String, party: Int64?, stock: [Material] = [], replacements: [Int: String] = [:]) throws {
        guard let amount = Decimal.input(quantity), amount > 0 else { throw StockError.invalid }
        operation = UUID()
        self.kind = kind
        self.replacements = replacements
        if kind == .production {
            guard let recipe, recipe.outputQuantity > 0, !recipe.outputUnit.isEmpty, !recipe.name.isEmpty,
                  !recipe.ingredients.isEmpty, recipe.ingredients.allSatisfy({ $0.quantity > 0 && !$0.material.isEmpty })
            else { throw StockError.changed }
            self.recipe = recipe
            let parts = try recipe.requirements(for: amount, stock: stock, replacements: replacements)
            stockUnits = parts.map { part in stock.first { $0.name == part.material }?.unit ?? "" }
            payload = Payload(ingredients: parts, fixedIngredients: replacements.isEmpty ? nil : true,
                              materialName: nil, productName: nil, name: recipe.name, unit: recipe.outputUnit,
                              quantity: amount, counterpartyId: nil, price: nil)
        } else {
            guard let item, !item.name.isEmpty, !item.unit.isEmpty,
                  let value = Decimal.input(price), value >= 0,
                  amount * value <= Decimal(9_007_199_254_740_991) else { throw StockError.invalid }
            guard replacements.isEmpty else { throw StockError.invalid }
            stockUnits = []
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

struct ShipmentPlan {
    let sale: Sale
    let operation = UUID()
    let available: Decimal
    var remaining: Decimal { available - sale.quantity }

    init(sale: Sale, products: [Material]) throws {
        let matching = products.filter { $0.name == sale.productName }
        guard sale.id > 0, !sale.shipped, sale.quantity > 0, let price = sale.price, price >= 0,
              matching.count == 1, let product = matching.first, !product.unit.isEmpty,
              sale.unit == product.unit else { throw StockError.changed }
        guard product.quantity >= sale.quantity else { throw StockError.short(sale.productName) }
        self.sale = sale
        available = product.quantity
    }

    func check(_ sales: [Sale], products: [Material]) throws {
        guard sales.filter({ $0.id == sale.id }) == [sale] else { throw StockError.changed }
        let fresh = try ShipmentPlan(sale: sale, products: products)
        guard fresh.available == available else { throw StockError.changed }
    }
}

struct MovementReport {
    struct Metric {
        private(set) var count = 0
        private(set) var value: Decimal = 0
        private(set) var missing = 0
        mutating func add(_ amount: Decimal?) {
            count += 1
            if let amount { value += amount } else { missing += 1 }
        }
    }
    var received = Metric()
    var shipped = Metric()
    var production: [String: Decimal] = [:]
    var missingDates = 0
    let first: String
    let last: String

    init(days: Int, now: Date, purchases: [Purchase], sales: [Sale], jobs: [Production]) {
        let start = WarehouseDate.key(now.addingTimeInterval(-86400 * Double(max(0, days - 1))))
        let end = WarehouseDate.key(now)
        first = start
        last = end
        let formatter = WarehouseDate.formatter("yyyy-MM-dd")
        func includes(_ raw: String?, missing: inout Int) -> Bool {
            let day = WarehouseDate.eventDay(raw ?? "")
            guard day.count == 10, let date = formatter.date(from: day), formatter.string(from: date) == day else {
                missing += 1
                return false
            }
            return day >= start && day <= end
        }
        for row in purchases where row.received {
            if includes(row.receivedDate, missing: &missingDates) { received.add(row.amount) }
        }
        for sale in sales where sale.shipped {
            if includes(sale.shippedDate, missing: &missingDates) { shipped.add(sale.price.map { $0 * sale.quantity }) }
        }
        for job in jobs where job.status == "completed" {
            if includes(job.completedDate, missing: &missingDates) { production[job.unit, default: 0] += job.quantity }
        }
    }
}

struct PurchaseLine: Identifiable {
    let item: Material
    var id: String { item.id }
    var quantity = ""
    var amount = ""
    var totalMode = false
    var offer: SupplierQuote?

    mutating func changeSupplier(to newOffer: SupplierQuote?) {
        if !totalMode && (amount.isEmpty || amount == offer?.price.fieldText) {
            amount = newOffer?.price.fieldText ?? ""
        }
        offer = newOffer
    }

    var unitPrice: Decimal? { Decimal.unitPrice(quantity: quantity, amount: amount, totalMode: totalMode) }

    mutating func switchMode(_ total: Bool) {
        guard total != totalMode else { return }
        let price = unitPrice
        totalMode = total
        if let price, let count = Decimal.input(quantity), count > 0 {
            amount = (total ? price * count : price).fieldText
        } else { amount = "" }
    }

    var total: Decimal? {
        guard let q = Decimal.input(quantity), q > 0, let price = unitPrice,
              q * price <= Decimal(9_007_199_254_740_991) else { return nil }
        return (q * price).moneyRounded
    }

    func record(party: Int64?) throws -> RecordDraft {
        guard let unitPrice else { throw StockError.invalid }
        return try RecordDraft(kind: .purchase, item: item, recipe: nil, quantity: quantity,
                               price: unitPrice.fieldText, party: party)
    }
}

struct DocumentBatch {
    let records: [RecordDraft]
    let operation = UUID()

    init(_ records: [RecordDraft]) throws {
        guard let first = records.first, records.count <= 100,
              records.allSatisfy({ $0.kind == first.kind }),
              Set(records.map(\.operation)).count == records.count else { throw StockError.invalid }
        self.records = records
    }

    struct Receipt: Decodable {
        struct Row: Decodable {
            let index: Int
            let ok: Bool
            let error: String?
        }
        let results: [Row]
    }

    func summary(_ receipt: Receipt) throws -> String {
        guard receipt.results.map(\.index).sorted() == Array(records.indices) else { throw StockError.failed }
        let failures = receipt.results.filter { !$0.ok }
        let lines = failures.map { row -> String in
            let payload = records[row.index].payload
            let name = payload.name ?? payload.productName ?? payload.materialName ?? ""
            return "№\(row.index + 1) \(name) · \(row.error ?? "не сохранено")"
        }
        return (["Сохранено \(records.count - failures.count) из \(records.count)"] + lines).joined(separator: "\n")
    }
}

struct PurchaseAddition: Encodable {
    let original: Purchase
    let appendQuantity: Decimal
    let operation = UUID()
    var after: Decimal { original.quantity + appendQuantity }

    init?(_ draft: RecordDraft, orders: [Purchase], now: Date = Date()) {
        let matches = orders.filter { draft.sameOrder($0, now: now) }
        guard matches.count == 1, let row = matches.first, row.canReceive, let price = row.price,
              (row.quantity + draft.payload.quantity) * price <= Decimal(9_007_199_254_740_991)
        else { return nil }
        original = row
        appendQuantity = draft.payload.quantity
    }

    enum Keys: String, CodingKey {
        case expectedPriceState, appendQuantity, materialName, quantity, counterpartyId, unit, price, total, date, received, receivedDate
    }

    func encode(to encoder: Encoder) throws {
        var body = encoder.container(keyedBy: Keys.self)
        try body.encode(appendQuantity, forKey: .appendQuantity)
        var state = body.nestedContainer(keyedBy: Keys.self, forKey: .expectedPriceState)
        try state.encode(original.materialName, forKey: .materialName)
        try state.encode(original.counterpartyId, forKey: .counterpartyId)
        try state.encode(original.quantity, forKey: .quantity)
        try state.encode(original.unit, forKey: .unit)
        try state.encode(original.price, forKey: .price)
        try state.encode(original.total, forKey: .total)
        try state.encode(original.date, forKey: .date)
        try state.encode(original.received, forKey: .received)
        try state.encode(original.receivedDate, forKey: .receivedDate)
    }
}

struct SavedList: Codable {
    let records: [RecordDraft]
    let uncertain: Bool
    let savedAt: Date
    init(records: [RecordDraft], uncertain: Bool = false) throws {
        _ = try DocumentBatch(records)
        self.records = records
        self.uncertain = uncertain
        savedAt = Date()
    }
    func remaining(after receipt: DocumentBatch.Receipt) throws -> SavedList? {
        _ = try DocumentBatch(records).summary(receipt)
        let failed = receipt.results.filter { !$0.ok }.map(\.index).sorted().map { records[$0] }
        return failed.isEmpty ? nil : try SavedList(records: failed)
    }
}

struct TeamMessage: Decodable, Identifiable {
    let id: Int64
    let author: String?
    let author_name: String?
    let body: String
    let created: String
    var replyTo: Int64? = nil
    var replyAuthor: String? = nil
    var replyBody: String? = nil
    var attachmentName: String? = nil

    private enum CodingKeys: String, CodingKey {
        case id, author, author_name, body, created, replyTo, reply_to, replyAuthor, reply_author, replyBody, reply_body
        case attachment, attachmentName, fileName, photo
    }

    init(id: Int64, author_name: String?, body: String, created: String, author: String? = nil,
         replyTo: Int64? = nil, replyAuthor: String? = nil, replyBody: String? = nil, attachmentName: String? = nil) {
        self.id = id
        self.author = author
        self.author_name = author_name
        self.body = body
        self.created = created
        self.replyTo = replyTo
        self.replyAuthor = replyAuthor
        self.replyBody = replyBody
        self.attachmentName = attachmentName
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? values.decode(Int64.self, forKey: .id) { id = number }
        else if let text = try? values.decode(String.self, forKey: .id), let number = Int64(text) { id = number }
        else { throw StockError.invalid }
        author = try values.decodeIfPresent(String.self, forKey: .author)
        author_name = try values.decodeIfPresent(String.self, forKey: .author_name)
        body = try values.decode(String.self, forKey: .body)
        created = try values.decode(String.self, forKey: .created)
        replyTo = Self.int64(values, .replyTo) ?? Self.int64(values, .reply_to)
        replyAuthor = try values.decodeIfPresent(String.self, forKey: .replyAuthor)
            ?? values.decodeIfPresent(String.self, forKey: .reply_author)
        replyBody = try values.decodeIfPresent(String.self, forKey: .replyBody)
            ?? values.decodeIfPresent(String.self, forKey: .reply_body)
        attachmentName = try values.decodeIfPresent(String.self, forKey: .attachmentName)
            ?? values.decodeIfPresent(String.self, forKey: .fileName)
            ?? values.decodeIfPresent(String.self, forKey: .attachment)
            ?? values.decodeIfPresent(String.self, forKey: .photo)
    }

    private static func int64(_ values: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        if let number = try? values.decode(Int64.self, forKey: key) { return number }
        if let text = try? values.decode(String.self, forKey: key) { return Int64(text) }
        return nil
    }
}

struct ChatPerson: Decodable, Identifiable {
    let username: String
    let name: String?
    let role: String?
    let unread: Int?
    var id: String { username }
}

struct ChatPeople: Decodable {
    struct General: Decodable { let unread: Int }
    let general: General
    let people: [ChatPerson]?
}

struct StaffMember: Decodable, Identifiable {
    let id: Int64
    let username: String
    let role: String
    let disabled: Bool?
    let deleted: Bool?
    var fullName: String? = nil

    private enum CodingKeys: String, CodingKey { case id, username, role, disabled, deleted, fullName }

    init(id: Int64, username: String, role: String, disabled: Bool?, deleted: Bool?, fullName: String? = nil) {
        self.id = id
        self.username = username
        self.role = role
        self.disabled = disabled
        self.deleted = deleted
        self.fullName = fullName
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? values.decode(Int64.self, forKey: .id) { id = number }
        else if let text = try? values.decode(String.self, forKey: .id), let number = Int64(text) { id = number }
        else { throw StockError.invalid }
        username = try values.decode(String.self, forKey: .username)
        role = try values.decodeIfPresent(String.self, forKey: .role) ?? "storekeeper"
        disabled = try values.decodeIfPresent(Bool.self, forKey: .disabled)
        deleted = try values.decodeIfPresent(Bool.self, forKey: .deleted)
        fullName = try values.decodeIfPresent(String.self, forKey: .fullName)
    }

    var displayName: String {
        let name = fullName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? username : name
    }
}

struct TillShift: Decodable {
    struct Report: Decodable { let expectedCash: Decimal }
    let id: String
    let report: Report
}

// Identity comes only from the authenticated phone/session response, never from a typed login.
// This selects local files. The server authorizes every operation independently.
struct PhoneWorkspace: Decodable {
    let workspaceId: String
    let generation: String
    let capability: String
    let ready: Bool
    let phase: String

    private struct Actor: Decodable {
        let workspaceId: String
        let subjectId: String
        let kind: String
    }

    private var actor: Actor? {
        guard ready, phase == "ACTIVE", !workspaceId.isEmpty, !generation.isEmpty,
              let payload = capability.split(separator: ".", omittingEmptySubsequences: false).first else { return nil }
        var encoded = String(payload).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let bytes = Data(base64Encoded: encoded),
              let actor = try? JSONDecoder().decode(Actor.self, from: bytes),
              actor.kind == "user", actor.workspaceId == workspaceId, !actor.subjectId.isEmpty else { return nil }
        return actor
    }

    var userID: Int64? {
        guard let subject = actor?.subjectId, subject.hasPrefix("pc-user:"),
              let id = Int64(subject.dropFirst("pc-user:".count)), id > 0 else { return nil }
        return id
    }

    var draftKey: String? {
        guard let actor,
              let key = try? JSONEncoder().encode(["sklad.vectoapp.uz", workspaceId, generation, actor.subjectId])
        else { return nil }
        return key.base64EncodedString()
    }
}

struct TillDraft: Codable, Equatable {
    let shift: String
    var lines: [TillReceipt.Line]
    var method: String
    var discount: String
    var cashPart: String
    var pending: UUID?
}

struct TillReceipt: Encodable {
    struct Line: Codable, Identifiable, Equatable {
        let itemId: String
        let quantity: Decimal
        let price: Decimal
        var id: String { itemId }
    }
    static func adding(_ item: Material, quantity: Decimal, to lines: [Line]) throws -> [Line] {
        guard let id = item.itemId, !id.isEmpty, quantity > 0, let price = item.price, price > 0 else {
            throw StockError.invalid
        }
        var result = lines
        if let index = lines.firstIndex(where: { $0.itemId == id }) {
            let previous = lines[index]
            let total = previous.quantity + quantity
            guard previous.price == price, total <= item.quantity else { throw StockError.changed }
            result[index] = Line(itemId: id, quantity: total, price: price)
        } else {
            guard quantity <= item.quantity else { throw StockError.changed }
            result.append(Line(itemId: id, quantity: quantity, price: price))
        }
        return result
    }

    struct Payment: Codable, Equatable {
        let method: String
        let amount: Decimal
    }
    let opId: UUID
    let warehouseId = "main"
    let lines: [Line]
    let payments: [Payment]
    let discount: Decimal
    let total: Decimal

    init(lines: [Line], method: String, stock: [Material], discount: Decimal = 0, cashPart: Decimal? = nil, opId: UUID = UUID()) throws {
        guard !lines.isEmpty, ["cash","card","transfer","split"].contains(method),
              Set(lines.map(\.itemId)).count == lines.count else { throw StockError.invalid }
        var sum = Decimal.zero
        for line in lines {
            let match = stock.filter { $0.itemId == line.itemId }
            guard !line.itemId.isEmpty, match.count == 1, let row = match.first,
                  row.price == line.price, line.quantity > 0, line.price > 0, line.quantity <= row.quantity
            else { throw StockError.changed }
            sum += (line.quantity * line.price).moneyRounded
        }
        guard sum > 0, sum <= Decimal(9_007_199_254_740_991) else { throw StockError.invalid }
        self.opId = opId
        self.lines = lines
        guard discount >= 0, discount < sum else { throw StockError.invalid }
        self.discount = discount.moneyRounded
        let due = (sum - self.discount).moneyRounded
        total = due
        if method == "split" {
            guard let cashPart, cashPart > 0, cashPart < due else { throw StockError.invalid }
            payments = [Payment(method: "cash", amount: cashPart.moneyRounded), Payment(method: "card", amount: (due - cashPart).moneyRounded)]
        } else {
            guard cashPart == nil else { throw StockError.invalid }
            payments = [Payment(method: method, amount: due)]
        }
    }
}

struct TillHistoryEntry: Decodable, Identifiable {
    let id: String
    let number: String?
    let date: String?
    let warehouseId: String
    let isReturn: Bool
    let status: String
    let total: Decimal
    let discount: Decimal
    struct Item: Decodable {
        let name: String?
        let itemId: String
        let quantity: Decimal
        let price: Decimal
        var line: TillReceipt.Line { .init(itemId: itemId, quantity: quantity, price: price) }
    }
    let lines: [Item]
    let payments: [TillReceipt.Payment]

    func confirms(_ draft: TillDraft) -> Bool {
        guard let pending = draft.pending, UUID(uuidString: id) == pending, status == "paid",
              warehouseId == "main", !isReturn, !lines.isEmpty, lines.map(\.line) == draft.lines,
              discount == Decimal.input(draft.discount.isEmpty ? "0" : draft.discount),
              total > 0, total == lines.reduce(Decimal.zero, { $0 + $1.price * $1.quantity }) - discount
        else { return false }
        if draft.method == "split" {
            guard let cash = Decimal.input(draft.cashPart), cash > 0, cash < total else { return false }
            return payments == [.init(method: "cash", amount: cash), .init(method: "card", amount: total - cash)]
        }
        return payments == [.init(method: draft.method, amount: total)]
    }
}

// Computed once per server snapshot, never on a finger movement or search keystroke.
struct WarehouseIndex {
    let purchases: [Purchase]
    let production: [Production]
    let sales: [Sale]?
    let waiting: [Purchase]
    let pending: [Production]
    let partnerNames: [String: String]
    let inTransit: [String: Int]
    let toShip: [String: Int]
    let byMaterial: [String: [Purchase]]

    init(purchases: [Purchase], production: [Production], sales: [Sale]?, partners: [Partner]?) {
        self.purchases = purchases.sorted { $0.eventDate > $1.eventDate }
        self.production = production.sorted { ($0.completedDate ?? $0.date) > ($1.completedDate ?? $1.date) }
        self.sales = sales?.sorted { $0.date > $1.date }
        waiting = purchases.filter { !$0.received }
        pending = production.filter { $0.status == "pending" }.sorted { $0.date < $1.date }
        partnerNames = Dictionary((partners ?? []).map { (String($0.id), $0.name) }, uniquingKeysWith: { first, _ in first })
        inTransit = waiting.compactMap { $0.counterpartyId?.value }.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        toShip = (sales ?? []).filter { !$0.shipped }.compactMap { $0.counterpartyId?.value }
            .reduce(into: [:]) { $0[$1, default: 0] += 1 }
        byMaterial = Dictionary(grouping: purchases, by: \.materialName)
    }
}

struct CustomerOrder: Decodable, Identifiable, Equatable {
    struct Line: Codable, Equatable {
        let itemId, name, unit: String
        let quantity, price: Decimal
        var subtotal: Decimal { quantity * price }

        private enum CodingKeys: String, CodingKey { case itemId, name, unit, quantity, price }

        init(itemId: String, name: String, unit: String, quantity: Decimal, price: Decimal) {
            self.itemId = itemId
            self.name = name
            self.unit = unit
            self.quantity = quantity
            self.price = price
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            itemId = Flex.string(values, .itemId) ?? ""
            name = Flex.string(values, .name) ?? ""
            unit = Flex.string(values, .unit) ?? ""
            quantity = try Flex.decimal(values, .quantity)
            price = Flex.decimalIfPresent(values, .price) ?? 0
        }
    }
    enum Action: String { case invoice, ship, pay, cancel }
    let id, number, status, date: String
    let invoiceNumber, shippedAt, revision: String?
    let partyId: Int64
    let paymentTermDays: Int?
    let paymentDueDate: String?
    let overdue: Bool?
    let total, paid, due: Decimal
    let lines: [Line]

    private enum CodingKeys: String, CodingKey {
        case id, number, status, date, invoiceNumber, shippedAt, revision, partyId
        case paymentTermDays, paymentDueDate, overdue, total, paid, due, lines
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = Flex.string(values, .id) ?? ""
        number = Flex.string(values, .number) ?? id
        status = Flex.string(values, .status) ?? "order"
        date = Flex.string(values, .date) ?? ""
        invoiceNumber = Flex.string(values, .invoiceNumber)
        shippedAt = Flex.string(values, .shippedAt)
        revision = Flex.string(values, .revision)
        partyId = Flex.int64IfPresent(values, .partyId) ?? 0
        if let days = Flex.int64IfPresent(values, .paymentTermDays) { paymentTermDays = Int(days) }
        else { paymentTermDays = nil }
        paymentDueDate = Flex.string(values, .paymentDueDate)
        if values.contains(.overdue) { overdue = Flex.bool(values, .overdue) }
        else { overdue = nil }
        total = Flex.decimalIfPresent(values, .total) ?? 0
        paid = Flex.decimalIfPresent(values, .paid) ?? 0
        due = Flex.decimalIfPresent(values, .due) ?? max(0, total - paid)
        lines = (try? values.decode([Line].self, forKey: .lines)) ?? []
        guard !id.isEmpty else { throw StockError.invalid }
    }

    var stage: String {
        switch status {
        case "order": return "Заказ"
        case "invoiced": return "Счёт выставлен"
        case "shipped": return "Отгружен"
        case "closed": return "Закрыт"
        case "cancelled": return "Отменён"
        default: return "Обновите приложение"
        }
    }

    func permits(_ action: Action, amount: Decimal? = nil) -> Bool {
        guard UUID(uuidString: id) != nil, revision?.isEmpty == false,
              ["order", "invoiced", "shipped"].contains(status) else { return false }
        switch action {
        case .pay: return amount.map { $0 > 0 && $0 <= due } ?? false
        case .ship: return shippedAt == nil && status != "shipped"
        case .invoice: return invoiceNumber == nil
        case .cancel: return paid == 0 && shippedAt == nil && status != "shipped"
        }
    }
}

struct OrderPolicy: Decodable {
    let terms: [String: Int]
    let canSetTerms: Bool
}

struct NewOrder: Codable, Equatable {
    struct Item: Codable, Equatable {
        let itemId: String
        let quantity, price: Decimal
    }
    let partyId: Int64
    let lines: [Item]
    let paymentTermDays: Int?

    init?(party: Int64?, rows: [CustomerOrder.Line], days: String, mayChange: Bool) {
        guard let party, party > 0, !rows.isEmpty,
              rows.allSatisfy({ !$0.itemId.isEmpty && $0.quantity > 0 && $0.price >= 0 }) else { return nil }
        if days.isEmpty { paymentTermDays = nil }
        else {
            guard mayChange, let term = Int(days), (0...365).contains(term) else { return nil }
            paymentTermDays = term
        }
        partyId = party
        lines = rows.map { Item(itemId: $0.itemId, quantity: $0.quantity, price: $0.price) }
    }
}

// Only a confirmed tap can send an order. Keep the original key across app restarts.
struct PendingOrder: Codable, Equatable {
    let draft: NewOrder
    let key: UUID
    let created: Date

    func mayRetry(at now: Date) -> Bool {
        // Server retains the response for 24 hours. Leave an hour for clock skew.
        let age = now.timeIntervalSince(created)
        return age >= 0 && age < 23 * 3600
    }
    var total: Decimal { draft.lines.reduce(Decimal.zero) { $0 + $1.quantity * $1.price } }
}

struct WarehouseAttention {
    let transit, production, shortages, shipments: Int
    var total: Int { transit + production + shortages + shipments }

    init(_ index: WarehouseIndex, stock: [Material], minimum: Decimal?) {
        transit = index.waiting.count
        production = index.pending.count
        shortages = stock.filter { $0.needsStock(minimum) }.count
        shipments = index.sales?.filter { !$0.shipped }.count ?? 0
    }
}

struct StockEditDraft {
    let original: Material
    let product: Bool
    var quantity = ""
    var price = ""

    init(original: Material, product: Bool, quantity: String? = nil, price: String? = nil) {
        self.original = original
        self.product = product
        self.quantity = quantity ?? original.quantity.editText
        self.price = price ?? (product ? original.price : (original.basePrice ?? original.price))?.editText ?? ""
    }

    var oldPrice: Decimal? { product ? original.price : (original.basePrice ?? original.price) }
    func matches(_ current: Material) -> Bool {
        guard let revision = original.revision, !revision.isEmpty else { return false }
        return current.revision == revision && original.id == current.id && original.name == current.name
            && original.unit == current.unit && original.quantity == current.quantity
            && original.price == current.price && original.basePrice == current.basePrice
    }
    func correction(for current: Material) -> StockCorrection? {
        guard matches(current) else { return nil }
        return StockCorrection(row: original, product: product, quantity: quantity, amount: price)
    }
}

struct StockCorrection: Encodable, Equatable {
    let name, expectedRevision: String
    let change, basePrice, price: Decimal?

    init?(row: Material, product: Bool, quantity: String, amount: String) {
        guard let revision = row.revision, !revision.isEmpty else { return nil }
        name = row.name
        expectedRevision = revision
        let oldPrice = product ? row.price : (row.basePrice ?? row.price)
        if quantity.isEmpty { change = nil }
        else {
            guard let next = Decimal.input(quantity), next >= 0 else { return nil }
            change = next == row.quantity ? nil : next - row.quantity
        }
        var replacement: Decimal?
        if !amount.isEmpty {
            guard let oldPrice, let next = Decimal.input(amount), next >= 0 else { return nil }
            if next != oldPrice { replacement = next }
        }
        price = product ? replacement : nil
        basePrice = product ? nil : replacement
        guard change != nil || replacement != nil else { return nil }
    }
}

struct QuickWeightDraft {
    enum Mode: String, Equatable, Hashable { case set, delta }

    let original: Material
    let product: Bool
    var mode: Mode = .set
    var input = ""

    var current: Decimal { original.quantity }

    var target: Decimal? {
        guard let value = Decimal.input(input.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "−", with: "-"))
                ?? signedInput(input) else { return nil }
        switch mode {
        case .set:
            return value >= 0 ? value : nil
        case .delta:
            let next = current + value
            return next >= 0 ? next : nil
        }
    }

    func applying(_ step: Decimal) -> QuickWeightDraft {
        var next = self
        let base: Decimal
        if mode == .set {
            base = Decimal.input(input) ?? current
            let value = max(0, base + step)
            next.input = value.fieldText
        } else {
            base = signedInput(input) ?? 0
            next.input = (base + step).fieldText
        }
        return next
    }

    func correction(for row: Material) -> StockCorrection? {
        guard row.revision == original.revision, row.id == original.id, let target else { return nil }
        return StockCorrection(row: original, product: product, quantity: target.fieldText, amount: "")
    }

    private static let signedInputPattern = try! NSRegularExpression(pattern: #"^-?[0-9]{1,15}(\.[0-9]{1,6})?$"#)

    private static func matches(_ text: String, _ regex: NSRegularExpression) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static let quickAdjustments: [Decimal] = [-10, -1, 1, 10]

    static func steps(for unit: String) -> [Decimal] {
        let key = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["шт", "pcs", "pc", "уп"].contains(key) { return [-10, -5, -1, 1, 5, 10] }
        if ["г", "гр", "ml", "мл"].contains(key) { return [-100, -50, -10, 10, 50, 100] }
        return [-10, -5, -1, 1, 5, 10]
    }

    func zeroed() -> QuickWeightDraft {
        var next = self
        next.mode = .set
        next.input = Decimal.zero.fieldText
        return next
    }

    private func signedInput(_ value: String) -> Decimal? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "−", with: "-")
        guard Self.matches(trimmed, Self.signedInputPattern) else { return nil }
        return Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX"))
    }
}


// Prices quoted by suppliers apply to future purchases. Lot values refer to existing stock.
struct StockLots: Decodable {
    struct Item: Decodable {
        struct Lot: Decodable {
            let partyId: Purchase.PartnerID?
            let partyName: String?
            let quantity: Decimal
            let price: Decimal?
        }
        let name: String
        let quantity: Decimal
        let value: Decimal?
        let avgPrice: Decimal?
        let lots: [Lot]

        func selection(_ supplier: Int64?) -> (quantity: Decimal, value: Decimal?, average: Decimal?) {
            guard let supplier else { return (quantity, value, avgPrice) }
            let chosen = lots.filter { $0.partyId?.value == String(supplier) }
            let count = chosen.reduce(Decimal.zero) { $0 + $1.quantity }
            guard value != nil, chosen.allSatisfy({ $0.price != nil }) else { return (count, nil, nil) }
            let money = chosen.reduce(Decimal.zero) { $0 + $1.quantity * ($1.price ?? 0) }
            return (count, money, count > 0 ? money / count : nil)
        }
    }
    let items: [Item]
}

struct SupplierQuote {
    let price: Decimal
    let source: String
    static func find(item: Material, party: Int64?, prices: [String: [String: Decimal]], purchases: [Purchase]) -> Self? {
        if let party {
            if let value = prices[String(party)]?[item.name], value >= 0 {
                return Self(price: value, source: "Цена поставщика")
            }
            if let latest = purchases.filter({ $0.materialName == item.name && $0.counterpartyId?.value == String(party) &&
                ($0.unit ?? item.unit) == item.unit && ($0.price ?? -1) > 0 }).max(by: { ($0.date, $0.id) < ($1.date, $1.id) }),
               let value = latest.price {
                return Self(price: value, source: "Последняя закупка")
            }
        }
        return (item.basePrice ?? item.price).flatMap { $0 > 0 ? Self(price: $0, source: "Цена склада") : nil }
    }
}

extension Decimal {
    var moneyRounded: Decimal {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return rounded
    }

    var weightRounded: Decimal {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 6, .plain)
        return rounded
    }

    var fieldText: String {
        var original = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &original, 6, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    var editText: String {
        fieldText.replacingOccurrences(of: ".", with: ",")
    }

    static func unitPrice(quantity: String, amount: String, totalMode: Bool) -> Decimal? {
        guard let value = input(amount), value >= 0 else { return nil }
        guard totalMode else { return value }
        guard let quantity = input(quantity), quantity > 0 else { return nil }
        guard let price = input((value / quantity).fieldText) else { return nil }
        return value.moneyRounded == (quantity * price).moneyRounded ? price : nil
    }
}

struct InventoryValuation {
    let total: Decimal?
    let priced: Int
    let unpriced: Int

    init(stock: [Material], lots: StockLots?, supplier: Int64?) {
        if let supplier {
            guard let lots else { total = nil; priced = 0; unpriced = 0; return }
            let selected = lots.items.map { $0.selection(supplier) }.filter { $0.quantity > 0 }
            let known = selected.compactMap { $0.value }
            priced = known.filter { $0 > 0 }.count
            unpriced = selected.count - priced
            total = known.isEmpty && !selected.isEmpty ? nil : known.reduce(Decimal.zero, +)
        } else {
            let rows = stock.filter { $0.quantity > 0 }
            let values = rows.compactMap { item -> Decimal? in
                if let lot = lots?.items.first(where: { $0.name == item.name }), lot.quantity == item.quantity {
                    return lot.value
                }
                return item.price.map { item.quantity * $0 }
            }
            priced = values.filter { $0 > 0 }.count
            unpriced = rows.count - priced
            total = values.isEmpty && !rows.isEmpty ? nil : values.reduce(Decimal.zero, +)
        }
    }
}
