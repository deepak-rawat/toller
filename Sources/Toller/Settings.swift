import AppKit
import ApplicationServices
import TollerCore
import Security
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct Preferences {
    var prompt = UserDefaults.standard.string(forKey: "editingPrompt") ?? Prompts.instruction
    var remote = UserDefaults.standard.bool(forKey: "remoteEnabled")
    var downloadURL = UserDefaults.standard.string(forKey: "modelDownloadURL") ?? ModelDownload.defaultURL

    func modelDownload() throws -> ModelDownload {
        try ModelDownload(downloadURL, directory: LocalEngine.defaultModel.deletingLastPathComponent())
    }
    var base = UserDefaults.standard.string(forKey: "remoteBase") ?? "https://api.openai.com/v1"
    var model = UserDefaults.standard.string(forKey: "remoteModel") ?? "gpt-4o-mini"

    var destination: String { URLComponents(string: base)?.host ?? base }

    func connection(newKey: String = "") throws -> (URL, String, String) {
        let url = try RemoteEngine.remoteBase(base)
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw EditError("Enter the remote model name.") }
        let key = newKey.isEmpty ? try Credential.read(url) : newKey
        guard !key.isEmpty else { throw EditError("Enter the API key for \(destination) in Settings.") }
        return (url, name, key)
    }

    func save(newKey: String) throws {
        try Prompts.validateInstruction(prompt)
        if remote {
            let (url, _, _) = try connection(newKey: newKey)
            if !newKey.isEmpty { try Credential.store(newKey, for: url) }
            UserDefaults.standard.set(url.absoluteString, forKey: "remoteBase")
            UserDefaults.standard.set(model, forKey: "remoteModel")
        } else {
            UserDefaults.standard.set(try modelDownload().source.absoluteString, forKey: "modelDownloadURL")
        }
        UserDefaults.standard.set(remote, forKey: "remoteEnabled")
        UserDefaults.standard.set(prompt == Prompts.instruction ? nil : prompt, forKey: "editingPrompt")
    }
}

private enum Credential {
    static func query(_ url: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dev.localrephrase.mac.remote",
         kSecAttrAccount as String: url.absoluteString]
    }

    static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw EditError("Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? String(status))")
        }
    }

    static func read(_ url: URL) throws -> String {
        var attributes = query(url)
        attributes[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        try check(status)
        guard let data = item as? Data, let key = String(data: data, encoding: .utf8) else {
            throw EditError("Unreadable Keychain entry. Enter a replacement key.")
        }
        return key
    }

    static func store(_ key: String, for url: URL) throws {
        var attributes = query(url)
        let update = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(attributes as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            attributes.merge(update) { _, value in value }
            try check(SecItemAdd(attributes as CFDictionary, nil))
        } else { try check(status) }
    }
}

@MainActor
final class SettingsForm: ObservableObject {
    enum Tab { case general, provider, prompt }
    @Published var tab = Tab.general
    @Published var preferences = Preferences()
    @Published var key = ""
    @Published var message = ""
    @Published var testing = false
    @Published var modelPath: String
    @Published var download: Task<Void, Never>?
    var test: Task<Void, Never>?
    @Published var loginStatus = SMAppService.mainApp.status
    @Published var updatingLogin = false

    init() {
        modelPath = UserDefaults.standard.string(forKey: "modelPath") ?? LocalEngine.defaultModel.path
    }

    func downloadModel() {
        guard download == nil else { return }
        message = "Downloading model… Keep Settings open."
        download = Task {
            defer { download = nil }
            do {
                let model = try preferences.modelDownload()
                try await model.run()
                modelPath = model.destination.path
                UserDefaults.standard.set(modelPath, forKey: "modelPath")
                UserDefaults.standard.set(model.source.absoluteString, forKey: "modelDownloadURL")
                message = "Model downloaded and selected."
            } catch {
                message = Task.isCancelled ? "Download canceled." : error.localizedDescription
            }
        }
    }

    func setLogin(_ enabled: Bool) {
        guard !updatingLogin else { return }
        updatingLogin = true
        Task {
            defer { loginStatus = SMAppService.mainApp.status; updatingLogin = false }
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
                message = ""
            } catch { message = "Could not change the login item: \(error.localizedDescription)" }
        }
    }

    func testConnection() {
        testing = true
        message = "Testing \(preferences.destination)…"
        test = Task {
            defer { testing = false }
            do {
                let (url, model, secret) = try preferences.connection(newKey: key)
                _ = try await RemoteEngine.polish("This are a sample sentence.", endpoint: url, model: model, key: secret,
                                            prompt: preferences.prompt)
                message = "Connection successful."
            } catch { message = error.localizedDescription }
        }
    }
}

