import Combine
import SwiftData
import SwiftUI
import UserNotifications

// MARK: - Tasks add-on
//
// A standalone to-do list module, independent of the Health add-on (which used to
// have its own task list) and of the Residential/Buy to let maintenance items. Reached
// from the same mode picker / mode menu as the other add-ons.

struct UserTask: Identifiable, Codable {
    var id: UUID = UUID()
    var title: String
    var isCompleted: Bool = false
    var createdAt: Date = Date()
    /// When a countdown timer is running for this task. Optional, so decoding
    /// older persisted tasks (saved before timers existed) defaults to nil.
    var timerEndDate: Date? = nil
    /// Free-form grouping label (e.g. "House Maintenance", a property address).
    /// Required going forward — the UI won't let you add a task without one, so
    /// tasks don't quietly pile up unassigned. Still decodes safely to "Other"
    /// for tasks saved before categories were mandatory.
    var category: String

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        timerEndDate: Date? = nil,
        category: String
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.timerEndDate = timerEndDate
        self.category = category
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        timerEndDate = try container.decodeIfPresent(Date.self, forKey: .timerEndDate)
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "Other"
    }
}

struct ShoppingItem: Identifiable, Codable {
    var id: UUID = UUID()
    var name: String
    var isChecked: Bool = false
    var createdAt: Date = Date()
}

@MainActor
final class TasksViewModel: ObservableObject {
    @Published var tasks: [UserTask] = []
    /// Reuses the app's existing `Reminder` model and `TaskNotificationScheduler`
    /// (same weekly-recurring, per-weekday notification scheduling already used by
    /// the Cashflow side's own Reminders feature), just persisted under this
    /// module's own key instead of inside AppSettings.
    @Published var reminders: [Reminder] = []
    /// Synced to Supabase's `app_shopping_list` table, same best-effort pattern as
    /// `tasks` below. A plain flat checklist, no categories.
    @Published var shoppingItems: [ShoppingItem] = []

    /// Set by TasksRootView once it has a (possibly-restored) Supabase session.
    /// Best-effort, silent background sync — if there's no session yet, `save()`
    /// simply no-ops on the Supabase side and local persistence is unaffected.
    weak var supabaseAuth: SupabaseAuthManager?

    private let tasksKey = "standaloneTasks"
    private let remindersKey = "standaloneReminders"
    private let shoppingListKey = "standaloneShoppingList"
    private let migratedFlagKey = "standaloneTasksMigratedFromHealthSync"

    init() {
        load()
        migrateFromHealthSyncIfNeeded()
        NotificationCenter.default.addObserver(
            forName: Self.remindersChangedExternallyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.load()
        }
    }

    // MARK: - External reminder deletion (from a notification's "Done" action)

    static let remindersChangedExternallyNotification = Notification.Name("remindersChangedExternally")
    private static let remindersStorageKey = "standaloneReminders"

    /// Called from AppNotificationDelegate when a one-time reminder's "Done" action is
    /// tapped. Mutates storage directly rather than going through a live TasksViewModel
    /// instance — the delegate is a singleton with no reference to one, since
    /// TasksViewModel is a @StateObject created fresh per TasksRootView, not a
    /// reachable singleton itself. Posts remindersChangedExternallyNotification
    /// afterward so any currently-live instance picks up the change.
    static func deleteOneTimeReminderIfDone(notificationIdentifier: String) {
        guard let uuid = reminderID(fromNotificationIdentifier: notificationIdentifier),
              let data = UserDefaults.standard.data(forKey: remindersStorageKey),
              var reminders = try? JSONDecoder().decode([Reminder].self, from: data),
              let index = reminders.firstIndex(where: { $0.id == uuid }),
              !reminders[index].isRepeating
        else { return }

        let removed = reminders.remove(at: index)
        TaskNotificationScheduler.cancelReminder(for: removed)
        if let encoded = try? JSONEncoder().encode(reminders) {
            UserDefaults.standard.set(encoded, forKey: remindersStorageKey)
        }
        NotificationCenter.default.post(name: remindersChangedExternallyNotification, object: nil)
    }

