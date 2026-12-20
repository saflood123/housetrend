import Foundation
import PDFKit
import SwiftData
import SwiftUI

enum CostFrequency: String, Codable, Equatable, CaseIterable {
    case monthly = "Monthly"
    case yearly = "Yearly"
}

enum PropertyCategory: String, Codable, Equatable, CaseIterable {
    case residential = "Residential"
    case buyToLet = "Buy to let"
}

struct Expense: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var amount = 0.0
    var frequency: CostFrequency = .monthly

    var monthlyAmount: Double {
        frequency == .monthly ? amount : amount / 12
    }
}

// What's for dinner on a given day, shown on the Residential tab.
struct DinnerPlan: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date = .now
    var meal = ""
}

// A single utility meter reading (electricity, gas, water, or any custom meter the user
// names), shown on the Home (Residential) tab to track usage over time.
struct MeterReading: Identifiable, Codable, Equatable {
    var id = UUID()
    var meterName: String = ""
    var date: Date = .now
    var reading: Double = 0.0
    // What was billed/paid for usage up to this reading (optional — 0 means not entered).
    var cost: Double = 0.0
    var notes: String = ""

    init(
        id: UUID = UUID(),
        meterName: String = "",
        date: Date = .now,
        reading: Double = 0.0,
        cost: Double = 0.0,
        notes: String = ""
    ) {
        self.id = id
        self.meterName = meterName
        self.date = date
        self.reading = reading
        self.cost = cost
        self.notes = notes
    }

    // Custom decoding so readings saved before `cost` existed don't crash on launch —
    // Codable's synthesized decoder treats every non-optional field as required even when
    // it has a default value, so a missing key has to be handled explicitly here instead.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        meterName = try container.decode(String.self, forKey: .meterName)
        date = try container.decode(Date.self, forKey: .date)
        reading = try container.decode(Double.self, forKey: .reading)
        cost = try container.decodeIfPresent(Double.self, forKey: .cost) ?? 0.0
        notes = try container.decode(String.self, forKey: .notes)
    }
}

// A recurring daily reminder (e.g. "Pick up child", "Take tablet") shown on the Residential
// tab — not tied to any due date, just a time of day and which weekdays it applies to.
struct Reminder: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var time: Date = .now
    // Calendar.Component.weekday values: 1 = Sunday ... 7 = Saturday.
    var activeWeekdays: Set<Int> = Set(1...7)
    var isActive = true
    // When false, oneTimeDate is used instead of activeWeekdays — a single
    // notification on that specific date, not a recurring weekly one.
    var isRepeating = true
    var oneTimeDate: Date = .now

    init(
        id: UUID = UUID(),
        title: String = "",
        time: Date = .now,
        activeWeekdays: Set<Int> = Set(1...7),
        isActive: Bool = true,
        isRepeating: Bool = true,
        oneTimeDate: Date = .now
    ) {
        self.id = id
        self.title = title
        self.time = time
        self.activeWeekdays = activeWeekdays
        self.isActive = isActive
        self.isRepeating = isRepeating
        self.oneTimeDate = oneTimeDate
    }

    // Custom decoding so reminders saved before isRepeating/oneTimeDate existed don't
    // crash on launch — Codable's synthesized decoder treats every non-optional field
    // as required even when it has a default value, so missing keys have to be
    // handled explicitly here instead (same pattern as Insurance/MeterReading above).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        time = try container.decode(Date.self, forKey: .time)
        activeWeekdays = try container.decode(Set<Int>.self, forKey: .activeWeekdays)
        isActive = try container.decode(Bool.self, forKey: .isActive)
        isRepeating = try container.decodeIfPresent(Bool.self, forKey: .isRepeating) ?? true
        oneTimeDate = try container.decodeIfPresent(Date.self, forKey: .oneTimeDate) ?? .now
    }
}

// A personal insurance policy (home, pet, travel, etc.) tracked in its own section of the
// app. Belongs to exactly one side — Residential or Buy to let — never both, since those
// are kept as fully separate, standalone halves of the app with no crossover. Optionally
// also mirrored into a property's cash flow as a recurring expense (see
// cashFlowPropertyID/cashFlowRecurringID), but tracking the policy itself — renewal date,
// provider, policy number — never depends on that.
struct Insurance: Identifiable, Codable, Equatable {
    var id = UUID()
    var category: PropertyCategory = .residential
    var type = ""
    var provider = ""
    var policyNumber = ""
    var premium = 0.0
    var frequency: CostFrequency = .yearly
    var expiryDate: Date?
    var details = ""
    // Set when this policy's premium is mirrored into a property's cash flow as a recurring
    // expense. cashFlowRecurringID points at the RecurringTransaction so it can be kept in
    // sync (or removed) as the policy changes.
    var cashFlowPropertyID: UUID?
    var cashFlowRecurringID: UUID?

