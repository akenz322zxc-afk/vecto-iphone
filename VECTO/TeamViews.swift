import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var store: Workspace
    @State private var rows: [TeamMessage] = []
    @State private var people: [ChatPerson] = []
    @State private var peer: String?
    @State private var message = ""
    @State private var sending = false
    @State private var error = ""
    @State private var uncertain = false
    @State private var loading = true
    @State private var reply: TeamMessage?
    @State private var attachNote = false

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Чат", subtitle: peerTitle)
                .padding(.horizontal, 16)
                .padding(.top, 8)
            if !people.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        personChip(nil, "Общий чат")
                        ForEach(people) { person in
                            personChip(person.username, person.name ?? person.username)
                        }
                    }.padding(.horizontal, 16).padding(.bottom, 8)
                }
            }
            VStack(spacing: 0) {
                if loading && rows.isEmpty { ProgressView().padding(24) }
                else if rows.isEmpty {
                    EmptyGlass(icon: "bubble.left.and.bubble.right", title: "Сообщений пока нет",
                               text: peer == nil ? "Напишите первое: его увидит вся команда." : "Напишите первое личное сообщение.")
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    if dayChanged(index) {
                                        Text(dayLabel(row.created))
                                            .font(.system(size: 12)).foregroundStyle(.secondary)
                                            .padding(.horizontal, 12).padding(.vertical, 2)
                                            .background(.primary.opacity(0.1), in: Capsule())
                                            .frame(maxWidth: .infinity)
                                            .padding(.top, 8)
                                    }
                                    bubble(row).id(row.id)
                                }
                            }.padding(18)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .refreshable { await fetch() }
                        .onChange(of: rows.last?.id) { _, after in
                            if let after { proxy.scrollTo(after, anchor: .bottom) }
                        }
                    }
                }
                Divider().opacity(0.35)
                if let reply {
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle().fill(VectoTheme.honey).frame(width: 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reply.displayName).font(.caption.weight(.semibold)).foregroundStyle(VectoTheme.honey)
                            Text(reply.body).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button("Отменить ответ", systemImage: "xmark") { self.reply = nil }.labelStyle(.iconOnly)
                    }
                    .padding(.horizontal, 14).padding(.top, 8)
                }
                if attachNote {
                    Text("Фото и файлы в чате склада пока недоступны. Можно отправить текстовое сообщение.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 14)
                }
                HStack(alignment: .bottom, spacing: 10) {
                    Button { attachNote.toggle() } label: {
                        Image(systemName: "paperclip").frame(width: 36, height: 44)
                    }.buttonStyle(PressableStyle()).foregroundStyle(.secondary)
                    TextField("", text: $message, prompt: Text("Сообщение").foregroundStyle(Color(red: 0.443, green: 0.443, blue: 0.478)), axis: .vertical)
                        .lineLimit(1...4)
                        .submitLabel(.send)
                        .onSubmit { Task { await send() } }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .background(VectoTheme.stone, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VectoTheme.line, lineWidth: 1))
                        .disabled(sending)
                    Button {
                        Task { await send() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(VectoTheme.ink, in: Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(sending || uncertain || clean.isEmpty || clean.count > 2000)
                    .opacity(sending || uncertain || clean.isEmpty || clean.count > 2000 ? 0.38 : 1)
                    .accessibilityLabel("Отправить")
                }.padding(.horizontal, 14).padding(.vertical, 12)
            }
            .vectoGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .padding(.horizontal, 12)
            if !error.isEmpty {
                VStack(spacing: 6) {
                    Text(error).font(.footnote).foregroundStyle(VectoTheme.honey)
                    Button("Повторить") { Task { await fetch() } }.font(.subheadline.weight(.semibold))
                }.padding(12)
            }
            if uncertain { Button("Я сверил сообщения") { uncertain = false; error = "" }.padding(.bottom, 8) }
        }
        .background(Backdrop())
        .navigationBarTitleDisplayMode(.inline)
        .vectoKeyboard(submitTitle: "Отправить") { Task { await send() } }
        .task(id: store.chatPulse) { await fetch() }
        .refreshable { await fetch() }
        .enableInteractivePop()
    }

    private var peerTitle: String {
        if let peer, let person = people.first(where: { $0.username == peer }) {
            return "Личные сообщения · \(person.name ?? person.username)"
        }
        return "Общая переписка команды склада"
    }

    private var clean: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func personChip(_ username: String?, _ title: String) -> some View {
        Button { peer = username; Task { await fetch() } } label: {
            Text(title).font(.caption.weight(.semibold))
                .foregroundStyle(peer == username ? Color.white : VectoTheme.ink)
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(peer == username ? VectoTheme.ink : VectoTheme.stone, in: Capsule())
        }.buttonStyle(PressableStyle())
    }

    private func bubble(_ row: TeamMessage) -> some View {
        let mine = row.mine(username: store.webSession?.account.username,
                            name: store.displayName ?? store.webSession?.account.fullName)
        return HStack(alignment: .bottom, spacing: 8) {
            if mine { Spacer(minLength: 40) }
            if !mine { AvatarMark(name: row.displayName, size: 28) }
            VStack(alignment: .leading, spacing: 4) {
                if !mine && peer == nil {
                    Text(row.displayName).font(.system(size: 12, weight: .bold)).foregroundStyle(VectoTheme.mute)
                }
                if let quote = row.replyBody, !quote.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.replyAuthor ?? "Сообщение").font(.caption2.weight(.semibold)).foregroundStyle(mine ? Color.white.opacity(0.8) : VectoTheme.mute)
                        Text(quote).font(.caption).foregroundStyle(mine ? Color.white.opacity(0.72) : VectoTheme.mute).lineLimit(2)
                    }
                    .padding(8)
                    .background((mine ? Color.white.opacity(0.12) : Color.white), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Text(row.body).font(.system(size: 14)).foregroundStyle(mine ? Color.white : VectoTheme.ink).textSelection(.enabled)
                if let file = row.attachmentName, !file.isEmpty {
                    Label(file, systemImage: "paperclip").font(.caption).foregroundStyle(mine ? Color.white.opacity(0.8) : VectoTheme.mute)
                }
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    Text(timeLabel(row.created)).font(.system(size: 11)).foregroundStyle(mine ? Color.white.opacity(0.7) : VectoTheme.mute)
                    if row.canDelete(username: store.webSession?.account.username, role: store.data?.access.role, peer: peer) {
                        Button {
                            Task { await remove(row) }
                        } label: { Image(systemName: "trash").font(.system(size: 12)) }
                            .buttonStyle(PressableStyle()).foregroundStyle(mine ? Color.white.opacity(0.7) : VectoTheme.mute)
                            .accessibilityLabel("Удалить сообщение")
                    }
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 9)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 4,
                                       bottomTrailingRadius: mine ? 4 : 16, topTrailingRadius: 16)
                    .fill(mine ? Color(red: 0.043, green: 0.043, blue: 0.047) : VectoTheme.stone)
            }
            .frame(maxWidth: 320, alignment: mine ? .trailing : .leading)
            if !mine { Spacer(minLength: 40) }
        }
        .cardSwipe(
            rowID: "chat-\(row.id)",
            leading: [CardSwipeAction("Ответить", icon: "arrowshape.turn.up.left", run: { reply = row })],
            trailing: row.canDelete(username: store.webSession?.account.username, role: store.data?.access.role, peer: peer)
                ? [CardSwipeAction("Удалить", icon: "trash", destructive: true, run: { Task { await remove(row) } })]
                : []
        )
        .contextMenu {
            Button("Ответить") { reply = row }
            if row.canDelete(username: store.webSession?.account.username, role: store.data?.access.role, peer: peer) {
                Button("Удалить", role: .destructive) { Task { await remove(row) } }
            }
        }
        .onAppear {
            guard row.id == rows.last?.id else { return }
            Task { await store.readChat(through: row.id, peer: peer) }
        }
    }

    private func dayChanged(_ index: Int) -> Bool {
        guard index > 0 else { return true }
        return WarehouseDate.eventDay(rows[index].created) != WarehouseDate.eventDay(rows[index - 1].created)
    }

    private func dayLabel(_ source: String) -> String {
        let day = WarehouseDate.eventDay(source)
        let parts = day.split(separator: "-")
        guard parts.count == 3 else { return day }
        return "\(parts[2]).\(parts[1]).\(parts[0])"
    }

    private func timeLabel(_ source: String) -> String {
        if let date = WarehouseDate.instant(source) {
            return WarehouseDate.formatter("HH:mm").string(from: date)
        }
        return ""
    }

    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        loading = true
        do {
            async let list = api.messages(peer: peer)
            async let roster = api.chatPeople()
            let (latest, book) = try await (list, roster)
            if !Task.isCancelled {
                rows = latest
                people = book.people ?? []
                if !uncertain { error = "" }
            }
        } catch {
            if !Task.isCancelled { self.error = "Чат недоступен. Проверьте связь и настройки команды." }
        }
        loading = false
    }

    private func send() async {
        guard !sending, !uncertain, let api = store.sessionAPI else { return }
        sending = true
        defer { sending = false }
        do {
            let outgoing = reply.map { "↩ \($0.displayName): \($0.body)\n\(clean)" } ?? clean
            let sent = try await api.sendMessage(outgoing, peer: peer)
            if !rows.contains(where: { $0.id == sent.id }) { rows.append(sent) }
            message = ""
            reply = nil
            error = ""
        } catch {
            uncertain = true
            await fetch()
            self.error = "Проверьте чат перед повторной отправкой."
        }
    }

    private func remove(_ row: TeamMessage) async {
        guard let api = store.sessionAPI else { return }
        do {
            try await api.deleteMessage(row.id)
            rows.removeAll { $0.id == row.id }
        } catch { self.error = "Не удалось удалить сообщение" }
    }
}

