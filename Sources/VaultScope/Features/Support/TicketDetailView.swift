import PhotosUI
import _PhotosUI_SwiftUI
import SwiftUI

struct TicketDetailView: View {
    let ticket: Ticket

    @State private var detail: Resource<TicketDetail>
    @State private var liveMessages: [TicketMessage] = []
    @State private var reply = ""
    @State private var attachments: [UploadedAttachment] = []
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var isSending = false
    @State private var isUploading = false
    @State private var errorMessage: String?
    @State private var sent = 0
    @FocusState private var composerFocused: Bool

    init(ticket: Ticket) {
        self.ticket = ticket
        let id = ticket.id
        _detail = State(initialValue: Resource { try await APIClient.shared.ticket(id: id) })
    }

    private var current: Ticket { detail.value?.ticket ?? ticket }

    private var messages: [TicketMessage] {
        var result = detail.value?.messages ?? []
        let known = Set(result.map(\.id))
        result.append(contentsOf: liveMessages.filter { !known.contains($0.id) })
        return result.sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        ResourceView(resource: detail) { data in
            ScrollViewReader { proxy in
                List {
                    Section {
                        LabeledContent("Status") {
                            StatusLabel(title: current.statusTitle, tone: current.tone)
                        }
                        ValueRow("Priority", current.priority.displayText)
                        if !current.number.isEmpty { ValueRow("Ticket", current.number, monospaced: true) }
                        if let service = data.relatedService {
                            NavigationLink(value: service) {
                                LabeledContent("Service", value: service.displayName)
                            }
                        }
                    }

                    Section("Conversation") {
                        ForEach(messages) { message in
                            MessageRow(message: message)
                                .id(message.id)
                        }
                    }
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
        .navigationTitle(ticket.subject)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if detail.hasLoaded { composer }
        }
        .refreshable { await detail.load() }
        .task { await detail.loadIfNeeded() }
        .task {
            for await message in TicketStream.messages(ticketID: ticket.id) {
                if !liveMessages.contains(where: { $0.id == message.id }) {
                    liveMessages.append(message)
                }
            }
        }
        .errorAlert($errorMessage)
        .sensoryFeedback(.success, trigger: sent)
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            Task { await upload(items) }
        }
    }

    // MARK: Composer

    @ViewBuilder
    private var composer: some View {
        if current.isClosed {
            Text("This ticket is closed. Open a new ticket if you still need help.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity)
                .background(.bar)
        } else {
            VStack(spacing: 8) {
                if !attachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(attachments) { attachment in
                                Button {
                                    attachments.removeAll { $0.url == attachment.url }
                                } label: {
                                    Label(attachment.filename, systemImage: "xmark.circle.fill")
                                        .font(.footnote)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                HStack(alignment: .bottom, spacing: 10) {
                    // The picker's label closure is Sendable: read view state outside it.
                    let uploading = isUploading
                    PhotosPicker(
                        selection: $photoSelection,
                        maxSelectionCount: max(1, 4 - attachments.count),
                        matching: .images
                    ) {
                        if uploading {
                            ProgressView()
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.title3)
                        }
                    }
                    .disabled(isUploading || attachments.count >= 4)
                    .accessibilityLabel("Attach photo")

                    TextField("Reply", text: $reply, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($composerFocused)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Button {
                        Task { await send() }
                    } label: {
                        if isSending {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title)
                        }
                    }
                    .disabled(!canSend)
                    .accessibilityLabel("Send reply")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private var canSend: Bool {
        (!reply.trimmed.isEmpty || !attachments.isEmpty) && !isSending && !isUploading
    }

    // MARK: Actions

    private func send() async {
        isSending = true
        defer { isSending = false }
        let text = reply.trimmed.isEmpty ? String(localized: "(image attached)") : reply.trimmed
        do {
            let message = try await APIClient.shared.reply(ticketID: ticket.id, content: text, attachments: attachments)
            if !liveMessages.contains(where: { $0.id == message.id }) { liveMessages.append(message) }
            reply = ""
            attachments = []
            photoSelection = []
            composerFocused = false
            sent += 1
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func upload(_ items: [PhotosPickerItem]) async {
        isUploading = true
        defer {
            isUploading = false
            photoSelection = []
        }
        for (index, item) in items.enumerated() {
            do {
                guard let raw = try await item.loadTransferable(type: Data.self),
                      let jpeg = ImagePreparation.jpeg(from: raw) else {
                    errorMessage = String(localized: "That photo couldn't be read.")
                    continue
                }
                let name = "photo-\(attachments.count + index + 1).jpg"
                let uploaded = try await APIClient.shared.uploadAttachment(
                    ticketID: ticket.id, fileName: name, mimeType: "image/jpeg", data: jpeg
                )
                attachments.append(uploaded)
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct MessageRow: View {
    let message: TicketMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(message.isFromCustomer ? "You" : (message.authorType == "system" ? "System" : "VaultScope Support"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(message.isFromCustomer ? Color.accentColor : Color.primary)
                Spacer()
                Text(message.createdAt.shortDateTime)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text(message.content)
                .textSelection(.enabled)
            ForEach(message.attachments) { attachment in
                if attachment.isImage || attachment.contentType.isEmpty {
                    AuthenticatedImage(url: attachment.url)
                        .frame(maxHeight: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Label(attachment.filename, systemImage: "paperclip")
                        .font(.footnote)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
