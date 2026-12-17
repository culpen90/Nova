import AppKit
import NovaCore
import Observation
import ServiceManagement

/// A value snapshot for a single user turn. The queue and review card keep the
/// original wording and recipient while the model or the user is deciding.
struct Request {
    /// Unedited composer string or complete accepted Whisper transcript.
    let input: String
    /// Used only for journal attribution. Both sources follow the same model path.
    let voice: Bool
    /// Initially captured on submission. Only an executed tool such as open_app
    /// may replace it for the rest of this request, including subsequent reviews.
    var target: Target?
    /// Set when the turn leaves the queue, after any in-flight connection
    /// probe. Keep that choice through review and tool results even if Settings
    /// reconnects. A queued draft never selects its own model by content.
    var model: Qwen.Model = .compact
    /// Full current turn, beginning with exactly one user message. Pending calls
    /// and their results stay in this request, outside the persistent journal.
    var messages: [Qwen.Message] = []
    /// Track completed steps across rounds to bound loops and avoid silently
    /// repeating an identical batch when a small model ignores the result.
    var completed: [Action] = []
}

/// A single Qwen proposal. The ID and deadline bind consent to this exact
/// request and batch. No subsequent proposal inherits an Allow once decision.
struct Review: Identifiable {
    let id = UUID()
    let request: Request
    let actions: [Action]
    let deadline: ContinuousClock.Instant
    var targetDescription: String {
        let app = actions.firstIndex(where: { $0.targetsApp })
        guard let app else { return "Check the details before continuing." }
        let opened = actions[..<app].last(where: { $0.verb == .app || $0.verb == .folder })
        let name = opened.map { $0.verb == .app ? $0.value : "Finder" } ?? request.target?.name ?? "No active app"
        return "Target app · " + name
    }
}

struct AlwaysAllowWarning: Identifiable {
    let id = UUID()
    let review: Review?
    fileprivate(set) var acknowledged = false
}

@MainActor @Observable
final class Agent {
    typealias PlanExecutor = @MainActor ([Action], Request) async throws -> Void
    enum ModelState: String { case checking = "Connecting", ready = "On device", offline = "Ollama offline", missing = "Model missing", downloading = "Downloading" }
    let desktop = Desktop()
    let voice = Voice()
    /// One local client serves connection checks and all conversation rounds.
    /// Tests inject a client with an isolated, recording HTTP transport.
    private let qwen: Qwen
    /// Up to five completed exchanges in this session for natural follow-ups.
    /// Keep separate roles and full messages. A canceled plan, unfinished user
    /// turn, tool payload or receipt must never masquerade as a new instruction.
    private var recent: [Qwen.Message] = []
    private let store: JournalStore
    private let defaults: UserDefaults
    private let reviewTimeout: Duration
    private let executor: PlanExecutor?
    private var storageReadable = true
    private(set) var journal = Journal()
    private(set) var model: ModelState = .checking
    /// Visible local choice. An existing compact install remains sufficient.
    private(set) var selectedModel: Qwen.Model = .compact
    private(set) var busy = false
    private(set) var drawing = false
    private(set) var review: Review?
    private(set) var warning: AlwaysAllowWarning?
    private(set) var alwaysAllow: Bool {
        didSet {
            defaults.set(alwaysAllow, forKey: "alwaysAllowAllPrompts")
            statusChanged?()
        }
    }
    private(set) var status = ""
    private(set) var queue: [Request] = []
    var problem: String?
    var settings = false
    var loginStatus: SMAppService.Status = .notRegistered
    var requireName: Bool { didSet { defaults.set(requireName, forKey: "requireName") } }
    var visualSearch: Bool { didSet {
        defaults.set(visualSearch, forKey: "visualSearch")
        desktop.visualSearch = visualSearch
    }}
    var duration: Int { didSet {
        defaults.set(duration, forKey: "duration")
        desktop.overlay.seconds = duration
    }}
    var saveHistory: Bool { didSet {
        defaults.set(saveHistory, forKey: "saveHistory")
        save()
    }}
    var bringForward: (() -> Void)?
    var statusChanged: (() -> Void)?
    @ObservationIgnored private var work: Task<Void,Never>?
    /// Shared startup or reconnect probe, independent of any one turn. A
    /// prompt arriving before the badge settles waits for the discovered tag
    /// instead of racing the probe and sending to a possibly absent compact tag.
    @ObservationIgnored private var connection: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void,Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var automaticWork: UUID?