struct TasksView: View {
    @EnvironmentObject private var store: Workspace
    @State private var rows: [TeamTask] = []
    @State private var filter = "all"
    @State private var assignee = ""
    @State private var editing: TeamTask?
    @State private var creating = false
    @State private var loading = true
    @State private var error = ""
    @State private var removing: TeamTask?
    @State private var toggling: Int64?

    private var today: String { WarehouseDate.key(Date()) }
    private var openCount: Int { rows.filter(\.open).count }
    private var overdueCount: Int { rows.filter { $0.overdue(on: today) }.count }
    private var visible: [TeamTask] {
        let me = store.webSession?.account.username
        return rows.filter { task in
            let statusOK: Bool
            switch filter {
            case "mine": statusOK = task.assignee == me || task.author == me
            case "open": statusOK = task.open
            case "done": statusOK = task.done
            default: statusOK = true
            }
            let personOK = assignee.isEmpty || task.assignee == assignee
            return statusOK && personOK
        }
    }

    private var assignees: [String] {
        Array(Set(rows.compactMap(\.assignee).filter { !$0.isEmpty })).sorted()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Задачи",
                           subtitle: loading ? "Загружаем…" : subtitle,
                           actionTitle: "Новая задача") { creating = true }
                VStack(alignment: .leading, spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            FilterChip(title: "Все", selected: filter == "all") { filter = "all" }
                            FilterChip(title: "Мои", selected: filter == "mine") { filter = "mine" }
                            FilterChip(title: "В работе", selected: filter == "open") { filter = "open" }
                            FilterChip(title: "Готово", selected: filter == "done") { filter = "done" }
                        }
                    }
                    if !assignees.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                FilterChip(title: "Все исполнители", selected: assignee.isEmpty) { assignee = "" }
                                ForEach(assignees, id: \.self) { name in
                                    FilterChip(title: name, selected: assignee == name) { assignee = name }
                                }
                            }
                        }
                    }
                    if loading && rows.isEmpty { ProgressView().frame(maxWidth: .infinity).padding() }
                    else if let error = error.nilIfEmpty, rows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(error).foregroundStyle(.secondary)
                            Button("Повторить") { Task { await fetch() } }
                        }.padding()
                    } else if visible.isEmpty {
                        EmptyGlass(icon: "checklist",
                                   title: filter == "done" ? "Выполненных пока нет" : "Задач нет",
                                   text: filter == "done" ? "Отмеченные задачи появятся здесь." : "Добавьте первую: что сделать и к какому сроку.",
                                   actionTitle: filter == "done" ? nil : "Новая задача",
                                   action: filter == "done" ? nil : { creating = true })
                    } else {
                        let openTasks = visible.filter(\.open)
                        let doneTasks = visible.filter(\.done)
                        ForEach(openTasks) { task in taskRow(task) }
                        if !doneTasks.isEmpty && filter != "done" {
                            Text("Выполненные · \(doneTasks.count)")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(VectoTheme.mute)
                                .padding(.top, 8)
                        }
                        if filter == "done" || filter == "all" || filter == "mine" {
                            ForEach(doneTasks) { task in taskRow(task) }
                        }
                    }
                }
                .padding(14)
                .vectoGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
            }.padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.pulse) { await fetch() }
        .refreshable { await fetch() }
        .enableInteractivePop()
        .sheet(isPresented: $creating) { TaskSheet(task: nil) { await fetch() }.vectoSheetChrome() }
        .sheet(item: $editing) { task in TaskSheet(task: task) { await fetch() }.vectoSheetChrome() }
        .confirmationDialog("Удалить задачу?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { task in
            Button("Удалить", role: .destructive) { Task { await remove(task) } }
            Button("Отмена", role: .cancel) {}
        } message: { task in Text("«\(task.title)» будет удалена у всех.") }
    }

    private var subtitle: String {
        var text = RussianPlural.form(openCount, "задача", "задачи", "задач") + " в работе"
        if overdueCount > 0 { text += " · просрочено: \(overdueCount)" }
        return text
    }

    private func taskRow(_ task: TeamTask) -> some View {
        let late = task.overdue(on: today)
        let canChange = task.canChange(username: store.webSession?.account.username, role: store.data?.access.role)
        return HStack(alignment: .top, spacing: 12) {
            Button { Task { await toggle(task) } } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(task.done ? VectoTheme.honey : Color.primary.opacity(0.06))
                    RoundedRectangle(cornerRadius: 6).strokeBorder(task.done ? Color.clear : Color.primary.opacity(0.35), lineWidth: 1.5)
                    if task.done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(VectoTheme.honeyInk) }
                }.frame(width: 20, height: 20).frame(width: 44, height: 44)
            }.buttonStyle(PressableStyle()).disabled(toggling == task.id)
            Button { if canChange { editing = task } } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(task.title).font(.system(size: 16, weight: .semibold))
                        .strikethrough(task.done)
                        .foregroundStyle(task.done ? VectoTheme.mute : VectoTheme.ink)
                    if let note = task.note, !note.isEmpty {
                        Text(note).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        if let assignee = task.assignee, !assignee.isEmpty { badge(assignee, late: false) }
                        if let due = task.due, due.count >= 10 {
                            badge((late ? "просрочено · " : "до ") + dotted(due), late: late)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(PressableStyle()).disabled(!canChange)
            if canChange {
                Button { removing = task } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }.buttonStyle(PressableStyle()).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(VectoTheme.line, lineWidth: 0.5)
        )
        .cardSwipe(
            rowID: "task-\(task.id)",
            leading: [CardSwipeAction(task.done ? "Вернуть" : "Готово", icon: task.done ? "arrow.uturn.backward" : "checkmark", run: {
                Task { await toggle(task) }
            })],
            trailing: canChange ? [
                CardSwipeAction("Изменить", icon: "pencil", run: { editing = task }),
                CardSwipeAction("Удалить", icon: "trash", destructive: true, run: { removing = task })
            ] : []
        )
    }

    private func badge(_ text: String, late: Bool) -> some View {
        HStack(spacing: 5) {
            if late { Circle().fill(VectoTheme.danger).frame(width: 6, height: 6) }
            Text(text).font(.system(size: 12.5, weight: .semibold))
        }
        .padding(.horizontal, 8).frame(minHeight: 26)
        .background((late ? VectoTheme.danger : VectoTheme.ink).opacity(late ? 0.14 : 0.08), in: Capsule())
        .foregroundStyle(late ? Color(red: 0.557, green: 0.047, blue: 0.157) : VectoTheme.ink)
    }

    private func dotted(_ day: String) -> String {
        let parts = String(day.prefix(10)).split(separator: "-")
        guard parts.count == 3 else { return day }
        return "\(parts[2]).\(parts[1]).\(parts[0])"
    }

    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        loading = true
        do {
            rows = try await api.tasks()
            error = ""
        } catch { self.error = "Не удалось загрузить задачи" }
        loading = false
    }

    private func toggle(_ task: TeamTask) async {
        guard toggling == nil, let api = store.sessionAPI else { return }
        toggling = task.id
        defer { toggling = nil }
        VectoHaptic.tap()
        if let index = rows.firstIndex(where: { $0.id == task.id }) {
            // Optimistic status is applied after the server confirms, to avoid a false done mark.
            _ = index
        }
        do {
            try await api.setTask(task, done: !task.done)
            await fetch()
        } catch { self.error = "Не удалось отметить задачу" }
    }

    private func remove(_ task: TeamTask) async {
        guard let api = store.sessionAPI else { return }
        do {
            try await api.deleteTask(task.id)
            rows.removeAll { $0.id == task.id }
        } catch { self.error = "Не удалось удалить задачу" }
    }
}

