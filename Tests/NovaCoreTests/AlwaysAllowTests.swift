import XCTest
@testable import Nova
@testable import NovaCore

@MainActor
final class AlwaysAllowTests: XCTestCase {
    private let suite = "NovaTests." + UUID().uuidString
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var plans: [[Action]] = []
    private var inputs: [Bool] = []

    /// Substitute the HTTP responses and final dispatcher only. The real
    /// agent validates model proposals and handles queueing, confirmation,
    /// cancellation and persistence. Relaunches share just this test's suite
    /// and journal. No setting or desktop change can escape the fixture.
    private func makeAgent(_ replies: [ModelFixture.Reply] = [], timeout: Duration = .seconds(90),
                           executor: Agent.PlanExecutor? = nil) -> Agent {
        let agent = Agent(store: JournalStore(directory: directory), defaults: UserDefaults(suiteName: suite)!,
                          reviewTimeout: timeout, qwen: ModelFixture(replies).client, executor: executor ?? { [weak self] actions, request in
            self?.plans.append(actions)
            self?.inputs.append(request.voice)
        })
        addTeardownBlock { [directory, suite] in
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        return agent
    }

    private func idle(_ agent: Agent) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while agent.busy, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(agent.busy)
        XCTAssertNil(agent.problem)
    }

    private func enableFromSettings(_ agent: Agent) throws {
        agent.settings = true
        agent.requestAlwaysAllow(for: nil)
        let warning = try XCTUnwrap(agent.warning)
        XCTAssertNil(warning.review)
        XCTAssertFalse(agent.settings)
        XCTAssertFalse(agent.alwaysAllow)
        agent.acknowledgeWarning(warning.id, understood: true)
        agent.enableAlwaysAllow(warning.id)
        XCTAssertNil(agent.warning)
        XCTAssertTrue(agent.alwaysAllow)
    }

    /// A canceled warning must not alter the frozen multi-tool batch or grant
    /// permission to a subsequent request from the same model.
    func testOpeningOrDismissingWarningCannotGrantPermission() async throws {
        let agent = makeAgent([.tools(("open_app", ["app": "chrome"]), ("open_website", ["url": "github.com"])),
                               .tool("open_website", ["url": "github.com"])])
        XCTAssertFalse(agent.alwaysAllow)
        agent.submit("Open up Chrome then go to GitHub")
        try await idle(agent)
        let review = try XCTUnwrap(agent.review)
        agent.requestAlwaysAllow(for: nil)
        XCTAssertNil(agent.warning)
        agent.requestAlwaysAllow(for: review.id)
        let first = try XCTUnwrap(agent.warning)
        XCTAssertEqual(first.review?.deadline, review.deadline)
        XCTAssertFalse(first.acknowledged)
        agent.enableAlwaysAllow(first.id)
        agent.confirm(review.id)
        XCTAssertFalse(agent.alwaysAllow)
        XCTAssertTrue(plans.isEmpty)
        agent.acknowledgeWarning(first.id, understood: true)
        agent.dismissWarning(first.id)
        XCTAssertEqual(agent.review?.id, review.id)
        agent.requestAlwaysAllow(for: review.id)
        let second = try XCTUnwrap(agent.warning)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertFalse(second.acknowledged)
        agent.enableAlwaysAllow(first.id)
        agent.acknowledgeWarning(second.id, understood: true)
        agent.acknowledgeWarning(second.id, understood: false)
        agent.enableAlwaysAllow(second.id)
        XCTAssertFalse(agent.alwaysAllow)
        agent.dismissWarning(second.id)
        agent.confirm(review.id)
        try await idle(agent)
        XCTAssertEqual(plans, [review.actions])
        XCTAssertFalse(makeAgent().alwaysAllow)
        agent.submit("Open GitHub")
        try await idle(agent)
        XCTAssertNotNil(agent.review)
        agent.decline()
    }

    /// A confirmed batch runs exactly once. Exercise a range of tools with
    /// interleaved typed and simulated voice turns. Selection and summary both
    /// start with the same read tool and never touch real selected text here.
    func testGlobalConsentRunsCurrentPlanOnceAndCoversDifferentPrompts() async throws {
        let agent = makeAgent([
            .tools(("open_app", ["app": "chrome"]), ("open_website", ["url": "github.com"])),
            .tool("open_website", ["url": "example.com"]), .tool("search_web", ["query": "cats"]),
            .tool("click", ["button": "Share"]), .tool("press_key", ["key": "tab"]),
            .tool("type_text", ["text": "Good morning"]), .tool("create_note", ["text": "tea"]),
            .tool("read_selection"), .tool("read_selection")
        ])
        agent.submit("open up chrome then go to github")
        try await idle(agent)
        let review = try XCTUnwrap(agent.review)
        agent.requestAlwaysAllow(for: review.id)
        let warning = try XCTUnwrap(agent.warning)
        agent.acknowledgeWarning(warning.id, understood: true)
        agent.enableAlwaysAllow(warning.id)
        agent.enableAlwaysAllow(warning.id)
        try await idle(agent)
        XCTAssertEqual(plans, [[Action(.app, "chrome"), Action(.site, "github.com")]])
        XCTAssertTrue(agent.alwaysAllow)
        XCTAssertNil(agent.warning)
        XCTAssertNil(agent.review)

        let examples: [(String, Action.Verb)] = [
            ("open example.com", .site), ("search for cats", .search), ("click Share", .click),
            ("press tab", .key), ("type Good morning", .type), ("make a note about tea", .note),
            ("read my selection", .read), ("summarize my selection", .read)
        ]
        for (index, item) in examples.enumerated() {
            let spoken = index.isMultiple(of: 2)
            if spoken { agent.voice.onText?("Hey Nova, " + item.0) } else { agent.submit(item.0) }
            try await idle(agent)
            XCTAssertNil(agent.review, item.0)
            XCTAssertEqual(plans.last?.first?.verb, item.1, item.0)
            XCTAssertEqual(inputs.last, spoken)
        }
        XCTAssertEqual(plans.count, examples.count + 1)
    }

