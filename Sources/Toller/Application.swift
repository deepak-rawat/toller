import AppKit
import Carbon
import TollerCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var item: NSStatusItem!
    private let panel = NSPopover()
    private let workspace = Workspace()
    private var shortcut: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var shortcutAvailable = false
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Accessory apps have no default Edit menu to route Command-V into the paste editor.
        let mainMenu = NSMenu()
        let edit = NSMenu(title: "Edit")
        for (title, selector, key) in [("Cut", #selector(NSText.cut(_:)), "x"),
                                       ("Copy", #selector(NSText.copy(_:)), "c"),
                                       ("Paste", #selector(NSText.paste(_:)), "v"),
                                       ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: selector, keyEquivalent: key)
        }
        let editItem = NSMenuItem()
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let icon = NSImage(named: "TollerMenu") {
            icon.isTemplate = true
            item.button?.image = icon
        } else {
            item.button?.title = "Toller"
        }
        item.button?.setAccessibilityLabel("Toller")
        item.button?.toolTip = "Toller — Polish a draft. Right-click for Settings."
        item.button?.target = self
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.action = #selector(click)
        panel.behavior = .transient
        panel.delegate = self
        panel.animates = false
        panel.contentViewController = NSHostingController(rootView: EditPanel(state: workspace, close: { [weak self] in self?.close() }))
        registerShortcut()
        offerModelDownload()
    }

    private func offerModelDownload() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "modelSetupOffered") else { return }
        defaults.set(true, forKey: "modelSetupOffered")
        let form = SettingsForm()
        guard !form.preferences.remote, !FileManager.default.isReadableFile(atPath: form.modelPath),
              form.preferences.downloadURL == ModelDownload.defaultURL else { return }
        let alert = NSAlert()
        alert.messageText = "Download the local model?"
        alert.informativeText = "Toller can download Qwen2.5-1.5B-Instruct (1.12 GB) from Hugging Face to ~/Models. Your drafts stay on this Mac. Use Settings to change the URL or choose an existing model."
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Settings…")
        alert.addButton(withTitle: "Not Now").keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        let choice = alert.runModal()
        guard choice == .alertFirstButtonReturn || choice == .alertSecondButtonReturn else { return }
        form.tab = .provider
        showSettings(form)
        if choice == .alertFirstButtonReturn { form.downloadModel() }
    }

    @objc private func click() {
        guard let button = item.button else { return }
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true else {
            showPanel(automaticallyReplace: false)
            return
        }
        close()
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        if !shortcutAvailable { menu.addItem(withTitle: "Shortcut unavailable; use the Toller menu", action: nil, keyEquivalent: "") }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Toller", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 4), in: button)
    }

    @objc private func settings() {
        showSettings(SettingsForm())
    }

    private func showSettings(_ form: SettingsForm) {
        if settingsWindow?.isVisible != true {
            let view = SettingsPanel(form: form) { [weak self] in self?.settingsWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "Toller Settings"
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func hotkey() {
        showPanel(automaticallyReplace: true)
    }

    private func showPanel(automaticallyReplace: Bool) {
        guard let button = item.button else { return }
        if panel.isShown { close(); return }
        if automaticallyReplace {
            workspace.begin(replaceAndClose: { [weak self] in self?.close() })
        } else {
            workspace.begin()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
    }

    private func close() {
        panel.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) { workspace.reset() }

    private func registerShortcut() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.hotkey() }
            return noErr
        }, 1, &type, nil, &handler)
        guard installed == noErr else { return }
        shortcutAvailable = RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey),
            EventHotKeyID(signature: 0x4C525048, id: 1), GetApplicationEventTarget(), 0, &shortcut) == noErr
    }

    func applicationWillTerminate(_ notification: Notification) {
        workspace.cancel()
        if let shortcut { UnregisterEventHotKey(shortcut) }
        if let handler { RemoveEventHandler(handler) }
    }
}

@main
enum Application {
    @MainActor static func main() {
        let lifecycle = CommandLine.arguments.contains("--check-model-lifecycle")
        if lifecycle || CommandLine.arguments.contains("--check-model") {
            Task { @MainActor in
                let local = LocalEngine()
                do {
                    let result = try await local.polish("She have sent the email yesterday.")
                    print(result)
                    print(try await local.polish("Hi how are you"))
                    print(try await local.polish("hi how are you"))
                    if lifecycle {
                        do {
                            _ = try await local.polish("She have sent the email yesterday.", maxOutput: 1)
                            throw EditError("Output limit incorrectly accepted a partial edit.")
                        } catch let error as EditError where error.errorDescription == "No complete edit was returned. Try a shorter draft." {}
                        let job = Task {
                            try await local.polish(String(repeating: "She have a letter. ", count: 150))
                        }
                        try await Task.sleep(nanoseconds: 100_000_000)
                        job.cancel()
                        do {
                            _ = try await job.value
                            throw EditError("Cancelled generation returned a result.")
                        } catch is CancellationError {}
                        guard await local.hasLoadedModel else { throw EditError("Model was not retained for reuse.") }
                        try await Task.sleep(nanoseconds: 61_000_000_000)
                        guard await !local.hasLoadedModel else { throw EditError("Idle model was not released.") }
                        print("Output limit, cancellation and idle unload checks passed.")
                    }
                    await local.unload()
                    exit(EXIT_SUCCESS)
                } catch {
                    fputs("\(error.localizedDescription)\n", stderr)
                    await local.unload()
                    exit(EXIT_FAILURE)
                }
            }
            RunLoop.main.run()
            return
        }
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