private struct TaskSheet: View {
    let task: TeamTask?
    let saved: () async -> Void
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var due = Date()
    @State private var hasDue = true
    @State private var assignee = ""
    @State private var problem = ""
    @State private var working = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case title, note, assignee }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ChainGlassField(title: "Что сделать", text: $title, focus: $focus, equals: .title, submit: .next) { focus = .note }
                    ChainGlassField(title: "Подробности", hint: "Необязательно", text: $note, axis: .vertical, focus: $focus, equals: .note, submit: .next) { focus = .assignee }
                    Toggle("Указать срок", isOn: $hasDue)
                    if hasDue {
                        DatePicker("Срок", selection: $due, displayedComponents: .date)
                            .environment(\.timeZone, TimeZone(identifier: "Asia/Tashkent") ?? .current)
                            .environment(\.locale, Locale(identifier: "ru_RU"))
                    }
                    ChainGlassField(title: "Кому", hint: "Имя или логин сотрудника, необязательно", text: $assignee, focus: $focus, equals: .assignee, submit: .done) {
                        focus = nil
                        Task { await save() }
                    }
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle(task == nil ? "Новая задача" : "Задача")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }.disabled(working)
                }
            }
            .onAppear {
                title = task?.title ?? ""
                note = task?.note ?? ""
                assignee = task?.assignee ?? ""
                if let day = task?.due, let date = WarehouseDate.formatter("yyyy-MM-dd").date(from: String(day.prefix(10))) {
                    due = date
                    hasDue = true
                } else if task != nil {
                    hasDue = false
                }
            }
        }
    }

    private func save() async {
        guard let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            let draft = try TaskDraft(title: title, note: note, due: hasDue ? WarehouseDate.key(due) : "", assignee: assignee)
            try await api.saveTask(draft, id: task?.id)
            dismiss()
            await saved()
        } catch { problem = (error as? LocalizedError)?.errorDescription ?? "Напишите, что нужно сделать" }
    }
}

