import Foundation

public enum RemoteEngine {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }()

    public static func remoteBase(_ input: String) throws -> URL {
        guard let parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let url = parts.url else {
            throw EditError("Enter an HTTPS API base URL without credentials, query, or fragment.")
        }
        return url
    }

    public static func request(text: String, endpoint: URL, model: String, key: String,
                               prompt: String = Prompts.instruction) throws -> URLRequest {
        try Editor.validate(text)
        try Prompts.validateInstruction(prompt)
        var request = URLRequest(url: endpoint.appendingPathComponent("chat/completions"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = ["model": model, "temperature": 0.1, "messages": [
            ["role": "system", "content": prompt], ["role": "user", "content": Prompts.draftMessage(text)]
        ]]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    public static func polish(_ text: String, endpoint: URL, model: String, key: String,
                              prompt: String = Prompts.instruction) async throws -> String {
        let request = try request(text: text, endpoint: endpoint, model: model, key: key, prompt: prompt)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw EditError("Invalid model server response.") }
        return try output(data, status: http.statusCode)
    }

    public static func output(_ data: Data, status: Int) throws -> String {
        guard (200..<300).contains(status) else {
            throw EditError("Model returned HTTP \(status). Check the model, credentials or input length.")
        }
        struct Completion: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let finish_reason: String
                let message: Message
            }
            let choices: [Choice]
        }
        guard let choice = try JSONDecoder().decode(Completion.self, from: data).choices.first,
              choice.finish_reason == "stop" else {
            throw EditError("No complete edit was returned. Try a shorter draft.")
        }
        let text = choice.message.content
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EditError("Model returned an empty edit.")
        }
        return text
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
