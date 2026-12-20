import SwiftUI
import SwiftData

struct SuggestionsView: View {
    @Environment(\.modelContext) private var context
    @Query private var recipes: [Recipe]
    @Query private var pantry: [PantryItem]

    @State private var ai = RecipeAI()
    @State private var generated: GeneratedRecipe?
    @State private var isGenerating = false
    @State private var generationError: String?
    @State private var originIndex = 0

    private let engine = SuggestionEngine()

    private var origin: RecipeOrigin { RecipeOrigin.all[originIndex] }

    private var ranked: [RecipeSuggestion] {
        engine.suggestions(for: recipes, pantry: pantry).filter { suggestion in
            origin.name == nil || suggestion.recipe.tags.contains(origin.name!)
        }
    }

    /// Only recipes fully covered by what's currently in the pantry.
    private var suggestions: [RecipeSuggestion] {
        ranked.filter(\.canMakeNow)
    }

    /// Recipes you can't quite make yet — nearest first — where the pantry
    /// already covers at least one ingredient.
    private var almostThere: [RecipeSuggestion] {
        ranked.filter { !$0.canMakeNow && $0.haveCount > 0 }
    }

    var body: some View {
        NavigationStack {
            List {
                aiSection

                Section("Cook from your pantry") {
                    if pantry.isEmpty {
                        ContentUnavailableView {
                            Label("Your pantry is empty", systemImage: "cabinet")
                        } description: {
                            Text("Add ingredients you have and we'll rank recipes you can make.")
                        } actions: {
                            NavigationLink("Open Pantry") { PantryView() }
                        }
                    } else if suggestions.isEmpty {
                        ContentUnavailableView {
                            Label("Nothing you can make yet", systemImage: "fork.knife")
                        } description: {
                            Text("None of your recipes are fully covered by your pantry. Add a few more ingredients.")
                        }
                    } else {
                        ForEach(suggestions) { suggestion in
                            NavigationLink(value: suggestion.recipe) {
                                SuggestionRow(suggestion: suggestion)
                            }
                        }
                    }
                }

                if !almostThere.isEmpty {
                    Section("Almost there") {
                        ForEach(almostThere) { suggestion in
                            NavigationLink(value: suggestion.recipe) {
                                SuggestionRow(suggestion: suggestion)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Cook")
            .onAppear { ai.refresh() }
            .navigationDestination(for: Recipe.self) { RecipeDetailView(recipe: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Origin", selection: $originIndex) {
                            ForEach(Array(RecipeOrigin.all.enumerated()), id: \.offset) { index, origin in
                                Text("\(origin.flag)  \(origin.name ?? "All")").tag(index)
                            }
                        }
                    } label: {
                        Text(origin.flag).font(.title2)
                    }
                    .accessibilityLabel("Origin: \(origin.name ?? "All")")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { PantryView() } label: { Image(systemName: "cabinet") }
                        .accessibilityLabel("Pantry")
                }
            }
            .sheet(isPresented: Binding(get: { generated != nil }, set: { if !$0 { generated = nil } })) {
                if let generated {
                    GeneratedRecipeSheet(recipe: generated) { save in
                        if save {
                            context.insert(generated.makeRecipe())
                        }
                        self.generated = nil
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var aiSection: some View {
        // Only surface the on-device generation feature when the model is
        // actually ready. When it's unavailable we hide the section entirely
        // rather than showing a "getting ready" message.
        if case .available = ai.availability {
            Section {
                Button {
                    Task { await generate() }
                } label: {
                    HStack {
                        Label("Generate a recipe from my pantry", systemImage: "sparkles")
                        Spacer()
                        if isGenerating { ProgressView() }
                    }
                }
                .disabled(isGenerating || pantry.isEmpty)
                if let generationError {
                    Text(generationError).font(.caption).foregroundStyle(.red)
                }
            } footer: {
                Text("Uses Apple's on-device model — nothing leaves your device.")
            }
        }
    }

    private func generate() async {
        isGenerating = true
        generationError = nil
        defer { isGenerating = false }
        do {
            generated = try await ai.generateRecipe(fromPantry: pantry.map(\.name))
        } catch {
            generationError = "Couldn't generate a recipe. \(error.localizedDescription)"
        }
    }
}

struct SuggestionRow: View {
    let suggestion: RecipeSuggestion

    var body: some View {
        HStack(spacing: 12) {
            if suggestion.recipe.imageData != nil || suggestion.recipe.imageURL != nil {
                RecipeImage(recipe: suggestion.recipe, height: 52, width: 52, cornerRadius: 8)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(suggestion.recipe.name).font(.headline)
                    Spacer()
                    if suggestion.canMakeNow {
                        Text("Ready").font(.caption).padding(.horizontal, 8).padding(.vertical, 2)
                            .background(.green.opacity(0.2), in: Capsule())
                    } else {
                        Text("\(suggestion.haveCount)/\(suggestion.totalCount)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !suggestion.missing.isEmpty {
                    Text("Missing: \(suggestion.missing.joined(separator: ", "))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Preview of an AI-generated recipe with keep/discard actions.
struct GeneratedRecipeSheet: View {
    let recipe: GeneratedRecipe
    let onDismiss: (_ save: Bool) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section { Text(recipe.summary) }
                Section("Ingredients") {
                    ForEach(recipe.ingredients, id: \.self) { Text($0) }
                }
                Section("Method") {
                    ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1).").foregroundStyle(.secondary)
                            Text(step)
                        }
                    }
                }
            }
            .navigationTitle(recipe.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard") { onDismiss(false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onDismiss(true) }
                }
            }
        }
    }
}
