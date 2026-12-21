# halftone-wallpaper

Turns any image into the halftone style of `ascii_halftone.png`: square dots on a 2×2 ordered-dither grid, colored by the image underneath, with your text knocked out as a dark-to-light gradient. It can draw that live as an animated macOS wallpaper (a scanline sweep at 60 fps) or render still PNGs.

## Quick start

Everything stays in this folder: the build goes in `.build/`, settings in `halftone.json`, and renders in `out/`.

```sh
swift build -c release        # build (once, and again after code changes)
./halftone live               # animated wallpaper on every display (Ctrl-C to stop)
```

Change things while `live` is running (from another terminal) and it reloads in about 0.15 s:

```sh
./halftone set text="Ship it"
./halftone set source=cube_prod.heic
./halftone set textY=0.3 textSize=0.2 font="Helvetica Neue Bold"
./halftone unset textY            # back to default
./halftone config                 # show every setting and its current value
```

Still images (any `key=value` works as a one-off override):

```sh
./halftone render                                   # main display size, out/<source>-halftone.png
./halftone render source=loupe.heic text="Hello" --size 5120x2880 --out hello.png
./halftone render --time 3 --set-wallpaper          # capture mid-sweep and set as the static desktop picture
```

## Settings

`halftone.json` reproduces `ascii_halftone.png`: `source=cube_prod.heic zoom=1.9596 centerX=0.5324 centerY=0.1246` (found by registering the reference against `cube_prod`, correlation 0.92). Every other default (dither thresholds and phase, text size, position and gradient) is fitted to the reference.

| key | default | what it does |
|---|---|---|
| `source` | red_distortion_4.heic | image to convert (HEIC/PNG/JPEG); aspect-filled to the screen |
| `text` | Raycast | text knocked out of the dot field (`""` for none) |
| `font`, `fontWeight` | system, 0.4 (bold) | font name, or system weight (0.56 heavy, 0.62 black) |
| `textX`, `textY` | 0.5019, 0.8671 | text center as a fraction of the screen (defaults match the reference) |
| `textSize`, `tracking` | 0.241, 0.048 | font size as a fraction of screen height; letter spacing |
| `textDimTop`, `textDimBottom` | 0.2, 0.7 | text gradient: dot brightness inside the letters at the cap-height line and at the baseline (continues past both) |
| `cell`, `glyph` | 16.09, 0.55 | dot pitch in pixels at 2880 px tall (179 rows); square dot size within the cell |
| `gridX`, `gridY` | -1.05, 7.55 | grid offset in px at 2880 tall (lines the dither phase up with the reference) |
| `levels` | "0.114 0.155 0.30 0.955" | 2×2 ordered dither: source brightness at which the 1st–4th cell of each block lights (25% → checkerboard → 75% → solid). Between 0.30 and 0.955 you get the 75% pattern |
| `minBright`, `maxBright`, `brightRange` | 0.6, 0.8, 0.2 | dot brightness: faintest (relative), brightest, and how fast it ramps above the first level |
| `saturation` | 1.0 | color punch |
| `zoom`, `centerX`, `centerY` | 1, 0.5, 0.5 | crop: zoom past fill-the-screen, and which source point (0..1, may go past the edge) sits at screen center |
| `accent`, `background` | #E6283C, #000000 | color the sweep uses on black areas; background |
| `sweepPeriod` | 7 | seconds per loop (0 = no animation) |
| `sweepWidth`, `sweepStrength` | 0.09, 0.45 | band size and brightness |
| `sweepAngle` | -50 | direction of travel in degrees; -50 crosses the 40° stripes, 40 runs along them |
| `fps` | 60 | live frame rate |

## How it works

- **Engine:** a single Metal fragment shader (`Sources/halftone/Shader.metal`). Per cell it samples the source's average color at the matching mip level. Brightness (HSV value) is compared against that cell's threshold in the 2×2 dither, and the text mask dims cells inside the letters along a vertical gradient.
- **Live mode:** one borderless window per display at the desktop window level. That puts it above the real wallpaper and below Finder's icons, and it ignores the mouse. It pauses while the desktop is fully covered, rebuilds when displays change, and watches the config file for changes.
- **Why not a dynamic HEIC:** macOS's multi-image HEIC wallpapers switch images on a time-of-day, solar or light/dark schedule, checked only a few times an hour, so they can't play a loop. Apple's moving wallpapers only work for Apple's own videos, so a desktop-level window is the only way to animate. Use `./halftone render --set-wallpaper` to get a static frame that shows on the lock screen and in Mission Control.
