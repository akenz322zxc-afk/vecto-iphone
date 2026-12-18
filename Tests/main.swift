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
