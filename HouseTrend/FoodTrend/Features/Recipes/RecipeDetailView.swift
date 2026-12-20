import SwiftUI
import UIKit

struct RecipeDetailView: View {
    @Bindable var recipe: Recipe
    @State private var showingEditor = false

    var body: some View {
        List {
            if recipe.imageData != nil || recipe.imageURL != nil {
                Section {
                    RecipeImage(recipe: recipe, height: 220)
                        .listRowInsets(EdgeInsets())
                }
            }

            if !recipe.summary.isEmpty {
                Section { Text(recipe.summary) }
            }

            Section("At a glance") {
                LabeledContent("Serves", value: "\(recipe.servings)")
                if recipe.prepMinutes > 0 { LabeledContent("Prep", value: "\(recipe.prepMinutes) min") }
                if recipe.cookMinutes > 0 { LabeledContent("Cook", value: "\(recipe.cookMinutes) min") }
                if !recipe.tags.isEmpty { LabeledContent("Tags", value: recipe.tags.joined(separator: ", ")) }
            }

            Section("Ingredients") {
                ForEach(recipe.ingredients ?? []) { ingredient in
                    Text(ingredient.displayText)
                }
            }

            if !recipe.steps.isEmpty {
                Section("Method") {
                    ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1).").foregroundStyle(.secondary)
                            Text(step)
                        }
                    }
                }
            }
        }
        .navigationTitle(recipe.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    recipe.isFavorite.toggle()
                } label: {
                    Image(systemName: recipe.isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(.pink)
                }
                .accessibilityLabel(recipe.isFavorite ? "Remove favorite" : "Add favorite")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showingEditor = true }
            }
        }
        .sheet(isPresented: $showingEditor) {
            RecipeEditorView(existing: recipe)
        }
    }
}
