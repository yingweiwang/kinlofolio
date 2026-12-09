import SwiftUI
import KinlofolioCore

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
    @StateObject private var libraries = LibraryHost()
    @State private var selectedGroup = "personal"
    @State private var tab = PreviewLaunch.tabIndex
    @State private var mode = 0
    @State private var lan = true
    @State private var peerWiFi = true
    @State private var bluetooth = true

    private var group: PreviewGroup { SampleGroups.group(selectedGroup) }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        Label("Development preview", systemImage: "hammer")
                        Text("Sample groups only. Accounts, storage, encryption and network delivery are not connected.")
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
            .tag(0)

            preview(title: "Chats", icon: "bubble.left.and.bubble.right",
                    description: "Private conversations will appear here.")
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
                .tag(1)

            MemoriesTab(library: libraries.library(for: group), groupID: $selectedGroup)
                .id("memories-\(selectedGroup)")
                .tabItem { Label("Memories", systemImage: "photo.on.rectangle") }
                .tag(2)
            DocumentsTab(library: libraries.library(for: group), groupID: $selectedGroup)
                .id("documents-\(selectedGroup)")
                .tabItem { Label("Documents", systemImage: "doc") }
                .tag(3)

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
            .tag(4)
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
                    ForEach(SampleGroups.all) { group in Text(group.name).tag(group.id) }
                }
                .pickerStyle(.menu)
            }
            .padding()
            .navigationTitle(title)
        }
    }
}