    /// Notification identifiers are "reminder-<uuid>-<suffix>" (suffix is "once" or a
    /// weekday number) — a UUID's string form is always exactly 36 characters, so it
    /// can be extracted reliably even though it itself contains hyphens.
    private static func reminderID(fromNotificationIdentifier identifier: String) -> UUID? {
        let prefix = "reminder-"
        guard identifier.hasPrefix(prefix) else { return nil }
        let afterPrefix = identifier.dropFirst(prefix.count)
        guard afterPrefix.count >= 36 else { return nil }
        return UUID(uuidString: String(afterPrefix.prefix(36)))
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: tasksKey),
           let decoded = try? JSONDecoder().decode([UserTask].self, from: data) {
            tasks = decoded
        }
        if let data = UserDefaults.standard.data(forKey: remindersKey),
           let decoded = try? JSONDecoder().decode([Reminder].self, from: data) {
            reminders = decoded
        }
        if let data = UserDefaults.standard.data(forKey: shoppingListKey),
           let decoded = try? JSONDecoder().decode([ShoppingItem].self, from: data) {
            shoppingItems = decoded
        }
    }

    // MARK: - Shopping List

    func addShoppingItem(name: String) {
        shoppingItems.append(ShoppingItem(name: name))
        saveShoppingList()
    }

    func toggleShoppingItem(id: UUID) {
        if let idx = shoppingItems.firstIndex(where: { $0.id == id }) {
            shoppingItems[idx].isChecked.toggle()
            saveShoppingList()
        }
    }

    func deleteShoppingItem(id: UUID) {
        shoppingItems.removeAll { $0.id == id }
        saveShoppingList()
    }

    private func saveShoppingList() {
        if let data = try? JSONEncoder().encode(shoppingItems) {
            UserDefaults.standard.set(data, forKey: shoppingListKey)
        }
        autoSyncShoppingListToSupabase()
    }

    /// Same fire-and-forget pattern as `autoSyncToSupabase()` for tasks — no-ops
    /// silently if there's no active Supabase session.
    func autoSyncShoppingListToSupabase() {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        let userId = supabaseAuth.userId
        let accessToken = supabaseAuth.accessToken
        Task {
            _ = await syncShoppingListToSupabase(userId: userId, accessToken: accessToken)
        }
    }

    /// Pushes every local shopping item up to the `app_shopping_list` Supabase
    /// table, mirroring `syncToSupabase(userId:accessToken:)` for tasks.
    func syncShoppingListToSupabase(userId: String, accessToken: String) async -> Bool {
        guard !userId.isEmpty, !shoppingItems.isEmpty else { return false }
        let rows: [[String: Any]] = shoppingItems.map { item in
            [
                "id": item.id.uuidString,
                "user_id": userId,
                "name": item.name,
                "is_checked": item.isChecked,
            ]
        }
        do {
            try await PostgresClient(accessToken: accessToken).upsertMany(
                table: "app_shopping_list",
                onConflict: "id",
                rows: rows
            )
            return true
        } catch {
            return false
        }
    }

    /// Deliberately no Supabase delete here, unlike tasks' `deleteFromSupabase` —
    /// deleting a shopping item locally (e.g. clearing a checked-off item) should
    /// leave its row in `app_shopping_list` alone, not remove it remotely.

    /// One-time pickup of tasks left behind in UserDefaults under the Health add-on's
    /// old per-user key ("tasks_<userId>") from before the Tasks module was split out
    /// into its own standalone app mode.
    private func migrateFromHealthSyncIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: migratedFlagKey) else { return }
        let oldKeys = UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("tasks_") }
        var merged = tasks
        for key in oldKeys {
            if let data = UserDefaults.standard.data(forKey: key),
               let decoded = try? JSONDecoder().decode([UserTask].self, from: data) {
                for task in decoded where !merged.contains(where: { $0.id == task.id }) {
                    merged.append(task)
                }
            }
        }
        if merged.count != tasks.count {
            tasks = merged
            save()
        }
        UserDefaults.standard.set(true, forKey: migratedFlagKey)
    }

    private let migratedMaintenanceFlagKey = "standaloneTasksMigratedFromMaintenance"

    /// One-time pickup of the Cashflow/Buy-to-let side's own SwiftData-backed "Tasks"
    /// board (MaintenanceItem) into this simpler standalone list. Only the fields with
    /// a direct equivalent make the trip — title (with property name folded in for
    /// context), category (from MaintenanceItem.group), and completion state (done vs
    /// not done). Priority and due date have no equivalent here and are dropped; the
    /// originals are untouched, so nothing is lost from the Cashflow/Buy-to-let board.
    func migrateFromMaintenanceIfNeeded(_ items: [MaintenanceItem]) {
        guard !UserDefaults.standard.bool(forKey: migratedMaintenanceFlagKey) else {
            backfillCategoriesFromMaintenance(items)
            return
        }
        var merged = tasks
        for item in items where !merged.contains(where: { $0.id == item.id }) {
            let title = item.propertyName.isEmpty ? item.title : "\(item.title) — \(item.propertyName)"
            merged.append(UserTask(id: item.id, title: title, isCompleted: item.status == .done, category: item.group))
        }
        if merged.count != tasks.count {
            tasks = merged
            save()
        }
        UserDefaults.standard.set(true, forKey: migratedMaintenanceFlagKey)
    }

    /// Fixes up tasks from an earlier version of the migration above (before this
    /// module carried categories), by matching back to their source MaintenanceItem
    /// via the shared id. Safe to call every launch — a no-op once backfilled.
    private func backfillCategoriesFromMaintenance(_ items: [MaintenanceItem]) {
        var changed = false
        for item in items {
            if let idx = tasks.firstIndex(where: { $0.id == item.id }), tasks[idx].category == "Other" {
                tasks[idx].category = item.group
                changed = true
            }
        }
        if changed { save() }
    }

    // MARK: - Reminders

    private let migratedRemindersFlagKey = "standaloneTasksMigratedReminders"

    /// One-time pickup of the Cashflow side's existing AppSettings.reminders into
    /// this module. The originals are left in place (untouched), so the Cashflow
    /// dashboard's own Reminders card keeps working exactly as it did.
    func migrateRemindersIfNeeded(_ existing: [Reminder]) {
        guard !UserDefaults.standard.bool(forKey: migratedRemindersFlagKey) else { return }
        var merged = reminders
        for reminder in existing where !merged.contains(where: { $0.id == reminder.id }) {
            merged.append(reminder)
        }
        if merged.count != reminders.count {
            reminders = merged
            saveReminders()
            for reminder in reminders {
                TaskNotificationScheduler.scheduleReminder(for: reminder)
            }
        }
        UserDefaults.standard.set(true, forKey: migratedRemindersFlagKey)
    }

    func addReminder() {
        reminders.append(Reminder())
        saveReminders()
    }

    func updateReminder(_ reminder: Reminder) {
        guard let idx = reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
        reminders[idx] = reminder
        saveReminders()
        TaskNotificationScheduler.scheduleReminder(for: reminder)
    }

    func deleteReminder(id: UUID) {
        guard let reminder = reminders.first(where: { $0.id == id }) else { return }
        TaskNotificationScheduler.cancelReminder(for: reminder)
        reminders.removeAll { $0.id == id }
        saveReminders()
    }

    private func saveReminders() {
        if let data = try? JSONEncoder().encode(reminders) {
            UserDefaults.standard.set(data, forKey: remindersKey)
        }
    }

    func addTask(title: String, category: String) {
        tasks.append(UserTask(title: title, category: category))
        save()
    }

    func updateCategory(for id: UUID, to category: String) {
        let trimmed = category.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].category = trimmed
        save()
    }

    func toggleTask(id: UUID) {
        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            tasks[idx].isCompleted.toggle()
            if tasks[idx].isCompleted {
                cancelTimer(for: id)
            } else {
                save()
            }
        }
    }

    func deleteTask(id: UUID) {
        cancelTimerNotification(for: id)
        tasks.removeAll { $0.id == id }
        save()
        deleteFromSupabase(id: id)
    }

    /// Upserting the remaining tasks (via save() → autoSyncToSupabase) never removes a
    /// row that's already gone locally, so a deletion needs its own explicit call.
    private func deleteFromSupabase(id: UUID) {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        let accessToken = supabaseAuth.accessToken
        Task {
            try? await PostgresClient(accessToken: accessToken).delete(
                table: "app_dev_tasks",
                filters: ["id=eq.\(id.uuidString)"]
            )
        }
    }

    // MARK: - Timer

    static func notificationIdentifier(for id: UUID) -> String { "task-timer-\(id.uuidString)" }

    func startTimer(for id: UUID, minutes: Int) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }), minutes > 0 else { return }
        let endDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        tasks[idx].timerEndDate = endDate
        save()

        let task = tasks[idx]
        let content = UNMutableNotificationContent()
        content.title = "Timer done"
        content.body = task.title
        content.sound = .default

        let identifier = Self.notificationIdentifier(for: id)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(minutes * 60), repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.add(request)
    }

    /// Clears the timer locally but leaves any already-scheduled notification in
    /// place (used when the timer runs out naturally and the user just dismisses it).
    func clearTimer(for id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[idx].timerEndDate = nil
        save()
    }

    /// Stops a running timer early — clears it locally and cancels the pending notification.
    func cancelTimer(for id: UUID) {
        cancelTimerNotification(for: id)
        clearTimer(for: id)
    }

    private func cancelTimerNotification(for id: UUID) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.notificationIdentifier(for: id)])
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: tasksKey)
        }
        autoSyncToSupabase()
    }

    // MARK: - Supabase Sync

    /// Fire-and-forget sync after every local change, and also called once on
    /// appear (after the session restores) to catch tasks created before this
    /// sync existed or edited while offline. Same "best-effort, silent" pattern
    /// DashboardViewModel already uses for its own Supabase backups. If there's
    /// no session yet (supabaseAuth unset or not signed in), this just no-ops;
    /// local persistence above is unaffected either way.
    func autoSyncToSupabase() {
        guard let supabaseAuth, !supabaseAuth.userId.isEmpty else { return }
        let userId = supabaseAuth.userId
        let accessToken = supabaseAuth.accessToken
        Task {
            _ = await syncToSupabase(userId: userId, accessToken: accessToken)
        }
    }

    /// Pushes every local task up to the `app_dev_tasks` Supabase table — reuses
    /// whatever Supabase session is already active from signing in via the Health
    /// add-on (same shared keychain service), rather than requiring a separate
    /// sign-in flow here. `category` rides along in `description` since UserTask
    /// has no separate free-text description field.
    func syncToSupabase(userId: String, accessToken: String) async -> Bool {
        guard !userId.isEmpty, !tasks.isEmpty else { return false }
        let rows: [[String: Any]] = tasks.map { task in
            [
                "id": task.id.uuidString,
                "user_id": userId,
                "title": task.title,
                "description": task.category,
                "status": task.isCompleted ? "done" : "todo",
            ]
        }
        do {
            try await PostgresClient(accessToken: accessToken).upsertMany(
                table: "app_dev_tasks",
                onConflict: "id",
                rows: rows
            )
            return true
        } catch {
            return false
        }
    }
}

