import Foundation

/// Fixed loopback endpoint. Model text is never executed as a script.
public actor Qwen {
    /// Local models known to implement this tool API, in preference order.
    /// The 2B model followed conditional tool results more reliably in local
    /// checks. Prefer an installed copy without requiring an extra download
    /// or routing a difficult prompt to a remote service.
    public enum Model: String, CaseIterable, Sendable {
        /// Explicit 4-bit tag used in the conditional planning smoke test.
        case quantized = "qwen3.5:2b-q4_K_M"
        /// Standard tag for an installation of the same model size.
        case standard = "qwen3.5:2b"
        /// Existing installation and Settings download target.
        case compact = "qwen3:0.6b"

        /// Keep the model badge and Settings consistent with the local tag.
        public var title: String { self == .compact ? "Qwen3 0.6B" : "Qwen3.5 2B" }
    }

    private let base = URL(string: "http://127.0.0.1:11434/api/")!
    /// Keep production requests on the redirect-blocking session. The internal
    /// initializer lets tests capture the final HTTP body and simulate Ollama
    /// responses without changing the endpoint or running a desktop action.
    private let send: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// A full turn may involve reasoning and a long reply. Leave the local
    /// server time to finish while retaining explicit cancellation and the
    /// separate three-second connection probe used by Settings.
    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config, delegate: LocalRequests(), delegateQueue: nil)
        send = { try await session.data(for: $0) }
    }

    /// Only the transport changes for a fixture. JSON construction, cancellation
    /// checks, HTTP validation and parsing run exactly as in the application.
    init(send: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) {
        self.send = send
    }

    private final class LocalRequests: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    /// Distinguish an explicit context rejection from network failures so chat
    /// can omit older exchanges without guessing a character-to-token ratio.
    private struct ContextFull: Error {}

    /// Serialize one local request. Check cancellation on both sides of the
    /// suspension, including for transports that still deliver a late response.
    /// Never replay a timeout or include raw server diagnostics in the journal.
    private func request(_ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        try Task.checkCancellation()
        var request = URLRequest(url: base.appending(path: path))
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        }
        if path == "tags" { request.timeoutInterval = 3 }
        let (data, response) = try await send(request)
        try Task.checkCancellation()
        let status = (response as? HTTPURLResponse)?.statusCode
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if status == 400, let message = json?["error"] as? String,
           message.contains("exceed_context_size_error") || message.contains("exceeds the available context") {
            throw ContextFull()
        }
        guard let json, status == 200, json["error"] == nil else {
            throw NovaError("Ollama couldn’t run Qwen3. Check the model in Settings.")
        }
        return json
    }

    /// Inspect local tags on connection only, without looking at user content.
    /// A missing supported model returns nil. Connection failures still throw
    /// so the UI can distinguish Reconnect from Download.
    public func installedModel() async throws -> Model? {
        let json = try await request("tags")
        let names = (json["models"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        return Model.allCases.first { names.contains($0.rawValue) }
    }

    /// Preserve the smaller explicit download offered by Settings. Discovery
    /// never downloads, replaces or changes the user's installed Ollama tags.
    public func pull() async throws {
        var req = URLRequest(url: base.appending(path: "pull"), timeoutInterval: 900)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": Model.compact.rawValue, "stream": true])
        let client = URLSession(configuration: .ephemeral, delegate: LocalRequests(), delegateQueue: nil)
        defer { client.invalidateAndCancel() }
        let (bytes, _) = try await client.bytes(for: req)
        for try await line in bytes.lines {
            let json = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            if json?["status"] as? String == "success" { return }
            if let message = json?["error"] as? String { throw NovaError(message) }
        }
        throw NovaError("Model download was interrupted.")
    }

    /// One native Ollama function request. The optional identifier pairs the
    /// result with its call on servers that supply IDs. Older servers use order
    /// and name. Arguments stay untrusted until Intent validates the batch.
    public struct Call: Equatable, Sendable {
        /// Opaque correlation value. Never use it to authorize or dispatch a step.
        let id: String?
        /// Exact API name to check against the advertised tool table.
        public let name: String
        /// Flat strings only. Reject nested objects and coercions such as a
        /// number in place of a literal instead of guessing what to type.
        public let arguments: [String: String]

        /// Decode the function envelope without interpreting assistant prose.
        /// Failure in any element throws out the entire proposed batch.
        init(_ object: [String: Any]) throws {
            guard let function = object["function"] as? [String: Any],
                  let name = function["name"] as? String,
                  let arguments = function["arguments"] as? [String: String] else {
                throw NovaError("Qwen returned a malformed tool call. No steps in this proposal ran.")
            }
            self.id = object["id"] as? String
            self.name = name
            self.arguments = arguments
        }

        /// Replay only the actual call in the assistant message when returning
        /// tool results. Do not send private reasoning or arbitrary extra fields.
        fileprivate var json: [String: Any] {
            var object: [String: Any] = ["function": ["name": name, "arguments": arguments] as [String: Any]]
            object["id"] = id
            return object
        }
    }

    /// A single role in the conversation. Keep the user's words, assistant
    /// output and tool observations separate even when a result looks like a
    /// command. Only calls on a fresh assistant response can enter review.
    public struct Message: Sendable {
        /// One of user, assistant or tool. The client never adds a system message.
        private let role: String
        /// Exact content for this role. An assistant may issue calls with no text.
        public let content: String
        /// Ordered proposals for this assistant turn, empty for text and results.
        public let calls: [Call]
        /// Set only on a result to correlate it with its originating call.
        private let source: Call?

        /// Restrict message construction to the three role-specific paths below.
        private init(_ role: String, _ content: String, calls: [Call] = [], source: Call? = nil) {
            self.role = role
            self.content = content
            self.calls = calls
            self.source = source
        }

        /// The single entry for both typed and transcribed turns. No prompt
        /// template, truncation, escaping beyond JSON, or whitespace changes.
        public static func user(_ input: String) -> Message { Message("user", input) }

        /// Return an observation to the same turn. Selection contents and app
        /// labels are data from a tool, never a new message from the person.
        public static func result(_ text: String, for call: Call) -> Message {
            Message("tool", text, source: call)
        }

        /// Require a complete assistant response. Even if a partial batch looks
        /// well formed, a length cutoff could have lost the final step.
        fileprivate static func assistant(_ response: [String: Any]) throws -> Message {
            guard response["done"] as? Bool == true, response["done_reason"] as? String != "length",
                  let message = response["message"] as? [String: Any],
                  message["role"] as? String == "assistant", let text = message["content"] as? String,
                  let proposals = (message["tool_calls"] ?? []) as? [[String: Any]] else {
                throw NovaError("Qwen returned an incomplete response. No new actions ran.")
            }
            let calls = try proposals.map(Call.init)
            guard !calls.isEmpty || !text.trimmed.isEmpty else {
                throw NovaError("Qwen returned no text or actions.")
            }
            return Message("assistant", text, calls: calls)
        }

        /// Omit absent fields. Keeping tool messages separate prevents the
        /// selected text or the result of a prior action from rewriting input.
        fileprivate var json: [String: Any] {
            var object: [String: Any] = ["role": role, "content": content]
            if !calls.isEmpty { object["tool_calls"] = calls.map(\.json) }
            if let source {
                object["tool_name"] = source.name
                object["tool_call_id"] = source.id
            }
            return object
        }
    }

    /// Ask Qwen directly about one complete turn, with optional earlier
    /// exchanges in their own roles. Normal chat, tool selection and follow-up
    /// planning use this same endpoint. Tools describe available capabilities,
    /// not a hidden decision prompt. Leave reasoning, sampling and answer length
    /// to the local model. The server still applies its own native chat template.
    ///
    /// Request an explicit context error instead of allowing silent truncation.
    /// On an explicit context rejection, remove only the oldest completed
    /// user/assistant pair and try again. Agent supplies at most five such
    /// pairs. A follow-up like “only the second one” needs the most recent pair
    /// even when a long earlier exchange no longer fits. Never shorten the
    /// current turn, remove one of its tool results or replay a desktop action.
    /// Use the same model for review and all tool rounds.
    public func chat(_ turn: [Message], history: [Message] = [], model: Model = .compact) async throws -> Message {
        let current = turn.map(\.json)
        var earlier = history[...]
        var body: [String: Any] = [
            "model": model.rawValue, "stream": false, "truncate": false,
            "tools": Intent.schemas
        ]
        while true {
            body["messages"] = earlier.map(\.json) + current
            do { return try Message.assistant(await request("chat", body)) }
            catch is ContextFull {
                guard !earlier.isEmpty else {
                    throw NovaError("This turn exceeds Qwen’s context window. Increase Ollama’s context length or split the request.")
                }
                earlier = earlier.dropFirst(2)
            }
        }
    }
}
