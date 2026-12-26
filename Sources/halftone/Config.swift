import Foundation

enum Tile: String, Codable {
    case none, `repeat`, mirror
}

/// Every tunable of the halftone look. Missing keys in a config file fall back to these defaults.
struct Config: Codable {
    /// Image to halftone (HEIC/PNG/JPEG/...). Relative paths resolve against the config file's folder.
    var source: String = "cube_prod.heic"

    // Text (knocked out of the dot field)
    var text: String = ""
    /// Font family or PostScript name. Empty = system font at `fontWeight`.
    var font: String = ""
    /// NSFont.Weight raw value: 0.23 medium, 0.3 semibold, 0.4 bold, 0.56 heavy, 0.62 black.
    var fontWeight: Double = 0.4
    /// Text centre, as a fraction of screen width / height (0,0 = top-left).
    var textX: Double = 0.5019
    var textY: Double = 0.8671
    /// Font size as a fraction of screen height.
    var textSize: Double = 0.241
    /// Extra letter spacing, as a fraction of font size.
    var tracking: Double = 0.048
    /// Brightness of dots inside the letters, as a vertical gradient:
    /// `textDimTop` at the cap-height line, `textDimBottom` at the baseline (continues past both).
    var textDimTop: Double = 0.2
    var textDimBottom: Double = 0.7

    // Dot grid
    /// Cell pitch in pixels on a 2880-px-tall screen (scales with resolution). 16.09 = 179 rows, as in the reference.
    var cell: Double = 16.09
    /// Dot size relative to the cell.
    var glyph: Double = 0.55
    /// Grid offset in px on a 2880-px-tall screen (aligns the dither phase with the reference).
    var gridX: Double = -1.05
    var gridY: Double = 7.55
    /// Ordered-dither thresholds: source brightness (0..1) at which the 1st, 2nd, 3rd and 4th cell
    /// of every 2x2 block lights up. Fitted to the reference: 75% fill across most of the stripes.
    var levels: String = "0.114 0.155 0.30 0.955"
    /// Brightness of the faintest dot relative to a full one.
    var minBright: Double = 0.6
    /// Brightness of the brightest dot.
    var maxBright: Double = 0.8
    /// Source brightness above the first level over which dots ramp from minBright to full.
    var brightRange: Double = 0.2
    var saturation: Double = 1.0
    /// Crop: 1 = source fills the screen; 2 = twice as close, and so on.
    var zoom: Double = 1
    /// Point of the source (0..1 across its width / height) shown at the screen centre.
    /// Values outside 0..1 are allowed; past the edge the source's border colour continues.
    var centerX: Double = 0.5
    var centerY: Double = 0.5
    /// What lies past the source's edges: `none` continues the border colour, `repeat` tiles the image,
    /// `mirror` tiles it with every other copy flipped so edges always meet. `zoom` below 1 shows more tiles.
    var tile: Tile = .none
    /// Drift of the source under the dots, in screen heights per second: positive is right / down.
    /// With `tile=none`, the image repeats along the axis it moves on, so it never runs out.
    var moveX: Double = 0
    var moveY: Double = 0
    /// Colour of dots the sweep and embers light where the source is black.
    /// `image` takes it from the source's own colours nearby.
    var accent: String = "#E6283C"
    /// With `accent=image`, how far around each dot to look for colour, as a fraction of screen height.
    var accentBlur: Double = 0.4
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

    // Embers rising from the bottom edge, in the accent colour
    /// Strength. 0 = off; 0.6 gives text at the bottom a solid bed of dots.
    var glow: Double = 0
    /// How far up the glow reaches, as a fraction of screen height.
    var glowHeight: Double = 0.5
    /// Flicker speed. 0 = still.
    var glowSpeed: Double = 1

    var fps: Int = 60
}

/// Built-in settings for known images, matched by file name (case-insensitive) wherever the file lives.
/// They sit between the defaults and the config file, so saved settings and `key=value` still win.
let imagePresets: [String: [String: Any]] = [
    // Raycast's "cube_prod" wallpaper: the crop that lines up with Raycast's own halftone version of it,
    // found by registering the two images against each other.
    "cube_prod.heic": ["zoom": 1.9596, "centerX": 0.5324, "centerY": 0.1246, "text": "Raycast"],
]