private enum TasksSection: String, CaseIterable {
    case tasks = "Tasks"
    case reminders = "Reminders"
    case shoppingList = "Shopping List"
}

struct TasksRootView: View {
    @StateObject private var viewModel = TasksViewModel()
    @StateObject private var supabaseAuth = SupabaseAuthManager()
    @Query private var maintenanceItems: [MaintenanceItem]
    @Query private var settingsList: [AppSettings]
    @State private var newTaskTitle = ""
    @State private var newTaskCategory = ""
    @State private var timerSheetTask: UserTask? = nil
    @State private var categoryEditTask: UserTask? = nil
    @State private var showCategoryList = false
    @State private var selectedSection: TasksSection = .tasks
    @State private var newShoppingItemName = ""
    @FocusState private var isTextFieldFocused: Bool

    private static let uncategorizedLabel = "Other"
    private static let weekdaySymbols = Calendar.current.shortWeekdaySymbols

    private func categoryLabel(for task: UserTask) -> String {
        let trimmed = task.category.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? Self.uncategorizedLabel : trimmed
    }

    private var categories: [String] {
        let set = Set(viewModel.tasks.map(categoryLabel(for:)))
        return set.sorted { lhs, rhs in
            if lhs == Self.uncategorizedLabel { return false }
            if rhs == Self.uncategorizedLabel { return true }
            return lhs < rhs
        }
    }