    /// Present the same tool proposal after each simulated launch to isolate
    /// persisted consent from model variability and session context.
    func testSettingsPersistAndTurningOffRestoresApprovals() async throws {
        let agent = makeAgent()
        agent.requestAlwaysAllow(for: nil)
        let warning = try XCTUnwrap(agent.warning)
        agent.dismissWarning(warning.id)
        XCTAssertFalse(makeAgent().alwaysAllow)
        try enableFromSettings(agent)
        XCTAssertTrue(plans.isEmpty)
        agent.stopAll()
        let relaunch = makeAgent([.tool("press_key", ["key": "return"])])
        XCTAssertTrue(relaunch.alwaysAllow)
        relaunch.submit("press return")
        try await idle(relaunch)
        XCTAssertEqual(plans, [[Action(.key, "return")]])
        relaunch.disableAlwaysAllow()
        XCTAssertFalse(relaunch.alwaysAllow)
        let next = makeAgent([.tool("press_key", ["key": "return"])])
        XCTAssertFalse(next.alwaysAllow)
        next.submit("press return")
        try await idle(next)
        XCTAssertEqual(next.review?.actions, [Action(.key, "return")])
        XCTAssertEqual(plans.count, 1)
        next.decline()
    }

    /// The physical stop route and timer work independently of Qwen. Spoken
    /// input during review must not replace that batch or acknowledge a warning.
    func testStopAndExpiryInvalidateTheWarning() async throws {
        let site = ModelFixture.Reply.tool("open_website", ["url": "example.com"])
        let agent = makeAgent([site, site], timeout: .milliseconds(300))
        for stop in [true, false] {
            agent.submit("open example.com")
            try await idle(agent)
            let review = try XCTUnwrap(agent.review)
            agent.requestAlwaysAllow(for: review.id)
            let warning = try XCTUnwrap(agent.warning)
            agent.acknowledgeWarning(warning.id, understood: true)
            agent.voice.onText?("Hey Nova, click Send")
            XCTAssertTrue(agent.queue.isEmpty)
            if stop { agent.stopAll() }
            else { try await Task.sleep(for: .milliseconds(500)) }
            XCTAssertNil(agent.review)
            XCTAssertNil(agent.warning)
            agent.enableAlwaysAllow(warning.id)
            agent.confirm(review.id)
            XCTAssertFalse(agent.alwaysAllow)
            XCTAssertTrue(plans.isEmpty)
        }
    }

    /// Hold the first automatic dispatch open. Revoke consent before the
    /// second turn reaches the model and require a new review for its call.
    func testTurningOffCancelsAutomaticWorkAndReviewsQueuedRequest() async throws {
        var started = false
        var cancelled = false
        let agent = makeAgent([.tool("press_key", ["key": "tab"]), .tool("click", ["button": "Send"])]) { _, _ in
            started = true
            do { try await Task.sleep(for: .seconds(30)) }
            catch is CancellationError { cancelled = true; throw CancellationError() }
        }
        defer { agent.stopAll() }
        try enableFromSettings(agent)
        agent.submit("press tab")
        agent.submit("click Send")
        for _ in 0..<100 where !started { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(started)
        agent.disableAlwaysAllow()
        try await idle(agent)
        XCTAssertTrue(cancelled)
        XCTAssertEqual(agent.review?.actions, [Action(.click, "Send")])
        XCTAssertTrue(agent.queue.isEmpty)
    }

    /// Neither a polite request nor its wording authorizes the proposal.
    /// Use identical HTTP responses on both sides of the setting change.
    func testModelSuggestionsRespectGlobalSetting() async throws {
        let app = ModelFixture.Reply.tool("open_app", ["app": "Calculator"])
        let agent = makeAgent([app, app])
        let prompt = "I’d like to use Calculator"
        agent.submit(prompt)
        try await idle(agent)
        XCTAssertEqual(agent.review?.actions, [Action(.app, "Calculator")])
        XCTAssertTrue(plans.isEmpty)
        agent.decline()
        try enableFromSettings(agent)
        agent.submit(prompt)
        try await idle(agent)
        XCTAssertNil(agent.review)
        XCTAssertEqual(plans, [[Action(.app, "Calculator")]])
    }
}
