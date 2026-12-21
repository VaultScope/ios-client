import PDFKit
import SwiftUI

struct BillingView: View {
    @State private var billing: Resource<BillingSummary>

    init() {
        _billing = State(initialValue: Resource { try await APIClient.shared.billing() })
    }

    var body: some View {
        ResourceView(resource: billing) { summary in
            List {
                if summary.overdueInvoices > 0 {
                    Section {
                        Label(
                            summary.overdueInvoices == 1 ? "1 invoice is overdue" : "\(summary.overdueInvoices) invoices are overdue",
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.red)
                    }
                }

                Section("Overview") {
                    ValueRow("Amount Due", summary.amountDue.formatted)
                    if summary.balance.value != 0 {
                        ValueRow("Balance", summary.balance.formatted)
                    }
                    if let next = summary.nextCharge {
                        ValueRow("Next Charge", DateParsing.parse(next)?.shortDate ?? next)
                    }
                    if let last4 = summary.cardLast4 {
                        ValueRow("Card", "•••• \(last4)\(summary.cardExpiry.map { " · \($0)" } ?? "")")
                    }
                    if let vat = summary.vatId {
                        ValueRow("VAT ID", vat, monospaced: true)
                    }
                }

                if !summary.subscriptions.isEmpty {
                    Section("Subscriptions") {
                        ForEach(summary.subscriptions) { subscription in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(subscription.name)
                                    Spacer()
                                    Text(subscription.price.formatted)
                                }
                                Text(detail(subscription))
                                    .font(.subheadline)
                                    .foregroundStyle(subscription.cancelAtPeriodEnd ? .orange : .secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    NavigationLink {
                        InvoicesView()
                    } label: {
                        LabeledContent {
                            if summary.openInvoices > 0 {
                                Text("\(summary.openInvoices) open")
                            }
                        } label: {
                            Label("Invoices", systemImage: "doc.text")
                        }
                    }
                    NavigationLink {
                        BillingEmailsView()
                    } label: {
                        Label("Billing Emails", systemImage: "envelope")
                    }
                } footer: {
                    Text("Payments and payment methods are managed on vaultscope.de.")
                }

                Section {
                    Link(destination: Website.url("/dashboard/profile/billing")) {
                        Label("Open Billing on vaultscope.de", systemImage: "safari")
                    }
                }
            }
        }
        .navigationTitle("Billing")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await billing.load() }
        .task { await billing.loadIfNeeded() }
    }

    private func detail(_ subscription: BillingSubscription) -> String {
        let date = subscription.nextDateValue?.shortDate ?? subscription.nextDate
        if subscription.cancelAtPeriodEnd { return String(localized: "Ends \(date)") }
        return String(localized: "Renews \(date)")
    }
}

// MARK: - Invoices

struct InvoicesView: View {
    @State private var invoices: Resource<[Invoice]>

    init() {
        _invoices = State(initialValue: Resource { try await APIClient.shared.invoices() })
    }

    var body: some View {
        ResourceView(resource: invoices) { list in
            let sorted = list.sorted { ($0.issueDate ?? .distantPast) > ($1.issueDate ?? .distantPast) }
            let open = sorted.filter(\.isOpen)
            let rest = sorted.filter { !$0.isOpen }

            List {
                if !open.isEmpty {
                    Section("Open") {
                        ForEach(open) { invoice in
                            NavigationLink(value: invoice) { InvoiceRow(invoice: invoice) }
                        }
                    }
                }
                if !rest.isEmpty {
                    Section(open.isEmpty ? "Invoices" : "Paid & Other") {
                        ForEach(rest) { invoice in
                            NavigationLink(value: invoice) { InvoiceRow(invoice: invoice) }
                        }
                    }
                }
            }
            .overlay {
                if list.isEmpty {
                    ContentUnavailableView("No Invoices", systemImage: "doc.text", description: Text("Your invoices appear here."))
                }
            }
        }
        .navigationTitle("Invoices")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Invoice.self) { InvoiceDetailView(invoice: $0) }
        .refreshable { await invoices.load() }
        .task { await invoices.loadIfNeeded() }
    }
}

private struct InvoiceRow: View {
    let invoice: Invoice

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(invoice.number)
                    .font(.body.monospaced())
                HStack(spacing: 6) {
                    StatusLabel(title: invoice.status.displayText, tone: invoice.tone)
                    if let date = invoice.isPaid ? invoice.paidAt : invoice.dueDate {
                        Text(invoice.isPaid ? "· Paid \(date.shortDate)" : "· Due \(date.shortDate)")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text(invoice.total.formatted)
        }
    }
}

