import SwiftUI
import PhotosUI

@main
struct KinlofolioApp: App {
    var body: some Scene {
        WindowGroup { PrototypeHome() }
    }
}

enum PreviewLaunch {
    /// `-KFTab memories` or the environment variable `KFTab`.
    static var tab: String? {
        option("KFTab")?.lowercased()
    }

    /// `-KFOpenFirst` or `KFOpenFirst=1`.
    static var openFirst: Bool { flag("KFOpenFirst") }

    static func option(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        let dashed = "-\(name)"
        if let index = args.firstIndex(of: dashed), index + 1 < args.count, !args[index + 1].hasPrefix("-") {
            return args[index + 1]
        }
        if let value = ProcessInfo.processInfo.environment[name], !value.isEmpty { return value }
        return nil
    }

    static func flag(_ name: String) -> Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-\(name)") { return true }
        switch ProcessInfo.processInfo.environment[name]?.lowercased() {
        case "1", "yes", "true": return true
        default: return false
        }
    }

    static var tabIndex: Int {
        switch tab {
        case "chats", "chat": return 1
        case "memories", "photos", "memory": return 2
        case "documents", "docs", "document": return 3
        case "settings": return 4
        default: return 0
        }
    }
}

private struct PrototypeHome: View {
    private enum Tab: Int { case home, chats, memories, documents, settings }

    @StateObject private var libraries = LibraryHost()
    @State private var selectedTab = Tab(rawValue: PreviewLaunch.tabIndex) ?? .home
    @State private var selectedGroup = "personal"
    @AppStorage("transport.mode") private var mode = 0
    @AppStorage("transport.lan") private var lan = true
    @AppStorage("transport.peerWiFi") private var peerWiFi = true
    @AppStorage("transport.bluetooth") private var bluetooth = true

    private var group: PreviewGroup { SampleGroups.group(selectedGroup) }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                List {
                    Section {
                        Label("Development preview", systemImage: "hammer")
                        Text("Chats connects you to your paired device.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Group") {
                        Picker("Audience", selection: $selectedGroup) {
                            ForEach(SampleGroups.all) { group in Text(group.name).tag(group.id) }
                        }
                        Label(group.audience, systemImage: "person.2")
                    }
                    Section("Your digital home") {
                        Label("Conversations", systemImage: "bubble.left.and.bubble.right")
                        Label("Memories", systemImage: "photo.on.rectangle")
                        Label("Documents", systemImage: "doc")
                    }
                }
                .navigationTitle("Kinlofolio")
            }
            .tabItem { Label("Home", systemImage: "house") }
            .tag(Tab.home)

            NavigationStack {
                PairedChatsView(serverAllowed: mode != 2, active: selectedTab == .chats)
                .navigationTitle("Chats")
            }
            .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
            .tag(Tab.chats)
            MemoriesTab(library: libraries.library(for: group), groupID: $selectedGroup)
                .id("memories-\(selectedGroup)")
                .tabItem { Label("Memories", systemImage: "photo.on.rectangle") }
                .tag(Tab.memories)
            DocumentsTab(library: libraries.library(for: group), groupID: $selectedGroup)
                .id("documents-\(selectedGroup)")
                .tabItem { Label("Documents", systemImage: "doc") }
                .tag(Tab.documents)