struct CalendarBoard: View {
    @EnvironmentObject private var store: Workspace
    var openSection: (SectionTab) -> Void = { _ in }
    @State private var month = Date()
    @State private var selected = WarehouseDate.key(Date())
    @State private var events: [CalendarEvent] = []
    @State private var plans: [PlanItem] = []
    @State private var editing: CalendarEvent?
    @State private var creating = false
    @State private var loading = true
    @State private var error = ""
    @State private var removing: CalendarEvent?

    private var grid: MonthGrid {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tashkent") ?? .gmt
        return MonthGrid(year: calendar.component(.year, from: month), month: calendar.component(.month, from: month))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Календарь",
                           subtitle: "Поставки, отгрузки, производство и напоминания по дням",
                           actionTitle: "Новое событие") { creating = true }
                monthPanel
                dayPanel
                if !error.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).font(.footnote).foregroundStyle(VectoTheme.honey)
                        Button("Повторить") { Task { await fetch() } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.copper)
                    }
                }
            }.padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .navigationBarTitleDisplayMode(.inline)
        .task(id: grid.from + grid.to + String(store.pulse)) { await fetch() }
        .refreshable { await fetch() }
        .enableInteractivePop()
        .sheet(isPresented: $creating) { EventSheet(event: nil, day: selected) { await fetch() }.vectoSheetChrome() }
        .sheet(item: $editing) { event in EventSheet(event: event, day: event.day) { await fetch() }.vectoSheetChrome() }
        .confirmationDialog("Удалить событие?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { event in
            Button("Удалить", role: .destructive) { Task { await remove(event) } }
            Button("Отмена", role: .cancel) {}
        } message: { event in Text("«\(event.title)» будет удалено у всех.") }
    }

    private var monthPanel: some View {
        VStack(spacing: 10) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                Spacer()
                Text("\(MonthGrid.months[grid.month - 1]) \(String(grid.year))").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                Button("Сегодня") {
                    month = Date()
                    selected = WarehouseDate.key(Date())
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11).frame(minHeight: 28)
                .background(.primary.opacity(0.1), in: Capsule())
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(MonthGrid.weekdays, id: \.self) { day in
                    Text(day).font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                ForEach(grid.visibleCells) { cell in
                    Button {
                        selected = cell.day
                        if !cell.inMonth, let date = WarehouseDate.formatter("yyyy-MM-dd").date(from: cell.day) {
                            month = date
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(cell.number))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(cell.day == WarehouseDate.key(Date()) ? VectoTheme.honeyInk : Color.primary)
                                .frame(width: 24, height: 24)
                                .background(cell.day == WarehouseDate.key(Date()) ? VectoTheme.honey : Color.clear, in: Circle())
                            HStack(spacing: 3) {
                                ForEach(marks(cell.day).prefix(3), id: \.self) { kind in
                                    Circle().fill(kindColor(kind)).frame(width: 6, height: 6)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(4)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(cell.day == selected ? VectoTheme.honey : Color.primary.opacity(0.1),
                                                                                lineWidth: cell.day == selected ? 2 : 1))
                        .opacity(cell.inMonth ? 1 : 0.45)
                    }.buttonStyle(PressableStyle())
                }
            }
            HStack(spacing: 12) {
                legendDot(VectoTheme.ink, "Событие")
                legendDot(VectoTheme.warning, "Поставка")
                legendDot(VectoTheme.ok, "Выпуск")
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .vectoGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private func legendDot(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(VectoTheme.mute)
        }
    }

    private var dayPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(longDay(selected)).font(.system(size: 18, weight: .semibold))
            let items = dayItems
            if loading && items.isEmpty { ProgressView() }
            else if items.isEmpty {
                EmptyGlass(icon: "calendar", title: "На этот день пусто",
                           text: "Запишите событие или напоминание. Плановые даты закупок, продаж и производства появятся здесь сами.",
                           actionTitle: "Добавить") { creating = true }
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(items) { item in eventRow(item) }
                }
            }
        }
        .padding(12)
        .vectoGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private var dayItems: [DayEntry] {
        let own = events.filter { $0.day == selected }.map { DayEntry.event($0) }
        let planned = plans.filter { $0.day == selected }.map { DayEntry.plan($0) }
        return own + planned
    }

    private func marks(_ day: String) -> [String] {
        events.filter { $0.day == day }.map(\.kind) + plans.filter { $0.day == day }.map(\.kind)
    }

    private func eventRow(_ item: DayEntry) -> some View {
        HStack(spacing: 10) {
            Circle().fill(kindColor(item.kind)).frame(width: 10, height: 10)
            Button {
                switch item {
                case .event(let event):
                    if event.canChange(username: store.webSession?.account.username, role: store.data?.access.role) {
                        editing = event
                    }
                case .plan(let plan):
                    switch plan.entity {
                    case "purchase": openSection(.purchases)
                    case "sale": openSection(.sales)
                    case "production": openSection(.production)
                    default: break
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 16, weight: .semibold))
                        .strikethrough(item.done).opacity(item.done ? 0.55 : 1)
                    Text(item.detail).font(.system(size: 13)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(PressableStyle())
            if case .event(let event) = item,
               event.canChange(username: store.webSession?.account.username, role: store.data?.access.role) {
                Button { removing = event } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                    .buttonStyle(PressableStyle()).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)))
    }

    private func kindColor(_ kind: String) -> Color {
        switch kind {
        case "delivery": return VectoTheme.warning
        case "shipment": return VectoTheme.ink
        case "production": return VectoTheme.ok
        case "reminder": return VectoTheme.danger
        default: return VectoTheme.ink
        }
    }

    private func shift(_ delta: Int) {
        month = Calendar.current.date(byAdding: .month, value: delta, to: month) ?? month
    }

    private func longDay(_ day: String) -> String {
        guard let date = WarehouseDate.formatter("yyyy-MM-dd").date(from: day) else { return day }
        return WarehouseDate.formatter("EE, d MMMM yyyy").string(from: date)
            .replacingOccurrences(of: "г.", with: " г.")
            .replacingOccurrences(of: "  г.", with: " г.")
    }

    private func fetch() async {
        guard let api = store.sessionAPI else { return }
        loading = true
        do {
            async let loadedEvents = api.events(from: grid.from, to: grid.to)
            async let loadedPlans = api.plans(from: grid.from, to: grid.to)
            events = try await loadedEvents
            plans = (try? await loadedPlans) ?? []
            error = ""
        } catch { self.error = "Не удалось загрузить календарь" }
        loading = false
    }

    private func remove(_ event: CalendarEvent) async {
        guard let api = store.sessionAPI else { return }
        do {
            try await api.deleteEvent(event.id)
            events.removeAll { $0.id == event.id }
        } catch { self.error = "Не удалось удалить событие" }
    }
}

