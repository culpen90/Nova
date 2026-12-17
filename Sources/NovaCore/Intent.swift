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

public struct Action: Equatable, Sendable {
    /// The explicit grammar can move Nova's pointer without granting input permission.
    /// Only Desktop can turn a conversational reference into a labeled pointedClick.
    /// Keeping that case distinct lets execution recheck the reference after review.
    public enum Verb: String, Sendable {
        case app, folder, site, search, apps, time, help, current, memory, remember
        case guide, point, circle, underline, box, line, arrow, draw, clear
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
        case click, type, key, scroll, window, read, summarize, controls, note
    }
    public let verb: Verb
    public let value: String
    public init(_ verb: Verb, _ value: String = "") { self.verb = verb; self.value = value }

    /// A press or native hover needs the same review as an explicit named press.
    /// Moving the indicator alone sends no input. A mixed plan waits as a whole.
    public var review: Bool {
        switch verb {
        case .site, .search, .click, .pointedClick, .hover, .type, .key, .read, .summarize, .note: true
        default: false
        }
    }

    /// Review identifies the recipient of a press, hover or scroll. Like pointing,
    /// cursor movement can complete without an external app or Accessibility.
    public var targetsApp: Bool {
        switch verb {
        case .click, .pointedClick, .hover, .type, .key, .scroll, .window, .read, .summarize, .controls: true
        default: false
        }
    }

    /// Moving or hiding a cursor changes only the visual overlay. A click that
    /// happens to show the same cursor is still an input action.
    public var isMark: Bool {
        switch verb {
        case .guide, .circle, .point, .box, .underline, .line, .arrow, .draw, .clear, .moveCursor, .hideCursor: true
        default: false
        }
    }

    /// Describe each step on both approval surfaces. A resolved follow-up displays
    /// the actual label and a move explicitly names whose cursor changes.
    public var label: String {
        let title: String = switch verb {
        case .app, .folder: "Open"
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
        case .read: "Read selected text into chat"
        case .summarize: "Summarize selected text locally"
        case .controls: "List controls"
        case .note: "Create a TextEdit note"
        case .guide: "Suggest a control for"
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
        case .help: "Show available commands"
        }
        return value.isEmpty ? title : title + " “" + value + "”"
    }
}

