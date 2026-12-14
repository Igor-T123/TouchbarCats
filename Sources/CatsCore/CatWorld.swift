import Foundation

public struct CatState: Sendable {
    public let id: CatID
    public var x: Double
    public var facingRight: Bool
    public var action: CatAction
    public var animationTime: Double
    public var jumpHeight: Double
    public var bubbleRemaining: Double
    public var isHidden: Bool = false

    public var isMoving: Bool { action == .walk || action == .run }
}

public struct FightState: Sendable {
    public var centerX: Double
    public var elapsed: Double
    public var duration: Double
    public var bounce: Double      // 0...3 pt
}

public struct Particle: Sendable {
    public enum Kind: Sendable { case dust, star, furGinger, furWhite }
    public var kind: Kind
    public var x: Double
    public var y: Double           // pt above ground
    public var vx: Double
    public var vy: Double
    public var life: Double
    public let maxLife: Double
    public let variant: UInt8      // stable per-particle shade (0 or 1)
}

public final class CatWorld {
    private enum Phase {
        case approach([Double])            // per-pet meeting targets
        case sleeping([Double])            // per-pet remaining sleep time
        case wander(waker: Int, target: Double)
        case returning(waker: Int)
    }
    private enum Mode {
        case idle
        case chase(chaser: Int, remaining: Double, second: Bool)
        case together(Phase)
        case fight(baseX: Double)
        case burst(remaining: Double, dirs: [Double])   // pets run apart after a fight
    }

    private static let walkSpeed = 25.0, runSpeed = 110.0, fleeSpeed = 100.0
    private static let jumpDuration = 0.5, jumpPeak = 8.0, bubbleDuration = 1.5
    private static let sleepGap = 2.0, tapSlop = 6.0, chaseGap = 4.0

    public let pair: PetPair
    public private(set) var width: Double
    public private(set) var cats: [CatState]
    public private(set) var isChasing = false
    public private(set) var isSleepingTogether = false
    public private(set) var lastChaseReason = "timer"
    public private(set) var fight: FightState?
    public private(set) var particles: [Particle] = []
    public var isFighting: Bool { fight != nil }
    public let cloudWidth: Double

    private let catWidths: [Double]            // indexed like `cats`
    private var rng: SeededRandom
    private var time = 0.0
    private var mode: Mode = .idle
    private var fleeDir = 1.0
    private var moodRemaining: [Double] = [0, 0]
    private var walkTarget: [Double?] = [nil, nil]
    private var jumpTimer: [Double] = [0, 0]
    private var separateTarget: [Double?] = [nil, nil]
    private var nextChaseAt = 0.0
    private var nextTogetherAt = 0.0
    private var fightCooldownUntil = 0.0
    private var dustAcc = 0.0, starAcc = 0.0, furAcc = 0.0
    private static let gravity = -80.0, maxParticles = 60, fightRunSpeed = 110.0

    public init(width: Double, pair: PetPair = .cats, catWidths: [CatID: Double], seed: UInt64, cloudWidth: Double = 48) {
        self.pair = pair
        self.width = max(0, width)
        self.cloudWidth = cloudWidth
        self.rng = SeededRandom(seed: seed)
        let ids = pair.pets
        self.catWidths = ids.map { catWidths[$0] ?? 40 }
        let w = self.catWidths
        let starts = [self.width * 0.25, self.width * 0.6]
        cats = ids.enumerated().map { i, id in
            CatState(id: id, x: starts[i], facingRight: i == 0, action: .sit,
                     animationTime: 0, jumpHeight: 0, bubbleRemaining: 0, isHidden: false)
        }
        for i in 0..<2 { cats[i].x = min(max(cats[i].x, 0), max(0, self.width - w[i])) }
        moodRemaining = [rng.range(1, 4), rng.range(1, 4)]
        nextChaseAt = rng.range(20, 60)
        nextTogetherAt = rng.range(120, 240)
    }

    private func maxX(_ i: Int) -> Double { max(0, width - catWidths[i]) }

    // MARK: public API

