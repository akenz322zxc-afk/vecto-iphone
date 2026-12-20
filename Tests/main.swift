import Foundation

// These tests only use in-memory fixtures. The warehouse is never contacted.
let decoder = JSONDecoder()
let stock = try decoder.decode([Material].self, from: Data("""
[{"name":"Цитрат","quantity":25,"unit":"кг"}]
""".utf8))
let job = try decoder.decode(Production.self, from: Data("""
{"id":701,"name":"Смесь","quantity":700,"unit":"кг","status":"pending","date":"2026-12-18T07:00:00Z",
"ingredients":[{"material":"Цитрат","quantity":21},{"material":"Цитрат","quantity":14}]}
""".utf8))
let now = WarehouseDate.formatter("yyyy-MM-dd").date(from: "2026-12-18")!
let tomorrow = now.addingTimeInterval(86400)
let release = try ReleasePlan(task: job, amount: 400, day: tomorrow, materials: stock, now: now)
precondition(release.remaining == 300 && release.lines.count == 1)
precondition(release.lines[0].used == 20 && release.lines[0].available == 25)
precondition(release.payload.needs[0].required == 35 && release.payload.day == "2026-12-19")
let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(release.payload)) as! [String: Any]
precondition(payload["expected"] as? Int == 700 && payload["amount"] as? Int == 400)
precondition(job.id == "701")
precondition(Decimal.input("2,125") == Decimal(2125) / 1000)
for invalid in ["-", "-1", "1,2.3", "1e20", "NaN", "2.5abc", ""] {
    precondition(Decimal.input(invalid) == nil)
}
for invalid in [-1, 0, 501, 700, 701] {
    precondition((try? ReleasePlan(task: job, amount: Decimal(invalid), day: tomorrow, materials: stock, now: now)) == nil)
}
precondition((try? ReleasePlan(task: job, amount: 400, day: now, materials: stock, now: tomorrow)) == nil)
precondition((try? ReleasePlan(task: job, amount: 400, day: now, materials: stock + stock, now: now)) == nil)
let role = Access(sections: ["production","materials"], hiddenSections: ["materials"])
precondition(role.allows("production") && !role.allows("materials") && !role.allows("purchases"))
print("VECTO stock and release checks passed")

let inventory = try decoder.decode([Material].self, from: Data("""
[{"name":"А","unit":"кг","quantity":0},{"name":"Б","unit":"шт","quantity":10},{"name":"В","unit":"кг","quantity":9.99}]
""".utf8))
let summary = StockSummary(inventory, minimum: 10)
precondition(summary.total == 3 && summary.empty == 1 && summary.low == 2 && summary.inStock == 2)
precondition(StockSummary(inventory, minimum: nil).low == 1)
precondition(StockSummary([], minimum: 10).total == 0)
precondition(WarehouseDate.eventDay("2026-12-19T20:01:00.000Z") == "2026-12-20")
precondition(WarehouseDate.eventDay("2026-12-20") == "2026-12-20")
let example = #"{"id":91,"counterpartyId":7,"unit":"кг","materialName":"Мука","date":"2026-12-19","received":false,"quantity":2.125,"price":6800}"#
func purchase(_ value: String) throws -> Purchase {
    try decoder.decode(Purchase.self, from: Data(value.utf8))
}
let expectedOrder = try purchase(example)
let receiving = ReceivingPlan(purchase: expectedOrder)
precondition(expectedOrder.canReceive && expectedOrder.total == 14450)
try receiving.check([expectedOrder])
let stringID = try purchase(example.replacingOccurrences(of: ":7,", with: ":\"7\","))
try receiving.check([stringID])
for pair in [("6800","7000"), ("2.125","1"), (":7,",":9,"), ("false","true"), ("Мука","Сахар"), ("кг","шт")] {
    let changed = try purchase(example.replacingOccurrences(of: pair.0, with: pair.1))
    precondition((try? receiving.check([changed])) == nil)
}
precondition((try? receiving.check([])) == nil)
precondition((try? receiving.check([expectedOrder,expectedOrder])) == nil)
let received = try purchase(example.replacingOccurrences(of: "false", with: "true"))
precondition(!received.canReceive && received.eventDate.isEmpty)
print("Stock summary, dates and receiving checks passed")

let flour = Material(itemId: nil, name: "Мука", unit: "кг", quantity: 1, price: 6800)
let buying = try RecordDraft(kind: .purchase, item: flour, recipe: nil, quantity: "2,125", price: "6800", party: 7)
precondition(buying.sameOrder(expectedOrder, now: tomorrow))
precondition(!buying.sameOrder(expectedOrder, now: now))
precondition(!buying.sameOrder(received, now: tomorrow))
let selling = try RecordDraft(kind: .sale, item: flour, recipe: nil, quantity: "1", price: "7200", party: nil)
precondition(selling.payload.productName == "Мука" && selling.payload.materialName == nil)
precondition((try? RecordDraft(kind: .sale, item: flour, recipe: nil, quantity: "0", price: "1", party: nil)) == nil)
let cake = Recipe(name: "Кекс", outputUnit: "шт", outputQuantity: 10, ingredients: [.init(material: "Мука", quantity: 1, unit: "кг")])
let planned = try RecordDraft(kind: .production, item: nil, recipe: cake, quantity: "12", price: "", party: nil, stock: [flour])
precondition(planned.payload.name == cake.name && planned.payload.price == nil && planned.payload.quantity == 12)
print("Draft checks passed")

let grams = Recipe(name: "Кекс", outputUnit: "шт", outputQuantity: 10,
                   ingredients: [.init(material: "Мука", quantity: 1000, unit: "г")])
let scaled = try grams.requirements(for: 12, stock: [flour])
precondition(scaled == planned.payload.ingredients && scaled.first?.quantity == Decimal(12) / 10)
let incompatible = Material(itemId: nil, name: "Мука", unit: "л", quantity: 20, price: nil)
for invalidStock in [[incompatible], [flour, flour], []] {
    precondition((try? grams.requirements(for: 12, stock: invalidStock)) == nil)
}
let encoded = try JSONEncoder().encode(planned.payload)
let encodedTask = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
precondition((encodedTask?["ingredients"] as? [[String: Any]])?.count == 1)
print("Recipe conversion checks passed")
