import AppKit
import ServiceManagement

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem(title: "Ukryj koty", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Uruchamiaj przy logowaniu", action: nil, keyEquivalent: "")
    private weak var controller: CatsTouchBarController?

    init(controller: CatsTouchBarController?, problem: String?, notes: [String] = []) {
        self.controller = controller
        super.init()
        statusItem.button?.title = "🐾"
        menu.delegate = self
        menu.autoenablesItems = false

        var disableToggle = false
        if let problem {
            let p = NSMenuItem(title: problem, action: nil, keyEquivalent: "")
            p.isEnabled = false
            menu.addItem(p)
            menu.addItem(.separator())
            disableToggle = true
        }
        for n in notes {
            let item = NSMenuItem(title: n, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if !notes.isEmpty && problem == nil { menu.addItem(.separator()) }
        toggleItem.target = self
        toggleItem.action = #selector(toggle)
        toggleItem.isEnabled = !disableToggle
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        loginItem.target = self
        loginItem.action = #selector(toggleLogin)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Zakończ", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        refresh()
    }

    func refresh() {
        toggleItem.title = (controller?.isShown ?? false) ? "Ukryj koty" : "Pokaż koty"
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    func menuNeedsUpdate(_ menu: NSMenu) { refresh() }

    @objc private func toggle() { controller?.toggle(); refresh() }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Nie udało się zmienić uruchamiania przy logowaniu"
            alert.informativeText = error.localizedDescription + "\n\nSpróbuj uruchomić program z folderu Programy."
            alert.runModal()
        }
        refresh()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
