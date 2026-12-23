import AppKit
import TollerCore
import SwiftUI

@MainActor
final class Workspace: ObservableObject {
    enum Phase { case draft, working(String, refining: Bool), review }

    let local = LocalEngine()
    @Published var draft = ""
    @Published var phase = Phase.draft
    @Published var notice = ""
    @Published var field: Field?
    @Published var preferences = Preferences()
    @Published var showOriginal = false
    @Published private(set) var session: EditSession?
    @Published var change = ""
    private var work: Task<Void, Never>?

    func reset() {
        cancel()
        phase = .draft
        field = nil
        draft = ""
        notice = ""
        showOriginal = false
        change = ""
    }

    func begin(replaceAndClose: (() -> Void)? = nil) {
        reset()
        preferences = Preferences()
        do {
            let target = try Field.capture()
            field = target
            draft = target.text
            if let replaceAndClose {
                run(draft, change: nil, replaceAndClose: replaceAndClose)
            }
        } catch { notice = error.localizedDescription }
    }

    func cancel() {
        work?.cancel()
        work = nil
        if case .working(_, let refining) = phase { phase = refining ? .review : .draft }
    }

    func resume() {
        guard session != nil else { return }
        reset()
        phase = .review
    }

    func undo() { session?.undo(); notice = "" }
    func redo() { session?.redo(); notice = "" }

    func polish() {
        guard case .draft = phase else { return }
        run(draft, change: nil)
    }

    func refine(_ request: String) {
        guard case .review = phase, let session else { return }
        let request = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { notice = "Describe the change first."; return }
        run(session.current, change: request)
    }

    private func run(_ text: String, change: String?, replaceAndClose: (() -> Void)? = nil) {
        do { try Editor.validate(text) } catch { notice = error.localizedDescription; return }
        let provider = preferences
        let prompt = change.map { Prompts.refinement($0, prompt: provider.prompt) } ?? provider.prompt
        phase = .working(text, refining: change != nil)
        notice = ""
        work = Task {
            defer {
                if !Task.isCancelled {
                    work = nil
                }
            }
            do {
                let result: String
                if provider.remote {
                    let (url, model, key) = try provider.connection()
                    result = try await RemoteEngine.polish(text, endpoint: url, model: model, key: key, prompt: prompt)
                } else {
                    result = try await local.polish(text, prompt: prompt)
                }
                try Task.checkCancellation()
                if change != nil {
                    session?.revise(result)
                    if result == text { notice = "No changes made. Try a different request." }
                    else if self.change.trimmingCharacters(in: .whitespacesAndNewlines) == change { self.change = "" }
                } else {
                    session = EditSession(original: text, suggestion: result)
                }
                phase = .review
                if let field, !field.unchanged {
                    self.field = nil
                    notice = "The original field changed or closed. Nothing was replaced."
                } else if let replaceAndClose, field != nil {
                    apply(result, close: replaceAndClose)
                }
            } catch {
                if !Task.isCancelled { phase = change == nil ? .draft : .review; notice = error.localizedDescription }
            }
        }
    }

    func apply(_ suggestion: String, close: () -> Void) {
        if let field {
            do {
                try field.replace(with: suggestion)
                close()
                field.owner.activate(options: [])
            } catch { self.field = nil; notice = error.localizedDescription }
        } else {
            copy(suggestion)
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        notice = NSPasteboard.general.setString(text, forType: .string)
            ? "Copied. Paste the result in your editor." : "Could not write to the clipboard."
    }
}

struct WritingEditor: View {
    @Binding var text: String
    let label: String
    @FocusState private var focused: Bool
    var autofocus = false

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .lineSpacing(3)
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .stroke(focused ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: focused ? 2 : 1)
            }
            .accessibilityLabel(label)
            .focused($focused)
            .onAppear { if autofocus { focused = true } }
    }
}

struct EditPanel: View {
    @ObservedObject var state: Workspace
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                Text("Toller").font(.headline)
                Spacer()
                Label(state.preferences.remote ? state.preferences.destination : "On this Mac",
                      systemImage: state.preferences.remote ? "network" : "desktopcomputer")
                    .font(.caption.weight(.medium))
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.secondary.opacity(0.1), in: Capsule())
            }
            Divider()
            switch state.phase {
            case .draft:
                if let field = state.field {
                    Text("Draft from \(field.owner.localizedName ?? "editor")").font(.headline)
                    reading(state.draft)
                } else {
                    HStack {
                        Text("Paste your text here").font(.headline)
                        Spacer()
                        Text("\(state.draft.utf16.count) / 6,000")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(state.draft.utf16.count > 6000 ? Color.red : Color.secondary)
                    }
                    WritingEditor(text: $state.draft, label: "Draft", autofocus: true).frame(height: 128)
                }
                primaryAction(state.preferences.remote ? "Polish with \(state.preferences.destination)" : "Polish",
                              icon: "sparkles", action: state.polish)
                    .disabled(state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let session = state.session {
                    HStack {
                        Button("Resume last edit", action: state.resume)
                        Spacer()
                        Button("Copy original") { state.copy(session.original) }
                    }
                }
            case .working(let text, let refining):
                reading(text)
                HStack {
                    ProgressView().controlSize(.small)
                    Text(refining ? "Refining…" : "Polishing…").foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel", action: state.cancel)
                }
            case .review:
                if let session = state.session { review(session) }
            }
            if !state.notice.isEmpty {
                Text(state.notice).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(18).frame(width: 440)
            .onExitCommand(perform: close)
    }

    @ViewBuilder private func review(_ session: EditSession) -> some View {
        HStack {
            Text(session.current == session.original ? "Unchanged" : "Suggestion").font(.headline)
            Spacer()
            Button(action: state.undo) { Image(systemName: "arrow.uturn.backward") }
                .disabled(!session.canUndo).help("Undo refinement").accessibilityLabel("Undo refinement")
            Button(action: state.redo) { Image(systemName: "arrow.uturn.forward") }
                .disabled(!session.canRedo).help("Redo refinement").accessibilityLabel("Redo refinement")
        }
        reading(session.current)
        DisclosureGroup("Original", isExpanded: $state.showOriginal) {
            reading(session.original).padding(.top, 6)
            Button("Copy original") { state.copy(session.original) }
        }
        HStack {
            Button("Shorter") { state.refine("Make the text shorter.") }
            Button("Professional") { state.refine("Rewrite in a professional tone.") }
            Button("Friendly") { state.refine("Rewrite in a friendly tone.") }
        }
        HStack {
            TextField("Ask for a change…", text: $state.change)
                .textFieldStyle(.roundedBorder)
                .onSubmit { state.refine(state.change) }
            Button { state.refine(state.change) } label: { Image(systemName: "arrow.up") }
                .disabled(state.change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Refine suggestion")
        }
        if state.preferences.remote {
            Text("Refinements send this version and your request to \(state.preferences.destination).")
                .font(.caption).foregroundStyle(.secondary)
        }
        if state.field == nil || session.current != session.original {
            primaryAction(state.field == nil ? "Copy" : "Replace",
                          icon: state.field == nil ? "doc.on.doc" : "arrow.triangle.2.circlepath") {
                state.apply(session.current, close: close)
            }
        }
    }

    private func primaryAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func reading(_ value: String) -> some View {
        let content = Text(verbatim: value).lineSpacing(3)
        // Size the viewport from the text, not the space left during popover resizing.
        return content
            .lineLimit(state.showOriginal ? 5 : 7)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .hidden()
            .overlay {
                ScrollView {
                    content.textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}