struct SettingsPanel: View {
    @ObservedObject var form: SettingsForm
    let saved: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Picker("Settings", selection: $form.tab) {
                Text("General").tag(SettingsForm.Tab.general)
                Text("Provider").tag(SettingsForm.Tab.provider)
                Text("Editing prompt").tag(SettingsForm.Tab.prompt)
            }
            .labelsHidden().pickerStyle(.segmented).controlSize(.large)
            .disabled(form.download != nil)

            VStack(alignment: .leading, spacing: 12) {
                switch form.tab {
                case .general: general
                case .provider: provider
                case .prompt: prompt
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: 330, alignment: .top)
            .disabled(form.download != nil)
            Divider()
            HStack {
                if form.testing || form.download != nil { ProgressView().controlSize(.small) }
                Text(form.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if let download = form.download {
                    Button("Cancel Download") { download.cancel() }
                } else {
                    Button("Save", action: save).keyboardShortcut(.defaultAction)
                }
            }
        }
        .disabled(form.testing).padding(20).frame(width: 540)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            form.loginStatus = SMAppService.mainApp.status
        }
        .onDisappear { form.download?.cancel(); form.test?.cancel(); form.key = "" }
    }

    private var general: some View {
        Form {
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: {
                    form.loginStatus == .enabled || form.loginStatus == .requiresApproval
                }, set: form.setLogin)).disabled(form.updatingLogin).toggleStyle(.switch)
                if form.loginStatus == .requiresApproval {
                    Button("Approval required: Open Login Items settings") { SMAppService.openSystemSettingsLoginItems() }
                } else if form.loginStatus == .notFound {
                    Text("Login item unavailable. Move the app to Applications and reopen it.").font(.caption)
                }
            }
            Section("Editing") {
                LabeledContent("Open editor", value: "Control-Option-R")
                LabeledContent("Accessibility") {
                    Button("Request permission") {
                        let option = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                        form.message = AXIsProcessTrustedWithOptions([option: true] as CFDictionary)
                            ? "Access granted." : "Enable Toller in System Settings, then capture again."
                    }
                }
                Text("Allow access to read and replace text in other apps. You can always paste a draft manually.")
                    .foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }

    private var provider: some View {
        Form {
            Picker("Provider", selection: $form.preferences.remote) {
                Text("Local · This Mac").tag(false)
                Text("Remote · OpenAI-compatible").tag(true)
            }
            if form.preferences.remote {
                Section("Remote connection") {
                    TextField("HTTPS API base URL", text: $form.preferences.base, prompt: Text("Include /v1 if required"))
                        .onChange(of: form.preferences.base) { _ in form.key = ""; form.message = "" }
                    TextField("Model name", text: $form.preferences.model)
                    SecureField("API key", text: $form.key, prompt: Text("Leave blank to use saved key"))
                    Button("Test connection", action: form.testConnection)
                    Text("Test sends the editing prompt and a sample sentence, never your draft. Keys are saved in Keychain for this endpoint.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Section("Local model") {
                    HStack {
                        Label(URL(fileURLWithPath: form.modelPath).lastPathComponent, systemImage: "doc")
                            .lineLimit(1).truncationMode(.middle).help(form.modelPath)
                        Spacer()
                        Button("Choose…") {
                            let dialog = NSOpenPanel()
                            dialog.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
                            if dialog.runModal() == .OK, let url = dialog.url { form.modelPath = url.path }
                        }
                    }
                    Label("Drafts stay on this Mac.", systemImage: "lock")
                        .foregroundStyle(.secondary)
                }
                Section("Download to ~/Models") {
                    TextField("Download URL", text: $form.preferences.downloadURL)
                    HStack {
                        Button(form.preferences.downloadURL == ModelDownload.defaultURL
                               ? "Download (1.12 GB)" : "Download", action: form.downloadModel)
                        Button("Restore Default") { form.preferences.downloadURL = ModelDownload.defaultURL }
                    }
                    Text("Download selects the new model immediately. Only use trusted HTTPS links.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.formStyle(.grouped)
    }

    @ViewBuilder private var prompt: some View {
        HStack {
            Text("Instructions for both providers").font(.headline)
            Spacer()
            Button("Restore Default") { form.preferences.prompt = Prompts.instruction }
                .disabled(form.preferences.prompt == Prompts.instruction)
        }
        WritingEditor(text: $form.preferences.prompt, label: "Editing prompt")
        Text("The default prompt includes examples. Your actual text is added separately inside <draft> tags when you polish.")
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func save() {
        do {
            try form.preferences.save(newKey: form.key)
            if UserDefaults.standard.string(forKey: "modelPath") != form.modelPath {
                UserDefaults.standard.set(form.modelPath, forKey: "modelPath")
            }
            form.key = ""
            saved()
        } catch { form.message = error.localizedDescription }
    }
}
