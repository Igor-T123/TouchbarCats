import AppKit
import ObjectiveC
import os

/// Dynamic bridge to the private DFRFoundation / system-modal Touch Bar API.
/// Nothing is linked; every call is guarded so a missing symbol or selector only logs.
enum TouchBarBridge {
    private static let dfrPath = "/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation"

    private typealias SetPresenceFn = @convention(c) (NSString, ObjCBool) -> Void
    private typealias ShowsCloseBoxFn = @convention(c) (ObjCBool) -> Void
    private typealias VoidObjMsgFn = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private typealias PresentPlacementFn = @convention(c) (AnyObject, Selector, NSTouchBar, Int64, NSString) -> Void
    private typealias PresentFn = @convention(c) (AnyObject, Selector, NSTouchBar, NSString) -> Void

    private static let selAddTray = NSSelectorFromString("addSystemTrayItem:")
    private static let selPresentPlacement = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    private static let selPresent = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
    private static let selRemoveTray = NSSelectorFromString("removeSystemTrayItem:")
    private static let selDismiss = NSSelectorFromString("dismissSystemModalTouchBar:")
    private static let selMinimize = NSSelectorFromString("minimizeSystemModalTouchBar:")

    private static let logger = Logger(subsystem: "local.touchbarcats.app", category: "bridge")

    static func log(_ s: String) {
        logger.notice("TouchbarCats: \(s, privacy: .public)")
    }

    private static func classResponds(_ cls: AnyClass, _ sel: Selector) -> Bool {
        (cls as AnyObject).responds(to: sel)
    }

    private static func invokeVoidClassMethod(_ cls: AnyClass, _ sel: Selector, arg: AnyObject) -> Bool {
        guard classResponds(cls, sel), let meta: AnyClass = object_getClass(cls) else { return false }
        let imp = class_getMethodImplementation(meta, sel)
        let fn = unsafeBitCast(imp, to: VoidObjMsgFn.self)
        fn(cls, sel, arg)
        return true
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
        let hasPlacement = classResponds(NSTouchBar.self, selPresentPlacement)
        let hasFallback = classResponds(NSTouchBar.self, selPresent)
        let hasPresent = hasPlacement || hasFallback
        log("NSTouchBar responds presentSystemModalTouchBar:placement:...: \(hasPlacement); fallback variant: \(hasFallback)")
        let hasTray = classResponds(NSTouchBarItem.self, selAddTray)
        log("NSTouchBarItem responds addSystemTrayItem: \(hasTray)")
        let ok = hasPresent && hasTray
        log("isAvailable = \(ok)")
        return ok
    }()

    static var hasControlStripSymbol: Bool { setPresenceFn != nil }

    static func setShowsCloseBox(_ show: Bool) {
        guard isAvailable, let fn = showsCloseBoxFn else { return }
        fn(ObjCBool(show))
        log("DFRSystemModalShowsCloseBoxWhenFrontMost(\(show)) called")
    }

    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ present: Bool) {
        guard isAvailable, let fn = setPresenceFn else {
            log("setControlStripPresence skipped (unavailable)")
            return
        }
        fn(id.rawValue as NSString, ObjCBool(present))
        log("DFRElementSetControlStripPresenceForIdentifier(\(id.rawValue), \(present)) called")
    }

    static func addSystemTrayItem(_ item: NSTouchBarItem) {
        guard isAvailable, invokeVoidClassMethod(NSTouchBarItem.self, selAddTray, arg: item) else { return }
        log("addSystemTrayItem: called for \(item.identifier.rawValue)")
    }

    static func removeSystemTrayItem(_ item: NSTouchBarItem) {
        guard isAvailable, invokeVoidClassMethod(NSTouchBarItem.self, selRemoveTray, arg: item) else {
            log("removeSystemTrayItem skipped (selector missing or unavailable)")
            return
        }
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
        guard isAvailable, invokeVoidClassMethod(NSTouchBar.self, selMinimize, arg: bar) else {
            log("minimize skipped (selector missing or unavailable)")
            return
        }
        log("minimizeSystemModalTouchBar: called")
    }

    static func dismiss(_ bar: NSTouchBar) {
        guard isAvailable, invokeVoidClassMethod(NSTouchBar.self, selDismiss, arg: bar) else {
            log("dismiss skipped (selector missing or unavailable)")
            return
        }
        log("dismissSystemModalTouchBar: called")
    }
}