public enum Intent {
    public static let wake = #"^(?:(?:hey|hi|okay|ok)[ ,.!]+)?nova\b[ ,.!:-]*"#
    private static let trailing = #"(?:\s+for me)?(?:[, ]+please)?[.!?]*$"#
    private static let polite = #"^(?:(?:please|just|hey|now|also|can you|could you|will you|would you(?: mind)?|can we|let's|i want you to|i need you to)[, ]+)+"#
    private static let navigation = #"(?:go\s+to|take me to)"#
    /// Recognize a cursor dismissal after a separator without splitting a quoted
    /// label or the comma between coordinates. Leading dictation still wins.
    private static let stepVerb = #"(?:\#(navigation)|open|launch|show|hide|hover|highlight|point|draw|click|press|type|scroll|circle|underline|move|minimize|resize|search|switch|tell)"#
    private static let stepBoundary = #"(?:,?\s+(?:and\s+then|then|and),?\s+|,\s*)(?=(?:please[, ]+)?\#(stepVerb)\b)"#
    // Consume quoted text as a whole. Only a separator outside quotes fills capture 1.
    private static let stepTokens = try! NSRegularExpression(
        pattern: #""[^"]*"|“[^”]*”|‘[^’]*’|(?<!\w)'[^']*'(?!\w)|(\#(stepBoundary))"#, options: .caseInsensitive)
    public static let folders = ["downloads", "documents", "desktop", "home", "applications", "pictures", "music folder", "movies"]

    public static func voiceInput(_ original: String, requireName: Bool) -> String? {
        let input = original.trimmed
        if requireName && !input.matches(wake) { return nil }
        let text = input.removing(wake)
        return text.isEmpty ? nil : text
    }

    public static func isStop(_ input: String) -> Bool {
        input.removing(wake).removing(polite).removing(trailing)
            .matches(#"^(?:stop|stop everything|stop listening|cancel|cancel that|go to sleep|turn off (?:the )?(?:mic|microphone|voice mode))$"#)
    }

    /// Builds one ordered plan from an explicit command without performing any of its actions.
    ///
    /// A leading dictation, note, or memory command owns the rest of the input. For example,
    /// “Type open Safari and then click Send” must produce exactly one typing action. Splitting
    /// first could turn words meant for the text field into an independent click. Inside a
    /// sequence, quote a literal that contains a step boundary and put that action last.
    /// `Open Notes then type “Wait then go to GitHub”` preserves the entire quoted message.
    ///
    /// - Parameter text: One typed or transcribed request. The parser strips an optional wake
    ///   name and leading courtesies. Voice input that requires a wake name must first pass
    ///   through `voiceInput(_:requireName:)` because typed requests need no such gate.
    /// - Returns: One to five actions in request order, or `nil` when the explicit grammar
    ///   declines the input. An ambiguous boundary, an unsupported step, or a sixth step
    ///   discards the whole plan. The caller can still consider a model suggestion or chat.
    ///
    /// Parsing grants no permission. The agent checks the whole plan for review and the
    /// desktop layer checks the target at execution time. See `IntentTests` for literal
    /// payloads, rejected sequences, and the five-step boundary.
    public static func parse(_ text: String) -> [Action]? {
        let input = text.removing(wake).removing(polite)
        guard !input.isEmpty, !input.matches(#"^(?:don['’]?t|do not|never|if|why|how (?:can|do|would|should))\b"#) else { return nil }
        // Dictation and memory contents are data even when they include command-like words.
        if let literal = literal(input) { return [literal] }
        var parts = [String]()
        var start = input.startIndex
        for token in stepTokens.matches(in: input, range: NSRange(start..., in: input)) {
            // A match can be an entire quoted span. Only the separator alternative sets
            // capture 1. Leave start alone on a quote so the next slice keeps its delimiters
            // for literal(_:). Convert the regex's UTF-16 offsets against this same string
            // so characters such as emoji before the boundary cannot shift the split.
            guard let boundary = Range(token.range(at: 1), in: input) else { continue }
            parts.append(String(input[start..<boundary.lowerBound]))
            start = boundary.upperBound
        }
        parts.append(String(input[start...]))
        guard parts.count <= 5 else { return nil }
        var plan = [Action]()
        for (index, part) in parts.enumerated() {
            let segment = part.removing(polite)
            // A literal followed by another split could mean either more payload or a new
            // command. Reject both interpretations, including any already parsed prefix,
            // so the caller never receives a partial plan that omits the user's text.
            if literal(segment) != nil, index < parts.count - 1 { return nil }
            guard let action = literal(segment) ?? single(segment.removing(trailing)) else { return nil }
            plan.append(action)
        }
        return plan
    }

    private static func literal(_ input: String) -> Action? {
        let verbs: [(String, Action.Verb)] = [
            (#"^(?:type|insert text|dictate)(?: in| out)?(?: the (?:words|text|following))?[ :]+(.+)$"#, .type),
            (#"^(?:make|create|write|take)(?: me)? a (?:new )?note(?: (?:that says|saying|with|about))?[ :]+(.+)$"#, .note),
            (#"^remember (?:that )?(.+)$"#, .remember)
        ]
        for (pattern, verb) in verbs {
            if let value = input.captures(pattern)?.first, !value.isEmpty {
                return Action(verb, value.unquoted)
            }
        }
        return nil
    }

    /// Parse a single normalized step. Match explicit cursor commands ahead of
    /// "show me" and window movement so the agent cannot open an app named
    /// Cursor or move a window when only the pointer was requested.
    static func single(_ input: String) -> Action? {
        let lower = input.lowercased()
        if lower.matches(#"^(?:help|what can you do|show (?:me )?(?:your )?(?:commands|examples)|how do i use (?:you|nova))$"#) { return Action(.help) }
        if lower.matches(#"^(?:(?:show|list|tell) (?:me )?(?:all )?(?:the )?(?:open|running) (?:apps|applications)|what(?:'s| is) (?:open|running)|(?:which|what) (?:apps|applications) (?:do i have |are |are currently )?(?:open|running))$"#) { return Action(.apps) }
        if lower.matches(#"^(?:what (?:app|application) (?:am i (?:in|using)|is (?:active|in front))|(?:show |what is )?the active app)$"#) { return Action(.current) }
        if lower.matches(#"^(?:(?:tell|show) me (?:the )?(?:time|date)|tell me what time it is|what(?:'s| is) (?:the )?(?:time|date)(?: today)?|what time is it(?: now)?|what day is it(?: today)?|time)$"#) { return Action(.time) }
        if lower.matches(#"^(?:what do you remember(?: about me)?|(?:list|show) (?:me )?(?:your |my )?(?:memories|memory))$"#) { return Action(.memory) }
        if lower.matches(#"^(?:clear|remove|hide|dismiss|erase)(?: (?:the|all|your|my|these))?(?: (?:overlay|screen|lines|marks|annotations|arrows|drawing|highlights|that|it))?$|^stop drawing$"#) { return Action(.clear) }
        if lower.matches(#"^(?:draw|start drawing|let me draw|draw on (?:the |my )?screen|(?:start |enter |enable )?(?:drawing|pen) mode)$"#) { return Action(.draw) }
        // "Your" addresses Nova. A destination like "my cursor" still means the
        // person's mouse, sampled once by Landmark rather than taken over.
        let cursor = #"(?:(?:your|the|nova['’]s) )?(?:cursor|mouse(?: pointer| cursor)?|pointer)"#
        if lower.matches(#"^show (?:me )?\#(cursor)$"#) { return Action(.moveCursor) }
        if lower.matches(#"^(?:hide|dismiss) \#(cursor)$"#) { return Action(.hideCursor) }
        // Require the explicit hover verb before sending native mouse movement.
        // Hovering never consults visual search, even for a missing button.
        if let name = input.captures(#"^hover (?:\#(cursor) )?(?:over|on) (.+)$"#)?.first {
            let target = cleanTarget(name)
            return target.isEmpty ? nil : Action(.hover, target)
        }
        if let name = input.captures(#"^(?:move|put|position|place) \#(cursor) (?:to|at|on|over) (.+)$"#)?.first {
            let target = cleanTarget(name)
            return target.isEmpty ? nil : Action(.moveCursor, target)
        }
        if lower.matches(#"^(?:read|show|summari[sz]e|explain|what does) (?:me )?(?:the |my |this )?(?:selection|selected text|highlighted text|what i(?:'ve)? selected)(?: say)?$"#) {
            return Action(lower.matches(#"^(?:summari|explain)"#) ? .summarize : .read)
        }
        if lower.matches(#"^(?:what can i click(?: here)?|what(?: is|'s|’s) on (?:my |the )?screen|show me what i can click)$"#) { return Action(.controls) }
        if lower.matches(#"^(?:(?:what|which) (?:controls|buttons) (?:are there|can i click|are visible|are on (?:the )?screen)|(?:show|list) (?:me )?(?:the )?(?:controls|buttons))$"#) { return Action(.controls) }

        if let name = input.captures(#"^(?:draw|make|place|put|add|show) (?:me )?(?:an? )?(?:red )?(?:arrow|line) (?:pointing )?(?:to|at|towards?) (.+)$"#)?.first {
            return Action(.point, cleanTarget(name))
        }
        if let args = input.captures(#"^(?:draw|make|put|add) (?:me )?(?:an? )?(?:straight )?(line|arrow) (?:from )?(.+?) (?:to|towards?) (.+)$"#) {
            return Action(args[0].lowercased() == "arrow" ? .arrow : .line, args[1] + " → " + args[2])
        }
        if let direction = lower.captures(#"^(?:draw|make) (?:a )?(?:(horizontal|vertical|diagonal|straight) )?line(?: (?:across|down|on) (?:the |my )?screen)?$"#)?.first {
            return Action(.line, direction == "vertical" ? "top → bottom" :
                direction == "diagonal" ? "top left → bottom right" : "left → right")
        }
        if let goal = input.captures(#"^(?:show me (?:how|where) to|where (?:do|should|can) i click to|which button (?:do|can|should) i (?:press|click) to|guide me (?:to|through)) (.+)$"#)?.first {
            if !goal.matches(#"^find (?:the |my )?.+ (?:button|field|tab|icon)$"#) {
                return Action(.guide, goal.removing(#"^click (?:to|for) "#).removing(#" (?:in this app|on this screen)$"#))
            }
        }
        let marks: [(String, Action.Verb)] = [
            (#"^(?:point(?: me)? (?:to|at|out)|show me where (?:to click (?:to|for)|i (?:can |should )?click (?:to|for)|to find)|(?:draw|place|put|add) an? arrow (?:pointing )?(?:to|at|towards?)|locate) (.+)$"#, .point),
            (#"^(?:circle|(?:draw|put|make) (?:a )?(?:red )?(?:circle|ring) (?:around|on)) (.+)$"#, .circle),
            (#"^(?:underline|draw (?:a )?line (?:under|below)) (.+)$"#, .underline),
            (#"^(?:highlight|outline|mark|(?:draw|put|make) (?:a )?(?:red )?(?:box|rectangle|square) (?:around|on)) (.+)$"#, .box),
            (#"^(?:click(?: on)?|tap(?: on)?|hit) (.+)$"#, .click)
        ]
        for (pattern, verb) in marks {
            if let target = input.captures(pattern)?.first {
                return Action(verb, cleanTarget(target))
            }
        }
        if let target = input.captures(#"^(?:where(?:'s| is)|where (?:do|can) i find|show me(?: where(?:'s| is)?)?) (.+?)(?: is)?$"#)?.first,
           target.matches(#"\b(button|field|box|icon|tab|menu|bar|link|checkbox|slider|window|top|bottom|center|cursor|on (?:my |the )?screen|screen corner)\b"#) {
            return Action(.point, cleanTarget(target))
        }
        if let args = input.captures(#"^(?:search (?:the (?:web|internet) |online |google )?for|google|look up|web search) (.+)$"#) {
            return Action(.search, args[0].unquoted)
        }
        if let direction = lower.captures(#"^scroll(?: (?:the )?(?:page|window))? (up|down|left|right)(?: a (?:little|bit))?$"#)?.first {
            return Action(.scroll, direction)
        }
        if let key = lower.captures(#"^(?:press|hit the key) (?:the )?(.+?)(?: key)?$"#)?.first, keys.contains(key) { return Action(.key, key) }
        if let key = lower.captures(#"^(?:open (?:a )?|create (?:a )?)?(new tab|new window|go back|go forward|refresh|select all|undo|redo|copy|paste)$"#)?.first { return Action(.key, key) }
        if let side = lower.captures(#"^(?:move|snap|tile|put|resize|position|send) (?:the |this |my |current |active )*(?:window|it|app)(?: over)? (?:to |on )?(?:the )?(left|right|center)(?: half| side)?(?: of (?:the |my )?screen)?$"#)?.first { return Action(.window, side) }
        if let mode = lower.captures(#"^(minimize|maximize|center)(?: (?:this|the|my|current|active))?(?: (?:window|it|app))?$"#)?.first { return Action(.window, mode) }

        if let args = input.captures(#"^(?:open(?: up)?|start|launch|run|switch (?:over )?to|bring up|pull up|\#(navigation)|show me|fire up|bring (?:me )?back to)\s+(.+)$"#) {
            let name = args[0].removing(#"^(?:the |my |a )+"#).removing(#" (?:app|application|in finder)$"#).unquoted
            let folder = name.lowercased().removing(#" folder$"#)
            if folders.contains(name.lowercased()) || (folders.contains(folder) && name.lowercased().hasSuffix(" folder")) {
                return Action(.folder, folder)
            }
            let websites = ["youtube": "youtube.com", "wikipedia": "wikipedia.org", "github": "github.com",
                            "gmail": "mail.google.com", "google": "google.com", "reddit": "reddit.com"]
            if let site = websites[name.comparableName] { return Action(.site, site) }
            if name.matches(#"^[A-Za-z0-9-]+(?: dot [A-Za-z0-9-]+)+$"#) {
                return Action(.site, name.lowercased().replacingOccurrences(of: " dot ", with: "."))
            }
            if name.matches(#"^(?:https?://|www\.)|^[a-z0-9-]+(?:\.[a-z0-9-]+)+(?:/.*)?$"#) { return Action(.site, name) }
            if lower.hasPrefix("show me ") { return nil }
            guard !name.isEmpty, name.count <= 75, !name.contains("/"), !name.contains(":") else { return nil }
            return Action(.app, name)
        }
        return nil
    }

    public static let keys = ["tab", "escape", "space", "return", "enter", "left arrow", "right arrow", "up arrow",
        "down arrow", "new tab", "new window", "go back", "go forward", "refresh", "select all", "undo", "redo", "copy", "paste"]

    public static func cleanTarget(_ value: String) -> String {
        value.removing(#"^(?:the |my |this )+"#)
            .removing(#" (?:on (?:the |my )?screen|of (?:the |my )?screen|of (?:the |my )?display)$"#)
            .removing(#" (?:button|icon|control|link|checkbox|tab|menu item|field|bar)$"#).unquoted
    }

    public static func mayBeRequest(_ input: String) -> Bool {
        guard input.count <= 300, !input.matches(#"\b(?:do not|don['’]?t|never|why|explain|how|if|would happen|instead of|write a|tell me about)\b"#) else { return false }
        return input.matches(#"\b(?:open|app|launch|start|switch|bring|pull|fire|firing|take me|click|point|find|look up|search|i['’]d like to use|go to|get .+ up|show me where)\b"#)
    }

    public static func checkedProposal(_ output: String, input: String) -> Action? {
        guard mayBeRequest(input), let parts = output.captures(#"^(app|folder|search|point|click)\|([^|\n]{2,100})$"#),
              let verb = Action.Verb(rawValue: parts[0].lowercased()),
              parts[1].count >= 2, input.localizedCaseInsensitiveContains(parts[1]) else { return nil }
        if verb == .folder && !folders.contains(parts[1].lowercased()) { return nil }
        return Action(verb, parts[1])
    }
}
