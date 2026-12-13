import AppKit
import CatsCore

@MainActor
final class CatsTouchBarController: NSObject, NSTouchBarDelegate {
    private static let pawID = NSTouchBarItem.Identifier("local.touchbarcats.paw")
    private static let catsID = NSTouchBarItem.Identifier("local.touchbarcats.cats")

    private let view: CatsView
    private let touchBar = NSTouchBar()
    private var pawItem: NSCustomTouchBarItem?
    private var animTimer: Timer?
    private var watchdog: Timer?
    private var lastTick = Date()
    private var observers: [NSObjectProtocol] = []
    /// Set once isVisible has reported true since the last show; until then we never pause
    /// (guards against isVisible being unreliable for system-modal bars).
    private var seenVisible = false

    private var isShutDown = false
    private(set) var isShown = false
    var onChange: ((Bool) -> Void)?

    init(sprites: [CatID: CatSprites], fightCloud: SpriteAnimation?) {
        view = CatsView(sprites: sprites, fightCloud: fightCloud)
        super.init()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [Self.catsID]

        guard TouchBarBridge.isAvailable else { return }
        let paw = NSCustomTouchBarItem(identifier: Self.pawID)
        paw.view = NSButton(title: "🐾", target: self, action: #selector(pawTapped))
        pawItem = paw
        TouchBarBridge.setShowsCloseBox(false)
        TouchBarBridge.addSystemTrayItem(paw)
        TouchBarBridge.setControlStripPresence(Self.pawID, true)

        observe(NSWorkspace.didWakeNotification, reason: "wake")
        observe(NSWorkspace.sessionDidBecomeActiveNotification, reason: "session active")
    }

    private func observe(_ name: Notification.Name, reason: String) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.representAfter(reason) }
        })
    }

    /// Re-present now and once more after 1.5 s (the system may not be ready right at wake).
    private func representAfter(_ reason: String) {
        guard isShown else { return }
        TouchBarBridge.log("\(reason): re-presenting (isVisible=\(touchBar.isVisible))")
        TouchBarBridge.present(touchBar, trayIdentifier: Self.pawID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isShown else { return }
                TouchBarBridge.log("\(reason)+1.5s: re-presenting (isVisible=\(self.touchBar.isVisible))")
                TouchBarBridge.present(self.touchBar, trayIdentifier: Self.pawID)
            }
        }
    }

    /// Idempotent cleanup for quit: stop timers, dismiss the bar, remove the paw from the Control Strip.
    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        stopAnimation()
        watchdog?.invalidate()
        watchdog = nil
        for o in observers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        observers.removeAll()
        guard TouchBarBridge.isAvailable else { return }
        TouchBarBridge.dismiss(touchBar)
        isShown = false
        TouchBarBridge.setControlStripPresence(Self.pawID, false)
        if let paw = pawItem { TouchBarBridge.removeSystemTrayItem(paw) }
        TouchBarBridge.log("shutdown dismissed bar, removed paw")
    }

    @objc private func pawTapped() {
        let visible = touchBar.isVisible
        TouchBarBridge.log("paw tap: isShown=\(isShown) isVisible=\(visible) seenVisible=\(seenVisible)")
        if isShown && !visible && seenVisible {
            // Bar was taken over by someone else: bring the cats back instead of hiding.
            TouchBarBridge.present(touchBar, trayIdentifier: Self.pawID)
        } else {
            toggle()
        }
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
            seenVisible = false
            startAnimation()
            let w = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkVisibility() }
            }
            w.tolerance = 0.2
            RunLoop.main.add(w, forMode: .common)
            watchdog = w
            onChange?(true)
        }
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        stopAnimation()
        watchdog?.invalidate()
        watchdog = nil
        TouchBarBridge.minimize(touchBar)
        onChange?(false)
    }

    func toggle() { if isShown { hide() } else { show() } }

    private func startAnimation() {
        guard animTimer == nil else { return }
        lastTick = Date()
        let t = Timer(timeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.005
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func stopAnimation() {
        animTimer?.invalidate()
        animTimer = nil
    }

    /// Once a second: stop animating while the bar is not on screen, resume when it is back.
    private func checkVisibility() {
        guard isShown else { return }
        let visible = touchBar.isVisible
        if visible { seenVisible = true }
        if visible || !seenVisible {
            if animTimer == nil { TouchBarBridge.log("bar visible again, resuming animation"); startAnimation() }
        } else if animTimer != nil {
            TouchBarBridge.log("bar not visible, pausing animation")
            stopAnimation()
        }
    }

    private func tick() {
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        lastTick = now
        view.advance(dt: dt)
    }
}
