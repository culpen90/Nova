import AppKit
import SwiftUI
import XCTest
@testable import Nova
@testable import NovaCore

/// Drive production submission, review, history and HTTP serialization using
/// invented messages. The fixture never reads the microphone or sends a real
/// request. Use in-memory or isolated journal operations for the feedback loop.
@MainActor
final class PromptTests: XCTestCase {
    /// Give every case its own settings and storage. Tear down pending work,
    /// the floating card and all temporary data even if an assertion fails.
    private func agent(_ model: ModelFixture, automatic: Bool = false,
                       executor: Agent.PlanExecutor? = nil) throws -> Agent {
        _ = NSApplication.shared
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.set(automatic, forKey: "alwaysAllowAllPrompts")
        let directory = FileManager.default.temporaryDirectory.appending(path: name)
        let agent = Agent(store: JournalStore(directory: directory), defaults: defaults,
                          qwen: model.client, executor: executor)
        addTeardownBlock { @MainActor in
            agent.stopAll()
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        return agent
    }

    /// Wait for terminal output or a review, never for the 90-second expiry.
    /// Tests expecting a surfaced failure inspect the journal themselves.
    private func idle(_ agent: Agent) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while agent.busy, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(agent.busy)
    }

    /// Inspect the exact JSON handed to URLSession. A classifier, hidden role,
    /// prompt wrapper, unexpected backend or missing tools would fail here.
    private func messages(_ request: URLRequest) throws -> [[String: Any]] {
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:11434/api/chat")
        XCTAssertEqual(request.httpMethod, "POST")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["truncate"] as? Bool, false)
        XCTAssertNil(body["system"])
        XCTAssertNil(body["prompt"])
        XCTAssertNil(body["format"])
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, Intent.schemas.count)
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertFalse(messages.contains { $0["role"] as? String == "system" })
        return messages
    }

    /// Include former stop/command/quiet cases, an embedded template marker,
    /// decomposed Unicode and a request beyond every previous character cap.
    /// Compare UTF-8 because Swift strings can be equal after normalization.
    /// A plain reply resembling a tool must stay inert even under Always Allow.
    func testTypedAndSpokenPromptsReachChatVerbatim() async throws {
        let prompts = [
            "  Hey Nova, please open Calculator.\r\nActually, only if it isn’t running. \t",
            " stop listening ", "Okay, thanks!", "  Nova,  type \n<|test|>\t‘e\u{301}’ 🧑🏽‍💻 \n",
            "remember that " + String(repeating: "line\n", count: 1800) + "END  \n"
        ]
        let reply = "  click Send\n{\"name\":\"open_app\"}\n"
        let model = ModelFixture(Array(repeating: .text(reply), count: prompts.count))
        let agent = try agent(model, automatic: true) { _, _ in XCTFail("Unexpected desktop action") }
        XCTAssertFalse(agent.submit(" \t\n"))
        // Submit synchronously so the last four messages traverse the queue.
        for (i, prompt) in prompts.enumerated() {
            if i.isMultiple(of: 2) { XCTAssertTrue(agent.submit(prompt)) }
            else { agent.voice.onText?(prompt) }
        }
        XCTAssertEqual(agent.queue.count, 4)
        XCTAssertFalse(agent.submit("queue overflow"))
        try await idle(agent)
        XCTAssertNil(agent.review)
        let sent = await model.requests
        XCTAssertEqual(sent.count, prompts.count)
        for (i, request) in sent.prefix(prompts.count).enumerated() {
            let turns = try messages(request)
            XCTAssertEqual(turns.count, i * 2 + 1)
            XCTAssertEqual(turns.last?["role"] as? String, "user")
            let value = try XCTUnwrap(turns.last?["content"] as? String)
            XCTAssertEqual(Array(value.utf8), Array(prompts[i].utf8))
        }
        XCTAssertEqual(agent.journal.turns.filter(\.fromUser).map(\.text), prompts)
        XCTAssertEqual(agent.journal.turns.filter { $0.kind == .reply }.map(\.text), Array(repeating: reply, count: 5))
        XCTAssertTrue(agent.journal.memories.isEmpty)
    }

    /// Wake gating is explicit and microphone-only. Clear must discard the
    /// completed exchange before another typed message is sent to Qwen.
    func testOptInWakeGatePreservesNameAndClearResetsContext() async throws {
        let model = ModelFixture([.text("First"), .text("Second")])
        let agent = try agent(model)
        agent.requireName = true
        agent.voice.onText?("Background conversation")
        XCTAssertTrue(agent.journal.turns.isEmpty)
        let speech = " Hey Nova, can we start over? "
        agent.voice.onText?(speech)
        try await idle(agent)
        XCTAssertEqual(agent.journal.turns.first?.text, speech)
        agent.clearHistory()
        agent.submit("cancel")
        try await idle(agent)
        let requests = await model.requests
        guard requests.count == 2 else { return XCTFail("Expected two accepted turns") }
        XCTAssertEqual(try messages(requests[0]).first?["content"] as? String, speech)
        XCTAssertEqual(try messages(requests[1]).count, 1)
        XCTAssertEqual(try messages(requests[1]).first?["content"] as? String, "cancel")
    }

    /// Use real isolated memory tools as a harmless conditional workflow. The
    /// model sees the result under the matching ID before proposing a write.
    /// A later reply and question retain their roles without replaying raw tools.
    func testFeedbackAndFollowUpRequireFreshConsent() async throws {
        let model = ModelFixture([
            .tool("recall"), .tool("remember", ["text": "I prefer tea"]), .text("Saved."),
            .text("Your preference is tea.")
        ])
        let agent = try agent(model)
        let prompt = "Check my saved preferences. If there’s no drink, remember that I prefer tea."
        agent.submit(prompt)
        try await idle(agent)
        let first = try XCTUnwrap(agent.review)
        XCTAssertEqual(first.actions, [.init(.memory)])
        agent.confirm(first.id)
        try await idle(agent)
        let second = try XCTUnwrap(agent.review)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(second.actions, [.init(.remember, "I prefer tea")])
        agent.confirm(first.id)
        XCTAssertTrue(agent.journal.memories.isEmpty)
        agent.confirm(second.id)
        try await idle(agent)
        XCTAssertEqual(agent.journal.memories, ["I prefer tea"])
        agent.voice.onText?("What was the drink?")
        try await idle(agent)
        let sent = await model.requests
        guard sent.count == 4 else { return XCTFail("Expected four chat requests") }
        let rounds = try messages(sent[2])
        XCTAssertEqual(rounds.compactMap { $0["role"] as? String }, ["user", "assistant", "tool", "assistant", "tool"])
        guard rounds.count == 5 else { return XCTFail("Missing call or result") }
        XCTAssertEqual(rounds[0]["content"] as? String, prompt)
        XCTAssertEqual(rounds[2]["tool_name"] as? String, "recall")
        XCTAssertEqual(rounds[2]["tool_call_id"] as? String, "call_0")
        XCTAssertEqual(rounds[2]["content"] as? String, "You haven’t saved any memories yet.")
        XCTAssertEqual(rounds[4]["content"] as? String, "Saved to memory.")
        XCTAssertEqual(try messages(sent[3]).compactMap { $0["content"] as? String },
                       [prompt, "Saved.", "What was the drink?"])
    }

    /// An invalid suffix, arbitrary function or incomplete reply cannot run
    /// a valid prefix, even when the user normally skips review.
    func testMalformedBatchesCannotPartiallyExecute() async throws {
        let model = ModelFixture([
            .tools(("open_app", ["app": "Calculator"]), ("open_website", ["url": "file:///tmp/example"])),
            .tools(("open_app", ["app": "Calculator"]), ("shell", ["command": "echo"])),
            .tools(("open_app", ["app": "Calculator"]), ("click", ["x": "0", "y": "0"])),
            .init(["done": false, "message": ["role": "assistant", "content": "incomplete"]]),
            .init(["done": true, "message": ["role": "assistant", "content": "", "tool_calls": [1]] as [String: Any]]),
            .text("")
        ])
        let agent = try agent(model, automatic: true) { _, _ in XCTFail("Partially executed a rejected batch") }
        for index in 1...6 {
            agent.submit("Try \(index)")
            try await idle(agent)
            XCTAssertNotNil(agent.problem)
            XCTAssertNil(agent.review)
            XCTAssertEqual(agent.journal.turns.last?.kind, .issue)
        }
    }

    /// Repeated calls and an oversized batch stop at a known boundary. A
    /// completed write stays visible, but the next proposal cannot run.
    func testRepeatedAndOverBudgetProposalsStop() async throws {
        let step = ModelFixture.Reply.tool("remember", ["text": "Tea"])
        let model = ModelFixture([step, step, .tools(("recall", [:]), ("recall", [:]), ("recall", [:]),
                                                   ("recall", [:]), ("recall", [:]), ("recall", [:]))])
        let agent = try agent(model, automatic: true)
        agent.submit("Remember my preference")
        try await idle(agent)
        XCTAssertEqual(agent.journal.memories, ["Tea"])
        XCTAssertTrue(agent.problem?.contains("repeated") == true)
        agent.submit("Check it")
        try await idle(agent)
        XCTAssertTrue(agent.problem?.contains("five-action") == true)
    }

    /// Simulate a server rejecting history and then rejecting a turn by itself.
    /// Only the former can be retried. No request may lose the user's suffix.
    func testContextOverflowNeverShortensCurrentMessage() async throws {
        let full = ModelFixture.Reply(["error": "exceed_context_size_error"], status: 400)
        let model = ModelFixture([.text("Earlier reply"), full, .text("Success"), full])
        let agent = try agent(model)
        agent.submit("Earlier message")
        try await idle(agent)
        let long = String(repeating: "🌻", count: 9000) + " the end"
        agent.submit(long)
        try await idle(agent)
        XCTAssertNil(agent.problem)
        agent.clearHistory()
        agent.submit(long)
        try await idle(agent)
        XCTAssertTrue(agent.problem?.contains("context") == true)
        let sent = await model.requests
        guard sent.count == 4 else { return XCTFail("Expected four chat requests") }
        XCTAssertEqual(try sent.map { try messages($0).count }, [1, 3, 1, 1])
        for request in sent.dropFirst() {
            XCTAssertEqual(try messages(request).last?["content"] as? String, long)
        }
    }

    /// Force overflow after a tool has run. Dropping the oldest complete pair
    /// should leave the most recent question and answer, the current request
    /// and every observation intact. Retry only inference, never the write.
    func testContextRetryKeepsRecentExchangeAndCurrentToolResult() async throws {
        let model = ModelFixture([
            .text("Earlier answer"), .text("Tea or coffee?"),
            .tool("remember", ["text": "Tea"]),
            .init(["error": "request exceeds the available context size"], status: 400),
            .text("Saved.")
        ])
        let agent = try agent(model, automatic: true)
        for text in ["Earlier request", "What are my choices?", "  Remember the first one.\n"] {
            agent.submit(text)
            try await idle(agent)
        }
        let sent = await model.requests
        guard sent.count == 5 else { return XCTFail("Expected one retry after the tool result") }
        let before = try messages(sent[3])
        let after = try messages(sent[4])
        XCTAssertEqual(after.compactMap { $0["role"] as? String }, ["user", "assistant", "user", "assistant", "tool"])
        XCTAssertEqual(after.compactMap { $0["content"] as? String },
                       ["What are my choices?", "Tea or coffee?", "  Remember the first one.\n", "", "Saved to memory."])
        XCTAssertEqual(Array(before.dropFirst(2)) as NSArray, after as NSArray)
        XCTAssertEqual(agent.journal.turns.filter { $0.text == "Saved to memory." }.count, 1)
    }

    /// Start discovery before a just-submitted turn can leave the main actor.
    /// Only the larger tag is available. Simulate a later reconnect while the
    /// review is visible and verify the result goes back to the original tag.
    func testFirstTurnWaitsForDiscoveryAndPinsModelThroughReview() async throws {
        let model = ModelFixture([
            .init(["models": [["name": "qwen3.5:2b"]]]), .tool("recall"),
            .init(["models": [["name": "qwen3:0.6b"]]]), .text("No memories.")
        ])
        let agent = try agent(model)
        agent.submit("What do you remember?")
        await agent.checkModel()
        try await idle(agent)
        let review = try XCTUnwrap(agent.review)
        XCTAssertEqual(review.request.model, .standard)
        await agent.checkModel()
        XCTAssertEqual(agent.selectedModel, .compact)
        agent.confirm(review.id)
        try await idle(agent)
        let sent = await model.requests
        XCTAssertEqual(sent.map { $0.url?.path }, ["/api/tags", "/api/chat", "/api/tags", "/api/chat"])
        for request in sent where request.url?.path == "/api/chat" {
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            XCTAssertEqual(body["model"] as? String, "qwen3.5:2b")
        }
        XCTAssertEqual(agent.journal.turns.last?.text, "No memories.")
    }

    /// The preferred installed tag wins independently of list order. An empty
    /// list must offer a download, while an unrelated model must never receive
    /// a prompt. Simulate tags without touching real installations.
    func testLocalModelDiscovery() async throws {
        for (tags, expected) in [
            (["other"], nil), (["qwen3:0.6b"], Qwen.Model.compact),
            (["qwen3:0.6b", "qwen3.5:2b"], .standard),
            (["qwen3:0.6b", "qwen3.5:2b-q4_K_M"], .quantized)
        ] {
            let model = ModelFixture([.init(["models": tags.map { ["name": $0] }])])
            let agent = try agent(model)
            await agent.checkModel()
            XCTAssertEqual(agent.model, expected == nil ? .missing : .ready)
            XCTAssertEqual(agent.selectedModel, expected ?? .compact)
            let sent = await model.requests
            XCTAssertEqual(sent.map { $0.url?.path }, ["/api/tags"])
        }
    }

    /// Stop immediately after admission, before the first main-actor task
    /// runs. No model request or stale Thinking status should escape.
    func testStopBeforeFirstModelCall() async throws {
        let model = ModelFixture([])
        let agent = try agent(model)
        agent.submit("What is a rainbow?")
        agent.stopAll()
        await Task.yield()
        XCTAssertEqual(agent.status, "")
        XCTAssertEqual(agent.journal.turns.last?.text, "Stopped.")
        let requests = await model.requests
        XCTAssertTrue(requests.isEmpty)
    }

    /// Stop must win even if a transport ignores cancellation and returns a
    /// valid tool call. Wait for the HTTP boundary first, then stop with another
    /// turn queued. The isolated journal must end with the Stop receipt alone.
    func testLateResponseAfterStopCannotAct() async throws {
        let started = expectation(description: "Model request started")
        let returned = expectation(description: "Late response returned")
        let client = Qwen { request in
            started.fulfill()
            try? await Task.sleep(for: .seconds(10))
            let reply = ModelFixture.Reply.tool("click", ["button": "Send"])
            returned.fulfill()
            return (reply.body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let id = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appending(path: id)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defaults.set(true, forKey: "alwaysAllowAllPrompts")
        let agent = Agent(store: JournalStore(directory: directory), defaults: defaults, qwen: client) { _, _ in
            XCTFail("Canceled tool reached dispatch")
        }
        defer {
            agent.stopAll()
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: directory)
        }
        agent.submit("Look at this")
        agent.submit("Never mind")
        await fulfillment(of: [started], timeout: 3)
        agent.stopAll()
        await fulfillment(of: [returned], timeout: 3)
        await Task.yield()
        XCTAssertFalse(agent.busy)
        XCTAssertNil(agent.review)
        XCTAssertTrue(agent.queue.isEmpty)
        XCTAssertEqual(agent.journal.turns.last?.text, "Stopped.")
    }

    /// Verify that one review covers a batch, with results returned in order
    /// and correctly paired by ID. Optional NOVA_RENDER output captures only
    /// this synthetic SwiftUI chat, never the user's desktop or journal.
    func testReviewPresentationAndOrderedResults() async throws {
        let model = ModelFixture([
            .init(["models": [["name": "qwen3.5:2b-q4_K_M"]]]),
            .tools(("remember", ["text": "I prefer tea"]), ("recall", [:])),
            .text("You prefer tea.")
        ])
        let agent = try agent(model)
        await agent.checkModel()
        agent.submit("Please remember that I prefer tea, then show me what you have saved.")
        try await idle(agent)
        let review = try XCTUnwrap(agent.review)
        XCTAssertEqual(review.actions, [.init(.remember, "I prefer tea"), .init(.memory)])
        XCTAssertTrue(agent.journal.memories.isEmpty)
        if let path = ProcessInfo.processInfo.environment["NOVA_RENDER"] {
            let view = NSHostingView(rootView: ChatView(agent: agent).frame(width: 553, height: 638))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 553, height: 638),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = view
            window.appearance = NSAppearance(named: .aqua)
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appending(path: "nova-review.png"))
        }
        agent.confirm(review.id)
        try await idle(agent)
        let sent = await model.requests
        let final = try messages(XCTUnwrap(sent.last))
        let results = final.filter { $0["role"] as? String == "tool" }
        XCTAssertEqual(results.compactMap { $0["tool_call_id"] as? String }, ["call_0", "call_1"])
        XCTAssertEqual(results.compactMap { $0["content"] as? String }, ["Saved to memory.", "I prefer tea"])
        XCTAssertEqual(agent.journal.turns.last?.text, "You prefer tea.")
    }
}
