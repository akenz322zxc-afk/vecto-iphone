#!/bin/bash
# Render only compiled-in fixtures in a temporary simulator project. Never sign in.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
mkdir -p "$work/app" "$work/build"
out="$PWD/Previews"
mkdir -p "$out"
cp -R VECTO VECTO.xcodeproj "$work/app/"
cd "$work/app"
phone=$(xcrun simctl list devices available -j | python3 -c '
import sys,json
phones = [d for key,ds in json.load(sys.stdin)["devices"].items() if ".iOS-" in key for d in ds if d["name"].startswith("iPhone")]
prefer = ["iPhone 16 Pro Max","iPhone 16 Pro","iPhone 17 Pro Max","iPhone 16"]
d = min(phones,key=lambda v:prefer.index(v["name"]) if v["name"] in prefer else 100)
print(d["name"],file=sys.stderr)
print(d["udid"])')
xcrun simctl boot "$phone"
trap 'xcrun simctl shutdown "$phone" || true' EXIT
python3 - <<'PY'
from pathlib import Path
p=Path("VECTO/VectoApp.swift")
s=p.read_text().replace("if let data = store.data {","if let data = Optional(Workspace.Snapshot.sample) {")
s=s.replace("@State private var selected = SectionTab.overview", '@State private var selected = SectionTab(rawValue: ProcessInfo.processInfo.arguments.last ?? "") ?? .overview')
p.write_text(s)
PY
cat >> VECTO/Workspace.swift <<'SWIFT'

extension Workspace.Snapshot {
    static let sample: Workspace.Snapshot = {
        let stock = ["Мука", "Сахар", "Корица молотая", "Масло сливочное", "Соль", "Дрожжи"].enumerated().map { i, name in
            Material(itemId: nil, name: name, unit: "кг", quantity: [431.33,236.64,0,37.985,16,6.58][i], price: 6800)
        }
        let purchases = (0..<4).map { i in
            Purchase(id: Int64(i + 1), received: i == 2, receivedDate: i == 2 ? "2026-12-18T10:30:00Z" : nil, materialName: stock[i].name, quantity: 240, unit: "кг", date: "2026-12-17", price: 6800, counterpartyId: nil)
        }
        let jobs = try! JSONDecoder().decode([Production].self, from: Data("""
        [{"id":1,"name":"Печенье овсяное","quantity":300,"planQuantity":700,"unit":"кг","date":"2026-12-13","status":"pending","ingredients":[{"material":"Мука","quantity":180}]},
        {"id":2,"name":"Крем сливочный с ванилью","quantity":24.15,"unit":"кг","date":"2026-12-14","status":"pending","ingredients":[{"material":"Сахар","quantity":8}]},
        {"id":3,"name":"Хлеб белый","quantity":120,"unit":"шт","date":"2026-12-11","status":"completed","ingredients":[]}]
        """.utf8))
        return Workspace.Snapshot(access: Access(sections: ["materials","products","production","purchases"], hiddenSections:nil), stock:stock, purchases:purchases, production:jobs, products:[Material(itemId:nil,name:"Хлеб белый",unit:"шт",quantity:120,price:6000)],partners:[],settings:SettingsSummary(companyName:"Кондитерская «Ширин»",currency:"UZS",lowStockThreshold:10))
    }()
}
SWIFT
xcodebuild -quiet -project VECTO.xcodeproj -scheme VECTO -configuration Debug -destination "platform=iOS Simulator,id=$phone" -derivedDataPath "$work/build" CODE_SIGNING_ALLOWED=NO build
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$work/build/Build/Products/Debug-iphonesimulator/VECTO.app"
for mode in dark light; do
    xcrun simctl ui "$phone" appearance "$mode"
    for screen in Обзор Склад Закупки Производство Продукция; do
        xcrun simctl launch --terminate-running-process "$phone" uz.vectoapp.warehouse "$screen"
        sleep 3
        xcrun simctl io "$phone" screenshot "$out/$mode-$screen.png"
    done
done
