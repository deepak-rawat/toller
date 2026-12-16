import AppKit
import ApplicationServices
import TollerCore

struct Field {
    let element: AXUIElement
    let owner: NSRunningApplication
    let text: String

    static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    static func capture() throws -> Field {
        guard AXIsProcessTrusted() else {
            throw EditError("Allow Accessibility access for Toller in System Settings to capture fields, or paste your text below.")
        }
        guard let owner = NSWorkspace.shared.frontmostApplication,
              owner.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            throw EditError("Focus a draft in another app before clicking Toller, or paste text below.")
        }
        let app = AXUIElementCreateApplication(owner.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)
        guard let value = attribute(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw EditError("No focused editor was found. Paste text below instead.")
        }
        let element = unsafeBitCast(value, to: AXUIElement.self)
        let role = attribute(element, kAXRoleAttribute) as? String
        guard role == kAXTextFieldRole || role == kAXTextAreaRole,
              attribute(element, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else {
            throw EditError("This is not a supported plain text field. Passwords are excluded.")
        }
        var writable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &writable) == .success,
              writable.boolValue, let text = attribute(element, kAXValueAttribute) as? String else {
            throw EditError("This editor does not support whole-field replacement. Paste text below instead.")
        }
        try Editor.validate(text)
        return Field(element: element, owner: owner, text: text)
    }

    var unchanged: Bool {
        guard !owner.isTerminated, let current = Self.attribute(element, kAXValueAttribute) as? String else { return false }
        return current.utf8.elementsEqual(text.utf8)
    }

    func replace(with edit: String) throws {
        guard unchanged else {
            throw EditError("The original field changed or closed. Nothing was written. Capture again or copy the preview.")
        }
        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, edit as CFString) == .success else {
            throw EditError("The editor rejected replacement. Copy the preview instead.")
        }
        guard Self.attribute(element, kAXValueAttribute) as? String == edit else {
            throw EditError("The editor did not confirm the change. Check the original before pasting.")
        }
    }
}
