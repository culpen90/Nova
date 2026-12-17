import Foundation
@testable import NovaCore

/// Script Ollama at the HTTP boundary. No test parses the submitted prompt to
/// choose a response. This lets a model choose a different step from what the
/// retired command parser would have produced, even with Always Allow enabled.
actor ModelFixture {
    /// A complete canned HTTP response. Use real JSON to test malformed batches
    /// and correlation IDs through the production decoder, without a local port.
    struct Reply: Sendable {
        /// Status returned to the client, normally 200.
        let status: Int
        /// Encoded message envelope, or an error for failure tests.
        let body: Data

        /// Build from fixture-owned JSON only. Encoding failures are test bugs.
        init(_ json: [String: Any], status: Int = 200) {
            self.status = status
            body = try! JSONSerialization.data(withJSONObject: json)
        }

        /// A normal final reply. Even command-like strings remain text.
        static func text(_ content: String) -> Reply {
            Reply(["done": true, "message": ["role": "assistant", "content": content]])
        }

        /// Model one batch in wire order. Give each call a distinct ID so a
        /// test can detect a swapped result, including two calls of one kind.
        static func tools(_ calls: (String, [String: String])...) -> Reply {
            let batch: [[String: Any]] = calls.enumerated().map { index, call in
                ["id": "call_\(index)", "function": ["name": call.0, "arguments": call.1] as [String: Any]]
            }
            return Reply(["done": true, "message": [
                "role": "assistant", "content": "", "tool_calls": batch
            ] as [String: Any]])
        }

        /// Convenience for a single proposal with zero or more string arguments.
        static func tool(_ name: String, _ arguments: [String: String] = [:]) -> Reply {
            tools((name, arguments))
        }
    }

    /// Consume one response per request. A surprise classifier or retry fails
    /// immediately instead of falling through to the user's real Ollama server.
    private var replies: [Reply]
    /// Capture the actual serialized POSTs in order, isolated to this fixture.
    private(set) var requests: [URLRequest] = []

    /// Each test owns a fresh script. No global URL registrations need cleanup.
    init(_ replies: [Reply]) { self.replies = replies }

    /// Keep the fixture alive for the lifetime of its client. No actor cycle
    /// exists because the fixture holds only responses and captured requests.
    nonisolated var client: Qwen {
        Qwen { request in try await self.respond(to: request) }
    }

    /// Return only scripted data and preserve the requested URL in the HTTP
    /// response. The client still checks status, cancellation and response shape.
    private func respond(to request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw NovaError("Unexpected extra model request.") }
        let reply = replies.removeFirst()
        return (reply.body, HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                            httpVersion: nil, headerFields: nil)!)
    }
}
