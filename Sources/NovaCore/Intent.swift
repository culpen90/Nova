import Foundation

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func removing(_ pattern: String) -> String {
        replacingOccurrences(of: "(?i)" + pattern, with: "", options: .regularExpression).trimmed
    }
    func captures(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (1..<match.numberOfRanges).map { i in
            Range(match.range(at: i), in: self).map { String(self[$0]).trimmed } ?? ""
        }
    }
    func matches(_ pattern: String) -> Bool { captures(pattern) != nil }
    var unquoted: String {
        guard count > 1, let first, let last, ["\"\"", "''", "“”", "‘’"].contains(String([first,last])) else { return self }
        return String(dropFirst().dropLast())
    }
    var comparableName: String {
        lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
}

/// A validated desktop operation. Only a structured tool call can produce a
/// proposal. Neither a transcript nor ordinary assistant text is executable.
public struct Action: Equatable, Sendable {
    /// Tool names and internal verbs are separate. The model cannot forge a reference.
    /// Only Desktop can turn a conversational reference into a labeled pointedClick.
    /// Keeping that case distinct lets execution recheck the reference after review.
    public enum Verb: String, Sendable {
        case app, folder, site, search, apps, time, current, memory, remember
        /// Check one installed bundle without launching it. Review covers
        /// access to app state. The app under inspection need not own focus.
        case running
        case point, circle, underline, box, line, arrow, draw, clear
        /// A destination uses the same vocabulary as pointing. Empty means show at
        /// the last visible position or start in the center of the current display.
        case moveCursor
        /// Dismiss the cursor without clearing unrelated drawings or ending voice.
        case hideCursor
        /// The value is the control label shown to the user, never a pixel location.
        case pointedClick
        /// Send one app-local mouse move to the verified named button. Unlike
        /// merely showing the pointer, a hover can open menus or reveal content.
        case hover
        case click, type, key, scroll, window, read, controls, note
        /// End the microphone session. Physical Stop still cancels work without
        /// waiting for Qwen, including while offline or awaiting review.
        case stopListening
    }
    public let verb: Verb
    public let value: String
    public init(_ verb: Verb, _ value: String = "") { self.verb = verb; self.value = value }

    /// Model proposals receive review even when the old explicit grammar could
    /// perform the same operation immediately. Only local time, dismissing an
    /// overlay and shutting off the microphone need no access to an app or
    /// user data. Checking whether an app is running discloses app state and
    /// needs review. A single reviewed step holds the entire proposed batch.
    public var review: Bool {
        switch verb {
        case .time, .clear, .hideCursor, .stopListening: false
        default: true
        }
    }

    /// Show the captured recipient for operations requiring an external app.
    /// Pointing can also use a landmark. Stopping voice only affects Nova.
    public var targetsApp: Bool {
        switch verb {
        case .click, .pointedClick, .hover, .type, .key, .scroll, .window, .read, .controls: true
        default: false
        }
    }

    /// Group only visual steps for accumulating marks. Guidance now uses
    /// list_controls followed by a separate point, so inspecting labels alone
    /// cannot create an actionable pointer.
    public var isMark: Bool {
        switch verb {
        case .circle, .point, .box, .underline, .line, .arrow, .draw, .clear, .moveCursor, .hideCursor: true
        default: false
        }
    }

    /// Describe the exact outgoing value on both approval surfaces. Reading
    /// selected text shares it with local Qwen for this turn, including for a
    /// summary. It is never appended to the original user message.
    public var label: String {
        let title: String = switch verb {
        case .app, .folder: "Open"
        case .running: "Check whether this app is running"
        case .site: "Open website"
        case .search: "Search the web for"
        case .click, .pointedClick: "Click"
        case .hover: "Hover over"
        case .moveCursor: value.isEmpty ? "Show Nova’s cursor" : "Move Nova’s cursor to"
        case .hideCursor: "Hide Nova’s cursor"
        case .type: "Insert text at the selection"
        case .key: "Press"
        case .scroll: "Scroll"
        case .window: "Arrange window"
        case .read: "Share selected text with local Qwen"
        case .controls: "List controls"
        case .note: "Create a TextEdit note"
        case .point: "Point to"
        case .circle: "Circle"
        case .underline: "Underline"
        case .box: "Highlight"
        case .line, .arrow: "Draw " + verb.rawValue
        case .draw: "Start drawing"
        case .clear: "Clear overlay"
        case .remember: "Remember"
        case .memory: "Show saved memories"
        case .apps: "List open apps"
        case .current: "Identify the active app"
        case .time: "Show local time"
        case .stopListening: "Stop voice input"
        }
        return value.isEmpty ? title : title + " “" + value + "”"
    }
}

