import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var license: LicenseManager
    @State private var keyInput = ""
    let claude: ProviderState
    let codex: ProviderState
    var onRefresh: () -> Void
    @State private var bridgeInstalled = ClaudeBridge.isInstalled
    @State private var bridgeMessage = ""

    var body: some View {
        TabView {
            Form {
                Toggle("Same style for both providers", isOn: $settings.sameStyle)
                Picker(settings.sameStyle ? "Style" : "Claude style", selection: $settings.styleClaude) {
                    ForEach(WidgetStyle.allCases) { Text($0.label).tag($0) }
                }
                if !settings.sameStyle {
                    Picker("Codex style", selection: $settings.styleCodex) {
                        ForEach(WidgetStyle.allCases) { Text($0.label).tag($0) }
                    }
                }
                Picker("Theme", selection: $settings.theme) { ForEach(Theme.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                Picker("Size", selection: $settings.size) { ForEach(SizeOption.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                    .pickerStyle(.segmented)
                Slider(value: $settings.fineScale, in: 0.7...1.6) { Text("Fine scale") }
                Slider(value: $settings.opacity, in: 0.2...1.0) { Text("Background opacity") }
                ColorPicker("Claude accent", selection: $settings.accentClaude, supportsOpacity: false)
                ColorPicker("Codex accent", selection: $settings.accentCodex, supportsOpacity: false)
                Toggle("Show provider names", isOn: $settings.showNames)
                Toggle("Show metric labels", isOn: $settings.showLabels)
            }
            .tabItem { Text("Appearance") }

            Form {
                Picker("Show", selection: $settings.visibility) { ForEach(Visibility.allCases) { Text($0.label).tag($0) } }
                Picker("Arrangement", selection: $settings.layout) { ForEach(Layout.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                    .pickerStyle(.segmented)
                Toggle("Always on top", isOn: $settings.alwaysOnTop)
                Toggle("Show widget", isOn: $settings.widgetVisible)
                Toggle("Open at login", isOn: $settings.launchAtLogin)
                Section("Main percentage") {
                    windowPicker(.claude, claude)
                    windowPicker(.codex, codex)
                }
            }
            .tabItem { Text("Widget") }

            Form {
                HStack {
                    Text("Warning at ≤ \(Int(settings.warnThreshold))% remaining")
                    Spacer(); ColorPicker("", selection: $settings.warnColor, supportsOpacity: false).labelsHidden()
                }
                Slider(value: $settings.warnThreshold, in: 0...100, step: 1)
                HStack {
                    Text("Critical at ≤ \(Int(settings.criticalThreshold))% remaining")
                    Spacer(); ColorPicker("", selection: $settings.criticalColor, supportsOpacity: false).labelsHidden()
                }
                Slider(value: $settings.criticalThreshold, in: 0...100, step: 1)
            }
            .tabItem { Text("Thresholds") }

            Form {
                Section("Claude") {
                    Text("Account rate limits arrive via Claude Code's status-line JSON (`rate_limits`). A small bridge stores only those values locally and then runs your original status line unchanged.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(bridgeInstalled ? "Bridge installed" : "Bridge not installed")
                        Spacer()
                        Button(bridgeInstalled ? "Uninstall bridge" : "Install Claude bridge") {
                            do {
                                if bridgeInstalled { try ClaudeBridge.uninstall() } else { try ClaudeBridge.install() }
                                bridgeMessage = "Done. Takes effect in new/active Claude Code sessions."
                            } catch { bridgeMessage = "Failed: \(error.localizedDescription)" }
                            bridgeInstalled = ClaudeBridge.isInstalled
                        }
                    }
                    if !bridgeMessage.isEmpty { Text(bridgeMessage).font(.caption) }
                }
                Section("Codex") {
                    Text("Reads `account/rateLimits/read` from a local `codex app-server` using your existing Codex sign-in, listens for `account/rateLimits/updated`, and re-reads every 5 minutes. No prompts or model turns are sent.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Preview mode (sample values, clearly labelled)", isOn: $settings.previewMode)
                Button("Refresh now", action: onRefresh)
            }
            .tabItem { Text("Data") }

            Form {
                Section("Status") {
                    switch license.state {
                    case .licensed: LabeledContent("License", value: "Active \(license.maskedKey)")
                    case .trial(let d): LabeledContent("Free trial", value: "\(d) day\(d == 1 ? "" : "s") of use left")
                    case .trialExpired: LabeledContent("Free trial", value: "Ended")
                    }
                }
                Text(license.state == .licensed
                     ? "Thank you for supporting independent development! ❤️"
                     : "AI Usage Widget is made by an independent developer. The trial counts only days you actually use it. After that it's pay what you want, from \(LicenseConfig.minimumPrice), one time, no subscription.")
                    .font(.caption).foregroundStyle(.secondary)
                if license.state == .licensed {
                    Button("Deactivate on this Mac") { Task { await license.deactivate() } }.disabled(license.busy)
                } else {
                    Section("Activate") {
                        TextField("License key", text: $keyInput).textFieldStyle(.roundedBorder)
                        HStack {
                            Button("Activate") { Task { await license.activate(keyInput); if license.state == .licensed { keyInput = "" } } }
                                .disabled(license.busy || keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                            if license.busy { ProgressView().controlSize(.small) }
                            Spacer()
                            Button("Support & Unlock") { NSWorkspace.shared.open(LicenseConfig.checkoutURL) }
                        }
                    }
                }
                if !license.message.isEmpty { Text(license.message).font(.caption) }
            }
            .tabItem { Text("License") }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 500)
    }

    @ViewBuilder func windowPicker(_ p: Provider, _ state: ProviderState) -> some View {
        let ws = state.snapshot?.windows ?? []
        if ws.isEmpty {
            LabeledContent(p.name, value: "No windows reported yet")
        } else {
            Picker(p.name, selection: Binding(get: { settings.primaryID(p).isEmpty ? ws[0].id : settings.primaryID(p) },
                                              set: { settings.setPrimary(p, $0) })) {
                ForEach(ws) { Text($0.name).tag($0.id) }
                if !ws.contains(where: { $0.id == settings.primaryID(p) }) && !settings.primaryID(p).isEmpty {
                    Text("\(settings.primaryID(p)) (not reported)").tag(settings.primaryID(p))
                }
            }
        }
    }
}
