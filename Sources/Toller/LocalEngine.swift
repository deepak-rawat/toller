import TollerCore
import Foundation
import llama

// The actor serializes model access, but cancellation must also reach native code
// while the actor is occupied (including model-load callbacks on native threads).
private final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func stop() { lock.withLock { stopped = true } }
    var isStopped: Bool { lock.withLock { stopped } }
}

actor LocalEngine {
    static let defaultModel = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Models/qwen2.5-1.5b-instruct-q4_k_m.gguf")
    private static let backend: Void = llama_backend_init()
    private var model: OpaquePointer?
    private var path: String?
    private var idle: Task<Void, Never>?
    var hasLoadedModel: Bool { model != nil }

    func unload() {
        idle?.cancel()
        idle = nil
        if let model { llama_model_free(model) }
        model = nil
        path = nil
    }

    func polish(_ text: String, prompt: String = Prompts.instruction, maxOutput: Int = 2048) async throws -> String {
        try Editor.validate(text)
        try Prompts.validateInstruction(prompt)
        let flag = StopFlag()
        return try await withTaskCancellationHandler {
            try generate(text, instruction: prompt, maxOutput: maxOutput, flag: flag)
        } onCancel: { flag.stop() }
    }

    private func generate(_ text: String, instruction: String, maxOutput: Int, flag: StopFlag) throws -> String {
        try Task.checkCancellation()
        idle?.cancel()
        defer {
            idle = Task {
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                if !Task.isCancelled { unload() }
            }
        }
        let selected = UserDefaults.standard.string(forKey: "modelPath") ?? Self.defaultModel.path
        guard !text.utf8.contains(0) else { throw EditError("The draft contains an unsupported null character.") }
        if selected != path {
            unload()
            guard FileManager.default.isReadableFile(atPath: selected) else {
                throw EditError("Local model not found. Download or choose a GGUF file in Settings > Provider.")
            }
            _ = Self.backend
            var params = llama_model_default_params()
            params.progress_callback_user_data = Unmanaged.passUnretained(flag).toOpaque()
            params.progress_callback = { _, data in
                guard let data else { return false }
                return !Unmanaged<StopFlag>.fromOpaque(data).takeUnretainedValue().isStopped
            }
            model = llama_model_load_from_file(selected, params)
            if model != nil { path = selected }
        }
        try Task.checkCancellation()
        guard let model, let vocab = llama_model_get_vocab(model),
              let template = llama_model_chat_template(model, nil) else {
            throw EditError("Could not load an instruction GGUF with a chat template. Check the selected model.")
        }
        let prompt = try Self.prompt(Prompts.draftMessage(text), instruction: instruction, template: template)
        let length = Int32(prompt.utf8.count)
        let required = -Int(llama_tokenize(vocab, prompt, length, nil, 0, true, true))
        let capacity = 4096
        guard required > 0, required < capacity else { throw EditError("Draft exceeds the local context. Try a shorter section.") }
        var tokens = [llama_token](repeating: 0, count: required)
        guard llama_tokenize(vocab, prompt, length, &tokens, Int32(required), true, true) == required else {
            throw EditError("Could not tokenize the draft.")
        }
        var params = llama_context_default_params()
        params.n_ctx = UInt32(capacity)
        params.n_batch = 256
        params.abort_callback_data = Unmanaged.passUnretained(flag).toOpaque()
        params.abort_callback = { data in
            guard let data else { return true }
            return Unmanaged<StopFlag>.fromOpaque(data).takeUnretainedValue().isStopped
        }
        guard let ctx = llama_init_from_model(model, params) else { throw EditError("Cannot allocate a local model context.") }
        defer { llama_free(ctx); withExtendedLifetime(flag) {} }
        func decode(_ base: UnsafeMutablePointer<llama_token>, _ count: Int) throws {
            try Task.checkCancellation()
            let status = llama_decode(ctx, llama_batch_get_one(base, Int32(count)))
            try Task.checkCancellation()
            guard status == 0 else { throw EditError("Local model decoding failed (\(status)).") }
        }
        try tokens.withUnsafeMutableBufferPointer { buffer in
            for offset in stride(from: 0, to: required, by: 256) {
                try decode(buffer.baseAddress!.advanced(by: offset), min(256, required - offset))
            }
        }
        guard let sampler = llama_sampler_init_greedy() else { throw EditError("Could not initialize the local sampler.") }
        defer { llama_sampler_free(sampler) }
        var output = Data()
        for _ in 0..<min(capacity - required, maxOutput) {
            try Task.checkCancellation()
            var token = llama_sampler_sample(sampler, ctx, -1)
            if llama_vocab_is_eog(vocab, token) {
                guard let result = String(data: output, encoding: .utf8),
                      !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw EditError("The local model returned no usable text.")
                }
                return result
            }
            var piece = [CChar](repeating: 0, count: 128)
            var size = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            if size < 0 {
                piece = [CChar](repeating: 0, count: -Int(size))
                size = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            }
            guard size >= 0 else { throw EditError("Cannot decode a local model token.") }
            piece.withUnsafeBytes { output.append(contentsOf: $0.prefix(Int(size))) }
            try decode(&token, 1)
        }
        throw EditError("No complete edit was returned. Try a shorter draft.")
    }

    private static func prompt(_ text: String, instruction: String, template: UnsafePointer<CChar>) throws -> String {
        try "system".withCString { system in try "user".withCString { user in
            try instruction.withCString { instruction in try text.withCString { draft in
                let messages = [llama_chat_message(role: system, content: instruction),
                                llama_chat_message(role: user, content: draft)]
                let size = llama_chat_apply_template(template, messages, 2, true, nil, 0)
                guard size > 0 else { throw EditError("Unsupported local model chat template.") }
                var buffer = [CChar](repeating: 0, count: Int(size) + 1)
                guard llama_chat_apply_template(template, messages, 2, true, &buffer, size + 1) == size else {
                    throw EditError("Cannot format the local model prompt.")
                }
                return String(cString: buffer)
            } }
        } }
    }
}
