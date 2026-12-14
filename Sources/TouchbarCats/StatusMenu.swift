import AppKit
import CatsCore
import ServiceManagement

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem(title: "Ukryj koty", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Uruchamiaj przy logowaniu", action: nil, keyEquivalent: "")
    private var pairItems: [(PetPair, NSMenuItem)] = []
    private weak var controller: CatsTouchBarController?

    init(controller: CatsTouchBarController?, problem: String?, notes: [String] = []) {
        self.controller = controller
        super.init()
        statusItem.button?.title = "🐾"
        statusItem.button?.toolTip = "TouchbarCats"
        menu.delegate = self
        menu.autoenablesItems = false

        var disableControls = false
        if let problem {
            let p = NSMenuItem(title: problem, action: nil, keyEquivalent: "")
            p.isEnabled = false
            menu.addItem(p)
            menu.addItem(.separator())
            disableControls = true
        }
        for n in notes {
            let item = NSMenuItem(title: n, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if !notes.isEmpty && problem == nil { menu.addItem(.separator()) }

        toggleItem.target = self
        toggleItem.action = #selector(toggle)
        toggleItem.isEnabled = !disableControls
        menu.addItem(toggleItem)

        if let controller, controller.availablePairs.count > 1 {
            menu.addItem(.separator())
            for pair in controller.availablePairs {
                let item = NSMenuItem(title: pair.displayName, action: #selector(selectPair(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = pair.rawValue
                item.isEnabled = !disableControls
                menu.addItem(item)
                pairItems.append((pair, item))
            }
        }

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
        let shown = controller?.isEffectivelyShown ?? false
        switch controller?.currentPair ?? .cats {
        case .cats:
            toggleItem.title = shown ? "Ukryj koty" : "Pokaż koty"
        case .hacziKoralinka:
            toggleItem.title = shown ? "Ukryj Hacziego i Koralinkę" : "Pokaż Hacziego i Koralinkę"
        }
        for (pair, item) in pairItems {
            item.state = controller?.currentPair == pair ? .on : .off
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItem.state = .on
            loginItem.title = "Uruchamiaj przy logowaniu"
        case .requiresApproval:
            loginItem.state = .mixed
            loginItem.title = "Uruchamiaj przy logowaniu (wymaga zgody)"
        default:
            loginItem.state = .off
            loginItem.title = "Uruchamiaj przy logowaniu"
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) { refresh() }

    @objc private func toggle() { controller?.toggle(); refresh() }

    @objc private func selectPair(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let pair = PetPair(rawValue: raw) else { return }
        controller?.selectPair(pair)
        refresh()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            refresh()
            return
        }
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = "Wymagane zatwierdzenie w Ustawieniach"
                    alert.informativeText = "Zatwierdź TouchbarCats na liście „Otwieraj podczas logowania” w Ustawieniach systemowych."
                    alert.addButton(withTitle: "Otwórz Ustawienia")
                    alert.addButton(withTitle: "OK")
                    if alert.runModal() == .alertFirstButtonReturn {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
            }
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
