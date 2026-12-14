import Foundation

public enum PetID: String, CaseIterable, Sendable {
    case ginger
    case calico
    case haczi
    case koralinka

    /// Speech bubble text shown when the pet is tapped on the Touch Bar.
    public var speechText: String {
        switch self {
        case .haczi: return "hau"
        case .ginger, .calico, .koralinka: return "miau"
        }
    }

    /// sRGB fur particle color used during fights (visible on pure black Touch Bar).
    public var furRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .ginger:    return (0xE5 / 255.0, 0x8A / 255.0, 0x2E / 255.0)
        case .calico:    return (0xF6 / 255.0, 0xE7 / 255.0, 0xD2 / 255.0)
        case .haczi:     return (0x4C / 255.0, 0x56 / 255.0, 0x6A / 255.0)
        case .koralinka: return (0xE0 / 255.0, 0x84 / 255.0, 0x2D / 255.0)
        }
    }
}

public typealias CatID = PetID

public enum PetPair: String, CaseIterable, Sendable {
    case cats
    case hacziKoralinka

    public var pets: [PetID] {
        switch self {
        case .cats:           return [.ginger, .calico]
        case .hacziKoralinka: return [.haczi, .koralinka]
        }
    }

    public var displayName: String {
        switch self {
        case .cats:           return "Rudy i Biało-rudy"
        case .hacziKoralinka: return "Haczi i Koralinka"
        }
    }

    public var cloudEffectName: String {
        switch self {
        case .cats:           return "fightCloud"
        case .hacziKoralinka: return "fightCloudHaczi"
        }
    }
}

public enum CatAction: String, CaseIterable, Sendable { case sit, walk, run, groom, sleep }

