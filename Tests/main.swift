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
precondition(release.operation == release.operation)
precondition(release.lines[0].used == 20 && release.lines[0].available == 25)
precondition(release.payload.needs[0].required == 35 && release.payload.day == "2026-12-19")
let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(release.payload)) as! [String: Any]
precondition(payload["expected"] as? Int == 700 && payload["amount"] as? Int == 400)
precondition(job.id == "701")
precondition(Decimal.input("2,125") == Decimal(2125) / 1000)
precondition(Decimal.input("2.125") == Decimal(2125) / 1000)
precondition(Decimal.input("12,5") == Decimal(string: "12.5"))
for invalid in ["-", "-1", "1,2.3", "1e20", "NaN", "nan", "2.5abc", "", "inf"] {
    precondition(Decimal.input(invalid) == nil)
}
precondition((Decimal(string: "10.125")! * Decimal(string: "1.5")!).moneyRounded == Decimal(string: "15.19"))
precondition(Decimal(string: "1.2345678")!.weightRounded == Decimal(string: "1.234568"))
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
precondition(expectedOrder.canReceive && expectedOrder.amount == 14450)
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

func sampleSale(shipped: Bool = false, price: Decimal = 7200) -> Sale {
    Sale(id: 1, productName: flour.name, unit: flour.unit, price: price, quantity: 1,
         counterpartyId: nil, date: "2026-12-18", shipped: shipped, shippedDate: nil)
}
let shipment = try ShipmentPlan(sale: sampleSale(), products: [flour])
precondition(shipment.remaining == 0)
try shipment.check([sampleSale()], products: [flour])
for rows in [[sampleSale(shipped: true)], [sampleSale(price: 7000)], [sampleSale(), sampleSale()], []] {
    precondition((try? shipment.check(rows, products: [flour])) == nil)
}
for quantity: Decimal in [0, 0.99, 2] {
    let updated = Material(itemId: nil, name: flour.name, unit: flour.unit, quantity: quantity, price: nil)
    precondition((try? shipment.check([sampleSale()], products: [updated])) == nil)
}
print("Shipment checks passed")