/// Nova describes its tools to Ollama separately from the conversation. This
/// boundary consumes only model output. There is no keyword test, splitting
/// or fallback parser for the person's message, even when Ollama is offline.
public enum Intent {
    /// An optional microphone activation preference, disabled by default. Only
    /// test a copy for the wake name. Preserve the complete transcript, including
    /// Whisper's leading spaces and the name itself, in the accepted request.
    public static func hasWakeName(_ transcript: String) -> Bool {
        transcript.trimmed.matches(#"^(?:(?:hey|hi|okay|ok)[ ,.!]+)?nova\b"#)
    }

    /// Normalize a *destination* supplied to the geometry lookup. This helper
    /// never runs on the prompt, on a typing payload or on an exact click label.
    public static func cleanTarget(_ value: String) -> String {
        value.removing(#"^(?:the |my |this )+"#)
            .removing(#" (?:on (?:the |my )?screen|of (?:the |my )?screen|of (?:the |my )?display)$"#)
            .removing(#" (?:button|icon|control|link|checkbox|tab|menu item|field|bar)$"#).unquoted
    }

    /// One table drives both the advertised function signatures and the local
    /// allowlist. A model can invent names or extra arguments despite the JSON
    /// schema, so validate every field again before building any review.
    private struct Tool {
        /// Stable Ollama function name, distinct from Swift enum raw values.
        let name: String
        /// Internal operation passed to Desktop only after validation and review.
        let verb: Action.Verb
        /// Capability description for the API's tools array, independent of input.
        let description: String
        /// All arguments are required strings. Empty choices admit free text.
        let parameters: [String: [String]]

        /// No parameters means an empty argument object. Keep keys and allowed
        /// choices in one place so a new option cannot bypass the local check.
        init(_ name: String, _ verb: Action.Verb, _ description: String, _ parameters: [String: [String]] = [:]) {
            self.name = name
            self.verb = verb
            self.description = description
            self.parameters = parameters
        }

        /// Encode only the limited Mac API. Sorted keys keep the model's tool
        /// prefix stable across calls and permit reuse of cached prompt tokens.
        var schema: [String: Any] {
            let properties = parameters.mapValues { choices -> [String: Any] in
                choices.isEmpty ? ["type": "string"] : ["type": "string", "enum": choices]
            }
            return ["type": "function", "function": [
                "name": name, "description": description, "parameters": [
                    "type": "object", "properties": properties, "required": parameters.keys.sorted()
                ] as [String: Any]
            ] as [String: Any]]
        }
    }

    /// Each entry maps to a concrete implementation. Provide distinct parameter
    /// names so the model can choose a target, literal or URL without learning a
    /// second command language. No shell, pixel click or pointedClick is exposed.
    private static let tools: [Tool] = [
        Tool("open_app", .app, "Launch or switch to a Mac app by name.", ["app": []]),
        Tool("open_website", .site, "Navigate to an HTTP or HTTPS URL in the browser.", ["url": []]),
        Tool("open_folder", .folder, "Open a Finder folder.", ["folder": [
            "downloads", "documents", "desktop", "home", "applications", "pictures", "music", "movies"
        ]]),
        Tool("search_web", .search, "Search the web in the browser.", ["query": []]),
        Tool("is_app_running", .running, "Check if a specific Mac app is already open without changing it.", ["app": []]),
        Tool("get_time", .time, "Get the current local date and time."),
        Tool("list_apps", .apps, "Check which apps are running on this Mac."),
        Tool("current_app", .current, "Identify the active app."),
        Tool("list_controls", .controls, "Get available button labels in the current app for guidance or control."),
        Tool("point_to", .point, "Indicate a control by label or a screen position without clicking.", ["target": []]),
        Tool("move_cursor", .moveCursor, "Move Nova’s cursor to a label, position or x, y without clicking.", ["target": []]),
        Tool("show_cursor", .moveCursor, "Show Nova’s cursor at its last position or the center."),
        Tool("hide_cursor", .hideCursor, "Hide Nova’s cursor."),
        Tool("circle", .circle, "Circle a label or position.", ["target": []]),
        Tool("highlight", .box, "Highlight a label or position.", ["target": []]),
        Tool("underline", .underline, "Underline a label or position.", ["target": []]),
        Tool("draw_line", .line, "Draw a line between positions or x, y pairs.", ["start": [], "end": []]),
        Tool("draw_arrow", .arrow, "Draw an arrow between positions or x, y pairs.", ["start": [], "end": []]),
        Tool("draw", .draw, "Enable freehand drawing."),
        Tool("clear_overlay", .clear, "Dismiss drawings, reply and cursor."),
        Tool("click", .click, "Press a button by exact label, or there for the pointed button.", ["button": []]),
        Tool("hover", .hover, "Hover over a button by exact label.", ["button": []]),
        Tool("type_text", .type, "Insert literal text into the focused field, including words describing actions.", ["text": []]),
        Tool("press_key", .key, "Send a key or shortcut.", ["key": [
            "tab", "escape", "space", "return", "enter", "left arrow", "right arrow", "up arrow", "down arrow",
            "new tab", "new window", "go back", "go forward", "refresh", "select all", "undo", "redo", "copy", "paste"
        ]]),
        Tool("scroll", .scroll, "Scroll the current window.", ["direction": ["up", "down", "left", "right"]]),
        Tool("arrange_window", .window, "Move or resize the active window.", ["mode": ["left", "right", "center", "minimize", "maximize"]]),
        Tool("read_selection", .read, "Get selected text in the current app to read, summarize or explain."),
        Tool("create_note", .note, "Create a text note with literal contents.", ["text": []]),
        Tool("remember", .remember, "Save a fact for later.", ["text": []]),
        Tool("recall", .memory, "Look up saved memories."),
        Tool("stop_listening", .stopListening, "Turn off voice input.")
    ]

    /// Build a fresh JSON value on the model actor. Nothing in the schema
    /// depends on chat history, selected text, screen contents or user phrasing.
    static var schemas: [[String: Any]] { tools.map(\.schema) }

    /// Translate one structured call. Reject unrecognized fields, empty values
    /// and invalid options, including unknown window modes that would otherwise
    /// maximize the window. Preserve literal whitespace and punctuation. Only
    /// finite choices such as "Tab" need canonical case for native dispatch.
    /// The caller validates the whole batch before performing its first step.
    public static func action(for call: Qwen.Call) throws -> Action {
        let invalid = NovaError("Qwen suggested an unsupported Mac action or argument. No steps in this proposal ran.")
        guard let tool = tools.first(where: { $0.name == call.name }),
              Set(tool.parameters.keys) == Set(call.arguments.keys) else { throw invalid }
        for value in call.arguments.values {
            guard !value.trimmed.isEmpty, !value.contains("\0") else { throw invalid }
        }
        if tool.verb == .line || tool.verb == .arrow {
            // Desktop stores endpoints with a single delimiter. A second one
            // would display a different destination from the one resolved.
            guard let start = call.arguments["start"], let end = call.arguments["end"],
                  !start.contains(" → "), !end.contains(" → ") else { throw invalid }
            return Action(tool.verb, start + " → " + end)
        }
        guard let (key, value) = call.arguments.first else { return Action(tool.verb) }
        if let choices = tool.parameters[key], !choices.isEmpty {
            guard choices.contains(value.lowercased()) else { throw invalid }
            return Action(tool.verb, value.lowercased())
        }
        // App resolution takes installed names only. Never reinterpret a path or
        // URL as a bundle name. The memory store enforces its own size cap too.
        if (tool.verb == .app || tool.verb == .running) && (value.contains("/") || value.contains(":") || value.comparableName.isEmpty) { throw invalid }
        if tool.verb == .remember && value.count > 300 { throw invalid }
        return Action(tool.verb, value)
    }
}
