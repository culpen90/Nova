import SwiftUI
import NovaCore

struct Transcript: View {
    let agent: Agent
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(agent.journal.turns) { turn in
                        TurnView(turn: turn).id(turn.id)
                    }
                    if agent.busy {
                        HStack(spacing: 8) {
                            Wave(active: true).frame(width: 22, height: 18)
                            Text(agent.status)
                            if !agent.queue.isEmpty { Text("·  \(agent.queue.count) queued") }
                        }.font(.callout).foregroundStyle(.secondary)
                    }
                    Color.clear.frame(height: 1).id("end")
                }.padding(.horizontal, 24).padding(.vertical, 14)
            }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: agent.journal.turns.last?.id) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: agent.busy) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
    }
}

struct TurnView: View {
    let turn: Turn
    var body: some View {
        Group {
            switch turn.kind {
            case .text, .voice:
                HStack(alignment: .center, spacing: 8) {
                    Spacer(minLength: 44)
                    if turn.kind == .voice {
                        Image(systemName: "mic.fill").foregroundStyle(.secondary).accessibilityLabel("Voice input")
                    }
                    Text(turn.text).font(.system(size: 15)).lineSpacing(2).textSelection(.enabled)
                        .padding(.vertical, 10).padding(.horizontal, 14)
                        .background(Color.iris.opacity(0.115), in: RoundedRectangle(cornerRadius: 16))
                }
            case .reply:
                HStack(alignment: .top, spacing: 12) {
                    Wave().frame(width: 25, height: 22)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nova").font(.system(size: 13, weight: .semibold))
                        Text(turn.text).font(.system(size: 15)).lineSpacing(3).textSelection(.enabled)
                    }
                }.padding(.trailing, 32)
            case .activity, .issue:
                Label {
                    Text(turn.text).textSelection(.enabled)
                } icon: {
                    Image(systemName: turn.kind == .issue ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(turn.kind == .issue ? Color.orange : .tealInk)
                }.font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }.help(turn.date.formatted(date: .abbreviated, time: .shortened))
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(turn.text, forType: .string)
            }
        }
    }
}

struct ReviewSteps: View {
    let review: Review
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(review.actions.enumerated()), id: \.offset) { index, step in
                Text("\(index + 1). \(step.label)").textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct ReviewTimer: View {
    let review: Review
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = max(0, (review.deadline - .now).components.seconds + 1)
            Text("Expires in \(remaining)s").font(.caption).monospacedDigit()
        }
    }
}

struct Approval: View {
    let agent: Agent
    let review: Review
    /// Every proposed batch originates in a native Qwen response, including
    /// commands that used to run through a local parser. Allow once applies to
    /// these displayed steps only. A later request for tools gets its own ID.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Review Qwen’s suggestion", systemImage: "hand.raised")
                    .font(.headline)
                Spacer()
                ReviewTimer(review: review).foregroundStyle(.secondary)
            }
            Text(review.targetDescription).foregroundStyle(.secondary)
            ScrollView { ReviewSteps(review: review) }.frame(maxHeight: 105)
            HStack {
                Button("Always Allow…") { agent.requestAlwaysAllow(for: review.id) }
                    .disabled(agent.busy)
                    .help("Skip confirmations for every prompt. Review the risks first.")
                    .accessibilityIdentifier("review-always-allow")
                Spacer()
                Button("Cancel") { agent.decline() }.keyboardShortcut(.cancelAction)
                Button("Allow once") { agent.confirm(review.id) }.buttonStyle(.borderedProminent).disabled(agent.busy)
            }
        }
        .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.orange.opacity(0.65)))
        .padding(18)
    }
}