    /// Restore the journal for display and preferences for this Mac. Start with
    /// fresh model context. Optional clients and executors let tests exercise
    /// real routing without an Ollama server, microphone or external app.
    init(store: JournalStore = JournalStore(), defaults: UserDefaults = .standard,
         reviewTimeout: Duration = .seconds(90), qwen: Qwen = Qwen(), executor: PlanExecutor? = nil) {
        self.qwen = qwen
        self.store = store
        self.defaults = defaults
        self.reviewTimeout = reviewTimeout
        self.executor = executor
        alwaysAllow = defaults.bool(forKey: "alwaysAllowAllPrompts")
        requireName = defaults.bool(forKey: "requireName")
        visualSearch = defaults.bool(forKey: "visualSearch")
        duration = defaults.object(forKey: "duration") as? Int ?? 25
        saveHistory = defaults.object(forKey: "saveHistory") as? Bool ?? true
        desktop.overlay.seconds = duration
        desktop.visualSearch = visualSearch
        desktop.overlay.onDrawingChange = { [weak self] drawing in
            self?.drawing = drawing
            self?.statusChanged?()
        }
        voice.onText = { [weak self] input in
            // An opt-in wake name gates microphone activation only. Never
            // delete it, strip a courtesy, or treat "cancel" as a local command.
            guard let self, !self.requireName || Intent.hasWakeName(input) else { return }
            self.submit(input, voice: true)
        }
        voice.onPhase = { [weak self] in
            self?.statusChanged?()
            if self?.voice.problem != nil { self?.bringForward?() }
        }
        do { journal = try store.load() }
        catch {
            storageReadable = false
            problem = "The saved conversation couldn’t be opened. It’s been left intact. New turns are temporary."
        }
    }

    /// Select the preferred locally installed tool-capable model. A successful
    /// lookup with no supported tag enables the existing compact download.
    /// Do not confuse that state with a server that has not started yet.
    private func discoverModel() async throws {
        let installed = try await qwen.installedModel()
        selectedModel = installed ?? .compact
        model = installed == nil ? .missing : .ready
    }

    /// Share one discovery attempt across the launch task, Settings and a
    /// first message. Canceling that message must not cancel the badge update.
    func checkModel(startIfNeeded: Bool = false) async {
        if model == .downloading { return }
        if let connection { return await connection.value }
        model = .checking
        let probe = Task { await probeModel(startIfNeeded: startIfNeeded) }
        connection = probe
        await probe.value
        connection = nil
    }