let delivered = try purchase(example.replacingOccurrences(of: "false", with: #"true,"receivedDate":"2026-12-18T19:00:00Z""#))
let dayReport = MovementReport(days: 1, now: tomorrow, purchases: [expectedOrder, received, delivered],
                               sales: [sampleSale()], jobs: [job])
precondition(dayReport.received.count == 1 && dayReport.received.value == 14450 && dayReport.missingDates == 1)
precondition(dayReport.shipped.count == 0 && dayReport.production.isEmpty)
let beforeDelivery = MovementReport(days: 7, now: now, purchases: [delivered], sales: [], jobs: [])
precondition(beforeDelivery.received.count == 0)
print("Reporting checks passed")

let purchaseList = try (0..<101).map { i in
    try RecordDraft(kind: .purchase, item: flour, recipe: nil, quantity: String(i+1), price: "6800", party: 7)
}
precondition((try? DocumentBatch([])) == nil)
precondition((try? DocumentBatch([buying, selling])) == nil)
precondition((try? DocumentBatch([buying, buying])) == nil)
precondition((try? DocumentBatch(purchaseList)) == nil)
let hundred = try DocumentBatch(Array(purchaseList.prefix(100)))
let results = (0..<100).map { i in
    DocumentBatch.Receipt.Row(index: i, ok: i != 42, error: i == 42 ? "Проверьте цену" : nil)
}
let message = try hundred.summary(.init(results: Array(results.reversed())))
precondition(message.contains("99 из 100") && message.contains("№43 Мука") && message.contains("Проверьте цену"))
precondition((try? hundred.summary(.init(results: Array(results.dropLast())))) == nil)
precondition((try? hundred.summary(.init(results: Array(results.dropLast()) + [results[0]]))) == nil)
print("Batch checks passed")

let addition = PurchaseAddition(buying, orders: [expectedOrder], now: tomorrow)!
precondition(addition.after == Decimal(425) / 100)
precondition(PurchaseAddition(buying, orders: [expectedOrder, stringID], now: tomorrow) == nil)
precondition(PurchaseAddition(buying, orders: [received], now: tomorrow) == nil)
let patchData = try JSONEncoder().encode(addition)
let patch = try JSONSerialization.jsonObject(with: patchData) as! [String: Any]
let state = patch["expectedPriceState"] as! [String: Any]
precondition(state.count == 9 && state["total"] is NSNull && state["counterpartyId"] as? Int == 7)
print("Repeat purchase checks passed")

let rye = Material(itemId: "2", name: "Мука ржаная", unit: "г", quantity: 2000, price: 12)
let milk = Material(itemId: "3", name: "Молоко", unit: "л", quantity: 10, price: 8000)
let supplies = [flour, rye, milk]
let alternate = try RecordDraft(kind: .production, item: nil, recipe: cake, quantity: "12", price: "", party: nil,
                                stock: supplies, replacements: [0: rye.name])
precondition(alternate.payload.fixedIngredients == true && planned.payload.fixedIngredients == nil)
precondition(alternate.payload.ingredients?.first?.quantity == 1200 && alternate.stockUnits == ["г"])
precondition(alternate.recipe == cake && cake.alternatives(for: 0, stock: supplies) == [rye.name])
for bad in [[0: milk.name], [0: "Нет"], [1: rye.name]] {
    precondition((try? cake.requirements(for: 12, stock: supplies, replacements: bad)) == nil)
}
let local = try SavedList(records: [alternate], uncertain: true)
let reopened = try decoder.decode(SavedList.self, from: JSONEncoder().encode(local))
precondition(reopened.uncertain && reopened.records.first?.operation == alternate.operation)
precondition(reopened.records.first?.replacements[0] == rye.name)
let rejected = try SavedList(records: hundred.records).remaining(after: .init(results: results))
precondition(rejected?.records.count == 1 && rejected?.records.first?.operation == hundred.records[42].operation)
print("Substitution and draft recovery checks passed")

let biscuit = Material(itemId: "p1", name: "Кекс", unit: "шт", quantity: 10, price: 1200)
let tillLine = TillReceipt.Line(itemId: "p1", quantity: 2, price: 1200)
let till = try TillReceipt(lines: [tillLine], method: "card", stock: [biscuit])
precondition(till.total == 2400 && till.payments.first?.amount == till.total)
precondition((try? TillReceipt(lines: [tillLine, tillLine], method: "cash", stock: [biscuit])) == nil)
precondition((try? TillReceipt(lines: [tillLine], method: "cash", stock: [])) == nil)
precondition((try? TillReceipt(lines: [tillLine], method: "invalid", stock: [biscuit])) == nil)
print("Checkout checks passed")

let split = try TillReceipt(lines: [tillLine], method: "split", stock: [biscuit], discount: 200, cashPart: 500)
precondition(split.total == 2200 && split.payments.map(\.amount) == [500, 1700])
for bad: Decimal in [-1, 0, 2200, 2500] {
    precondition((try? TillReceipt(lines: [tillLine], method: "split", stock: [biscuit], discount: 200, cashPart: bad)) == nil)
}
for bad: Decimal in [-1, 2400, 2500] {
    precondition((try? TillReceipt(lines: [tillLine], method: "cash", stock: [biscuit], discount: bad)) == nil)
}
let savedCheck = TillDraft(shift: "one", lines: [tillLine], method: "split", discount: "200", cashPart: "500", pending: split.opId)
let restoredCheck = try JSONDecoder().decode(TillDraft.self, from: JSONEncoder().encode(savedCheck))
precondition(savedCheck == restoredCheck)

let receiptBody = """
{"id":"\(split.opId.uuidString)","status":"paid","warehouseId":"main","isReturn":false,
 "discount":200,"total":2200,"lines":[{"itemId":"p1","quantity":2,"price":1200}],
 "payments":[{"method":"cash","amount":500},{"method":"card","amount":1700}]}
"""
let proof = try JSONDecoder().decode(TillHistoryEntry.self, from: Data(receiptBody.utf8))
precondition(proof.confirms(savedCheck))
var mismatch = savedCheck
mismatch.pending = UUID()
precondition(!proof.confirms(mismatch))
mismatch = savedCheck
mismatch.cashPart = "499"
precondition(!proof.confirms(mismatch))
for bad in ["paid": "held", "main": "other", "2200": "2300", "false": "true", "p1": "p2"] {
    let other = receiptBody.replacingOccurrences(of: bad.key, with: bad.value)
    let wrong = try JSONDecoder().decode(TillHistoryEntry.self, from: Data(other.utf8))
    precondition(!wrong.confirms(savedCheck))
}

let screenIndex = WarehouseIndex(purchases: [received, expectedOrder], production: [job],
                                 sales: nil, partners: [Partner(id: 7, name: "QA")])
precondition(screenIndex.waiting.count == 1 && screenIndex.pending.count == 1)
precondition(screenIndex.inTransit["7"] == 1 && screenIndex.partnerNames["7"] == "QA")
precondition(screenIndex.byMaterial["Мука"]?.count == 2 && screenIndex.sales == nil)
precondition(screenIndex.purchases.first?.received == false)

let moreCakes = try TillReceipt.adding(biscuit, quantity: 3, to: [tillLine])
precondition(moreCakes.count == 1 && moreCakes[0].quantity == 5)
let exactLimit = try TillReceipt.adding(biscuit, quantity: 5, to: moreCakes)
precondition(exactLimit.first?.quantity == 10)
precondition((try? TillReceipt.adding(biscuit, quantity: 6, to: moreCakes)) == nil)
precondition((try? TillReceipt.adding(biscuit, quantity: 0, to: [])) == nil)
let changedCake = Material(itemId: "p1", name: "Кекс", unit: "шт", quantity: 10, price: 1400)
precondition((try? TillReceipt.adding(changedCake, quantity: 1, to: [tillLine])) == nil)
let anotherCheck = try TillReceipt(lines: moreCakes, method: "cash", stock: [biscuit])
precondition(anotherCheck.total == 6000)

func sampleWorkspace(_ user: String, company: String = "test", generation: String = "g1",
                     session: String = "one", active: Bool = true) throws -> PhoneWorkspace {
    let data = try JSONEncoder().encode(["kind":"user", "subjectId":user, "workspaceId":company, "session":session])
    let text = data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    return PhoneWorkspace(workspaceId: company, generation: generation, capability: text + ".server",
                          ready: active, phase: "ACTIVE")
}
let scope = try sampleWorkspace("u1")
let otherSession = try sampleWorkspace("u1", session: "two")
precondition(scope.draftKey != nil && otherSession.draftKey == scope.draftKey)
let unrelated = [try sampleWorkspace("u2"), try sampleWorkspace("u1", company: "other"), try sampleWorkspace("u1", generation: "g2")]
for other in unrelated {
    precondition(other.draftKey != nil && other.draftKey != scope.draftKey)
}
let inactive = try sampleWorkspace("u1", active: false)
let wrongCompany = PhoneWorkspace(workspaceId: "other", generation: "g1", capability: scope.capability, ready: true, phase: "ACTIVE")
precondition(inactive.draftKey == nil && wrongCompany.draftKey == nil)
print("Cart merge, totals, session recovery and account isolation passed")

let customerFixture = #"{"id":"3059825f-47b3-42fd-ab4b-456312345678","number":"ЗК-0184","invoiceNumber":"СЧ-0184","status":"shipped","date":"2026-12-20","revision":"v3","shippedAt":"2026-12-21T12:01:00Z","partyId":7,"paymentTermDays":30,"paymentDueDate":"2027-01-20","overdue":false,"paid":90000,"due":150000,"total":240000,"lines":[{"itemId":"p1","name":"Хлеб белый","unit":"шт","quantity":40,"price":6000}]}"#
let customerOrder = try JSONDecoder().decode(CustomerOrder.self, from: Data(customerFixture.utf8))
precondition(customerOrder.lines[0].subtotal == customerOrder.total)
precondition(customerOrder.paid + customerOrder.due == customerOrder.total)
precondition(!customerOrder.permits(.ship) && !customerOrder.permits(.invoice) && !customerOrder.permits(.cancel))
precondition(!customerOrder.permits(.pay, amount: 0) && !customerOrder.permits(.pay, amount: 150001))
precondition(customerOrder.permits(.pay, amount: 1) && customerOrder.permits(.pay, amount: 150000))
let noRevision = try JSONDecoder().decode(CustomerOrder.self, from: Data(customerFixture.replacingOccurrences(of: #""revision":"v3","#, with: "").utf8))
precondition(!noRevision.permits(.pay, amount: 10))
for days in ["-1", "366", "3,2", "0", "30", "365", ""] {
    let validTerm = ["", "0", "30", "365"].contains(days)
    let authorized = NewOrder(party: 7, rows: customerOrder.lines, days: days, mayChange: true)
    let standard = NewOrder(party: 7, rows: customerOrder.lines, days: days, mayChange: false)
    precondition((authorized != nil) == validTerm && (standard != nil) == days.isEmpty)
}
let contractOrder = NewOrder(party: 7, rows: customerOrder.lines, days: "", mayChange: false)!
let orderJSON = try JSONEncoder().encode(contractOrder)
let orderBody = try JSONSerialization.jsonObject(with: orderJSON) as! [String: Any]
precondition(orderBody["paymentTermDays"] == nil && orderBody["partyId"] as? Int == 7)
print("Customer orders, terms, payment limits and revision guards passed")

let retryTest = PendingOrder(draft: contractOrder, key: UUID(), created: now)
let retrySaved = try JSONDecoder().decode(PendingOrder.self, from: JSONEncoder().encode(retryTest))
precondition(retrySaved == retryTest && retrySaved.total == 240000)
precondition(retrySaved.mayRetry(at: now.addingTimeInterval(300)))
precondition(!retrySaved.mayRetry(at: now.addingTimeInterval(-5)))
precondition(!retrySaved.mayRetry(at: now.addingTimeInterval(23 * 3600)))
print("Order recovery and safe retry deadline passed")

let beforeAttention = WarehouseAttention(screenIndex, stock: [], minimum: nil)
precondition(beforeAttention.transit == 1 && beforeAttention.production == 1 && beforeAttention.total == 2)
let clearedIndex = WarehouseIndex(purchases: [received], production: [], sales: [], partners: nil)
precondition(WarehouseAttention(clearedIndex, stock: [], minimum: nil).total == 0)
let belowLimit = Material(itemId: "low", name: "Мука", unit: "кг", quantity: 3, price: 5000)
precondition(WarehouseAttention(clearedIndex, stock: [belowLimit], minimum: 4).shortages == 1)
precondition(WarehouseAttention(clearedIndex, stock: [belowLimit], minimum: 3).shortages == 0)
print("Notification counts follow actual open operations")

let inventoryRow = Material(itemId: nil, name: "Мука", unit: "кг", quantity: 25, price: 4800, basePrice: 4672.5, revision: "rev-1")
let corrected = StockCorrection(row: inventoryRow, product: false, quantity: "22,875", amount: "5543,25")!
precondition(corrected.change == -2.125 && corrected.basePrice == 5543.25 && corrected.price == nil)
let updatedProduct = StockCorrection(row: inventoryRow, product: true, quantity: "", amount: "5250")!
precondition(updatedProduct.price == 5250 && updatedProduct.change == nil && updatedProduct.basePrice == nil)
precondition(StockCorrection(row: inventoryRow, product: false, quantity: "25", amount: "4672.5") == nil)
precondition(StockCorrection(row: inventoryRow, product: false, quantity: "-1", amount: "") == nil)
precondition(StockCorrection(row: belowLimit, product: false, quantity: "10", amount: "") == nil)
let correctionJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(corrected)) as! [String: Any]
precondition(correctionJSON["price"] == nil && correctionJSON["expectedRevision"] as? String == "rev-1")
var quickEdit = StockEditDraft(original: inventoryRow, product: false)
precondition(quickEdit.oldPrice == 4672.5 && quickEdit.correction(for: inventoryRow) == nil)
quickEdit.quantity = "0"
let emptyStock = quickEdit.correction(for: inventoryRow)!
precondition(emptyStock.change == -25 && emptyStock.basePrice == nil && emptyStock.price == nil)
quickEdit.quantity = "24,125"
quickEdit.price = "6500"
let twoChanges = quickEdit.correction(for: inventoryRow)!
precondition(twoChanges.change == -0.875 && twoChanges.basePrice == 6500 && twoChanges.price == nil)
var newerRow = inventoryRow
newerRow.revision = "rev-2"
precondition(quickEdit.correction(for: newerRow) == nil)
quickEdit.quantity = "-1"
precondition(quickEdit.correction(for: inventoryRow) == nil)
quickEdit.quantity = ""
precondition(quickEdit.correction(for: inventoryRow)?.change == nil)
precondition(quickEdit.correction(for: inventoryRow)?.basePrice == 6500)
quickEdit.price = "2,1234567"
precondition(quickEdit.correction(for: inventoryRow) == nil)
let productEdit = StockEditDraft(original: inventoryRow, product: true, price: "5100")
precondition(productEdit.oldPrice == 4800 && productEdit.correction(for: inventoryRow)?.price == 5100)
let maskedRow = Material(itemId: nil, name: "Скрыто", unit: "кг", quantity: 12, price: nil, revision: "r")
precondition(StockEditDraft(original: maskedRow, product: false, price: "800").correction(for: maskedRow) == nil)
print("Inline stock correction, product price, revision, negative and no-op guards passed")

let quoteMaterial = Material(itemId: "123", name: "Мука", unit: "кг", quantity: 25, price: 4800, basePrice: 4672.5)
precondition(SupplierQuote.find(item: quoteMaterial, party: 77, prices: ["77": ["Мука": 6950]], purchases: [])?.price == 6950)
precondition(SupplierQuote.find(item: quoteMaterial, party: 77, prices: ["77": ["Мука": 0]], purchases: [])?.price == 0)
precondition(SupplierQuote.find(item: quoteMaterial, party: 78, prices: ["77": ["Мука": 6950]], purchases: [])?.price == 4672.5)
precondition(Decimal.unitPrice(quantity: "240", amount: "1632000", totalMode: true) == 6800)
precondition(Decimal.unitPrice(quantity: "0", amount: "100", totalMode: true) == nil)
precondition(Decimal.unitPrice(quantity: "3", amount: "100", totalMode: true) == Decimal(string: "33.333333"))
let lotJSON = #"{"items":[{"name":"Мука","quantity":25,"value":140000,"avgPrice":5600,"lots":[{"partyId":77,"quantity":10,"price":5000},{"partyId":"78","quantity":15,"price":6000}]}]}"#
let valuation = try JSONDecoder().decode(StockLots.self, from: Data(lotJSON.utf8)).items[0]
precondition(valuation.selection(nil).average == 5600)
precondition(valuation.selection(77).quantity == 10 && valuation.selection(77).value == 50000)
precondition(valuation.selection(78).average == 6000)
print("Supplier quotes, total input and per-supplier inventory value passed")

let actualStock = [Material(itemId: "123", name: "Мука", unit: "кг", quantity: 25, price: 5600, basePrice: 4672.5)]
let valuationTotals = try JSONDecoder().decode(StockLots.self, from: Data(lotJSON.utf8))
precondition(InventoryValuation(stock: actualStock, lots: valuationTotals, supplier: nil).total == 140000)
precondition(InventoryValuation(stock: actualStock, lots: valuationTotals, supplier: 77).total == 50000)
precondition(InventoryValuation(stock: actualStock, lots: valuationTotals, supplier: 78).total == 90000)
precondition(InventoryValuation(stock: actualStock, lots: nil, supplier: nil).total == 140000)
precondition(InventoryValuation(stock: actualStock, lots: nil, supplier: 77).total == nil)
let invisible = [Material(itemId: "x", name: "Скрыто", unit: "кг", quantity: 25, price: nil)]
precondition(InventoryValuation(stock: invisible, lots: nil, supplier: nil).total == nil)
print("Overview average lot valuation and supplier filters passed")

var firstLine = PurchaseLine(item: inventoryRow, quantity: "2,5")
firstLine.changeSupplier(to: SupplierQuote(price: 4000, source: "A"))
precondition(firstLine.total == 10000)
firstLine.changeSupplier(to: SupplierQuote(price: 6000, source: "B"))
precondition(firstLine.total == 15000)
firstLine.amount = "6400"
firstLine.changeSupplier(to: SupplierQuote(price: 6700, source: "C"))
precondition(firstLine.total == 16000)
firstLine.switchMode(true)
precondition(firstLine.amount == "16000" && firstLine.unitPrice == 6400)
firstLine.switchMode(false)
precondition(firstLine.amount == "6400")
let sugarRow = Material(itemId: "sugar", name: "Сахар", unit: "кг", quantity: 10, price: 8)
var secondLine = PurchaseLine(item: sugarRow, quantity: "3", amount: "100", totalMode: true)
let group = try DocumentBatch([firstLine.record(party: 77), secondLine.record(party: 77)])
precondition(group.records.map { $0.payload.materialName } == ["Мука", "Сахар"])
precondition(group.records.allSatisfy { $0.kind == .purchase && $0.payload.counterpartyId == 77 })
precondition(group.records[1].payload.price == Decimal(string: "33.333333"))
precondition(secondLine.total == 100)
secondLine.quantity = "0"
precondition(secondLine.total == nil && (try? secondLine.record(party: 77)) == nil)
secondLine.quantity = "4"
secondLine.amount = ""
precondition(secondLine.total == nil && (try? secondLine.record(party: nil)) == nil)
print("Bulk purchase, supplier prices, manual override, totals and invalid rows passed")

precondition(RussianPlural.form(1, "задача", "задачи", "задач") == "1 задача")
precondition(RussianPlural.form(3, "задача", "задачи", "задач") == "3 задачи")
precondition(RussianPlural.form(5, "задача", "задачи", "задач") == "5 задач")
precondition(RussianPlural.form(21, "задача", "задачи", "задач") == "21 задача")
for (count, word) in [(1, "позиция"), (2, "позиции"), (5, "позиций"), (11, "позиций"), (21, "позиция"), (22, "позиции"), (25, "позиций")] {
    precondition(RussianPlural.plural(count, "позиция", "позиции", "позиций") == "\(count) \(word)")
}
precondition(RussianPlural.form(1, "заказ", "заказа", "заказов") == "1 заказ")
precondition(RussianPlural.form(2, "день", "дня", "дней") == "2 дня")
precondition(RussianPlural.form(11, "день", "дня", "дней") == "11 дней")
let openTask = try decoder.decode(TeamTask.self, from: Data(#"{"id":11,"title":"Сверить муку","note":"Склад","due":"2026-12-20","assignee":"Анна","author":"admin","status":"open"}"#.utf8))
precondition(openTask.open && openTask.overdue(on: "2026-12-25") && openTask.canChange(username: "admin", role: "storekeeper"))
precondition(!openTask.canChange(username: "other", role: "manager"))
precondition(openTask.canChange(username: "Анна", role: "storekeeper"))
precondition(openTask.canChange(username: "other", role: "admin"))
let doneTask = try decoder.decode(TeamTask.self, from: Data(#"{"id":"12","title":"Готово","status":"done"}"#.utf8))
precondition(doneTask.done && !doneTask.overdue(on: "2026-12-25"))
let taskDraft = try TaskDraft(title: "  Принять сахар  ", note: "  ", due: "2026-12-26", assignee: " Кладовщик ")
precondition(taskDraft.title == "Принять сахар" && taskDraft.note == nil && taskDraft.assignee == "Кладовщик")
precondition((try? TaskDraft(title: " ", note: "", due: "", assignee: "")) == nil)
precondition((try? TaskDraft(title: "Дело", note: "", due: "26.12.2026", assignee: "")) == nil)
print("Team tasks, overdue dates and Russian plurals passed")

let event = try decoder.decode(CalendarEvent.self, from: Data(#"{"id":4,"title":"Поставка муки","day":"2026-12-25","time":"09:30","kind":"delivery","note":"Нурли","author":"admin"}"#.utf8))
precondition(event.kindLabel == "Поставка" && event.canChange(username: "admin", role: "manager"))
let eventDraft = try EventDraft(title: "Напоминание", day: "2026-12-25", time: "09:30", kind: "reminder", note: "")
precondition(eventDraft.time == "09:30" && eventDraft.note == nil)
precondition((try? EventDraft(title: "", day: "2026-12-25", time: "", kind: "event", note: "")) == nil)
precondition((try? EventDraft(title: "Событие", day: "2026-12-25", time: "9:30", kind: "event", note: "")) == nil)
precondition((try? EventDraft(title: "Событие", day: "2026-12-25", time: "", kind: "party", note: "")) == nil)
let plan = try decoder.decode(PlanItem.self, from: Data(#"{"entity":"purchase","id":9,"day":"2026-12-26","title":"Мука","quantity":240,"unit":"кг","party":"Нурли Савдо","done":false}"#.utf8))
precondition(plan.planLabel == "Ожидается поступление" && plan.kind == "delivery" && plan.note.contains("240"))
let december = MonthGrid(year: 2026, month: 12)
precondition(december.cells.count == 42 && december.cells.contains { $0.day == "2026-12-01" && $0.inMonth })
precondition(december.from <= "2026-12-01" && december.to >= "2026-12-31")
precondition(MonthGrid.weekdays.first == "Пн" && MonthGrid.months[11] == "Декабрь")
print("Calendar events, plan labels and 42-day month grid passed")

let chat = try decoder.decode(TeamMessage.self, from: Data(#"{"id":"18","author":"anna","author_name":"Анна","body":"Поставка принята","created":"2026-12-18T10:30:00Z"}"#.utf8))
precondition(chat.id == 18 && chat.displayName == "Анна" && chat.mine(username: "anna"))
let outgoing = TeamMessage(id: 19, author_name: "Вы", body: "Принято", created: "2026-12-18T10:31:00Z")
precondition(outgoing.mine(username: nil) && outgoing.mine(username: "other", name: "Кладовщик"))
precondition(chat.canDelete(username: "anna", role: "storekeeper", peer: nil))
precondition(!chat.canDelete(username: "petr", role: "manager", peer: nil))
precondition(chat.canDelete(username: "petr", role: "admin", peer: nil))
precondition(!chat.canDelete(username: "petr", role: "admin", peer: "anna"))
let recipeJSON = #"{"id":77,"name":"Хлеб белый","outputUnit":"шт","outputQuantity":1,"ingredients":[{"material":"Мука","quantity":400,"unit":"г"}]}"#
let storedRecipe = try decoder.decode(Recipe.self, from: Data(recipeJSON.utf8))
precondition(storedRecipe.serverId == "77" && storedRecipe.id == "recipe:77")
let recipeDraft = try RecipeDraft(name: "Хлеб белый", outputUnit: "шт", outputQuantity: "1", ingredients: [("Мука", "400", "г")])
precondition(recipeDraft.ingredients.count == 1 && recipeDraft.outputQuantity == 1)
precondition((try? RecipeDraft(name: "", outputUnit: "шт", outputQuantity: "1", ingredients: [("Мука", "400", "г")])) == nil)
precondition((try? RecipeDraft(name: "Хлеб", outputUnit: "шт", outputQuantity: "1", ingredients: [])) == nil)
let partnerDraft = try PartnerDraft(name: "Нурли Савдо", kind: "supplier", city: "Ташкент", address: "", phone: "")
precondition(partnerDraft.city == "Ташкент" && partnerDraft.phones == nil)
precondition((try? PartnerDraft(name: "", kind: "both", city: "", address: "", phone: "")) == nil)
let partnerRows = try Partner.decodeList(from: Data(#"""
[{"id":7,"name":"  Нурли  ","kind":"supplier","phone":"+99890","balance":"1200.50"},
 {"id":"8","name":"Покупатель","type":"buyer","phones":["90111"],"debt":300},
 {"id":"partner-x","name":"","kind":"both"},
 {"name":"Без кода"},
 {"id":9}]
"""#.utf8))
precondition(partnerRows.count == 5)
precondition(partnerRows[0].id == 7 && partnerRows[0].name == "Нурли" && partnerRows[0].kindLabel == "Поставщик")
precondition(partnerRows[0].phone == "+99890" && partnerRows[0].balance == Decimal(string: "1200.50"))
precondition(partnerRows[1].id == 8 && partnerRows[1].kindLabel == "Покупатель" && partnerRows[1].phone == "90111")
precondition(partnerRows[2].name == "Контрагент" && partnerRows[2].kindLabel == "Оба")
precondition(partnerRows[3].name == "Без кода")
precondition(partnerRows[4].id == 9 && partnerRows[4].name == "Контрагент")
let wrappedPartners = try Partner.decodeList(from: Data(#"{"counterparties":[{"id":11,"name":"Склад","kind":"both"}]}"#.utf8))
precondition(wrappedPartners.map(\.id) == [11])
let settingsDraft = try SettingsDraft(companyName: "Ширин", currency: "UZS", threshold: "10")
precondition(settingsDraft.lowStockThreshold == 10)
precondition((try? SettingsDraft(companyName: "Ширин", currency: "TOO-LONG", threshold: "10")) == nil)
let catalog = try decoder.decode(ReportCatalog.self, from: Data(#"{"reports":[{"id":"stock","title":"Остатки","description":"Склад"}]}"#.utf8))
precondition(catalog.reports.first?.id == "stock")
let profit = try decoder.decode(ReportTable.self, from: Data(#"{"title":"Прибыль","currency":"UZS","columns":[{"id":"name","label":"Товар"}],"groups":[{"label":"Хлеб","rows":[{"name":"Хлеб белый"}],"subtotal":"1500"}],"subtotal":1500}"#.utf8))
precondition(profit.groups.first?.rows.count == 1 && profit.groups.first?.subtotal == 1500 && profit.subtotal == 1500)
precondition(TeamAPI.tasks == "team/tasks" && TeamAPI.calendar == "team/calendar" && TeamAPI.plans == "team/plans")
precondition(TeamAPI.chat == "team/chat" && TeamAPI.chatPeople == "team/chat/people" && TeamAPI.chatRead == "team/chat/read")
precondition(TeamAPI.chatQuery(peer: "anna", after: 18) == "team/chat?with=anna&after=18")
precondition(TeamAPI.task(11) == "team/tasks/11" && TeamAPI.message(18) == "team/chat/18")
print("Chat identity, recipe catalog, partners, settings and reports passed")

let flexibleStock = try decoder.decode([Material].self, from: Data(#"[{"name":"Мука","unit":"кг","quantity":"12,5","price":"6800","itemId":15}]"#.utf8))
precondition(flexibleStock[0].quantity == Decimal(string: "12.5") && flexibleStock[0].price == 6800 && flexibleStock[0].itemId == "15")
let flexiblePurchase = try decoder.decode(Purchase.self, from: Data(#"{"id":"91","counterpartyId":"7","unit":"кг","materialName":"Мука","date":"2026-12-19","received":"false","quantity":"2,125","price":"6800"}"#.utf8))
precondition(flexiblePurchase.id == 91 && flexiblePurchase.received == false && flexiblePurchase.quantity == Decimal(string: "2.125"))
let flexibleOrder = try decoder.decode(CustomerOrder.self, from: Data(#"{"id":"3059825f-47b3-42fd-ab4b-456312345678","number":184,"status":"shipped","date":"2026-12-20","partyId":"7","paid":"90000","due":"150000","total":"240000","lines":[{"itemId":"p1","name":"Хлеб белый","unit":"шт","quantity":"40","price":"6000"}]}"#.utf8))
precondition(flexibleOrder.partyId == 7 && flexibleOrder.total == 240000 && flexibleOrder.lines[0].quantity == 40)
precondition(Decimal.input("12,5") == Decimal(string: "12.5") && Decimal.input("12.5") == Decimal(string: "12.5"))
let flourStock = Material(itemId: nil, name: "Мука", unit: "кг", quantity: 20, price: 6800, revision: "rev-1")
var weight = QuickWeightDraft(original: flourStock, product: false)
weight.input = "12,5"
precondition(weight.target == Decimal(string: "12.5") && weight.correction(for: flourStock)?.change == Decimal(string: "-7.5"))
weight.mode = .delta
weight.input = "-5"
precondition(weight.target == 15)
weight = weight.applying(10)
precondition(weight.input == "5" && weight.target == 25)
weight.input = "-30"
precondition(weight.target == nil)
let scarce = Material(itemId: nil, name: "Сахар", unit: "кг", quantity: 5, price: 100, revision: "rev-2")
var clamp = QuickWeightDraft(original: scarce, product: false)
clamp.input = scarce.quantity.fieldText
let clamped = clamp.applying(-10)
precondition(clamped.target == 0 && clamped.input == Decimal.zero.fieldText)
let precise = Material(itemId: nil, name: "Мука", unit: "кг", quantity: Decimal(string: "12.125")!, price: 6800, revision: "rev-3")
var preciseDraft = QuickWeightDraft(original: precise, product: true)
preciseDraft.input = "12,125"
let bumped = preciseDraft.applying(1)
precondition(bumped.target == Decimal(string: "13.125"))
let trimmed = preciseDraft.applying(-1)
precondition(trimmed.target == Decimal(string: "11.125"))
let zeroed = preciseDraft.zeroed()
precondition(zeroed.target == 0)
precondition(QuickWeightDraft.quickAdjustments == [-10, -1, 1, 10])
print("Flexible JSON numbers, comma decimals and quick weight draft passed")
precondition(SyncPolicy.sseDebounceMilliseconds == 500)
precondition(SyncPolicy.conflictFallback == "Данные уже изменил другой сотрудник — экран обновлён.")
precondition(StockError.changed.errorDescription == SyncPolicy.conflictFallback)
precondition(StockError.conflict("Ревизия устарела").errorDescription == "Ревизия устарела")
precondition(StockError.changed.isConflict && StockError.conflict("x").isConflict && !StockError.failed.isConflict)
precondition(RegisterDefaults.scope(activeCount: 4) == .open)
precondition(RegisterDefaults.scope(activeCount: 1) == .open)
precondition(RegisterDefaults.scope(activeCount: 0) == .all)
print("Smart default register filter passed")

let groupingNow = WarehouseDate.formatter("yyyy-MM-dd").date(from: "2026-12-27")!
precondition(WarehouseDate.sectionTitle("2026-12-27", now: groupingNow) == "Сегодня")
precondition(WarehouseDate.sectionTitle("2026-12-26", now: groupingNow) == "Вчера")
precondition(WarehouseDate.sectionTitle("2026-12-25", now: groupingNow) == "25 декабря")
precondition(WarehouseDate.sectionTitle("2025-12-25", now: groupingNow) == "25 дек 2025")
precondition(WarehouseDate.sectionTitle("", now: groupingNow) == "Без даты")
precondition(WarehouseDate.groupKey("2026-12-19T20:01:00.000Z") == "2026-12-20")
precondition(WarehouseDate.groupKey("") == "")
let groupedPurchases = WarehouseDate.grouped(
    [("a", "2026-12-18"), ("b", "2026-12-20"), ("c", "2026-12-18"), ("d", "")],
    date: { $0.1 }
)
precondition(groupedPurchases.map(\.key) == ["2026-12-20", "2026-12-18", ""])
precondition(groupedPurchases[1].items.map(\.0) == ["a", "c"])
let expanded = WarehouseDate.defaultExpandedDates(
    keys: ["2026-12-27", "2026-12-20", "2026-12-18", "2026-12-11", ""],
    pending: ["2026-12-18", "2026-12-11"]
)
precondition(expanded == ["2026-12-18", "2026-12-11"])
precondition(WarehouseDate.defaultExpandedDates(keys: ["2026-12-27"], pending: []) == [])
precondition(WarehouseDate.defaultExpandedDates(keys: [""], pending: [""]) == [""])
precondition(WarehouseDate.defaultExpandedDates(keys: [""], pending: []) == [])
print("Date grouping titles, newest-first buckets and status-driven expansion passed")

precondition(FaceIDLockTimeout.thirtySeconds.rawValue == 30)
precondition(FaceIDLockTimeout.oneMinute.rawValue == 60)
precondition(FaceIDLockTimeout.fiveMinutes.rawValue == 300)
precondition(FaceIDLockTimeout.allCases.map(\.rawValue) == [30, 60, 300])
precondition(FaceIDLockTimeout.thirtySeconds.title == "30 сек")
precondition(FaceIDLockTimeout.oneMinute.title == "1 мин")
precondition(FaceIDLockTimeout.fiveMinutes.title == "5 мин")
precondition(FaceIDLockTimeout.thirtySeconds.lockFootnote == "Склад закрывается после 30 секунд в фоне.")
precondition(FaceIDLockTimeout.oneMinute.lockFootnote == "Склад закрывается после 1 минуты в фоне.")
precondition(FaceIDLockTimeout.fiveMinutes.lockFootnote == "Склад закрывается после 5 минут в фоне.")
precondition(FaceIDLockTimeout.resolved(30) == .thirtySeconds && FaceIDLockTimeout.resolved(30).interval == 30)
precondition(FaceIDLockTimeout.resolved(60) == .oneMinute && FaceIDLockTimeout.resolved(60).interval == 60)
precondition(FaceIDLockTimeout.resolved(300) == .fiveMinutes && FaceIDLockTimeout.resolved(300).interval == 300)
precondition(FaceIDLockTimeout.resolved(nil) == .fiveMinutes)
precondition(FaceIDLockTimeout.resolved(0) == .fiveMinutes)
precondition(FaceIDLockTimeout.resolved(45) == .fiveMinutes)
precondition(FaceIDLockTimeout.resolved(-1) == .fiveMinutes)
precondition(FaceIDLockTimeout.fallback == .fiveMinutes)
let timeoutSuite = "vecto.faceid.timeout.tests"
let timeoutDefaults = UserDefaults(suiteName: timeoutSuite)!
timeoutDefaults.removePersistentDomain(forName: timeoutSuite)
precondition(FaceIDLockTimeout.stored(in: timeoutDefaults) == .fiveMinutes)
precondition(FaceIDLockTimeout.seconds(in: timeoutDefaults) == 300)
timeoutDefaults.set(30, forKey: FaceIDLockTimeout.storageKey)
precondition(FaceIDLockTimeout.stored(in: timeoutDefaults) == .thirtySeconds)
precondition(FaceIDLockTimeout.seconds(in: timeoutDefaults) == 30)
timeoutDefaults.set(60, forKey: FaceIDLockTimeout.storageKey)
precondition(FaceIDLockTimeout.stored(in: timeoutDefaults) == .oneMinute)
precondition(FaceIDLockTimeout.seconds(in: timeoutDefaults) == 60)
timeoutDefaults.set(300, forKey: FaceIDLockTimeout.storageKey)
precondition(FaceIDLockTimeout.stored(in: timeoutDefaults) == .fiveMinutes)
precondition(FaceIDLockTimeout.seconds(in: timeoutDefaults) == 300)
timeoutDefaults.set(90, forKey: FaceIDLockTimeout.storageKey)
precondition(FaceIDLockTimeout.stored(in: timeoutDefaults) == .fiveMinutes)
precondition(FaceIDLockTimeout.seconds(in: timeoutDefaults) == 300)
timeoutDefaults.removePersistentDomain(forName: timeoutSuite)
print("Face ID lock timeout options and fallback passed")

let noisyMoney = Decimal(string: "21790.9845")!
precondition(noisyMoney.money("$") == "21 790.98 $")
precondition(!noisyMoney.money("$").contains("9845"))
precondition(noisyMoney.moneyDisplay(currency: "$") == "21 790.98")
precondition(Decimal(string: "21791.00")!.money("$") == "21 791 $")
precondition(Decimal(string: "3.25")!.money("$") == "3.25 $")
precondition(Decimal(string: "112.5")!.money("$") == "112.50 $")
precondition(Decimal(string: "12.5")!.money("$") == "12.50 $")
precondition(Decimal(string: "2.3")!.money("$") == "2.30 $")
precondition(Decimal(string: "5.50")!.money("$") == "5.50 $")
precondition(Decimal(string: "4995.75")!.money("$") == "4 995.75 $")
precondition(Decimal(string: "1688.0")!.money("$") == "1 688 $")
precondition(Decimal(string: "1520")!.money("$") == "1 520 $")
precondition(Decimal(string: "195")!.money("$") == "195 $")
precondition(Decimal(string: "1250000.4")!.money("сум") == "1 250 000 сум")
precondition(Decimal(string: "1250000.4")!.money("UZS") == "1 250 000 UZS")
precondition(Decimal(6800).money("UZS") == "6 800 UZS")
precondition(Decimal(string: "4954038")!.money("UZS") == "4 954 038 UZS")
precondition(Decimal(string: "12.5")!.unitPriceDisplay == "12.50")
precondition(Decimal(string: "12.125")!.unitPriceDisplay == "12.125")
precondition(Decimal(6800).unitPriceAmount("UZS") == "6 800")
precondition(Decimal(string: "6800.00")!.unitPriceAmount("сум") == "6 800")
precondition(Decimal(string: "12.5")!.unitPriceAmount("$") == "12.50")
precondition(Decimal(1100).money("USD") == "1 100 $")
precondition(Decimal(string: "12.5")!.money("USD") == "12.50 $")
precondition(Decimal(string: "13904452.50")!.money("USD") == "13 904 452.50 $")
precondition(Decimal(1100).unitPrice("USD", unit: "кг") == "1 100 $ / кг")
precondition(Decimal(string: "12.5")!.unitPrice("USD", unit: "кг") == "12.50 $ / кг")
precondition(Decimal(string: "1100.00")!.unitPrice("USD", unit: "кг") == "1 100 $ / кг")
precondition(!Decimal(1100).unitPrice("USD", unit: "кг").contains("USD"))
precondition(!Decimal(6800).unitPriceAmount("UZS").contains(","))
precondition(!Decimal(string: "112.5")!.money("$").contains("112.5 "))
precondition(!Decimal(string: "112.5")!.money("$").contains(","))
precondition(!noisyMoney.money("$").contains(","))
precondition(!Decimal(string: "12.5")!.unitPriceDisplay.contains(","))
precondition(Decimal(string: "179.5")!.display == "179.5")
precondition(Decimal(24).display == "24")
precondition(Decimal(string: "0.25")!.display == "0.25")
precondition(Decimal(string: "0.5")!.display == "0.5")
precondition(Decimal(string: "205.3")!.display == "205.3")
precondition(Decimal(string: "191.3")!.display == "191.3")
precondition(Decimal(string: "49.2")!.display == "49.2")
precondition(Decimal(14).display == "14")
precondition(Decimal(string: "35.588")!.display == "35.588")
precondition(Decimal(string: "1234.5")!.display == "1 234.5")
precondition(!Decimal(string: "205.3")!.display.contains(","))
precondition(Decimal(string: "83")!.percentDisplay == "83%")
precondition(Decimal(string: "12.5")!.percentDisplay == "12.5%")
precondition(Decimal(string: "-1660.4")!.percentDisplay == "-1 660.4%")
precondition(!Decimal(string: "12.5")!.percentDisplay.contains(","))
precondition(!Decimal(string: "-1660.4")!.percentDisplay.contains(","))
precondition(Decimal.input("12,5") == Decimal(string: "12.5"))
let shortageRecipe = Recipe(name: "Смесь", outputUnit: "кг", outputQuantity: 10, ingredients: [.init(material: "Мука", quantity: 4, unit: "кг")])
let shortageStock = [Material(itemId: nil, name: "Мука", unit: "кг", quantity: Decimal(string: "1.5")!, price: 10)]
let gaps = shortageRecipe.shortages(for: 10, stock: shortageStock)
precondition(gaps.count == 1 && gaps[0].deficit == Decimal(string: "2.5") && gaps[0].deficit.display == "2.5")
print("Money, quantity, percent formatting and recipe shortages passed")
