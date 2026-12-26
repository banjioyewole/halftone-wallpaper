import AppKit

let usage = """
halftone: ASCII-halftone wallpaper renderer

USAGE
  halftone live   [key=value ...]                 Animated wallpaper behind the desktop icons (all displays)
  halftone render [key=value ...] [options]       Render one frame to PNG
      --out FILE        output path (default: out/<source>-halftone.png next to the config)
      --size WxH        pixel size (default: main display's native pixels)
      --time SECONDS    point in the animation to capture (default: 0, no sweep band on screen)
      --set-wallpaper   also set the PNG as the static desktop picture on all displays
  halftone set key=value ...                      Save settings (a running `live` reloads instantly)
  halftone unset key ...                          Revert settings to defaults
  halftone save NAME                              Save the current settings as a look
  halftone load NAME                              Switch to a saved look (`load previous` goes back)
  halftone looks                                  List saved looks
  halftone config                                 Show the effective settings and config path

GLOBAL
  --config FILE     config file (default: $HALFTONE_CONFIG or ./halftone.json)

EXAMPLES
  halftone set source=~/Pictures/art.png text="Ship it"
  halftone render text="Hello" --size 5120x2880 --out hello.png
  halftone render source=art.png --time 3.5
"""

func fail(_ msg: String) -> Never {
    fputs("error: \(msg)\n", stderr)
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first, !["-h", "--help", "help"].contains(command) else { print(usage); exit(0) }
args.removeFirst()

var configURL = ConfigStore.defaultURL
var outPath: String?
var size: (Int, Int)?
var time = 0.0
var setWallpaper = false
var overrides: [String: String] = [:]
var bare: [String] = []

var i = 0
func next(_ flag: String) -> String {
    i += 1
    guard i < args.count else { fail("\(flag) needs a value") }
    return args[i]
}
while i < args.count {
    let a = args[i]
    switch a {
    case "--config": configURL = URL(fileURLWithPath: (next(a) as NSString).expandingTildeInPath)
    case "--out": outPath = next(a)
    case "--time": guard let t = Double(next(a)) else { fail("--time needs seconds") }; time = t
    case "--size":
        let parts = next(a).lowercased().split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { fail("--size wants WIDTHxHEIGHT") }
        size = (parts[0], parts[1])
    case "--set-wallpaper": setWallpaper = true
    default:
        if let eq = a.firstIndex(of: "="), !a.hasPrefix("-") {
            overrides[String(a[..<eq])] = String(a[a.index(after: eq)...])
        } else if a.hasPrefix("-") {
            fail("unknown option \(a)")
        } else {
            bare.append(a)
        }
    }
    i += 1
}

let store = ConfigStore(url: configURL)

// Source paths given on the command line resolve against the current directory, not the config folder.
if let s = overrides["source"] {
    let p = (s as NSString).expandingTildeInPath
    if !p.hasPrefix("/") { overrides["source"] = FileManager.default.currentDirectoryPath + "/" + p }
}

func mainDisplayPixels() -> (Int, Int) {
    let id = CGMainDisplayID()
    if let modes = CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode],
       let best = modes.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }) {
        return (best.pixelWidth, best.pixelHeight)
    }
    return (5120, 2880)
}

do {
    switch command {
    case "live":
        try LiveController(store: store, overrides: overrides).run()

    case "render":
        let cfg = try store.load(overrides: overrides)
        let srcURL = store.resolve(cfg.source)
        let renderer = try Renderer(config: cfg, sourceURL: srcURL)
        let (w, h) = size ?? mainDisplayPixels()
        let out = outPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            ?? store.url.deletingLastPathComponent().appendingPathComponent("out/\(srcURL.deletingPathExtension().lastPathComponent)-halftone.png")
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        try renderer.renderPNG(width: w, height: h, time: time, to: out)
        print("wrote \(out.path) (\(w)x\(h))")
        if setWallpaper {
            for screen in NSScreen.screens {
                try NSWorkspace.shared.setDesktopImageURL(out.standardizedFileURL, for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true,
                ])
            }
            print("set as desktop picture on \(NSScreen.screens.count) display(s)")
        }

    case "set":
        guard !overrides.isEmpty else { fail("nothing to set; use key=value") }
        try store.set(overrides)
        print("saved to \(store.url.path)")

    case "unset":
        var dict = store.rawDict()
        for k in bare { dict.removeValue(forKey: k) }
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]).write(to: store.url, options: .atomic)
        print("saved to \(store.url.path)")

    case "save", "load":
        guard bare.count == 1, overrides.isEmpty else { fail("usage: halftone \(command) NAME") }
        let name = bare[0]
        if command == "save" {
            print(try store.saveLook(name) ? "updated look '\(name)'" : "saved look '\(name)'")
        } else {
            try store.loadLook(name)
            print("loaded look '\(name)'. To go back: halftone load \(ConfigStore.previousLook)")
        }

    case "looks":
        let names = store.looks()
        print(names.isEmpty ? "no saved looks yet; save one with: halftone save NAME" : names.joined(separator: "\n"))

    case "config":
        let cfg = try store.load(overrides: overrides)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        print("# \(store.url.path)\(FileManager.default.fileExists(atPath: store.url.path) ? "" : " (not created yet; showing defaults)")")
        print("# source resolves to \(store.resolve(cfg.source).path)")
        print(String(data: try enc.encode(cfg), encoding: .utf8)!)

    default:
        fail("unknown command '\(command)'\n\n\(usage)")
    }
} catch {
    fail("\(error)")
}