public struct SpriteFrame: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt32?]   // row-major, top→bottom, RGBA 0xRRGGBBAA; nil = transparent
    /// Number of completely transparent rows at the top of the frame.
    public let topPadding: Int

    public init(width: Int, height: Int, pixels: [UInt32?]) {
        self.width = width
        self.height = height
        self.pixels = pixels
        var pad = 0
        if width > 0 && height > 0 && pixels.count == width * height {
            outer: for y in 0..<height {
                let rowStart = y * width
                for x in 0..<width {
                    if pixels[rowStart + x] != nil { break outer }
                }
                pad += 1
            }
        }
        self.topPadding = pad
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

public struct LoadedSprites: Sendable {
    public let pets: [PetID: CatSprites]
    public let effects: [String: SpriteAnimation]

    public func availablePairs() -> [PetPair] {
        PetPair.allCases.filter { pair in
            pair.pets.allSatisfy { pets[$0] != nil }
        }
    }
}

public enum SpriteSheetError: Error, CustomStringConvertible {
    case invalid(String)
    public var description: String {
        if case .invalid(let m) = self { return "Invalid sprite sheet: \(m)" }
        return "Invalid sprite sheet"
    }
}

public enum SpriteSheet {
    /// Parses both pets (`cats`, optional `dogs`/`pets`) and `effects` in a single JSON pass.
    public static func loadAll(from url: URL, requiredPets: [PetID] = [.ginger, .calico]) throws -> LoadedSprites {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SpriteSheetError.invalid("top-level JSON must be an object")
        }
        let pets = try parsePets(from: root, required: requiredPets)
        let effects: [String: SpriteAnimation]
        if let rawEffects = root["effects"] {
            guard let fxDict = rawEffects as? [String: Any] else {
                throw SpriteSheetError.invalid("\"effects\" must be an object")
            }
            effects = try parseEffects(fxDict)
        } else {
            effects = [:]
        }
        return LoadedSprites(pets: pets, effects: effects)
    }

    public static func load(from url: URL) throws -> [CatID: CatSprites] {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SpriteSheetError.invalid("missing \"cats\" object")
        }
        return try parsePets(from: root, required: [.ginger, .calico])
    }

    /// Loads `effects` (e.g. `fightCloud`, `fightCloudHaczi`).
    public static func loadEffects(from url: URL) throws -> [String: SpriteAnimation] {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let effects = root["effects"] as? [String: Any] else {
            throw SpriteSheetError.invalid("missing \"effects\" object")
        }
        return try parseEffects(effects)
    }

    // MARK: shared parsers

    private static func parsePets(from root: [String: Any], required: [PetID]) throws -> [PetID: CatSprites] {
        var combined: [String: Any] = [:]
        var foundGroup = false
        for groupKey in ["cats", "dogs", "pets"] {
            if let group = root[groupKey] as? [String: Any] {
                foundGroup = true
                for (k, v) in group { combined[k] = v }
            }
        }
        guard foundGroup else {
            throw SpriteSheetError.invalid("missing \"cats\" object")
        }
        var result: [PetID: CatSprites] = [:]
        for id in PetID.allCases {
            if let raw = combined[id.rawValue] {
                guard let dict = raw as? [String: Any] else {
                    throw SpriteSheetError.invalid("\(id.rawValue): must be an object")
                }
                result[id] = try parsePet(id.rawValue, dict)
            } else if required.contains(id) {
                throw SpriteSheetError.invalid("missing pet \(id.rawValue)")
            }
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

    private static func parsePalette(_ label: String, _ paletteRaw: [String: String]) throws -> [Character: UInt32] {
        guard !paletteRaw.isEmpty else {
            throw SpriteSheetError.invalid("\(label): empty palette")
        }
        var palette: [Character: UInt32] = [:]
        for (k, v) in paletteRaw {
            guard k.count == 1, let ch = k.first, ch != "." else {
                throw SpriteSheetError.invalid("\(label): bad palette key \"\(k)\"")
            }
            palette[ch] = try parseColor(v)
        }
        return palette
    }

    private static func parseFrames(
        _ label: String,
        _ framesRaw: [[String]],
        palette: [Character: UInt32],
        expectedSize: inout (Int, Int)?
    ) throws -> [SpriteFrame] {
        var frames: [SpriteFrame] = []
        frames.reserveCapacity(framesRaw.count)
        for rows in framesRaw {
            guard let first = rows.first, !first.isEmpty else {
                throw SpriteSheetError.invalid("\(label): empty frame")
            }
            let w = first.count, h = rows.count
            if let (ew, eh) = expectedSize {
                guard w == ew, h == eh else {
                    throw SpriteSheetError.invalid("\(label): frame size \(w)x\(h) != \(ew)x\(eh)")
                }
            } else {
                expectedSize = (w, h)
            }
            var px: [UInt32?] = []
            px.reserveCapacity(w * h)
            for row in rows {
                guard row.count == w else {
                    throw SpriteSheetError.invalid("\(label): ragged row")
                }
                for ch in row {
                    if ch == "." { px.append(nil) }
                    else if let c = palette[ch] { px.append(c) }
                    else { throw SpriteSheetError.invalid("\(label): unknown palette key \"\(ch)\"") }
                }
            }
            frames.append(SpriteFrame(width: w, height: h, pixels: px))
        }
        return frames
    }

    private static func parsePet(_ name: String, _ cat: [String: Any]) throws -> CatSprites {
        guard let paletteRaw = cat["palette"] as? [String: String],
              let anims = cat["animations"] as? [String: Any] else {
            throw SpriteSheetError.invalid("\(name): missing palette/animations")
        }
        let palette = try parsePalette(name, paletteRaw)
        var expectedSize: (Int, Int)? = nil
        var out: [CatAction: SpriteAnimation] = [:]
        for action in CatAction.allCases {
            let label = "\(name).\(action.rawValue)"
            guard let a = anims[action.rawValue] as? [String: Any],
                  let fps = (a["fps"] as? NSNumber)?.doubleValue, fps > 0,
                  let framesRaw = a["frames"] as? [[String]], !framesRaw.isEmpty else {
                throw SpriteSheetError.invalid("\(label): missing or bad fps/frames")
            }
            let frames = try parseFrames(label, framesRaw, palette: palette, expectedSize: &expectedSize)
            out[action] = SpriteAnimation(fps: fps, frames: frames)
        }
        let (w, h) = expectedSize ?? (0, 0)
        return CatSprites(width: w, height: h, animations: out)
    }

    private static func parseEffects(_ effects: [String: Any]) throws -> [String: SpriteAnimation] {
        var out: [String: SpriteAnimation] = [:]
        for (name, raw) in effects {
            let label = "effect \(name)"
            guard let e = raw as? [String: Any],
                  let paletteRaw = e["palette"] as? [String: String],
                  let fps = (e["fps"] as? NSNumber)?.doubleValue, fps > 0,
                  let framesRaw = e["frames"] as? [[String]], !framesRaw.isEmpty else {
                throw SpriteSheetError.invalid("\(label): missing or bad palette/fps/frames")
            }
            let palette = try parsePalette(label, paletteRaw)
            var expectedSize: (Int, Int)? = nil
            let frames = try parseFrames(label, framesRaw, palette: palette, expectedSize: &expectedSize)
            out[name] = SpriteAnimation(fps: fps, frames: frames)
        }
        return out
    }
}