    /// Real, user-chosen categories already in use (excludes the synthetic "Other"
    /// fallback label), offered as quick-pick suggestions — typing a new value in
    /// the text field still works for a category that doesn't exist yet.
    private var existingCategories: [String] {
        categories.filter { $0 != Self.uncategorizedLabel }
    }

    private func tasks(in category: String) -> [UserTask] {
        viewModel.tasks
            .filter { categoryLabel(for: $0) == category }
            .sorted { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
                return lhs.createdAt > rhs.createdAt
            }
    }

    private func reminderBinding(at index: Int) -> Binding<Reminder> {
        Binding(
            get: { viewModel.reminders[index] },
            set: { viewModel.updateReminder($0) }
        )
    }

    private func toggleWeekday(_ weekday: Int, at index: Int) {
        var reminder = viewModel.reminders[index]
        if reminder.activeWeekdays.contains(weekday) {
            reminder.activeWeekdays.remove(weekday)
        } else {
            reminder.activeWeekdays.insert(weekday)
        }
        viewModel.updateReminder(reminder)
    }

    /// A one-time reminder "disappears" from the list once its date has passed —
    /// non-destructive (the data stays, just hidden), repeating reminders never match.
    private func isPastOneTime(_ reminder: Reminder) -> Bool {
        !reminder.isRepeating && reminder.oneTimeDate < Calendar.current.startOfDay(for: .now)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Section", selection: $selectedSection) {
                        ForEach(TasksSection.allCases, id: \.self) { section in
                            Text(section.rawValue).tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if selectedSection == .tasks {
                Section {
                    HStack {
                        TextField("Add a task...", text: $newTaskTitle)
                            .textInputAutocapitalization(.sentences)
                            .focused($isTextFieldFocused)
                            .onSubmit { addTask() }
                        Button { addTask() } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.indigo)
                        }
                        .disabled(
                            newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty ||
                            newTaskCategory.trimmingCharacters(in: .whitespaces).isEmpty
                        )
                    }
                    HStack {
                        TextField("Category (required)", text: $newTaskCategory)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if !existingCategories.isEmpty {
                            Button {
                                withAnimation { showCategoryList.toggle() }
                            } label: {
                                Image(systemName: showCategoryList ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.indigo)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if showCategoryList {
                        ForEach(existingCategories, id: \.self) { category in
                            Button {
                                newTaskCategory = category
                                withAnimation { showCategoryList = false }
                            } label: {
                                HStack {
                                    Text(category)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if category == newTaskCategory {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.indigo)
                                    }
                                }
                            }
                        }
                    }
                }

                if viewModel.tasks.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 40))
                                .foregroundStyle(.quaternary)
                            Text("No tasks yet")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                            Text("Type above to add your first task")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else {
                    ForEach(categories, id: \.self) { category in
                        Section(category) {
                            ForEach(tasks(in: category)) { task in
                                taskRow(for: task)
                            }
                        }
                    }
                }
                } // selectedSection == .tasks

