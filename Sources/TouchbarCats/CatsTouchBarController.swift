import AppKit
import CatsCore

@MainActor
final class CatsTouchBarController: NSObject, NSTouchBarDelegate {
    private static let pawID = NSTouchBarItem.Identifier("local.touchbarcats.paw")
    private static let catsID = NSTouchBarItem.Identifier("local.touchbarcats.cats")

    private let view: CatsView
    private let touchBar = NSTouchBar()
    private var pawItem: NSCustomTouchBarItem?
    private var timer: Timer?
    private var lastTick = Date()
    private var wakeObserver: NSObjectProtocol?

    private(set) var isShown = false
    var onChange: ((Bool) -> Void)?

    init(sprites: [CatID: CatSprites]) {
        view = CatsView(sprites: sprites)
        super.init()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [Self.catsID]

        guard TouchBarBridge.isAvailable else { return }
        let paw = NSCustomTouchBarItem(identifier: Self.pawID)
        let button = NSButton(title: "🐾", target: self, action: #selector(pawTapped))
        paw.view = button
        pawItem = paw
        TouchBarBridge.setShowsCloseBox(false)
        TouchBarBridge.addSystemTrayItem(paw)
        TouchBarBridge.setControlStripPresence(Self.pawID, true)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isShown else { return }
                TouchBarBridge.log("wake, re-presenting")
                TouchBarBridge.present(self.touchBar, trayIdentifier: Self.pawID)
            }
        }
    }

    @objc private func pawTapped() {
        // Always re-present when showing; if shown, hide.
        if isShown { hide() } else { show() }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == Self.catsID else { return nil }
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = view
        return item
    }

    func show() {
        guard TouchBarBridge.isAvailable else { return }
        TouchBarBridge.present(touchBar, trayIdentifier: Self.pawID)
        if !isShown {
            isShown = true
            lastTick = Date()
            let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            onChange?(true)
        }
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        timer?.invalidate()
        timer = nil
        TouchBarBridge.minimize(touchBar)
        onChange?(false)
    }

    func toggle() { if isShown { hide() } else { show() } }

    private func tick() {
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        lastTick = now
        view.advance(dt: dt)
    }
}
