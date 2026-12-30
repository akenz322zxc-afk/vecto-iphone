import SwiftUI

struct CustomerOrders: View {
    @EnvironmentObject private var store: Workspace
    let data: Workspace.Snapshot
    @State private var rows: [CustomerOrder] = []
    @State private var selected: String?
    @State private var query = ""
    @State private var scope = RegisterScope.all
    @State private var scopePinned = false
    @State private var composing = false
    @State private var pending: PendingOrder?
    @State private var retrying = false
    @State private var verified = false
    @State private var storageError = false
    @State private var loading = false
    @State private var readError = ""
    @State private var readID = UUID()
    @State private var payment = ""
    @State private var confirmation: Change?
    @State private var working = false
    @State private var message = ""
    @AppStorage("vecto.viewMode") private var viewMode = VectoViewMode.table.rawValue

    private struct Change: Identifiable {
        let id = UUID()
        let order: CustomerOrder
        let action: CustomerOrder.Action
        let amount: Decimal?
        let title: String
    }

    private func buyer(_ order: CustomerOrder) -> String {
        data.index.partnerNames[String(order.partyId)] ?? "Покупатель №\(order.partyId)"
    }

    private var visible: [CustomerOrder] {
        let term = query.trimmingCharacters(in: .whitespaces)
        return rows.filter { order in
            let matchesQuery = term.isEmpty || buyer(order).localizedStandardContains(term) || order.number.localizedStandardContains(term)
                || (order.invoiceNumber ?? "").localizedStandardContains(term)
                || order.lines.contains { $0.name.localizedStandardContains(term) }
            let matchesScope: Bool
            switch scope {
            case .all: matchesScope = true
            case .open: matchesScope = orderOpen(order)
            case .finished: matchesScope = !orderOpen(order)
            }
            return matchesQuery && matchesScope
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Заказы покупателей", subtitle: "Статусы, отгрузка, счета и оплата",
                           actionTitle: canCreate ? "Новый заказ" : nil) {
                    if !(working || loading || store.stale || !readError.isEmpty || store.draftKey == nil) {
                        composing = true
                    }
                }
                GlassCluster(spacing: 8) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            SearchCapsule(prompt: "Покупатель, номер или товар", text: $query)
                            ViewModeToggle(mode: $viewMode)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                FilterChip(title: "Все", selected: scope == .all) { scope = .all; scopePinned = true }
                                FilterChip(title: "В работе", selected: scope == .open) { scope = .open; scopePinned = true }
                                FilterChip(title: "Закрытые", selected: scope == .finished) { scope = .finished; scopePinned = true }
                            }
                        }
                    }
                }
                if !readError.isEmpty || store.stale {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(store.stale ? "Нет связи со складом. Данные могут быть устаревшими." : readError)
                        Button("Повторить") { Task { await store.reconcile(); await reload() } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.copper)
                    }.panel()
                }
                if storageError {
                    Text("Не удалось прочитать неподтверждённый заказ. Проверьте доступ к данным на iPhone.").panel()
                } else if let pending {
                    recovery(pending).panel()
                } else if canCreate && store.draftKey == nil {
                    Button("Проверить соединение со складом") { Task { await store.reconcile() } }.panel()
                }
                if rows.isEmpty && loading { LoadingGlass(text: "Загружаем заказы") }
                else if visible.isEmpty && readError.isEmpty {
                    EmptyGlass(icon: "doc.text", title: rows.isEmpty ? "Заказов нет" : "Ничего не найдено",
                               text: rows.isEmpty ? "Создайте первый заказ покупателя." : "Измените поиск или фильтр.")
                }
                if !visible.isEmpty {
                    DateGroupedBoard(
                        items: visible,
                        date: { $0.date },
                        pending: { orderOpen($0) },
                        total: { rows in
                            let sum = rows.reduce(Decimal.zero) { $0 + $1.total }
                            return sum.money(data.currency)
                        }
                    ) { rows in
                        if (VectoViewMode(rawValue: viewMode) ?? .table) == .table {
                            orderTable(rows)
                            if let selected, let order = rows.first(where: { $0.id == selected }) {
                                VStack(alignment: .leading, spacing: 10) {
                                    summary(order)
                                    details(order)
                                }
                                .padding(12)
                            }
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, order in
                                    VStack(alignment: .leading, spacing: 10) {
                                        Button {
                                            selected = selected == order.id ? nil : order.id
                                            payment = ""
                                        } label: { summary(order) }.buttonStyle(PressableStyle())
                                        if selected == order.id { details(order) }
                                    }
                                    .padding(12)
                                    .cardSwipe(trailing: orderSwipe(order))
                                    if index < rows.count - 1 {
                                        Rectangle().fill(VectoTheme.line).frame(height: 0.5).padding(.leading, 14)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, VectoTheme.dockClearance)
        }
        .background(Backdrop())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .vectoKeyboardChrome()
        .task(id: store.pulse) { await reload() }
        .refreshable { await reload() }
        .enableInteractivePop()
        .sheet(isPresented: $composing, onDismiss: { readPending() }) {
            OrderComposer(data: data) { created in
                query = ""
                accept(created)
            }.vectoSheetChrome()
        }
        .interactiveDismissDisabled(working)
        .alert(confirmation?.title ?? "", isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
               presenting: confirmation) { change in
            Button("Подтвердить", role: change.action == .cancel ? .destructive : nil) {
                Task { await submit(change) }
            }
            Button("Назад", role: .cancel) {}
        } message: { change in
            Text("\(buyer(change.order)) · \(change.order.number)\nСумма заказа \(change.order.total.money(data.currency))")
        }
        .alert("Заказ", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("Понятно") {}
        } message: { Text(message) }
    }

    private var canCreate: Bool {
        let access = store.data?.access ?? data.access
        return ["materials", "products", "sales", "counterparties"].allSatisfy { access.allows($0) }
    }

    private func readPending() {
        guard let owner = store.draftKey else { return }
        do {
            pending = try LocalLists.pendingOrder(owner)
            storageError = false
        } catch { storageError = true }
    }

    private func recovery(_ saved: PendingOrder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Проверьте отправку", systemImage: "clock.arrow.circlepath").font(.headline)
            Text(data.index.partnerNames[String(saved.draft.partyId)] ?? "Покупатель №\(saved.draft.partyId)")
            LabeledContent(RussianPlural.form(saved.draft.lines.count, "позиция", "позиции", "позиций"), value: "\(saved.total.money(data.currency))")
            Text(WarehouseDate.clock(saved.created)).font(.caption)
            Text("Нет подтверждения от склада. Сначала сверьте заказ со списком.").font(.footnote)
            if canCreate && saved.mayRetry(at: Date()) {
                Button("Отправить с прежним номером запроса") { retrying = true }
                    .confirmationDialog("Повторить запрос? Если склад уже создал заказ, он вернёт его номер.",
                                        isPresented: $retrying, titleVisibility: .visible) {
                        Button("Повторить") { Task { await retry(saved) } }
                    }
            }
            Button("Уже сверил со складом") { verified = true }
                .confirmationDialog("Убрать напоминание? Заказы на складе сохранятся.",
                                    isPresented: $verified, titleVisibility: .visible) {
                    Button("Убрать", role: .destructive) {
                        guard let owner = store.draftKey else { return }
                        do { try LocalLists.resolveOrder(saved, owner: owner); readPending() }
                        catch let err { message = err.localizedDescription }
                    }
                }
        }.disabled(working || store.stale || loading || !readError.isEmpty)
    }

    private func retry(_ saved: PendingOrder) async {
        guard !working, !store.stale, canCreate, let owner = store.draftKey, let api = store.sessionAPI else { return }
        working = true
        do {
            guard try LocalLists.pendingOrder(owner) == saved else { throw StockError.changed }
            let result = try await api.createOrder(saved)
            try LocalLists.resolveOrder(saved, owner: owner)
            query = ""
            accept(result)
        } catch { message = error.localizedDescription }
        readPending()
        working = false
        await reload()
        await store.reconcile()
    }

    private func orderOpen(_ order: CustomerOrder) -> Bool {
        if order.status == "cancelled" || order.status == "closed" { return false }
        if order.due > 0 { return true }
        return order.status != "shipped"
    }

    private func orderTable(_ items: [CustomerOrder]) -> some View {
        VectoTable(
            columns: [
                VectoTableColumn(id: "name", title: "Заказ", flexible: true),
                VectoTableColumn(id: "sum", title: data.currency.isEmpty ? "Сумма" : "Сумма, \(data.currency)", alignment: .trailing, width: VectoTableMetrics.sum),
                VectoTableColumn(id: "due", title: "Долг", alignment: .trailing, width: VectoTableMetrics.sum)
            ],
            items: items,
            chrome: false,
            onSelect: { order in
                selected = selected == order.id ? nil : order.id
                payment = ""
            },
            trailingSwipe: { orderSwipe($0) }
        ) { order, _ in
            HStack(spacing: 10) {
                TableNameCell(title: order.number,
                              subtitle: "\(buyer(order)) · \(order.overdue == true ? "Просрочен" : order.stage)",
                              tone: order.overdue == true ? VectoTheme.danger : (orderOpen(order) ? VectoTheme.warning : VectoTheme.ok))
                TableValueCell(text: order.total.moneyDisplay(currency: data.currency), width: VectoTableMetrics.sum)
                TableValueCell(text: order.due.moneyDisplay(currency: data.currency), tone: order.due > 0 ? VectoTheme.warning : VectoTheme.ok, width: VectoTableMetrics.sum)
            }
        }
    }

    private func summary(_ order: CustomerOrder) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("\(order.number)  ·  \(WarehouseDate.label(order.date))")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VectoTheme.mute)
            Text(buyer(order))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(VectoTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack { stage(order); Spacer(); amount(order) }
                VStack(alignment: .leading) { stage(order); amount(order) }
            }
        }
    }

    private func stage(_ order: CustomerOrder) -> some View {
        StatusBadge(text: order.overdue == true ? "Просрочен" : order.stage,
                    tone: order.overdue == true ? VectoTheme.danger : (order.status == "shipped" || order.status == "closed" ? Color.stockOK : VectoTheme.warning))
    }

    private func amount(_ order: CustomerOrder) -> some View {
        Text(order.total.money(data.currency)).font(.headline).monospacedDigit()
    }

    @ViewBuilder private func details(_ order: CustomerOrder) -> some View {
        ForEach(order.lines.indices, id: \.self) { index in
            OrderLineView(line: order.lines[index], currency: data.currency)
        }
        if let invoice = order.invoiceNumber { LabeledContent("Счёт", value: invoice) }
        if let days = order.paymentTermDays { LabeledContent("Отсрочка", value: "\(days) дн.") }
        if let deadline = order.paymentDueDate { LabeledContent("Оплатить до", value: WarehouseDate.label(deadline)) }
        if order.status != "cancelled" {
            LabeledContent("Оплачено", value: order.paid.money(data.currency)).monospacedDigit()
            LabeledContent("К оплате", value: order.due.money(data.currency)).bold().monospacedDigit()
        }
        if working { ProgressView("Проверяем заказ") }
        else if order.revision?.isEmpty != false {
            Text("Для изменения заказа нужно обновить сервер.").font(.footnote)
        } else {
            Group {
                if order.permits(.invoice) {
                    ActionPill(title: "Выставить счёт", icon: "doc.text") { ask(order, .invoice, "Выставить счёт?") }
                }
                if order.permits(.ship) {
                    ActionPill(title: "Отгрузить", icon: "truck.box", filled: true) { ask(order, .ship, "Списать продукцию и отгрузить заказ?") }
                }
                if order.permits(.pay, amount: order.due) {
                    AmountField(title: "Платёж", value: $payment)
                    HStack(spacing: 8) {
                        ActionPill(title: "Вся сумма") { payment = NSDecimalNumber(decimal: order.due).stringValue }
                        ActionPill(title: "Принять оплату", filled: true) {
                            if let value = Decimal.input(payment) {
                                ask(order, .pay, "Принять \(value.money(data.currency))?", value)
                            }
                        }
                        .disabled(!order.permits(.pay, amount: Decimal.input(payment)))
                    }
                }
                if order.permits(.cancel) {
                    ActionPill(title: "Отменить заказ", icon: "xmark") { ask(order, .cancel, "Отменить заказ?") }
                }
            }.disabled(store.stale || !readError.isEmpty)
        }
    }

    private func ask(_ order: CustomerOrder, _ action: CustomerOrder.Action, _ title: String, _ amount: Decimal? = nil) {
        confirmation = Change(order: order, action: action, amount: amount, title: title)
    }

    private func orderSwipe(_ order: CustomerOrder) -> [CardSwipeAction] {
        var actions: [CardSwipeAction] = []
        if order.permits(.ship) {
            actions.append(CardSwipeAction("Отгрузить", icon: "truck.box", run: { ask(order, .ship, "Списать продукцию и отгрузить заказ?") }))
        } else if order.permits(.invoice) {
            actions.append(CardSwipeAction("Счёт", icon: "doc.text", run: { ask(order, .invoice, "Выставить счёт?") }))
        } else if order.permits(.pay, amount: order.due) {
            actions.append(CardSwipeAction("Оплата", icon: "banknote", run: {
                selected = order.id
                payment = NSDecimalNumber(decimal: order.due).stringValue
                ask(order, .pay, "Принять \(order.due.money(data.currency))?", order.due)
            }))
        }
        if order.permits(.cancel) {
            actions.append(CardSwipeAction("Отменить", icon: "xmark", destructive: true, run: { ask(order, .cancel, "Отменить заказ?") }))
        }
        return actions
    }

    private func accept(_ order: CustomerOrder) {
        readID = UUID()
        loading = false
        if let index = rows.firstIndex(where: { $0.id == order.id }) { rows[index] = order }
        else { rows.insert(order, at: 0) }
        selected = order.id
        payment = ""
    }

    private func submit(_ change: Change) async {
        guard !working, !store.stale, let api = store.sessionAPI else { return }
        guard rows.contains(change.order) else { message = StockError.changed.localizedDescription; return }
        working = true
        defer { working = false }
        readID = UUID()
        loading = false
        VectoHaptic.confirm()
        do {
            let updated = try await api.changeOrder(change.order, action: change.action,
                                                    amount: change.amount, key: change.id)
            accept(updated)
        } catch let notice as OrderNotice {
            payment = ""
            message = notice.error
            await store.refresh()
        } catch let err {
            payment = ""
            if (err as? StockError)?.isConflict == true {
                message = err.localizedDescription
                await store.refresh()
            } else {
                readError = "Сверьте статус перед повтором."
                message = err.localizedDescription + "\nСверьте статус перед повтором."
            }
        }
        await reload()
        store.refreshSoon()
    }

    private func reload() async {
        readPending()
        guard !working, let api = store.sessionAPI else { return }
        let ticket = UUID()
        readID = ticket
        loading = true
        defer { if ticket == readID { loading = false } }
        do {
            let list = try await api.orders()
            guard ticket == readID, !Task.isCancelled else { return }
            if let id = selected, list.first(where: { $0.id == id }) != rows.first(where: { $0.id == id }) {
                payment = ""
            }
            rows = list
            if !scopePinned {
                scope = RegisterDefaults.scope(activeCount: list.filter(orderOpen).count)
            }
            readError = ""
        } catch let err {
            if ticket == readID && !Task.isCancelled {
                readError = (err as? LocalizedError)?.errorDescription ?? "Не удалось загрузить заказы. Проверьте связь."
            }
        }
    }
}

