public struct EditSession {
    public let original: String
    private var versions: [String]
    private var index = 0

    public init(original: String, suggestion: String) {
        self.original = original
        versions = [suggestion]
    }

    public var current: String { versions[index] }
    public var canUndo: Bool { index > 0 }
    public var canRedo: Bool { index + 1 < versions.count }

    public mutating func revise(_ text: String) {
        guard text != current else { return }
        versions.replaceSubrange((index + 1)..., with: [text])
        index += 1
    }

    public mutating func undo() { if canUndo { index -= 1 } }
    public mutating func redo() { if canRedo { index += 1 } }
}