struct InvoiceDetailView: View {
    let invoice: Invoice

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    StatusLabel(title: invoice.status.displayText, tone: invoice.tone)
                }
                if let issued = invoice.issueDate { ValueRow("Issued", issued.shortDate) }
                if let due = invoice.dueDate { ValueRow("Due", due.shortDate) }
                if let paid = invoice.paidAt { ValueRow("Paid", paid.shortDate) }
            }

            Section {
                ValueRow("Subtotal", invoice.subtotal.formatted)
                if invoice.taxAmount.value > 0 {
                    ValueRow("Tax (\(invoice.taxRate.value.formatted())%)", invoice.taxAmount.formatted)
                }
                LabeledContent("Total") {
                    Text(invoice.total.formatted).fontWeight(.semibold)
                }
            }

            if !invoice.taxRegime.isEmpty || !invoice.notes.isEmpty {
                Section("Notes") {
                    if !invoice.taxRegime.isEmpty {
                        Text(invoice.taxRegime.displayText).font(.footnote).foregroundStyle(.secondary)
                    }
                    if !invoice.notes.isEmpty {
                        Text(invoice.notes).font(.footnote)
                    }
                }
            }

            Section {
                NavigationLink {
                    InvoicePDFView(invoice: invoice)
                } label: {
                    Label("View PDF", systemImage: "doc.richtext")
                }
            }

            if invoice.isOpen {
                Section {
                    Link(destination: Website.url("/dashboard/profile/billing")) {
                        Label("Pay on vaultscope.de", systemImage: "safari")
                    }
                } footer: {
                    Text("Payments aren't available in the app.")
                }
            }
        }
        .navigationTitle(invoice.number)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct InvoicePDFView: View {
    let invoice: Invoice

    @State private var document: PDFDocument?
    @State private var fileURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let document {
                PDFKitView(document: document)
                    .ignoresSafeArea(edges: .bottom)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn't Load PDF", systemImage: "doc.badge.ellipsis")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(invoice.number)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let fileURL {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: fileURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard document == nil else { return }
        errorMessage = nil
        do {
            let data = try await APIClient.shared.invoicePDF(id: invoice.id)
            guard let pdf = PDFDocument(data: data) else {
                errorMessage = String(localized: "The invoice file couldn't be read.")
                return
            }
            let safeName = invoice.number.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pdf")
            try? data.write(to: url, options: .atomic)
            fileURL = url
            document = pdf
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

// MARK: - Billing emails

struct BillingEmailsView: View {
    @State private var emails: Resource<[BillingEmail]>
    @State private var showAdd = false
    @State private var newEmail = ""
    @State private var errorMessage: String?
    @State private var notice: String?
    @State private var feedback = 0

    init() {
        _emails = State(initialValue: Resource { try await APIClient.shared.billingEmails() })
    }

    var body: some View {
        ResourceView(resource: emails) { list in
            List {
                Section {
                    if list.isEmpty {
                        Text("No additional addresses").foregroundStyle(.secondary)
                    }
                    ForEach(list) { email in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(email.email)
                                StatusLabel(
                                    title: email.verified ? String(localized: "Verified") : String(localized: "Awaiting Verification"),
                                    tone: email.verified ? .good : .warning
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Task { await delete(email) }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            if !email.verified {
                                Button("Resend", systemImage: "paperplane") {
                                    Task { await resend(email) }
                                }
                                .tint(.blue)
                            }
                        }
                    }
                } footer: {
                    Text("Invoices are also sent to these addresses once they're verified.")
                }
            }
        }
        .navigationTitle("Billing Emails")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Email", systemImage: "plus") {
                    newEmail = ""
                    showAdd = true
                }
            }
        }
        .refreshable { await emails.load() }
        .task { await emails.loadIfNeeded() }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: feedback)
        .alert("Add Billing Email", isPresented: $showAdd) {
            TextField("name@example.com", text: $newEmail)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
            Button("Add") { Task { await add() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("We'll send a verification link to this address.")
        }
        .alert("Done", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
    }

    private func add() async {
        let address = newEmail.trimmed
        guard !address.isEmpty else { return }
        do {
            try await APIClient.shared.addBillingEmail(address)
            feedback += 1
            notice = String(localized: "A verification link was sent to \(address).")
            await emails.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ email: BillingEmail) async {
        do {
            try await APIClient.shared.deleteBillingEmail(id: email.id)
            feedback += 1
            await emails.load()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resend(_ email: BillingEmail) async {
        do {
            try await APIClient.shared.resendBillingEmail(id: email.id)
            feedback += 1
            notice = String(localized: "Verification link sent to \(email.email).")
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Activity

struct ActivityView: View {
    @State private var items: [ActivityEntry] = []
    @State private var page = 1
    @State private var totalPages = 1
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var search = ""

    var body: some View {
        List {
            ForEach(items) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(entry))
                        .font(.body)
                    if !entry.detail.isEmpty {
                        Text(entry.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    HStack(spacing: 6) {
                        if !entry.category.isEmpty { Text(entry.category.displayText) }
                        if let date = entry.createdAt { Text("· \(date.shortDateTime)") }
                    }
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
                .onAppear {
                    if entry.id == items.last?.id, page < totalPages {
                        Task { await load(page: page + 1) }
                    }
                }
            }

            if isLoading, hasLoaded {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .overlay {
            if !hasLoaded, errorMessage == nil {
                ProgressView()
            } else if let errorMessage, items.isEmpty {
                ContentUnavailableView {
                    Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await load(page: 1, reset: true) } }
                }
            } else if hasLoaded, items.isEmpty {
                ContentUnavailableView("No Activity", systemImage: "clock.arrow.circlepath")
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search activity")
        .refreshable { await load(page: 1, reset: true) }
        .task(id: search) {
            // Debounce typing; the first load (empty search) runs immediately.
            if hasLoaded { try? await Task.sleep(for: .milliseconds(350)) }
            if Task.isCancelled { return }
            await load(page: 1, reset: true)
        }
    }

    private func title(_ entry: ActivityEntry) -> String {
        let action = entry.action.displayText
        return entry.target.isEmpty ? action : "\(action) · \(entry.target)"
    }

    private func load(page requested: Int, reset: Bool = false) async {
        guard !isLoading || reset else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await APIClient.shared.activity(page: requested, search: search)
            items = reset ? result.items : items + result.items
            page = result.page
            totalPages = result.totalPages
            errorMessage = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
            hasLoaded = true
        }
    }
}
