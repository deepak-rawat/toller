import Foundation

public struct EditError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum Editor {
    public static func validate(_ text: String) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EditError("Enter some English text first.")
        }
        guard text.utf16.count <= 6000 else {
            throw EditError("Use at most 6,000 characters per edit.")
        }
    }
}