    init(
        id: UUID = UUID(),
        category: PropertyCategory = .residential,
        type: String = "",
        provider: String = "",
        policyNumber: String = "",
        premium: Double = 0.0,
        frequency: CostFrequency = .yearly,
        expiryDate: Date? = nil,
        details: String = "",
        cashFlowPropertyID: UUID? = nil,
        cashFlowRecurringID: UUID? = nil
    ) {
        self.id = id
        self.category = category
        self.type = type
        self.provider = provider
        self.policyNumber = policyNumber
        self.premium = premium
        self.frequency = frequency
        self.expiryDate = expiryDate
        self.details = details
        self.cashFlowPropertyID = cashFlowPropertyID
        self.cashFlowRecurringID = cashFlowRecurringID
    }

    // Custom decoding so policies saved before `category` existed don't crash on launch —
    // Codable's synthesized decoder treats every non-optional field as required even when
    // it has a default value, so a missing key has to be handled explicitly here instead.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        category = try container.decodeIfPresent(PropertyCategory.self, forKey: .category) ?? .residential
        type = try container.decode(String.self, forKey: .type)
        provider = try container.decode(String.self, forKey: .provider)
        policyNumber = try container.decode(String.self, forKey: .policyNumber)
        premium = try container.decode(Double.self, forKey: .premium)
        frequency = try container.decode(CostFrequency.self, forKey: .frequency)
        expiryDate = try container.decodeIfPresent(Date.self, forKey: .expiryDate)
        details = try container.decode(String.self, forKey: .details)
        cashFlowPropertyID = try container.decodeIfPresent(UUID.self, forKey: .cashFlowPropertyID)
        cashFlowRecurringID = try container.decodeIfPresent(UUID.self, forKey: .cashFlowRecurringID)
    }
}

enum TransactionCategory: String, Codable, CaseIterable {
    case rent = "Rent"
    case income = "Income"
    case mortgage = "Mortgage"
    case expense = "Expense"

    // Rent and other income are money in; mortgage and expenses are money out.
    var isIncome: Bool {
        self == .rent || self == .income
    }
}

struct Transaction: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date = Date.now
    var details: String = ""
    // Positive for money in, negative for money out.
    var amount: Double = 0.0
    var category: TransactionCategory = .expense
    // Free-form tag for finer-grained tracking (e.g. "Utilities", "Insurance") on top of
    // the core category. Blank means untagged.
    var subcategory: String = ""
}

enum RecurrenceFrequency: String, Codable, CaseIterable {
    case weekly = "Weekly"
    case monthly = "Monthly"
    case yearly = "Yearly"
}

// A template for a repeating payment or income (e.g. weekly wages, a monthly standing order).
// RecurringTransactionGenerator turns this into real Transaction entries as each occurrence falls due.
struct RecurringTransaction: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String = ""
    // Always a positive magnitude; direction comes from category.isIncome.
    var amount: Double = 0.0
    var category: TransactionCategory = .expense
    // Free-form tag for finer-grained tracking (e.g. "Utilities", "Insurance"), carried over
    // to each generated Transaction.
    var subcategory: String = ""
    var frequency: RecurrenceFrequency = .monthly
    var startDate: Date = Date.now
    var isActive: Bool = true
    // The date of the most recently generated occurrence, or nil if none has been generated yet.
    var lastGeneratedDate: Date?
}

// Materializes due occurrences of each active RecurringTransaction into real Transaction
// entries on the owning property, so they show up (and can be edited/deleted) like any
// manually entered or imported transaction.
enum RecurringTransactionGenerator {
    private static func nextDate(after date: Date, frequency: RecurrenceFrequency) -> Date {
        let calendar = Calendar.current
        switch frequency {
        case .weekly: return calendar.date(byAdding: .weekOfYear, value: 1, to: date) ?? date
        case .monthly: return calendar.date(byAdding: .month, value: 1, to: date) ?? date
        case .yearly: return calendar.date(byAdding: .year, value: 1, to: date) ?? date
        }
    }

    // Capped so a start date set further back than intended (especially with weekly frequency)
    // can't backfill thousands of transactions synchronously and freeze the UI. Any remainder
    // is picked up on the next call (e.g. the next app launch) since lastGeneratedDate persists.
    private static let maxOccurrencesPerPass = 250