                if selectedSection == .reminders {
                Section {
                    if viewModel.reminders.isEmpty {
                        Text("Add a reminder like school run, medication, or picking up the kids.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(viewModel.reminders.enumerated()), id: \.element.id) { index, reminder in
                            if !isPastOneTime(reminder) {
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Title (e.g. School run)", text: reminderBinding(at: index).title)
                                    .font(.subheadline.weight(.semibold))
                                DatePicker("Time", selection: reminderBinding(at: index).time, displayedComponents: .hourAndMinute)
                                Toggle("Repeats", isOn: reminderBinding(at: index).isRepeating)
                                if reminder.isRepeating {
                                    Text("Repeats on — tap a day to turn it on or off")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 6) {
                                        ForEach(1...7, id: \.self) { weekday in
                                            let isOn = reminder.activeWeekdays.contains(weekday)
                                            Button {
                                                toggleWeekday(weekday, at: index)
                                            } label: {
                                                Text(Self.weekdaySymbols[weekday - 1])
                                                    .font(.caption.weight(.bold))
                                                    .frame(width: 32, height: 32)
                                                    .background(isOn ? Color.indigo : Color.clear, in: Circle())
                                                    .overlay(
                                                        Circle().strokeBorder(isOn ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 1.5)
                                                    )
                                                    .foregroundStyle(isOn ? .white : .secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                } else {
                                    DatePicker("Date", selection: reminderBinding(at: index).oneTimeDate, in: Date()..., displayedComponents: .date)
                                    Text("Fires once on that date, then disappears from this list.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Toggle("Enabled", isOn: reminderBinding(at: index).isActive)
                            }
                            .padding(.vertical, 4)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                viewModel.deleteReminder(id: viewModel.reminders[index].id)
                            }
                        }
                    }

                    Button {
                        viewModel.addReminder()
                    } label: {
                        Label("Add reminder", systemImage: "plus")
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("Repeats at the chosen time on every selected day.")
                }
                } // selectedSection == .reminders

                if selectedSection == .shoppingList {
                Section {
                    HStack {
                        TextField("Add an item...", text: $newShoppingItemName)
                            .textInputAutocapitalization(.sentences)
                            .onSubmit { addShoppingItem() }
                        Button { addShoppingItem() } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.indigo)
                        }
                        .disabled(newShoppingItemName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                if viewModel.shoppingItems.isEmpty {
                    Section {
                        Text("Add items to your shopping list.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(viewModel.shoppingItems) { item in
                            HStack(spacing: 10) {
                                Button {
                                    withAnimation { viewModel.toggleShoppingItem(id: item.id) }
                                } label: {
                                    Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(item.isChecked ? .green : .indigo)
                                }
                                .buttonStyle(.plain)

                                Text(item.name)
                                    .foregroundStyle(item.isChecked ? .secondary : .primary)
                                    .strikethrough(item.isChecked)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    viewModel.deleteShoppingItem(id: item.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                } // selectedSection == .shoppingList
            }
            .navigationTitle("Tasks/Reminders")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AppModeMenu()
                }
            }
            .sheet(item: $timerSheetTask) { task in
                TimerDurationSheet(taskTitle: task.title) { minutes in
                    viewModel.startTimer(for: task.id, minutes: minutes)
                }
                .presentationDetents([.medium])
            }
            .sheet(item: $categoryEditTask) { task in
                CategoryEditSheet(taskTitle: task.title, currentCategory: task.category, existingCategories: existingCategories) { newCategory in
                    viewModel.updateCategory(for: task.id, to: newCategory)
                }
                .presentationDetents([.medium])
            }
            .onAppear {
                viewModel.migrateFromMaintenanceIfNeeded(maintenanceItems)
                viewModel.migrateRemindersIfNeeded(settingsList.first?.reminders ?? [])
                viewModel.supabaseAuth = supabaseAuth
            }
            .task {
                await supabaseAuth.restoreSession()
                viewModel.autoSyncToSupabase()
                viewModel.autoSyncShoppingListToSupabase()
            }
        }
    }

    @ViewBuilder
    private func taskRow(for task: UserTask) -> some View {
        HStack(spacing: 10) {
            Button {
                withAnimation { viewModel.toggleTask(id: task.id) }
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? .green : .indigo)
            }
            .buttonStyle(.plain)

            Text(task.title)
                .foregroundStyle(task.isCompleted ? .secondary : .primary)
                .strikethrough(task.isCompleted)

            Spacer()

            if !task.isCompleted {
                taskTimerControl(for: task)
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                categoryEditTask = task
            } label: {
                Label("Category", systemImage: "folder")
            }
            .tint(.indigo)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                viewModel.deleteTask(id: task.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func addTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespaces)
        let category = newTaskCategory.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !category.isEmpty else { return }
        viewModel.addTask(title: trimmed, category: category)
        newTaskTitle = ""
        newTaskCategory = ""
        isTextFieldFocused = true
    }

    private func addShoppingItem() {
        let trimmed = newShoppingItemName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        viewModel.addShoppingItem(name: trimmed)
        newShoppingItemName = ""
    }

    /// Shows a tappable timer icon for a task with no active timer, a live
    /// ticking countdown (tap to cancel early) while one is running, or a
    /// "Done" badge (tap to dismiss) once it's finished.
    @ViewBuilder
    private func taskTimerControl(for task: UserTask) -> some View {
        if let endDate = task.timerEndDate {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = endDate.timeIntervalSince(context.date)
                if remaining > 0 {
                    Button {
                        viewModel.cancelTimer(for: task.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "timer")
                            Text(Self.formattedCountdown(remaining))
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        viewModel.clearTimer(for: task.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bell.fill")
                            Text("Done")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            Button {
                timerSheetTask = task
            } label: {
                Image(systemName: "timer")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    private static func formattedCountdown(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Timer Duration Sheet

// MARK: - Category Edit Sheet

private struct CategoryEditSheet: View {
    let taskTitle: String
    let currentCategory: String
    let existingCategories: [String]
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var categoryText: String

    init(taskTitle: String, currentCategory: String, existingCategories: [String], onSave: @escaping (String) -> Void) {
        self.taskTitle = taskTitle
        self.currentCategory = currentCategory
        self.existingCategories = existingCategories
        self.onSave = onSave
        _categoryText = State(initialValue: currentCategory)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("For \"\(taskTitle)\"") {
                    TextField("Category", text: $categoryText)
                }
                if !existingCategories.isEmpty {
                    Section("Existing categories") {
                        ForEach(existingCategories, id: \.self) { category in
                            Button(category) { categoryText = category }
                                .foregroundStyle(category == categoryText ? Color.indigo : Color.primary)
                        }
                    }
                }
            }
            .navigationTitle("Change Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        onSave(categoryText)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(categoryText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct TimerDurationSheet: View {
    let taskTitle: String
    let onStart: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var customMinutes = 10

    private static let presets = [5, 10, 15, 25, 30, 45, 60]

    var body: some View {
        NavigationStack {
            Form {
                Section("For \"\(taskTitle)\"") {
                    ForEach(Self.presets, id: \.self) { minutes in
                        Button("\(minutes) min") {
                            onStart(minutes)
                            dismiss()
                        }
                    }
                }
                Section("Custom") {
                    Stepper("\(customMinutes) min", value: $customMinutes, in: 1...180)
                    Button {
                        onStart(customMinutes)
                        dismiss()
                    } label: {
                        Text("Start \(customMinutes) min timer")
                            .fontWeight(.semibold)
                    }
                }
            }
            .navigationTitle("Start Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
