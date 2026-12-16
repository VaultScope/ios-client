import Foundation

struct Invoice: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var number: String
    var status: String
    var subtotal: Money
    var taxRate: Money
    var taxAmount: Money
    var total: Money
    var issueDate: Date?
    var dueDate: Date?
    var paidAt: Date?
    var notes: String
    var taxRegime: String

    enum CodingKeys: String, CodingKey {
        case id, status, subtotal, total, notes
        case number = "invoice_number"
        case taxRate = "tax_rate"
        case taxAmount = "tax_amount"
        case issueDate = "issue_date"
        case dueDate = "due_date"
        case paidAt = "paid_at"
        case taxRegime = "tax_regime"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        number = c.text(.number)
        status = c.text(.status, "pending")
        subtotal = c.amount(.subtotal)
        taxRate = c.amount(.taxRate)
        taxAmount = c.amount(.taxAmount)
        total = c.amount(.total)
        issueDate = c.timestamp(.issueDate)
        dueDate = c.timestamp(.dueDate)
        paidAt = c.timestamp(.paidAt)
        notes = c.text(.notes)
        taxRegime = c.text(.taxRegime)
    }

    var isPaid: Bool { status == "paid" }
    var isOpen: Bool { status == "pending" || status == "overdue" }
    var isOverdue: Bool { status == "overdue" }
}

struct BillingSubscription: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    var name: String
    var description: String
    var price: Money
    var nextDate: String
    var cancelAtPeriodEnd: Bool
    var daysUntilDue: Int?
    var dueSoon: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, description, price
        case nextDate = "next_date"
        case cancelAtPeriodEnd = "cancel_at_period_end"
        case daysUntilDue = "days_until_due"
        case dueSoon = "due_soon"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id, UUID().uuidString)
        name = c.text(.name)
        description = c.text(.description)
        price = c.amount(.price)
        nextDate = c.text(.nextDate)
        cancelAtPeriodEnd = c.flag(.cancelAtPeriodEnd)
        daysUntilDue = c.number(.daysUntilDue)
        dueSoon = c.flag(.dueSoon)
    }

    var nextDateValue: Date? { DateParsing.parse(nextDate) }
}

struct BillingSummary: Decodable, Sendable {
    var balance: Money
    var amountDue: Money
    var openInvoices: Int
    var overdueInvoices: Int
    var nextCharge: String?
    var upcomingRenewals: Int
    var cardLast4: String?
    var cardExpiry: String?
    var vatId: String?
    var subscriptions: [BillingSubscription]

    enum CodingKeys: String, CodingKey {
        case balance, subscriptions
        case amountDue = "amount_due"
        case openInvoices = "open_invoices_count"
        case overdueInvoices = "overdue_invoices_count"
        case nextCharge = "next_charge"
        case upcomingRenewals = "upcoming_renewals_count"
        case cardLast4 = "card_last4"
        case cardExpiry = "card_exp"
        case vatId = "vat_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        balance = c.amount(.balance)
        amountDue = c.amount(.amountDue)
        openInvoices = c.number(.openInvoices) ?? 0
        overdueInvoices = c.number(.overdueInvoices) ?? 0
        nextCharge = c.optionalText(.nextCharge)
        upcomingRenewals = c.number(.upcomingRenewals) ?? 0
        cardLast4 = c.optionalText(.cardLast4)
        cardExpiry = c.optionalText(.cardExpiry)
        vatId = c.optionalText(.vatId)
        subscriptions = c.list(BillingSubscription.self, .subscriptions)
    }
}
