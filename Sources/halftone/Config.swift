import Foundation

/// Every tunable of the halftone look. Missing keys in a config file fall back to these defaults.
struct Config: Codable {
    /// Image to halftone (HEIC/PNG/JPEG/...). Relative paths resolve against the config file's folder.
    var source: String = "red_distortion_4.heic"

    // Text (knocked out of the dot field)
    var text: String = "Raycast"
    /// Font family or PostScript name. Empty = system font at `fontWeight`.
    var font: String = ""
    /// NSFont.Weight raw value: 0.23 medium, 0.3 semibold, 0.4 bold, 0.56 heavy, 0.62 black.
    var fontWeight: Double = 0.4
    /// Text centre, as a fraction of screen width / height (0,0 = top-left).
    var textX: Double = 0.5
    var textY: Double = 0.5
    /// Font size as a fraction of screen height.
    var textSize: Double = 0.15
    /// Extra letter spacing, as a fraction of font size.
    var tracking: Double = -0.02
    /// Brightness multiplier for dots inside the letters (0 = black hole, 1 = invisible text).
    var textDim: Double = 0.3

    // Dot grid
    /// Cell pitch in pixels on a 2880-px-tall screen (scales with resolution).
    var cell: Double = 16
    /// Size of the 2x2 glyph relative to the cell.
    var glyph: Double = 0.625
    /// Source brightness below this produces no dots.
    var threshold: Double = 0.16
    var gain: Double = 1.5
    var gamma: Double = 1.0
    /// Brightness of the faintest dot relative to a full one.
    var minBright: Double = 0.35
    var saturation: Double = 1.3
    /// Per-cell randomness of the glyph fill level (gives the ragged "ASCII" texture).
    var jitter: Double = 0.7
    /// Which part of the source to keep when its aspect differs from the screen (0..1).
    var focusX: Double = 0.5
    var focusY: Double = 0.5
    /// Hue used where the source is black but the sweep lights dots anyway.
    var accent: String = "#E6283C"
    var background: String = "#000000"

    // Scanline sweep (live animation; `render --time` picks a frame)
    /// Seconds per loop. 0 disables the sweep.
    var sweepPeriod: Double = 7
    /// Band half-width as a fraction of screen height.
    var sweepWidth: Double = 0.09
    /// Brightness added at the band's core.
    var sweepStrength: Double = 0.45
    /// Direction of travel in degrees (0 = rightwards, 90 = downwards; -50 sweeps across the 40° stripes).
    var sweepAngle: Double = -50

    var fps: Int = 60
}

enum ConfigError: Error, CustomStringConvertible {
    case badKey(String), badValue(String, String), invalid(String)
    var description: String {
        switch self {
        case .badKey(let k): return "unknown setting '\(k)'. Run `halftone config` to list settings."
        case .badValue(let k, let v): return "bad value '\(v)' for '\(k)'"
        case .invalid(let m): return m
        }
    }
}

struct ConfigStore {
    let url: URL

    static var defaultURL: URL {
        if let env = ProcessInfo.processInfo.environment["HALFTONE_CONFIG"] { return URL(fileURLWithPath: env) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/halftone/config.json")
    }

    static func defaultsDict() -> [String: Any] {
        let data = try! JSONEncoder().encode(Config())
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    /// Raw dictionary stored on disk (only what the user set).
    func rawDict() -> [String: Any] {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    /// Defaults <- file <- overrides.
    func load(overrides: [String: String] = [:]) throws -> Config {
        var dict = Self.defaultsDict()
        for (k, v) in rawDict() { dict[k] = v }
        try Self.apply(overrides, to: &dict)
        let data = try JSONSerialization.data(withJSONObject: dict)
        do { return try JSONDecoder().decode(Config.self, from: data) }
        catch { throw ConfigError.invalid("config \(url.path) is invalid: \(error)") }
    }

    func set(_ overrides: [String: String]) throws {
        var dict = rawDict()
        try Self.apply(overrides, to: &dict)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    /// Converts "key=value" strings to the type of the default value for that key.
    static func apply(_ overrides: [String: String], to dict: inout [String: Any]) throws {
        let defaults = defaultsDict()
        for (k, v) in overrides {
            guard let def = defaults[k] else { throw ConfigError.badKey(k) }
            if def is String { dict[k] = v; continue }
            guard let d = Double(v) else { throw ConfigError.badValue(k, v) }
            dict[k] = d
        }
    }

    func resolve(_ path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        return url.deletingLastPathComponent().appendingPathComponent(expanded)
    }
}

func parseHex(_ s: String) -> SIMD3<Float> {
    var hex = s.trimmingCharacters(in: .whitespaces)
    if hex.hasPrefix("#") { hex.removeFirst() }
    guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return SIMD3(0.9, 0.16, 0.24) }
    return SIMD3(Float((v >> 16) & 0xff) / 255, Float((v >> 8) & 0xff) / 255, Float(v & 0xff) / 255)
}
