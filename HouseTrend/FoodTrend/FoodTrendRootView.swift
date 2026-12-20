import SwiftUI
import SwiftData

/// Root view for the Food add-on (mirrors HealthSyncRootView / TasksRootView
/// for the other add-ons). Originally FoodTrend's own `ContentView` — renamed
/// to avoid clashing with HouseTrend's own top-level `ContentView`. The Vote
/// tab from the original app isn't included here: it depends on AWS Lambda
/// endpoints that are still placeholders, so it's deferred until those exist.
struct FoodTrendRootView: View {
    @Environment(ImportRouter.self) private var importRouter
    @State private var selection: Tab = .cook

    private enum Tab: Hashable {
        case cook, recipes, plan, shopping
    }

    var body: some View {
        TabView(selection: $selection) {
            SuggestionsView()
                .tabItem { Label("Cook", systemImage: "sparkles") }
                .tag(Tab.cook)

            RecipeListView()
                .tabItem { Label("Recipes", systemImage: "book") }
                .tag(Tab.recipes)

            MealPlanView()
                .tabItem { Label("Plan", systemImage: "calendar") }
                .tag(Tab.plan)

            ShoppingListView()
                .tabItem { Label("Shopping", systemImage: "cart") }
                .tag(Tab.shopping)
        }
        .onChange(of: importRouter.pendingImportURL) { _, newValue in
            if newValue != nil { selection = .recipes }
        }
    }
}

#Preview {
    FoodTrendRootView()
        .environment(ImportRouter())
        .modelContainer(for: [Recipe.self, RecipeIngredient.self, PantryItem.self, MealPlanEntry.self, FoodShoppingItem.self, CustomFood.self], inMemory: true)
}
