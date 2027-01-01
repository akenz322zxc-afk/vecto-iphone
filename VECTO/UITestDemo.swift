import Foundation
import SwiftUI

enum UITestLaunch {
    static var enabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestDemo")
            || ProcessInfo.processInfo.arguments.contains("-uiTestSparse")
    }

    static var sparse: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestSparse")
    }

    static var preview: Bool {
        ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("preview-") })
    }

    static var previewScreen: String {
        ProcessInfo.processInfo.arguments.last ?? ""
    }

    static var previewTab: SectionTab {
        let mapped = [
            "Правка": "Склад",
            "Карточка": "Склад",
            "Приёмка": "Закупки",
            "Выпуск": "Производство",
            "Частично": "Производство",
            "Аналитика": "Обзор",
            "Компактный": "Обзор"
        ][previewScreen] ?? previewScreen
        return SectionTab(rawValue: mapped) ?? .overview
    }
}

extension Workspace.Snapshot {
    static var uiTestDemo: Workspace.Snapshot {
        let materialNames = [
            "Мука пшеничная", "Сахар", "Соль", "Дрожжи", "Масло сливочное", "Молоко",
            "Яйцо", "Какао", "Ванилин", "Корица", "Разрыхлитель", "Крахмал",
            "Сливки", "Сметана", "Творог", "Сыр", "Мёд", "Изюм",
            "Курага", "Орех грецкий", "Миндаль", "Фундук", "Кунжут", "Мак",
            "Шоколад тёмный", "Шоколад молочный", "Какао-масло", "Патока", "Глюкоза", "Инвертный сироп",
            "Желатин", "Агар", "Пектин", "Лимонная кислота", "Сода", "Уксус",
            "Масло растительное", "Маргарин", "Спред", "Сгущёнка", "Сухое молоко", "Сыворотка",
            "Мука ржаная", "Мука кукурузная", "Овсяные хлопья", "Рис", "Манка", "Пшено",
            "Яблоко", "Груша", "Вишня", "Клубника", "Малина", "Черника",
            "Лимон", "Апельсин", "Банан", "Киви", "Ананас", "Персик",
            "Кофе", "Чай", "Кардамон", "Имбирь", "Мускат", "Гвоздика",
            "Перец", "Паприка", "Чеснок", "Лук", "Укроп", "Петрушка",
            "Вода питьевая", "Лёд", "Сироп клубничный", "Сироп карамельный", "Повидло", "Джем",
            "Крем заварной", "Начинка маковая", "Глазурь"
        ]
        precondition(materialNames.count == 81)

        let stock: [Material] = materialNames.enumerated().map { index, name in
            let quantity: Decimal
            switch index % 7 {
            case 0: quantity = 0
            case 1: quantity = Decimal(string: "3.25") ?? 3
            case 2: quantity = Decimal(string: "112.50") ?? 112
            default: quantity = Decimal(40 + index)
            }
            return Material(
                itemId: "m\(index + 1)",
                name: name,
                unit: index % 5 == 0 ? "шт" : "кг",
                quantity: quantity,
                price: Decimal(1200 + index * 35),
                basePrice: Decimal(1100 + index * 30),
                revision: "demo-\(index + 1)"
            )
        }

        let products: [Material] = (0..<18).map { index in
            Material(
                itemId: "p\(index + 1)",
                name: ["Хлеб белый", "Батон", "Булочка", "Печенье", "Кекс", "Пирог",
                       "Круассан", "Пончик", "Ватрушка", "Сочень", "Пряник", "Вафля",
                       "Рулет", "Эклер", "Медовик", "Наполеон", "Чизкейк", "Тирамису"][index],
                unit: "шт",
                quantity: Decimal(20 + index * 3),
                price: Decimal(2500 + index * 400),
                revision: "prod-\(index + 1)"
            )
        }

        let partners: [Partner] = (0..<16).map { index in
            Partner(
                id: Int64(index + 1),
                name: ["Нурли Савдо", "Ориент Фуд", "Барака", "Ширин", "Зарафшан", "Навруз",
                       "Ипак Йули", "Самарканд Нон", "Бухоро", "Фергана", "Андижан", "Наманган",
                       "Хорезм", "Карши", "Термез", "Нукус"][index],
                kind: index.isMultiple(of: 2) ? "supplier" : "customer",
                phone: "+99890\(1000000 + index)",
                balance: Decimal(index * 15000)
            )
        }

        let purchases: [Purchase] = (0..<285).map { index in
            let material = stock[index % stock.count]
            let day = 1 + (index % 27)
            let month = 10 + (index % 3)
            return Purchase(
                id: Int64(index + 1),
                received: index % 4 != 0,
                receivedDate: index % 4 != 0 ? String(format: "2026-%02d-%02dT10:30:00Z", month, day) : nil,
                materialName: material.name,
                quantity: Decimal(10 + (index % 40)),
                unit: material.unit,
                date: String(format: "2026-%02d-%02d", month, day),
                price: material.price,
                counterpartyId: nil
            )
        }

        let productionJSON: String = {
            let rows = (0..<36).map { index -> String in
                let product = products[index % products.count]
                let status = index % 3 == 0 ? "pending" : "completed"
                let day = 1 + (index % 27)
                return """
                {"id":\(index + 1),"name":"\(product.name)","quantity":\(20 + index),"planQuantity":\(40 + index),"unit":"шт","date":"2026-12-\(String(format: "%02d", day))","status":"\(status)","ingredients":[{"material":"\(stock[index % stock.count].name)","quantity":\(8 + index % 12)}]}
                """
            }
            return "[\(rows.joined(separator: ","))]"
        }()
        let production = (try? JSONDecoder().decode([Production].self, from: Data(productionJSON.utf8))) ?? []

        let recipes: [Recipe] = products.map { product in
            Recipe(
                name: product.name,
                outputUnit: "шт",
                outputQuantity: 10,
                ingredients: [
                    .init(material: stock[0].name, quantity: 400, unit: "г"),
                    .init(material: stock[1].name, quantity: 80, unit: "г"),
                    .init(material: stock[3].name, quantity: 12, unit: "г")
                ],
                serverId: product.itemId,
                price: product.price
            )
        }

        let sales: [Sale] = (0..<48).map { index in
            let product = products[index % products.count]
            let day = 1 + (index % 27)
            return Sale(
                id: Int64(index + 1),
                productName: product.name,
                unit: product.unit,
                price: product.price,
                quantity: Decimal(2 + index % 9),
                counterpartyId: nil,
                date: String(format: "2026-12-%02d", day),
                shipped: index % 3 != 0,
                shippedDate: index % 3 != 0 ? String(format: "2026-12-%02dT16:00:00Z", day) : nil
            )
        }

        return Workspace.Snapshot(
            access: Access(
                role: "admin",
                sections: ["reports", "materials", "products", "production", "purchases", "sales", "counterparties", "recipes"],
                hiddenSections: nil
            ),
            stock: stock,
            purchases: purchases,
            production: production,
            products: products,
            partners: partners,
            settings: SettingsSummary(companyName: "Кондитерская «Ширин»", currency: "USD", lowStockThreshold: 10),
            recipes: recipes,
            sales: sales
        )
    }

