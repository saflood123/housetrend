import SwiftData
import SwiftUI

// Which part of the app is showing. Residential is the home app; Buy to let and Health are
// add-ons that sit alongside it and are reached from the same mode picker / mode menu.
enum AppMode: String, CaseIterable, Identifiable {
    case residential = "Home"
    case buyToLet = "Buy to let"
    case health = "Health"
    case tasks = "Tasks/Reminders"
    case food = "Food"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .residential: "house.fill"
        case .buyToLet: "building.2.fill"
        case .health: "heart.fill"
        case .tasks: "checkmark.circle.fill"
        case .food: "fork.knife"
        }
    }

    // The property-tracking modes map straight onto a PropertyCategory; Health,
    // Tasks, and Food have no properties of their own, so they have none.
    var propertyCategory: PropertyCategory? {
        switch self {
        case .residential: .residential
        case .buyToLet: .buyToLet
        case .health, .tasks, .food: nil
        }
    }

    var isAddOn: Bool { self != .residential }

    static let addOns: [AppMode] = allCases.filter(\.isAddOn)

    /// Runs once, before any mode has ever been selected, to default genuinely
    /// fresh installs to Health + Tasks/Reminders (hiding Buy to let) without
    /// touching anyone who's already used the app — "selectedPropertyCategoryRawValue"
    /// already gets set the moment an existing user picks a mode, so its absence
    /// is a reliable "never used before" signal. Deliberately UserDefaults-only;
    /// no SwiftData/Property/Company data is read or touched.
    static func applyNewUserAddOnDefaultIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "selectedPropertyCategoryRawValue") == nil,
              defaults.object(forKey: "disabledAddOnModes") == nil
        else { return }
        defaults.set(AppMode.buyToLet.rawValue, forKey: "disabledAddOnModes")
    }

    /// Add-ons the user hasn't hidden via "Manage Add-ons" — Home is never
    /// included here since it's always available regardless of this setting.
    static func enabledAddOns(disabledRaw: String) -> [AppMode] {
        let disabled = Set(disabledRaw.split(separator: ",").map(String.init))
        return addOns.filter { !disabled.contains($0.rawValue) }
    }
}

@main struct HouseTrendApp: App {
    let modelContainer: ModelContainer
    @State private var accountManager = AccountManager()
    // Routes a shared/deep-linked recipe URL into the Food add-on's Recipes tab.
    @State private var importRouter = ImportRouter()
    // Receives push device tokens for the Health add-on's social features.
    @UIApplicationDelegateAdaptor private var healthSyncAppDelegate: HealthSyncAppDelegate
    // Persisted so the mode picker only appears once; after that we remember the last choice.
    // Raw values match the old PropertyCategory values, so existing installs keep their mode.
    @AppStorage("selectedPropertyCategoryRawValue") private var selectedModeRawValue: String?

    init() {
        let schema = Schema([
            Property.self, Company.self, MaintenanceItem.self, AppSettings.self,
            Recipe.self, RecipeIngredient.self, PantryItem.self, MealPlanEntry.self,
            FoodShoppingItem.self, CustomFood.self,
        ])
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)

        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to create model container: \(error)")
        }

        AppMode.applyNewUserAddOnDefaultIfNeeded()

        AppNotificationDelegate.shared.activate()
        TaskNotificationScheduler.registerNotificationCategories()

        let context = ModelContext(modelContainer)
        LegacyMigration.migrateIfNeeded(context: context)
        CategoryMigration.migrateIfNeeded(context: context)
        MaintenanceGroupMigration.migrateIfNeeded(context: context)
        InsuranceCategoryMigration.migrateIfNeeded(context: context)

        if (try? context.fetchCount(FetchDescriptor<Property>())) == 0 {
            Property.insertSampleProperties(into: context)
        }
        if (try? context.fetchCount(FetchDescriptor<MaintenanceItem>())) == 0 {
            MaintenanceItem.insertSampleItems(into: context)
        }
        if (try? context.fetchCount(FetchDescriptor<AppSettings>())) == 0 {
            context.insert(AppSettings())
        }

        let allProperties = (try? context.fetch(FetchDescriptor<Property>())) ?? []
        RecurringTransactionGenerator.generateDueTransactions(in: allProperties)

        try? context.save()

        TaskNotificationScheduler.requestAuthorizationIfNeeded()
        if let allTasks = try? context.fetch(FetchDescriptor<MaintenanceItem>()) {
            for task in allTasks {
                TaskNotificationScheduler.scheduleReminder(for: task)
            }
        }
        if let settings = try? context.fetch(FetchDescriptor<AppSettings>()).first {
            for policy in settings.insurancePolicies {
                TaskNotificationScheduler.scheduleReminder(for: policy)
            }
            for reminder in settings.reminders {
                TaskNotificationScheduler.scheduleReminder(for: reminder)
            }
        }
    }

    private var selectedMode: Binding<AppMode> {
        Binding(
            get: { selectedModeRawValue.flatMap(AppMode.init(rawValue:)) ?? .residential },
            set: { selectedModeRawValue = $0.rawValue }
        )
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let mode = selectedModeRawValue.flatMap(AppMode.init(rawValue:)) {
                    switch mode {
                    case .residential, .buyToLet:
                        ContentView(selectedMode: selectedMode)
                            .environment(\.selectedPropertyCategory, mode.propertyCategory ?? .residential)
                    case .health:
                        HealthSyncRootView()
                    case .tasks:
                        TasksRootView()
                    case .food:
                        FoodTrendRootView()
                    }
                } else {
                    ModeSelectionView { mode in
                        selectedModeRawValue = mode.rawValue
                    }
                }
            }
            .environment(\.selectedAppMode, selectedMode)
            .environment(accountManager)
            .environment(importRouter)
            .onOpenURL { importRouter.handle($0) }
            .task {
                SampleData.seedIfNeeded(modelContainer.mainContext)
            }
        }
        .modelContainer(modelContainer)
    }
}