    public func resize(width newWidth: Double) {
        let nw = max(0, newWidth.isNaN ? 0 : newWidth)
        if abs(nw - width) < 0.5 { return }          // layout passes call this often
        width = nw
        var moved = false
        for i in 0..<2 {
            let c = min(max(cats[i].x, 0), maxX(i))
            if c != cats[i].x { moved = true }
            cats[i].x = c
            if let t = walkTarget[i] { walkTarget[i] = min(max(t, 0), maxX(i)) }
            if let t = separateTarget[i] { separateTarget[i] = min(max(t, 0), maxX(i)) }
        }
        if case .fight(let b) = mode {
            let clamped = clampCloud(b)
            mode = .fight(baseX: clamped)
            if var f = fight {
                f.centerX = clamped + 6 * sin(f.elapsed * 3)
                if width <= cloudWidth { f.centerX = width / 2 }
                else { f.centerX = min(max(f.centerX, cloudWidth / 2), width - cloudWidth / 2) }
                fight = f
            }
        }
        if case .together(let phase) = mode {
            var fits = !moved
            switch phase {
            case .approach(let t):
                fits = fits && t[0] <= maxX(0) && t[1] <= maxX(1)
            case .wander(let waker, let target):
                mode = .together(.wander(waker: waker, target: min(max(target, 0), maxX(waker))))
            case .sleeping, .returning:
                break
            }
            if !fits { endTogether() }
        }
    }

    @discardableResult
    public func tap(atX x: Double) -> CatID? {
        guard !x.isNaN else { return nil }
        if let f = fight {
            if abs(x - f.centerX) <= cloudWidth / 2 + Self.tapSlop { endFight() }
            return nil
        }
        // Exact hit first (topmost pet wins: index 1 drawn over index 0).
        var hitIndex: Int? = nil
        for i in (0..<2).reversed() where !cats[i].isHidden {
            if x >= cats[i].x && x <= cats[i].x + catWidths[i] {
                hitIndex = i
                break
            }
        }
        // Fallback with forgiving touch slop for narrow Touch Bar targets.
        if hitIndex == nil {
            var bestDist = Self.tapSlop
            for i in (0..<2).reversed() where !cats[i].isHidden {
                let lo = cats[i].x
                let hi = cats[i].x + catWidths[i]
                let dist = x < lo ? lo - x : (x > hi ? x - hi : 0)
                if dist <= bestDist {
                    bestDist = dist
                    hitIndex = i
                }
            }
        }
        guard let i = hitIndex else { return nil }
        // Avoid snapping a mid-air pet back down to y = 0 on double-tap.
        if jumpTimer[i] <= 0 { jumpTimer[i] = Self.jumpDuration }
        cats[i].bubbleRemaining = Self.bubbleDuration
        // Wake a solo sleeping pet gently so it doesn't levitate curled up.
        if case .idle = mode, cats[i].action == .sleep {
            setAction(i, .sit)
            moodRemaining[i] = rng.range(3, 6)
        }
        return cats[i].id
    }

    public func step(dt rawDt: Double) {
        let dt = min(max(rawDt.isNaN ? 0 : rawDt, 0), 0.1)
        time += dt
        for i in 0..<2 {
            cats[i].animationTime += dt
            cats[i].bubbleRemaining = max(0, cats[i].bubbleRemaining - dt)
            if jumpTimer[i] > 0 {
                jumpTimer[i] = max(0, jumpTimer[i] - dt)
                let s = 1 - jumpTimer[i] / Self.jumpDuration     // 0...1
                cats[i].jumpHeight = jumpTimer[i] > 0 ? Self.jumpPeak * 4 * s * (1 - s) : 0
            } else {
                cats[i].jumpHeight = 0
            }
        }
        updateParticles(dt)
        if case .fight = mode {} else if case .burst = mode {} else { checkFightStart() }
        switch mode {
        case .fight(let baseX):
            updateFight(baseX: baseX, dt)
        case .burst(let remaining, let dirs):
            updateBurst(remaining: remaining, dirs: dirs, dt)
        case .idle:
            if time >= nextChaseAt {
                startChase(chaser: rng.int(below: 2), duration: rng.range(4, 8), second: false, reason: "timer")
            } else if time >= nextTogetherAt {
                startTogether()
            }
            if case .idle = mode {
                separateIfStacked()
                for i in 0..<2 { updateIdle(i, dt) }
            }
        case .chase(let chaser, let remaining, let second):
            updateChase(chaser: chaser, remaining: remaining, second: second, dt: dt)
        case .together(let phase):
            updateTogether(phase, dt)
        }
        for i in 0..<2 { cats[i].x = min(max(cats[i].x, 0), maxX(i)) }
    }