    static func generateDueTransactions(in properties: [Property], upTo endDate: Date = .now) {
        for property in properties {
            for index in property.recurringTransactions.indices {
                guard property.recurringTransactions[index].isActive else { continue }

                var occurrenceDate = property.recurringTransactions[index].lastGeneratedDate
                    .map { nextDate(after: $0, frequency: property.recurringTransactions[index].frequency) }
                    ?? property.recurringTransactions[index].startDate

                var generatedCount = 0
                while occurrenceDate <= endDate, generatedCount < maxOccurrencesPerPass {
                    let recurring = property.recurringTransactions[index]
                    let signedAmount = recurring.category.isIncome ? abs(recurring.amount) : -abs(recurring.amount)
                    property.transactions.append(Transaction(
                        date: occurrenceDate,
                        details: recurring.name,
                        amount: signedAmount,
                        category: recurring.category,
                        subcategory: recurring.subcategory
                    ))
                    property.recurringTransactions[index].lastGeneratedDate = occurrenceDate
                    occurrenceDate = nextDate(after: occurrenceDate, frequency: recurring.frequency)
                    generatedCount += 1
                }
            }
        }
    }

    struct CategoryTotals {
        var rent = 0.0
        var income = 0.0
        var mortgage = 0.0
        var expense = 0.0

        var net: Double { rent + income - mortgage - expense }
    }

    // Occurrence dates for a recurring payment that haven't already been materialized as real
    // Transaction entries yet (i.e. after lastGeneratedDate), falling within an arbitrary date
    // range. Works for ranges entirely in the past, future, or straddling today.
    static func projectedOccurrenceDates(for recurring: RecurringTransaction, in range: ClosedRange<Date>) -> [Date] {
        guard recurring.isActive else { return [] }

        var occurrenceDate = recurring.lastGeneratedDate
            .map { nextDate(after: $0, frequency: recurring.frequency) }
            ?? recurring.startDate

        var dates: [Date] = []
        var iterations = 0
        while occurrenceDate <= range.upperBound, iterations < maxOccurrencesPerPass {
            if occurrenceDate >= range.lowerBound {
                dates.append(occurrenceDate)
            }
            occurrenceDate = nextDate(after: occurrenceDate, frequency: recurring.frequency)
            iterations += 1
        }
        return dates
    }

    // The amount a recurring payment would contribute within a date range — so combining this
    // with the real logged transactions never double-counts.
    private static func projectedAmount(for recurring: RecurringTransaction, in range: ClosedRange<Date>) -> Double {
        let signedAmount = recurring.category.isIncome ? abs(recurring.amount) : -abs(recurring.amount)
        return Double(projectedOccurrenceDates(for: recurring, in: range).count) * signedAmount
    }

    // Logged transactions plus projected (not-yet-generated) recurring occurrences, broken
    // down by category, for an arbitrary date range.
    static func totals(for properties: [Property], in range: ClosedRange<Date>) -> CategoryTotals {
        var totals = CategoryTotals()

        for property in properties {
            for transaction in property.transactions where range.contains(transaction.date) {
                switch transaction.category {
                case .rent: totals.rent += transaction.amount
                case .income: totals.income += transaction.amount
                case .mortgage: totals.mortgage += abs(transaction.amount)
                case .expense: totals.expense += (transaction.amount < 0 ? abs(transaction.amount) : 0)
                }
            }

            for recurring in property.recurringTransactions where recurring.isActive {
                let amount = projectedAmount(for: recurring, in: range)
                switch recurring.category {
                case .rent: totals.rent += amount
                case .income: totals.income += amount
                case .mortgage: totals.mortgage += abs(amount)
                case .expense: totals.expense += abs(amount)
                }
            }
        }

        return totals
    }
}

struct ParsedTransaction: Identifiable {
    let id = UUID()
    let date: Date?
    var description: String
    // The original, unmodified source line — shown as a hint when description comes out
    // blank, since the PDF's text layout didn't put a usable description on this line.
    let rawLine: String
    // Positive for money in, negative for money out.
    let amount: Double
    // nil means the transaction won't be imported; set by picking a property in the UI.
    var assignedPropertyID: UUID?
    var category: TransactionCategory

    // Best-effort guess so the picker starts somewhere sensible; the user can always change it.
    static func guessCategory(description: String, amount: Double) -> TransactionCategory {
        let lowercased = description.lowercased()
        if lowercased.contains("mortgage") {
            return .mortgage
        }
        if amount > 0 {
            return .rent
        }
        return .expense
    }
}

