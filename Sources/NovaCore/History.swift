import Foundation

public struct Turn: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, voice, reply, activity, issue }
    public let id: UUID
    public let kind: Kind
    public let text: String
    public let date: Date
    public init(_ kind: Kind, _ text: String) {
        id = UUID()
        date = Date()
        self.kind = kind
        self.text = text
    }
    public var fromUser: Bool { kind == .text || kind == .voice }
}

public struct Journal: Codable, Sendable {
    public var turns: [Turn] = []
    public var memories: [String] = []
    public init() {}

    /// Retain the entire submitted turn, including the end of a long request.
    /// Bound the journal by whole entries so Copy and round trips through the
    /// local JSON file preserve the same text Qwen received. Older truncated
    /// entries remain readable but their missing suffixes cannot be recovered.
    public mutating func record(_ kind: Turn.Kind, _ text: String) {
        turns.append(Turn(kind, text))
        if turns.count > 250 { turns.removeFirst(turns.count - 250) }
    }

    public mutating func remember(_ text: String) throws {
        guard !text.isEmpty, text.count <= 300 else { throw NovaError("Use a memory of 1–300 characters.") }
        if memories.contains(text) { return }
        guard memories.count < 32 else { throw NovaError("Memory is full. Remove an entry in Settings.") }
        memories.append(text)
    }
}

public struct JournalStore {
    public let directory: URL
    public var file: URL { directory.appending(path: "conversation.json") }
    public init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,
                    in: .userDomainMask)[0].appending(path: "NovaAssistant")) { self.directory = directory }

    public func load() throws -> Journal {
        guard FileManager.default.fileExists(atPath: file.path) else { return Journal() }
        return try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file))
    }

    public func save(_ journal: Journal) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(journal)
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
