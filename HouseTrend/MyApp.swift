import SwiftData
import SwiftUI

@main struct HouseTrendApp: App {
    let modelContainer: ModelContainer
    @State private var accountManager = AccountManager()
    // Persisted so the mode picker only appears once; after that we remember the last choice.
    @AppStorage("selectedPropertyCategoryRawValue") private var selectedCategoryRawValue: String?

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

    var body: some Scene {
        WindowGroup {
            Group {
                if let selectedCategory = selectedCategoryRawValue.flatMap(PropertyCategory.init(rawValue:)) {
                    ContentView(selectedCategory: Binding(
                        get: { selectedCategory },
                        set: { selectedCategoryRawValue = $0.rawValue }
                    ))
                    .environment(\.selectedPropertyCategory, selectedCategory)
                } else {
                    ModeSelectionView { category in
                        selectedCategoryRawValue = category.rawValue
                    }
                }
            }
            .environment(accountManager)
        }
        .modelContainer(modelContainer)
    }
}

private struct SelectedPropertyCategoryKey: EnvironmentKey {
    static let defaultValue: PropertyCategory = .residential
}

extension EnvironmentValues {
    var selectedPropertyCategory: PropertyCategory {
        get { self[SelectedPropertyCategoryKey.self] }
        set { self[SelectedPropertyCategoryKey.self] = newValue }
    }
}

private struct ModeSelectionView: View {
    let onSelect: (PropertyCategory) -> Void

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
                    Label("Residential", systemImage: "house.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    onSelect(.buyToLet)
                } label: {
                    Label("Buy to let", systemImage: "building.2.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .frame(maxWidth: 320)

            Spacer()
        }
        .padding()
    }
}