    // MARK: fight

    private func clampCloud(_ b: Double) -> Double {
        let half = cloudWidth / 2 + 6
        if width <= half * 2 { return width / 2 }
        return min(max(b, half), width - half)
    }

    private func checkFightStart() {
        // Don't brawl while gently unstacking after a resize or while sleeping together.
        guard fight == nil, !isSleepingTogether, time >= fightCooldownUntil,
              separateTarget[0] == nil, separateTarget[1] == nil,
              !cats[0].isHidden, !cats[1].isHidden,
              cats[0].isMoving || cats[1].isMoving else { return }
        let ov = min(cats[0].x + catWidths[0], cats[1].x + catWidths[1]) - max(cats[0].x, cats[1].x)
        guard ov >= 4 else { return }
        let mid = ((cats[0].x + catWidths[0] / 2) + (cats[1].x + catWidths[1] / 2)) / 2
        let base = clampCloud(mid)
        if isChasing { isChasing = false; nextChaseAt = time + rng.range(20, 60) }
        isSleepingTogether = false
        if case .together = mode { nextTogetherAt = time + rng.range(120, 240) }
        for i in 0..<2 { cats[i].isHidden = true; walkTarget[i] = nil; separateTarget[i] = nil }
        fight = FightState(centerX: base, elapsed: 0, duration: rng.range(2.0, 3.5), bounce: 0)
        mode = .fight(baseX: base)
        dustAcc = 0; starAcc = 0; furAcc = 0
    }

    private func updateFight(baseX: Double, _ dt: Double) {
        guard var f = fight else { mode = .idle; return }
        f.elapsed += dt
        let rawCenter = baseX + 6 * sin(f.elapsed * 3)
        if width <= cloudWidth {
            f.centerX = width / 2
        } else {
            f.centerX = min(max(rawCenter, cloudWidth / 2), width - cloudWidth / 2)
        }
        f.bounce = abs(sin(f.elapsed * 12)) * 3
        fight = f
        if f.elapsed >= f.duration { endFight(); return }
        // emit particles
        dustAcc += 20 * dt; starAcc += 3 * dt; furAcc += 6 * dt
        let half = cloudWidth / 2
        while dustAcc >= 1 { dustAcc -= 1
            let side: Double = rng.chance(0.5) ? 1 : -1
            addParticle(.dust, x: f.centerX + side * half, y: rng.range(2, 22),
                        vx: side * rng.range(20, 60), vy: rng.range(10, 40), life: rng.range(0.3, 0.7))
        }
        while starAcc >= 1 { starAcc -= 1
            addParticle(.star, x: f.centerX + rng.range(-half * 0.6, half * 0.6), y: rng.range(18, 24),
                        vx: rng.range(-15, 15), vy: rng.range(20, 40), life: rng.range(0.5, 0.8))
        }
        while furAcc >= 1 { furAcc -= 1
            addParticle(rng.chance(0.5) ? .furGinger : .furWhite, x: f.centerX + rng.range(-half * 0.5, half * 0.5),
                        y: rng.range(6, 18), vx: rng.range(-30, 30), vy: rng.range(20, 40), life: rng.range(0.6, 1.0))
        }
    }

    private func addParticle(_ kind: Particle.Kind, x: Double, y: Double, vx: Double, vy: Double, life: Double) {
        guard particles.count < Self.maxParticles else { return }
        let variant: UInt8 = rng.chance(0.5) ? 0 : 1
        particles.append(Particle(kind: kind, x: x, y: y, vx: vx, vy: vy, life: life, maxLife: life, variant: variant))
    }

