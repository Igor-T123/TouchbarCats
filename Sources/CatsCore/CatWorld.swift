import Foundation

public struct CatState: Sendable {
    public let id: CatID
    public var x: Double
    public var facingRight: Bool
    public var action: CatAction
    public var animationTime: Double
    public var jumpHeight: Double
    public var bubbleRemaining: Double
}

public final class CatWorld {
    private enum Phase {
        case approach([Double])            // per-cat meeting targets
        case sleeping([Double])            // per-cat remaining sleep time
        case wander(waker: Int, target: Double)
        case returning(waker: Int)
    }
    private enum Mode {
        case idle
        case chase(chaser: Int, remaining: Double, second: Bool)
        case together(Phase)
    }

    private static let walkSpeed = 25.0, runSpeed = 110.0, fleeSpeed = 100.0
    private static let jumpDuration = 0.5, jumpPeak = 8.0, bubbleDuration = 1.5
    private static let sleepGap = 2.0

    public private(set) var width: Double
    public private(set) var cats: [CatState]
    public private(set) var isChasing = false
    public private(set) var isSleepingTogether = false
    public private(set) var lastChaseReason = "timer"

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

    public init(width: Double, catWidths: [CatID: Double], seed: UInt64) {
        self.width = width
        self.rng = SeededRandom(seed: seed)
        self.catWidths = CatID.allCases.map { catWidths[$0] ?? 40 }
        let w = self.catWidths
        let starts = [width * 0.25, width * 0.6]
        cats = CatID.allCases.enumerated().map { i, id in
            CatState(id: id, x: starts[i], facingRight: i == 0, action: .sit,
                     animationTime: 0, jumpHeight: 0, bubbleRemaining: 0)
        }
        for i in 0..<2 { cats[i].x = min(max(cats[i].x, 0), max(0, width - w[i])) }
        moodRemaining = [rng.range(1, 4), rng.range(1, 4)]
        nextChaseAt = rng.range(20, 60)
        nextTogetherAt = rng.range(120, 240)
    }

    private func maxX(_ i: Int) -> Double { max(0, width - catWidths[i]) }

    // MARK: public API

    public func resize(width newWidth: Double) {
        let nw = max(0, newWidth)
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
        if case .together(let phase) = mode {
            // abort only if the meeting no longer fits
            var fits = !moved
            if case .approach(let t) = phase { fits = fits && t[0] <= maxX(0) && t[1] <= maxX(1) }
            if !fits { endTogether() }
        }
    }

    @discardableResult
    public func tap(atX x: Double) -> CatID? {
        for i in (0..<2).reversed() where x >= cats[i].x && x <= cats[i].x + catWidths[i] {
            jumpTimer[i] = Self.jumpDuration
            cats[i].bubbleRemaining = Self.bubbleDuration
            return cats[i].id
        }
        return nil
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
        switch mode {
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

    // MARK: helpers

    private func setAction(_ i: Int, _ a: CatAction) {
        if cats[i].action != a { cats[i].action = a; cats[i].animationTime = 0 }
    }

    /// Moves cat i toward x at speed; returns true when arrived.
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

    private func isMoving(_ i: Int) -> Bool { cats[i].action == .walk || cats[i].action == .run }

    /// If neither cat is moving and the sprites overlap, the more central cat walks clear.
    private func separateIfStacked() {
        guard separateTarget[0] == nil, separateTarget[1] == nil,
              !isMoving(0), !isMoving(1), catsOverlap() else { return }
        let mid = width / 2
        let m = abs(cats[0].x + catWidths[0] / 2 - mid) <= abs(cats[1].x + catWidths[1] / 2 - mid) ? 0 : 1
        let o = 1 - m
        let left = cats[o].x - catWidths[m] - Self.sleepGap
        let right = cats[o].x + catWidths[o] + Self.sleepGap
        let preferLeft = cats[m].x + catWidths[m] / 2 <= cats[o].x + catWidths[o] / 2
        let ok = { (t: Double) in t >= 0 && t <= self.maxX(m) }
        let target = preferLeft ? (ok(left) ? left : right) : (ok(right) ? right : left)
        separateTarget[m] = min(max(target, 0), maxX(m))
        walkTarget[m] = nil
        setAction(m, .walk)
        cats[m].facingRight = target > cats[m].x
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
        // fleeing cat runs away, turning around at an edge
        if fleeDir > 0 && cats[f].x >= maxX(f) { fleeDir = -1 }
        else if fleeDir < 0 && cats[f].x <= 0 { fleeDir = 1 }
        cats[f].x += fleeDir * Self.fleeSpeed * dt
        cats[f].x = min(max(cats[f].x, 0), maxX(f))
        cats[f].facingRight = fleeDir > 0
        // chaser follows
        // keep a stand-off on the trailing side instead of snapping onto the fleer
        move(chaser, to: cats[f].x - fleeDir * catWidths[chaser] * 0.5, speed: Self.runSpeed, dt: dt)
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
        let m = rng.range(0, width - total)
        mode = .together(.approach([m, m + catWidths[0] + Self.sleepGap]))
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
                let away = rng.range(40, 100) * (waker == 0 ? -1 : 1)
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
            let spot = waker == 0 ? cats[o].x - catWidths[0] - Self.sleepGap
                                  : cats[o].x + catWidths[0] + Self.sleepGap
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