// Scans the raw text of a bank statement PDF for lines that look like a
// transaction (a date and a currency amount) using simple pattern matching.
// Statement layouts vary a lot between banks, so this is a best-effort pass —
// the UI always shows the results for the user to review before importing.
enum StatementParser {
    private static let amountPattern = #"[-+]?£?\d{1,3}(?:,\d{3})*\.\d{2}"#
    private static let datePattern = #"\d{1,2}[\/\-\.]\d{1,2}[\/\-\.]\d{2,4}|\d{1,2}\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-zA-Z]*\.?(?:\s+\d{2,4})?"#

    private static let dateFormatters: [DateFormatter] = {
        ["dd/MM/yyyy", "dd-MM-yyyy", "dd.MM.yyyy", "dd/MM/yy", "d MMM yyyy", "dd MMM yyyy", "d MMM", "dd MMM"].map { format in
            let formatter = DateFormatter()
            formatter.dateFormat = format
            formatter.locale = Locale(identifier: "en_GB")
            return formatter
        }
    }()

    private static func parseDate(_ text: String) -> Date? {
        for formatter in dateFormatters {
            guard let date = formatter.date(from: text) else { continue }
            if formatter.dateFormat.contains("yyyy") {
                return date
            }
            // The matched format has no year, so DateFormatter defaults it to 2000 — use the current year instead,
            // unless that would place the transaction in the future, in which case assume the previous year.
            var components = Calendar.current.dateComponents([.month, .day], from: date)
            components.year = Calendar.current.component(.year, from: .now)
            guard let candidate = Calendar.current.date(from: components) else { return date }
            if candidate > .now {
                components.year! -= 1
                return Calendar.current.date(from: components) ?? candidate
            }
            return candidate
        }
        return nil
    }

    static func parseTransactions(from text: String) -> [ParsedTransaction] {
        guard let amountRegex = try? NSRegularExpression(pattern: amountPattern),
              let dateRegex = try? NSRegularExpression(pattern: datePattern, options: .caseInsensitive) else {
            return []
        }

        var results: [ParsedTransaction] = []

        text.enumerateLines { line, _ in
            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            guard let amountMatch = amountRegex.firstMatch(in: line, range: fullRange) else { return }

            var amountText = nsLine.substring(with: amountMatch.range)
            let isNegative = amountText.hasPrefix("-")
            amountText = amountText
                .replacingOccurrences(of: "£", with: "")
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "+", with: "")
                .replacingOccurrences(of: "-", with: "")

            guard let amountValue = Double(amountText), amountValue > 0 else { return }

            var removalRanges = [amountMatch.range]
            var date: Date?
            if let dateMatch = dateRegex.firstMatch(in: line, range: fullRange) {
                date = parseDate(nsLine.substring(with: dateMatch.range))
                removalRanges.append(dateMatch.range)
            }

            let mutableLine = NSMutableString(string: line)
            for range in removalRanges.sorted(by: { $0.location > $1.location }) {
                mutableLine.deleteCharacters(in: range)
            }

            // Don't discard the transaction if the description comes out empty (e.g. the PDF's
            // description and amount columns didn't extract onto the same line) — the user can
            // still fill it in manually during review, and the date/amount are still useful.
            var description = (mutableLine as String).trimmingCharacters(in: .whitespacesAndNewlines)

            // Some statements pad between columns with leader dots/dashes (e.g. "Payment to XYZ....45.20"),
            // which survive the whitespace trim above and would otherwise show up as stray punctuation.
            description = description.replacingOccurrences(of: #"[.\-_]{2,}"#, with: " ", options: .regularExpression)
            description = description.trimmingCharacters(in: .whitespacesAndNewlines)
            if description.rangeOfCharacter(from: .alphanumerics) == nil {
                description = ""
            }

            let amount = isNegative ? -amountValue : amountValue
            results.append(ParsedTransaction(
                date: date,
                description: description,
                rawLine: line.trimmingCharacters(in: .whitespacesAndNewlines),
                amount: amount,
                assignedPropertyID: nil,
                category: ParsedTransaction.guessCategory(description: description, amount: amount)
            ))
        }

        return results
    }
}

struct TenantDocument: Identifiable, Codable, Equatable {
    var id: UUID
    var fileName: String
    var storedFileName: String
    var importedAt: Date

    static func importDocument(from sourceURL: URL) throws -> TenantDocument {
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let documentsDirectory = try FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let contractsDirectory = documentsDirectory.appendingPathComponent("TenantContracts", isDirectory: true)
        try FileManager.default.createDirectory(at: contractsDirectory, withIntermediateDirectories: true)

        let storedFileName = "\(UUID().uuidString)-\(sourceURL.lastPathComponent)"
        let destinationURL = contractsDirectory.appendingPathComponent(storedFileName)
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)

        return TenantDocument(
            id: UUID(),
            fileName: sourceURL.lastPathComponent,
            storedFileName: storedFileName,
            importedAt: .now
        )
    }
}

