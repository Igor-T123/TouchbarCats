import Foundation

public enum CatID: String, CaseIterable, Sendable { case ginger, calico }
public enum CatAction: String, CaseIterable, Sendable { case sit, walk, run, groom, sleep }

public struct SpriteFrame: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt32?]   // row-major, top→bottom, RGBA 0xRRGGBBAA; nil = transparent
    public init(width: Int, height: Int, pixels: [UInt32?]) {
        self.width = width; self.height = height; self.pixels = pixels
    }
}

public struct SpriteAnimation: Sendable {
    public let fps: Double
    public let frames: [SpriteFrame]
    public init(fps: Double, frames: [SpriteFrame]) { self.fps = fps; self.frames = frames }
}

public struct CatSprites: Sendable {
    public let width: Int
    public let height: Int
    public let animations: [CatAction: SpriteAnimation]
}

public enum SpriteSheetError: Error, CustomStringConvertible {
    case invalid(String)
    public var description: String {
        if case .invalid(let m) = self { return "Invalid sprite sheet: \(m)" }
        return "Invalid sprite sheet"
    }
}

public enum SpriteSheet {
    public static func load(from url: URL) throws -> [CatID: CatSprites] {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cats = root["cats"] as? [String: Any] else {
            throw SpriteSheetError.invalid("missing \"cats\" object")
        }
        var result: [CatID: CatSprites] = [:]
        for id in CatID.allCases {
            guard let cat = cats[id.rawValue] as? [String: Any] else {
                throw SpriteSheetError.invalid("missing cat \(id.rawValue)")
            }
            result[id] = try parseCat(id.rawValue, cat)
        }
        return result
    }

    private static func parseColor(_ s: String) throws -> UInt32 {
        var hex = s
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard let v = UInt32(hex, radix: 16) else { throw SpriteSheetError.invalid("bad colour \(s)") }
        switch hex.count {
        case 6: return (v << 8) | 0xFF
        case 8: return v
        default: throw SpriteSheetError.invalid("bad colour \(s)")
        }
    }

    private static func parseCat(_ name: String, _ cat: [String: Any]) throws -> CatSprites {
        guard let paletteRaw = cat["palette"] as? [String: String],
              let anims = cat["animations"] as? [String: Any] else {
            throw SpriteSheetError.invalid("\(name): missing palette/animations")
        }
        var palette: [Character: UInt32] = [:]
        for (k, v) in paletteRaw {
            guard k.count == 1, let ch = k.first else { throw SpriteSheetError.invalid("\(name): palette key \"\(k)\"") }
            palette[ch] = try parseColor(v)
        }
        var width = 0, height = 0
        var out: [CatAction: SpriteAnimation] = [:]
        for action in CatAction.allCases {
            guard let a = anims[action.rawValue] as? [String: Any],
                  let fps = (a["fps"] as? NSNumber)?.doubleValue, fps > 0,
                  let framesRaw = a["frames"] as? [[String]], !framesRaw.isEmpty else {
                throw SpriteSheetError.invalid("\(name).\(action.rawValue): missing or bad fps/frames")
            }
            var frames: [SpriteFrame] = []
            for rows in framesRaw {
                guard let first = rows.first, !first.isEmpty else {
                    throw SpriteSheetError.invalid("\(name).\(action.rawValue): empty frame")
                }
                let w = first.count, h = rows.count
                if width == 0 { width = w; height = h }
                guard w == width, h == height else {
                    throw SpriteSheetError.invalid("\(name).\(action.rawValue): frame size \(w)x\(h) != \(width)x\(height)")
                }
                var px: [UInt32?] = []
                px.reserveCapacity(w * h)
                for row in rows {
                    guard row.count == w else {
                        throw SpriteSheetError.invalid("\(name).\(action.rawValue): ragged row")
                    }
                    for ch in row {
                        if ch == "." { px.append(nil) }
                        else if let c = palette[ch] { px.append(c) }
                        else { throw SpriteSheetError.invalid("\(name).\(action.rawValue): unknown palette key \"\(ch)\"") }
                    }
                }
                frames.append(SpriteFrame(width: w, height: h, pixels: px))
            }
            out[action] = SpriteAnimation(fps: fps, frames: frames)
        }
        return CatSprites(width: width, height: height, animations: out)
    }

    /// Loads `effects` (e.g. `fightCloud`). Each effect is one animation; its size is `frames[0].width/height`.
    public static func loadEffects(from url: URL) throws -> [String: SpriteAnimation] {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let effects = root["effects"] as? [String: Any] else {
            throw SpriteSheetError.invalid("missing \"effects\" object")
        }
        var out: [String: SpriteAnimation] = [:]
        for (name, raw) in effects {
            guard let e = raw as? [String: Any],
                  let paletteRaw = e["palette"] as? [String: String],
                  let fps = (e["fps"] as? NSNumber)?.doubleValue, fps > 0,
                  let framesRaw = e["frames"] as? [[String]], !framesRaw.isEmpty else {
                throw SpriteSheetError.invalid("effect \(name): missing or bad palette/fps/frames")
            }
            var palette: [Character: UInt32] = [:]
            for (k, v) in paletteRaw {
                guard k.count == 1, let ch = k.first else { throw SpriteSheetError.invalid("effect \(name): palette key \"\(k)\"") }
                palette[ch] = try parseColor(v)
            }
            var frames: [SpriteFrame] = []
            var width = 0, height = 0
            for rows in framesRaw {
                guard let first = rows.first, !first.isEmpty else {
                    throw SpriteSheetError.invalid("effect \(name): empty frame")
                }
                if width == 0 { width = first.count; height = rows.count }
                guard first.count == width, rows.count == height else {
                    throw SpriteSheetError.invalid("effect \(name): frame size mismatch")
                }
                var px: [UInt32?] = []
                for row in rows {
                    guard row.count == width else { throw SpriteSheetError.invalid("effect \(name): ragged row") }
                    for ch in row {
                        if ch == "." { px.append(nil) }
                        else if let c = palette[ch] { px.append(c) }
                        else { throw SpriteSheetError.invalid("effect \(name): unknown palette key \"\(ch)\"") }
                    }
                }
                frames.append(SpriteFrame(width: width, height: height, pixels: px))
            }
            out[name] = SpriteAnimation(fps: fps, frames: frames)
        }
        return out
    }
}
