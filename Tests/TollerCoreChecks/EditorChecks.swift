import TollerCore

func checkEditor() throws {
    expectFailure { try Editor.validate(" \n ") }
    try Editor.validate(String(repeating: "a", count: 6000))
    expectFailure { try Editor.validate(String(repeating: "a", count: 6001)) }
}
