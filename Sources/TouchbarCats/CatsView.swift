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

    init(sprites: [CatID: CatSprites]) {
        self.sprites = sprites
        var widths: [CatID: Double] = [:]
        for (id, s) in sprites { widths[id] = Double(s.width) }
        world = CatWorld(width: 1085, catWidths: widths, seed: UInt64.random(in: 1...UInt64.max))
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
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    func advance(dt: Double) {
        world.step(dt: dt)
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        world.resize(width: Double(bounds.width))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        for cat in world.cats {
            guard let sprite = sprites[cat.id], let anim = sprite.animations[cat.action],
                  let list = images[cat.id]?[cat.action], !list.isEmpty else { continue }
            let idx = max(0, Int(cat.animationTime * anim.fps)) % list.count
            let img = cat.facingRight ? list[idx].right : list[idx].left
            let rect = CGRect(x: cat.x.rounded(), y: cat.jumpHeight.rounded(),
                              width: Double(sprite.width), height: Double(sprite.height))
            ctx.draw(img, in: rect)
            if cat.bubbleRemaining > 0 { drawBubble(for: cat, spriteWidth: Double(sprite.width)) }
        }
    }

    /// Bubble sits beside the head (the facing side), inside the 30 pt strip.
    private func drawBubble(for cat: CatState, spriteWidth: Double) {
        let text = "miau" as NSString
        let size = text.size(withAttributes: bubbleAttrs)
        let bw = size.width + 8, bh = size.height + 2
        var x = cat.facingRight ? cat.x + spriteWidth + 1 : cat.x - bw - 1
        if x < 0 || x + bw > bounds.width { x = cat.facingRight ? cat.x - bw - 1 : cat.x + spriteWidth + 1 }
        x = min(max(x, 0), max(0, bounds.width - bw))
        let y = min(max(0, bounds.height - bh - 1), 30 - bh - 1)
        let r = NSRect(x: x.rounded(), y: y.rounded(), width: bw.rounded(), height: bh.rounded())
        NSGraphicsContext.current?.cgContext.setShouldAntialias(true)
        let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
        NSColor.white.setFill()
        path.fill()
        NSColor.black.setStroke()
        path.lineWidth = 0.5
        path.stroke()
        text.draw(at: NSPoint(x: r.minX + 4, y: r.minY + 1), withAttributes: bubbleAttrs)
        NSGraphicsContext.current?.cgContext.setShouldAntialias(false)
    }

    override func touchesBegan(with event: NSEvent) {
        guard let t = event.touches(matching: .began, in: self).first else { return }
        world.tap(atX: Double(t.location(in: self).x))
        needsDisplay = true
    }
}