struct Tenant: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var email = ""
    var phone = ""
    var documents: [TenantDocument] = []
}

@Model
final class Property {
    var id: UUID = UUID()
    var address: String = ""
    var nickname: String = ""
    var city: String = ""
    var country: String = ""
    var type: String = "House"
    var residentName: String = ""
    var tenants: [Tenant] = []
    var monthlyRentAmount: Double = 0.0
    var yearlyRentAmount: Double = 0.0
    var rentDueDate: Date?
    var hasMortgage: Bool = true
    var mortgageLender: String = ""
    var mortgageInterestRate: Double = 0.0
    var mortgageBalance: Double = 0.0
    var expenses: [Expense] = []
    // Utility meter readings (electricity, gas, water, or custom) logged for this property.
    var meterReadings: [MeterReading] = []
    var transactions: [Transaction] = []
    var recurringTransactions: [RecurringTransaction] = []
    var originalPrice: Double = 0.0
    var marketValue: Double = 0.0
    var bedrooms: Int = 2
    var bathrooms: Int = 1
    var mortgageDealExpiryDate: Date?
    // Only one property across the whole store should have this set; enforced
    // by the UI when toggling, since SwiftData has no built-in uniqueness constraint.
    var isMainResidence: Bool = false
    var category: PropertyCategory = PropertyCategory.residential
    var company: Company?

    var displayName: String {
        nickname.isEmpty ? address : nickname
    }

    var monthlyExpensesTotal: Double {
        expenses.reduce(0) { $0 + $1.monthlyAmount }
    }

    // Interest-only cost, matching how most UK buy-to-let mortgages are structured —
    // there's no separate loan term field to support a full repayment amortization.
    var monthlyMortgageCost: Double {
        mortgageBalance * mortgageInterestRate / 12
    }

    var annualRentTotal: Double {
        monthlyRentAmount * 12 + yearlyRentAmount
    }

    // Loan-to-value compares the outstanding mortgage balance against the
    // current market value, not the original purchase price. Properties with
    // no mortgage (mortgageBalance == 0) are excluded rather than shown as 0%.
    var loanToValue: Double? {
        guard marketValue > 0, mortgageBalance > 0 else { return nil }
        return mortgageBalance / marketValue
    }

    // Works for mortgage-free properties too, since mortgageBalance defaults to 0
    // and simply leaves the full market value as equity.
    var netEquity: Double? {
        guard marketValue > 0 else { return nil }
        return marketValue - mortgageBalance
    }

    init(
        id: UUID = UUID(),
        address: String,
        nickname: String = "",
        city: String = "",
        country: String = "",
        type: String = "House",
        residentName: String = "",
        tenants: [Tenant] = [],
        monthlyRentAmount: Double = 0.0,
        yearlyRentAmount: Double = 0.0,
        rentDueDate: Date? = nil,
        hasMortgage: Bool = true,
        mortgageLender: String = "",
        mortgageInterestRate: Double = 0.0,
        mortgageBalance: Double = 0.0,
        expenses: [Expense] = [],
        meterReadings: [MeterReading] = [],
        transactions: [Transaction] = [],
        recurringTransactions: [RecurringTransaction] = [],
        originalPrice: Double = 0.0,
        marketValue: Double = 0.0,
        bedrooms: Int = 2,
        bathrooms: Int = 1,
        mortgageDealExpiryDate: Date? = nil,
        isMainResidence: Bool = false,
        category: PropertyCategory = .residential,
        company: Company? = nil
    ) {
        self.id = id
        self.address = address
        self.nickname = nickname
        self.city = city
        self.country = country
        self.type = type
        self.residentName = residentName
        self.tenants = tenants
        self.monthlyRentAmount = monthlyRentAmount
        self.yearlyRentAmount = yearlyRentAmount
        self.rentDueDate = rentDueDate
        self.hasMortgage = hasMortgage
        self.mortgageLender = mortgageLender
        self.mortgageInterestRate = mortgageInterestRate
        self.mortgageBalance = mortgageBalance
        self.expenses = expenses
        self.meterReadings = meterReadings
        self.transactions = transactions
        self.recurringTransactions = recurringTransactions
        self.originalPrice = originalPrice
        self.marketValue = marketValue
        self.bedrooms = bedrooms
        self.bathrooms = bathrooms
        self.mortgageDealExpiryDate = mortgageDealExpiryDate
        self.isMainResidence = isMainResidence
        self.category = category
        self.company = company
    }