private struct SelectedPropertyCategoryKey: EnvironmentKey {
    static let defaultValue: PropertyCategory = .residential
}

private struct SelectedAppModeKey: EnvironmentKey {
    static let defaultValue: Binding<AppMode> = .constant(.residential)
}

extension EnvironmentValues {
    var selectedPropertyCategory: PropertyCategory {
        get { self[SelectedPropertyCategoryKey.self] }
        set { self[SelectedPropertyCategoryKey.self] = newValue }
    }

    // Lets any screen — including the Health add-on's own views — switch mode without
    // threading a binding through every layer.
    var selectedAppMode: Binding<AppMode> {
        get { self[SelectedAppModeKey.self] }
        set { self[SelectedAppModeKey.self] = newValue }
    }
}

// Toolbar menu for switching between the home app and its add-ons. Shared by the
// Residential/Buy to let overview and the Health add-on's screens.
struct AppModeMenu: View {
    @Environment(\.selectedAppMode) private var selectedMode
    // Default stays "" (nothing hidden) here — new installs get Buy to let
    // hidden via NewUserDefaultsMigration.migrateIfNeeded() instead, which can
    // tell a genuinely fresh install apart from an existing user who just
    // hasn't opened Manage Add-ons yet (this property wrapper's own default
    // value can't tell the difference).
    @AppStorage("disabledAddOnModes") private var disabledAddOnModesRaw: String = ""
    @State private var showManageAddOns = false

    private var visibleAddOns: [AppMode] {
        AppMode.enabledAddOns(disabledRaw: disabledAddOnModesRaw)
    }

    var body: some View {
        Menu {
            Picker("Mode", selection: selectedMode) {
                Label(AppMode.residential.rawValue, systemImage: AppMode.residential.systemImage)
                    .tag(AppMode.residential)
            }
            if !visibleAddOns.isEmpty {
                Section("Add-ons") {
                    Picker("Add-ons", selection: selectedMode) {
                        ForEach(visibleAddOns) { mode in
                            Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                }
            }
            Button {
                showManageAddOns = true
            } label: {
                Label("Manage Add-ons...", systemImage: "slider.horizontal.3")
            }
        } label: {
            Label(selectedMode.wrappedValue.rawValue, systemImage: "arrow.left.arrow.right.circle")
        }
        .sheet(isPresented: $showManageAddOns) {
            ManageAddOnsSheet()
        }
    }
}

// MARK: - Manage Add-ons Sheet

private struct ManageAddOnsSheet: View {
    // Default stays "" (nothing hidden) here — new installs get Buy to let
    // hidden via NewUserDefaultsMigration.migrateIfNeeded() instead, which can
    // tell a genuinely fresh install apart from an existing user who just
    // hasn't opened Manage Add-ons yet (this property wrapper's own default
    // value can't tell the difference).
    @AppStorage("disabledAddOnModes") private var disabledAddOnModesRaw: String = ""
    @Environment(\.dismiss) private var dismiss

    private var disabledSet: Set<String> {
        Set(disabledAddOnModesRaw.split(separator: ",").map(String.init))
    }

    private func isEnabled(_ mode: AppMode) -> Bool {
        !disabledSet.contains(mode.rawValue)
    }

    private func setEnabled(_ mode: AppMode, _ enabled: Bool) {
        var set = disabledSet
        if enabled { set.remove(mode.rawValue) } else { set.insert(mode.rawValue) }
        disabledAddOnModesRaw = set.sorted().joined(separator: ",")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(AppMode.addOns) { mode in
                        Toggle(isOn: Binding(
                            get: { isEnabled(mode) },
                            set: { setEnabled(mode, $0) }
                        )) {
                            Label(mode.rawValue, systemImage: mode.systemImage)
                        }
                    }
                } footer: {
                    Text("Hide add-ons you don't use from the mode switcher. Home always stays available.")
                }
            }
            .navigationTitle("Manage Add-ons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct ModeSelectionView: View {
    let onSelect: (AppMode) -> Void
    // Default stays "" (nothing hidden) here — new installs get Buy to let
    // hidden via NewUserDefaultsMigration.migrateIfNeeded() instead, which can
    // tell a genuinely fresh install apart from an existing user who just
    // hasn't opened Manage Add-ons yet (this property wrapper's own default
    // value can't tell the difference).
    @AppStorage("disabledAddOnModes") private var disabledAddOnModesRaw: String = ""

    private var visibleAddOns: [AppMode] {
        AppMode.enabledAddOns(disabledRaw: disabledAddOnModesRaw)
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 8) {
                Image(systemName: "building.2.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.indigo)
                Text("HouseTrend")
                    .font(.largeTitle.weight(.bold))
                Text("What would you like to view?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                Button {
                    onSelect(.residential)
                } label: {
                    Label(AppMode.residential.rawValue, systemImage: AppMode.residential.systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if !visibleAddOns.isEmpty {
                    Text("Add-ons")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }

                ForEach(visibleAddOns) { mode in
                    Button {
                        onSelect(mode)
                    } label: {
                        Label(mode.rawValue, systemImage: mode.systemImage)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: 320)

            Spacer()
        }
        .padding()
    }
}
