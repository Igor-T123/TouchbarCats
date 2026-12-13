import Foundation
import CatsCore

// Fixture lookup: derived from #filePath (Sources/CatsCoreChecks/main.swift -> package root),
// so it works from any current directory. Falls back to ./Tests/fixtures when that file is absent
// (e.g. relocated build), which is correct for `swift run` from the repo root.
func fixtureURL(_ name: String) -> URL {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let u = root.appendingPathComponent("Tests/fixtures/\(name)")
    if FileManager.default.fileExists(atPath: u.path) { return u }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Tests/fixtures/\(name)")
}

var failures = 0
func check(_ name: String, _ cond: Bool) {
    if cond { print("PASS \(name)") } else { print("FAIL \(name)"); failures += 1 }
}

let widths: [CatID: Double] = [.ginger: 40, .calico: 46]
func makeWorld(width: Double = 1000, seed: UInt64 = 42) -> CatWorld {
    CatWorld(width: width, catWidths: widths, seed: seed)
}
let dt = 1.0 / 30

func checkLoadFixture() {
    do {
        let sheet = try SpriteSheet.load(from: fixtureURL("mini.json"))
        var ok = sheet.count == 2 && sheet[.ginger] != nil && sheet[.calico] != nil
        for (_, cat) in sheet {
            ok = ok && cat.animations.count == 5
            for action in CatAction.allCases {
                guard let a = cat.animations[action] else { ok = false; continue }
                for f in a.frames { ok = ok && f.pixels.count == f.width * f.height }
            }
        }
        let f0 = sheet[.ginger]?.animations[.sit]?.frames.first
        ok = ok && f0?.pixels[1] == .some(nil) && f0?.pixels[0] == .some(0xE58A2EFF)
        check("checkLoadFixture", ok)
    } catch { print("error: \(error)"); check("checkLoadFixture", false) }
}

func checkLoadRejectsRagged() {
    let json = """
    {"cats":{"ginger":{"palette":{"a":"#E58A2E"},"animations":{
    "sit":{"fps":2,"frames":[["aa","a"]]},"walk":{"fps":2,"frames":[["aa","aa"]]},
    "run":{"fps":2,"frames":[["aa","aa"]]},"groom":{"fps":2,"frames":[["aa","aa"]]},
    "sleep":{"fps":2,"frames":[["aa","aa"]]}}}}}
    """
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ragged-\(UUID().uuidString).json")
    try? json.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    var threw = false
    do { _ = try SpriteSheet.load(from: url) } catch { threw = true }
    check("checkLoadRejectsRagged", threw)
}

func checkCatsStayInBounds() {
    let w = makeWorld()
    var ok = true
    for _ in 0..<Int(20 * 60 * 30) {
        w.step(dt: dt)
        for c in w.cats {
            let maxX = w.width - widths[c.id]!
            if c.x < 0 || c.x > maxX || c.jumpHeight < 0 { ok = false }
        }
    }
    check("checkCatsStayInBounds", ok)
}

func checkChaseHappens() {
    let w = makeWorld()
    var seen = false, bothRun = true
    for _ in 0..<(70 * 30) {
        w.step(dt: dt)
        if w.isChasing {
            seen = true
            if !w.cats.allSatisfy({ $0.action == .run }) { bothRun = false }
        }
    }
    check("checkChaseHappens", seen && bothRun)
}

func checkChaseGap() {
    let w = makeWorld()
    var t = 0.0, was = false, lastEnd: Double? = nil
    var ok = true, timerStarts = 0
    for _ in 0..<(30 * 60 * 30) {
        w.step(dt: dt); t += dt
        if w.isChasing && !was {
            if w.lastChaseReason == "timer" {
                timerStarts += 1
                if let e = lastEnd, t - e < 20 - 1e-6 { ok = false }
            }
        }
        if !w.isChasing && was { lastEnd = t }
        was = w.isChasing
    }
    check("checkChaseGap", ok && timerStarts > 5)
}

func checkSleepTogether() {
    let w = makeWorld()
    var ok = false
    for _ in 0..<(10 * 60 * 30) {
        w.step(dt: dt)
        if w.isSleepingTogether {
            let g = w.cats[0], c = w.cats[1]
            let gap = max(c.x - (g.x + widths[.ginger]!), g.x - (c.x + widths[.calico]!))
            if g.action == .sleep && c.action == .sleep && gap <= 4 { ok = true; break }
        }
    }
    check("checkSleepTogether", ok)
}