func imagePreset(for source: String) -> [String: Any] {
    imagePresets[(source as NSString).lastPathComponent.lowercased()] ?? [:]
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
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("halftone.json")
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

    /// Defaults <- preset for the chosen image <- file <- overrides.
    func load(overrides: [String: String] = [:]) throws -> Config {
        var dict = Self.defaultsDict()
        let file = rawDict()
        let source = overrides["source"] ?? file["source"] as? String ?? Config().source
        for (k, v) in imagePreset(for: source) { dict[k] = v }
        for (k, v) in file { dict[k] = v }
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

    // MARK: saved looks (copies of the config file, in `looks/` next to it)

    /// Where `load` keeps the settings it replaced.
    static let previousLook = "previous"

    private var looksDir: URL { url.deletingLastPathComponent().appendingPathComponent("looks") }

    private func lookURL(_ name: String) throws -> URL {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else {
            throw ConfigError.invalid("'\(name)' can't be used as a look name")
        }
        return looksDir.appendingPathComponent(name + ".json")
    }

    func looks() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: looksDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    /// The settings file as is, once it's known to be usable.
    private func validData() throws -> Data {
        guard FileManager.default.fileExists(atPath: url.path) else { return Data("{}".utf8) }
        let data = try Data(contentsOf: url)
        guard (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            throw ConfigError.invalid("\(url.path) is not valid JSON")
        }
        _ = try load()
        return data
    }

    /// Returns whether a look of that name was replaced.
    func saveLook(_ name: String) throws -> Bool {
        guard name != Self.previousLook else {
            throw ConfigError.invalid("'\(name)' is reserved for the settings `load` replaces; pick another name")
        }
        let look = try lookURL(name)
        let data = try validData()
        let existed = FileManager.default.fileExists(atPath: look.path)
        try FileManager.default.createDirectory(at: looksDir, withIntermediateDirectories: true)
        try data.write(to: look, options: .atomic)
        return existed
    }

    /// Replaces all current settings with the look's, keeping the old ones as `previous`.
    func loadLook(_ name: String) throws {
        let look = try lookURL(name)
        guard FileManager.default.fileExists(atPath: look.path) else {
            let names = looks()
            throw ConfigError.invalid("no look named '\(name)'. " + (names.isEmpty
                ? "Save one with `halftone save NAME`." : "Saved looks: \(names.joined(separator: ", "))"))
        }
        let data = try ConfigStore(url: look).validData()
        let current = (try? Data(contentsOf: url)) ?? Data("{}".utf8)
        guard current != data else { return }
        try current.write(to: lookURL(Self.previousLook), options: .atomic)
        try data.write(to: url, options: .atomic)
    }

    /// Converts "key=value" strings to the type of the default value for that key.
    static func apply(_ overrides: [String: String], to dict: inout [String: Any]) throws {
        let defaults = defaultsDict()
        for (k, v) in overrides {
            guard let def = defaults[k] else { throw ConfigError.badKey(k) }
            if k == "tile", Tile(rawValue: v) == nil { throw ConfigError.badValue(k, v) }
            if def is String { dict[k] = v; continue }
            guard let d = Double(v) else { throw ConfigError.badValue(k, v) }
            dict[k] = d
        }
    }

    func resolve(_ path: String) -> URL {
        let url = absolute(path)
        guard path.contains("\\"), !FileManager.default.fileExists(atPath: url.path) else { return url }
        // A path dragged into the terminal between quotes keeps the shell's escapes: `\'18\ Raster/a.png`.
        let unescaped = absolute(path.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression))
        return FileManager.default.fileExists(atPath: unescaped.path) ? unescaped : url
    }

    private func absolute(_ path: String) -> URL {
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

/// "a b c d" -> four ascending thresholds (missing values repeat the last).
func parseLevels(_ s: String) -> SIMD4<Float> {
    var v = s.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Float($0) }
    if v.isEmpty { v = [0.114, 0.155, 0.30, 0.955] }
    while v.count < 4 { v.append(v.last!) }
    v = Array(v.prefix(4)).sorted()
    return SIMD4(v[0], v[1], v[2], v[3])
}
