import AppKit
import CatsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: CatsTouchBarController?
    private var statusMenu: StatusMenu?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Avoid two instances fighting over the same Control Strip item.
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                TouchBarBridge.log("another instance is already running; exiting")
                NSApp.terminate(nil)
                return
            }
        }

        // SIGTERM (pkill) and SIGINT (Ctrl+C) go through normal terminate so cleanup runs.
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }

        var problem: String?
        var loaded: LoadedSprites?
        do {
            loaded = try SpriteSheet.loadAll(from: Self.spritesURL())
        } catch {
            TouchBarBridge.log("sprite load failed: \(error)")
            problem = "Błąd wczytywania sprite'ów: \(error)"
        }
        if problem == nil, !TouchBarBridge.isAvailable {
            problem = "Touch Bar niedostępny"
        }
        if let loaded, TouchBarBridge.isAvailable {
            let c = CatsTouchBarController(loaded: loaded)
            controller = c
            var notes: [String] = []
            if !TouchBarBridge.hasControlStripSymbol {
                notes.append("Brak ikony łapki na Touch Barze — użyj menu 🐾")
            }
            statusMenu = StatusMenu(controller: c, problem: problem, notes: notes)
            c.onChange = { [weak self] _ in self?.statusMenu?.refresh() }
            c.show()
        } else {
            statusMenu = StatusMenu(controller: nil, problem: problem)
        }
        statusMenu?.refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.shutdown()
    }

    private static func spritesURL() -> URL {
        if let u = Bundle.main.url(forResource: "cats", withExtension: "json") { return u }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sprites/cats.json")
    }
}
