import Foundation

struct Message: Codable, Identifiable, Equatable {
    let id: UUID
    let text: String
    let date: Date
    let outgoing: Bool
    var delivered: Bool
}

struct Conversation: Codable {
    var name: String
    var unread = 0
    var messages: [Message] = []
}

/// Chat history: one JSON file per person, named after their ID.
final class Store {
    private(set) var conversations: [UUID: Conversation] = [:]
    private let folder: URL

    init(folder: URL) throws {
        self.folder = folder.appendingPathComponent("history")
        let fm = FileManager.default
        try fm.createDirectory(at: self.folder, withIntermediateDirectories: true)
        for file in try fm.contentsOfDirectory(at: self.folder, includingPropertiesForKeys: nil) {
            guard file.pathExtension == "json",
                  let peer = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
            do {
                conversations[peer] = try JSONDecoder().decode(Conversation.self, from: Data(contentsOf: file))
            } catch {
                // Keep an unreadable file aside so that new messages do not overwrite it.
                try? fm.moveItem(at: file, to: file.appendingPathExtension("corrupt-\(UUID().uuidString)"))
            }
        }
    }

    /// Changes one conversation and writes it to disk. Memory is left unchanged if the write fails.
    func update(_ peer: UUID, name: String? = nil, _ change: (inout Conversation) -> Void) throws {
        var conversation = conversations[peer] ?? Conversation(name: name ?? "Unknown")
        if let name { conversation.name = name }
        change(&conversation)
        let file = folder.appendingPathComponent("\(peer.uuidString).json")
        try JSONEncoder().encode(conversation).write(to: file, options: .atomic)
        conversations[peer] = conversation
    }
}