    static func insertSampleProperties(into context: ModelContext) {
        let bennettProperties = Company(name: "Bennett Properties Ltd")
        context.insert(bennettProperties)

        let willowLane = Property(
            address: "14 Willow Lane", city: "London", country: "United Kingdom",
            type: "Terraced house", residentName: "Olivia Bennett",
            monthlyRentAmount: 1_450, mortgageLender: "Halifax",
            mortgageInterestRate: 0.0475, mortgageBalance: 280_000,
            transactions: [
                Transaction(date: .now.addingTimeInterval(-2_592_000), details: "Rent payment — Olivia Bennett", amount: 1_450, category: .rent),
                Transaction(date: .now.addingTimeInterval(-2_200_000), details: "Mortgage payment — Halifax", amount: -1_108, category: .mortgage),
                Transaction(date: .now.addingTimeInterval(-1_900_000), details: "Boiler service", amount: -140, category: .expense),
                Transaction(date: .now.addingTimeInterval(-86_400), details: "Rent payment — Olivia Bennett", amount: 1_450, category: .rent)
            ],
            originalPrice: 365_000, marketValue: 425_000,
            bedrooms: 3, bathrooms: 2,
            mortgageDealExpiryDate: .now.addingTimeInterval(13_824_000),
            category: .buyToLet, company: bennettProperties
        )
        let harbourView = Property(
            address: "8 Harbour View", city: "Dundee", country: "United Kingdom",
            type: "Apartment", residentName: "Daniel Clark",
            yearlyRentAmount: 14_160,
            rentDueDate: Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 31)),
            mortgageLender: "Nationwide", mortgageInterestRate: 0.0525, mortgageBalance: 120_000,
            originalPrice: 160_000, marketValue: 185_000,
            bedrooms: 2, bathrooms: 1,
            mortgageDealExpiryDate: .now.addingTimeInterval(7_948_800),
            category: .buyToLet, company: bennettProperties
        )
        let oakMews = Property(
            address: "3 Oak Mews", city: "Edinburgh", country: "United Kingdom",
            type: "Semi-detached house", residentName: "Sophie Turner",
            monthlyRentAmount: 1_675,
            hasMortgage: false,
            originalPrice: 290_000, marketValue: 310_000,
            bedrooms: 3, bathrooms: 2,
            category: .buyToLet
        )
        let homeAddress = Property(
            address: "12 Maple Court", city: "London", country: "United Kingdom",
            type: "House", mortgageLender: "Halifax",
            mortgageInterestRate: 0.0425, mortgageBalance: 310_000,
            originalPrice: 480_000, marketValue: 520_000,
            bedrooms: 4, bathrooms: 2,
            mortgageDealExpiryDate: .now.addingTimeInterval(63_072_000),
            isMainResidence: true, category: .residential
        )
        for property in [willowLane, harbourView, oakMews, homeAddress] {
            context.insert(property)
        }
    }
}

@Model
final class Company {
    var id: UUID = UUID()
    var name: String = ""
    @Relationship(deleteRule: .nullify, inverse: \Property.company)
    var properties: [Property]?

    init(id: UUID = UUID(), name: String = "") {
        self.id = id
        self.name = name
    }
}

@Model
final class MaintenanceItem {
    enum Priority: String, Codable, CaseIterable {
        case urgent = "Urgent"
        case upcoming = "Upcoming"
        case planned = "Planned"

        var color: Color {
            switch self {
            case .urgent: .red
            case .upcoming: .orange
            case .planned: .blue
            }
        }

        var symbol: String {
            switch self {
            case .urgent: "exclamationmark.triangle.fill"
            case .upcoming: "clock.fill"
            case .planned: "calendar"
            }
        }
    }

    enum Status: String, Codable, CaseIterable {
        case todo = "To Do"
        case inProgress = "In Progress"
        case done = "Done"
    }

    var id: UUID = UUID()
    var ticketNumber: Int = 0
    var title: String = ""
    var details: String = ""
    var group: String = "House Maintenance"
    var propertyName: String = ""
    var dueDate: Date?
    var priority: Priority = MaintenanceItem.Priority.planned
    var status: Status = MaintenanceItem.Status.todo

    var ticketID: String {
        "HT-\(ticketNumber)"
    }

    init(
        id: UUID = UUID(),
        ticketNumber: Int,
        title: String,
        details: String = "",
        group: String = "House Maintenance",
        propertyName: String = "",
        dueDate: Date? = nil,
        priority: Priority,
        status: Status = .todo
    ) {
        self.id = id
        self.ticketNumber = ticketNumber
        self.title = title
        self.details = details
        self.group = group
        self.propertyName = propertyName
        self.dueDate = dueDate
        self.priority = priority
        self.status = status
    }

