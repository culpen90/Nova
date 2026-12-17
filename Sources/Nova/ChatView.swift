import SwiftUI
import NovaCore

struct ChatView: View {
    @Bindable var agent: Agent
    @State private var draft = ""
    @State private var clear = false
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let warning = agent.warning {
                AlwaysAllowWarningView(agent: agent, warning: warning).id(warning.id)
            } else {
                chat
            }
        }
        .frame(minWidth: 460, minHeight: 570)
        .onAppear { focused = true }
        .onChange(of: agent.review?.id) { _, value in if value == nil { focused = true } }
        .onChange(of: agent.warning?.id) { _, value in if value == nil { focused = true } }
        .sheet(isPresented: $agent.settings) { Preferences(agent: agent) }
        .alert("Clear this conversation?", isPresented: $clear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { agent.clearHistory() }
        } message: { Text("This removes local chat history and stops voice mode. Saved memories, notes and approval settings stay on this Mac.") }
        .tint(.iris)
    }

    private var chat: some View {
        VStack(spacing: 0) {
            header
            if agent.alwaysAllow { AlwaysAllowBanner(agent: agent) }
            if let message = agent.problem ?? agent.voice.problem {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(message).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    Button { agent.problem = nil; agent.voice.problem = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss issue")
                }.padding(12).background(.orange.opacity(0.08))
            }
            if agent.journal.turns.isEmpty {
                Welcome(agent: agent, select: { agent.submit($0) })
            } else {
                Transcript(agent: agent)
            }
            if let review = agent.review {
                Approval(agent: agent, review: review)
            } else {
                composer
            }
        }
        .background {
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(colors: scheme == .dark ? [.indigo.opacity(0.095), .clear] :
                                [Color(red: 0.955, green: 0.964, blue: 1), Color(red: 0.985, green: 0.985, blue: 0.995)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }.ignoresSafeArea()
        }
    }

    /// Show the discovered model on the existing Settings button. Preserve
    /// connection status text when local discovery fails or a download runs.
    private var header: some View {
        HStack(spacing: 6) {
            Wave().frame(width: 26, height: 23)
            Text("Nova").font(.system(size: 17, weight: .semibold, design: .rounded))
            Spacer()
            Button { agent.settings = true } label: {
                HStack(spacing: 6) {
                    Circle().fill(agent.model == .ready ? Color.tealInk : .orange).frame(width: 7, height: 7)
                    Text(agent.model == .ready ? agent.selectedModel.title : agent.model.rawValue)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                }.padding(.vertical, 6).padding(.horizontal, 9)
                    .background(Color.primary.opacity(0.045), in: Capsule())
            }.buttonStyle(.plain).help("Local model settings")
            SmallControl(icon: "pencil.tip", title: "Draw on screen (⌃⌥D)", active: agent.drawing) { agent.desktop.overlay.togglePen() }
                .background(OwnAnchor(name: "drawing", agent: agent))
            if !agent.journal.turns.isEmpty {
                SmallControl(icon: "square.and.pencil", title: "Clear conversation") { clear = true }
            }
            SmallControl(icon: "gearshape", title: "Settings") { agent.settings = true }
                .background(OwnAnchor(name: "settings", agent: agent))
        }.padding(.horizontal, 20).padding(.bottom, 8).padding(.top, 6)
    }

    /// Keep multi-line drafts intact through Return, the Send button and
    /// Shift-Return for a newline. Disabling automatic correction helps preserve
    /// names and code. Only an empty or all-whitespace draft disables Send.
    private var composer: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Message Nova…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 16)).lineLimit(1...5)
                    .autocorrectionDisabled(true)
                    .focused($focused).onSubmit(submit)
                    .onKeyPress(.return, phases: .down) { key in
                        if key.modifiers.contains(.shift) { return .ignored }
                        submit()
                        return .handled
                    }
                    .accessibilityLabel("Message Nova")
                    .padding(.horizontal, 5).padding(.vertical, 6)
                HStack(spacing: 10) {
                    Button { agent.voice.toggle() } label: {
                        HStack(spacing: 7) {
                            Image(systemName: agent.voice.active ? "stop.fill" : "mic.fill").font(.system(size: 13))
                            Text(agent.voice.active ? agent.voice.phase.rawValue : "Start voice")
                                .font(.system(size: 13, weight: .semibold))
                            if agent.voice.active { Wave(active: agent.voice.phase == .hearing).frame(width: 22, height: 17) }
                        }
                        .padding(.horizontal, 13).frame(height: 34)
                        .foregroundStyle(agent.voice.active ? Color.red : (scheme == .dark ? Color.white : Color.iris))
                        .background((agent.voice.active ? Color.red : Color.iris).opacity(0.11), in: Capsule())
                    }.buttonStyle(.plain).help("Toggle continuous voice input (⌃⌥Space)")
                        .accessibilityLabel(agent.voice.active ? "Stop voice" : "Start voice")
                        .background(OwnAnchor(name: "microphone", agent: agent))
                    if !agent.voice.active && !agent.busy {
                        Text("⌃⌥Space").font(.caption).foregroundStyle(.tertiary)
                    } else if agent.voice.active && agent.requireName {
                        Text("Say “Nova” first").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if agent.busy {
                        Button { agent.stopAll() } label: { Image(systemName: "stop.circle.fill").font(.title2) }
                            .buttonStyle(.plain).help("Stop everything").accessibilityLabel("Stop everything")
                    }
                    Button(action: submit) {
                        Image(systemName: "arrow.up").font(.system(size: 16,weight: .bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Color.iris.opacity(draft.trimmed.isEmpty ? 0.4 : 1), in: Circle())
                    }.buttonStyle(.plain).disabled(draft.trimmed.isEmpty).accessibilityLabel("Send")
                        .background(OwnAnchor(name: "send", agent: agent))
                }
            }.padding(12)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(focused ? Color.iris.opacity(0.34) : Color.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.045), radius: 12, y: 5)
            HStack(spacing: 5) {
                Image(systemName: agent.voice.active ? "mic.fill" : "lock")
                Text(agent.voice.active ? "Listening until you stop   ·   ⌃⌥. stops everything" :
                    "On-device chat   ·   ⌃⌥K clears the overlay")
            }.font(.system(size: 11)).foregroundStyle(.secondary)
        }.padding(.horizontal, 20).padding(.bottom, 14).padding(.top, 12)
    }

    /// Submit the original string once. Keep the complete editable draft
    /// if admission fails, for example while four other requests are queued.
    /// The agent owns admission for both voice and text, including long turns.
    private func submit() {
        guard agent.submit(draft) else { return }
        draft = ""
        focused = true
    }
}

