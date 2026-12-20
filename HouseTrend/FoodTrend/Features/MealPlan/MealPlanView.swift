import SwiftUI
import SwiftData

struct MealPlanView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [MealPlanEntry]

    @State private var slotToFill: (date: Date, meal: MealType)?

    private var weekDays: [Date] {
        let start = Calendar.current.startOfDay(for: .now)
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(weekDays, id: \.self) { day in
                    Section(day.formatted(.dateTime.weekday(.wide).month().day())) {
                        ForEach(MealType.allCases) { meal in
                            mealRow(day: day, meal: meal)
                        }
                    }
                }
            }
            .navigationTitle("Meal Plan")
            .sheet(isPresented: Binding(get: { slotToFill != nil }, set: { if !$0 { slotToFill = nil } })) {
                if let slot = slotToFill {
                    RecipePickerView { recipe in
                        addEntry(date: slot.date, meal: slot.meal, recipe: recipe)
                        slotToFill = nil
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mealRow(day: Date, meal: MealType) -> some View {
        let entry = entry(for: day, meal: meal)
        HStack {
            Text(meal.title).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            if let entry, let recipe = entry.recipe {
                Text(recipe.name)
                Spacer()
                Button(role: .destructive) {
                    context.delete(entry)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
            } else {
                Button("Add") { slotToFill = (day, meal) }
                    .buttonStyle(.borderless)
                Spacer()
            }
        }
    }

    private func entry(for day: Date, meal: MealType) -> MealPlanEntry? {
        let start = Calendar.current.startOfDay(for: day)
        return entries.first { $0.date == start && $0.mealType == meal }
    }

    private func addEntry(date: Date, meal: MealType, recipe: Recipe) {
        if let existing = entry(for: date, meal: meal) {
            context.delete(existing)
        }
        context.insert(MealPlanEntry(date: date, mealType: meal, recipe: recipe))
    }
}

/// Simple recipe chooser presented when filling a meal-plan slot.
struct RecipePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @State private var searchText = ""
    let onPick: (Recipe) -> Void

    private var filtered: [Recipe] {
        searchText.isEmpty ? recipes : recipes.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { recipe in
                Button(recipe.name) {
                    onPick(recipe)
                    dismiss()
                }
            }
            .navigationTitle("Choose a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
