import SwiftUI
import ServiceManagement
import AVFoundation
import NovaCore

struct Preferences: View {
    @Bindable var agent: Agent
    @State private var accessible = AX.trusted
    @State private var capture = CGPreflightScreenCaptureAccess()
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @Environment(\.dismiss) private var dismiss
    /// Include Nova's pointer in the existing keyboard-accessible duration
    /// picker. Its persisted values, including zero for manual dismissal, also
    /// govern cursor expiry. No new permission or preference is introduced.
    /// Explain that the persisted wake option only gates microphone input,
    /// physical stop works offline, and saved facts now require a tool call.
    /// The model label reflects local discovery. Download still fetches the
    /// compact model only when neither supported size is installed.
    /// Selecting Always Allow still goes through the acknowledgment screen.
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Nova settings").font(.title3.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(18)
            Divider()
            Form {
                Section("Action approvals") {
                    Toggle("Always Allow for every prompt", isOn: Binding(get: {
                        agent.alwaysAllow
                    }, set: { enabled in
                        if enabled { agent.requestAlwaysAllow(for: agent.review?.id) }
                        else { agent.disableAlwaysAllow() }
                    }))
                    .disabled(!agent.alwaysAllow && agent.busy)
                    .accessibilityIdentifier("always-allow-setting")
                    Text(agent.alwaysAllow
                         ? "Qwen can run Mac actions without review, including follow-up steps. Turn this off to restore approvals."
                         : "Review the steps Qwen suggests before it controls apps. Always Allow skips reviews even after a restart.")
                        .font(.callout).foregroundStyle(agent.alwaysAllow ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section("Local model") {
                    LabeledContent(agent.selectedModel.title + " · Ollama") {
                        Text(agent.model.rawValue).foregroundStyle(.secondary)
                        if agent.model != .ready {
                            Button(agent.model == .missing ? "Download" : "Reconnect") { agent.connect() }
                                .disabled(agent.model == .checking || agent.model == .downloading)
                        }
                    }
                    if agent.model == .offline {
                        Link("Install Ollama for Mac", destination: URL(string: "https://ollama.com/download/mac")!)
                    }
                    Toggle("Open Nova at login", isOn: Binding(get: {
                        agent.loginStatus == .enabled || agent.loginStatus == .requiresApproval
                    }, set: agent.login))
                    if agent.loginStatus == .requiresApproval {
                        Button("Review Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                Section("Voice and overlay") {
                    Toggle("Require “Nova” at the start of each turn", isOn: $agent.requireName)
                    Text("When required, the name stays in the transcript sent to Qwen. Press ⌃⌥Space to stop voice or ⌃⌥. to cancel everything.")
                        .font(.callout).foregroundStyle(.secondary)
                    Picker("Hide answers, marks and cursor", selection: $agent.duration) {
                        Text("After 10 seconds").tag(10)
                        Text("After 25 seconds").tag(25)
                        Text("After 1 minute").tag(60)
                        Text("Only when dismissed").tag(0)
                    }
                    Text("Try “Move your cursor to the top right”. Nova’s cursor leaves your mouse free. Press ⌃⌥K to clear the overlay.")
                        .font(.callout).foregroundStyle(.secondary)
                    LabeledContent("Microphone") {
                        if microphone == .denied || microphone == .restricted {
                            Button("Open Microphone Settings") { privacy("Microphone") }
                        } else { Text(microphone == .authorized ? "Allowed" : "Asked on first use").foregroundStyle(.secondary) }
                    }
                }
                Section("Computer control") {
                    LabeledContent("Accessibility") {
                        if accessible { Label("Allowed", systemImage: "checkmark").foregroundStyle(Color.tealInk) }
                        else { Button("Allow…") { AX.permission(); privacy("Accessibility") } }
                    }
                    Text("Needed for named controls, typing, scrolling, window layout and selected text. Always Allow cannot grant macOS permissions.")
                        .font(.callout).foregroundStyle(.secondary)
                    Toggle("Find text visually when labels are missing", isOn: $agent.visualSearch)
                    if agent.visualSearch {
                        Text("For pointing only. Nova checks one image of the display under your cursor using local text recognition. Images aren’t saved.")
                            .font(.callout).foregroundStyle(.secondary)
                        if !capture {
                            Button("Allow Screen Recording…") {
                                _ = CGRequestScreenCaptureAccess()
                                privacy("ScreenCapture")
                            }
                        }
                    }
                }
                Section("Conversation and memory") {
                    Toggle("Keep chat history on this Mac", isOn: $agent.saveHistory)
                    Text("Turning this off removes saved chat history. Saved memories stay separate. Qwen can request a tool to save or recall them.")
                        .font(.callout).foregroundStyle(.secondary)
                    ForEach(agent.journal.memories, id: \.self) { memory in
                        HStack {
                            Text(memory)
                            Spacer()
                            Button("Forget") { agent.forget(memory) }
                        }
                    }
                    Button("Show local files") {
                        let dir = JournalStore().directory
                        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                        NSWorkspace.shared.open(dir)
                    }
                }
                Section("Global shortcuts") {
                    LabeledContent("Show chat", value: "⌃⌥N")
                    LabeledContent("Toggle voice", value: "⌃⌥Space")
                    LabeledContent("Draw or finish drawing", value: "⌃⌥D")
                    LabeledContent("Dismiss the overlay", value: "⌃⌥K")
                    LabeledContent("Stop and clear everything", value: "⌃⌥.")
                }
            }.formStyle(.grouped)
        }
        .frame(width: 450, height: 515)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        accessible = AX.trusted
        capture = CGPreflightScreenCaptureAccess()
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        agent.loginStatus = SMAppService.mainApp.status
    }
    private func privacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
    }
}