private enum DayEntry: Identifiable {
    case event(CalendarEvent)
    case plan(PlanItem)
    var id: String {
        switch self {
        case .event(let event): return "e\(event.id)"
        case .plan(let plan): return "p\(plan.entity)-\(plan.id)"
        }
    }
    var title: String {
        switch self {
        case .event(let event): return event.title
        case .plan(let plan): return plan.title
        }
    }
    var kind: String {
        switch self {
        case .event(let event): return event.kind
        case .plan(let plan): return plan.kind
        }
    }
    var done: Bool {
        switch self {
        case .event(let event): return event.finished
        case .plan(let plan): return plan.done == true
        }
    }
    var detail: String {
        switch self {
        case .event(let event):
            return [event.kindLabel, event.finished ? "выполнено" : nil, event.time, event.note]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .plan(let plan):
            return [plan.planLabel, plan.done == true ? "выполнено" : nil, plan.note]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }
}

private struct EventSheet: View {
    let event: CalendarEvent?
    let day: String
    let saved: () async -> Void
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = "event"
    @State private var date = Date()
    @State private var time = ""
    @State private var note = ""
    @State private var problem = ""
    @State private var working = false
    @FocusState private var focus: Field?
    private let kinds = [("event", "Событие"), ("delivery", "Поставка"), ("shipment", "Отгрузка"),
                         ("production", "Производство"), ("reminder", "Напоминание")]