            NavigationStack {
                Form {
                    AccountSettings(serverAllowed: mode != 2)
                    Section("Transport") {
                        Picker("Mode", selection: $mode) {
                            Text("Automatic").tag(0)
                            Text("Server only").tag(1)
                            Text("Nearby only").tag(2)
                        }
                        Toggle("Local network", isOn: $lan)
                        Toggle("Peer Wi-Fi", isOn: $peerWiFi)
                        Toggle("Bluetooth", isOn: $bluetooth)
                    }
                    Section("Permitted paths if available") {
                        ForEach(permittedPaths, id: \.self) { path in Text(path) }
                        if permittedPaths.isEmpty { Text("No paths enabled") }
                        Text("Relay chats use Automatic or Server only.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("Settings")
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(Tab.settings)
        }
    }

    private var permittedPaths: [String] {
        var enabled: Set<Transport> = []
        if lan { enabled.insert(.lan) }
        if peerWiFi { enabled.insert(.peerWiFi) }
        if bluetooth { enabled.insert(.bluetooth) }
        let policy = RoutingPolicy(mode: mode == 1 ? .serverOnly : mode == 2 ? .nearbyOnly : .automatic,
                                   enabledNearby: enabled)
        return policy.permitted(available: Set(Transport.allCases)).map(\.rawValue).sorted()
    }
}

private struct PairedChatsView: View {
    let serverAllowed: Bool
    let active: Bool
    @State private var rooms: [PairedChats.Room] = []
    @State private var errorMessage: String?
    @State private var showingQR = false
    @State private var inbox = ChatInvitationInbox()

    var body: some View {
        List {
            NavigationLink {
                ChatInvitationsView(inbox: inbox, serverAllowed: serverAllowed, onJoined: reload)
            } label: {
                Label("Invitations", systemImage: "tray")
                    .badge(inbox.invitations.count)
            }
            NavigationLink(value: "notes") {
                Label("Notes", systemImage: "note.text")
            }
            ForEach(rooms) { room in
                NavigationLink(value: room.id) {
                    Label(room.title, systemImage: "lock.bubble")
                        .badge(room.unreadBadgeMuted == true ? 0 : inbox.unread[room.topic, default: 0])
                }
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
        }
        .toolbar {
            Button("Add chat", systemImage: "plus") { showingQR = true }
                .labelStyle(.iconOnly)
        }
        .sheet(isPresented: $showingQR) {
            AddChatView(serverAllowed: serverAllowed, onSaved: reload)
        }
        .navigationDestination(for: String.self) { topic in
            if topic == "notes" {
                NotesChatView()
            } else if let room = rooms.first(where: { $0.id == topic }) {
                PairedChatView(room: room, serverAllowed: serverAllowed, active: active, onRename: reload)
                    .id(room.id)
            }
        }
        .task(id: active) {
            if active { reload() }
        }
        .task(id: active && serverAllowed) {
            await inbox.run(serverAllowed: active && serverAllowed, onGroupsChanged: reload)
        }
    }

    private func reload() {
        do {
            let all = try PairedChats.rooms()
            let username = try RelayAccount.load()?.username
            rooms = all.filter { $0.ownerUsername == username }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ChatInvitationsView: View {
    let inbox: ChatInvitationInbox
    let serverAllowed: Bool
    let onJoined: () -> Void
    @State private var joining: String?
    @State private var confirmingContact: ChatQRCode?
    @State private var error: String?

    var body: some View {
        List {
            if !serverAllowed {
                Text("Switch to Automatic or Server only to receive and join invitations.")
            } else if inbox.invitations.isEmpty {
                Text("No pending invitations.").foregroundStyle(.secondary)
            }
            ForEach(inbox.invitations.keys.sorted(), id: \.self) { topic in
                if let invitation = inbox.invitations[topic] {
                    VStack(alignment: .leading, spacing: 6) {
                        if let sender = invitation.inviterName {
                            Text("From \(sender)")
                        } else {
                            Text(invitation.title ?? "Chat invitation")
                        }
                        if let title = invitation.title, invitation.inviterName != nil,
                           invitation.kind == .groupInvitation || title != invitation.acceptedChatName {
                            Text("Invited to \(title)").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Button("Join chat") {
                            if invitation.kind == .invitation {
                                confirmingContact = invitation
                            } else {
                                join(invitation, topic: topic)
                            }
                        }
                            .disabled(!serverAllowed || joining != nil)
                    }
                }
            }
            if let error = error ?? inbox.error { Text(error).foregroundStyle(.secondary) }
        }
        .navigationTitle("Invitations")
        .confirmationDialog("Join this chat?", isPresented: Binding(
            get: { confirmingContact != nil }, set: { if !$0 { confirmingContact = nil } }
        ), titleVisibility: .visible, presenting: confirmingContact) { invitation in
            Button("Join chat") {
                if let topic = invitation.topic { join(invitation, topic: topic) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { invitation in
            let fingerprint = (try? TestDeviceIdentity.PublicKey(encoded: invitation.key))?.fingerprint ?? ""
            Text("Join only if you recognize the sender. Compare this device fingerprint with them if you’re unsure.\n\n\(fingerprint)")
        }
    }

    private func join(_ invitation: ChatQRCode, topic: String) {
        joining = topic
        error = nil
        Task {
            defer { joining = nil }
            do {
                try await PairedChats.join(invitation)
                inbox.remove(topic)
                onJoined()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct ChatSettingsView: View {
    @AppStorage("chat.tinodePreviewTopic") private var tinodePreviewTopic = ""
    let room: PairedChats.Room
    let serverAllowed: Bool
    let onRename: () -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var unreadBadgeMuted: Bool
    @State private var muteError: String?
    @State private var errorMessage: String?
    @State private var memberKeys: [String] = []
    @State private var memberNames: [String: String] = [:]
    @State private var canShareInvitation = false
    @State private var isGroup = false
    @State private var canAddMembers = false
    @State private var reopeningInvitation = false
    @State private var invitationSent = false
    @State private var invitation: ChatQRCode?
    @State private var invitationError: String?
    @State private var confirmingDeletion = false
    @State private var deletionError: String?

    init(room: PairedChats.Room, serverAllowed: Bool, onRename: @escaping () -> Void,
         onDelete: @escaping () -> Void) {
        self.room = room
        self.serverAllowed = serverAllowed
        self.onRename = onRename
        self.onDelete = onDelete
        _title = State(initialValue: room.title)
        _unreadBadgeMuted = State(initialValue: room.unreadBadgeMuted == true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Chat name") {
                    TextField(isGroup ? "Name" : "Name on this device", text: $title)
                    if isGroup {
                        Text("Name changes sync to everyone in this chat.").font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.secondary) }
                }
                Section {
                    Label("You", systemImage: "person")
                    ForEach(memberKeys, id: \.self) { key in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(memberNames[key] ?? "Verified peer", systemImage: "person.badge.key")
                            if let peer = try? TestDeviceIdentity.PublicKey(encoded: key) {
                                Text(peer.fingerprint)
                                    .font(.footnote.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Members")
                        Spacer()
                        if canAddMembers {
                            NavigationLink {
                                AddChatMemberView(room: room, serverAllowed: serverAllowed, onChange: loadMembers)
                            } label: {
                                Image(systemName: "plus.circle")
                            }
                            .accessibilityLabel("Add peers")
                        }
                    }
                }
                if canShareInvitation {
                    Section("Invitation") {
                        Button("Resend invitation", systemImage: "paperplane") { reopenInvitation(resend: true) }
                            .disabled(!serverAllowed || reopeningInvitation)
                        Button("Show invitation QR code", systemImage: "qrcode") { reopenInvitation() }
                            .disabled(!serverAllowed || reopeningInvitation)
                        if invitationSent {
                            Label("Sent to Invitations in Chats", systemImage: "checkmark.circle")
                        }
                        if reopeningInvitation { SwiftUI.ProgressView() }
                        if let invitationError {
                            Text(invitationError).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Toggle("Mute unread badge", isOn: Binding(get: { unreadBadgeMuted }, set: setUnreadBadgeMuted))
                    if let muteError { Text(muteError).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("New messages still arrive. The unread count is hidden for this chat on this device.")
                }
                Section {
                    Toggle("Tinode conversation preview", isOn: Binding(
                        get: { tinodePreviewTopic == room.topic },
                        set: { tinodePreviewTopic = $0 ? room.topic : "" }
                    ))
                } footer: {
                    Text("Preview the Tinode layout in one conversation at a time.")
                }
                Section {
                    Button("Delete chat", systemImage: "trash", role: .destructive) {
                        confirmingDeletion = true
                    }
                    if let deletionError {
                        Text(deletionError).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Chat settings")
            .alert("Delete \(room.title)?", isPresented: $confirmingDeletion) {
                Button("Delete chat", role: .destructive) {
                    do {
                        try PairedChats.delete(room)
                        onDelete()
                        dismiss()
                    } catch {
                        deletionError = error.localizedDescription
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the chat from this device and discards unsent messages. Other members keep their chat history.")
            }
            .sheet(isPresented: Binding(get: { invitation != nil }, set: { if !$0 { invitation = nil } })) {
                NavigationStack {
                    Form {
                        if let invitation {
                            Section {
                                ChatQRCodeCard(code: invitation)
                                Text("On the invited device, scan this code in Chats and tap Join chat.")
                                    .font(.footnote)
                            }
                        }
                    }
                    .navigationTitle("Chat invitation")
                    .toolbar { Button("Done") { invitation = nil } }
                }
            }
            .task { loadMembers() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            if isGroup { try PairedChats.renameGroup(room, to: title) }
                            else { try PairedChats.rename(room, to: title) }
                            onRename()
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func setUnreadBadgeMuted(_ muted: Bool) {
        do {
            try PairedChats.setUnreadBadgeMuted(muted, in: room)
            unreadBadgeMuted = muted
            muteError = nil
            onRename()
        } catch {
            muteError = error.localizedDescription
        }
    }

    private func reopenInvitation(resend: Bool = false) {
        guard serverAllowed, !reopeningInvitation else { return }
        reopeningInvitation = true
        invitationError = nil
        invitationSent = false
        Task {
            defer { reopeningInvitation = false }
            do {
                let code = try await PairedChats.invitation(for: room, resend: resend)
                if resend { invitationSent = true }
                else { invitation = code }
            } catch { invitationError = error.localizedDescription }
        }
    }

    private func loadMembers() {
        do {
            let identity = try TestDeviceIdentity.loadOrCreate()
            let state = try GroupChatMembership.load(room)
            isGroup = try PairedChats.isGroup(room)
            canAddMembers = isGroup && state?.ownerPrivateKey != nil
            canShareInvitation = room.peerUserID != nil && !isGroup
            if let state,
               let roster = try GroupChatMembership.latest(state, room: room) {
                memberKeys = roster.devices.map { $0.encryptionKey.base64EncodedString() }
                    .filter { $0 != identity.publicKey.encoded }
            } else {
                memberKeys = [room.peerKey]
            }
            memberNames = Dictionary(try PairedChats.rooms().map { ($0.peerKey, $0.title) },
                                     uniquingKeysWith: { first, _ in first })
        } catch {
            memberKeys = [room.peerKey]
        }
    }

}

private struct PairedChatView: View {
    @AppStorage("chat.tinodePreviewTopic") private var tinodePreviewTopic = ""
    let room: PairedChats.Room
    let serverAllowed: Bool
    let active: Bool
    let onRename: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSettings = false
    @State private var deleted = false
    @State private var chat: PairedChatModel
    @State private var draft = ""
    @State private var submission: UUID?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photo: Data?
    @State private var preparingPhoto = false
    @State private var photoError: String?
    @State private var pendingDeletion: PairedChatMessage?
    @State private var pendingForward: PairedChatMessage?
    @State private var pendingRecall: PairedChatMessage?
    @State private var replyParent: PairedChatMessage?
    @FocusState private var composerFocused: Bool
    @State private var messageActionStatus: String?

    init(room: PairedChats.Room, serverAllowed: Bool, active: Bool, onRename: @escaping () -> Void) {
        self.room = room
        self.serverAllowed = serverAllowed
        self.active = active
        self.onRename = onRename
        _chat = State(initialValue: PairedChatModel(room: room))
    }

    private struct ChatSyncState: Equatable {
        let visible: Bool
        let relay: Bool
    }

    private var usesTinodePreview: Bool { tinodePreviewTopic == room.topic }

    private var pinnedMessage: PairedChatMessage? {
        guard let id = room.pinnedMessageID else { return nil }
        return chat.messages.first { $0.displayID == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            if let status = photoError ?? messageActionStatus ?? (chat.status.isEmpty ? nil : chat.status) {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 6)
            }

            if let photo, let image = UIImage(data: photo) {
                HStack {
                    Image(uiImage: image)
                        .resizable().scaledToFit()
                        .frame(width: 76, height: 62)
                        .accessibilityLabel("Photo ready to send")
                    Button("Remove photo", systemImage: "xmark.circle") {
                        selectedPhoto = nil
                        self.photo = nil
                    }
                    .labelStyle(.iconOnly)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
            }

            if let replyParent {
                HStack(spacing: 10) {
                    Image(systemName: "arrowshape.turn.up.left")
                    Text(replyExcerpt(replyParent)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Cancel reply", systemImage: "xmark.circle") { self.replyParent = nil }
                        .labelStyle(.iconOnly)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.top, 6)
            }

            HStack(alignment: .bottom, spacing: 12) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Image(systemName: usesTinodePreview ? "plus" : "photo")
                        .padding(6)
                }
                .accessibilityLabel("Choose photo")
                .disabled(preparingPhoto || chat.sending || submission != nil || replyParent != nil)
                if usesTinodePreview {
                    TextField("Message", text: $draft, axis: .vertical)
                        .focused($composerFocused)
                        .lineLimit(1...4)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
                } else {
                    TextField("Message", text: $draft, axis: .vertical)
                        .focused($composerFocused)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                }
                Button {
                    photoError = nil
                    messageActionStatus = nil
                    submission = UUID()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .tint(usesTinodePreview ? .green : .accentColor)
                }
                .accessibilityLabel(photo == nil ? "Send message" : "Send photo")
                .disabled(!serverAllowed || !chat.ready || chat.sending || submission != nil ||
                          preparingPhoto || (photo == nil &&
                          (message.isEmpty || composedMessage.utf8.count > PairedChatCrypto.maximumTextBytes)))
            }
            .padding()
            .background(.bar)
        }
        .navigationTitle(room.title)
        .toolbar {
            Button("Chat settings", systemImage: "info.circle") { showingSettings = true }
                .labelStyle(.iconOnly)
        }
        .sheet(isPresented: $showingSettings, onDismiss: {
            if deleted {
                dismiss()
                onRename()
            }
        }) {
            ChatSettingsView(room: room, serverAllowed: serverAllowed, onRename: onRename) {
                deleted = true
            }
        }
        .sheet(isPresented: Binding(get: { pendingForward != nil }, set: { if !$0 { pendingForward = nil } })) {
            if let message = pendingForward {
                ForwardMessageSheet(message: message, source: room, serverAllowed: serverAllowed) {
                    messageActionStatus = $0
                }
            }
        }
        .alert("Delete message for me?", isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }
        ), presenting: pendingDeletion) { message in
            Button("Delete for me", role: .destructive) {
                do { try chat.deleteForMe(message) }
                catch { messageActionStatus = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes the message from this device’s chat history.")
        }
        .alert("Recall message for everyone?", isPresented: Binding(
            get: { pendingRecall != nil }, set: { if !$0 { pendingRecall = nil } }
        ), presenting: pendingRecall) { message in
            Button("Recall", role: .destructive) {
                Task {
                    do { try await chat.recall(message, serverAllowed: serverAllowed) }
                    catch { messageActionStatus = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The message will disappear from updated Kinlofolio chats when they sync. Saved copies may still exist.")
        }
        .task(id: selectedPhoto) {
            guard let item = selectedPhoto else { return }
            preparingPhoto = true
            photoError = nil
            photo = nil
            defer {
                if selectedPhoto == item { preparingPhoto = false }
            }
            do {
                guard let original = try await item.loadTransferable(type: Data.self)
                else { throw PairedChatCrypto.Failure.invalidPhoto }
                let preview = try await Task.detached(priority: .userInitiated) {
                    try ChatPhotoPreview.prepare(original)
                }.value
                try Task.checkCancellation()
                if selectedPhoto == item { photo = preview }
            } catch {
                if !Task.isCancelled, selectedPhoto == item {
                    photoError = PairedChatCrypto.Failure.invalidPhoto.errorDescription
                }
            }
        }
        .task(id: ChatSyncState(visible: active && scenePhase == .active, relay: serverAllowed)) {
            guard active, scenePhase == .active else { return }
            await chat.run(serverAllowed: serverAllowed)
        }
        .task(id: active && serverAllowed ? submission : nil) {
            guard active, serverAllowed, submission != nil else { return }
            if let photo {
                if await chat.sendPhoto(photo, serverAllowed: true) {
                    selectedPhoto = nil
                    self.photo = nil
                }
            } else {
                let text = composedMessage
                if await chat.send(text, serverAllowed: true), composedMessage == text {
                    draft = ""
                    replyParent = nil
                }
            }
            submission = nil
        }
    }

    private func reply(_ message: PairedChatMessage) {
        photo = nil
        selectedPhoto = nil
        replyParent = message
        composerFocused = true
    }

    private func replyExcerpt(_ message: PairedChatMessage) -> String {
        if message.photo != nil { return "Photo" }
        let lines = message.text.split(whereSeparator: \.isNewline)
        return String((lines.first { !$0.hasPrefix("> ") } ?? "").prefix(160))
    }

    private var composedMessage: String {
        guard let replyParent else { return message }
        return "> \(replyExcerpt(replyParent))\n\n\(message)"
    }

    private func canRecall(_ message: PairedChatMessage) -> Bool {
        guard serverAllowed, message.outgoing else { return false }
        return message.senderDeviceID != nil || ((try? PairedChats.isGroup(room)) == false)
    }

    private func recall(_ message: PairedChatMessage) {
        pendingRecall = message
    }

    private func togglePin(_ message: PairedChatMessage) {
        do {
            try PairedChats.toggleMessagePin(message.displayID, in: room)
            messageActionStatus = nil
            onRename()
        } catch {
            messageActionStatus = error.localizedDescription
        }
    }

    private func pinnedBar(_ message: PairedChatMessage, scroll: ScrollViewProxy) -> some View {
        Button {
            withAnimation { scroll.scrollTo(message.displayID, anchor: .center) }
        } label: {
            Label {
                Text(message.photo == nil ? message.text : "Photo").lineLimit(1)
            } icon: {
                Image(systemName: "pin.fill")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.medium))
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .accessibilityLabel("Pinned message, " + (message.photo == nil ? message.text : "Photo"))
        .accessibilityHint("Jumps to the message")
        .contextMenu {
            Button("Unpin message", systemImage: "pin.slash") { togglePin(message) }
        }
    }

    private func forward(_ message: PairedChatMessage) {
        messageActionStatus = nil
        pendingForward = message
    }

    private func delete(_ message: PairedChatMessage) {
        messageActionStatus = nil
        pendingDeletion = message
    }

    private var message: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if chat.messages.isEmpty {
                        Text("No messages yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 30)
                    }
                    if usesTinodePreview {
                        TinodeConversationPreview(messages: chat.messages, peerReadThrough: chat.peerReadThrough,
                                                  pinnedMessageID: room.pinnedMessageID, onTogglePin: togglePin,
                                                  onReply: reply, onForward: forward,
                                                  onRecall: recall, canRecall: canRecall, onDelete: delete)
                    } else {
                        ForEach(chat.messages, id: \.displayID) { message in
                            standardMessageRow(message).id(message.displayID)
                        }
                    }
                    Color.clear.frame(height: 1).id("latest-message")
                }
                .padding()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let pinnedMessage { pinnedBar(pinnedMessage, scroll: scroll) }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.messages.count, initial: true) { _, _ in
                scroll.scrollTo("latest-message", anchor: .bottom)
            }
        }
    }

    private func standardMessageRow(_ message: PairedChatMessage) -> some View {
        let recallAction: ((PairedChatMessage) -> Void)? = canRecall(message) ? { recall($0) } : nil
        return VStack(alignment: .trailing, spacing: 4) {
            if let photo = message.photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .frame(maxWidth: 260, maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Text(message.text).textSelection(.enabled)
            }
            if let status = message.deliveryStatus(peerReadThrough: chat.peerReadThrough) {
                MessageDeliveryIndicator(status: status).font(.caption2)
            }
        }
        .padding(12)
        .background(message.outgoing ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 15))
        .frame(maxWidth: .infinity, alignment: message.outgoing ? .trailing : .leading)
        .contextMenu {
            ChatMessageMenu(message: message, isPinned: room.pinnedMessageID == message.displayID,
                            onTogglePin: togglePin, onReply: reply, onForward: forward,
                            onRecall: recallAction, onDelete: delete)
        }
        .accessibilityLabel(message.outgoing
            ? "You: \(message.photo == nil ? message.text : "Photo")"
            : "Paired device: \(message.photo == nil ? message.text : "Photo")")
    }
}

extension PairedChatMessage {
    var displayID: String { "\(id.uuidString)|\(senderDeviceID?.uuidString ?? String(outgoing))" }
}

struct ChatMessageMenu: View {
    let message: PairedChatMessage
    let isPinned: Bool
    let onTogglePin: (PairedChatMessage) -> Void
    let onReply: (PairedChatMessage) -> Void
    let onForward: (PairedChatMessage) -> Void
    let onRecall: ((PairedChatMessage) -> Void)?
    let onDelete: (PairedChatMessage) -> Void

    var body: some View {
        if !message.text.isEmpty {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
        }
        Button("Reply", systemImage: "arrowshape.turn.up.left") { onReply(message) }
        Button("Forward", systemImage: "arrowshape.turn.up.right") { onForward(message) }
        Button(isPinned ? "Unpin message" : "Pin message", systemImage: isPinned ? "pin.slash" : "pin") {
            onTogglePin(message)
        }
        if let onRecall {
            Button("Recall", systemImage: "arrow.uturn.backward", role: .destructive) { onRecall(message) }
        }
        Button("Delete for me", systemImage: "trash", role: .destructive) { onDelete(message) }
    }
}

private struct ForwardMessageSheet: View {
    let message: PairedChatMessage
    let source: PairedChats.Room
    let serverAllowed: Bool
    let onSent: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rooms: [PairedChats.Room] = []
    @State private var selection: PairedChats.Room?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(.secondary) }
                if rooms.isEmpty {
                    Text("No other chats available.").foregroundStyle(.secondary)
                }
                ForEach(rooms) { room in
                    Button(room.title, systemImage: "lock.bubble") { selection = room }
                        .disabled(working || !serverAllowed)
                }
                if !serverAllowed {
                    Text("Switch to Automatic or Server only to forward to another chat.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if working { SwiftUI.ProgressView() }
            }
            .navigationTitle("Forward message")
            .toolbar { Button("Cancel") { dismiss() }.disabled(working) }
            .interactiveDismissDisabled(working)
            .alert("Forward message?", isPresented: Binding(
                get: { selection != nil }, set: { if !$0 { selection = nil } }
            ), presenting: selection) { room in
                Button("Forward") { send(to: room) }
                Button("Cancel", role: .cancel) {}
            } message: { room in
                Text("Send an encrypted copy to \(room.title).")
            }
            .task {
                do {
                    rooms = try PairedChats.rooms().filter { $0.ownerUsername == source.ownerUsername && $0.id != source.id }
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func send(to room: PairedChats.Room) {
        guard !working, serverAllowed else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            let destination = PairedChatModel(room: room)
            if await destination.forward(message, serverAllowed: true) {
                onSent("Forwarded to \(room.title) for sending.")
                dismiss()
            } else {
                error = destination.status.isEmpty ? "Could not forward the message." : destination.status
            }
        }
    }
}
