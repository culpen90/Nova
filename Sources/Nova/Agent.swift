import AppKit
import NovaCore
import Observation
import ServiceManagement

struct Request {
    let input: String
    let voice: Bool
    let target: Target?
}

struct Review: Identifiable {
    let id = UUID()
    let request: Request
    let actions: [Action]
    let proposed: Bool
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
    private let qwen = Qwen()
    private let store: JournalStore
    private let defaults: UserDefaults
    private let reviewTimeout: Duration
    private let executor: PlanExecutor?
    private var storageReadable = true
    private(set) var journal = Journal()
    private(set) var model: ModelState = .checking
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
    @ObservationIgnored private var expiry: Task<Void,Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var automaticWork: UUID?

    init(store: JournalStore = JournalStore(), defaults: UserDefaults = .standard,
         reviewTimeout: Duration = .seconds(90), executor: PlanExecutor? = nil) {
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
            guard let self else { return }
            if Intent.isStop(input) { self.stopAll(); return }
            guard let text = Intent.voiceInput(input, requireName: self.requireName) else { return }
            self.submit(text, voice: true)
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

    func checkModel(startIfNeeded: Bool = false) async {
        if model == .downloading { return }
        model = .checking
        do { model = try await qwen.available() ? .ready : .missing }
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
                    if let available = try? await qwen.available() {
                        model = available ? .ready : .missing
                        return
                    }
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

    func clearHistory() {
        stopAll()
        journal.turns.removeAll()
        save()
    }

    func submit(_ text: String, voice: Bool = false) {
        let input = text.trimmed
        guard !input.isEmpty else { return }
        if Intent.isStop(input) { stopAll(); return }
        if review != nil || warning != nil {
            if !voice { problem = "Approve or cancel the pending request first." }
            return
        }
        if input.count > 4000 || queue.count >= 4 {
            problem = input.count > 4000 ? "Use 4,000 characters or fewer." : "The request queue is full. Please try again shortly."
            return
        }
        let request = Request(input: input, voice: voice, target: desktop.target())
        if busy { queue.append(request) } else { begin(request) }
    }

    /// Resolve conversational references before choosing the approval path,
    /// including in a move-then-click plan. If no safe binding exists, reject
    /// the entire request before executing any prefix. Always Allow changes
    /// only presentation and never skips this step or the desktop rechecks.
    private func begin(_ request: Request) {
        let previous = journal
        record(request.voice ? .voice : .text, request.input)
        desktop.overlay.hideText()
        problem = nil
        start { [self] in
            if var actions = Intent.parse(request.input) {
                do { actions = try desktop.resolveReferences(actions, target: request.target) }
                catch {
                    record(.issue, error.localizedDescription)
                    try await respond(request, result: Outcome(text: error.localizedDescription, context: .failure), previous: previous)
                    return
                }
                if actions.contains(where: \.review) {
                    try await reviewOrRun(actions, request: request, proposed: false)
                } else {
                    try await execute(actions, request: request)
                }
            } else if Intent.mayBeRequest(request.input), let suggestion = try await qwen.propose(request.input) {
                try Task.checkCancellation()
                try await reviewOrRun([suggestion], request: request, proposed: true)
            } else {
                try await respond(request, result: nil, previous: previous)
            }
        }
    }

    private func start(_ body: @escaping @MainActor () async throws -> Void) {
        let id = UUID()
        generation = id
        busy = true
        status = "Working…"
        statusChanged?()
        work = Task {
            do { try await body() }
            catch {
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

    private func reviewOrRun(_ actions: [Action], request: Request, proposed: Bool) async throws {
        try Task.checkCancellation()
        if alwaysAllow {
            automaticWork = generation
            if proposed {
                record(.activity, "Always Allow · Qwen suggested " + actions.map(\.label).joined(separator: ", "))
            }
            try await execute(actions, request: request)
            return
        }
        let review = Review(request: request, actions: actions, proposed: proposed, deadline: .now + reviewTimeout)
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

    private func execute(_ actions: [Action], request: Request) async throws {
        try Task.checkCancellation()
        if let executor { return try await executor(actions, request) }
        var target = request.target
        var results = [Outcome]()
        do {
            for (index, action) in actions.enumerated() {
                try Task.checkCancellation()
                if index > 0 { try await Task.sleep(for: .milliseconds(300)) }
                status = "Step \(index + 1) of \(actions.count)"
                let outcome: Outcome
                switch action.verb {
                case .guide:
                    outcome = try await desktop.guide(action.value, target: target, model: qwen)
                case .remember:
                    try journal.remember(action.value)
                    outcome = Outcome(text: "Saved to memory.")
                case .memory:
                    outcome = Outcome(text: journal.memories.isEmpty ? "You haven’t saved any memories yet." :
                        journal.memories.joined(separator: "\n"), context: .info)
                default:
                    outcome = try await desktop.run(action, target: &target, appendMark: results.contains { $0.context == .mark })
                }
                try Task.checkCancellation()
                results.append(outcome)
                if outcome.context != .info { record(.activity, outcome.text) }
            }
        } catch {
            try Task.checkCancellation()
            let issue = error.localizedDescription
            record(.issue, issue)
            try await respond(request, result: Outcome(text: issue, context: .failure), previous: Journal())
            return
        }
        guard let last = results.last, actions.last?.verb != .clear else { return }
        let information = results.filter { $0.context == .info }
        let outcome = information.isEmpty ? last :
            Outcome(text: information.map(\.text).joined(separator: "\n"), context: .info,
                    selection: information.compactMap(\.selection).first)
        try await respond(request, result: outcome, previous: Journal())
    }

    private func respond(_ request: Request, result: Outcome?, previous: Journal) async throws {
        status = "Thinking…"
        let decision = try await qwen.needsReply(request.input, context: result?.context ?? .conversation)
        try Task.checkCancellation()
        model = .ready
        guard decision else { return }
        status = "Writing…"
        let answer: String
        if let result, result.selection == nil { answer = result.text }
        else { answer = try await qwen.answer(request.input, history: previous, selection: result?.selection) }
        try Task.checkCancellation()
        if result == nil || result?.context == .info { record(.reply, answer) }
        desktop.overlay.show(answer)
    }
}
