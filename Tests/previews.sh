#!/bin/bash
# Render only compiled-in fixtures in a temporary simulator project. Never sign in.
set -euo pipefail
cd "$(dirname "$0")/.."

# macOS runners do not ship GNU timeout; wrap simctl/xcodebuild so a hung tool cannot stall until the job timeout.
with_timeout() {
  python3 -c '
import subprocess, sys
timeout = float(sys.argv[1])
cmd = sys.argv[2:]
try:
    completed = subprocess.run(cmd, timeout=timeout)
except subprocess.TimeoutExpired:
    sys.stderr.write("timed out after %ss: %s\n" % (int(timeout), " ".join(cmd)))
    sys.exit(124)
sys.exit(completed.returncode)
' "$@"
}

work=$(mktemp -d)
mkdir -p "$work/app" "$work/build"
out="$PWD/Previews"
mkdir -p "$out"
cp -R VECTO VECTO.xcodeproj "$work/app/"
cd "$work/app"
# Cold macos-15-intel runners can hang CoreSimulator before any device is selected.
devices_json=""
listed=0
for attempt in 1 2 3; do
  if devices_json=$(with_timeout 90 xcrun simctl list devices available -j); then
    listed=1
    break
  fi
  echo "xcrun simctl list devices available -j failed (attempt ${attempt}/3)" >&2
  if [ "$attempt" -lt 3 ]; then
    killall -9 com.apple.CoreSimulator.CoreSimulatorService 2>/dev/null || true
    sleep 3
  fi
done
if [ "$listed" -ne 1 ]; then
  echo "failed to list available simulator devices after 3 attempts" >&2
  exit 1
