import TollerCore

func checkEditSession() {
    var session = EditSession(original: "hi how are you", suggestion: "Hi, how are you?")
    session.revise("How are you?")
    session.revise("How are you doing?")
    session.undo()
    precondition(session.current == "How are you?" && session.canRedo)
    session.revise(session.current)
    session.redo()
    precondition(session.current == "How are you doing?")
    session.undo()
    session.revise("How's it going?")
    precondition(!session.canRedo && session.original == "hi how are you")
    session.undo()
    session.undo()
    precondition(!session.canUndo && session.current == "Hi, how are you?")
}
