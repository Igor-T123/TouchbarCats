import AppKit
import ObjectiveC
import os

/// Dynamic bridge to the private DFRFoundation / system-modal Touch Bar API.
/// Nothing is linked; every call is guarded so a missing symbol or selector only logs.
enum TouchBarBridge {
    private static let dfrPath = "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation"

    private typealias SetPresenceFn = @convention(c) (NSString, Bool) -> Void
    private typealias ShowsCloseBoxFn = @convention(c) (Bool) -> Void
    private typealias PresentPlacementFn = @convention(c) (AnyObject, Selector, NSTouchBar, Int64, NSString) -> Void
    private typealias PresentFn = @convention(c) (AnyObject, Selector, NSTouchBar, NSString) -> Void

    private static let selAddTray = NSSelectorFromString("addSystemTrayItem:")
    private static let selPresentPlacement = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    private static let selPresent = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
    private static let selRemoveTray = NSSelectorFromString("removeSystemTrayItem:")
    private static let selDismiss = NSSelectorFromString("dismissSystemModalTouchBar:")
    private static let selMinimize = NSSelectorFromString("minimizeSystemModalTouchBar:")

    private static let logger = Logger(subsystem: "local.touchbarcats.app", category: "bridge")

    /// NSLog redacts dynamic strings as <private> in the unified log, so also log through os.Logger (public).
    static func log(_ s: String) {
        NSLog("TouchbarCats: %@", s)
        logger.notice("TouchbarCats: \(s, privacy: .public)")
    }

    private static func classResponds(_ cls: AnyClass, _ sel: Selector) -> Bool {
        (cls as AnyObject).responds(to: sel)
    }

    private static let handle: UnsafeMutableRawPointer? = {
        let h = dlopen(dfrPath, RTLD_LAZY)
        log("dlopen DFRFoundation: \(h == nil ? "FAILED" : "ok")")
        return h
    }()

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let h = handle, let p = dlsym(h, name) else {
            log("dlsym \(name): NOT FOUND")
            return nil
        }
        log("dlsym \(name): found")
        return unsafeBitCast(p, to: type)
    }

    private static let setPresenceFn = symbol("DFRElementSetControlStripPresenceForIdentifier", as: SetPresenceFn.self)
    private static let showsCloseBoxFn = symbol("DFRSystemModalShowsCloseBoxWhenFrontMost", as: ShowsCloseBoxFn.self)

    static let isAvailable: Bool = {
        if ProcessInfo.processInfo.environment["TOUCHBARCATS_DISABLE_PRIVATE_API"] == "1" {
            log("private API disabled by TOUCHBARCATS_DISABLE_PRIVATE_API=1")
            return false
        }
        guard handle != nil else { return false }
        let hasPresent = classResponds(NSTouchBar.self, selPresentPlacement) || classResponds(NSTouchBar.self, selPresent)
        log("NSTouchBar responds presentSystemModalTouchBar:placement:...: \(classResponds(NSTouchBar.self, selPresentPlacement)); fallback variant: \(classResponds(NSTouchBar.self, selPresent))")
        let hasTray = classResponds(NSTouchBarItem.self, selAddTray)
        log("NSTouchBarItem responds addSystemTrayItem: \(hasTray)")
        let ok = hasPresent && hasTray
        log("isAvailable = \(ok)")
        return ok
    }()

    static var hasControlStripSymbol: Bool { setPresenceFn != nil }

    static func setShowsCloseBox(_ show: Bool) {
        guard isAvailable, let fn = showsCloseBoxFn else { return }
        fn(show)
        log("DFRSystemModalShowsCloseBoxWhenFrontMost(\(show)) called")
    }

    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ present: Bool) {
        guard isAvailable, let fn = setPresenceFn else {
            log("setControlStripPresence skipped (unavailable)")
            return
        }
        fn(id.rawValue as NSString, present)
        log("DFRElementSetControlStripPresenceForIdentifier(\(id.rawValue), \(present)) called")
    }

    static func addSystemTrayItem(_ item: NSTouchBarItem) {
        guard isAvailable, classResponds(NSTouchBarItem.self, selAddTray) else { return }
        _ = (NSTouchBarItem.self as AnyObject).perform(selAddTray, with: item)
        log("addSystemTrayItem: called for \(item.identifier.rawValue)")
    }

    static func removeSystemTrayItem(_ item: NSTouchBarItem) {
        guard isAvailable, classResponds(NSTouchBarItem.self, selRemoveTray) else {
            log("removeSystemTrayItem skipped (selector missing or unavailable)")
            return
        }
        _ = (NSTouchBarItem.self as AnyObject).perform(selRemoveTray, with: item)
        log("removeSystemTrayItem: called for \(item.identifier.rawValue)")
    }

    static func present(_ bar: NSTouchBar, trayIdentifier: NSTouchBarItem.Identifier) {
        guard isAvailable else { return }
        let cls: AnyClass = object_getClass(NSTouchBar.self) ?? NSTouchBar.self   // metaclass for class methods
        if classResponds(NSTouchBar.self, selPresentPlacement) {
            let imp = class_getMethodImplementation(cls, selPresentPlacement)
            let fn = unsafeBitCast(imp, to: PresentPlacementFn.self)
            fn(NSTouchBar.self, selPresentPlacement, bar, 0, trayIdentifier.rawValue as NSString)
            log("presented via placement:0 variant")
        } else if classResponds(NSTouchBar.self, selPresent) {
            let imp = class_getMethodImplementation(cls, selPresent)
            let fn = unsafeBitCast(imp, to: PresentFn.self)
            fn(NSTouchBar.self, selPresent, bar, trayIdentifier.rawValue as NSString)
            log("presented via fallback variant")
        } else {
            log("present: no presentSystemModalTouchBar selector responds")
        }
    }

    static func minimize(_ bar: NSTouchBar) {
        guard isAvailable, classResponds(NSTouchBar.self, selMinimize) else {
            log("minimize skipped (selector missing or unavailable)")
            return
        }
        _ = (NSTouchBar.self as AnyObject).perform(selMinimize, with: bar)
        log("minimizeSystemModalTouchBar: called")
    }

    static func dismiss(_ bar: NSTouchBar) {
        guard isAvailable, classResponds(NSTouchBar.self, selDismiss) else {
            log("dismiss skipped (selector missing or unavailable)")
            return
        }
        _ = (NSTouchBar.self as AnyObject).perform(selDismiss, with: bar)
        log("dismissSystemModalTouchBar: called")
    }
}