    /// Mimics a live server payload with missing optionals, empty lists, and duplicate names.
    static var uiTestSparse: Workspace.Snapshot {
        let stock = [
            Material(itemId: nil, name: "Мука", unit: "кг", quantity: 0, price: nil),
            Material(itemId: nil, name: "Мука", unit: "кг", quantity: 3.25, price: 1200),
            Material(itemId: "m3", name: "", unit: "шт", quantity: 4, price: nil)
        ].filter { !$0.name.isEmpty }
        let recipes = [
            Recipe(name: "Хлеб", outputUnit: "шт", outputQuantity: 10, ingredients: [
                .init(material: "Мука", quantity: 400, unit: "г")
            ], created: "2026-12-01"),
            Recipe(name: "Хлеб", outputUnit: "шт", outputQuantity: 12, ingredients: [], created: "2026-12-02")
        ]
        let partners = [
            Partner(id: 1, name: "Нурли", kind: nil, phone: nil, balance: nil),
            Partner(id: 2, name: "Нурли", kind: "supplier", phone: nil, balance: nil)
        ]
        return Workspace.Snapshot(
            access: Access(role: nil, sections: ["materials", "products", "production", "purchases", "sales", "counterparties", "recipes", "reports"], hiddenSections: nil),
            stock: stock,
            purchases: [
                Purchase(id: 1, received: false, receivedDate: nil, materialName: "Мука", quantity: 10, unit: nil, date: "", price: nil, counterpartyId: nil)
            ],
            production: [],
            products: nil,
            partners: partners,
            settings: SettingsSummary(companyName: "  ", currency: nil, lowStockThreshold: nil),
            recipes: recipes,
            sales: nil
        )
    }
}
