import SwiftUI

struct BulkProductionSheet: View {
    @EnvironmentObject private var store: Workspace
    private var data: Workspace.Snapshot {
        store.data ?? Workspace.Snapshot(access: Access(sections: []), stock: [], purchases: [], production: [], products: nil, partners: nil, settings: nil, recipes: nil, sales: nil)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var lines: [Line] = []
    @State private var problem = ""
    @State private var saving = false
    @State private var buying: [MaterialShortage] = []

    private struct Line: Identifiable {
        let id: String
        let recipe: Recipe
        var quantity: String
    }

    private var recipes: [Recipe] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (data.recipes ?? []).filter { term.isEmpty || $0.name.localizedStandardContains(term) }
    }

    private var drafts: [RecordDraft]? {
        let rows = lines.compactMap { line -> RecordDraft? in
            try? RecordDraft(kind: .production, item: nil, recipe: line.recipe, quantity: line.quantity, price: "", party: nil, stock: data.stock)
        }
        return rows.count == lines.count && !rows.isEmpty ? rows : nil
    }

    private var shortages: [MaterialShortage] {
        var needed: [String: MaterialShortage] = [:]
        for line in lines {
            guard let amount = Decimal.input(line.quantity), amount > 0 else { continue }
            for gap in line.recipe.shortages(for: amount, stock: data.stock) {
                if let existing = needed[gap.material] {
                    needed[gap.material] = MaterialShortage(
                        material: gap.material,
                        unit: gap.unit,
                        required: existing.required + gap.required,
                        available: gap.available
                    )
                } else {
                    needed[gap.material] = gap
                }
            }
        }
        return needed.values.sorted { $0.material.localizedStandardCompare($1.material) == .orderedAscending }
            .filter { $0.deficit > 0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "Массовое производство", subtitle: "Несколько заданий на выпуск за один раз")
                    SearchCapsule(prompt: "Найти рецепт", text: $query)
                    ForEach(recipes) { recipe in
                        recipeRow(recipe)
                    }
                    if recipes.isEmpty {
                        EmptyGlass(icon: "book", title: "Рецептов нет", text: "Сначала добавьте рецепт, затем создайте задания.")
                    }
                    if !lines.isEmpty {
                        Text("В списке · \(lines.count)").font(.headline)
                        ForEach($lines) { $line in
                            lineCard($line)
                        }
                    }
                    ShortageBanner(shortages: shortages, canBuy: data.access.allows("purchases")) { gap in
                        buying = [gap]
                    } buyAll: {
                        buying = shortages
                    }
                    if !problem.isEmpty { Text(problem).foregroundStyle(VectoTheme.danger) }
                }
                .padding(16)
            }
            .vectoKeyboardChrome()
            .background(Backdrop())
            .navigationTitle("Массовое производство")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.disabled(saving) } }
            .safeAreaInset(edge: .bottom) {
                StickySaveBar(title: "Создать задания", busy: saving, enabled: drafts != nil && shortages.isEmpty && !store.stale && !store.busy) {
                    Task { await submit() }
                }
            }
            .sheet(isPresented: Binding(get: { !buying.isEmpty }, set: { if !$0 { buying = [] } })) {
                ShortagePurchaseSheet(data: data, shortages: buying)
                    .environmentObject(store)
                    .vectoSheetChrome()
            }
        }
    }

    private func recipeRow(_ recipe: Recipe) -> some View {
        let selected = lines.contains { $0.id == recipe.id }
        return Button { toggle(recipe) } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? VectoTheme.ink : VectoTheme.mute)
                VStack(alignment: .leading, spacing: 3) {
                    Text(recipe.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(VectoTheme.ink)
                    Text("Выход \(recipe.outputQuantity.display) \(recipe.outputUnit)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(VectoTheme.muteInk)
                }
                Spacer()
            }
            .padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(VectoTheme.cardLine, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }

    private func lineCard(_ line: Binding<Line>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(line.wrappedValue.recipe.name).font(.headline)
            GlassField(title: "Количество, \(line.wrappedValue.recipe.outputUnit)", text: line.quantity, keyboard: .decimalPad)
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(VectoTheme.cardLine, lineWidth: 1))
    }

    private func toggle(_ recipe: Recipe) {
        if let index = lines.firstIndex(where: { $0.id == recipe.id }) {
            lines.remove(at: index)
        } else {
            lines.append(Line(id: recipe.id, recipe: recipe, quantity: recipe.outputQuantity.editText))
        }
        VectoHaptic.tap()
    }

    private func submit() async {
        guard let drafts, !saving, shortages.isEmpty, let batch = try? DocumentBatch(drafts) else {
            problem = shortages.isEmpty ? "Проверьте количество выпуска." : "Сначала закупите недостающее сырьё."
            return
        }
        saving = true
        defer { saving = false }
        VectoHaptic.confirm()
        await store.submit(batch)
        dismiss()
    }
}
