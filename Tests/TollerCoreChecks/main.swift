import Foundation
import TollerCore

func expectFailure(_ check: () throws -> Void) {
    do { try check() } catch { return }
    fatalError("Expected operation to fail")
}

func checkModelDownload() throws {
    let directory = FileManager.default.temporaryDirectory
    for url in ["http://example.org/m.gguf", "https://example.org/page", "https://example.org/m.gguf/"] {
        expectFailure { _ = try ModelDownload(url, directory: directory) }
    }
    let model = try ModelDownload("https://example.org/files/custom.gguf?download=true", directory: directory)
    precondition(model.destination == directory.appendingPathComponent("custom.gguf"))
    let file = directory.appendingPathComponent(UUID().uuidString)
    try Data("<html>Not a model download</html>".utf8).write(to: file)
    expectFailure { try ModelDownload.validate(file) }
    try Data("GGUF".utf8).write(to: file)
    expectFailure { try ModelDownload.validate(file) }
    try (Data("GGUF".utf8) + Data(repeating: 0, count: 20)).write(to: file)
    try ModelDownload.validate(file)
    try FileManager.default.removeItem(at: file)
}

try checkModelDownload()
try checkEditor()
checkPrompts()
try checkRemoteEngine()
checkEditSession()
print("TollerCore checks passed.")
