import AuthenticationServices
import Charts
import Foundation
import PDFKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

private enum AppTab: Hashable {
    case overview, properties, maintenance, profile
}

struct ContentView: View {
    @Binding var selectedMode: AppMode
    @State private var showingAddProperty = false
    @State private var selectedTab = AppTab.overview

    // Only the property-tracking modes show this view; the Health add-on has its own root.
    private var selectedCategory: PropertyCategory {
        selectedMode.propertyCategory ?? .residential
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView(selectedTab: $selectedTab, selectedMode: $selectedMode)
                .tabItem {
                    Label("Overview", systemImage: "square.grid.2x2.fill")
                }
                .tag(AppTab.overview)

            // Home (Residential) is kept deliberately simple — just Overview and
            // Profile. Buy to let keeps Properties and Maintenance; the general
            // "Tasks" board was dropped in favor of the standalone Tasks/Reminders
            // module, reachable from the mode menu.
            if selectedCategory == .buyToLet {
                PropertiesView(showingAddProperty: $showingAddProperty)
                    .tabItem {
                        Label("Properties", systemImage: "building.2.fill")
                    }
                    .tag(AppTab.properties)

                MaintenanceView(navigationTitle: "Maintenance", fixedGroup: "House Maintenance")
                    .tabItem {
                        Label("Maintenance", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .tag(AppTab.maintenance)
            }

            ProfileView()
                .tabItem {
                    Label("Profile", systemImage: "person.crop.circle")
                }
                .tag(AppTab.profile)
        }
        .tint(.indigo)
        .sheet(isPresented: $showingAddProperty) {
            AddPropertyView(category: selectedCategory)
        }
    }
}

private struct DashboardView: View {
    @Binding var selectedTab: AppTab
    @Binding var selectedMode: AppMode
    @Query private var properties: [Property]
    @Query private var settingsList: [AppSettings]

    private var selectedCategory: PropertyCategory {
        selectedMode.propertyCategory ?? .residential
    }

    private var filteredProperties: [Property] {
        properties.filter { $0.category == selectedCategory }
    }

    private var hasAnyMortgage: Bool {
        filteredProperties.contains { $0.hasMortgage }
    }

    private var profileName: String {
        settingsList.first?.companyName ?? "Your company"
    }

    // Home (Residential/Cashflow) shows a fixed "Home" title on Overview; Buy to let
    // keeps showing the company name as it always has.
    private var navTitle: String {
        selectedCategory == .buyToLet ? profileName : "Home"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if selectedCategory == .buyToLet {
                        NavigationLink {
                            PortfolioAssetsBreakdownView(properties: filteredProperties)
                        } label: {
                            PortfolioAssetsCard(properties: filteredProperties)
                        }
                        .buttonStyle(.plain)

                        FinancialReviewCard(properties: filteredProperties)
                    }

                    if hasAnyMortgage {
                        MortgageRateComparisonCard(properties: filteredProperties)

                        MortgageExpiryCard(properties: filteredProperties)
                    }

                    CashFlowStatementCard(properties: filteredProperties)

                    if let settings = settingsList.first {
                        NavigationLink {
                            InsurancesListView(settings: settings, category: selectedCategory)
                        } label: {
                            InsurancesCard(settings: settings, category: selectedCategory)
                        }
                        .buttonStyle(.plain)

                        if selectedCategory == .residential, let homeProperty = filteredProperties.first {
                            NavigationLink {
                                MeterReadingsListView(property: homeProperty)
                            } label: {
                                MeterReadingsCard(property: homeProperty)
                            }
                            .buttonStyle(.plain)
                        }
                    }


                    if selectedCategory == .buyToLet {
                        LoanToValueCard(properties: filteredProperties)

                        PropertiesSummaryCard(properties: filteredProperties) {
                            selectedTab = .properties
                        }
                    }
                }
                .padding()
            }
            .background(Color.secondary.opacity(0.08))
            .navigationTitle(selectedCategory == .buyToLet ? "" : navTitle)
            .navigationBarTitleDisplayMode(selectedCategory == .buyToLet ? .inline : .automatic)
            .toolbar {
                if selectedCategory == .buyToLet, let settings = settingsList.first {
                    ToolbarItem(placement: .principal) {
                        TextField("Company name", text: Bindable(settings).companyName)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    AppModeMenu()
                }
            }
        }
    }

}

private struct PropertiesView: View {
    @Binding var showingAddProperty: Bool
    @Environment(\.selectedPropertyCategory) private var selectedCategory
    @Environment(\.modelContext) private var modelContext
    @Query private var properties: [Property]
    @Query private var companies: [Company]
    @State private var showingImportStatement = false

    private static let ungroupedID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    private struct CompanyGroup: Identifiable {
        let id: UUID
        let name: String
        let properties: [Property]
    }

    private var filteredProperties: [Property] {
        properties.filter { $0.category == selectedCategory }
    }

    private var companyGroups: [CompanyGroup] {
        Dictionary(grouping: filteredProperties) { $0.company?.id }
            .map { companyID, propertiesInGroup in
                if let companyID, let company = companies.first(where: { $0.id == companyID }) {
                    return CompanyGroup(
                        id: companyID,
                        name: company.name.isEmpty ? "Unnamed company" : company.name,
                        properties: propertiesInGroup
                    )
                } else {
                    return CompanyGroup(id: Self.ungroupedID, name: "Ungrouped", properties: propertiesInGroup)
                }
            }
            .sorted { $0.name < $1.name }
    }

    private func country(for property: Property) -> String {
        property.country.isEmpty ? "Unspecified" : property.country
    }

    private func city(for property: Property) -> String {
        property.city.isEmpty ? "Unspecified" : property.city
    }

    private var countries: [String] {
        Set(filteredProperties.map(country(for:))).sorted()
    }

    private func cities(in country: String) -> [String] {
        let citiesInCountry = filteredProperties
            .filter { self.country(for: $0) == country }
            .map(city(for:))
        return Set(citiesInCountry).sorted()
    }