    private enum Field: Hashable { case title, time, note }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ChainGlassField(title: "Название", text: $title, focus: $focus, equals: .title, submit: .next) { focus = .time }
                    Picker("Вид", selection: $kind) {
                        ForEach(kinds, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                        .environment(\.timeZone, TimeZone(identifier: "Asia/Tashkent") ?? .current)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                    ChainGlassField(title: "Время", hint: "Например 09:30, необязательно", text: $time, focus: $focus, equals: .time, submit: .next) { focus = .note }
                    ChainGlassField(title: "Заметка", hint: "Необязательно", text: $note, axis: .vertical, focus: $focus, equals: .note, submit: .done) {
                        focus = nil
                        Task { await save() }
                    }
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }.padding(20)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle(event == nil ? "Новое событие" : "Событие")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }.disabled(working)
                }
            }
            .onAppear {
                title = event?.title ?? ""
                kind = event?.kind ?? "event"
                time = event?.time ?? ""
                note = event?.note ?? ""
                let source = event?.day ?? day
                date = WarehouseDate.formatter("yyyy-MM-dd").date(from: source) ?? Date()
            }
        }
    }

    private func save() async {
        guard let api = store.sessionAPI else { return }
        working = true
        defer { working = false }
        do {
            let draft = try EventDraft(title: title, day: WarehouseDate.key(date), time: time, kind: kind, note: note)
            try await api.saveEvent(draft, id: event?.id)
            dismiss()
            await saved()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription
                ?? (title.trimmingCharacters(in: .whitespaces).isEmpty ? "Назовите событие" :
                    (time.isEmpty ? "Укажите дату" : "Время в виде 09:30"))
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
