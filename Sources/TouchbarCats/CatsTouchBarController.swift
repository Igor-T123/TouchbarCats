import AppKit
import CatsCore

@MainActor
final class CatsTouchBarController: NSObject, NSTouchBarDelegate {
    private static let pawID = NSTouchBarItem.Identifier("local.touchbarcats.paw")
    private static let catsID = NSTouchBarItem.Identifier("local.touchbarcats.cats")
    private static let pairDefaultsKey = "selectedPetPair"

    private let view: CatsView
    private let touchBar = NSTouchBar()
    private var pawItem: NSCustomTouchBarItem?
    private var animTimer: Timer?
    private var watchdog: Timer?
    private var lastTick: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var observers: [NSObjectProtocol] = []
    /// Set once isVisible has reported true since the last show/re-present; until then we never pause
    /// (guards against isVisible being unreliable for system-modal bars).
    private var seenVisible = false

    private var isShutDown = false
    private(set) var isShown = false
    let availablePairs: [PetPair]
    private(set) var currentPair: PetPair
    var onChange: ((Bool) -> Void)?

    /// True when the bar is shown and not known to be covered by another Touch Bar.
    var isEffectivelyShown: Bool {
        isShown && (!seenVisible || touchBar.isVisible)
    }

    init(loaded: LoadedSprites) {
        let pairs = loaded.availablePairs()
        self.availablePairs = pairs.isEmpty ? [.cats] : pairs
        let savedRaw = UserDefaults.standard.string(forKey: Self.pairDefaultsKey)
        let savedPair = savedRaw.flatMap(PetPair.init(rawValue:))
        let initial: PetPair
        if let savedPair, self.availablePairs.contains(savedPair) {
            initial = savedPair
        } else {
            initial = self.availablePairs[0]
        }
        self.currentPair = initial
        self.view = CatsView(loaded: loaded, initialPair: initial)
        super.init()
        view.onInteraction = { [weak self] in self?.handleUserInteraction() }

        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [Self.catsID]

        guard TouchBarBridge.isAvailable else { return }
        let paw = NSCustomTouchBarItem(identifier: Self.pawID)
        paw.view = NSButton(title: "🐾", target: self, action: #selector(pawTapped))
        pawItem = paw
        TouchBarBridge.setShowsCloseBox(false)
        TouchBarBridge.addSystemTrayItem(paw)
        TouchBarBridge.setControlStripPresence(Self.pawID, true)

        observeWake(NSWorkspace.didWakeNotification, reason: "wake")
        observeWake(NSWorkspace.screensDidWakeNotification, reason: "screen wake")
        observeWake(NSWorkspace.sessionDidBecomeActiveNotification, reason: "session active")
        observeSleep(NSWorkspace.willSleepNotification, reason: "will sleep")
        observeSleep(NSWorkspace.screensDidSleepNotification, reason: "screen sleep")
        observeSleep(NSWorkspace.sessionDidResignActiveNotification, reason: "session resign")
    }

    private func observeWake(_ name: Notification.Name, reason: String) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.representAfter(reason) }
        })
    }

    private func observeSleep(_ name: Notification.Name, reason: String) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pauseForSystem(reason) }
        })
    }

    private func pauseForSystem(_ reason: String) {
        guard isShown, !isShutDown else { return }
        TouchBarBridge.log("\(reason): pausing animation")
        stopAnimation()
    }

    /// Re-present now and once more after 1.5 s (the system may not be ready right at wake).
    private func representAfter(_ reason: String) {
        guard isShown, !isShutDown else { return }
        TouchBarBridge.log("\(reason): re-presenting (isVisible=\(touchBar.isVisible))")
        seenVisible = false
        TouchBarBridge.present(touchBar, trayIdentifier: Self.pawID)
        startAnimation()
        onChange?(isEffectivelyShown)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isShown, !self.isShutDown else { return }
                TouchBarBridge.log("\(reason)+1.5s: re-presenting (isVisible=\(self.touchBar.isVisible))")
                self.seenVisible = false
                TouchBarBridge.present(self.touchBar, trayIdentifier: Self.pawID)
                self.startAnimation()
                self.onChange?(self.isEffectivelyShown)
            }
        }
    }

    private func handleUserInteraction() {
        guard isShown, !isShutDown else { return }
        if animTimer == nil {
            TouchBarBridge.log("touch interaction resumed animation")
            seenVisible = false
            startAnimation()
        }
    }

    /// Switches the active pet pair (e.g. cats vs Haczi & Koralinka) and saves the preference.
    func selectPair(_ pair: PetPair) {
        guard availablePairs.contains(pair), pair != currentPair else { return }
        currentPair = pair
        UserDefaults.standard.set(pair.rawValue, forKey: Self.pairDefaultsKey)
        view.setPair(pair)
        if isShown && !isEffectivelyShown {
            reclaim()
        } else {
            onChange?(isEffectivelyShown)
        }
        TouchBarBridge.log("switched pair to \(pair.rawValue)")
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

    private func reclaim() {
        guard !isShutDown, TouchBarBridge.isAvailable else { return }
        seenVisible = false
        TouchBarBridge.present(touchBar, trayIdentifier: Self.pawID)
        startAnimation()
        onChange?(isEffectivelyShown)
    }

    @objc private func pawTapped() {
        let visible = touchBar.isVisible
        TouchBarBridge.log("paw tap: isShown=\(isShown) isVisible=\(visible) seenVisible=\(seenVisible)")
        toggle()
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == Self.catsID else { return nil }
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = view
        return item
    }

    func show() {
        guard !isShutDown, TouchBarBridge.isAvailable else { return }
        seenVisible = false
        TouchBarBridge.present(touchBar, trayIdentifier: Self.pawID)
        if !isShown {
            isShown = true
            startAnimation()
            let w = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkVisibility() }
            }
            w.tolerance = 0.2
            RunLoop.main.add(w, forMode: .common)
            watchdog = w
        } else {
            startAnimation()
        }
        onChange?(true)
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

    /// Consistent behavior for both the Control Strip paw and the menu bar item:
    /// if another app took over the Touch Bar, bring our pets back in one click; otherwise toggle.
    func toggle() {
        if isShown && seenVisible && !touchBar.isVisible {
            reclaim()
        } else if isShown {
            hide()
        } else {
            show()
        }
    }

    private func startAnimation() {
        guard animTimer == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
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
            if animTimer == nil {
                TouchBarBridge.log("bar visible again, resuming animation")
                startAnimation()
                onChange?(true)
            }
        } else if animTimer != nil {
            TouchBarBridge.log("bar not visible, pausing animation")
            stopAnimation()
            onChange?(false)
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastTick
        lastTick = now
        view.advance(dt: dt)
    }
}