    private func matchingProperties(country: String, city: String) -> [Property] {
        filteredProperties.filter {
            self.country(for: $0) == country && self.city(for: $0) == city
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if selectedCategory == .buyToLet {
                    List {
                        ForEach(companyGroups) { group in
                            NavigationLink {
                                CompanyPropertiesListView(
                                    title: group.name,
                                    category: selectedCategory,
                                    companyID: group.id == Self.ungroupedID ? nil : group.id
                                )
                            } label: {
                                LabeledContent(group.name, value: "\(group.properties.count)")
                            }
                        }
                        .onDelete(perform: deleteCompanyGroups)
                    }
                } else {
                    List {
                        ForEach(countries, id: \.self) { country in
                            Section(country) {
                                ForEach(cities(in: country), id: \.self) { city in
                                    Text(city)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.secondary)

                                    ForEach(matchingProperties(country: country, city: city)) { property in
                                        NavigationLink {
                                            EditablePropertyDetailView(property: property)
                                        } label: {
                                            HomePropertyRow(property: property)
                                        }
                                    }
                                    .onDelete { offsets in
                                        deleteProperties(at: offsets, country: country, city: city)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Properties")
            .toolbar {
                ToolbarItem {
                    Menu {
                        Button {
                            showingAddProperty = true
                        } label: {
                            Label("Add property", systemImage: "plus")
                        }
                        Button {
                            showingImportStatement = true
                        } label: {
                            Label("Import bank statement", systemImage: "doc.text.magnifyingglass")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .sheet(isPresented: $showingImportStatement) {
            ImportStatementView()
        }
    }

    private func deleteCompanyGroups(at offsets: IndexSet) {
        for index in offsets {
            let group = companyGroups[index]
            guard group.id != Self.ungroupedID,
                  let company = companies.first(where: { $0.id == group.id }) else { continue }
            modelContext.delete(company)
        }
    }

    private func deleteProperties(at offsets: IndexSet, country: String, city: String) {
        let matches = matchingProperties(country: country, city: city)
        for index in offsets {
            modelContext.delete(matches[index])
        }
    }
}

private struct CompanyPropertiesListView: View {
    let title: String
    let category: PropertyCategory
    let companyID: UUID?

    @Environment(\.modelContext) private var modelContext
    @Query private var allProperties: [Property]

    private var properties: [Property] {
        allProperties.filter { $0.category == category && $0.company?.id == companyID }
    }

    private func country(for property: Property) -> String {
        property.country.isEmpty ? "Unspecified" : property.country
    }

    private func city(for property: Property) -> String {
        property.city.isEmpty ? "Unspecified" : property.city
    }

    private var countries: [String] {
        Set(properties.map(country(for:))).sorted()
    }

    private func cities(in country: String) -> [String] {
        let citiesInCountry = properties
            .filter { self.country(for: $0) == country }
            .map(city(for:))
        return Set(citiesInCountry).sorted()
    }

    private func matchingProperties(country: String, city: String) -> [Property] {
        properties.filter {
            self.country(for: $0) == country && self.city(for: $0) == city
        }
    }

    var body: some View {
        List {
            ForEach(countries, id: \.self) { country in
                Section(country) {
                    ForEach(cities(in: country), id: \.self) { city in
                        Text(city)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ForEach(matchingProperties(country: country, city: city)) { property in
                            NavigationLink {
                                EditablePropertyDetailView(property: property)
                            } label: {
                                HomePropertyRow(property: property)
                            }
                        }
                        .onDelete { offsets in
                            deleteProperties(at: offsets, country: country, city: city)
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
    }

    private func deleteProperties(at offsets: IndexSet, country: String, city: String) {
        let matches = matchingProperties(country: country, city: city)
        for index in offsets {
            modelContext.delete(matches[index])
        }
    }
}

private struct ProfileView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AccountManager.self) private var accountManager
    @Environment(\.selectedPropertyCategory) private var selectedCategory
    @Query private var settingsList: [AppSettings]
    @Query private var properties: [Property]

    private var filteredProperties: [Property] {
        properties.filter { $0.category == selectedCategory }
    }

    private var profileTitle: String {
        accountManager.displayName ?? "Profile"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Company details") {
                    if let settings = settingsList.first {
                        TextField("Company name", text: Bindable(settings).companyName)
                            .textContentType(.organizationName)
                    }
                }

                Section("Account") {
                    if accountManager.isSignedIn {
                        LabeledContent("Signed in as", value: accountManager.displayName ?? "Apple ID")
                        Button("Sign out", role: .destructive) {
                            accountManager.signOut()
                        }
                    } else {
                        SignInWithAppleButton(.signIn) { request in
                            request.requestedScopes = [.fullName]
                        } onCompletion: { result in
                            accountManager.handle(result: result)
                        }
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 44)
                    }

                    Text("Your properties sync privately to your iCloud account across your devices. Signing in with Apple just shows your name here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    ForEach(filteredProperties) { property in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(property.address)
                                .font(.body.weight(.semibold))
                            TextField("Property nickname", text: Bindable(property).nickname)
                                .textContentType(.nickname)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Property nicknames")
                } footer: {
                    Text("Use a short label, such as “City flat” or “Family home”, to make properties easy to spot.")
                }
            }
            .navigationTitle(profileTitle)
        }
    }
}

private struct MaintenanceView: View {
    let navigationTitle: String
    // When set, this view jumps straight to that group's board (e.g. the Maintenance tab
    // locked to "House Maintenance") instead of showing the group list first.
    let fixedGroup: String?

    init(navigationTitle: String = "Tasks", fixedGroup: String? = nil) {
        self.navigationTitle = navigationTitle
        self.fixedGroup = fixedGroup
    }

    @Environment(\.modelContext) private var modelContext
    @Query private var items: [MaintenanceItem]
    @State private var showingAddItem = false

    private var groups: [String] {
        Set(items.map(\.group)).sorted()
    }

    private func items(in group: String) -> [MaintenanceItem] {
        items.filter { $0.group == group }.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let fixedGroup {
                    MaintenanceBoardView(title: navigationTitle, group: fixedGroup)
                } else {
                    List {
                        if groups.isEmpty {
                            Text("No tasks yet. Add one to get started.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(groups, id: \.self) { group in
                                Section(group) {
                                    ForEach(items(in: group)) { item in
                                        NavigationLink {
                                            MaintenanceItemDetailView(item: item)
                                        } label: {
                                            MaintenanceTaskRow(item: item)
                                        }
                                    }
                                    .onDelete { offsets in
                                        let matches = items(in: group)
                                        for index in offsets {
                                            TaskNotificationScheduler.cancelReminder(for: matches[index])
                                            modelContext.delete(matches[index])
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle(navigationTitle)
                    .toolbar {
                        ToolbarItem {
                            Button {
                                showingAddItem = true
                            } label: {
                                Label("Add task", systemImage: "plus")
                            }
                        }
                    }
                    .sheet(isPresented: $showingAddItem) {
                        AddMaintenanceItemView()
                    }
                }
            }
        }
    }
}

private struct MaintenanceBoardView: View {
    let title: String
    let group: String
    @Environment(\.modelContext) private var modelContext
    @Query private var allItems: [MaintenanceItem]
    @State private var showingAddItem = false

    private var items: [MaintenanceItem] {
        allItems.filter { $0.group == group }
    }

    private func items(for status: MaintenanceItem.Status) -> [MaintenanceItem] {
        items.filter { $0.status == status }.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    var body: some View {
        List {
            ForEach(MaintenanceItem.Status.allCases, id: \.self) { status in
                Section(status.rawValue) {
                    let statusItems = items(for: status)
                    if statusItems.isEmpty {
                        Text("No tasks")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(statusItems) { item in
                            NavigationLink {
                                MaintenanceItemDetailView(item: item)
                            } label: {
                                MaintenanceTaskRow(item: item)
                            }
                        }
                        .onDelete { offsets in
                            let matches = items(for: status)
                            for index in offsets {
                                TaskNotificationScheduler.cancelReminder(for: matches[index])
                                modelContext.delete(matches[index])
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem {
                Button {
                    showingAddItem = true
                } label: {
                    Label("Add task", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddItem) {
            AddMaintenanceItemView(defaultGroup: group)
        }
    }
}

private struct MaintenanceTaskRow: View {
    let item: MaintenanceItem

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: item.priority.symbol)
                .font(.title3)
                .foregroundStyle(item.priority.color)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.ticketID)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(item.title)
                        .font(.body.weight(.semibold))
                }
                HStack(spacing: 4) {
                    Text(item.group)
                    if !item.propertyName.isEmpty {
                        Text("· \(item.propertyName)")
                    }
                    if let dueDate = item.dueDate {
                        Text("· Due \(dueDate.formatted(date: .abbreviated, time: .omitted))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text(item.priority.rawValue)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(item.priority.color)
                Text(item.status.rawValue)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct MaintenanceItemDetailView: View {
    @Bindable var item: MaintenanceItem
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingDeleteConfirmation = false

    var body: some View {
        List {
            Section {
                LabeledContent("Ticket", value: item.ticketID)
                TextField("Title", text: $item.title)
                TextField("Group", text: $item.group)
                TextField("Property (optional)", text: $item.propertyName)

                Toggle("Has due date", isOn: Binding(
                    get: { item.dueDate != nil },
                    set: { hasDueDate in
                        item.dueDate = hasDueDate ? .now : nil
                    }
                ))

                if let dueDate = item.dueDate {
                    DatePicker(
                        "Due date",
                        selection: Binding(
                            get: { dueDate },
                            set: { item.dueDate = $0 }
                        ),
                        displayedComponents: .date
                    )
                }
            }

            Section("Status") {
                Picker("Status", selection: $item.status) {
                    ForEach(MaintenanceItem.Status.allCases, id: \.self) { status in
                        Text(status.rawValue).tag(status)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Priority") {
                Picker("Priority", selection: $item.priority) {
                    ForEach(MaintenanceItem.Priority.allCases, id: \.self) { priority in
                        Text(priority.rawValue).tag(priority)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Description") {
                TextField("Add more detail about this task", text: $item.details, axis: .vertical)
                    .lineLimit(4...8)
            }

            Section {
                Button("Delete task", role: .destructive) {
                    showingDeleteConfirmation = true
                }
            }
        }
        .navigationTitle(item.ticketID)
        .onAppear {
            TaskNotificationScheduler.scheduleReminder(for: item)
        }
        .onChange(of: item.dueDate) {
            TaskNotificationScheduler.scheduleReminder(for: item)
        }
        .onChange(of: item.status) {
            TaskNotificationScheduler.scheduleReminder(for: item)
        }
        .confirmationDialog(
            "Delete this task?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                TaskNotificationScheduler.cancelReminder(for: item)
                modelContext.delete(item)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }
}

private struct AddMaintenanceItemView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var items: [MaintenanceItem]

    @State private var title = ""
    @State private var group: String
    @State private var propertyName = ""
    @State private var details = ""
    @State private var hasDueDate = true
    @State private var dueDate = Date.now
    @State private var priority: MaintenanceItem.Priority = .planned

    init(defaultGroup: String = "") {
        _group = State(initialValue: defaultGroup)
    }

    private var existingGroups: [String] {
        Set(items.map(\.group)).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Task") {
                    TextField("Title", text: $title)
                    Toggle("Has due date", isOn: $hasDueDate)
                    if hasDueDate {
                        DatePicker("Due date", selection: $dueDate, displayedComponents: .date)
                    }
                    Picker("Priority", selection: $priority) {
                        ForEach(MaintenanceItem.Priority.allCases, id: \.self) { priority in
                            Text(priority.rawValue).tag(priority)
                        }
                    }
                }

                Section {
                    TextField("e.g. Personal, House, Holidays", text: $group)
                    if !existingGroups.isEmpty {
                        Picker("Existing groups", selection: $group) {
                            Text("New group").tag("")
                            ForEach(existingGroups, id: \.self) { existingGroup in
                                Text(existingGroup).tag(existingGroup)
                            }
                        }
                    }
                } header: {
                    Text("Group")
                }

                Section("Property (optional)") {
                    TextField("Property", text: $propertyName)
                }

                Section("Description") {
                    TextField("Add more detail about this task", text: $details, axis: .vertical)
                        .lineLimit(4...8)
                }
            }
            .navigationTitle("New Task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let nextTicketNumber = (items.map(\.ticketNumber).max() ?? 0) + 1
                        let item = MaintenanceItem(
                            ticketNumber: nextTicketNumber,
                            title: title.isEmpty ? "New task" : title,
                            details: details,
                            group: group.isEmpty ? "Uncategorized" : group,
                            propertyName: propertyName,
                            dueDate: hasDueDate ? dueDate : nil,
                            priority: priority
                        )
                        modelContext.insert(item)
                        try? modelContext.save()
                        TaskNotificationScheduler.scheduleReminder(for: item)
                        dismiss()
                    }
                    .disabled(title.isEmpty)
                }
            }
        }
    }
}

private struct EditablePropertyDetailView: View {
    private static let propertyTypes = [
        "House",
        "Detached house",
        "Semi-detached house",
        "Terraced house",
        "Flat",
        "Apartment",
        "Maisonette",
        "Bungalow",
        "Cottage",
        "HMO",
        "Commercial property"
    ]

    @Bindable var property: Property
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allProperties: [Property]
    @Query private var companies: [Company]
    @State private var isEditing = true
    @State private var importingTenantID: Tenant.ID?
    @State private var importError: String?
    @State private var showingAddCompany = false
    @State private var newCompanyName = ""
    @State private var mortgageBalanceText = ""
    @State private var showingDeleteConfirmation = false
    @FocusState private var isMortgageBalanceFocused: Bool

    private var companyBinding: Binding<Company?> {
        Binding(
            get: { property.company },
            set: { property.company = $0 }
        )
    }

    private var isMainResidenceBinding: Binding<Bool> {
        Binding(
            get: { property.isMainResidence },
            set: { newValue in
                if newValue {
                    for other in allProperties where other.id != property.id {
                        other.isMainResidence = false
                    }
                }
                property.isMainResidence = newValue
            }
        )
    }

    private var grossProfit: Double {
        property.monthlyRentAmount - property.monthlyMortgageCost
    }

    private var monthlyProfit: Double {
        grossProfit - property.monthlyExpensesTotal
    }

    // Yearly rent isn't part of the monthly figures above, so it's added back in here
    // to keep the full-year total complete.
    private var annualProfit: Double {
        monthlyProfit * 12 + property.yearlyRentAmount
    }

    private var mortgageToRentRatio: Double? {
        guard property.monthlyRentAmount > 0 else { return nil }
        return property.monthlyMortgageCost / property.monthlyRentAmount
    }

    private var grossYield: Double? {
        guard property.marketValue > 0 else { return nil }
        return property.annualRentTotal / property.marketValue
    }

    private var netYield: Double? {
        guard property.marketValue > 0 else { return nil }
        let annualExpenses = property.monthlyExpensesTotal * 12
        return (property.annualRentTotal - annualExpenses) / property.marketValue
    }

    // The gap between gross and net yield: how many percentage points of
    // yield are "leaking" away to running costs before financing is even considered.
    private var yieldLeakage: Double? {
        guard let grossYield, let netYield else { return nil }
        return grossYield - netYield
    }

    private func loanToValueColor(_ loanToValue: Double) -> Color {
        if loanToValue > 0.8 { return .red }
        if loanToValue > 0.6 { return .orange }
        return .green
    }

    var body: some View {
        List {
            Section("Property") {
                if isEditing {
                    TextField("Address", text: $property.address, axis: .vertical)
                        .lineLimit(2...4)
                        .textContentType(.fullStreetAddress)
                    TextField("City", text: $property.city)
                        .textContentType(.addressCity)
                    TextField("Country", text: $property.country)
                        .textContentType(.countryName)
                    Picker("Property type", selection: $property.type) {
                        ForEach(Self.propertyTypes, id: \.self) { propertyType in
                            Text(propertyType)
                        }
                    }
                    Picker("Category", selection: $property.category) {
                        ForEach(PropertyCategory.allCases, id: \.self) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                    TextField("Nickname", text: $property.nickname)
                    if property.category == .residential {
                        Toggle("Main residence", isOn: isMainResidenceBinding)
                    }
                } else {
                    LabeledContent("Address", value: property.address)
                    if !property.city.isEmpty {
                        LabeledContent("City", value: property.city)
                    }
                    if !property.country.isEmpty {
                        LabeledContent("Country", value: property.country)
                    }
                    LabeledContent("Type", value: property.type)
                    LabeledContent("Category", value: property.category.rawValue)
                    if !property.nickname.isEmpty {
                        LabeledContent("Nickname", value: property.nickname)
                    }
                    if property.category == .residential {
                        LabeledContent("Main residence", value: property.isMainResidence ? "Yes" : "No")
                    }
                }
            }

            if property.category == .buyToLet {
                Section("Company") {
                    Picker("Company", selection: companyBinding) {
                        Text("No company").tag(Optional<Company>.none)
                        ForEach(companies) { company in
                            Text(company.name.isEmpty ? "Unnamed company" : company.name).tag(Optional(company))
                        }
                    }
                    Button {
                        showingAddCompany = true
                    } label: {
                        Label("Add company", systemImage: "plus")
                    }
                }
            }

            if property.category == .buyToLet {
                Section("Tenancy") {
                    if isEditing {
                        TextField("Primary tenant name", text: $property.residentName)

                        ForEach($property.tenants) { $tenant in
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Additional tenant name", text: $tenant.name)
                                TextField("Email", text: $tenant.email)
                                    .textContentType(.emailAddress)
                                    .keyboardType(.emailAddress)
                                TextField("Phone", text: $tenant.phone)
                                    .textContentType(.telephoneNumber)
                                    .keyboardType(.phonePad)

                                contractList(for: tenant)

                                Button {
                                    importingTenantID = tenant.id
                                } label: {
                                    Label("Add contract or document", systemImage: "square.and.arrow.down")
                                }
                            }
                            .padding(.vertical, 4)
                        }

                        Button {
                            property.tenants.append(Tenant())
                        } label: {
                            Label("Add another tenant", systemImage: "plus")
                        }
                    } else {
                        LabeledContent("Primary tenant", value: property.residentName)

                        ForEach(property.tenants) { tenant in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(tenant.name.isEmpty ? "Unnamed tenant" : tenant.name)
                                    .font(.body.weight(.semibold))
                                if !tenant.email.isEmpty {
                                    Text(tenant.email)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                if !tenant.documents.isEmpty {
                                    Text("\(tenant.documents.count) attached document\(tenant.documents.count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            Section("Finances") {
                if property.category == .buyToLet {
                    LabeledContent("Monthly Rent") {
                        TextField("Monthly Rent", value: $property.monthlyRentAmount, format: .currency(code: "GBP"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    LabeledContent("Yearly Rent") {
                        TextField("Yearly Rent", value: $property.yearlyRentAmount, format: .currency(code: "GBP"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    if property.yearlyRentAmount > 0 {
                        DatePicker(
                            "Rent due",
                            selection: Binding(
                                get: { property.rentDueDate ?? .now },
                                set: { property.rentDueDate = $0 }
                            ),
                            displayedComponents: .date
                        )
                    }
                }

                if property.hasMortgage {
                    LabeledContent("Mortgage Cost") {
                        Text(property.monthlyMortgageCost, format: .currency(code: "GBP"))
                    }
                }

                if property.category == .buyToLet {
                    LabeledContent("Monthly gross profit (before expenses)") {
                        Text(grossProfit, format: .currency(code: "GBP"))
                            .foregroundStyle(grossProfit >= 0 ? .green : .red)
                    }
                }

                NavigationLink {
                    ExpensesListView(property: property)
                } label: {
                    LabeledContent("Monthly overheads") {
                        Text(property.monthlyExpensesTotal, format: .currency(code: "GBP"))
                    }
                }

                NavigationLink {
                    ExpensesListView(property: property)
                } label: {
                    LabeledContent("Yearly overheads") {
                        Text(property.monthlyExpensesTotal * 12, format: .currency(code: "GBP"))
                    }
                }

                NavigationLink {
                    MeterReadingsListView(property: property)
                } label: {
                    Label("Meter Readings", systemImage: "gauge.with.dots.needle.bottom.50percent")
                }

                if property.category == .buyToLet {
                    LabeledContent("Monthly net profit (after expenses)") {
                        Text(monthlyProfit, format: .currency(code: "GBP"))
                            .foregroundStyle(monthlyProfit >= 0 ? .green : .red)
                    }
                }

                LabeledContent("Original price") {
                    TextField("Original price", value: $property.originalPrice, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }

                LabeledContent("Market value") {
                    TextField("Market value", value: $property.marketValue, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }

            }

            Section("Mortgage") {
                Toggle("Has mortgage", isOn: Binding(
                    get: { property.hasMortgage },
                    set: { newValue in
                        property.hasMortgage = newValue
                        if !newValue {
                            property.mortgageLender = ""
                            property.mortgageInterestRate = 0
                            property.mortgageBalance = 0
                            property.mortgageDealExpiryDate = nil
                            mortgageBalanceText = ""
                        }
                    }
                ))

                if property.hasMortgage {
                    TextField("Mortgage lender", text: $property.mortgageLender)

                    LabeledContent("Interest rate") {
                        TextField("Interest rate", value: $property.mortgageInterestRate, format: .percent.precision(.fractionLength(2)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    LabeledContent("Outstanding balance") {
                        TextField("Outstanding balance", text: $mortgageBalanceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($isMortgageBalanceFocused)
                            .onChange(of: isMortgageBalanceFocused) { _, isFocused in
                                if isFocused {
                                    mortgageBalanceText = property.mortgageBalance == 0 ? "" : String(format: "%.0f", property.mortgageBalance)
                                } else {
                                    property.mortgageBalance = Double(mortgageBalanceText) ?? 0
                                    mortgageBalanceText = property.mortgageBalance.formatted(.currency(code: "GBP").precision(.fractionLength(0)))
                                }
                            }
                    }

                    DatePicker(
                        "Mortgage deal expiry date",
                        selection: Binding(
                            get: { property.mortgageDealExpiryDate ?? .now },
                            set: { property.mortgageDealExpiryDate = $0 }
                        ),
                        displayedComponents: .date
                    )
                }
            }

            Section("Financial analysis") {
                if property.category == .buyToLet {
                    LabeledContent("Annual net profit") {
                        Text(annualProfit, format: .currency(code: "GBP"))
                            .foregroundStyle(annualProfit >= 0 ? .green : .red)
                    }
                    if let mortgageToRentRatio {
                        LabeledContent("Mortgage vs rent") {
                            Text(mortgageToRentRatio, format: .percent.precision(.fractionLength(0)))
                        }
                    }
                }
                if let loanToValue = property.loanToValue {
                    LabeledContent("Loan to value") {
                        Text(loanToValue, format: .percent.precision(.fractionLength(1)))
                            .foregroundStyle(loanToValueColor(loanToValue))
                    }
                }
                if let netEquity = property.netEquity {
                    LabeledContent("Net equity") {
                        Text(netEquity, format: .currency(code: "GBP").precision(.fractionLength(0)))
                            .foregroundStyle(netEquity >= 0 ? .green : .red)
                    }
                }
                if property.category == .buyToLet {
                    if let grossYield {
                        LabeledContent("Gross yield") {
                            Text(grossYield, format: .percent.precision(.fractionLength(1)))
                        }
                    }
                    if let netYield {
                        LabeledContent("Net yield") {
                            Text(netYield, format: .percent.precision(.fractionLength(1)))
                                .foregroundStyle(netYield >= 0 ? .green : .red)
                        }
                    }
                    if let yieldLeakage {
                        LabeledContent("Yield leakage") {
                            Text(yieldLeakage, format: .percent.precision(.fractionLength(1)))
                                .foregroundStyle(yieldLeakage > 0 ? .orange : .secondary)
                        }
                    }

                    if let grossYield, let netYield {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Gross vs net yield")
                                .font(.subheadline.weight(.semibold))
                            YieldComparisonChart(grossYield: grossYield, netYield: netYield)
                        }
                        .padding(.vertical, 4)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Yield leakage")
                                .font(.subheadline.weight(.semibold))
                            YieldLeakageMeter(grossYield: grossYield, netYield: netYield)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section {
                Button("Delete property", role: .destructive) {
                    showingDeleteConfirmation = true
                }
            }
        }
        .navigationTitle(property.displayName)
        .onAppear {
            mortgageBalanceText = property.mortgageBalance.formatted(.currency(code: "GBP").precision(.fractionLength(0)))
        }
        .fileImporter(
            isPresented: Binding(
                get: { importingTenantID != nil },
                set: { isPresented in
                    if !isPresented {
                        importingTenantID = nil
                    }
                }
            ),
            allowedContentTypes: [.pdf, .image, .plainText, .rtf],
            allowsMultipleSelection: true
        ) { result in
            importContracts(result)
        }
        .alert(
            "Couldn't import document",
            isPresented: Binding(
                get: { importError != nil },
                set: { isPresented in
                    if !isPresented {
                        importError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                importError = nil
            }
        } message: {
            Text(importError ?? "")
        }
        .alert("New company", isPresented: $showingAddCompany) {
            TextField("Company name", text: $newCompanyName)
            Button("Add") {
                guard !newCompanyName.isEmpty else { return }
                let company = Company(name: newCompanyName)
                modelContext.insert(company)
                property.company = company
                try? modelContext.save()
                newCompanyName = ""
            }
            Button("Cancel", role: .cancel) {
                newCompanyName = ""
            }
        } message: {
            Text("Give this group of properties a name, like a company or SPV.")
        }
        .confirmationDialog(
            "Delete this property?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                modelContext.delete(property)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    @ViewBuilder
    private func contractList(for tenant: Tenant) -> some View {
        if !tenant.documents.isEmpty {
            ForEach(tenant.documents) { document in
                Label(document.fileName, systemImage: "doc.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func importContracts(_ result: Result<[URL], Error>) {
        guard let tenantID = importingTenantID else {
            return
        }

        defer {
            importingTenantID = nil
        }

        do {
            let sourceURLs = try result.get()
            var importedDocuments: [TenantDocument] = []

            for sourceURL in sourceURLs {
                importedDocuments.append(try TenantDocument.importDocument(from: sourceURL))
            }

            guard let tenantIndex = property.tenants.firstIndex(where: { $0.id == tenantID }) else {
                return
            }

            property.tenants[tenantIndex].documents.append(contentsOf: importedDocuments)
        } catch {
            importError = error.localizedDescription
        }
    }
}

private struct ExpensesListView: View {
    @Bindable var property: Property

    var body: some View {
        List {
            Section {
                ForEach($property.expenses) { $expense in
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Expense name", text: $expense.name)
                        TextField("Amount", value: $expense.amount, format: .currency(code: "GBP"))
                            .keyboardType(.decimalPad)
                        Picker("Billed", selection: $expense.frequency) {
                            ForEach(CostFrequency.allCases, id: \.self) { frequency in
                                Text(frequency.rawValue).tag(frequency)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    property.expenses.remove(atOffsets: offsets)
                }

                Button {
                    property.expenses.append(Expense())
                } label: {
                    Label("Add expense", systemImage: "plus")
                }
            } footer: {
                if property.expenses.isEmpty {
                    Text("Add a bill or cost, like insurance, service charge, or ground rent.")
                }
            }

            Section("Totals") {
                LabeledContent("Monthly total") {
                    Text(property.monthlyExpensesTotal, format: .currency(code: "GBP"))
                }
                LabeledContent("Yearly total") {
                    Text(property.monthlyExpensesTotal * 12, format: .currency(code: "GBP"))
                }
            }
        }
        .navigationTitle("Expenses")
    }
}

private struct InsurancesCard: View {
    let settings: AppSettings
    let category: PropertyCategory

    // Strictly scoped to this side — Residential and Buy to let never share a policy.
    private var visiblePolicies: [Insurance] {
        settings.insurancePolicies.filter { $0.category == category }
    }

    private func expiryColor(for date: Date) -> Color {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: date)).day ?? 0
        if days < 30 { return .red }
        if days < 90 { return .orange }
        return .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Insurances", systemImage: "shield.lefthalf.filled")
                .font(.title3.weight(.bold))

            if visiblePolicies.isEmpty {
                Text("Add home, pet, travel, or any other insurance to track renewal dates.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(visiblePolicies) { policy in
                    LabeledContent(policy.type.isEmpty ? "Insurance" : policy.type) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(policy.premium, format: .currency(code: "GBP").precision(.fractionLength(0)))
                            + Text(policy.frequency == .monthly ? "/mo" : "/yr")
                                .foregroundStyle(.secondary)

                            if let expiryDate = policy.expiryDate {
                                Text(expiryDate, format: .dateTime.day().month(.abbreviated).year())
                                    .font(.caption)
                                    .foregroundStyle(expiryColor(for: expiryDate))
                            } else {
                                Text("No expiry set")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct InsurancesListView: View {
    @Bindable var settings: AppSettings
    let category: PropertyCategory
    @Query private var properties: [Property]

    // Buy to let is almost always just landlord/buildings insurance — the personal types
    // (pet, travel, car, life) only make sense on the Residential side.
    private func typePresets(for policyCategory: PropertyCategory) -> [String] {
        policyCategory == .buyToLet ? ["Home"] : ["Home", "Pet", "Travel", "Car", "Life"]
    }

    // Only properties on the same side as the policy, so a policy can never end up linked
    // to cash flow on the other side.
    private func scopedProperties(for policy: Insurance) -> [Property] {
        properties.filter { $0.category == policy.category }
    }

    // Strictly scoped to this side — Residential and Buy to let never share a policy.
    private var visibleIndices: [Int] {
        settings.insurancePolicies.indices.filter { settings.insurancePolicies[$0].category == category }
    }

    // Identified by the policy's own UUID rather than its array index, since indices shift
    // on delete — using the raw index as ForEach identity there caused a List-diffing crash
    // (SwiftUI couldn't tell which row actually disappeared).
    private struct VisiblePolicy: Identifiable {
        let index: Int
        let id: UUID
    }

    private var visiblePolicies: [VisiblePolicy] {
        visibleIndices.map { VisiblePolicy(index: $0, id: settings.insurancePolicies[$0].id) }
    }

    private func cashFlowName(for policy: Insurance) -> String {
        policy.type.isEmpty ? "Insurance" : "\(policy.type) insurance"
    }

    private func cashFlowFrequency(for policy: Insurance) -> RecurrenceFrequency {
        policy.frequency == .monthly ? .monthly : .yearly
    }

    // Moving a policy to the other side drops any existing cash flow link, since it would
    // otherwise point at a property on the wrong side.
    private func setCategory(for index: Int, to newCategory: PropertyCategory) {
        disableCashFlow(for: index)
        settings.insurancePolicies[index].cashFlowPropertyID = nil
        settings.insurancePolicies[index].category = newCategory
    }

    // Which property a policy is mirrored into — independent of the policy's category
    // (Residential/Buy to let), which is what actually decides which tab it shows on.
    private func assignProperty(for index: Int, to propertyID: UUID?) {
        disableCashFlow(for: index)
        settings.insurancePolicies[index].cashFlowPropertyID = propertyID
    }

    // Mirrors the premium into the assigned property's cash flow as a recurring expense,
    // starting from the renewal date — that's when the payment is actually due.
    private func enableCashFlow(for index: Int) {
        let policy = settings.insurancePolicies[index]
        guard let propertyID = policy.cashFlowPropertyID,
              let property = properties.first(where: { $0.id == propertyID }) else { return }
        let recurring = RecurringTransaction(
            name: cashFlowName(for: policy),
            amount: policy.premium,
            category: .expense,
            subcategory: policy.type,
            frequency: cashFlowFrequency(for: policy),
            startDate: policy.expiryDate ?? .now
        )
        property.recurringTransactions.append(recurring)
        settings.insurancePolicies[index].cashFlowRecurringID = recurring.id
        RecurringTransactionGenerator.generateDueTransactions(in: [property])
    }

    private func disableCashFlow(for index: Int) {
        let policy = settings.insurancePolicies[index]
        if let propertyID = policy.cashFlowPropertyID, let recurringID = policy.cashFlowRecurringID,
           let property = properties.first(where: { $0.id == propertyID }) {
            property.recurringTransactions.removeAll { $0.id == recurringID }
        }
        settings.insurancePolicies[index].cashFlowRecurringID = nil
    }

    // Deletes the policy itself and anything it's linked to.
    private func delete(_ index: Int) {
        TaskNotificationScheduler.cancelReminder(for: settings.insurancePolicies[index])
        disableCashFlow(for: index)
        settings.insurancePolicies.remove(at: index)
    }

    // Keeps the linked recurring expense's name/amount/subcategory/frequency in step with
    // the policy whenever something about it changed — called when leaving this screen.
    private func syncCashFlowLinks() {
        for index in settings.insurancePolicies.indices {
            let policy = settings.insurancePolicies[index]
            guard let propertyID = policy.cashFlowPropertyID, let recurringID = policy.cashFlowRecurringID,
                  let property = properties.first(where: { $0.id == propertyID }),
                  let recurringIndex = property.recurringTransactions.firstIndex(where: { $0.id == recurringID }) else { continue }
            property.recurringTransactions[recurringIndex].name = cashFlowName(for: policy)
            property.recurringTransactions[recurringIndex].amount = policy.premium
            property.recurringTransactions[recurringIndex].subcategory = policy.type
            property.recurringTransactions[recurringIndex].frequency = cashFlowFrequency(for: policy)
        }
    }

    private func expiryLabel(for date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: date)).day ?? 0
        if days < 0 { return "Expired \(-days) day\(-days == 1 ? "" : "s") ago" }
        if days == 0 { return "Expires today" }
        return "Expires in \(days) day\(days == 1 ? "" : "s")"
    }

    private func expiryColor(for date: Date) -> Color {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: date)).day ?? 0
        if days < 30 { return .red }
        if days < 90 { return .orange }
        return .secondary
    }

    private func rescheduleAllReminders() {
        for policy in settings.insurancePolicies {
            TaskNotificationScheduler.scheduleReminder(for: policy)
        }
    }

    var body: some View {
        List {
            Section {
                // The ForEach stays in the tree unconditionally (rendering zero rows when
                // empty) rather than being swapped out for a Text view — switching that
                // structure in the same update as a row deletion is what caused a List
                // diffing crash, since SwiftUI couldn't reconcile both changes at once.
                ForEach(visiblePolicies) { visiblePolicy in
                        let index = visiblePolicy.index
                        let policy = settings.insurancePolicies[index]
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("Type (e.g. Home, Pet, Travel)", text: $settings.insurancePolicies[index].type)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Button(role: .destructive) {
                                    delete(index)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                            }
                            Picker("Type", selection: $settings.insurancePolicies[index].type) {
                                Text("Other").tag("")
                                ForEach(typePresets(for: policy.category), id: \.self) { type in
                                    Text(type).tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                            Picker("Section", selection: Binding(
                                get: { policy.category },
                                set: { newCategory in setCategory(for: index, to: newCategory) }
                            )) {
                                ForEach(PropertyCategory.allCases, id: \.self) { propertyCategory in
                                    Text(propertyCategory.rawValue).tag(propertyCategory)
                                }
                            }
                            .pickerStyle(.segmented)
                            TextField("Provider", text: $settings.insurancePolicies[index].provider)
                            TextField("Policy number", text: $settings.insurancePolicies[index].policyNumber)
                            HStack {
                                CurrencyField(title: "Premium", value: $settings.insurancePolicies[index].premium)
                                Picker("Billed", selection: $settings.insurancePolicies[index].frequency) {
                                    ForEach(CostFrequency.allCases, id: \.self) { frequency in
                                        Text(frequency.rawValue).tag(frequency)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                            Toggle("Has expiry date", isOn: Binding(
                                get: { policy.expiryDate != nil },
                                set: { newValue in settings.insurancePolicies[index].expiryDate = newValue ? (policy.expiryDate ?? .now) : nil }
                            ))
                            if let expiryDate = policy.expiryDate {
                                DatePicker(
                                    "Expires",
                                    selection: Binding(get: { expiryDate }, set: { settings.insurancePolicies[index].expiryDate = $0 }),
                                    displayedComponents: .date
                                )
                                Text(expiryLabel(for: expiryDate))
                                    .font(.caption)
                                    .foregroundStyle(expiryColor(for: expiryDate))
                            }
                            TextField("Notes (e.g. excess amount, what's covered)", text: $settings.insurancePolicies[index].details, axis: .vertical)
                                .lineLimit(2...4)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if !scopedProperties(for: policy).isEmpty {
                                Picker("Property", selection: Binding(
                                    get: { policy.cashFlowPropertyID },
                                    set: { newID in assignProperty(for: index, to: newID) }
                                )) {
                                    Text("Not linked to a property").tag(UUID?.none)
                                    ForEach(scopedProperties(for: policy)) { property in
                                        Text(property.displayName).tag(Optional(property.id))
                                    }
                                }

                                if policy.cashFlowPropertyID != nil {
                                    Toggle("Add to cash flow", isOn: Binding(
                                        get: { policy.cashFlowRecurringID != nil },
                                        set: { isOn in isOn ? enableCashFlow(for: index) : disableCashFlow(for: index) }
                                    ))
                                    if policy.cashFlowRecurringID != nil {
                                        Text("Starts \(policy.frequency.rawValue.lowercased()) from the renewal date, \(cashFlowName(for: policy).lowercased()) under Expenses.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .swipeActions(edge: .leading) {
                            Button(role: .destructive) {
                                delete(index)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                delete(index)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }

                Button {
                    settings.insurancePolicies.append(Insurance(category: category))
                } label: {
                    Label("Add insurance", systemImage: "plus")
                }
            } footer: {
                if visiblePolicies.isEmpty {
                    Text("Add home, pet, travel, or any other insurance to track renewal dates.")
                } else {
                    Text("You'll get a reminder 14 days before a policy's expiry date, so there's time to renew.")
                }
            }
        }
        .navigationTitle("Insurances")
        .onDisappear {
            rescheduleAllReminders()
            syncCashFlowLinks()
        }
    }
}

// Usage since the previous reading of the same meter (by name), if one exists before it.
private func meterUsage(for reading: MeterReading, among readings: [MeterReading]) -> (delta: Double, days: Int)? {
    let priorReadings = readings.filter { $0.meterName == reading.meterName && $0.date < reading.date }
    guard let previous = priorReadings.max(by: { $0.date < $1.date }) else { return nil }
    let days = Calendar.current.dateComponents([.day], from: previous.date, to: reading.date).day ?? 0
    return (reading.reading - previous.reading, days)
}

private struct MeterReadingsCard: View {
    let property: Property

    private var latestPerMeter: [MeterReading] {
        Dictionary(grouping: property.meterReadings, by: \.meterName)
            .values
            .compactMap { $0.max(by: { $0.date < $1.date }) }
            .sorted { $0.meterName < $1.meterName }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Meter Readings", systemImage: "gauge.with.dots.needle.bottom.50percent")
                .font(.title3.weight(.bold))

            if latestPerMeter.isEmpty {
                Text("Log electricity, gas, water, or any custom meter to track usage over time.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(latestPerMeter) { entry in
                    let usage = meterUsage(for: entry, among: property.meterReadings)
                    LabeledContent(entry.meterName.isEmpty ? "Meter" : entry.meterName) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(entry.reading, format: .number.precision(.fractionLength(0...2)))
                            if let usage {
                                Text("+\(usage.delta, format: .number.precision(.fractionLength(0...2))) over \(usage.days)d")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if entry.cost > 0 {
                                Text(entry.cost, format: .currency(code: "GBP"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if usage == nil && entry.cost <= 0 {
                                Text(entry.date, format: .dateTime.day().month().year())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct MeterReadingsListView: View {
    @Bindable var property: Property

    private var sortedIndices: [Int] {
        property.meterReadings.indices.sorted {
            property.meterReadings[$0].date > property.meterReadings[$1].date
        }
    }

    var body: some View {
        List {
            Section {
                if property.meterReadings.isEmpty {
                    Text("Log a meter reading to start tracking usage over time.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedIndices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Meter (e.g. Electricity, Gas, Water)", text: $property.meterReadings[index].meterName)
                                .font(.subheadline.weight(.semibold))
                            DatePicker("Date", selection: $property.meterReadings[index].date, displayedComponents: .date)
                            HStack {
                                Text("Reading")
                                Spacer()
                                TextField("0", value: $property.meterReadings[index].reading, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                            }
                            HStack {
                                Text("Cost")
                                Spacer()
                                TextField("Optional", value: $property.meterReadings[index].cost, format: .currency(code: "GBP"))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                            }
                            TextField("Notes (optional)", text: $property.meterReadings[index].notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let usage = meterUsage(for: property.meterReadings[index], among: property.meterReadings) {
                                Text("Usage: +\(usage.delta, format: .number.precision(.fractionLength(0...2))) over \(usage.days) day\(usage.days == 1 ? "" : "s")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        let indicesToDelete = offsets.map { sortedIndices[$0] }.sorted(by: >)
                        for index in indicesToDelete {
                            property.meterReadings.remove(at: index)
                        }
                    }
                }

                Button {
                    property.meterReadings.append(MeterReading())
                } label: {
                    Label("Add reading", systemImage: "plus")
                }
            } footer: {
                Text("Track electricity, gas, water, or any custom meter over time.")
            }
        }
        .navigationTitle("Meter Readings")
    }
}

private struct RemindersCard: View {
    let settings: AppSettings

    private static let weekdaySymbols = Calendar.current.shortWeekdaySymbols

    private func weekdaySummary(for reminder: Reminder) -> String {
        if reminder.activeWeekdays.count == 7 { return "Daily" }
        if reminder.activeWeekdays == Set(2...6) { return "Weekdays" }
        return reminder.activeWeekdays.sorted().map { Self.weekdaySymbols[$0 - 1] }.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Reminders", systemImage: "alarm.fill")
                .font(.title3.weight(.bold))

            if settings.reminders.isEmpty {
                Text("Add reminders like school run, medication, or picking up the kids.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(settings.reminders) { reminder in
                    LabeledContent(reminder.title.isEmpty ? "Reminder" : reminder.title) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(reminder.time, format: .dateTime.hour().minute())
                            Text(weekdaySummary(for: reminder))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(reminder.isActive ? .primary : .secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct RemindersListView: View {
    @Bindable var settings: AppSettings

    private static let weekdaySymbols = Calendar.current.shortWeekdaySymbols

    private func rescheduleAllReminders() {
        for reminder in settings.reminders {
            TaskNotificationScheduler.scheduleReminder(for: reminder)
        }
    }

    private func toggleWeekday(_ weekday: Int, for index: Int) {
        if settings.reminders[index].activeWeekdays.contains(weekday) {
            settings.reminders[index].activeWeekdays.remove(weekday)
        } else {
            settings.reminders[index].activeWeekdays.insert(weekday)
        }
    }

    var body: some View {
        List {
            Section {
                if settings.reminders.isEmpty {
                    Text("Add a reminder like school run, medication, or picking up the kids.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(settings.reminders.enumerated()), id: \.element.id) { index, reminder in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Title (e.g. School run)", text: $settings.reminders[index].title)
                                .font(.subheadline.weight(.semibold))
                            DatePicker("Time", selection: $settings.reminders[index].time, displayedComponents: .hourAndMinute)
                            Text("Repeats on — tap a day to turn it on or off")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                ForEach(1...7, id: \.self) { weekday in
                                    let isOn = reminder.activeWeekdays.contains(weekday)
                                    Button {
                                        toggleWeekday(weekday, for: index)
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
                            Toggle("Enabled", isOn: $settings.reminders[index].isActive)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            TaskNotificationScheduler.cancelReminder(for: settings.reminders[index])
                        }
                        settings.reminders.remove(atOffsets: offsets)
                    }
                }

                Button {
                    settings.reminders.append(Reminder())
                } label: {
                    Label("Add reminder", systemImage: "plus")
                }
            } footer: {
                Text("Repeats at the chosen time on every selected day.")
            }
        }
        .navigationTitle("Reminders")
        .onDisappear {
            rescheduleAllReminders()
        }
    }
}

private func dinnerMealBinding(for date: Date, settings: AppSettings) -> Binding<String> {
    let day = Calendar.current.startOfDay(for: date)
    return Binding(
        get: { settings.dinnerPlans.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.meal ?? "" },
        set: { newValue in
            if let index = settings.dinnerPlans.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: day) }) {
                settings.dinnerPlans[index].meal = newValue
            } else {
                settings.dinnerPlans.append(DinnerPlan(date: day, meal: newValue))
            }
        }
    )
}

private struct DinnerPlannerCard: View {
    let settings: AppSettings

    private var upcomingDays: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        return (0..<3).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Dinner planner", systemImage: "fork.knife")
                .font(.title3.weight(.bold))

            ForEach(upcomingDays, id: \.self) { day in
                LabeledContent(day.formatted(.dateTime.weekday(.wide))) {
                    let meal = dinnerMealBinding(for: day, settings: settings).wrappedValue
                    Text(meal.isEmpty ? "Not planned" : meal)
                        .foregroundStyle(meal.isEmpty ? .secondary : .primary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct DinnerPlannerView: View {
    @Bindable var settings: AppSettings
    @State private var weekStart = Calendar.current.startOfDay(for: .now)

    private var days: [Date] {
        let calendar = Calendar.current
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    }

    var body: some View {
        List {
            Section {
                ForEach(days, id: \.self) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                            .font(.subheadline.weight(.semibold))
                        TextField("What's for dinner?", text: dinnerMealBinding(for: day, settings: settings))
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("Dinner Planner")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    weekStart = Calendar.current.date(byAdding: .day, value: -7, to: weekStart) ?? weekStart
                } label: {
                    Image(systemName: "chevron.left")
                }
                Button("Today") {
                    weekStart = Calendar.current.startOfDay(for: .now)
                }
                Button {
                    weekStart = Calendar.current.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
                } label: {
                    Image(systemName: "chevron.right")
                }
            }
        }
    }
}

private struct ImportStatementView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var properties: [Property]

    @State private var isImporterPresented = true
    @State private var transactions: [ParsedTransaction] = []
    @State private var hasImported = false
    @State private var importError: String?

    private var selectedCount: Int {
        transactions.filter { $0.assignedPropertyID != nil }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if !hasImported {
                    ContentUnavailableView(
                        "Import a bank statement",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Choose a PDF statement to scan for transactions.")
                    )
                } else if transactions.isEmpty {
                    ContentUnavailableView(
                        "No transactions found",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Couldn't find any lines with a date and amount in this PDF.")
                    )
                } else {
                    List {
                        Section {
                            ForEach($transactions) { $transaction in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            TextField("Description", text: $transaction.description)
                                                .foregroundStyle(.primary)
                                            if transaction.description.isEmpty {
                                                Text("From statement: \(transaction.rawLine)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                            }
                                            if let date = transaction.date {
                                                Text(date, format: .dateTime.day().month(.abbreviated).year())
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text(transaction.amount, format: .currency(code: "GBP"))
                                            .foregroundStyle(transaction.amount < 0 ? .red : .green)
                                    }

                                    Picker("Property", selection: $transaction.assignedPropertyID) {
                                        Text("Not imported").tag(Optional<UUID>.none)
                                        ForEach(properties) { property in
                                            Text(property.displayName).tag(Optional(property.id))
                                        }
                                    }

                                    Picker("Category", selection: $transaction.category) {
                                        ForEach(TransactionCategory.allCases, id: \.self) { category in
                                            Text(category.rawValue).tag(category)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                }
                                .padding(.vertical, 4)
                            }
                        } footer: {
                            Text("Imported transactions are added to the cash flow statement on the Overview tab, under the property you choose.")
                        }
                    }
                }
            }
            .navigationTitle("Import Statement")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                if hasImported && !transactions.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add \(selectedCount)") {
                            addSelectedTransactions()
                        }
                        .disabled(selectedCount == 0)
                    }
                }
            }
            .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.pdf]) { result in
                importStatement(result)
            }
            .alert(
                "Couldn't read statement",
                isPresented: Binding(
                    get: { importError != nil },
                    set: { isPresented in
                        if !isPresented {
                            importError = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    importError = nil
                }
            } message: {
                Text(importError ?? "")
            }
        }
    }

    private func importStatement(_ result: Result<URL, Error>) {
        hasImported = true
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            guard let document = PDFDocument(url: url) else {
                importError = "This file couldn't be opened as a PDF."
                return
            }

            transactions = StatementParser.parseTransactions(from: document.string ?? "")
            applyLearnedAssignments()
        } catch {
            importError = error.localizedDescription
        }
    }

    // Reuses the property + category from the most recent past transaction with the same
    // description, so recurring lines (rent, mortgage, regular bills) don't need re-classifying
    // every time a new statement is imported.
    private func applyLearnedAssignments() {
        var memory: [String: (propertyID: UUID, category: TransactionCategory)] = [:]
        for property in properties {
            for pastTransaction in property.transactions.sorted(by: { $0.date < $1.date }) {
                let key = pastTransaction.details.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !key.isEmpty else { continue }
                memory[key] = (property.id, pastTransaction.category)
            }
        }

        for index in transactions.indices {
            let key = transactions[index].description.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let match = memory[key] {
                transactions[index].assignedPropertyID = match.propertyID
                transactions[index].category = match.category
            }
        }
    }

    private func addSelectedTransactions() {
        for transaction in transactions {
            guard let propertyID = transaction.assignedPropertyID,
                  let property = properties.first(where: { $0.id == propertyID }) else { continue }
            property.transactions.append(Transaction(
                date: transaction.date ?? .now,
                details: transaction.description,
                amount: transaction.amount,
                category: transaction.category
            ))
        }
        dismiss()
    }
}

private struct AddPropertyView: View {
    let category: PropertyCategory

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var address = ""
    @State private var city = ""
    @State private var country = ""
    @State private var nickname = ""
    @State private var residentName = ""
    @State private var monthlyRentAmount = ""
    @State private var yearlyRentAmount = ""
    @State private var rentDueDate = Date.now
    @State private var originalPrice = ""
    @State private var marketValue = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Property") {
                    TextField("Address", text: $address, axis: .vertical)
                        .lineLimit(2...4)
                        .textContentType(.fullStreetAddress)
                    TextField("City", text: $city)
                        .textContentType(.addressCity)
                    TextField("Country", text: $country)
                        .textContentType(.countryName)
                    TextField("Nickname", text: $nickname)
                        .textContentType(.nickname)
                    if category == .buyToLet {
                        TextField("Tenant name", text: $residentName)
                    }
                }

                if category == .buyToLet {
                    Section("Rent") {
                        TextField("Monthly rent", text: $monthlyRentAmount)
                            .keyboardType(.decimalPad)
                        TextField("Yearly rent", text: $yearlyRentAmount)
                            .keyboardType(.decimalPad)
                        if !(Double(yearlyRentAmount) ?? 0).isZero {
                            DatePicker("Rent due", selection: $rentDueDate, displayedComponents: .date)
                        }
                    }
                }

                Section("Value") {
                    TextField("Original price", text: $originalPrice)
                        .keyboardType(.decimalPad)
                    TextField("Market value", text: $marketValue)
                        .keyboardType(.decimalPad)
                }
            }
            .navigationTitle("New property")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let monthlyRent = Double(monthlyRentAmount) ?? 0
                        let yearlyRent = Double(yearlyRentAmount) ?? 0
                        let originalPriceValue = Double(originalPrice) ?? 0
                        let marketValueAmount = Double(marketValue) ?? 0
                        let property = Property(
                            address: address.isEmpty ? "New property" : address,
                            nickname: nickname,
                            city: city,
                            country: country,
                            type: "House",
                            residentName: residentName.isEmpty ? "No resident yet" : residentName,
                            monthlyRentAmount: monthlyRent,
                            yearlyRentAmount: yearlyRent,
                            rentDueDate: yearlyRent > 0 ? rentDueDate : nil,
                            originalPrice: originalPriceValue,
                            marketValue: marketValueAmount,
                            bedrooms: 2,
                            bathrooms: 1,
                            category: category
                        )
                        modelContext.insert(property)
                        try? modelContext.save()
                        dismiss()
                    }
                    .disabled(address.isEmpty)
                }
            }
        }
    }
}

private struct PropertiesSummaryCard: View {
    let properties: [Property]
    let onTap: () -> Void

    private struct CountryGroup {
        let country: String
        let cities: [(city: String, count: Int)]
    }

    private var countsByCountryAndCity: [CountryGroup] {
        let groupedByCountry = Dictionary(grouping: properties) { $0.country.isEmpty ? "Unspecified" : $0.country }
        return groupedByCountry
            .map { country, propertiesInCountry in
                let groupedByCity = Dictionary(grouping: propertiesInCountry) { $0.city.isEmpty ? "Unspecified" : $0.city }
                let cities = groupedByCity
                    .map { (city: $0.key, count: $0.value.count) }
                    .sorted { $0.city < $1.city }
                return CountryGroup(country: country, cities: cities)
            }
            .sorted { $0.country < $1.country }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Properties", systemImage: "building.2.fill")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Text("\(properties.count)")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.indigo)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                ForEach(countsByCountryAndCity, id: \.country) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.country)
                            .font(.subheadline.weight(.semibold))

                        ForEach(group.cities, id: \.city) { entry in
                            LabeledContent(entry.city) {
                                Text("\(entry.count)")
                            }
                            .padding(.leading, 8)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct PortfolioAssetsBreakdownView: View {
    let properties: [Property]

    private struct DebtEntry: Identifiable {
        let id: UUID
        let name: String
        let debt: Double
    }

    private var valuedProperties: [Property] {
        properties
            .filter { $0.marketValue > 0 }
            .sorted { $0.marketValue > $1.marketValue }
    }

    private var debtEntries: [DebtEntry] {
        properties
            .filter { $0.mortgageBalance > 0 }
            .map { DebtEntry(id: $0.id, name: $0.displayName, debt: $0.mortgageBalance) }
            .sorted { $0.debt > $1.debt }
    }

    private var grossAssets: Double {
        valuedProperties.reduce(0) { $0 + $1.marketValue }
    }

    private var totalMortgageDebt: Double {
        valuedProperties.reduce(0) { $0 + $1.mortgageBalance }
    }

    private var netAssets: Double {
        grossAssets - totalMortgageDebt
    }

    var body: some View {
        List {
            if !debtEntries.isEmpty {
                Section("Debt by property") {
                    Chart(debtEntries) { entry in
                        BarMark(
                            x: .value("Debt", entry.debt),
                            y: .value("Property", entry.name)
                        )
                        .foregroundStyle(.orange)
                        .cornerRadius(4)
                        .annotation(position: .trailing) {
                            Text(entry.debt, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(debtEntries.count) * 36 + 20)
                    .padding(.vertical, 4)
                }
            }

            Section("By property") {
                if valuedProperties.isEmpty {
                    Text("Add a market value to a property to see it here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(valuedProperties) { property in
                        NavigationLink {
                            EditablePropertyDetailView(property: property)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(property.displayName)
                                    .font(.body.weight(.semibold))
                                LabeledContent("Market value") {
                                    Text(property.marketValue, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                }
                                LabeledContent("Mortgage debt") {
                                    Text(property.mortgageBalance, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                }
                                if let netEquity = property.netEquity {
                                    LabeledContent("Net equity") {
                                        Text(netEquity, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                            .foregroundStyle(netEquity >= 0 ? .green : .red)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }

            Section("Totals") {
                LabeledContent("Gross assets") {
                    Text(grossAssets, format: .currency(code: "GBP").precision(.fractionLength(0)))
                }
                LabeledContent("Mortgage debt") {
                    Text(totalMortgageDebt, format: .currency(code: "GBP").precision(.fractionLength(0)))
                }
                LabeledContent("Net assets") {
                    Text(netAssets, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .foregroundStyle(netAssets >= 0 ? .green : .red)
                }
            }
        }
        .navigationTitle("Portfolio assets")
    }
}

private struct BuyToLetBreakdownView: View {
    let properties: [Property]

    private struct Row: Identifiable {
        let id: UUID
        let property: Property
        let name: String
        let monthlyIncome: Double
        let monthlyCosts: Double
        let yearlyRentAmount: Double

        var monthlyProfit: Double { monthlyIncome - monthlyCosts }
        var annualProfit: Double { monthlyProfit * 12 + yearlyRentAmount }
    }

    private var rows: [Row] {
        properties
            .map { property in
                Row(
                    id: property.id,
                    property: property,
                    name: property.displayName,
                    monthlyIncome: property.monthlyRentAmount,
                    monthlyCosts: property.monthlyMortgageCost + property.monthlyExpensesTotal,
                    yearlyRentAmount: property.yearlyRentAmount
                )
            }
            .sorted { $0.annualProfit > $1.annualProfit }
    }

    private var totalMonthlyIncome: Double {
        rows.reduce(0) { $0 + $1.monthlyIncome }
    }

    private var totalMonthlyCosts: Double {
        rows.reduce(0) { $0 + $1.monthlyCosts }
    }

    private var totalMonthlyProfit: Double {
        totalMonthlyIncome - totalMonthlyCosts
    }

    private var totalAnnualProfit: Double {
        rows.reduce(0) { $0 + $1.annualProfit }
    }

    var body: some View {
        List {
            Section("By property") {
                if rows.isEmpty {
                    Text("No buy-to-let properties yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(rows) { row in
                        NavigationLink {
                            EditablePropertyDetailView(property: row.property)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(row.name)
                                    .font(.body.weight(.semibold))
                                LabeledContent("Monthly income") {
                                    Text(row.monthlyIncome, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                }
                                LabeledContent("Monthly costs") {
                                    Text(row.monthlyCosts, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                }
                                LabeledContent("Monthly profit") {
                                    Text(row.monthlyProfit, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                        .foregroundStyle(row.monthlyProfit >= 0 ? .green : .red)
                                }
                                LabeledContent("Annual profit") {
                                    Text(row.annualProfit, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                        .foregroundStyle(row.annualProfit >= 0 ? .green : .red)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }

            Section("Totals") {
                LabeledContent("Monthly income") {
                    Text(totalMonthlyIncome, format: .currency(code: "GBP").precision(.fractionLength(0)))
                }
                LabeledContent("Monthly costs") {
                    Text(totalMonthlyCosts, format: .currency(code: "GBP").precision(.fractionLength(0)))
                }
                LabeledContent("Monthly profit") {
                    Text(totalMonthlyProfit, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .foregroundStyle(totalMonthlyProfit >= 0 ? .green : .red)
                }
                LabeledContent("Annual profit") {
                    Text(totalAnnualProfit, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .foregroundStyle(totalAnnualProfit >= 0 ? .green : .red)
                }
            }
        }
        .navigationTitle("Buy-to-let review")
    }
}

private struct PortfolioAssetsCard: View {
    let properties: [Property]

    private var valuedProperties: [Property] {
        properties.filter { $0.marketValue > 0 }
    }

    private var grossAssets: Double {
        valuedProperties.reduce(0) { $0 + $1.marketValue }
    }

    private var totalMortgageDebt: Double {
        valuedProperties.reduce(0) { $0 + $1.mortgageBalance }
    }

    private var netAssets: Double {
        grossAssets - totalMortgageDebt
    }

    private var mortgageFreeCount: Int {
        valuedProperties.filter { $0.mortgageBalance == 0 }.count
    }

    private var equityFraction: Double {
        guard grossAssets > 0 else { return 0 }
        return min(max(netAssets / grossAssets, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Portfolio assets", systemImage: "building.columns.fill")
                    .font(.title3.weight(.bold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if valuedProperties.isEmpty {
                Text("Add a market value to a property to see gross and net assets here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("Gross assets") {
                    Text(grossAssets, format: .currency(code: "GBP").precision(.fractionLength(0)))
                }
                LabeledContent("Mortgage debt") {
                    Text(totalMortgageDebt, format: .currency(code: "GBP").precision(.fractionLength(0)))
                }
                LabeledContent("Net assets") {
                    Text(netAssets, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .foregroundStyle(netAssets >= 0 ? .green : .red)
                }

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.orange.opacity(0.2))
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.indigo)
                            .frame(width: geometry.size.width * equityFraction)
                    }
                }
                .frame(height: 12)

                HStack {
                    Text("Equity share of gross assets")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(equityFraction, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if mortgageFreeCount > 0 {
                    Text("\(mortgageFreeCount) \(mortgageFreeCount == 1 ? "property is" : "properties are") owned outright with no mortgage.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct FinancialBreakdownEntry: Identifiable {
    let id: UUID
    let property: Property
    let amount: Double
}

private struct FinancialBreakdownView: View {
    let title: String
    let entries: [FinancialBreakdownEntry]
    let total: Double

    var body: some View {
        List {
            Section("By property") {
                if entries.isEmpty {
                    Text("No buy-to-let properties yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        NavigationLink {
                            EditablePropertyDetailView(property: entry.property)
                        } label: {
                            LabeledContent(entry.property.displayName) {
                                Text(entry.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                            }
                        }
                    }
                }
            }

            Section("Total") {
                Text(total, format: .currency(code: "GBP").precision(.fractionLength(0)))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(total >= 0 ? .green : .red)
            }
        }
        .navigationTitle(title)
    }
}

private struct FinancialReviewCard: View {
    let properties: [Property]

    // Yearly rent is excluded here since it doesn't arrive monthly; it's folded into yearlyIncome instead.
    private var monthlyIncome: Double {
        properties.reduce(0) { $0 + $1.monthlyRentAmount }
    }

    // Mortgage is paid monthly regardless of how rent is billed, so every
    // property contributes here even if it also has yearly rent.
    private var monthlyCosts: Double {
        properties.reduce(0) { $0 + $1.monthlyMortgageCost }
    }

    private var monthlyGrossProfit: Double {
        monthlyIncome - monthlyCosts
    }

    private var monthlyOverheads: Double {
        properties.reduce(0) { $0 + $1.monthlyExpensesTotal }
    }

    private var monthlyNetProfit: Double {
        monthlyGrossProfit - monthlyOverheads
    }

    // Some properties bill rent yearly instead of monthly, so yearly income
    // isn't simply monthly income times twelve.
    private var yearlyIncome: Double {
        monthlyIncome * 12 + properties.reduce(0) { $0 + $1.yearlyRentAmount }
    }

    private var yearlyCosts: Double {
        monthlyCosts * 12
    }

    private var yearlyGrossProfit: Double {
        yearlyIncome - yearlyCosts
    }

    private var yearlyOverheads: Double {
        monthlyOverheads * 12
    }

    private var yearlyNetProfit: Double {
        yearlyGrossProfit - yearlyOverheads
    }

    private var monthlyIncomeEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyRentAmount) }
    }

    private var monthlyCostsEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyMortgageCost) }
    }

    private var monthlyGrossProfitEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyRentAmount - $0.monthlyMortgageCost) }
    }

    private var monthlyOverheadsEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyExpensesTotal) }
    }

    private var monthlyNetProfitEntries: [FinancialBreakdownEntry] {
        properties.map { property in
            let grossProfit = property.monthlyRentAmount - property.monthlyMortgageCost
            return FinancialBreakdownEntry(id: property.id, property: property, amount: grossProfit - property.monthlyExpensesTotal)
        }
    }

    private var yearlyIncomeEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyRentAmount * 12 + $0.yearlyRentAmount) }
    }

    private var yearlyCostsEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyMortgageCost * 12) }
    }

    private var yearlyGrossProfitEntries: [FinancialBreakdownEntry] {
        properties.map { property in
            let income = property.monthlyRentAmount * 12 + property.yearlyRentAmount
            let costs = property.monthlyMortgageCost * 12
            return FinancialBreakdownEntry(id: property.id, property: property, amount: income - costs)
        }
    }

    private var yearlyOverheadsEntries: [FinancialBreakdownEntry] {
        properties.map { FinancialBreakdownEntry(id: $0.id, property: $0, amount: $0.monthlyExpensesTotal * 12) }
    }

    private var yearlyNetProfitEntries: [FinancialBreakdownEntry] {
        properties.map { property in
            let income = property.monthlyRentAmount * 12 + property.yearlyRentAmount
            let costs = property.monthlyMortgageCost * 12
            let overheads = property.monthlyExpensesTotal * 12
            return FinancialBreakdownEntry(id: property.id, property: property, amount: income - costs - overheads)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink {
                BuyToLetBreakdownView(properties: properties)
            } label: {
                HStack {
                    Label("Buy-to-let review", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            row("Monthly income", amount: monthlyIncome, entries: monthlyIncomeEntries)
            row("Monthly costs", amount: monthlyCosts, entries: monthlyCostsEntries)
            row("Monthly gross profit", amount: monthlyGrossProfit, entries: monthlyGrossProfitEntries, tinted: true)
            row("Monthly overheads", amount: monthlyOverheads, entries: monthlyOverheadsEntries)
            row("Monthly net profit", amount: monthlyNetProfit, entries: monthlyNetProfitEntries, tinted: true)

            Divider()

            row("Yearly income", amount: yearlyIncome, entries: yearlyIncomeEntries)
            row("Yearly costs", amount: yearlyCosts, entries: yearlyCostsEntries)
            row("Yearly gross profit", amount: yearlyGrossProfit, entries: yearlyGrossProfitEntries, tinted: true)
            row("Yearly overheads", amount: yearlyOverheads, entries: yearlyOverheadsEntries)
            row("Yearly net profit", amount: yearlyNetProfit, entries: yearlyNetProfitEntries, tinted: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func row(_ label: String, amount: Double, entries: [FinancialBreakdownEntry], tinted: Bool = false) -> some View {
        NavigationLink {
            FinancialBreakdownView(title: label, entries: entries, total: amount)
        } label: {
            LabeledContent(label) {
                HStack(spacing: 4) {
                    Text(amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        .foregroundStyle(tinted ? (amount >= 0 ? .green : .red) : .primary)
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct MortgageRateComparisonCard: View {
    let properties: [Property]

    private struct Entry: Identifiable {
        let id: UUID
        let name: String
        let rate: Double
    }

    private var entries: [Entry] {
        properties
            .filter { $0.mortgageInterestRate > 0 }
            .map { Entry(id: $0.id, name: $0.displayName, rate: $0.mortgageInterestRate) }
            .sorted { $0.rate > $1.rate }
    }

    private var chartUpperBound: Double {
        (entries.map(\.rate).max() ?? 0.01) * 1.3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Mortgage rate comparison", systemImage: "percent")
                .font(.title3.weight(.bold))

            if entries.isEmpty {
                Text("Add an interest rate to a property's Mortgage section to compare rates here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart(entries) { entry in
                    BarMark(
                        x: .value("Rate", entry.rate),
                        y: .value("Property", entry.name)
                    )
                    .foregroundStyle(.indigo)
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(entry.rate, format: .percent.precision(.fractionLength(2)))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartXScale(domain: 0...chartUpperBound)
                .chartXAxis(.hidden)
                .frame(height: CGFloat(entries.count) * 36 + 20)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct MortgageExpiryCard: View {
    let properties: [Property]
    @State private var selectedProperty: Property?

    private struct Entry: Identifiable {
        let id: UUID
        let property: Property
        let name: String
        let date: Date
        let daysRemaining: Double
    }

    private var entries: [Entry] {
        properties
            .compactMap { property -> Entry? in
                guard let date = property.mortgageDealExpiryDate else { return nil }
                return Entry(id: property.id, property: property, name: property.displayName, date: date, daysRemaining: date.timeIntervalSinceNow / 86_400)
            }
            .sorted { $0.date < $1.date }
    }

    private var chartUpperBound: Double {
        max(entries.map(\.daysRemaining).max() ?? 30, 30) * 1.3
    }

    private func color(for daysRemaining: Double) -> Color {
        if daysRemaining < 90 { return .red }
        if daysRemaining < 180 { return .orange }
        return .indigo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Mortgage deal expiry", systemImage: "calendar.badge.clock")
                .font(.title3.weight(.bold))

            if entries.isEmpty {
                Text("Add a mortgage deal expiry date to a property's Mortgage section to track upcoming renewals here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart(entries) { entry in
                    BarMark(
                        x: .value("Days remaining", max(entry.daysRemaining, 0)),
                        y: .value("Property", entry.name)
                    )
                    .foregroundStyle(color(for: entry.daysRemaining))
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(entry.date, format: .dateTime.day().month(.abbreviated).year())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartXScale(domain: 0...chartUpperBound)
                .chartXAxis(.hidden)
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let plotFrame = proxy.plotFrame else { return }
                                let origin = geometry[plotFrame].origin
                                guard let name: String = proxy.value(atY: location.y - origin.y) else { return }
                                selectedProperty = entries.first { $0.name == name }?.property
                            }
                    }
                }
                .frame(height: CGFloat(entries.count) * 36 + 20)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .navigationDestination(item: $selectedProperty) { property in
            EditablePropertyDetailView(property: property)
        }
    }
}

private struct CashFlowStatementCard: View {
    let properties: [Property]
    @Query private var settingsList: [AppSettings]
    @State private var selectedMonth = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now

    private var hasAnyMortgage: Bool {
        properties.contains { $0.hasMortgage }
    }

    private var hasAnyRent: Bool {
        properties.contains { $0.category == .buyToLet }
    }

    private var monthSummaries: [CashFlowMonthSummary] {
        cashFlowMonthSummaries(properties: properties, settings: settingsList.first)
    }

    private var selectedSummary: CashFlowMonthSummary? {
        monthSummaries.first { $0.month == selectedMonth }
    }

    // The chain's immediate predecessor of the selected month, which may not be the
    // previous calendar month if one was skipped.
    private var previousSummary: CashFlowMonthSummary? {
        monthSummaries.filter { $0.month < selectedMonth }.max { $0.month < $1.month }
    }

    // Editing the starting balance for the selected month means: for the oldest month in
    // the chain, the portfolio's opening balance; otherwise, the previous month's reconciled
    // closing balance (which is what flows forward to become this month's starting balance).
    private var startingBalanceBinding: Binding<Double> {
        guard let previousSummary else {
            return cashFlowOpeningBalanceBinding(settings: settingsList.first)
        }
        let closingBinding = cashFlowClosingBalanceBinding(for: previousSummary.month, settings: settingsList.first)
        return Binding(
            get: { closingBinding.wrappedValue ?? previousSummary.computedFinalBalance },
            set: { closingBinding.wrappedValue = $0 }
        )
    }

    // Editing the final balance records it as the reconciled closing balance for this month.
    private func finalBalanceBinding(for summary: CashFlowMonthSummary) -> Binding<Double> {
        let closingBinding = cashFlowClosingBalanceBinding(for: summary.month, settings: settingsList.first)
        return Binding(
            get: { closingBinding.wrappedValue ?? summary.computedFinalBalance },
            set: { closingBinding.wrappedValue = $0 }
        )
    }

    private func subcategoryBreakdown(for category: TransactionCategory, in summary: CashFlowMonthSummary) -> [CashFlowBreakdownItem]? {
        cashFlowSubcategoryBreakdown(for: category, in: summary.entries)
    }

    @ViewBuilder
    private func categoryRow(_ title: String, category: TransactionCategory, amount: Double, tint: Color, summary: CashFlowMonthSummary) -> some View {
        NavigationLink {
            CategoryTransactionsView(
                title: title,
                category: category,
                month: summary.month,
                entries: summary.entries.filter { $0.category == category },
                properties: properties
            )
        } label: {
            LabeledContent(title) {
                Text(amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                    .foregroundStyle(tint)
            }
        }
        if let breakdown = subcategoryBreakdown(for: category, in: summary) {
            cashFlowBreakdownRows(breakdown)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Cash flow statement", systemImage: "chart.xyaxis.line")
                    .font(.title3.weight(.bold))
                Spacer()
                Menu {
                    Picker("Month", selection: $selectedMonth) {
                        ForEach(monthSummaries) { summary in
                            Text(summary.month.formatted(.dateTime.month(.wide).year())).tag(summary.month)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedMonth.formatted(.dateTime.month(.abbreviated).year()))
                        Image(systemName: "chevron.down")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
                }
            }

            if let summary = selectedSummary {
                LabeledContent("Starting balance") {
                    CurrencyField(title: "Starting balance", value: startingBalanceBinding)
                }
                if hasAnyRent {
                    categoryRow("Rent", category: .rent, amount: summary.rent, tint: .green, summary: summary)
                }
                categoryRow("Income", category: .income, amount: summary.income, tint: .green, summary: summary)
                if hasAnyMortgage {
                    categoryRow("Mortgage", category: .mortgage, amount: -summary.mortgage, tint: .red, summary: summary)
                }
                categoryRow("Expenses", category: .expense, amount: -summary.expenses, tint: .red, summary: summary)
                Divider()
                LabeledContent("Final balance") {
                    CurrencyField(title: "Final balance", value: finalBalanceBinding(for: summary))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(summary.finalBalance >= 0 ? .green : .red)
                }
            } else {
                Text("Add a transaction or a recurring payment to see cash flow here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            NavigationLink {
                CashFlowBreakdownView(properties: properties)
            } label: {
                HStack {
                    Text("View full breakdown")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct CashFlowTransactionEntry: Identifiable {
    let id: UUID
    let property: Property
    let date: Date
    let details: String
    let amount: Double
    let category: TransactionCategory
    let subcategory: String
    // True for a recurring payment's upcoming occurrence that hasn't happened (and so hasn't
    // been materialized into a real Transaction) yet — shown for visibility, but not editable
    // or deletable since there's no underlying Transaction to edit or delete.
    var isProjected: Bool = false
}

// A deterministic id for a projected (not-yet-materialized) occurrence, stable across
// recomputations so SwiftUI list diffing doesn't treat it as a new item every render.
private func projectedTransactionID(recurringID: UUID, date: Date) -> UUID {
    let recurringBytes = recurringID.uuid
    let day = Int64(date.timeIntervalSinceReferenceDate / 86400).bigEndian
    let dayBytes = withUnsafeBytes(of: day) { Array($0) }
    let uuid: uuid_t = (
        recurringBytes.0, recurringBytes.1, recurringBytes.2, recurringBytes.3,
        recurringBytes.4, recurringBytes.5, recurringBytes.6, recurringBytes.7,
        dayBytes[0], dayBytes[1], dayBytes[2], dayBytes[3],
        dayBytes[4], dayBytes[5], dayBytes[6], dayBytes[7]
    )
    return UUID(uuid: uuid)
}

private struct CashFlowMonthSummary: Identifiable {
    let id: Date
    let month: Date
    let entries: [CashFlowTransactionEntry]
    let rent: Double
    let income: Double
    let mortgage: Double
    let expenses: Double
    var startingBalance: Double = 0
    // The real closing balance you report from your bank statement, if any.
    var actualClosingBalance: Double?

    var net: Double { rent + income - mortgage - expenses }
    var computedFinalBalance: Double { startingBalance + net }
    // Positive when the actual balance is higher than the logged transactions explain
    // (unclassified income); negative when it's lower (unclassified expense).
    var unclassifiedAmount: Double { (actualClosingBalance ?? computedFinalBalance) - computedFinalBalance }
    // Prefers the real, reported balance when available, since it's ground truth —
    // this also becomes next month's starting balance.
    var finalBalance: Double { actualClosingBalance ?? computedFinalBalance }
}

// Shared by the Overview card (one month) and the full breakdown (every month), so both
// always agree on the numbers. Walks every month that has activity, a reconciliation
// override, or falls within the last 12 calendar months, in chronological order, so the
// running balance is correct even when transactions predate that window — returns all of
// it (so backdating an expense to any earlier month still shows up), most recent first.
private func cashFlowMonthSummaries(properties: [Property], settings: AppSettings?) -> [CashFlowMonthSummary] {
    var entries: [CashFlowTransactionEntry] = properties.flatMap { property in
        property.transactions.map { transaction in
            CashFlowTransactionEntry(id: transaction.id, property: property, date: transaction.date, details: transaction.details, amount: transaction.amount, category: transaction.category, subcategory: transaction.subcategory)
        }
    }

    let calendar = Calendar.current
    let currentMonthStart = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
    let last12Months = (0..<12).compactMap { offset in
        calendar.date(byAdding: .month, value: -offset, to: currentMonthStart)
    }

    // A recurring payment only gets materialized into a real Transaction once its date
    // arrives (see RecurringTransactionGenerator), so a weekly payment due every Friday would
    // otherwise only show the Fridays that have already passed this month, and something not
    // due until a future month (e.g. an insurance renewal 8 months out) wouldn't show up at
    // all. Project everything from now through a year out, so the whole horizon — including
    // future months once you page forward to them — is represented.
    if let horizonEnd = calendar.date(byAdding: .month, value: 12, to: currentMonthStart) {
        let projectionRange = currentMonthStart...horizonEnd
        for property in properties {
            // Guards against ever double-counting a date that's already a real transaction
            // (e.g. if generation bookkeeping lags behind), by matching on day + name + category,
            // since generated transactions always carry the recurring payment's name verbatim.
            let alreadyMaterialized = Set(property.transactions.map { tx in
                "\(calendar.startOfDay(for: tx.date))|\(tx.details)|\(tx.category.rawValue)"
            })
            // If two recurring payments were accidentally created for the same thing (e.g. a
            // double-tap on Save), they'd otherwise each project their own occurrence on the
            // same date, showing as a duplicate. Only the first one per date+name+category
            // gets shown here — the underlying extra recurring payment still needs deleting
            // in "Manage recurring payments", but at least the cash flow total stops double-counting.
            var projectedSoFar = Set<String>()
            for recurring in property.recurringTransactions where recurring.isActive {
                let signedAmount = recurring.category.isIncome ? abs(recurring.amount) : -abs(recurring.amount)
                let occurrences = RecurringTransactionGenerator.projectedOccurrenceDates(for: recurring, in: projectionRange)
                for occurrence in occurrences {
                    let signature = "\(calendar.startOfDay(for: occurrence))|\(recurring.name)|\(recurring.category.rawValue)"
                    guard !alreadyMaterialized.contains(signature) else { continue }
                    guard projectedSoFar.insert(signature).inserted else { continue }
                    entries.append(CashFlowTransactionEntry(
                        id: projectedTransactionID(recurringID: recurring.id, date: occurrence),
                        property: property,
                        date: occurrence,
                        details: recurring.name,
                        amount: signedAmount,
                        category: recurring.category,
                        subcategory: recurring.subcategory,
                        isProjected: true
                    ))
                }
            }
        }
    }

    let grouped = Dictionary(grouping: entries) { entry in
        calendar.dateInterval(of: .month, for: entry.date)?.start ?? entry.date
    }
    let overrideMonths = settings?.monthlyBalanceOverrides.map(\.month) ?? []
    let allMonths = Set(grouped.keys).union(overrideMonths).union(last12Months).sorted()

    var runningBalance = settings?.cashFlowOpeningBalance ?? 0
    var summaries: [CashFlowMonthSummary] = []
    for month in allMonths {
        let monthEntries = (grouped[month] ?? []).sorted { $0.date < $1.date }
        let rent = monthEntries.filter { $0.category == .rent }.reduce(0) { $0 + $1.amount }
        let income = monthEntries.filter { $0.category == .income }.reduce(0) { $0 + $1.amount }
        let mortgage = monthEntries.filter { $0.category == .mortgage }.reduce(0) { $0 + abs($1.amount) }
        let expenses = monthEntries.filter { $0.category == .expense }.reduce(0) { total, entry in
            total + (entry.amount < 0 ? abs(entry.amount) : 0)
        }
        var summary = CashFlowMonthSummary(id: month, month: month, entries: monthEntries, rent: rent, income: income, mortgage: mortgage, expenses: expenses)
        summary.startingBalance = runningBalance
        summary.actualClosingBalance = settings?.monthlyBalanceOverrides.first { $0.month == month }?.actualClosingBalance
        runningBalance = summary.finalBalance
        summaries.append(summary)
    }

    return summaries.sorted { $0.month > $1.month }
}

// Common income types offered as quick picks (in addition to whatever the user has already
// tagged), since income sources tend to be the same handful of things every month.
private let incomeSubcategoryPresets = ["Salary", "Dividends", "Rent", "Interest", "Bonus"]

private func subcategorySuggestions(for category: TransactionCategory, existing: [String]) -> [String] {
    guard category == .income else { return existing }
    let extras = Set(existing).subtracting(incomeSubcategoryPresets).sorted()
    return incomeSubcategoryPresets + extras
}

// A currency text field that clears itself when focused, rather than letting new keystrokes
// get inserted into the old formatted text (which otherwise turns "typing 500 into £1,200"
// into something like "£1,200500" instead of replacing it).
private struct CurrencyField: View {
    let title: String
    @Binding var value: Double
    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .onAppear { text = Self.format(value) }
            .onChange(of: value) { _, newValue in
                if !isFocused { text = Self.format(newValue) }
            }
            .onChange(of: text) { _, newText in
                // Commits every valid keystroke (not just on blur), so navigating away
                // mid-edit — which doesn't always fire the focus-lost handler below in
                // time — still keeps whatever was last typed instead of discarding it.
                if isFocused, let parsed = Double(newText) {
                    value = parsed
                }
            }
            .onChange(of: isFocused) { _, focused in
                if focused {
                    text = ""
                } else {
                    value = Double(text) ?? value
                    text = Self.format(value)
                }
            }
            .toolbar {
                // Decimal pad has no minus key, so this is the only way to enter a
                // negative balance (e.g. an overdraft).
                ToolbarItemGroup(placement: .keyboard) {
                    Button {
                        toggleSign()
                    } label: {
                        Image(systemName: "plusminus")
                    }
                    Spacer()
                }
            }
    }

    private func toggleSign() {
        if text.hasPrefix("-") {
            text.removeFirst()
        } else {
            text = "-" + text
        }
    }

    private static func format(_ value: Double) -> String {
        value.formatted(.currency(code: "GBP").precision(.fractionLength(0)))
    }
}

// One row of a cash flow breakdown: a subcategory (or, if untagged, a description) and its
// total, plus the individual descriptions that make it up when it's a real subcategory.
private struct CashFlowBreakdownItem: Identifiable {
    var id: String { name }
    let name: String
    let amount: Double
    let children: [(name: String, amount: Double)]
}

// Subtotals for one category within a month's entries. For expenses, breaks down to the
// lowest classification available for each entry: its subcategory if tagged, otherwise its
// description (so nothing gets lumped into one opaque "Uncategorized" total). Each tagged
// subcategory also lists the individual descriptions beneath it (e.g. "Leisure" -> "Karate").
// For every other category, only breaks down when at least one entry has been tagged with a
// subcategory, since those typically have a single entry per month and a forced breakdown
// would just duplicate the row. Returns nil (hiding the breakdown) when there's nothing to show.
private func cashFlowSubcategoryBreakdown(for category: TransactionCategory, in entries: [CashFlowTransactionEntry]) -> [CashFlowBreakdownItem]? {
    let categoryEntries = entries.filter { $0.category == category }
    guard !categoryEntries.isEmpty else { return nil }
    guard category == .expense || categoryEntries.contains(where: { !$0.subcategory.isEmpty }) else { return nil }
    let grouped = Dictionary(grouping: categoryEntries) { entry -> String in
        entry.subcategory.isEmpty ? (entry.details.isEmpty ? "Uncategorized" : entry.details) : entry.subcategory
    }
    return grouped
        .map { name, groupEntries -> CashFlowBreakdownItem in
            let isTaggedSubcategory = groupEntries.contains { !$0.subcategory.isEmpty }
            let children: [(name: String, amount: Double)] = isTaggedSubcategory
                ? Dictionary(grouping: groupEntries) { $0.details.isEmpty ? "Uncategorized" : $0.details }
                    .map { (name: $0.key, amount: $0.value.reduce(0) { $0 + $1.amount }) }
                    .sorted { $0.name < $1.name }
                : []
            return CashFlowBreakdownItem(name: name, amount: groupEntries.reduce(0) { $0 + $1.amount }, children: children)
        }
        .sorted { $0.name < $1.name }
}

@ViewBuilder
private func cashFlowBreakdownRows(_ breakdown: [CashFlowBreakdownItem]) -> some View {
    ForEach(breakdown) { item in
        LabeledContent(item.name) {
            Text(item.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, 16)

        ForEach(item.children, id: \.name) { child in
            LabeledContent(child.name) {
                Text(child.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.leading, 32)
        }
    }
}

// Shared by the Overview card and the full breakdown so editing the opening balance from
// either place updates the same underlying value.
private func cashFlowOpeningBalanceBinding(settings: AppSettings?) -> Binding<Double> {
    Binding(
        get: { settings?.cashFlowOpeningBalance ?? 0 },
        set: { settings?.cashFlowOpeningBalance = $0 }
    )
}

// Shared by the Overview card and the full breakdown. Setting this records (or clears) the
// reconciled real closing balance for a month, which also becomes next month's starting
// balance via cashFlowMonthSummaries's running balance chain.
private func cashFlowClosingBalanceBinding(for month: Date, settings: AppSettings?) -> Binding<Double?> {
    Binding(
        get: {
            settings?.monthlyBalanceOverrides.first { $0.month == month }?.actualClosingBalance
        },
        set: { newValue in
            guard let settings else { return }
            if let newValue {
                if let index = settings.monthlyBalanceOverrides.firstIndex(where: { $0.month == month }) {
                    settings.monthlyBalanceOverrides[index].actualClosingBalance = newValue
                } else {
                    settings.monthlyBalanceOverrides.append(MonthlyBalanceOverride(month: month, actualClosingBalance: newValue))
                }
            } else {
                settings.monthlyBalanceOverrides.removeAll { $0.month == month }
            }
        }
    )
}

private struct CashFlowBreakdownView: View {
    let properties: [Property]
    @Query private var settingsList: [AppSettings]
    @State private var showingImportStatement = false
    @State private var showingAddTransaction = false
    @State private var showingAddRecurring = false
    @State private var showingManageRecurring = false
    @State private var showingReconcilePeriod = false

    private var hasAnyMortgage: Bool {
        properties.contains { $0.hasMortgage }
    }

    private var hasAnyRent: Bool {
        properties.contains { $0.category == .buyToLet }
    }

    private var openingBalanceBinding: Binding<Double> {
        cashFlowOpeningBalanceBinding(settings: settingsList.first)
    }

    private func actualClosingBalanceBinding(for month: Date) -> Binding<Double?> {
        cashFlowClosingBalanceBinding(for: month, settings: settingsList.first)
    }

    private var monthSummaries: [CashFlowMonthSummary] {
        cashFlowMonthSummaries(properties: properties, settings: settingsList.first)
    }

    private var entries: [CashFlowTransactionEntry] {
        monthSummaries.flatMap(\.entries)
    }

    private func deleteTransaction(_ entry: CashFlowTransactionEntry) {
        entry.property.transactions.removeAll { $0.id == entry.id }
    }

    private func subcategoryBreakdown(for category: TransactionCategory, in summary: CashFlowMonthSummary) -> [CashFlowBreakdownItem]? {
        cashFlowSubcategoryBreakdown(for: category, in: summary.entries)
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Opening balance") {
                    CurrencyField(title: "Opening balance", value: openingBalanceBinding)
                }
            } footer: {
                Text("Set this to your real starting bank balance so the running balance below is accurate.")
            }

            ForEach(monthSummaries) { summary in
                    Section {
                        LabeledContent("Starting balance") {
                            Text(summary.startingBalance, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        }
                        if hasAnyRent {
                            NavigationLink {
                                CategoryTransactionsView(
                                    title: "Rent",
                                    category: .rent,
                                    month: summary.month,
                                    entries: summary.entries.filter { $0.category == .rent },
                                    properties: properties
                                )
                            } label: {
                                LabeledContent("Rent") {
                                    Text(summary.rent, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                        .foregroundStyle(.green)
                                }
                            }
                            if let breakdown = subcategoryBreakdown(for: .rent, in: summary) {
                                cashFlowBreakdownRows(breakdown)
                            }
                        }
                        NavigationLink {
                            CategoryTransactionsView(
                                title: "Income",
                                category: .income,
                                month: summary.month,
                                entries: summary.entries.filter { $0.category == .income },
                                properties: properties
                            )
                        } label: {
                            LabeledContent("Income") {
                                Text(summary.income, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                    .foregroundStyle(.green)
                            }
                        }
                        if let breakdown = subcategoryBreakdown(for: .income, in: summary) {
                            cashFlowBreakdownRows(breakdown)
                        }
                        if hasAnyMortgage {
                            NavigationLink {
                                CategoryTransactionsView(
                                    title: "Mortgage",
                                    category: .mortgage,
                                    month: summary.month,
                                    entries: summary.entries.filter { $0.category == .mortgage },
                                    properties: properties
                                )
                            } label: {
                                LabeledContent("Mortgage") {
                                    Text(-summary.mortgage, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                        .foregroundStyle(.red)
                                }
                            }
                            if let breakdown = subcategoryBreakdown(for: .mortgage, in: summary) {
                                cashFlowBreakdownRows(breakdown)
                            }
                        }
                        NavigationLink {
                            CategoryTransactionsView(
                                title: "Expenses",
                                category: .expense,
                                month: summary.month,
                                entries: summary.entries.filter { $0.category == .expense },
                                properties: properties
                            )
                        } label: {
                            LabeledContent("Expenses") {
                                Text(-summary.expenses, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                    .foregroundStyle(.red)
                            }
                        }
                        if let breakdown = subcategoryBreakdown(for: .expense, in: summary) {
                            cashFlowBreakdownRows(breakdown)
                        }

                        let closingBinding = actualClosingBalanceBinding(for: summary.month)
                        Toggle("Reconcile with actual balance", isOn: Binding(
                            get: { closingBinding.wrappedValue != nil },
                            set: { isOn in closingBinding.wrappedValue = isOn ? summary.computedFinalBalance : nil }
                        ))

                        if closingBinding.wrappedValue != nil {
                            LabeledContent("Actual closing balance") {
                                CurrencyField(
                                    title: "Actual closing balance",
                                    value: Binding(get: { closingBinding.wrappedValue ?? 0 }, set: { closingBinding.wrappedValue = $0 })
                                )
                            }
                            LabeledContent(summary.unclassifiedAmount < 0 ? "Unclassified expense" : "Unclassified income") {
                                Text(summary.unclassifiedAmount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                    .foregroundStyle(summary.unclassifiedAmount >= 0 ? .green : .red)
                            }
                        }

                        LabeledContent("Final balance") {
                            Text(summary.finalBalance, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(summary.finalBalance >= 0 ? .green : .red)
                        }

                        ForEach(summary.entries) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(entry.details)
                                        .font(.subheadline)
                                    Spacer()
                                    Text(entry.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                        .foregroundStyle(entry.amount >= 0 ? .green : .red)
                                }
                                Text("\(entry.property.displayName)\(entry.subcategory.isEmpty ? "" : " · \(entry.subcategory)") · \(entry.category.rawValue) · \(entry.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                deleteTransaction(summary.entries[index])
                            }
                        }
                    } header: {
                        Text(summary.month.formatted(.dateTime.month(.wide).year()))
                    }
                }
        }
        .navigationTitle("Cash Flow")
        .toolbar {
            ToolbarItem {
                Menu {
                    Button {
                        showingAddTransaction = true
                    } label: {
                        Label("Add transaction", systemImage: "plus")
                    }
                    Button {
                        showingAddRecurring = true
                    } label: {
                        Label("Add recurring payment", systemImage: "repeat")
                    }
                    Button {
                        showingManageRecurring = true
                    } label: {
                        Label("Manage recurring payments", systemImage: "list.bullet")
                    }
                    Button {
                        showingReconcilePeriod = true
                    } label: {
                        Label("Cash flow for a period", systemImage: "calendar.badge.clock")
                    }
                    Button {
                        showingImportStatement = true
                    } label: {
                        Label("Import bank statement", systemImage: "doc.text.magnifyingglass")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingImportStatement) {
            ImportStatementView()
        }
        .sheet(isPresented: $showingAddTransaction) {
            AddTransactionView(properties: properties)
        }
        .sheet(isPresented: $showingAddRecurring) {
            AddRecurringTransactionView(properties: properties)
        }
        .sheet(isPresented: $showingReconcilePeriod) {
            CashFlowForPeriodView(properties: properties)
        }
        .sheet(isPresented: $showingManageRecurring) {
            RecurringTransactionsListView(properties: properties)
        }
    }
}

private struct AddTransactionView: View {
    let properties: [Property]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var selectedPropertyID: UUID?
    @State private var details = ""
    @State private var amountText = ""
    @State private var category: TransactionCategory = .expense
    @State private var subcategory = ""
    @State private var date = Date.now
    @State private var isRecurring = false
    @State private var frequency: RecurrenceFrequency = .monthly

    init(properties: [Property], defaultCategory: TransactionCategory = .expense, defaultDate: Date = .now) {
        self.properties = properties
        _selectedPropertyID = State(initialValue: properties.count == 1 ? properties.first?.id : nil)
        _category = State(initialValue: defaultCategory)
        _date = State(initialValue: defaultDate)
    }

    private var existingSubcategories: [String] {
        let tagged = Set(properties.flatMap(\.transactions).map(\.subcategory).filter { !$0.isEmpty }).sorted()
        return subcategorySuggestions(for: category, existing: tagged)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Transaction") {
                    if properties.count > 1 {
                        Picker("Property", selection: $selectedPropertyID) {
                            Text("Choose a property").tag(Optional<UUID>.none)
                            ForEach(properties) { property in
                                Text(property.displayName).tag(Optional(property.id))
                            }
                        }
                    } else if let property = properties.first {
                        LabeledContent("Property", value: property.displayName)
                    }
                    TextField("Description", text: $details)
                    TextField("Amount", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("Category", selection: $category) {
                        ForEach(TransactionCategory.allCases, id: \.self) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                    TextField("Subcategory (optional, e.g. Utilities)", text: $subcategory)
                    if !existingSubcategories.isEmpty {
                        Picker("Existing subcategories", selection: $subcategory) {
                            Text("None").tag("")
                            ForEach(existingSubcategories, id: \.self) { existing in
                                Text(existing).tag(existing)
                            }
                        }
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)

                    Toggle("Make this recurring", isOn: $isRecurring)
                    if isRecurring {
                        Picker("Repeats", selection: $frequency) {
                            ForEach(RecurrenceFrequency.allCases, id: \.self) { frequency in
                                Text(frequency.rawValue).tag(frequency)
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Transaction")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let propertyID = selectedPropertyID,
                              let property = properties.first(where: { $0.id == propertyID }),
                              let magnitude = Double(amountText) else { return }
                        let signedAmount = category.isIncome ? abs(magnitude) : -abs(magnitude)
                        property.transactions.append(Transaction(date: date, details: details, amount: signedAmount, category: category, subcategory: subcategory))
                        if isRecurring {
                            property.recurringTransactions.append(RecurringTransaction(
                                name: details,
                                amount: magnitude,
                                category: category,
                                subcategory: subcategory,
                                frequency: frequency,
                                startDate: date,
                                lastGeneratedDate: date
                            ))
                            RecurringTransactionGenerator.generateDueTransactions(in: [property])
                        }
                        try? modelContext.save()
                        dismiss()
                    }
                    .disabled(selectedPropertyID == nil || details.isEmpty || Double(amountText) == nil)
                }
            }
        }
    }
}

private struct CategoryTransactionsView: View {
    let title: String
    let category: TransactionCategory
    let month: Date
    let entries: [CashFlowTransactionEntry]
    let properties: [Property]
    @Environment(\.dismiss) private var dismiss
    @State private var showingAddTransaction = false
    @State private var editingEntry: CashFlowTransactionEntry?
    @State private var showingClearAllConfirmation = false
    @State private var showingNothingToClearAlert = false

    private func delete(_ entry: CashFlowTransactionEntry) {
        guard !entry.isProjected else { return }
        entry.property.transactions.removeAll { $0.id == entry.id }
    }

    // Clears every real transaction in this category across all time (not just this month),
    // since duplicates from a misconfigured recurring payment tend to span many months —
    // operates directly on the live properties rather than the month-scoped `entries` snapshot,
    // so it can't silently no-op if that snapshot is ever stale. If nothing was actually
    // deleted, the "duplicates" being seen are upcoming projections, not saved transactions,
    // so there's nothing here to clear — surface that instead of silently doing nothing.
    private func clearAll() {
        var deletedAny = false
        for property in properties {
            let before = property.transactions.count
            property.transactions.removeAll { $0.category == category }
            if property.transactions.count != before { deletedAny = true }
        }
        if deletedAny {
            dismiss()
        } else {
            showingNothingToClearAlert = true
        }
    }

    var body: some View {
        List {
            if entries.isEmpty {
                Text("No \(category.rawValue.lowercased()) transactions this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
                    if entry.isProjected {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.details.isEmpty ? "Untitled" : entry.details)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(entry.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                    .foregroundStyle(.secondary)
                            }
                            Text("\(entry.property.displayName)\(entry.subcategory.isEmpty ? "" : " · \(entry.subcategory)") · \(entry.date.formatted(date: .abbreviated, time: .omitted)) · Upcoming")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .deleteDisabled(true)
                    } else {
                        Button {
                            editingEntry = entry
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(entry.details.isEmpty ? "Untitled" : entry.details)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(entry.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                        .foregroundStyle(entry.amount >= 0 ? .green : .red)
                                }
                                Text("\(entry.property.displayName)\(entry.subcategory.isEmpty ? "" : " · \(entry.subcategory)") · \(entry.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onDelete { offsets in
                    for index in offsets {
                        delete(entries[index])
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem {
                Menu {
                    Button {
                        showingAddTransaction = true
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                    Button(role: .destructive) {
                        showingClearAllConfirmation = true
                    } label: {
                        Label("Clear all \(category.rawValue.lowercased()) history", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            "Delete every \(category.rawValue.lowercased()) transaction, in every month, for this property? This can't be undone.",
            isPresented: $showingClearAllConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) {
                clearAll()
            }
        }
        .alert("Nothing to delete", isPresented: $showingNothingToClearAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("What you're seeing is an upcoming occurrence of a recurring payment, not a saved transaction yet, so there's nothing to clear. If it looks duplicated, remove the extra one in \"Manage recurring payments\" instead.")
        }
        .sheet(isPresented: $showingAddTransaction) {
            AddTransactionView(properties: properties, defaultCategory: category, defaultDate: month)
        }
        .sheet(item: $editingEntry) { entry in
            EditTransactionView(property: entry.property, transactionID: entry.id)
        }
    }
}

private struct EditTransactionView: View {
    let property: Property
    let transactionID: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var details = ""
    @State private var amountText = ""
    @State private var category: TransactionCategory = .expense
    @State private var subcategory = ""
    @State private var date = Date.now
    @State private var isRecurring = false
    @State private var frequency: RecurrenceFrequency = .monthly
    @State private var showingDeleteConfirmation = false

    private var index: Int? {
        property.transactions.firstIndex { $0.id == transactionID }
    }

    private var existingSubcategories: [String] {
        let tagged = Set(property.transactions.map(\.subcategory).filter { !$0.isEmpty }).sorted()
        return subcategorySuggestions(for: category, existing: tagged)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Transaction") {
                    LabeledContent("Property", value: property.displayName)
                    TextField("Description", text: $details)
                    TextField("Amount", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("Category", selection: $category) {
                        ForEach(TransactionCategory.allCases, id: \.self) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                    TextField("Subcategory (optional, e.g. Utilities)", text: $subcategory)
                    if !existingSubcategories.isEmpty {
                        Picker("Existing subcategories", selection: $subcategory) {
                            Text("None").tag("")
                            ForEach(existingSubcategories, id: \.self) { existing in
                                Text(existing).tag(existing)
                            }
                        }
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)

                    Toggle("Make this recurring", isOn: $isRecurring)
                    if isRecurring {
                        Picker("Repeats", selection: $frequency) {
                            ForEach(RecurrenceFrequency.allCases, id: \.self) { frequency in
                                Text(frequency.rawValue).tag(frequency)
                            }
                        }
                    }
                }

                Section {
                    Button("Delete transaction", role: .destructive) {
                        showingDeleteConfirmation = true
                    }
                }
            }
            .navigationTitle("Edit Transaction")
            .onAppear(perform: load)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(details.isEmpty || Double(amountText) == nil)
                }
            }
            .confirmationDialog(
                "Delete this transaction?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    property.transactions.removeAll { $0.id == transactionID }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
        }
    }

    private func load() {
        guard let index else { return }
        let transaction = property.transactions[index]
        details = transaction.details
        amountText = String(format: "%.2f", abs(transaction.amount))
        category = transaction.category
        subcategory = transaction.subcategory
        date = transaction.date
    }

    private func save() {
        guard let index, let magnitude = Double(amountText) else { return }
        let signedAmount = category.isIncome ? abs(magnitude) : -abs(magnitude)
        property.transactions[index].details = details
        property.transactions[index].amount = signedAmount
        property.transactions[index].category = category
        property.transactions[index].subcategory = subcategory
        property.transactions[index].date = date
        if isRecurring {
            property.recurringTransactions.append(RecurringTransaction(
                name: details,
                amount: magnitude,
                category: category,
                subcategory: subcategory,
                frequency: frequency,
                startDate: date,
                lastGeneratedDate: date
            ))
            RecurringTransactionGenerator.generateDueTransactions(in: [property])
        }
        try? modelContext.save()
        dismiss()
    }
}

private struct AddRecurringTransactionView: View {
    let properties: [Property]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var selectedPropertyID: UUID?
    @State private var name = ""
    @State private var amountText = ""
    @State private var category: TransactionCategory = .expense
    @State private var subcategory = ""
    @State private var frequency: RecurrenceFrequency = .monthly
    @State private var startDate = Date.now

    init(properties: [Property]) {
        self.properties = properties
        _selectedPropertyID = State(initialValue: properties.count == 1 ? properties.first?.id : nil)
    }

    private var existingSubcategories: [String] {
        let tagged = Set(properties.flatMap(\.transactions).map(\.subcategory).filter { !$0.isEmpty }).sorted()
        return subcategorySuggestions(for: category, existing: tagged)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Recurring payment") {
                    if properties.count > 1 {
                        Picker("Property", selection: $selectedPropertyID) {
                            Text("Choose a property").tag(Optional<UUID>.none)
                            ForEach(properties) { property in
                                Text(property.displayName).tag(Optional(property.id))
                            }
                        }
                    } else if let property = properties.first {
                        LabeledContent("Property", value: property.displayName)
                    }
                    TextField("Name (e.g. Wages, Rent)", text: $name)
                    TextField("Amount", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("Category", selection: $category) {
                        ForEach(TransactionCategory.allCases, id: \.self) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                    TextField("Subcategory (optional, e.g. Utilities)", text: $subcategory)
                    if !existingSubcategories.isEmpty {
                        Picker("Existing subcategories", selection: $subcategory) {
                            Text("None").tag("")
                            ForEach(existingSubcategories, id: \.self) { existing in
                                Text(existing).tag(existing)
                            }
                        }
                    }
                    Picker("Repeats", selection: $frequency) {
                        ForEach(RecurrenceFrequency.allCases, id: \.self) { frequency in
                            Text(frequency.rawValue).tag(frequency)
                        }
                    }
                    DatePicker("Starting", selection: $startDate, displayedComponents: .date)
                }
            }
            .navigationTitle("New Recurring Payment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let propertyID = selectedPropertyID,
                              let property = properties.first(where: { $0.id == propertyID }),
                              let magnitude = Double(amountText) else { return }
                        property.recurringTransactions.append(RecurringTransaction(
                            name: name,
                            amount: abs(magnitude),
                            category: category,
                            subcategory: subcategory,
                            frequency: frequency,
                            startDate: startDate
                        ))
                        RecurringTransactionGenerator.generateDueTransactions(in: [property])
                        try? modelContext.save()
                        dismiss()
                    }
                    .disabled(selectedPropertyID == nil || name.isEmpty || Double(amountText) == nil)
                }
            }
        }
    }
}

private struct RecurringTransactionsListView: View {
    let properties: [Property]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    private struct RecurringEntry: Identifiable {
        let id: UUID
        let property: Property
        let recurring: RecurringTransaction
    }

    private var entries: [RecurringEntry] {
        properties.flatMap { property in
            property.recurringTransactions.map { RecurringEntry(id: $0.id, property: property, recurring: $0) }
        }
    }

    private func isActiveBinding(for entry: RecurringEntry) -> Binding<Bool> {
        Binding(
            get: { entry.recurring.isActive },
            set: { newValue in
                guard let index = entry.property.recurringTransactions.firstIndex(where: { $0.id == entry.id }) else { return }
                entry.property.recurringTransactions[index].isActive = newValue
            }
        )
    }

    private func delete(_ entry: RecurringEntry) {
        entry.property.recurringTransactions.removeAll { $0.id == entry.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Text("No recurring payments yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(entry.recurring.name)
                                    .font(.body.weight(.semibold))
                                Spacer()
                                Text(entry.recurring.amount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                    .foregroundStyle(entry.recurring.category.isIncome ? .green : .red)
                            }
                            Text("\(entry.property.displayName)\(entry.recurring.subcategory.isEmpty ? "" : " · \(entry.recurring.subcategory)") · \(entry.recurring.category.rawValue) · \(entry.recurring.frequency.rawValue)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Toggle("Active", isOn: isActiveBinding(for: entry))
                                .font(.caption)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            delete(entries[index])
                        }
                    }
                }
            }
            .navigationTitle("Recurring Payments")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        try? modelContext.save()
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct CashFlowForPeriodView: View {
    let properties: [Property]
    @Environment(\.dismiss) private var dismiss

    @State private var startDate = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var endDate = Date.now
    @State private var isReconciling = false
    @State private var openingBalanceText = ""
    @State private var closingBalanceText = ""

    private var openingBalance: Double { Double(openingBalanceText) ?? 0 }
    private var closingBalance: Double { Double(closingBalanceText) ?? 0 }

    private var totals: RecurringTransactionGenerator.CategoryTotals {
        guard startDate <= endDate else { return RecurringTransactionGenerator.CategoryTotals() }
        return RecurringTransactionGenerator.totals(for: properties, in: startDate...endDate)
    }

    private var expectedChange: Double { totals.net }
    private var actualChange: Double { closingBalance - openingBalance }
    private var unclassifiedAmount: Double { actualChange - expectedChange }

    private var hasAnyRent: Bool {
        properties.contains { $0.category == .buyToLet }
    }

    private var hasAnyMortgage: Bool {
        properties.contains { $0.hasMortgage }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Period") {
                    DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                    DatePicker("End date", selection: $endDate, displayedComponents: .date)
                }

                Section {
                    if hasAnyRent {
                        LabeledContent("Rent") {
                            Text(totals.rent, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                .foregroundStyle(.green)
                        }
                    }
                    LabeledContent("Income") {
                        Text(totals.income, format: .currency(code: "GBP").precision(.fractionLength(0)))
                            .foregroundStyle(.green)
                    }
                    if hasAnyMortgage {
                        LabeledContent("Mortgage") {
                            Text(-totals.mortgage, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                .foregroundStyle(.red)
                        }
                    }
                    LabeledContent("Expenses") {
                        Text(-totals.expense, format: .currency(code: "GBP").precision(.fractionLength(0)))
                            .foregroundStyle(.red)
                    }
                    LabeledContent("Net cash flow") {
                        Text(expectedChange, format: .currency(code: "GBP").precision(.fractionLength(0)))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(expectedChange >= 0 ? .green : .red)
                    }
                } header: {
                    Text("Cash flow for this period")
                } footer: {
                    Text("Includes logged transactions plus any active recurring payments projected across this period, even if they haven't been generated yet.")
                }

                Section {
                    Toggle("Reconcile with actual bank balance", isOn: $isReconciling)
                } footer: {
                    Text("Optional — compare against the real balance on your statement to catch anything not logged in the app.")
                }

                if isReconciling {
                    Section("Balances") {
                        LabeledContent("Opening balance (at start date)") {
                            TextField("Opening balance", text: $openingBalanceText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                        LabeledContent("Closing balance (at end date)") {
                            TextField("Closing balance", text: $closingBalanceText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }

                    Section {
                        LabeledContent("Expected change") {
                            Text(expectedChange, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        }
                        LabeledContent("Actual change") {
                            Text(actualChange, format: .currency(code: "GBP").precision(.fractionLength(0)))
                        }
                        LabeledContent(unclassifiedAmount < 0 ? "Unclassified expense" : "Unclassified income") {
                            Text(unclassifiedAmount, format: .currency(code: "GBP").precision(.fractionLength(0)))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(unclassifiedAmount >= 0 ? .green : .red)
                        }
                    }
                }
            }
            .navigationTitle("Cash Flow for Period")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct LoanToValueCard: View {
    let properties: [Property]
    @State private var selectedProperty: Property?

    private struct Entry: Identifiable {
        let id: UUID
        let property: Property
        let name: String
        let loanToValue: Double
    }

    private var entries: [Entry] {
        properties
            .compactMap { property -> Entry? in
                guard let loanToValue = property.loanToValue else { return nil }
                return Entry(id: property.id, property: property, name: property.displayName, loanToValue: loanToValue)
            }
            .sorted { $0.loanToValue > $1.loanToValue }
    }

    private var mortgageFreeCount: Int {
        properties.filter { $0.marketValue > 0 && $0.mortgageBalance == 0 }.count
    }

    private func color(for loanToValue: Double) -> Color {
        if loanToValue > 0.8 { return .red }
        if loanToValue > 0.6 { return .orange }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Loan to value", systemImage: "chart.bar.fill")
                .font(.title3.weight(.bold))

            if entries.isEmpty {
                Text("Add a market value and outstanding mortgage balance to a property to compare loan-to-value here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(entries) { entry in
                        BarMark(
                            x: .value("Loan to value", entry.loanToValue),
                            y: .value("Property", entry.name)
                        )
                        .foregroundStyle(color(for: entry.loanToValue))
                        .cornerRadius(4)
                        .annotation(position: .trailing) {
                            Text(entry.loanToValue, format: .percent.precision(.fractionLength(0)))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    RuleMark(x: .value("Typical limit", 0.8))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .trailing) {
                            Text("80% limit")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                }
                .chartXScale(domain: 0...1)
                .chartXAxis(.hidden)
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let plotFrame = proxy.plotFrame else { return }
                                let origin = geometry[plotFrame].origin
                                guard let name: String = proxy.value(atY: location.y - origin.y) else { return }
                                selectedProperty = entries.first { $0.name == name }?.property
                            }
                    }
                }
                .frame(height: CGFloat(entries.count) * 36 + 20)

                HStack(spacing: 12) {
                    loanToValueLegendItem(color: .green, label: "Under 60%")
                    loanToValueLegendItem(color: .orange, label: "60–80%")
                    loanToValueLegendItem(color: .red, label: "Over 80%")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if mortgageFreeCount > 0 {
                Text("\(mortgageFreeCount) \(mortgageFreeCount == 1 ? "property is" : "properties are") owned outright with no mortgage, so \(mortgageFreeCount == 1 ? "it isn't" : "they aren't") shown above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .navigationDestination(item: $selectedProperty) { property in
            EditablePropertyDetailView(property: property)
        }
    }

    private func loanToValueLegendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
        }
    }
}

private struct YieldComparisonChart: View {
    let grossYield: Double
    let netYield: Double

    private struct Stage: Identifiable {
        let id = UUID()
        let name: String
        let value: Double
        let isNet: Bool
    }

    private var stages: [Stage] {
        [
            Stage(name: "Gross", value: grossYield, isNet: false),
            Stage(name: "Net", value: netYield, isNet: true)
        ]
    }

    private var chartUpperBound: Double {
        max(grossYield, netYield, 0.01) * 1.3
    }

    var body: some View {
        Chart(stages) { stage in
            BarMark(
                x: .value("Stage", stage.name),
                y: .value("Yield", stage.value),
                width: .fixed(28)
            )
            .foregroundStyle(.indigo.opacity(stage.isNet ? 0.5 : 1))
            .cornerRadius(4)
            .annotation(position: .top) {
                Text(stage.value, format: .percent.precision(.fractionLength(1)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .chartYScale(domain: 0...chartUpperBound)
        .chartYAxis(.hidden)
        .frame(height: 120)
    }
}

private struct YieldLeakageMeter: View {
    let grossYield: Double
    let netYield: Double

    private var leakage: Double {
        grossYield - netYield
    }

    private var keptFraction: Double {
        guard grossYield > 0 else { return 0 }
        return min(max(netYield / grossYield, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.indigo.opacity(0.15))
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.indigo)
                        .frame(width: geometry.size.width * keptFraction)
                }
            }
            .frame(height: 12)

            HStack {
                Label("Net yield kept", systemImage: "circle.fill")
                    .labelStyle(.titleOnly)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                if leakage > 0 {
                    Text("\(Text(leakage, format: .percent.precision(.fractionLength(1)))) leaking to costs")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

private struct HomePropertyRow: View {
    let property: Property

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "house.fill")
                .font(.title3)
                .foregroundStyle(.indigo)
                .frame(width: 42, height: 42)
                .background(.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(property.displayName)
                    .font(.body.weight(.semibold))
                if !property.city.isEmpty {
                    Text(property.city)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

#Preview {
    ContentView(selectedMode: .constant(.residential))
}
