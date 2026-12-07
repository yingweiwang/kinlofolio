import SwiftUI

@main
struct KinlofolioApp: App {
    var body: some Scene {
        WindowGroup { PrototypeHome() }
    }
}

private struct PreviewGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let audience: String
}

private struct PrototypeHome: View {
    private let groups = [
        PreviewGroup(id: "personal", name: "Personal", audience: "Only you"),
        PreviewGroup(id: "household", name: "Household", audience: "Sample household"),
        PreviewGroup(id: "family", name: "Family", audience: "Sample family")
    ]
    @State private var selectedGroup = "personal"
    @State private var mode = 0
    @State private var lan = true
    @State private var peerWiFi = true
    @State private var bluetooth = true

    private var group: PreviewGroup {
        groups.first { $0.id == selectedGroup } ?? groups[0]
    }

    var body: some View {
        TabView {
            NavigationStack {
                List {
                    Section {
                        Label("Development preview", systemImage: "hammer")
                        Text("Sample groups only. Accounts, storage, encryption and network delivery are not connected.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Group") {
                        Picker("Audience", selection: $selectedGroup) {
                            ForEach(groups) { group in Text(group.name).tag(group.id) }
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

            preview(title: "Chats", icon: "bubble.left.and.bubble.right",
                    description: "Private conversations will appear here.")
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
            preview(title: "Memories", icon: "photo.on.rectangle",
                    description: "Shared albums and preserved originals will appear here.")
                .tabItem { Label("Memories", systemImage: "photo.on.rectangle") }
            preview(title: "Documents", icon: "doc",
                    description: "Group documents and versions will appear here.")
                .tabItem { Label("Documents", systemImage: "doc") }

            NavigationStack {
                Form {
                    Section("Transport policy preview") {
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
                        Text("This exercises the core policy only. It does not connect to any network. Settings reset when the preview closes.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("Settings")
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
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

    private func preview(title: String, icon: String, description: String) -> some View {
        NavigationStack {
            VStack(spacing: 16) {
                Label(group.name + " · " + group.audience, systemImage: "person.2")
                    .font(.subheadline).foregroundStyle(.secondary)
                ContentUnavailableView(title, systemImage: icon,
                    description: Text(description + " This is a development preview."))
                Picker("Group", selection: $selectedGroup) {
                    ForEach(groups) { group in Text(group.name).tag(group.id) }
                }
                .pickerStyle(.menu)
            }
            .padding()
            .navigationTitle(title)
        }
    }
}
