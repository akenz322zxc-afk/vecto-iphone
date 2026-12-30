import Foundation

enum RussianPlural {
    static func plural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        form(count, one, few, many)
    }

    static func form(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let n = abs(count) % 100
        let d = n % 10
        let word: String
        if n > 10 && n < 20 { word = many }
        else if d == 1 { word = one }
        else if d >= 2 && d <= 4 { word = few }
        else { word = many }
        return "\(count) \(word)"
    }
}

struct TeamTask: Decodable, Identifiable, Equatable {
    let id: Int64
    let title: String
    let note: String?
    let due: String?
    let assignee: String?
    let author: String?
    let status: String

    private enum CodingKeys: String, CodingKey { case id, title, note, due, assignee, author, status }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? values.decode(Int64.self, forKey: .id) { id = number }
        else if let text = try? values.decode(String.self, forKey: .id), let number = Int64(text) { id = number }
        else { throw StockError.invalid }
        title = try values.decode(String.self, forKey: .title)
        note = try values.decodeIfPresent(String.self, forKey: .note)
        due = try values.decodeIfPresent(String.self, forKey: .due)
        assignee = try values.decodeIfPresent(String.self, forKey: .assignee)
        author = try values.decodeIfPresent(String.self, forKey: .author)
        status = try values.decodeIfPresent(String.self, forKey: .status) ?? "open"
    }

    var done: Bool { status == "done" }
    var open: Bool { status != "done" }

    func overdue(on day: String) -> Bool {
        guard open, let due, due.count >= 10 else { return false }
        return String(due.prefix(10)) < day
    }

    func canChange(username: String?, role: String?) -> Bool {
        role == "admin" || (username != nil && (username == author || username == assignee))
    }
}

struct TaskDraft: Equatable {
    let title: String
    let note: String?
    let due: String?
    let assignee: String?

    init(title: String, note: String, due: String, assignee: String) throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200 else { throw StockError.invalid }
        self.title = name
        let details = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = details.isEmpty ? nil : details
        let day = due.trimmingCharacters(in: .whitespacesAndNewlines)
        if day.isEmpty { self.due = nil }
        else {
            guard day.count == 10, WarehouseDate.formatter("yyyy-MM-dd").date(from: day) != nil else { throw StockError.invalid }
            self.due = day
        }
        let who = assignee.trimmingCharacters(in: .whitespacesAndNewlines)
        self.assignee = who.isEmpty ? nil : who
    }

    var payload: [String: String?] {
        ["title": title, "note": note, "due": due, "assignee": assignee]
    }
}

struct CalendarEvent: Decodable, Identifiable, Equatable {
    let id: Int64
    let title: String
    let day: String
    let time: String?
    let kind: String
    let note: String?
    let author: String?
    let done: Bool?

    private enum CodingKeys: String, CodingKey { case id, title, day, time, kind, note, author, done }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? values.decode(Int64.self, forKey: .id) { id = number }
        else if let text = try? values.decode(String.self, forKey: .id), let number = Int64(text) { id = number }
        else { throw StockError.invalid }
        title = try values.decode(String.self, forKey: .title)
        day = try values.decode(String.self, forKey: .day)
        time = try values.decodeIfPresent(String.self, forKey: .time)
        kind = try values.decodeIfPresent(String.self, forKey: .kind) ?? "event"
        note = try values.decodeIfPresent(String.self, forKey: .note)
        author = try values.decodeIfPresent(String.self, forKey: .author)
        done = try values.decodeIfPresent(Bool.self, forKey: .done)
    }

    var finished: Bool { done == true }

    func canChange(username: String?, role: String?) -> Bool {
        role == "admin" || (username != nil && username == author)
    }

    var kindLabel: String {
        switch kind {
        case "delivery": return "Поставка"
        case "shipment": return "Отгрузка"
        case "production": return "Производство"
        case "reminder": return "Напоминание"
        default: return "Событие"
        }
    }
}

struct EventDraft: Equatable {
    static let kinds = ["event", "delivery", "shipment", "production", "reminder"]
    private static let clockPattern = try! NSRegularExpression(pattern: #"^([01]\d|2[0-3]):[0-5]\d$"#)
    let title: String
    let day: String
    let time: String?
    let kind: String
    let note: String?

    init(title: String, day: String, time: String, kind: String, note: String) throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StockError.invalid }
        let date = day.trimmingCharacters(in: .whitespacesAndNewlines)
        guard date.count == 10, WarehouseDate.formatter("yyyy-MM-dd").date(from: date) != nil else { throw StockError.invalid }
        let clock = time.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clock.isEmpty {
            guard Self.clockPattern.firstMatch(in: clock, range: NSRange(clock.startIndex..., in: clock)) != nil else { throw StockError.invalid }
        }
        guard Self.kinds.contains(kind) else { throw StockError.invalid }
        self.title = name
        self.day = date
        self.time = clock.isEmpty ? nil : clock
        self.kind = kind
        let details = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = details.isEmpty ? nil : details
    }
}