struct Welcome: View {
    let agent: Agent
    let select: (String) -> Void
    var body: some View {
        ViewThatFits(in: .vertical) {
            intro
            ScrollView { intro.padding(.vertical, 18) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    /// Examples use the same model route as manually composed turns. Show a
    /// deterministic keyboard stop while listening. A spoken request to stop
    /// depends on recognition and Qwen returning the appropriate tool call.
    private var intro: some View {
        VStack(spacing: 0) {
            Wave(active: agent.voice.active).frame(width: 80, height: 64)
                .shadow(color: Color.iris.opacity(0.17), radius: 12, y: 7)
            Text(agent.voice.active ? "I’m listening" : "What can I help with?")
                .font(.system(size: 27, weight: .semibold, design: .rounded)).padding(.top, 18)
            Text(agent.voice.active ? (agent.requireName ? "Start with “Nova”, then speak naturally." : "Pause between requests. Press ⌃⌥Space to stop voice.") :
                 "Describe what you want. Qwen can answer or suggest Mac actions.")
                .font(.system(size: 14)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).padding(.top, 8)
            VStack(spacing: 8) {
                example("macwindow", .iris, "Open Calculator")
                example("arrow.up.left", .tealInk, "Point to the microphone button")
                example("text.bubble", .orange, "What can you do?")
            }.frame(maxWidth: 355).padding(.top, 28)
        }.padding(.horizontal, 22)
    }
    private func example(_ icon: String, _ color: Color, _ label: String) -> some View {
        Button { select(label) } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
                    .frame(width: 28, height: 28).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                Text(label).font(.system(size: 14, weight: .medium))
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 8).padding(.leading, 9).padding(.trailing, 14)
            .background(Color.panel.opacity(0.76), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.07)))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}
