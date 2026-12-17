import SwiftUI

struct AlwaysAllowBanner: View {
    let agent: Agent

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "exclamationmark.shield")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(.red).accessibilityHidden(true)
            Text("Always Allow is on").font(.headline)
            Spacer()
            Button("Turn Off") { agent.disableAlwaysAllow() }
                .accessibilityLabel("Turn off Always Allow")
                .accessibilityIdentifier("turn-off-always-allow")
        }
        .padding(.horizontal, 20).padding(.vertical, 9)
        .background(.red.opacity(0.065))
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct AlwaysAllowWarningView: View {
    let agent: Agent
    let warning: AlwaysAllowWarning
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heading
                    Divider()
                    consequence("Access to your accounts and files",
                                "Nova can click buttons, press keys and read selected text. A mistake could send a private message, submit an order or confirm a deletion before you can intervene.")
                    consequence("Voice commands",
                                "Nova can’t verify who is speaking. While voice mode is on, someone nearby or a recording could trigger an action.")
                    if let review = warning.review {
                        pendingSteps(review)
                    } else {
                        consequence("How to stop Nova",
                                    "Press Control–Option–Period to stop listening and cancel pending steps. To restore approvals, turn off Always Allow in chat, Settings or the menu bar.")
                    }
                }
                .font(.system(size: 14)).lineSpacing(2)
                .frame(maxWidth: 600, alignment: .leading)
                .padding(.horizontal, 26).padding(.vertical, 22)
                .frame(maxWidth: .infinity)
            }
            Divider()
            confirmation
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        .onAppear { headingFocused = true }
    }

    /// Warn before granting persistent consent to model-chosen actions. One
    /// request can now produce additional steps after Qwen sees tool results.
    private var heading: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "exclamationmark.shield")
                    .font(.system(size: 33, weight: .medium)).foregroundStyle(.red)
                    .accessibilityHidden(true)
                Text("Allow Nova to act without asking?")
                    .font(.system(size: 25, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($headingFocused)
                    .accessibilityIdentifier("always-allow-warning")
            }
            Text("Nova will skip approval for **every prompt**. Qwen can misinterpret your words or follow instructions in text it reads. This includes follow-up actions after a tool runs.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func consequence(_ title: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            Text(explanation).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The frozen batch belongs to one assistant response. Distinguish immediate
    /// dispatch from later generated steps, which also run under this setting.
    private func pendingSteps(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Qwen’s steps will run if you confirm")
                    .font(.headline)
                Spacer()
                ReviewTimer(review: review).foregroundStyle(.secondary)
            }
            if review.actions.contains(where: \.targetsApp) {
                Text(review.targetDescription).font(.callout).foregroundStyle(.secondary)
            }
            ReviewSteps(review: review).font(.body)
            if !agent.queue.isEmpty {
                Text("Requests already in the queue will also run without approval.")
                    .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).background(Color.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12)))
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: Binding(get: { warning.acknowledged }, set: {
                agent.acknowledgeWarning(warning.id, understood: $0)
            })) {
                Text("I understand that Always Allow stays on after a restart and that some actions can’t be undone.")
                    .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.checkbox).controlSize(.large)
            .accessibilityIdentifier("acknowledge-always-allow")
            HStack {
                Spacer()
                Button(warning.review == nil ? "Cancel" : "Go Back") {
                    agent.dismissWarning(warning.id)
                }.keyboardShortcut(.cancelAction)
                Button(warning.review == nil ? "Enable Always Allow" : "Always Allow & Run", role: .destructive) {
                    agent.enableAlwaysAllow(warning.id)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(!warning.acknowledged)
                .accessibilityHint("Disables approvals for all typed and spoken requests, including Qwen suggestions.")
                .accessibilityIdentifier("enable-always-allow")
            }.controlSize(.large)
        }
        .frame(maxWidth: 600, alignment: .leading)
        .padding(.horizontal, 26).padding(.vertical, 18)
    }
}