struct PlanItem: Decodable, Equatable, Identifiable {
    let entity: String
    let id: String
    let day: String
    let title: String
    let quantity: Decimal?
    let unit: String?
    let party: String?
    let done: Bool?

    private enum CodingKeys: String, CodingKey { case entity, id, day, title, quantity, unit, party, done }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        entity = try values.decode(String.self, forKey: .entity)
        if let number = try? values.decode(Int64.self, forKey: .id) { id = String(number) }
        else { id = try values.decode(String.self, forKey: .id) }
        day = try values.decode(String.self, forKey: .day)
        title = try values.decode(String.self, forKey: .title)
        quantity = try values.decodeIfPresent(Decimal.self, forKey: .quantity)
        unit = try values.decodeIfPresent(String.self, forKey: .unit)
        party = try values.decodeIfPresent(String.self, forKey: .party)
        done = try values.decodeIfPresent(Bool.self, forKey: .done)
    }

    var planLabel: String {
        switch entity {
        case "purchase": return "Ожидается поступление"
        case "sale": return "Ожидается отгрузка"
        case "production": return "Планируется выпуск"
        default: return "План"
        }
    }

    var kind: String {
        switch entity {
        case "purchase": return "delivery"
        case "sale": return "shipment"
        case "production": return "production"
        default: return "event"
        }
    }

    var note: String {
        [quantity.map { "\($0.display) \(unit ?? "")" }.map { $0.trimmingCharacters(in: .whitespaces) }, party]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct MonthGrid {
    struct Cell: Equatable, Identifiable {
        let day: String
        let number: Int
        let inMonth: Bool
        var id: String { day }
    }

    let year: Int
    let month: Int
    let cells: [Cell]

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tashkent") ?? .gmt
        calendar.firstWeekday = 2
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = 1
        let first = calendar.date(from: parts) ?? Date()
        let weekday = calendar.component(.weekday, from: first)
        let lead = (weekday + 5) % 7
        let start = calendar.date(byAdding: .day, value: -lead, to: first) ?? first
        let formatter = WarehouseDate.formatter("yyyy-MM-dd")
        cells = (0..<42).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            return Cell(day: formatter.string(from: date),
                        number: calendar.component(.day, from: date),
                        inMonth: calendar.component(.month, from: date) == month)
        }
    }

    var from: String { cells.first?.day ?? "" }
    var to: String { cells.last?.day ?? "" }
    var visibleCells: [Cell] {
        let lastWeek = Array(cells.suffix(7))
        if lastWeek.allSatisfy({ !$0.inMonth }) { return Array(cells.dropLast(7)) }
        return cells
    }

    static let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    static let months = ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь",
                         "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"]
}

struct ReportCatalog: Decodable {
    struct Item: Decodable, Identifiable {
        let id: String
        let title: String
        let description: String?
    }
    let reports: [Item]
}

struct ReportTable: Decodable {
    struct Column: Decodable, Identifiable {
        let id: String
        let label: String
        let type: String?
    }
    struct Group: Decodable {
        let label: String?
        let count: Int?
        let rows: [[String: ReportValue]]
        let subtotal: Decimal?

        private enum CodingKeys: String, CodingKey { case label, count, rows, subtotal }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            label = try values.decodeIfPresent(String.self, forKey: .label)
            count = try values.decodeIfPresent(Int.self, forKey: .count)
            rows = (try? values.decode([[String: ReportValue]].self, forKey: .rows)) ?? []
            subtotal = Flex.decimalIfPresent(values, .subtotal)
        }
    }
    let title: String?
    let count: Int?
    let currency: String?
    let columns: [Column]
    let groups: [Group]
    let subtotal: Decimal?

    private enum CodingKeys: String, CodingKey { case title, count, currency, columns, groups, subtotal }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        count = try values.decodeIfPresent(Int.self, forKey: .count)
        currency = try values.decodeIfPresent(String.self, forKey: .currency)
        columns = (try? values.decode([Column].self, forKey: .columns)) ?? []
        groups = (try? values.decode([Group].self, forKey: .groups)) ?? []
        subtotal = Flex.decimalIfPresent(values, .subtotal)
    }
}