    static func insertSampleItems(into context: ModelContext) {
        let items = [
            MaintenanceItem(
                ticketNumber: 1,
                title: "Repair kitchen tap",
                details: "Tap is dripping constantly — needs a new washer or cartridge.",
                group: "House Maintenance",
                propertyName: "14 Willow Lane",
                dueDate: .now.addingTimeInterval(172_800),
                priority: .urgent
            ),
            MaintenanceItem(
                ticketNumber: 2,
                title: "Annual gas safety check",
                details: "Book a Gas Safe registered engineer for the annual certificate.",
                group: "House Maintenance",
                propertyName: "8 Harbour View",
                dueDate: .now.addingTimeInterval(864_000),
                priority: .upcoming,
                status: .inProgress
            ),
            MaintenanceItem(
                ticketNumber: 3,
                title: "Gutter cleaning",
                details: "Clear leaves and debris before winter.",
                group: "House Maintenance",
                propertyName: "3 Oak Mews",
                dueDate: .now.addingTimeInterval(1_728_000),
                priority: .planned
            )
        ]
        for item in items {
            context.insert(item)
        }
    }
}

// The real closing balance you report for a month, as read from your bank statement.
// The gap between this and what the logged transactions add up to is treated as an
// unclassified expense (or income, if the gap is positive) in the cash flow breakdown.
struct MonthlyBalanceOverride: Identifiable, Codable, Equatable {
    var id = UUID()
    // Normalized to the first day of the month.
    var month: Date
    var actualClosingBalance: Double
}

@Model
final class AppSettings {
    var companyName: String = "Your company"
    var cashFlowOpeningBalance: Double = 0.0
    var monthlyBalanceOverrides: [MonthlyBalanceOverride] = []
    // Personal insurance (home, pet, travel, etc.) — tracked app-wide, not per-property and
    // not part of cash flow.
    var insurancePolicies: [Insurance] = []
    // Recurring daily reminders shown on the Residential tab (school run, medication, etc.).
    var reminders: [Reminder] = []
    // What's for dinner, by day, shown on the Residential tab.
    var dinnerPlans: [DinnerPlan] = []

    init(companyName: String = "Your company", cashFlowOpeningBalance: Double = 0.0) {
        self.companyName = companyName
        self.cashFlowOpeningBalance = cashFlowOpeningBalance
    }

    // The soonest upcoming (not already passed) insurance renewal date, if any.
    var nextInsuranceExpiry: Date? {
        insurancePolicies.compactMap(\.expiryDate).filter { $0 >= .now }.min()
    }
}

// MARK: - One-time migration from the pre-CloudKit UserDefaults store

private struct LegacyExpense: Codable {
    var id = UUID()
    var name = ""
    var amount = 0.0
    var frequency: CostFrequency = .monthly
}

private struct LegacyTenantDocument: Codable {
    var id: UUID
    var fileName: String
    var storedFileName: String
    var importedAt: Date
}

private struct LegacyTenant: Codable {
    var id = UUID()
    var name = ""
    var email = ""
    var phone = ""
    var documents: [LegacyTenantDocument] = []
}

private struct LegacyProperty: Codable {
    var id = UUID()
    var address: String
    var nickname = ""
    var city = ""
    var country = ""
    var type: String
    var residentName: String
    var tenants: [LegacyTenant] = []
    var monthlyRentAmount = 0.0
    var yearlyRentAmount = 0.0
    var rentDueDate: Date?
    var mortgageLender = ""
    var mortgageInterestRate = 0.0
    var mortgageBalance = 0.0
    var expenses: [LegacyExpense] = []
    var originalPrice = 0.0
    var marketValue = 0.0
    var bedrooms: Int
    var bathrooms: Int
    var leaseEnd: Date
}

private struct LegacyMaintenanceItem: Codable {
    var id = UUID()
    var title: String
    var propertyName: String
    var dueDate: Date
    var priority: MaintenanceItem.Priority
    var isComplete: Bool
}

