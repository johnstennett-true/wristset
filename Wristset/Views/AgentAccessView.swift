import SwiftUI
import UIKit

/// Settings → AI Agents: turn sharing on, choose what to share, and connect an agent.
struct AgentAccessView: View {
    @EnvironmentObject var agents: AgentAccess

    var body: some View {
        Form {
            Section {
                Toggle("Share with AI Agents", isOn: Binding { agents.isOn } set: { on in
                    Task {
                        if on { await agents.turnOn() } else { await agents.turnOff() }
                    }
                })
                .disabled(agents.isBusy)
                if agents.isOn {
                    Toggle("Include Food and Body Weight", isOn: $agents.sharesFood)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sends a copy of your workouts, templates, schedule, goals and streak to Wristset's server, \(AgentAccess.host ?? ""), and keeps it up to date. AI agents you connect, such as Claude, can read it but can't change anything. The companies that run those agents will see what they read.")
                    Text("Heart rate and Apple Health data are never sent. Turning this off deletes the copy and disconnects every agent.")
                    if let problem = agents.problem {
                        Text(problem).foregroundStyle(.red)
                    } else if let sent = agents.lastSent {
                        Text("Last sent \(sent.formatted(date: .abbreviated, time: .shortened)).")
                    }
                }
            }
            if agents.isOn { connectSection }
        }
        .navigationTitle("AI Agents")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var connectSection: some View {
        Section {
            LabeledContent("Address") {
                Text(AgentAccess.serverURL).textSelection(.enabled)
            }
            Button("Copy Address") { UIPasteboard.general.string = AgentAccess.serverURL }
            Button("Get a Code") { Task { await agents.getCode() } }
                .disabled(agents.isBusy)
            if let code = agents.code {
                VStack(spacing: 4) {
                    Text(code.value)
                        .font(.title.monospaced().bold())
                        .textSelection(.enabled)
                    Text("Works once, until \(code.expires.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        } header: {
            Text("Connect an Agent")
        } footer: {
            Text("Add the address as a connector in Claude or another agent that supports MCP. When it asks for a code, get one here. Type it only on a page at \(AgentAccess.host ?? ""), and don't give it to anyone.")
        }
    }
}
