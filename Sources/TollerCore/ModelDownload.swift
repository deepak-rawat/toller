import Foundation

public struct ModelDownload {
    public static let defaultURL = "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf"
    public let source: URL
    public let destination: URL

    public init(_ address: String, directory: URL) throws {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.fragment == nil,
              !url.hasDirectoryPath, url.pathExtension.lowercased() == "gguf",
              !url.lastPathComponent.contains("/") else {
            throw EditError("Enter a direct HTTPS link to a .gguf file.")
        }
        source = url
        destination = directory.appendingPathComponent(url.lastPathComponent)
    }

    public func run() async throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: destination.path) else {
            throw EditError("This file already exists in Models. Use Choose to select it.")
        }
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let (file, response) = try await URLSession.shared.download(from: source)
        defer {
            if files.fileExists(atPath: file.path) {
                do { try files.removeItem(at: file) }
                catch { NSLog("Could not remove temporary model: %@", error.localizedDescription) }
            }
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme?.lowercased() == "https" else {
            throw EditError("Model download failed. Check the HTTPS link.")
        }
        try Self.validate(file)
        try Task.checkCancellation()
        try files.moveItem(at: file, to: destination)
    }

    public static func validate(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        let header = try handle.read(upToCount: 24)
        try handle.close()
        guard let header, header.count == 24, header.starts(with: "GGUF".utf8) else {
            throw EditError("The download is not a GGUF model. Check the link.")
        }
    }
}
