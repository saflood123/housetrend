import SwiftUI
import SwiftData
import UIKit

struct RecipeListView: View {
    @Environment(\.modelContext) private var context
    @Environment(ImportRouter.self) private var importRouter
    @Query(sort: \Recipe.name) private var recipes: [Recipe]
    @Query private var pantry: [PantryItem]
    @State private var searchText = ""
    @State private var showFavoritesOnly = false
    @State private var showCookableOnly = false
    @State private var showingNewRecipe = false
    @State private var showingImport = false
    @State private var selectedTag: String?
    @State private var originIndex = 0

    private var origin: RecipeOrigin { RecipeOrigin.all[originIndex] }

    /// Non-cuisine tags across the recipes, alphabetised, for the filter chips.
    private var allTags: [String] {
        Set(recipes.flatMap(\.tags)).subtracting(RecipeOrigin.cuisineTags).sorted()
    }

    /// Recipe IDs fully covered by the current pantry, computed once per filter
    /// pass only when the "can cook now" toggle is on.
    private var cookableIDs: Set<UUID>? {
        guard showCookableOnly else { return nil }
        let makeable = SuggestionEngine().suggestions(for: recipes, pantry: pantry).filter(\.canMakeNow)
        return Set(makeable.map(\.recipe.id))
    }

    private var filtered: [Recipe] {
        let cookable = cookableIDs
        return recipes.filter { recipe in
            (!showFavoritesOnly || recipe.isFavorite) &&
            (cookable == nil || cookable!.contains(recipe.id)) &&
            (origin.name == nil || recipe.tags.contains(origin.name!)) &&
            (selectedTag == nil || recipe.tags.contains(selectedTag!)) &&
            (searchText.isEmpty || recipe.name.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !allTags.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(allTags, id: \.self) { tag in
                                    Button {
                                        selectedTag = (selectedTag == tag) ? nil : tag
                                    } label: {
                                        Text(tag)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(selectedTag == tag ? .accentColor : .gray)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    }
                }

                ForEach(filtered) { recipe in
                    NavigationLink(value: recipe) {
                        RecipeRow(recipe: recipe)
                    }
                }
                .onDelete(perform: delete)
            }
            .navigationTitle("Recipes")
            .navigationDestination(for: Recipe.self) { RecipeDetailView(recipe: $0) }
            .searchable(text: $searchText, prompt: "Search recipes")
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
                    Button {
                        showCookableOnly.toggle()
                    } label: {
                        Image(systemName: showCookableOnly ? "fork.knife.circle.fill" : "fork.knife.circle")
                    }
                    .accessibilityLabel(showCookableOnly ? "Showing recipes you can cook now" : "Show recipes you can cook now")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFavoritesOnly.toggle()
                    } label: {
                        Image(systemName: showFavoritesOnly ? "heart.fill" : "heart")
                    }
                    .accessibilityLabel(showFavoritesOnly ? "Showing favorites" : "Show favorites only")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showingNewRecipe = true } label: {
                            Label("New recipe", systemImage: "square.and.pencil")
                        }
                        Button { showingImport = true } label: {
                            Label("Import from web", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add recipe")
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView("No recipes", systemImage: "book", description: Text("Try a different filter or add your own."))
                        .allowsHitTesting(false)
                }
            }
            .sheet(isPresented: $showingNewRecipe) {
                RecipeEditorView()
            }
            .sheet(isPresented: $showingImport, onDismiss: { importRouter.pendingImportURL = nil }) {
                RecipeImportView(initialURL: importRouter.pendingImportURL)
            }
            .onChange(of: importRouter.pendingImportURL) { _, newValue in
                if newValue != nil { showingImport = true }
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { context.delete(filtered[index]) }
    }
}

struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        HStack(spacing: 12) {
            if recipe.imageData != nil || recipe.imageURL != nil {
                RecipeImage(recipe: recipe, height: 52, width: 52, cornerRadius: 8)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(recipe.name).font(.headline)
                    if recipe.isGenerated {
                        Image(systemName: "sparkles").foregroundStyle(.purple)
                    }
                    Spacer()
                    if recipe.isFavorite {
                        Image(systemName: "heart.fill").foregroundStyle(.pink)
                    }
                }
                if !recipe.summary.isEmpty {
                    Text(recipe.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if recipe.totalMinutes > 0 {
                    Label("\(recipe.totalMinutes) min", systemImage: "clock")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
