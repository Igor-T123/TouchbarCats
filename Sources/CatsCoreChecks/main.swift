import Foundation
import CatsCore

func repoRoot() -> URL {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    if FileManager.default.fileExists(atPath: root.appendingPathComponent("Package.swift").path) { return root }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

func fixtureURL(_ name: String) -> URL {
    repoRoot().appendingPathComponent("Tests/fixtures/\(name)")
}

var failures = 0
func check(_ name: String, _ cond: Bool) {
    if cond { print("PASS \(name)") } else { print("FAIL \(name)"); failures += 1 }
}

let widths: [CatID: Double] = [.ginger: 40, .calico: 46, .haczi: 48, .koralinka: 38]
func makeWorld(width: Double = 1000, pair: PetPair = .cats, seed: UInt64 = 42) -> CatWorld {
    CatWorld(width: width, pair: pair, catWidths: widths, seed: seed)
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

func checkLoadRealSprites() {
    do {
        let url = repoRoot().appendingPathComponent("Sprites/cats.json")
        let loaded = try SpriteSheet.loadAll(from: url, requiredPets: PetID.allCases)
        var ok = loaded.pets.count == 4
        ok = ok && loaded.availablePairs() == [.cats, .hacziKoralinka]
        ok = ok && loaded.effects["fightCloud"] != nil && loaded.effects["fightCloudHaczi"] != nil
        ok = ok && PetID.haczi.speechText == "hau" && PetID.koralinka.speechText == "miau"
        ok = ok && PetID.ginger.speechText == "miau" && PetID.calico.speechText == "miau"
        for (_, sp) in loaded.pets {
            ok = ok && sp.width > 0 && sp.height > 0 && sp.height <= 28
            for action in CatAction.allCases {
                guard let anim = sp.animations[action], !anim.frames.isEmpty else { ok = false; continue }
                for f in anim.frames {
                    ok = ok && f.topPadding >= 0 && f.topPadding < f.height
                }
            }
        }
        check("checkLoadRealSprites", ok)
    } catch { print("error: \(error)"); check("checkLoadRealSprites", false) }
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

func checkLoadRejectsDotPaletteKey() {
    let json = """
    {"cats":{"ginger":{"palette":{".":"#E58A2E","a":"#E58A2E"},"animations":{
    "sit":{"fps":2,"frames":[["aa","aa"]]},"walk":{"fps":2,"frames":[["aa","aa"]]},
    "run":{"fps":2,"frames":[["aa","aa"]]},"groom":{"fps":2,"frames":[["aa","aa"]]},
    "sleep":{"fps":2,"frames":[["aa","aa"]]}}}}}
    """
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dotkey-\(UUID().uuidString).json")
    try? json.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    var threw = false
    do { _ = try SpriteSheet.load(from: url) } catch { threw = true }
    check("checkLoadRejectsDotPaletteKey", threw)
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

func checkHacziKoralinkaPairSimulation() {
    let w = makeWorld(width: 1085, pair: .hacziKoralinka, seed: 7)
    var ok = w.cats.map(\.id) == [.haczi, .koralinka]
    var sawChase = false, sawFight = false
    let tapHaczi = w.tap(atX: w.cats[0].x + 10)
    ok = ok && tapHaczi == .haczi && tapHaczi?.speechText == "hau"
    let tapKoralinka = w.tap(atX: w.cats[1].x + 10)
    ok = ok && tapKoralinka == .koralinka && tapKoralinka?.speechText == "miau"
    for _ in 0..<(10 * 60 * 30) {
        w.step(dt: dt)
        if w.isChasing { sawChase = true }
        if w.isFighting { sawFight = true }
        for c in w.cats {
            let maxX = w.width - widths[c.id]!
            if c.x < 0 || c.x > maxX || c.jumpHeight < 0 { ok = false }
        }
    }
    check("checkHacziKoralinkaPairSimulation", ok && sawChase && sawFight)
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
    // Double-tap mid-jump must not snap height back to 0.
    let heightBeforeDoubleTap = w.cats[0].jumpHeight
    _ = w.tap(atX: w.cats[0].x + 20)
    w.step(dt: 0.01)
    ok = ok && w.cats[0].jumpHeight > heightBeforeDoubleTap * 0.5
    for _ in 0..<40 { w.step(dt: 0.01); peak = max(peak, w.cats[0].jumpHeight) }   // past 0.6 s total
    ok = ok && w.cats[0].jumpHeight == 0 && abs(peak - 8) <= 0.5
    // Tap within forgiving slop (4 pt outside sprite edge) hits the pet.
    let slopHit = w.tap(atX: w.cats[0].x - 4)
    ok = ok && slopHit == .ginger
    // Far from any pet misses.
    let w2 = makeWorld()
    let miss = w2.tap(atX: w2.cats.map { $0.x }.max()! + 200)
    ok = ok && miss == nil
    check("checkTap", ok)
}

func checkResizeClampsCats() {
    let w = makeWorld()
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

func checkResizeAndNanEdgeCases() {
    let w = makeWorld(seed: 1)
    var ok = true
    w.step(dt: .nan)
    w.step(dt: -5)
    for c in w.cats where c.x.isNaN || c.jumpHeight.isNaN { ok = false }
    // Find a fight and shrink width mid-fight: cloud centerX must clamp immediately.
    var n = 0
    while !w.isFighting && n < 30 * 60 * 30 { w.step(dt: dt); n += 1 }
    if w.isFighting {
        w.resize(width: 200)
        if let f = w.fight {
            ok = ok && f.centerX >= w.cloudWidth / 2 - 1e-6 && f.centerX <= 200 - w.cloudWidth / 2 + 1e-6
        }
        w.resize(width: 30)
        if let f = w.fight {
            ok = ok && !f.centerX.isNaN && f.centerX >= 0 && f.centerX <= 30
        }
    } else {
        ok = false
    }
    // Resize to 0 must not produce NaN or crash.
    w.resize(width: 0)
    w.step(dt: dt)
    for c in w.cats where c.x.isNaN || c.x != 0 { ok = false }
    check("checkResizeAndNanEdgeCases", ok)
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

func checkSeparateWithoutInstantFight() {
    // Stack two idle cats by shrinking to 0 and expanding back; they should walk apart without immediately brawling.
    let w = makeWorld(width: 500, seed: 42)
    w.resize(width: 0)
    w.resize(width: 500)
    var fought = false
    for _ in 0..<60 { // 2 seconds
        w.step(dt: dt)
        if w.isFighting { fought = true }
    }
    let g = w.cats[0], c = w.cats[1]
    let separated = !(g.x < c.x + widths[.calico]! && c.x < g.x + widths[.ginger]!)
    check("checkSeparateWithoutInstantFight", !fought && separated)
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

// MARK: fight cloud checks

func overlapOf(_ a: CatState, _ b: CatState) -> Double {
    min(a.x + widths[a.id]!, b.x + widths[b.id]!) - max(a.x, b.x)
}

func checkLoadEffects() {
    var ok = false
    do {
        let fx = try SpriteSheet.loadEffects(from: fixtureURL("mini.json"))
        if let a = fx["fightCloud"] {
            ok = a.fps == 12 && a.frames.count == 4 && a.frames[0].width == 6 && a.frames[0].height == 3
                && a.frames[0].pixels.count == 18 && a.frames[0].pixels[0] == 0xD9D2C5FF
        }
    } catch { print("error: \(error)") }
    let json = """
    {"cats":{}}
    """
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("noeffects-\(UUID().uuidString).json")
    try? json.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    var threw = false
    do { _ = try SpriteSheet.loadEffects(from: url) } catch { threw = true }
    check("checkLoadEffects", ok && threw)
}

func checkFightStartsOnContact() {
    var fights = 0, ok = true
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var was = false
        for _ in 0..<(30 * 60 * 30) {
            w.step(dt: dt)
            if w.isFighting && !was {
                fights += 1
                if overlapOf(w.cats[0], w.cats[1]) < 4 - 1e-9 { ok = false }
            }
            was = w.isFighting
        }
    }
    check("checkFightStartsOnContact", ok && fights >= 1)
}

func checkFightCooldown() {
    var ok = true, checkedGaps = 0
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var t = 0.0, was = false, lastEnd: Double? = nil
        for _ in 0..<(20 * 60 * 30) {
            w.step(dt: dt); t += dt
            if w.isFighting && !was {
                if let e = lastEnd {
                    checkedGaps += 1
                    if t - e < 5.0 - dt { ok = false }
                }
            } else if !w.isFighting && was {
                lastEnd = t
            }
            was = w.isFighting
        }
    }
    check("checkFightCooldown", ok && checkedGaps >= 1)
}

func checkFightLifecycle() {
    var fights = 0, ok = true
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var was = false, dur = 0.0
        var after: Int? = nil
        var gapAtEnd = 0.0
        for _ in 0..<(30 * 60 * 30) {
            w.step(dt: dt)
            let g = w.cats[0], c = w.cats[1]
            if w.isFighting {
                dur += dt
                if !(g.isHidden && c.isHidden) { ok = false }
            } else if was {
                fights += 1
                if dur < 2.0 - dt || dur > 3.5 + dt { ok = false }
                dur = 0
                if g.isHidden || c.isHidden { ok = false }
                let left = g.x <= c.x ? g : c, right = g.x <= c.x ? c : g
                if left.facingRight || !right.facingRight { ok = false }
                if left.action != .run || right.action != .run { ok = false }
                after = 0
                gapAtEnd = max(c.x - (g.x + widths[.ginger]!), g.x - (c.x + widths[.calico]!))
            } else if let n = after {
                after = n + 1
                if n + 1 == 9 {
                    let gap = max(c.x - (g.x + widths[.ginger]!), g.x - (c.x + widths[.calico]!))
                    if gap <= gapAtEnd { ok = false }
                }
                if n + 1 >= 36 {
                    if overlapOf(g, c) > 0 { ok = false }
                    after = nil
                }
            }
            was = w.isFighting
        }
    }
    check("checkFightLifecycle", ok && fights >= 3)
}

func checkNoPassThrough() {
    var ok = true
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var run = 0
        for _ in 0..<(30 * 60 * 30) {
            w.step(dt: dt)
            let g = w.cats[0], c = w.cats[1]
            if !w.isFighting && g.isMoving && c.isMoving && overlapOf(g, c) >= 4 {
                run += 1
                if run > 1 { ok = false }
            } else { run = 0 }
        }
    }
    check("checkNoPassThrough", ok)
}

func checkParticlesBounded() {
    var ok = true, seen = false
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        for _ in 0..<(30 * 60 * 30) {
            w.step(dt: dt)
            if w.particles.count > 60 { ok = false }
            if !w.particles.isEmpty { seen = true }
            for p in w.particles where !(p.life > 0 && p.y >= 0 && p.x >= -10 && p.x <= w.width + 10) { ok = false }
        }
    }
    check("checkParticlesBounded", ok && seen)
}

func checkTapCloudEndsFight() {
    var ok = false
    for seed in 1...10 as ClosedRange<UInt64> {
        let w = makeWorld(seed: seed)
        var n = 0
        while !w.isFighting && n < 30 * 60 * 30 { w.step(dt: dt); n += 1 }
        guard let f = w.fight else { continue }
        let farX = f.centerX < w.width / 2 ? f.centerX + 300 : f.centerX - 300
        let miss = w.tap(atX: farX)
        var good = miss == nil && w.isFighting
        let hit = w.tap(atX: f.centerX)
        good = good && hit == nil && !w.isFighting && w.fight == nil
        good = good && w.cats.allSatisfy { !$0.isHidden } && w.particles.count >= 10 && w.particles.count <= 60
        w.step(dt: dt)
        good = good && !w.isFighting
        ok = good
        break
    }
    check("checkTapCloudEndsFight", ok)
}

checkLoadFixture()
checkLoadRealSprites()
checkLoadRejectsRagged()
checkLoadRejectsDotPaletteKey()
checkCatsStayInBounds()
checkHacziKoralinkaPairSimulation()
checkChaseHappens()
checkChaseGap()
checkSleepTogether()
checkTap()
checkResizeClampsCats()
checkResizeAndNanEdgeCases()
checkLargeDtIsClamped()
checkNoIdleOverlap()
checkSeparateWithoutInstantFight()
checkResizeSameWidthKeepsMode()
checkPokeSwapAndSleepDuration()
checkLoadEffects()
checkFightStartsOnContact()
checkFightCooldown()
checkFightLifecycle()
checkNoPassThrough()
checkParticlesBounded()
checkTapCloudEndsFight()
exit(failures == 0 ? 0 : 1)
