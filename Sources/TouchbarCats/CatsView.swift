import AppKit
import CatsCore

/// Renders the CatsCore world. Sprite images are built once at load (normal + mirrored).
@MainActor
final class CatsView: NSView {
    private struct FrameImages { let right: CGImage; let left: CGImage }

    let world: CatWorld
    private let sprites: [CatID: CatSprites]
    private var images: [CatID: [CatAction: [FrameImages]]] = [:]
    private let bubbleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 9, weight: .medium),
        .foregroundColor: NSColor.black,
    ]

    private struct Sig: Equatable {
        var x: Int, frame: Int, jump: Int, facingRight: Bool, bubble: Bool
        var action: CatAction
        var hidden: Bool
    }
    private var sigs: [Sig?] = [nil, nil]
    private var dirtyRects: [NSRect] = [.null, .null]
    private var fxRect: NSRect = .null
    private var cloudImages: [FrameImages] = []
    private let cloudFPS: Double
    private let cloudHeight: Double
    private let cloudDrawWidth: Double
    private static let dustA = CGColor(srgbRed: 0xD9 / 255, green: 0xD2 / 255, blue: 0xC5 / 255, alpha: 1)
    private static let dustB = CGColor(srgbRed: 0xB8 / 255, green: 0xAE / 255, blue: 0x9E / 255, alpha: 1)
    private static let starY = CGColor(srgbRed: 1, green: 0xD8 / 255, blue: 0x4A / 255, alpha: 1)
    private static let starW = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    private static let furG = CGColor(srgbRed: 0xE5 / 255, green: 0x8A / 255, blue: 0x2E / 255, alpha: 1)
    private static let furW = CGColor(srgbRed: 0xF6 / 255, green: 0xE7 / 255, blue: 0xD2 / 255, alpha: 1)
    private lazy var bubbleSize: NSSize = {
        let sz = ("miau" as NSString).size(withAttributes: bubbleAttrs)
        return NSSize(width: (sz.width + 8).rounded(), height: (sz.height + 2).rounded())
    }()

    /// Beige disc used when `effects.fightCloud` is missing from the sprite sheet.
    private static func proceduralCloud() -> SpriteAnimation {
        let w = 48, h = 26
        var px: [UInt32?] = []
        for y in 0..<h {
            for x in 0..<w {
                let dx = (Double(x) + 0.5 - Double(w) / 2) / (Double(w) / 2)
                let dy = (Double(y) + 0.5 - Double(h) / 2) / (Double(h) / 2)
                let d = dx * dx + dy * dy
                px.append(d > 1 ? nil : (d > 0.8 ? 0xB8AE9EFF : 0xD9D2C5FF))
            }
        }
        return SpriteAnimation(fps: 1, frames: [SpriteFrame(width: w, height: h, pixels: px)])
    }

    init(sprites: [CatID: CatSprites], fightCloud: SpriteAnimation?) {
        self.sprites = sprites
        let cloud = fightCloud ?? Self.proceduralCloud()
        cloudFPS = cloud.fps
        cloudHeight = Double(cloud.frames[0].height)
        cloudDrawWidth = Double(cloud.frames[0].width)
        var widths: [CatID: Double] = [:]
        for (id, s) in sprites { widths[id] = Double(s.width) }
        world = CatWorld(width: 1085, catWidths: widths, seed: UInt64.random(in: 1...UInt64.max),
                         cloudWidth: Double(cloud.frames[0].width))
        super.init(frame: NSRect(x: 0, y: 0, width: 1085, height: 30))
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        allowedTouchTypes = .direct
        for (id, s) in sprites {
            var perAction: [CatAction: [FrameImages]] = [:]
            for (action, anim) in s.animations {
                perAction[action] = anim.frames.compactMap { f in
                    guard let r = Self.makeImage(f, mirrored: false),
                          let l = Self.makeImage(f, mirrored: true) else { return nil }
                    return FrameImages(right: r, left: l)
                }
            }
            images[id] = perAction
        }
        cloudImages = cloud.frames.compactMap { f in
            guard let r = Self.makeImage(f, mirrored: false), let l = Self.makeImage(f, mirrored: true) else { return nil }
            return FrameImages(right: r, left: l)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: 2000, height: 30) }
    override var isOpaque: Bool { false }

    /// Sprites face right; `mirrored` flips them. Premultiplied RGBA, row 0 = top.
    private static func makeImage(_ f: SpriteFrame, mirrored: Bool) -> CGImage? {
        let w = f.width, h = f.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                guard let c = f.pixels[y * w + x] else { continue }
                let sx = mirrored ? w - 1 - x : x
                let a = UInt32(c & 0xFF)
                let o = (y * w + sx) * 4
                bytes[o] = UInt8((UInt32((c >> 24) & 0xFF) * a + 127) / 255)
                bytes[o + 1] = UInt8((UInt32((c >> 16) & 0xFF) * a + 127) / 255)
                bytes[o + 2] = UInt8((UInt32((c >> 8) & 0xFF) * a + 127) / 255)
                bytes[o + 3] = UInt8(a)
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func frameIndex(_ cat: CatState) -> Int {
        guard let anim = sprites[cat.id]?.animations[cat.action], !anim.frames.isEmpty else { return 0 }
        return max(0, Int(cat.animationTime * anim.fps)) % anim.frames.count
    }

    private func spriteRect(_ cat: CatState) -> NSRect {
        let sp = sprites[cat.id]
        let w = Double(sp?.width ?? 0), h = Double(sp?.height ?? 0)
        // Keep tall sprites inside the 30 pt strip when jumping.
        let y = max(0, min(cat.jumpHeight, Double(bounds.height) - h))
        return NSRect(x: cat.x.rounded(), y: y.rounded(), width: w, height: h)
    }

    private func bubbleRect(_ cat: CatState) -> NSRect {
        let sw = Double(sprites[cat.id]?.width ?? 0)
        let bw = bubbleSize.width, bh = bubbleSize.height
        var x = cat.facingRight ? cat.x + sw + 1 : cat.x - bw - 1
        if x < 0 || x + bw > bounds.width { x = cat.facingRight ? cat.x - bw - 1 : cat.x + sw + 1 }
        x = min(max(x, 0), max(0, bounds.width - bw))
        let y = max(0, bounds.height - bh - 1)
        return NSRect(x: x.rounded(), y: y.rounded(), width: bw, height: bh)
    }

    private func visualRect(_ cat: CatState) -> NSRect {
        if cat.isHidden { return .null }
        var r = spriteRect(cat)
        if cat.bubbleRemaining > 0 { r = r.union(bubbleRect(cat)) }
        return r.insetBy(dx: -3, dy: -3)
    }

    /// Redraws only the regions of cats whose render signature changed.
    func advance(dt: Double) {
        world.step(dt: dt)
        invalidateChanged(force: false)
    }

    func invalidateChanged(force: Bool) {
        for (i, cat) in world.cats.enumerated() {
            let sig = Sig(x: Int(cat.x.rounded()), frame: frameIndex(cat), jump: Int(cat.jumpHeight.rounded()),
                          facingRight: cat.facingRight, bubble: cat.bubbleRemaining > 0, action: cat.action,
                          hidden: cat.isHidden)
            if !force && sigs[i] == sig { continue }
            sigs[i] = sig
            let newRect = visualRect(cat)
            invalidate(dirtyRects[i].union(newRect))
            dirtyRects[i] = newRect
        }
        // fight cloud + particles: invalidate old ∪ new bounds only
        var fx = NSRect.null
        if world.fight != nil { fx = cloudRect() }
        for p in world.particles { fx = fx.union(NSRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)) }
        if !fx.isNull || !fxRect.isNull {
            invalidate(fxRect.union(fx.insetBy(dx: -3, dy: -3)))
            fxRect = fx.isNull ? .null : fx.insetBy(dx: -3, dy: -3)
        }
    }

    private func invalidate(_ r: NSRect) {
        guard !r.isNull else { return }
        setNeedsDisplay(r)
    }

    private func cloudRect() -> NSRect {
        let cy = min(world.fight?.bounce ?? 0, max(0, Double(bounds.height) - cloudHeight))
        return NSRect(x: ((world.fight?.centerX ?? 0) - cloudDrawWidth / 2).rounded(), y: cy.rounded(),
                      width: cloudDrawWidth, height: cloudHeight)
    }

    override func layout() {
        super.layout()
        world.resize(width: Double(bounds.width))
        invalidateChanged(force: true)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        for cat in world.cats where !cat.isHidden {
            guard let list = images[cat.id]?[cat.action], !list.isEmpty else { continue }
            let rect = spriteRect(cat)
            if rect.insetBy(dx: -3, dy: -3).union(cat.bubbleRemaining > 0 ? bubbleRect(cat) : .zero).intersects(dirtyRect) == false { continue }
            let img = cat.facingRight ? list[frameIndex(cat) % list.count].right : list[frameIndex(cat) % list.count].left
            ctx.draw(img, in: rect)
            if cat.bubbleRemaining > 0 { drawBubble(for: cat) }
        }
        drawEffects(ctx, dirty: dirtyRect)
    }

    private func drawEffects(_ ctx: CGContext, dirty: NSRect) {
        if let f = world.fight, !cloudImages.isEmpty {
            let r = cloudRect()
            if r.intersects(dirty) {
                let i = Int(max(0, f.elapsed) * cloudFPS) % cloudImages.count
                let mirror = Int(f.elapsed / 0.25) % 2 == 1
                ctx.draw(mirror ? cloudImages[i].left : cloudImages[i].right, in: r)
            }
        }
        for p in world.particles {
            let x = p.x.rounded(), y = p.y.rounded()
            if x < dirty.minX - 3 || x > dirty.maxX + 3 || y < dirty.minY - 3 || y > dirty.maxY + 3 { continue }
            switch p.kind {
            case .dust:
                ctx.setFillColor((Int(p.x) & 1) == 0 ? Self.dustA : Self.dustB)
                let sz: CGFloat = p.life > p.maxLife * 0.5 ? 2 : 1
                ctx.fill(CGRect(x: x, y: y, width: sz, height: sz))
            case .star:
                ctx.setFillColor(Self.starY)
                ctx.fill(CGRect(x: x - 1, y: y, width: 3, height: 1))
                ctx.fill(CGRect(x: x, y: y - 1, width: 1, height: 3))
                ctx.setFillColor(Self.starW)
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            case .furGinger, .furWhite:
                ctx.setFillColor(p.kind == .furGinger ? Self.furG : Self.furW)
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }

    private func drawBubble(for cat: CatState) {
        let r = bubbleRect(cat)
        NSGraphicsContext.current?.cgContext.setShouldAntialias(true)
        let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
        NSColor.white.setFill()
        path.fill()
        NSColor.black.setStroke()
        path.lineWidth = 0.5
        path.stroke()
        ("miau" as NSString).draw(at: NSPoint(x: r.minX + 4, y: r.minY + 1), withAttributes: bubbleAttrs)
        NSGraphicsContext.current?.cgContext.setShouldAntialias(false)
    }

    override func touchesBegan(with event: NSEvent) {
        guard let t = event.touches(matching: .began, in: self).first else { return }
        world.tap(atX: Double(t.location(in: self).x))
        invalidateChanged(force: false)
    }
}
