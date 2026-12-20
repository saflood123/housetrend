# Handover — HouseTrend

Context for continuing work on another machine. Written 2026-12-20.

## Repo / branch state
- Remote: `https://github.com/saflood123/housetrend.git`
- Branch: `main`, pushed, in sync with origin (HEAD at `bbce692`).
- Working tree was clean except two **untracked, unrelated** directories that
  were already sitting in the repo folder before this session and were
  deliberately left untracked (not mine to commit):
  - `housetrend-dashboard/` — a separate static web dashboard (see its own
    README) that charts health data from the same Supabase project.
  - `site-repo/` — static marketing/support pages (privacy, support, terms).

## What changed this session (newest first)

### 1. Food add-on — imported from the standalone FoodTrend app
Commits `892583d` + `bbce692`. Brought in FoodTrend's working features
(`~/Documents/FoodTrend` on this Mac, repo `github.com/saflood123/FoodTrend`)
as a new HouseTrend add-on, following the same pattern as the Health and Tasks
add-ons (new `AppMode.food` case, reached from the same mode picker).

- New files live under `HouseTrend/HouseTrend/FoodTrend/` — Models, Services,
  Features/{MealPlan,Pantry,Recipes,ShoppingList,Suggestions}, Resources
  (`starter-recipes.json`, 112 seeded recipes).
- Root view is `FoodTrendRootView` (renamed from FoodTrend's own `ContentView`
  to avoid clashing with HouseTrend's existing `ContentView`).
- **Deliberately left out**: the Voting tab and its `AccountManager`/`Keychain`
  (still pointed at placeholder `REPLACE-...` AWS Lambda URLs, non-functional)
  and the ShareExtension target (recipe-URL-from-Safari sharing). Both can be
  added later; see FoodTrend's own `HANDOVER.md` for what they'd need.
- **Renamed to avoid collisions** with existing HouseTrend types:
  `ShoppingItem` → `FoodShoppingItem` (HouseTrend's Tasks module already has
  its own unrelated `ShoppingItem`).
- **FoodModels.swift was rewritten for CloudKit-synced SwiftData**: the
  original FoodTrend app used a plain local-only `ModelContainer`, but
  HouseTrend's container uses `cloudKitDatabase: .automatic`, which has strict
  schema rules FoodTrend's models didn't follow. Fixed: removed all
  `@Attribute(.unique)`, added an explicit inverse relationship
  (`Recipe.mealPlanEntries` ↔ `MealPlanEntry.recipe`), made the to-many
  `Recipe.ingredients` relationship optional (call sites now read
  `recipe.ingredients ?? []`), and every stored property now has an inline
  default value spelled out with the fully-qualified type (e.g.
  `IngredientUnit.piece`, not `.piece` — the `@Model` macro requires this for
  enum defaults; `.now` likewise had to become `Date.now`). This pattern
  mirrors how `Property`/`Company` already do it in `Models.swift`.
- `MyApp.swift`: schema now includes `Recipe`, `RecipeIngredient`,
  `PantryItem`, `MealPlanEntry`, `FoodShoppingItem`, `CustomFood`; added
  `ImportRouter` + `.onOpenURL` (for `foodtrend://import?url=...` deep links)
  and a `.task { SampleData.seedIfNeeded(...) }` call.
- `Info.plist`: added `NSCameraUsageDescription` / `NSPhotoLibraryUsageDescription`
  (Pantry's barcode scanner and fridge-photo features need these) and a
  `foodtrend` URL scheme.
- Verified: builds clean, and launches/runs on a connected physical device
  (no compatible simulator was registered on this Mac — all local simulators
  were below the project's deployment target). Confirmed no crash and no
  CoreData/CloudKit schema errors in the console after the model fixes.
- `scripts/upload_recipe_images.py` (FoodTrend's recipe-image→Supabase-bucket
  migration script) was copied to the HouseTrend repo root too, for reference
  — it's a standalone dev tool, not part of the Xcode target.

### 2. Shopping list synced to Supabase
Commit `c93ee65` (and the gym/reminder changes bundled into the same commit).
- New `app_shopping_list` table in `HouseTrend/HouseTrend/HealthSync/supabase_schema.sql`
  — **run this SQL in the Supabase SQL editor if it hasn't been applied to the
  project yet** (same Supabase project as everything else:
  `jgokrdcduiqdxcnsbcdb.supabase.co`).
- `TasksModule.swift`: shopping items now upsert to that table the same way
  tasks sync to `app_dev_tasks`, but deliberately **do not delete the remote
  row** when a user deletes an item locally (the user asked for this
  specifically — local delete ≠ remote delete, by design, not an oversight).

### 3. One-time reminders + Done/Snooze notification actions
Same commit. Reminders can now be one-time (`oneTimeDate`) as well as weekly
repeating. A single app-wide `AppNotificationDelegate` (activated once in
`MyApp.swift`) handles Done/Snooze actions on the notification banner;
`NotificationManager` no longer self-registers as the delegate (only one
delegate can be set per process).

### 4. Gym session duration always shown
`WeeklyActivityCircles.swift` — the gym session detail sheet's Duration row no
longer hides itself when `durationMin == 0`; it always shows (e.g. "0 min").

## Outstanding / TODO
- **Rotate the Supabase secret key** mentioned in FoodTrend's own
  `HANDOVER.md` — a `sb_secret_…` key was pasted into a Claude Code chat
  transcript during that project's recipe-image migration work. Regenerate it
  in the Supabase dashboard if that hasn't happened yet. Not directly a
  HouseTrend concern, but same Supabase project, worth checking.
- Run the updated `supabase_schema.sql` against Supabase if `app_shopping_list`
  doesn't exist yet (check Table Editor).
- Food add-on's Voting tab + ShareExtension are deferred (see above) — revisit
  once the AWS Lambda endpoints are real, or if recipe-URL sharing from Safari
  becomes wanted.
- No simulator is currently registered on this Mac that meets the project's
  deployment target — testing has been on a connected physical device
  (`stuart's iPhone`). Might be worth adding a matching simulator for faster
  iteration.

## Build / verify
Builds clean via the Xcode project tools (`BuildProject`). Run on a connected
physical device via `RunProject`; check `GetConsoleOutput` with
`oslogSeverity: ["error", "fault"]` after launch to catch SwiftData/CloudKit
schema errors early — they surface as a `fatalError` in `MyApp.swift`'s
`ModelContainer` init, not a compile error.