    private func updateParticles(_ dt: Double) {
        guard !particles.isEmpty else { return }
        var i = 0
        while i < particles.count {
            particles[i].life -= dt
            particles[i].vy += Self.gravity * dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            let p = particles[i]
            if p.life <= 0 || p.y < 0 || p.x < -10 || p.x > width + 10 { particles.remove(at: i) } else { i += 1 }
        }
    }

    /// Ends the fight: pop burst, pets reappear on either side of the cloud and run apart.
    private func endFight() {
        guard let f = fight else { return }
        fight = nil
        for _ in 0..<15 {
            let side: Double = rng.chance(0.5) ? 1 : -1
            addParticle(.dust, x: f.centerX + rng.range(-cloudWidth / 2, cloudWidth / 2), y: rng.range(4, 20),
                        vx: side * rng.range(20, 60), vy: rng.range(10, 40), life: rng.range(0.3, 0.7))
        }
        let leftIdx = cats[0].x <= cats[1].x ? 0 : 1
        let rightIdx = 1 - leftIdx
        let c = f.centerX
        var lx = min(max(c - 2 - catWidths[leftIdx], 0), maxX(leftIdx))
        var rx = min(max(c + 2, 0), maxX(rightIdx))
        if rx < lx + catWidths[leftIdx] {           // squeezed at an edge: push the roomier side out
            if lx <= 0 { rx = min(lx + catWidths[leftIdx] + 1, maxX(rightIdx)) }
            else { lx = max(rx - catWidths[leftIdx] - 1, 0) }
        }
        cats[leftIdx].x = lx; cats[rightIdx].x = rx
        cats[leftIdx].facingRight = false; cats[rightIdx].facingRight = true
        for i in 0..<2 { cats[i].isHidden = false; setAction(i, .run) }
        var dirs = [0.0, 0.0]
        dirs[leftIdx] = -1; dirs[rightIdx] = 1
        mode = .burst(remaining: rng.range(0.6, 1.0), dirs: dirs)
        fightCooldownUntil = time + 5
        nextChaseAt = max(nextChaseAt, time + 20)
    }

    private func updateBurst(remaining: Double, dirs: [Double], _ dt: Double) {
        for i in 0..<2 {
            let nx = cats[i].x + dirs[i] * Self.fightRunSpeed * dt
            let clamped = min(max(nx, 0), maxX(i))
            if abs(clamped - cats[i].x) < 1e-6 {
                // Already against the wall: stop running in place.
                setAction(i, .sit)
            } else {
                cats[i].x = clamped
                setAction(i, .run)
            }
        }
        let left = remaining - dt
        if left > 0 { mode = .burst(remaining: left, dirs: dirs); return }
        mode = .idle
        resetMood()
        for i in 0..<2 where rng.chance(0.5) { setAction(i, .groom) }
    }

    // MARK: helpers

    private func setAction(_ i: Int, _ a: CatAction) {
        if cats[i].action != a { cats[i].action = a; cats[i].animationTime = 0 }
    }

    /// Moves pet i toward x at speed; returns true when arrived.
    @discardableResult
    private func move(_ i: Int, to target: Double, speed: Double, dt: Double) -> Bool {
        let t = min(max(target, 0), maxX(i))
        let d = t - cats[i].x
        let stepLen = speed * dt
        if abs(d) <= stepLen { cats[i].x = t; return true }
        cats[i].x += d > 0 ? stepLen : -stepLen
        cats[i].facingRight = d > 0
        return false
    }

    private func overlaps(_ a: Double, _ wa: Double, _ b: Double, _ wb: Double) -> Bool {
        a < b + wb && b < a + wa
    }

    private func catsOverlap() -> Bool {
        overlaps(cats[0].x, catWidths[0], cats[1].x, catWidths[1])
    }

    private func resetMood(_ lo: Double = 2, _ hi: Double = 4) {
        for i in 0..<2 { moodRemaining[i] = rng.range(lo, hi); walkTarget[i] = nil; separateTarget[i] = nil; setAction(i, .sit) }
    }

