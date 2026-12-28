import SwiftUI
import AppKit

/// Choosing and connecting a model provider. It draws no card of its own, so it sits inside a sheet's card or the
/// Settings page alike; its labels stack above their controls so it also fits a narrow column.
struct ProviderSettingsView: View {
    @ObservedObject var ai: AIService
    /// Off where the surrounding card already carries a title.
    var showsHeader = true
    @State private var key = ""
    @State private var manualID = ""
    @State private var custom = ""
    @State private var message = ""
    @State private var confirmingRemoval = false
    @State private var discovery: Task<Void, Never>?
    @StateObject private var activity = GenerationActivity()
    private var working: Bool { discovery != nil || activity.isRunning }
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if showsHeader {
                Eyebrow(L("ai.settings"))
                    .accessibilityAddTraits(.isHeader)
            }
            ProviderRow(L("ai.provider")) {
                Picker(L("ai.provider"), selection: $ai.selection) {
                    Text(L("ai.selectProvider")).tag(nil as AIProvider?)
                    ForEach(AIProvider.allCases.filter { !StoreEdition.active || $0 != .codex }, id: \.self) { provider in
                        Text(verbatim: provider.title).tag(provider as AIProvider?)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("ai.provider").disabled(working)
            }
            #if !APP_STORE
            if ai.selection == .codex { codex }
            #endif
            if ai.selection == .custom {
                ProviderRow(L("ai.base"), hint: L("ai.baseHint")) {
                    TextField(L("ai.base"), text: $custom).textFieldStyle(.roundedBorder)
                        .disabled(working)
                        .onChange(of: custom) { _, value in
                            key = ""
                            manualID = ""
                            message = ""
                            if value != ai.customURL { ai.customURL = "" }
                        }
                    Button(L("ai.applyURL")) {
                        if let endpoint = ModelEndpoint(.custom, custom: custom) {
                            ai.customURL = endpoint.base.absoluteString
                            custom = ai.customURL
                        }
                    }
                    .buttonStyle(.boSecondary)
                    .disabled(working || ModelEndpoint(.custom, custom: custom) == nil)
                }
            }
            if let endpoint = ai.endpoint { apiSettings(endpoint) }
            if ai.selection == .codex || ai.allowsRequests {
                connect
                if !ai.models.isEmpty { modelOptions }
            }
            if activity.isVisible {
                GenerationProgressPanel(activity: activity, canResume: ai.isConfigured && discovery == nil) {
                    testConnection()
                }
            }
            if !message.isEmpty { status }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert(L("ai.removeConfirm"), isPresented: $confirmingRemoval) {
            Button(L("ai.cancel"), role: .cancel) {}
            Button(L("ai.removeKey"), role: .destructive) {
                do { try ai.forgetKey(); key = ""; message = L("ai.keyRemoved") }
                catch { message = error.localizedDescription }
            }
        }
        .onAppear { custom = ai.customURL }
        .onChange(of: ai.selection) { _, selection in
            message = ""
            key = ""
            manualID = ""
            custom = ai.customURL
            #if !APP_STORE
            if selection == .codex && ai.cliPath.isEmpty { ai.cliPath = CodexClient.detect() ?? "" }
            #endif
        }
        .task(id: ai.selection) {
            if !Task.isCancelled && ai.needsCodexCatalogRefresh {
                discover { try await ai.refreshModels(key: "") }
            }
        }
        .onDisappear { discovery?.cancel(); activity.cancel(); key = "" }
    }

    #if !APP_STORE
    private var codex: some View {
        ProviderRow(L("ai.cliPath"), hint: L("ai.codexHint")) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                TextField(L("ai.cliPath"), text: $ai.cliPath)
                    .textFieldStyle(.roundedBorder)
                    .font(Theme.Fonts.code)
                HStack(spacing: Theme.Space.s) {
                    Button(L("ai.detect")) {
                        if let path = CodexClient.detect() { ai.cliPath = path; message = "" }
                        else { message = L("ai.cliMissing") }
                    }
                    .buttonStyle(.boSecondary)
                    Button(L("ai.browse")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = false
                        panel.canChooseFiles = true
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url { ai.cliPath = url.path }
                    }
                    .buttonStyle(.boSecondary)
                }
            }
            .disabled(working)
        }
    }

    #endif
    @ViewBuilder private func apiSettings(_ endpoint: ModelEndpoint) -> some View {
        ProviderRow(endpoint.base.absoluteString, hint: L("store.networkNotice")) {
            Toggle(LF("store.allow", endpoint.provider.title), isOn: $ai.allowsRequests)
                .disabled(working)
                .onChange(of: ai.allowsRequests) { _, allowed in
                    if !allowed { key = ""; manualID = ""; message = "" }
                }
        }
        StorePrivacyLink()
        if endpoint.requiresKey {
            ProviderRow(L("ai.apiKey"), hint: L("ai.keyHint")) {
                HStack(spacing: Theme.Space.s) {
                    SecureField(L("ai.apiKey"), text: $key)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!ai.allowsRequests)
                    Button(L("ai.removeKey"), role: .destructive) { confirmingRemoval = true }
                        .buttonStyle(GhostButtonStyle(tint: Theme.danger))
                }
                .disabled(working)
            }
        }
        if ai.allowsRequests {
            ProviderRow(L("ai.manual"), hint: L("ai.manualHint")) {
                TextField(L("ai.manual"), text: $manualID)
                    .textFieldStyle(.roundedBorder)
                    .disabled(working)
            }
        }
    }

    private var connect: some View {
        HStack(spacing: Theme.Space.s) {
            Button {
                discover {
                    try await ai.refreshModels(key: key, manualID: manualID)
                    manualID = ""
                    key = ""
                    message = L("ai.modelsReady")
                }
            } label: {
                Label(L(manualID.isEmpty ? "ai.connect" : "ai.verify"), systemImage: "link")
            }
            .buttonStyle(.boSecondary)
            .disabled(working)
            if discovery != nil {
                ProgressView().controlSize(.small)
                Button(L("ai.cancel")) { discovery?.cancel() }
                    .buttonStyle(.boGhost)
            }
        }
    }

    @ViewBuilder private var modelOptions: some View {
        ProviderRow(L("ai.model")) {
            Picker(L("ai.model"), selection: $ai.modelID) {
                ForEach(ai.models) { Text(verbatim: $0.id).tag($0.id) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("ai.model").disabled(working)
        }
        if let model = ai.model {
            if !model.efforts.isEmpty {
                ProviderRow(L("ai.effort")) {
                    Picker(L("ai.effort"), selection: $ai.effort) {
                        Text(L("ai.default")).tag("")
                        ForEach(model.efforts, id: \.self) { Text(verbatim: effortLabel($0)).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .accessibilityIdentifier("ai.effort").disabled(working)
                }
            }
            if ai.selection == .codex && !model.speedTiers.isEmpty {
                ProviderRow(L("ai.speed"), hint: L("ai.speedHint")) {
                    Picker(L("ai.speed"), selection: $ai.speedTier) {
                        ForEach([CodexSpeedTier.standard] + model.speedTiers, id: \.self) { tier in
                            Text(verbatim: speedLabel(tier)).tag(tier)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .accessibilityIdentifier("ai.speed").disabled(working)
                }
            }
            if !activity.isVisible {
                ProviderRow(nil, hint: L("ai.testHint")) {
                    Button(action: testConnection) {
                        Label(L("ai.test"), systemImage: "checkmark.bubble")
                    }
                    .buttonStyle(.boSecondary)
                    .disabled(working)
                }
            }
        }
    }

    private var status: some View {
        Label {
            Text(verbatim: message)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
                .foregroundStyle(Theme.jade)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.sunken))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: message))
    }

    private func effortLabel(_ value: String) -> String {
        switch value {
        case "minimal": return L("ai.effort.minimal")
        case "low": return L("ai.effort.low")
        case "medium": return L("ai.effort.medium")
        case "high": return L("ai.effort.high")
        case "xhigh": return L("ai.effort.xhigh")
        case "max": return L("ai.effort.max")
        case "ultra": return L("ai.effort.ultra")
        default: return value
        }
    }
    private func speedLabel(_ tier: CodexSpeedTier) -> String {
        switch tier {
        case .standard: return L("ai.default")
        case .fast: return L("ai.fast")
        case .ultrafast: return L("ai.ultrafast")
        }
    }
    private func testConnection() {
        guard ai.isConfigured, discovery == nil else { return }
        message = ""
        activity.start(.connectionTest, ai: ai, onError: { message = $0.localizedDescription }) { progress in
            try await ai.testConnection(progress: progress)
            try Task.checkCancellation()
            message = L("ai.testSuccess")
        }
    }
    private func discover(_ work: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        activity.cancel()
        message = ""
        discovery = Task { @MainActor in
            defer { discovery = nil }
            do { try await work() }
            catch is CancellationError { message = L("ai.cancelled") }
            catch { message = error.localizedDescription }
        }
    }
}

/// A setting: its name above the control and an optional hint below.
private struct ProviderRow<Control: View>: View {
    private let title: String?
    private let hint: String?
    private let control: Control

    init(_ title: String?, hint: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.hint = hint
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
            if let title {
                Text(title)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
            }
            control
            if let hint {
                Text(hint)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct StorePrivacyLink: View {
    var body: some View {
        Link(L("store.privacy"), destination: URL(string: "https://github.com/Bosn/BoLearning/blob/main/docs/PRIVACY.md")!)
            .font(Theme.Fonts.callout)
    }
}