enum TeamAPI {
    static let tasks = "team/tasks"
    static let calendar = "team/calendar"
    static let plans = "team/plans"
    static let chat = "team/chat"
    static let chatPeople = "team/chat/people"
    static let chatRead = "team/chat/read"

    static func chatQuery(peer: String?, after: Int64?) -> String {
        var parts: [String] = []
        if let peer, !peer.isEmpty {
            parts.append("with=\(peer.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? peer)")
        }
        if let after, after > 0 { parts.append("after=\(after)") }
        return parts.isEmpty ? chat : chat + "?" + parts.joined(separator: "&")
    }

    static func task(_ id: Int64) -> String { "\(tasks)/\(id)" }
    static func event(_ id: Int64) -> String { "\(calendar)/\(id)" }
    static func message(_ id: Int64) -> String { "\(chat)/\(id)" }
}

enum ReportValue: Decodable, Equatable {
    case text(String)
    case number(Decimal)
    case empty
    fileprivate static let decimalPattern = try! NSRegularExpression(pattern: #"^-?[0-9]+(\.[0-9]+)?$"#)

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        if field.decodeNil() { self = .empty; return }
        if let value = try? field.decode(Decimal.self) { self = .number(value); return }
        if let value = try? field.decode(Double.self) { self = .number(Decimal(value)); return }
        if let value = try? field.decode(Int64.self) { self = .number(Decimal(value)); return }
        if let value = try? field.decode(Bool.self) { self = .text(value ? "да" : "нет"); return }
        if let text = try? field.decode(String.self) {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            if let number = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
               Self.decimalPattern.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)) != nil {
                self = .number(number)
            } else {
                self = .text(text)
            }
            return
        }
        self = .text("—")
    }

    var display: String {
        display(columnType: nil, currency: nil)
    }

    func display(columnType: String?, currency: String?) -> String {
        switch self {
        case .text(let value): return value
        case .number(let value):
            if columnType == "money" { return value.money(currency ?? "") }
            if columnType == "percent" { return value.percentDisplay }
            return value.display
        case .empty: return "—"
        }
    }
}

struct RecipeDraft: Equatable {
    let name: String
    let outputUnit: String
    let outputQuantity: Decimal
    let ingredients: [Recipe.Part]

    init(name: String, outputUnit: String, outputQuantity: String, ingredients: [(String, String, String)]) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = outputUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !unit.isEmpty, let amount = Decimal.input(outputQuantity), amount > 0 else { throw StockError.invalid }
        let parts = try ingredients.map { material, quantity, partUnit -> Recipe.Part in
            let item = material.trimmingCharacters(in: .whitespacesAndNewlines)
            let measure = partUnit.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !item.isEmpty, !measure.isEmpty, let count = Decimal.input(quantity), count > 0 else { throw StockError.invalid }
            return Recipe.Part(material: item, quantity: count, unit: measure)
        }
        guard !parts.isEmpty else { throw StockError.invalid }
        self.name = title
        self.outputUnit = unit
        self.outputQuantity = amount
        self.ingredients = parts
    }
}

struct PartnerDraft: Equatable {
    let name: String
    let kind: String
    let city: String?
    let address: String?
    let phones: [String]?

    init(name: String, kind: String, city: String, address: String, phone: String) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, ["buyer", "supplier", "both"].contains(kind) else { throw StockError.invalid }
        self.name = title
        self.kind = kind
        let town = city.trimmingCharacters(in: .whitespacesAndNewlines)
        self.city = town.isEmpty ? nil : town
        let place = address.trimmingCharacters(in: .whitespacesAndNewlines)
        self.address = place.isEmpty ? nil : place
        let number = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        self.phones = number.isEmpty ? nil : [number]
    }
}

struct SettingsDraft: Equatable {
    let companyName: String
    let currency: String
    let lowStockThreshold: Decimal

    init(companyName: String, currency: String, threshold: String) throws {
        let name = companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let money = currency.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 120, !money.isEmpty, money.count <= 4,
              let value = Decimal.input(threshold), value >= 0 else { throw StockError.invalid }
        self.companyName = name
        self.currency = money
        self.lowStockThreshold = value
    }
}

extension Recipe {
    var recipeKey: String { serverId ?? name }
}

extension TeamMessage {
    var displayName: String { author_name ?? author ?? "Сотрудник" }
    func mine(username: String?, name: String? = nil) -> Bool {
        if author_name == "Вы" || author == "Вы" { return true }
        if let username, !username.isEmpty, author == username || author_name == username { return true }
        if let name, !name.isEmpty, author == name || author_name == name { return true }
        return false
    }
    func canDelete(username: String?, role: String?, peer: String?) -> Bool {
        mine(username: username) || (peer == nil && role == "admin")
    }
}
