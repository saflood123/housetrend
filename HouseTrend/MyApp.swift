import SwiftData
import SwiftUI

// Which part of the app is showing. Residential is the home app; Buy to let and Health are
// add-ons that sit alongside it and are reached from the same mode picker / mode menu.
enum AppMode: String, CaseIterable, Identifiable {
    case residential = "Home"
    case buyToLet = "Buy to let"
    case health = "Health"
    case tasks = "Tasks/Reminders"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .residential: "house.fill"
        case .buyToLet: "building.2.fill"
        case .health: "heart.fill"
        case .tasks: "checkmark.circle.fill"
        }
    }

    // The property-tracking modes map straight onto a PropertyCategory; Health and
    // Tasks have no properties of their own, so they have none.
    var propertyCategory: PropertyCategory? {
        switch self {
        case .residential: .residential
        case .buyToLet: .buyToLet
        case .health, .tasks: nil
        }
    }

    var isAddOn: Bool { self != .residential }

    static let addOns: [AppMode] = allCases.filter(\.isAddOn)
}

@main struct HouseTrendApp: App {
    let modelContainer: ModelContainer
    @State private var accountManager = AccountManager()
    // Receives push device tokens for the Health add-on's social features.
    @UIApplicationDelegateAdaptor private var healthSyncAppDelegate: HealthSyncAppDelegate
    // Persisted so the mode picker only appears once; after that we remember the last choice.
    // Raw values match the old PropertyCategory values, so existing installs keep their mode.
    @AppStorage("selectedPropertyCategoryRawValue") private var selectedModeRawValue: String?

    init() {
        let schema = Schema([Property.self, Company.self, MaintenanceItem.self, AppSettings.self])
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)

        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to create model container: \(error)")
        }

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
                    }
                } else {
                    ModeSelectionView { mode in
                        selectedModeRawValue = mode.rawValue
                    }
                }
            }
            .environment(\.selectedAppMode, selectedMode)
            .environment(accountManager)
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

    var body: some View {
        Menu {
            Picker("Mode", selection: selectedMode) {
                Label(AppMode.residential.rawValue, systemImage: AppMode.residential.systemImage)
                    .tag(AppMode.residential)
            }
            Section("Add-ons") {
                Picker("Add-ons", selection: selectedMode) {
                    ForEach(AppMode.addOns) { mode in
                        Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
                    }
                }
            }
        } label: {
            Label(selectedMode.wrappedValue.rawValue, systemImage: "arrow.left.arrow.right.circle")
        }
    }
}

private struct ModeSelectionView: View {
    let onSelect: (AppMode) -> Void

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

                Text("Add-ons")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)

                ForEach(AppMode.addOns) { mode in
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