private struct OrderLineView: View {
    let line: CustomerOrder.Line
    let currency: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.name).font(.subheadline.weight(.medium))
            Text("\(line.quantity.display) \(line.unit) × \(line.price.unitPriceAmount(currency)) = \(line.subtotal.money(currency))")
                .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

private struct OrderComposer: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    let data: Workspace.Snapshot
    let onCreated: (CustomerOrder) -> Void
    @State private var buyer: Int64?
    @State private var policy: OrderPolicy?
    @State private var catalog: [Material] = []
    @State private var product = ""
    @State private var quantity = ""
    @State private var price = ""
    @State private var days = ""
    @State private var lines: [CustomerOrder.Line] = []
    @State private var loading = false
    @State private var saving = false
    @State private var confirm = false
    @State private var message = ""

    private var draft: NewOrder? {
        guard product.isEmpty, quantity.isEmpty, price.isEmpty, policy != nil else { return nil }
        return NewOrder(party: buyer, rows: lines, days: days, mayChange: policy?.canSetTerms == true)
    }
    private var item: Material? { catalog.first { $0.name == product } }
    private var line: CustomerOrder.Line? {
        guard let item, let id = item.itemId, let count = Decimal.input(quantity), count > 0,
              let unitPrice = Decimal.input(price), unitPrice >= 0 else { return nil }
        return .init(itemId: id, name: item.name, unit: item.unit, quantity: count, price: unitPrice)
    }
    private var total: Decimal { lines.reduce(Decimal.zero) { $0 + $1.subtotal } }
    private var buyerName: String { buyer.flatMap { data.index.partnerNames[String($0)] } ?? "Выбрать покупателя" }

    var body: some View {
        NavigationStack {
            Form {
                if loading { ProgressView("Загружаем продукцию") }
                else if policy == nil || catalog.isEmpty {
                    Text("Проверьте доступ к продукции и условиям оплаты.")
                    Button("Обновить") { Task { await load() } }
                } else {
                    customer
                    products
                    if !lines.isEmpty {
                        Section {
                            ForEach(lines.indices, id: \.self) { index in
                                HStack(alignment: .top, spacing: 10) {
                                    OrderLineView(line: lines[index], currency: data.currency)
                                    Spacer(minLength: 8)
                                    Button {
                                        lines.remove(at: index)
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(VectoTheme.danger)
                                            .frame(width: 32, height: 32)
                                    }
                                    .buttonStyle(PressableStyle())
                                    .accessibilityLabel("Убрать позицию")
                                }
                            }
                            LabeledContent("Итого", value: total.money(data.currency)).monospacedDigit()
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(VectoTheme.ink)
                        } header: { Text("Позиции · \(String(lines.count))") }
                        Section {
                            Button { confirm = true } label: {
                                Text("Создать заказ").frame(maxWidth: .infinity)
                            }.vectoAction().disabled(draft == nil || store.stale)
                        } footer: {
                            Text("Цены сохранятся для этого покупателя. Товар спишется при отгрузке.")
                        }
                    }
                }
            }
            .disabled(saving)
            .scrollContentBackground(.hidden).background(Backdrop())
            .vectoKeyboardChrome()
            .navigationTitle("Новый заказ").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }.disabled(saving)
                }
                if saving { ToolbarItem(placement: .confirmationAction) { ProgressView() } }
            }
            .task { if policy == nil { await load() } }
            .alert("Создать заказ?", isPresented: $confirm) {
                Button("Создать") { Task { await create() } }
                Button("Назад", role: .cancel) {}
            } message: { Text("\(buyerName)\n\(total.money(data.currency)) · \(RussianPlural.form(lines.count, "позиция", "позиции", "позиций"))") }
            .alert("Заказ", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
                Button("Понятно") {}
            } message: { Text(message) }
        }.interactiveDismissDisabled(saving || !lines.isEmpty)
    }

    private var customer: some View {
        Section("Покупатель") {
            NavigationLink(buyerName) {
                DocumentChoices(title: "Покупатель", partners: data.partners ?? [], selection: $buyer)
            }.onChange(of: buyer) { _, _ in days = "" }
            if let buyer, let policy {
                let term = policy.terms[String(buyer)]
                LabeledContent("По договору", value: term.map { "\($0) дн." } ?? "Не задано")
                if policy.canSetTerms {
                    InlineField(title: "Отсрочка, дн.", text: $days, keyboard: .numberPad)
                    if !days.isEmpty && !(0...365).contains(Int(days) ?? -1) {
                        Text("Введите от 0 до 365 дней").foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private var products: some View {
        Section("Продукция") {
            NavigationLink(product.isEmpty ? "Выбрать продукцию" : product) {
                DocumentChoices(title: "Продукция", values: catalog.map(\.name).sorted(), selection: $product)
            }.onChange(of: product) { _, _ in quantity = ""; price = "" }
            if let item {
                LabeledContent("На складе", value: "\(item.quantity.display) \(item.unit)")
                AmountField(title: "Количество, \(item.unit)", value: $quantity)
                AmountField(title: "Цена, \(data.currency)", value: $price)
                ActionPill(title: "Добавить позицию", icon: "plus", filled: true) {
                    if let line { lines.append(line); product = "" }
                }.disabled(line == nil)
                ActionPill(title: "Сбросить") { product = "" }
            }
        }
    }

    private func load() async {
        guard let api = store.sessionAPI, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            async let items = api.tillStock()
            async let terms = api.orderPolicy()
            let (stock, limits) = try await (items, terms)
            catalog = stock
            policy = limits
        } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }

    private func create() async {
        guard let api = store.sessionAPI, let owner = store.draftKey, !saving, let draft, !store.stale else { return }
        saving = true
        defer { saving = false }
        let saved: PendingOrder
        do { saved = try LocalLists.reserveOrder(draft, owner: owner) }
        catch { message = "Заказ не отправлен. Закройте форму и проверьте предыдущую отправку."; return }
        do {
            let created = try await api.createOrder(saved)
            try LocalLists.resolveOrder(saved, owner: owner)
            onCreated(created)
            dismiss()
            await store.reconcile()
        } catch let notice as OrderNotice {
            try? LocalLists.resolveOrder(saved, owner: owner)
            message = notice.localizedDescription
        } catch {
            message = error.localizedDescription + "\nЗакройте форму и сверьте заказы. Номер запроса сохранён на iPhone."
        }
    }
}