func checkTap() {
    let w = makeWorld()
    let g = w.cats[0]
    let hit = w.tap(atX: g.x + 20)
    var ok = hit == .ginger
    var peak = 0.0
    for _ in 0..<20 { w.step(dt: 0.01); peak = max(peak, w.cats[0].jumpHeight) }   // 0.2 s
    ok = ok && w.cats[0].jumpHeight > 0 && w.cats[0].bubbleRemaining > 0
    for _ in 0..<40 { w.step(dt: 0.01); peak = max(peak, w.cats[0].jumpHeight) }   // 0.6 s total
    ok = ok && w.cats[0].jumpHeight == 0 && abs(peak - 8) <= 0.5
    // far from any cat
    let w2 = makeWorld()
    let miss = w2.tap(atX: w2.cats.map { $0.x }.max()! + 200)
    ok = ok && miss == nil
    check("checkTap", ok)
}

func checkResizeClampsCats() {
    let w = makeWorld()
    // run until cats have wandered, then force far right via a wide world
    for _ in 0..<(30 * 30) { w.step(dt: dt) }
    w.resize(width: 300)
    var ok = w.width == 300
    for c in w.cats { ok = ok && c.x >= 0 && c.x <= 300 - widths[c.id]! }
    for _ in 0..<(60 * 30) {
        w.step(dt: dt)
        for c in w.cats { ok = ok && c.x >= 0 && c.x <= 300 - widths[c.id]! }
    }
    check("checkResizeClampsCats", ok)
}

func checkLargeDtIsClamped() {
    var ok = true
    for seed in [42, 7, 99] as [UInt64] {
        let w = makeWorld(seed: seed)
        for _ in 0..<(100 * 30) { w.step(dt: dt) }
        let before = w.cats.map { $0.x }
        w.step(dt: 30)
        for (i, c) in w.cats.enumerated() where abs(c.x - before[i]) > 11 + 1e-9 { ok = false }
    }
    check("checkLargeDtIsClamped", ok)
}

func checkNoIdleOverlap() {
    var ok = true
    for seed in 1...5 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var run = 0.0
        for _ in 0..<(30 * 60 * 30) {
            w.step(dt: dt)
            let still = { (a: CatAction) in a == .sit || a == .groom || a == .sleep }
            let g = w.cats[0], c = w.cats[1]
            if still(g.action) && still(c.action) && !w.isSleepingTogether
                && g.x < c.x + widths[.calico]! && c.x < g.x + widths[.ginger]! {
                run += dt
                if run > 1.5 { ok = false }
            } else { run = 0 }
        }
    }
    check("checkNoIdleOverlap", ok)
}

func checkResizeSameWidthKeepsMode() {
    let w = makeWorld()
    var ok = false
    for _ in 0..<(10 * 60 * 30) {
        w.step(dt: dt)
        if w.isSleepingTogether {
            w.resize(width: 1000)
            w.resize(width: 1000.2)
            ok = w.isSleepingTogether
            break
        }
    }
    check("checkResizeSameWidthKeepsMode", ok)
}

func checkPokeSwapAndSleepDuration() {
    var reasons = Set<String>()
    var durOK = true, gapOK = true, episodes = 0
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var was = false, dur = 0.0
        for _ in 0..<(30 * 60 * 30) {
            w.step(dt: dt)
            if w.isChasing { reasons.insert(w.lastChaseReason) }
            if w.isSleepingTogether {
                dur += dt
                let g = w.cats[0], c = w.cats[1]
                let gap = max(c.x - (g.x + widths[.ginger]!), g.x - (c.x + widths[.calico]!))
                if g.action != .sleep || c.action != .sleep || gap < -1e-9 || gap > 4 { gapOK = false }
            } else if was {
                episodes += 1
                if dur < 15 - dt || dur > 40 + dt { durOK = false }
                dur = 0
            }
            if !w.isSleepingTogether { dur = 0 }
            was = w.isSleepingTogether
        }
    }
    check("checkPokeAndSwapOccur", reasons.contains("poke") && reasons.contains("swap"))
    check("checkSleepTogetherDuration", durOK && gapOK && episodes > 0)
}

checkLoadFixture()
checkLoadRejectsRagged()
checkCatsStayInBounds()
checkChaseHappens()
checkChaseGap()
checkSleepTogether()
checkTap()
checkResizeClampsCats()
checkLargeDtIsClamped()
checkNoIdleOverlap()
checkResizeSameWidthKeepsMode()
checkPokeSwapAndSleepDuration()
exit(failures == 0 ? 0 : 1)