fi
phone=$(printf '%s' "$devices_json" | python3 -c '
import sys,json
phones = [d for key,ds in json.load(sys.stdin)["devices"].items() if ".iOS-26-" in key for d in ds if d["name"].startswith("iPhone")]
if not phones:
    raise SystemExit("no available iOS 26 iPhone simulator")
prefer = ["iPhone 16 Pro Max","iPhone 16 Pro","iPhone 17 Pro Max","iPhone 16"]
d = min(phones,key=lambda v:prefer.index(v["name"]) if v["name"] in prefer else 100)
print(d["name"],file=sys.stderr)
print(d["udid"])')
if [ -z "$phone" ]; then
  echo "failed to select an iPhone simulator" >&2
  exit 1
fi
state=$(with_timeout 30 xcrun simctl list devices -j | python3 -c '
import json,sys
udid = sys.argv[1]
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device.get("udid") == udid:
            print(device.get("state",""))
            raise SystemExit
print("")
' "$phone")
if [ "$state" != "Booted" ]; then
  with_timeout 90 xcrun simctl boot "$phone"
fi
trap 'with_timeout 60 xcrun simctl shutdown "$phone" || true' EXIT
python3 - <<'PY'
from pathlib import Path

def patch(path, pairs):
    text = Path(path).read_text()
    for old, new in pairs:
        if old not in text:
            raise SystemExit(f"preview patch missed {path}: {old!r}")
        text = text.replace(old, new)
    Path(path).write_text(text)

notice = Path("VECTO/Notifications.swift")
patch(notice, [
    ("} else if let data = store.data {", "} else if let data = Optional(Workspace.Snapshot.uiTestDemo) {"),
    ("private var overdue: Int?", "private var overdue: Int? = 0"),
    ("else { overdue = nil; return }", "else { return }"),
])

o = Path("VECTO/Orders.swift")
fixture = '{"id":"3059825f-47b3-42fd-ab4b-456312345678","number":"ЗК-0184","invoiceNumber":"СЧ-0184","status":"shipped","date":"2026-12-20","revision":"v3","shippedAt":"2026-12-21T12:01:00Z","partyId":7,"paymentTermDays":30,"paymentDueDate":"2027-01-20","overdue":false,"paid":90000,"due":150000,"total":240000,"lines":[{"itemId":"p1","name":"Хлеб белый","unit":"шт","quantity":40,"price":6000}]}'
patch(o, [
    ("@State private var rows: [CustomerOrder] = []", '@State private var rows = try! JSONDecoder().decode([CustomerOrder].self, from: Data(#"[' + fixture + ']"#.utf8))'),
    ("@State private var selected: String?", '@State private var selected: String? = "3059825f-47b3-42fd-ab4b-456312345678"'),
    ("private var composing = false", 'private var composing = ProcessInfo.processInfo.arguments.last == "Новый-заказ"'),
    ("private var policy: OrderPolicy?", 'private var policy: OrderPolicy? = OrderPolicy(terms: ["7": 30], canSetTerms: true)'),
    ("private var catalog: [Material] = []", "private var catalog: [Material] = Workspace.Snapshot.uiTestDemo.products ?? []"),
    ("private var buyer: Int64?", "private var buyer: Int64? = 7"),
    ("private var lines: [CustomerOrder.Line] = []", 'private var lines: [CustomerOrder.Line] = [.init(itemId: "1", name: "Хлеб белый", unit: "шт", quantity: 40, price: 6000)]'),
])

p = Path("VECTO/VectoApp.swift")
s = p.read_text()

def replace_any(text, candidates, new, label, required=True):
    for old in candidates:
        if old in text:
            return text.replace(old, new)
    if required:
        raise SystemExit(f"preview patch missed VECTO/VectoApp.swift: {label}: {candidates[0]!r}")
    return text

# Native preview launch already installs fixture data. Keep a fallback for older gates.
if "if store.data != nil || UITestLaunch.preview {" not in s:
    s = replace_any(
        s,
        [
            "if store.data != nil {",
            "if let data = store.data {",
        ],
        "if store.data != nil || UITestLaunch.preview {",
        "data gate",
    )
s = replace_any(
    s,
    [
        "@State private var selected = UITestLaunch.preview ? UITestLaunch.previewTab : SectionTab.overview",
        "@State private var selected = SectionTab.overview",
    ],
    "@State private var selected = UITestLaunch.previewTab",
    "selected tab",
    required=False,
)
replacements = [
    ("@State private var creation: NewRecord?", '@State private var creation: NewRecord? = NewRecord(rawValue: ProcessInfo.processInfo.arguments.last ?? "")'),
    ("@State private var actions = false", '@State private var actions = ProcessInfo.processInfo.arguments.last == "Действия"'),
    (".environmentObject(store)", '.environmentObject(store).preferredColorScheme(.light)'),
    ("@State private var job: Production?", '@State private var job: Production? = ["Выпуск","Частично"].contains(ProcessInfo.processInfo.arguments.last ?? "") ? Workspace.Snapshot.uiTestDemo.pending.first : nil'),
    ("@State private var restored = false", "@State private var restored = true"),
    ('private var name = ""', 'private var name = ProcessInfo.processInfo.arguments.last == "Задание" ? "Хлеб белый" : ""'),
    ('@State private var quantity = ""', '@State private var quantity = ProcessInfo.processInfo.arguments.last == "Задание" ? "10" : ""'),
    ('@State private var notices = false', '@State private var notices = ProcessInfo.processInfo.arguments.last == "Уведомления"'),
    ('@State private var profile = false', '@State private var profile = ProcessInfo.processInfo.arguments.last == "Профиль"'),
    ('@AppStorage("vecto.board") private var layout = 0', '@State private var layout = ["Аналитика":1,"Компактный":2][ProcessInfo.processInfo.arguments.last ?? ""] ?? 0'),
    ('@State private var editing: Material?', '@State private var editing: Material? = ProcessInfo.processInfo.arguments.last == "Правка" ? Workspace.Snapshot.uiTestDemo.stock.first : nil'),
    ('@State private var order: Purchase?', '@State private var order: Purchase? = ProcessInfo.processInfo.arguments.last == "Приёмка" ? Workspace.Snapshot.uiTestDemo.waiting.first : nil'),
    ('@State private var entries: [TillHistoryEntry] = []', '@State private var entries: [TillHistoryEntry] = [.init(id: "test", number: "181", date: "2026-12-20T09:00:00Z", warehouseId: "main", isReturn: false, status: "paid", total: 12000, discount: 0, lines: [.init(name: "Хлеб белый", itemId: "1", quantity: 2, price: 6000)], payments: [.init(method: "cash", amount: 12000)])]'),
    ('@State private var loading = true', '@State private var loading = false'),
    ('@State private var menu = false', '@State private var menu = ProcessInfo.processInfo.arguments.last == "Меню"'),
    ("@State private var ready = false", "@State private var ready = true"),
    ("@State private var shift: TillShift?", '@State private var shift: TillShift? = TillShift(id: "demo", report: TillShift.Report(expectedCash: 10000))'),
    ("@State private var stock: [Material] = []", '@State private var stock: [Material] = [Material(itemId: "1", name: "Хлеб белый", unit: "шт", quantity: 12, price: 6000)]'),
    ("@State private var lines: [TillReceipt.Line] = []", '@State private var lines: [TillReceipt.Line] = [.init(itemId: "1", quantity: 2, price: 6000)]'),
    ("@State private var rows: [StaffMember] = []", '@State private var rows: [StaffMember] = [.init(id: 1, username: "Менеджер", role: "manager", disabled: false, deleted: false)]'),
]
for old, new in replacements:
    if old not in s:
        raise SystemExit(f"preview patch missed VECTO/VectoApp.swift: {old!r}")
    s = s.replace(old, new)

old_main = '''                        MainTabs()'''
new_main = '''                    Group {
                        switch ProcessInfo.processInfo.arguments.last {
                        case "Напоминание": NoticeCenter(size: .constant(.large)) { _ in }
                        case "Вход": SignInView()
                        case "Движение": NavigationStack { MovementView(data: store.data ?? Workspace.Snapshot.uiTestDemo) }
                        case "История": NavigationStack { TillHistory(currency: "UZS") }
                        case "Новый-заказ": NavigationStack { CustomerOrders(data: store.data ?? Workspace.Snapshot.uiTestDemo) }
                        case "Заказы": NavigationStack { CustomerOrders(data: store.data ?? Workspace.Snapshot.uiTestDemo) }
                        case "Касса": NavigationStack { TillView(currency: "UZS") }
                        case "Чат": NavigationStack { ChatView() }
                        case "Задачи": NavigationStack { TasksView() }
                        case "Календарь": NavigationStack { CalendarBoard() }
                        case "Отчёты": NavigationStack { ReportsHub(data: store.data ?? Workspace.Snapshot.uiTestDemo) }
                        case "Настройки": NavigationStack { WarehouseSettings(data: store.data ?? Workspace.Snapshot.uiTestDemo) }
                        case "Сотрудники": NavigationStack { StaffView() }
                        default: MainTabs()
                        }
                    }'''
if old_main not in s:
    raise SystemExit("preview patch missed MainTabs call")
s = s.replace(old_main, new_main, 1)

old_inset = "        retainedTabs"
new_inset = '''
        retainedTabs
        .task {
            guard ProcessInfo.processInfo.arguments.last == "Обзор" else { return }
            try? await Task.sleep(for: .seconds(1))
            try! PreviewFrames.checkDraftStorage()
            let probe = PreviewFrames()
            probe.start()
            for tab in [SectionTab.materials, .purchases, .production, .overview] {
                open(tab)
                try? await Task.sleep(for: .milliseconds(420))
            }
            probe.stop()
        }'''
if old_inset not in s:
    raise SystemExit("preview patch missed dock inset")
s = s.replace(old_inset, new_inset, 1)
s += '''
import UIKit
@MainActor private final class PreviewFrames: NSObject {
    static func checkDraftStorage() throws {
        let legacy = UUID().uuidString
        let owner = UUID().uuidString
        let other = UUID().uuidString
        defer { LocalLists.clear(legacy); LocalLists.clear(owner); LocalLists.clear(other) }
        let cart = TillDraft(shift: "test", lines: [.init(itemId: "1", quantity: 2, price: 6000)],
                             method: "cash", discount: "", cashPart: "", pending: UUID())
        try LocalLists.saveTill(cart, owner: legacy)
        try LocalLists.adoptSessionDrafts(legacy, owner: owner)
        let restored = try LocalLists.till(owner)
        let foreign = try LocalLists.till(other)
        let old = try LocalLists.till(legacy)
        precondition(restored == cart && foreign == nil && old == nil)
        let row = try RecordDraft(kind: .purchase, item: Workspace.Snapshot.uiTestDemo.stock[0], recipe: nil,
                                  quantity: "10", price: "6800", party: 7)
        try LocalLists.write(SavedList(records: [row], uncertain: true), kind: .purchase, owner: owner)
        let list = try LocalLists.read(.purchase, owner: owner)
        let otherList = try LocalLists.read(.purchase, owner: other)
        precondition(list?.uncertain == true && list?.records.first?.operation == row.operation && otherList == nil)
        let item = CustomerOrder.Line(itemId: "test", name: "Хлеб", unit: "шт", quantity: 2, price: 1200)
        let order = NewOrder(party: 7, rows: [item], days: "", mayChange: false)!
        let saved = try LocalLists.reserveOrder(order, owner: owner)
        let retry = try LocalLists.reserveOrder(order, owner: owner)
        let unrelated = try LocalLists.pendingOrder(other)
        precondition(retry.key == saved.key && unrelated == nil)
        let changed = NewOrder(party: 8, rows: [item], days: "", mayChange: false)!
        precondition((try? LocalLists.reserveOrder(changed, owner: owner)) == nil)
        try LocalLists.resolveOrder(saved, owner: owner)
        let replacement = try LocalLists.reserveOrder(changed, owner: owner)
        precondition(replacement.key != saved.key)
        LocalLists.clear(owner)
        let erasedOrder = try LocalLists.pendingOrder(owner)
        precondition(erasedOrder == nil)
        let erased = try LocalLists.till(owner)
        precondition(erased == nil)
    }

    private var link: CADisplayLink?
    private var times: [Double] = []
    func start() {
        let driver = CADisplayLink(target: self, selector: #selector(tick))
        driver.add(to: .main, forMode: .common)
        link = driver
    }
    @objc private func tick() { times.append(CACurrentMediaTime()) }
    func stop() {
        link?.invalidate()
        let samples = zip(times, times.dropFirst()).map { pair in Int((pair.1 - pair.0) * 1000) }.sorted()
        guard !samples.isEmpty else { return }
        let result = "frames=\\(samples.count) median_ms=\\(samples[samples.count/2]) p95_ms=\\(samples[samples.count*95/100])"
        let url = URL.documentsDirectory.appendingPathComponent("frames.txt")
        try? result.write(to: url, atomically: true, encoding: .utf8)
    }
}
'''
if "UITestLaunch.preview" not in s and "uiTestDemo" not in s:
    raise SystemExit("preview sample injection failed")
p.write_text(s)

patch("VECTO/PhoneViews.swift", [
    ('private var quantity = ""', 'private var quantity = "420"'),
    ('private var amount = ""', 'private var amount = "6950"'),
    ("@State private var expanded = false", '@State private var expanded = ProcessInfo.processInfo.arguments.last == "Карточка"'),
])
patch("VECTO/Release.swift", [
    ("private var partial = false", 'private var partial = ProcessInfo.processInfo.arguments.last == "Частично"'),
    ('private var quantity = ""', 'private var quantity = "100"'),
])
patch("VECTO/TeamViews.swift", [
    ("@State private var rows: [TeamMessage] = []", '@State private var rows: [TeamMessage] = [.init(id: 1, author_name: "Анна", body: "Поставка принята. Сверьте остатки.", created: "2026-12-18T10:30:00Z", author: "anna"), .init(id: 2, author_name: "Вы", body: "Принял, сверю до обеда.", created: "2026-12-18T10:42:00Z", author: "preview")]'),
    ("@State private var people: [ChatPerson] = []", '@State private var people: [ChatPerson] = [.init(username: "anna", name: "Анна", role: "manager", unread: 0)]'),
    ("@State private var rows: [TeamTask] = []", '''@State private var rows: [TeamTask] = try! JSONDecoder().decode([TeamTask].self, from: Data(#"[{"id":1,"title":"Сверить остаток муки","note":"После приёмки","due":"2026-12-24","assignee":"Анна","author":"admin","status":"open"},{"id":2,"title":"Подготовить выпуск хлеба","due":"2026-12-25","assignee":"Технолог","author":"admin","status":"open"},{"id":3,"title":"Закрыть вчерашнюю смену","due":"2026-12-24","author":"admin","status":"done"}]"#.utf8))'''),
    ("@State private var events: [CalendarEvent] = []", '''@State private var events: [CalendarEvent] = try! JSONDecoder().decode([CalendarEvent].self, from: Data(#"[{"id":4,"title":"Поставка муки","day":"2026-12-25","time":"09:30","kind":"delivery","note":"Нурли Савдо","author":"admin"},{"id":5,"title":"Напоминание кладовщику","day":"2026-12-25","time":"14:00","kind":"reminder","author":"admin"}]"#.utf8))'''),
    ("@State private var plans: [PlanItem] = []", '''@State private var plans: [PlanItem] = try! JSONDecoder().decode([PlanItem].self, from: Data(#"[{"entity":"purchase","id":9,"day":"2026-12-25","title":"Мука","quantity":240,"unit":"кг","party":"Нурли Савдо","done":false},{"entity":"production","id":1,"day":"2026-12-25","title":"Печенье овсяное","quantity":300,"unit":"кг","done":false}]"#.utf8))'''),
    ("@State private var month = Date()", "@State private var month = Date()"),
    ("@State private var selected = WarehouseDate.key(Date())", "@State private var selected = WarehouseDate.key(Date())"),
    ("@State private var loading = true", "@State private var loading = false"),
    ("""    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        loading = true""", """    private func fetch() async {
        guard let api = store.sessionAPI else { loading = false; return }
        loading = true"""),
])
patch("VECTO/CatalogViews.swift", [
    ("@State private var catalog: [ReportCatalog.Item] = []", '@State private var catalog: [ReportCatalog.Item] = [ReportCatalog.Item(id: "stock", title: "Остатки", description: "Склад и стоимость запасов"), ReportCatalog.Item(id: "purchases", title: "Закупки", description: "Принятые поставки за период"), ReportCatalog.Item(id: "sales", title: "Продажи", description: "Отгрузки и выручка")]'),
    ("""    private func loadCatalog() async {
        guard let api = store.sessionAPI else { return }
        loading = true""", """    private func loadCatalog() async {
        guard let api = store.sessionAPI else { loading = false; return }
        loading = true"""),
])

w = Path("VECTO/Workspace.swift")
text = w.read_text()
for old, new in [
    ("private(set) var draftKey: String?", 'private(set) var draftKey: String? = "fixture"'),
    ("var drafts: [SavedList] = []", '''var drafts: [SavedList] = {
    guard ProcessInfo.processInfo.arguments.last == "Действия" else { return [] }
    let flour = Material(itemId: "7", name: "Мука", unit: "кг", quantity: 20, price: 6800)
    let row = try! RecordDraft(kind: .purchase, item: flour, recipe: nil, quantity: "25", price: "6800", party: 7)
    return [try! SavedList(records: [row])]
}()'''),
]:
    if old not in text:
        raise SystemExit(f"preview patch missed VECTO/Workspace.swift: {old!r}")
    text = text.replace(old, new)
w.write_text(text)
PY
cat >> VECTO/Workspace.swift <<'SWIFT'

extension Workspace.Snapshot {
    static var sample: Workspace.Snapshot {
        let quantities: [Decimal] = [431.33,236.64,0,37.985,16,6.58]
        let stock: [Material] = ["Мука", "Сахар", "Корица молотая", "Масло сливочное", "Соль", "Дрожжи"].enumerated().map { i, name in
            Material(itemId: nil, name: name, unit: "кг", quantity: quantities[i], price: 6800, basePrice: 6800, revision: "fixture")
        }
        let purchases: [Purchase] = (0..<4).map { (i: Int) -> Purchase in
            Purchase(id: Int64(i + 1), received: i == 2, receivedDate: i == 2 ? "2026-12-18T10:30:00Z" : nil, materialName: stock[i].name, quantity: 240, unit: "кг", date: "2026-12-17", price: 6800, counterpartyId: nil)
        }
        let jobs = try! JSONDecoder().decode([Production].self, from: Data("""
        [{"id":1,"name":"Печенье овсяное","quantity":300,"planQuantity":700,"unit":"кг","date":"2026-12-13","status":"pending","ingredients":[{"material":"Мука","quantity":180}]},
        {"id":2,"name":"Крем сливочный с ванилью","quantity":24.15,"unit":"кг","date":"2026-12-14","status":"pending","ingredients":[{"material":"Сахар","quantity":8}]},
        {"id":3,"name":"Хлеб белый","quantity":120,"unit":"шт","date":"2026-12-11","status":"completed","ingredients":[]}]
        """.utf8))
        return Workspace.Snapshot(access: Access(role:"admin",sections: ["reports","materials","products","production","purchases","sales","counterparties","recipes"], hiddenSections:nil), stock:stock, purchases:purchases, production:jobs, products:[Material(itemId:nil,name:"Хлеб белый",unit:"шт",quantity:120,price:6000,revision:"fixture")],partners:[Partner(id:7,name:"Нурли Савдо")],settings:SettingsSummary(companyName:"Кондитерская «Ширин»",currency:"UZS",lowStockThreshold:10),recipes:[Recipe(name:"Хлеб белый",outputUnit:"шт",outputQuantity:1,ingredients:[.init(material:"Мука",quantity:400,unit:"г")])],
            sales:[Sale(id:1,productName:"Хлеб белый",unit:"шт",price:6000,quantity:12,counterpartyId:nil,date:"2026-12-18",shipped:false,shippedDate:nil)])
    }
}
SWIFT
# Blank launch frames compress to tiny PNGs; real UI screenshots are larger and have pixel variance.
screenshot_is_blank() {
  python3 - "$1" <<'PY'
import os, struct, sys, zlib

path = sys.argv[1]
try:
    size = os.path.getsize(path)
except OSError:
    raise SystemExit(0)
if size < 90000:
    raise SystemExit(0)

def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c

def decode_png(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    pos = 8
    width = height = bit_depth = color_type = None
    idat = bytearray()
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        tag = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if tag == b"IHDR":
            width, height, bit_depth, color_type, compression, filter_method, interlace = struct.unpack(">IIBBBBB", chunk)
            if compression or filter_method or interlace or bit_depth != 8:
                return None
        elif tag == b"IDAT":
            idat.extend(chunk)
        elif tag == b"IEND":
            break
    if not width or not height or color_type not in (2, 6) or not idat:
        return None
    bpp = 3 if color_type == 2 else 4
    raw = zlib.decompress(bytes(idat))
    stride = width * bpp
    expected = height * (1 + stride)
    if len(raw) < expected:
        return None
    rows = []
    prev = bytearray(stride)
    offset = 0
    for _ in range(height):
        filter_type = raw[offset]
        scan = bytearray(raw[offset + 1:offset + 1 + stride])
        offset += 1 + stride
        if filter_type == 1:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + left) & 255
        elif filter_type == 2:
            for i in range(stride):
                scan[i] = (scan[i] + prev[i]) & 255
        elif filter_type == 3:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + ((left + prev[i]) // 2)) & 255
        elif filter_type == 4:
            for i in range(stride):
                left = scan[i - bpp] if i >= bpp else 0
                up = prev[i]
                up_left = prev[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + paeth(left, up, up_left)) & 255
        elif filter_type != 0:
            return None
        rows.append(scan)
        prev = scan
    return width, height, bpp, rows

def low_variance(path):
    decoded = decode_png(open(path, "rb").read())
    if decoded is None:
        return False
    width, height, bpp, rows = decoded
    step_x = max(1, width // 48)
    step_y = max(1, height // 48)
    samples = []
    for y in range(0, height, step_y):
        row = rows[y]
        for x in range(0, width, step_x):
            i = x * bpp
            samples.append((row[i] + row[i + 1] + row[i + 2]) / 3)
    if len(samples) < 8:
        return False
    mean = sum(samples) / len(samples)
    variance = sum((value - mean) ** 2 for value in samples) / len(samples)
    return variance < 18

try:
    if low_variance(path):
        raise SystemExit(0)
except SystemExit:
    raise
except Exception:
    pass
raise SystemExit(1)
PY
}

capture_screen() {
  local dest="$1"
  local attempt
  sleep 6.5
  with_timeout 30 xcrun simctl io "$phone" screenshot "$dest"
  for attempt in 1 2; do
    if ! screenshot_is_blank "$dest"; then
      return 0
    fi
    echo "blank launch frame at $dest; waiting 4s and recapturing (${attempt}/2)" >&2
    sleep 4
    with_timeout 30 xcrun simctl io "$phone" screenshot "$dest"
  done
}

with_timeout 1200 xcodebuild -quiet -project VECTO.xcodeproj -scheme VECTO -configuration Debug -destination "platform=iOS Simulator,id=$phone" -destination-timeout 180 -derivedDataPath "$work/build" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES build
with_timeout 300 xcrun simctl bootstatus "$phone" -b
with_timeout 120 xcrun simctl install "$phone" "$work/build/Build/Products/Debug-iphonesimulator/VECTO.app"
for mode in light; do
    with_timeout 30 xcrun simctl ui "$phone" appearance "$mode"
    for screen in Обзор Аналитика Компактный Меню Склад Правка Карточка Уведомления Профиль Действия Закупки Производство Продукция Рецепты Продажи Контрагенты Заказы Новый-заказ Касса Закупка Задание Выпуск Частично Продажа Приёмка Чат Задачи Календарь Отчёты Настройки Сотрудники Напоминание Движение История Вход; do
        with_timeout 30 xcrun simctl launch --terminate-running-process "$phone" uz.vectoapp.warehouse "preview-$mode" "$screen"
        if [ "$screen" = Обзор ]; then
            sleep 4
            container=$(with_timeout 30 xcrun simctl get_app_container "$phone" uz.vectoapp.warehouse data)
            frames="$container/Documents/frames.txt"
            waited=0
            while [ "$waited" -lt 10 ]; do
                if test -s "$frames"; then
                    break
                fi
                sleep 1
                waited=$((waited + 1))
            done
            if test -s "$frames"; then
                echo "$mode dock $(cat "$frames")"
            else
                echo "$mode dock frames.txt unavailable after 10s; continuing screenshot capture" >&2
            fi
        fi
        case "$screen" in
            Аналитика|Задание|Меню|Карточка|Приёмка|Выпуск|Частично) sleep 4 ;;
        esac
        capture_screen "$out/$mode-$screen.png"
        test -s "$out/$mode-$screen.png"
    done
done