    // MARK: idle

    private func pickWalkTarget(_ i: Int) {
        let o = 1 - i
        let lim = maxX(i)
        var best = cats[i].x
        for _ in 0..<8 {
            var dir: Double = rng.chance(0.5) ? 1 : -1
            let dist = rng.range(40, 300)
            var t = cats[i].x + dir * dist
            if t < 0 || t > lim { dir = -dir; t = cats[i].x + dir * dist }
            t = min(max(t, 0), lim)
            best = t
            if !overlaps(t, catWidths[i], cats[o].x, catWidths[o]) { break }
        }
        walkTarget[i] = best
        cats[i].facingRight = best >= cats[i].x
    }

    private func pickMood(_ i: Int) {
        walkTarget[i] = nil
        var choice = [CatAction.sit, .walk, .groom, .sleep][rng.int(below: 4)]
        if catsOverlap() { choice = .walk }
        setAction(i, choice)
        switch choice {
        case .sleep: moodRemaining[i] = rng.range(10, 30)
        default: moodRemaining[i] = rng.range(3, 10)
        }
        if choice == .walk { pickWalkTarget(i) }
    }

    /// If neither pet is moving and the sprites overlap, the more central pet walks clear.
    private func separateIfStacked() {
        guard separateTarget[0] == nil, separateTarget[1] == nil,
              !cats[0].isMoving, !cats[1].isMoving, catsOverlap() else { return }
        let mid = width / 2
        let m = abs(cats[0].x + catWidths[0] / 2 - mid) <= abs(cats[1].x + catWidths[1] / 2 - mid) ? 0 : 1
        let o = 1 - m
        let left = cats[o].x - catWidths[m] - Self.sleepGap
        let right = cats[o].x + catWidths[o] + Self.sleepGap
        let preferLeft = cats[m].x + catWidths[m] / 2 <= cats[o].x + catWidths[o] / 2
        let ok = { (t: Double) in t >= 0 && t <= self.maxX(m) }
        let target = preferLeft ? (ok(left) ? left : right) : (ok(right) ? right : left)
        let clamped = min(max(target, 0), maxX(m))
        if abs(clamped - cats[m].x) < 0.5 { return }
        separateTarget[m] = clamped
        walkTarget[m] = nil
        setAction(m, .walk)
        cats[m].facingRight = clamped > cats[m].x
    }

    private func updateIdle(_ i: Int, _ dt: Double) {
        if let t = separateTarget[i] {
            if move(i, to: t, speed: Self.walkSpeed, dt: dt) {
                separateTarget[i] = nil
                setAction(i, .sit)
                moodRemaining[i] = rng.range(2, 4)
            }
            return
        }
        moodRemaining[i] -= dt
        if moodRemaining[i] <= 0 { pickMood(i) }
        guard cats[i].action == .walk else { return }
        if walkTarget[i] == nil { pickWalkTarget(i) }
        if let t = walkTarget[i], move(i, to: t, speed: Self.walkSpeed, dt: dt) {
            pickWalkTarget(i)               // reached target or edge: choose a fresh one
        }
    }

    // MARK: chase

    private func startChase(chaser: Int, duration: Double, second: Bool, reason: String) {
        let f = 1 - chaser
        let d = cats[f].x - cats[chaser].x
        fleeDir = d == 0 ? 1 : (d > 0 ? 1 : -1)
        mode = .chase(chaser: chaser, remaining: duration, second: second)
        isChasing = true
        lastChaseReason = reason
        for i in 0..<2 { setAction(i, .run); walkTarget[i] = nil; separateTarget[i] = nil }
    }