enum LegacyMigration {
    static func migrateIfNeeded(context: ModelContext) {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: "properties"),
           let legacyProperties = try? JSONDecoder().decode([LegacyProperty].self, from: data) {
            let mainResidenceIDString = defaults.string(forKey: "mainResidenceID") ?? ""

            for legacy in legacyProperties {
                let property = Property(
                    id: legacy.id,
                    address: legacy.address,
                    nickname: legacy.nickname,
                    city: legacy.city,
                    country: legacy.country,
                    type: legacy.type,
                    residentName: legacy.residentName,
                    tenants: legacy.tenants.map { legacyTenant in
                        Tenant(
                            id: legacyTenant.id,
                            name: legacyTenant.name,
                            email: legacyTenant.email,
                            phone: legacyTenant.phone,
                            documents: legacyTenant.documents.map {
                                TenantDocument(id: $0.id, fileName: $0.fileName, storedFileName: $0.storedFileName, importedAt: $0.importedAt)
                            }
                        )
                    },
                    monthlyRentAmount: legacy.monthlyRentAmount,
                    yearlyRentAmount: legacy.yearlyRentAmount,
                    rentDueDate: legacy.rentDueDate,
                    mortgageLender: legacy.mortgageLender,
                    mortgageInterestRate: legacy.mortgageInterestRate,
                    mortgageBalance: legacy.mortgageBalance,
                    expenses: legacy.expenses.map { Expense(id: $0.id, name: $0.name, amount: $0.amount, frequency: $0.frequency) },
                    originalPrice: legacy.originalPrice,
                    marketValue: legacy.marketValue,
                    bedrooms: legacy.bedrooms,
                    bathrooms: legacy.bathrooms,
                    isMainResidence: legacy.id.uuidString == mainResidenceIDString
                )
                context.insert(property)
            }

            defaults.removeObject(forKey: "properties")
            defaults.removeObject(forKey: "mainResidenceID")
        }

        if let data = defaults.data(forKey: "maintenanceItems"),
           let legacyItems = try? JSONDecoder().decode([LegacyMaintenanceItem].self, from: data) {
            let startingTicketNumber = ((try? context.fetchCount(FetchDescriptor<MaintenanceItem>())) ?? 0) + 1
            for (offset, legacy) in legacyItems.enumerated() {
                context.insert(MaintenanceItem(
                    id: legacy.id,
                    ticketNumber: startingTicketNumber + offset,
                    title: legacy.title,
                    propertyName: legacy.propertyName,
                    dueDate: legacy.dueDate,
                    priority: legacy.priority,
                    status: legacy.isComplete ? .done : .todo
                ))
            }

            defaults.removeObject(forKey: "maintenanceItems")
        }

        if let companyName = defaults.string(forKey: "companyName") {
            context.insert(AppSettings(companyName: companyName))
            defaults.removeObject(forKey: "companyName")
        }
    }
}

// MARK: - One-time migration for the pre-category Property schema

// Before the residential/buy-to-let category existed, every non-main-residence
// property was already treated as a buy-to-let (see the old BuyToLetBreakdownView
// filter). New Property records default `category` to .residential, which would
// otherwise hide pre-existing buy-to-lets the moment this field shipped.
enum CategoryMigration {
    static func migrateIfNeeded(context: ModelContext) {
        let defaults = UserDefaults.standard
        let key = "hasMigratedPropertyCategory"
        guard !defaults.bool(forKey: key) else { return }

        if let properties = try? context.fetch(FetchDescriptor<Property>()) {
            for property in properties where !property.isMainResidence && property.category == .residential {
                property.category = .buyToLet
            }
        }

        defaults.set(true, forKey: key)
    }
}

// MARK: - One-time migration for the "House" -> "House Maintenance" task group rename

// The default/sample task group used to be the bare word "House"; renamed so it reads
// clearly as a category and matches the Maintenance tab it's locked to.
enum MaintenanceGroupMigration {
    static func migrateIfNeeded(context: ModelContext) {
        let defaults = UserDefaults.standard
        let key = "hasMigratedHouseMaintenanceGroup"
        guard !defaults.bool(forKey: key) else { return }

        if let items = try? context.fetch(FetchDescriptor<MaintenanceItem>()) {
            for item in items where item.group == "House" {
                item.group = "House Maintenance"
            }
        }

        defaults.set(true, forKey: key)
    }
}

// MARK: - One-time migration for Insurance gaining an explicit Residential/Buy to let category

// Insurance policies used to show on whichever side their linked property happened to be
// on (or both, if unlinked). Now each policy belongs to exactly one side, with no
// crossover — infer it from any existing cash-flow property link before defaulting
// everything else to Residential.
enum InsuranceCategoryMigration {
    static func migrateIfNeeded(context: ModelContext) {
        let defaults = UserDefaults.standard
        let key = "hasMigratedInsuranceCategory"
        guard !defaults.bool(forKey: key) else { return }

        if let settings = try? context.fetch(FetchDescriptor<AppSettings>()).first,
           let properties = try? context.fetch(FetchDescriptor<Property>()) {
            for index in settings.insurancePolicies.indices {
                guard let propertyID = settings.insurancePolicies[index].cashFlowPropertyID,
                      let property = properties.first(where: { $0.id == propertyID }) else { continue }
                settings.insurancePolicies[index].category = property.category
            }
        }

        defaults.set(true, forKey: key)
    }
}
