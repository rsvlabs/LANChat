// No @State here: it needs a macro plugin that the Command Line Tools may not include.
import AppKit
import SwiftUI

struct Contact: Identifiable {
    let id: UUID
    let name: String
    let online: Bool
    let unread: Int
}

final class Model: ObservableObject {
    // Marked read after the selection is stored, so the chat on screen is the one cleared.
    @Published var selected: UUID? { didSet { DispatchQueue.main.async { self.markRead() } } }
    @Published var drafts: [UUID: String] = [:]
    @Published var problem: String?

    private(set) var node: Node?
    private(set) var myName = ""

    init() {
        do {
            // LANCHAT_PROFILE runs a second, separate copy on one Mac for trying things out.
            let profile = ProcessInfo.processInfo.environment["LANCHAT_PROFILE"] ?? "default"
            let folder = try FileManager.default
                .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("LANChat/\(profile)")
            let store = try Store(folder: folder)

            let idFile = folder.appendingPathComponent("id")
            let saved = (try? String(contentsOf: idFile, encoding: .utf8)).flatMap(UUID.init(uuidString:))
            let id = saved ?? UUID()
            if saved == nil { try id.uuidString.write(to: idFile, atomically: true, encoding: .utf8) }

            myName = Host.current().localizedName ?? "Mac"
            if profile != "default" { myName += " (\(profile))" }

            let node = Node(id: id, name: myName, store: store)
            node.onChange = { [weak self] in self?.changed() }
            node.onIncoming = { [weak self] _ in
                NSSound(named: "Ping")?.play()
                // Runs after the message is counted, so an open chat does not stay unread.
                DispatchQueue.main.async { self?.markRead() }
            }
            node.onProblem = { [weak self] in self?.problem = $0 }
            self.node = node
            try node.start()

            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                   object: nil, queue: .main) { [weak self] _ in self?.markRead() }
        } catch {
            problem = "Could not start: \(error.localizedDescription)"
        }
    }

    /// Everyone online now, plus everyone with history. Online people come first.
    var contacts: [Contact] {
        guard let node else { return [] }
        let ids = Set(node.online.keys).union(node.store.conversations.keys)
        return ids.map { id in
            let saved = node.store.conversations[id]
            return Contact(id: id, name: node.online[id]?.name ?? saved?.name ?? "Unknown",
                           online: node.online[id] != nil, unread: saved?.unread ?? 0)
        }
        .sorted { ($0.online ? 0 : 1, $0.name, $0.id.uuidString) < ($1.online ? 0 : 1, $1.name, $1.id.uuidString) }
    }

    func messages(_ peer: UUID) -> [Message] {
        node?.store.conversations[peer]?.messages ?? []
    }

    func send(to peer: UUID) {
        let text = (drafts[peer] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let node else { return }
        guard text.utf8.count <= Node.maxTextBytes else {
            problem = "That message is too long to send."
            return
        }
        do {
            try node.send(text, to: peer)
            drafts[peer] = ""
            problem = nil
        } catch {
            problem = "Cannot save history: \(error.localizedDescription)"
        }
    }

    var unread: Int {
        node?.store.conversations.values.reduce(0) { $0 + $1.unread } ?? 0
    }

    private func changed() {
        objectWillChange.send()
        NSApp?.dockTile.badgeLabel = unread > 0 ? "\(unread)" : nil
    }

    func markRead() {
        // The menu bar item is a window too, so look for the chat window itself.
        let chatShowing = NSApp?.windows.contains {
            $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible && !$0.isMiniaturized
        } ?? false
        guard NSApp?.isActive == true, chatShowing,
              let peer = selected, let node, (node.store.conversations[peer]?.unread ?? 0) > 0 else { return }
        try? node.store.update(peer) { $0.unread = 0 }
        changed()
    }
}

struct MainView: View {
    @ObservedObject var model: Model

    var body: some View {
        NavigationSplitView {
            List(model.contacts, selection: $model.selected) { contact in
                HStack {
                    Circle().fill(contact.online ? Color.green : Color.gray.opacity(0.4)).frame(width: 8, height: 8)
                    Text(contact.name).lineLimit(1)
                    Spacer()
                    if contact.unread > 0 { Text("\(contact.unread)").bold().foregroundStyle(.tint) }
                }
                .help(contact.online ? "Online" : "Offline")
                .tag(contact.id)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200)
            .safeAreaInset(edge: .bottom) {
                Text("You are \(model.myName)").font(.caption).foregroundStyle(.secondary).padding(8)
            }
        } detail: {
            VStack(spacing: 0) {
                if let problem = model.problem {
                    Text(problem).font(.callout).foregroundStyle(.red).padding(8).textSelection(.enabled)
                }
                if let peer = model.selected, let contact = model.contacts.first(where: { $0.id == peer }) {
                    chat(contact)
                } else {
                    Text(model.contacts.isEmpty ? "Nobody else is on the network yet." : "Choose someone to chat with.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 560, minHeight: 360)
        .onAppear { DispatchQueue.main.async { model.markRead() } }
    }

    private func chat(_ contact: Contact) -> some View {
        let messages = model.messages(contact.id)
        return VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(messages) { bubble($0) }
                    }
                    .padding()
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: messages.count) {
                    if let last = messages.last { scroll.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .id(contact.id) // A fresh scroll position for each person.
            Divider()
            HStack {
                TextField(contact.online ? "Message" : "Offline: will send when they return",
                          text: Binding(get: { model.drafts[contact.id] ?? "" },
                                        set: { model.drafts[contact.id] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.send(to: contact.id) }
                Button("Send") { model.send(to: contact.id) }
            }
            .padding(10)
        }
        .navigationTitle(contact.name)
        .navigationSubtitle(contact.online ? "Online" : "Offline")
    }

    private func bubble(_ message: Message) -> some View {
        VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 2) {
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(message.outgoing ? Color.accentColor.opacity(0.25) : Color.gray.opacity(0.18))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(message.date.formatted(date: .abbreviated, time: .shortened)
                 + (message.outgoing && !message.delivered ? " · waiting to send" : ""))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: message.outgoing ? .trailing : .leading)
        .id(message.id)
    }
}

/// The menu under the status bar icon.
struct StatusMenu: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let online = model.contacts.filter(\.online)
        let waiting = model.contacts.filter { !$0.online && $0.unread > 0 }
        if online.isEmpty { Text("Nobody else is online") }
        ForEach(online + waiting) { contact in
            Button((contact.online ? "🟢 " : "⚪️ ") + contact.name
                   + (contact.unread > 0 ? "  (\(contact.unread) new)" : "")) {
                model.selected = contact.id
                showWindow()
            }
        }
        Divider()
        Button("Open LANChat") { showWindow() }
        Button("Quit LANChat") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func showWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Closing the window leaves the app running, so messages still arrive.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct LANChatApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        Window("LANChat", id: "main") { MainView(model: model) }
        MenuBarExtra {
            StatusMenu(model: model)
        } label: {
            // Filled, with a count, while there are unread messages.
            Image(systemName: model.unread > 0 ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right")
            if model.unread > 0 { Text("\(model.unread)") }
        }
    }
}