    /// Probe once on launch or reconnect. When requested, start the user's
    /// installed Ollama and repeat the same discovery while it warms up.
    /// Publish the final state on the main actor before releasing waiting turns.
    private func probeModel(startIfNeeded: Bool) async {
        do { try await discoverModel() }
        catch {
            if startIfNeeded, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama")
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.ollama.ollama")
                ?? (try? Desktop.installedApp("Ollama")) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                config.hides = true
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
                for _ in 0..<12 {
                    try? await Task.sleep(for: .milliseconds(500))
                    if (try? await discoverModel()) != nil { return }
                }
            }
            model = .offline
        }
    }

    func connect() {
        Task {
            if model == .missing {
                model = .downloading
                do { try await qwen.pull(); model = .ready }
                catch { problem = error.localizedDescription; model = .missing }
            } else {
                await checkModel(startIfNeeded: true)
            }
        }
    }

    func login(_ enabled: Bool) {
        Task {
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
            } catch { problem = error.localizedDescription }
            loginStatus = SMAppService.mainApp.status
        }
    }

    private func save() {
        guard storageReadable else { return }
        var saved = journal
        if !saveHistory { saved.turns.removeAll() }
        do { try store.save(saved) } catch { problem = "Couldn’t save the conversation. " + error.localizedDescription }
    }

    private func record(_ kind: Turn.Kind, _ text: String) {
        journal.record(kind, text)
        save()
    }

    func forget(_ memory: String) {
        journal.memories.removeAll { $0 == memory }
        save()
    }

    /// Cancel pending callbacks and discard session context as well as saved
    /// turns. Otherwise Qwen could still see a conversation the user cleared.
    func clearHistory() {
        stopAll()
        recent.removeAll()
        journal.turns.removeAll()
        save()
    }

    /// Accept a complete turn or reject it as a unit. The caller can clear its
    /// draft only on success. Check for blank input on a copy, with no character
    /// cutoff, substitutions or content-dependent routing. Block new work while
    /// a decision is pending so nearby speech cannot confirm or replace it.
    @discardableResult
    func submit(_ text: String, voice: Bool = false) -> Bool {
        guard !text.trimmed.isEmpty else { return false }
        if review != nil || warning != nil {
            if !voice { problem = "Approve or cancel the pending request first." }
            return false
        }
        guard queue.count < 4 else {
            problem = "The request queue is full. Please try again shortly."
            return false
        }
        let request = Request(input: text, voice: voice, target: desktop.target())
        if busy { queue.append(request) } else { begin(request) }
        return true
    }

    /// Start even a familiar command or short acknowledgment at Qwen. Use the
    /// original value, independent of what was saved or displayed. Queued turns
    /// pick up only completed exchanges at the time they start.
    private func begin(_ request: Request) {
        record(request.voice ? .voice : .text, request.input)
        desktop.overlay.hideText()
        problem = nil
        start { [self] in
            if let connection {
                status = "Connecting…"
                await connection.value
                try Task.checkCancellation()
            }
            var turn = request
            turn.model = selectedModel
            turn.messages = [.user(request.input)]
            try await ask(turn)
        }
    }

    /// One inference can answer, ask for clarification, or request several
    /// tools. Decode and validate the whole proposal before the first action,
    /// including reference binding and URL validation. A tool is never inferred
    /// from prose, even if the model returns JSON or a literal Mac command.
    private func ask(_ request: Request) async throws {
        status = "Thinking…"
        let reply = try await qwen.chat(request.messages, history: recent, model: request.model)
        try Task.checkCancellation()
        model = .ready
        if reply.calls.isEmpty {
            recent.append(.user(request.input))
            recent.append(reply)
            if recent.count > 10 { recent.removeFirst(2) }
            record(.reply, reply.content)
            desktop.overlay.show(reply.content)
            return
        }

        // Bound execution, not the prompt. Repeated calls across rounds can
        // duplicate a click or note. Deliberately repeated steps in a single
        // review remain visible as distinct operations.
        guard request.completed.count + reply.calls.count <= 5 else {
            throw NovaError("Qwen reached the five-action limit. Check completed steps before continuing.")
        }
        let actions = try desktop.resolveReferences(reply.calls.map(Intent.action), target: request.target)
        for action in actions where action.verb == .site { _ = try Desktop.site(action.value) }
        guard !request.completed.suffix(actions.count).elementsEqual(actions) else {
            throw NovaError("Qwen repeated a completed proposal. Check the result before continuing.")
        }
        var pending = request
        pending.messages.append(reply)
        if actions.contains(where: \.review) {
            try await reviewOrRun(actions, request: pending)
        } else {
            try await execute(actions, request: pending)
        }
    }

    /// Own the task until a reply, a pending review or a failure. A Stop can
    /// arrive between submit and the first actor turn, or during a model call.
    /// Check before touching status and before advancing the queue so a canceled
    /// generation cannot resurrect an old turn or disturb its replacement.
    private func start(_ body: @escaping @MainActor () async throws -> Void) {
        let id = UUID()
        generation = id
        busy = true
        status = "Working…"
        statusChanged?()
        work = Task {
            guard id == generation else { return }
            do {
                try Task.checkCancellation()
                try await body()
            } catch {
                if id == generation, !Task.isCancelled {
                    if error is URLError { model = .offline }
                    let issue = error is URLError ? "Can’t reach local Ollama. Reconnect in Settings." : error.localizedDescription
                    problem = issue
                    record(.issue, issue)
                }
            }
            guard id == generation else { return }
            automaticWork = nil
            busy = false
            status = ""
            work = nil
            statusChanged?()
            next()
        }
    }

    private func next() {
        if review == nil, warning == nil, !busy, !queue.isEmpty {
            let request = queue.removeFirst()
            begin(request)
        }
    }

    /// Pause this batch with its tool-call context intact. No work runs while
    /// approval is pending. Always Allow records the proposed values before
    /// dispatch and remains cancelable while later model rounds are in flight.
    private func reviewOrRun(_ actions: [Action], request: Request) async throws {
        try Task.checkCancellation()
        if alwaysAllow {
            automaticWork = generation
            record(.activity, "Always Allow · Qwen suggested " + actions.map(\.label).joined(separator: ", "))
            try await execute(actions, request: request)
            return
        }
        let review = Review(request: request, actions: actions, deadline: .now + reviewTimeout)
        self.review = review
        bringForward?()
        expiry = Task { [weak self] in
            try? await Task.sleep(until: review.deadline, clock: .continuous)
            guard !Task.isCancelled, self?.review?.id == review.id else { return }
            self?.decline()
        }
    }

    private func isCurrent(_ id: Review.ID?) -> Bool {
        guard !busy, review?.id == id else { return false }
        if let review, review.deadline <= .now { decline(); return false }
        return true
    }

    // Opening the warning never authorizes anything. Each presentation gets a
    // fresh ID and acknowledgment, including after cancel, expiry or Stop.
    func requestAlwaysAllow(for id: Review.ID?) {
        guard !alwaysAllow, warning == nil, isCurrent(id) else { return }
        settings = false
        warning = AlwaysAllowWarning(review: review)
    }

    func acknowledgeWarning(_ id: UUID, understood: Bool) {
        guard warning?.id == id else { return }
        warning?.acknowledged = understood
    }

    func dismissWarning(_ id: UUID) {
        guard warning?.id == id else { return }
        warning = nil
    }

    func enableAlwaysAllow(_ id: UUID) {
        guard let warning, warning.id == id, warning.acknowledged,
              isCurrent(warning.review?.id) else { return }
        self.warning = nil
        alwaysAllow = true
        record(.activity, "Always Allow enabled. All prompts can now run without review.")
        if let review { runApproved(review) }
    }

    func disableAlwaysAllow() {
        guard alwaysAllow else { return }
        alwaysAllow = false
        // Leave voice mode and the queue intact. Queued requests will be reviewed.
        if automaticWork == generation { work?.cancel() }
        record(.activity, "Always Allow turned off. Reviews are back on.")
    }

    func confirm(_ id: Review.ID) {
        guard warning == nil, isCurrent(id), let review else { return }
        runApproved(review)
    }

    private func runApproved(_ review: Review) {
        expiry?.cancel()
        self.review = nil
        start { [self] in try await execute(review.actions, request: review.request) }
        if alwaysAllow { automaticWork = generation }
    }

    func decline() {
        guard review != nil else { return }
        expiry?.cancel()
        warning = nil
        review = nil
        record(.activity, "Canceled.")
        next()
    }

    func stopAll() {
        generation = UUID()
        work?.cancel()
        expiry?.cancel()
        warning = nil
        automaticWork = nil
        queue = []
        if busy || review != nil { record(.activity, "Stopped.") }
        review = nil
        busy = false
        status = ""
        voice.stop()
        desktop.overlay.clear()
        statusChanged?()
    }

    /// Execute exactly this validated batch. The test executor stops at the
    /// dispatch boundary. Production carries the live target forward and pairs
    /// each successful result with its own call. Stop at the first failure,
    /// since retrying an ambiguous dispatch could perform it twice. Completed
    /// steps remain visible and cannot be rolled back by canceling a later one.
    /// Terminate at a failing tool rather than giving the model another chance
    /// to repeat a potentially successful external operation.
    private func execute(_ actions: [Action], request: Request) async throws {
        try Task.checkCancellation()
        if let executor { return try await executor(actions, request) }
        var turn = request
        guard let calls = turn.messages.last?.calls, calls.count == actions.count else {
            throw NovaError("The pending steps no longer match Qwen’s request.")
        }
        for (index, action) in actions.enumerated() {
            try Task.checkCancellation()
            if index > 0 { try await Task.sleep(for: .milliseconds(300)) }
            status = "Step \(index + 1) of \(actions.count)"
            let outcome: Outcome
            switch action.verb {
            case .stopListening:
                voice.stop()
                outcome = Outcome(text: "Voice input off.")
            case .remember:
                try journal.remember(action.value)
                outcome = Outcome(text: "Saved to memory.")
            case .memory:
                // Keep a recall receipt instead of copying the entire memory
                // store into the persistent activity log on every lookup.
                let facts = journal.memories.isEmpty ? "You haven’t saved any memories yet." :
                    journal.memories.joined(separator: "\n")
                outcome = Outcome(text: "Checked saved memories.", result: facts)
            default:
                outcome = try await desktop.run(action, target: &turn.target,
                                                appendMark: turn.completed.contains(where: \.isMark))
            }
            try Task.checkCancellation()
            turn.completed.append(action)
            record(.activity, outcome.text)
            // Only this role receives raw selection data. The activity log
            // gets a receipt. As with any summary, Qwen can quote it in a reply.
            turn.messages.append(.result(outcome.result ?? outcome.text, for: calls[index]))
        }
        try await ask(turn)
    }
}
