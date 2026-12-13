import AppKit
import CatsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: CatsTouchBarController?
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        var problem: String?
        var sprites: [CatID: CatSprites]?
        do {
            sprites = try SpriteSheet.load(from: Self.spritesURL())
        } catch {
            TouchBarBridge.log("sprite load failed: \(error)")
            problem = "Błąd wczytywania sprite'ów: \(error)"
        }
        if problem == nil, !TouchBarBridge.isAvailable {
            problem = "Touch Bar niedostępny"
        }
        if let sprites, TouchBarBridge.isAvailable {
            let c = CatsTouchBarController(sprites: sprites)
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

    private static func spritesURL() -> URL {
        if let u = Bundle.main.url(forResource: "cats", withExtension: "json") { return u }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sprites/cats.json")
    }
}