    private func updateChase(chaser: Int, remaining: Double, second: Bool, dt: Double) {
        let f = 1 - chaser
        // Fleeing pet runs away, turning around at an edge.
        if fleeDir > 0 && cats[f].x >= maxX(f) { fleeDir = -1 }
        else if fleeDir < 0 && cats[f].x <= 0 { fleeDir = 1 }
        cats[f].x += fleeDir * Self.fleeSpeed * dt
        cats[f].x = min(max(cats[f].x, 0), maxX(f))
        cats[f].facingRight = fleeDir > 0
        // Symmetric trailing target behind the fleeing pet (no unintended overlap from behind).
        let trailTarget = fleeDir > 0
            ? cats[f].x - catWidths[chaser] - Self.chaseGap
            : cats[f].x + catWidths[f] + Self.chaseGap
        move(chaser, to: trailTarget, speed: Self.runSpeed, dt: dt)
        for i in 0..<2 { setAction(i, .run) }

        let left = remaining - dt
        if left > 0 { mode = .chase(chaser: chaser, remaining: left, second: second); return }
        if !second && rng.chance(0.4) {
            startChase(chaser: f, duration: rng.range(3, 5), second: true, reason: "swap")
        } else {
            endChase()
        }
    }

    private func endChase() {
        mode = .idle
        isChasing = false
        resetMood()
        nextChaseAt = time + rng.range(20, 60)
    }

    // MARK: sleep together

    private func startTogether() {
        let total = catWidths[0] + catWidths[1] + Self.sleepGap
        guard width >= total else { nextTogetherAt = time + rng.range(120, 240); return }
        // Keep a comfortable margin from edges when space allows so the waking pet has room to wander.
        let slack = width - total
        let edgeMargin = min(50.0, slack * 0.25)
        let m = rng.range(edgeMargin, max(edgeMargin, slack - edgeMargin))
        // Keep the current left/right order so approaching pets never cross each other.
        if cats[0].x <= cats[1].x {
            mode = .together(.approach([m, m + catWidths[0] + Self.sleepGap]))
        } else {
            mode = .together(.approach([m + catWidths[1] + Self.sleepGap, m]))
        }
        for i in 0..<2 { walkTarget[i] = nil; separateTarget[i] = nil }
    }

    private func endTogether() {
        mode = .idle
        isSleepingTogether = false
        resetMood()
        nextTogetherAt = time + rng.range(120, 240)
    }

    private func updateTogether(_ phase: Phase, _ dt: Double) {
        switch phase {
        case .approach(let targets):
            var arrived = 0
            for i in 0..<2 {
                if move(i, to: targets[i], speed: Self.walkSpeed, dt: dt) {
                    setAction(i, .sleep); arrived += 1
                } else { setAction(i, .walk) }
            }
            if arrived == 2 {
                isSleepingTogether = true
                mode = .together(.sleeping([rng.range(15, 40), rng.range(15, 40)]))
            }
        case .sleeping(var rem):
            for i in 0..<2 { setAction(i, .sleep); rem[i] -= dt }
            if rem[0] <= 0 || rem[1] <= 0 {
                let waker = rem[0] <= rem[1] ? 0 : 1
                isSleepingTogether = false
                setAction(waker, .sit)
                let wakerIsLeft = cats[waker].x <= cats[1 - waker].x
                let away = rng.range(40, 100) * (wakerIsLeft ? -1 : 1)
                let t = min(max(cats[waker].x + away, 0), maxX(waker))
                mode = .together(.wander(waker: waker, target: t))
            } else {
                mode = .together(.sleeping(rem))
            }
        case .wander(let waker, let target):
            setAction(waker, .walk)
            if move(waker, to: target, speed: Self.walkSpeed, dt: dt) {
                mode = .together(.returning(waker: waker))
            }
        case .returning(let waker):
            let o = 1 - waker
            setAction(waker, .walk)
            let spot = cats[waker].x <= cats[o].x ? cats[o].x - catWidths[waker] - Self.sleepGap
                                                  : cats[o].x + catWidths[o] + Self.sleepGap
            if move(waker, to: spot, speed: Self.walkSpeed, dt: dt) {
                // poke: the sleeper wakes up
                mode = .idle
                resetMood()
                nextTogetherAt = time + rng.range(120, 240)
                if rng.chance(0.5) {
                    startChase(chaser: waker, duration: rng.range(4, 8), second: false, reason: "poke")
                }
            }
        }
    }
}
