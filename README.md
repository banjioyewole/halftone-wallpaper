# halftone-wallpaper

Turns any image into the ASCII-halftone style of `ascii_halftone.png`: a grid of 2×2 pixel glyphs, colored by the image underneath, with your text knocked out as dimmed dots. It can draw that live as an animated macOS wallpaper (a scanline sweep at 60 fps) or render still PNGs.

## Quick start

```sh
scripts/install.sh            # builds, installs ~/.local/bin/halftone, seeds ~/.config/halftone/config.json
halftone live                 # animated wallpaper on every display (Ctrl-C to stop)
scripts/install.sh --agent    # optional: start `halftone live` at every login
scripts/install.sh --remove   # undo the login agent
```

Change things while `live` is running and it reloads in about 0.15 s:

```sh
halftone set text="Ship it"
halftone set source=~/Pictures/raycast/cube_prod.heic
halftone set textY=0.3 textSize=0.2 font="Helvetica Neue Bold"
halftone unset textY            # back to default
halftone config                 # show every setting and its current value
```

Still images (any `key=value` works as a one-off override):

```sh
halftone render                                   # main display size, out/<source>-halftone.png
halftone render source=loupe.heic text="Hello" --size 5120x2880 --out hello.png
halftone render --time 3 --set-wallpaper          # capture mid-sweep and set as the static desktop picture
```

## Settings

| key | default | what it does |
|---|---|---|
| `source` | red_distortion_4.heic | image to convert (HEIC/PNG/JPEG); aspect-filled to the screen |
| `text` | Raycast | text knocked out of the dot field (`""` for none) |
| `font`, `fontWeight` | system, 0.4 (bold) | font name, or system weight (0.56 heavy, 0.62 black) |
| `textX`, `textY` | 0.5, 0.5 | text center as a fraction of the screen |
| `textSize`, `tracking` | 0.15, -0.02 | font size as a fraction of screen height; letter spacing |
| `textDim` | 0.3 | brightness of dots inside the letters |
| `cell`, `glyph` | 16, 0.625 | dot pitch in pixels at 2880 px tall; glyph size within the cell |
| `threshold`, `gain`, `gamma` | 0.16, 1.5, 1.0 | how source brightness maps to dot fill |
| `minBright`, `saturation`, `jitter` | 0.35, 1.3, 0.7 | faint-dot brightness, color punch, ragged-glyph randomness |
| `focusX`, `focusY` | 0.5, 0.5 | which part of the source to keep when cropping |
| `accent`, `background` | #E6283C, #000000 | color the sweep uses on black areas; background |
| `sweepPeriod` | 7 | seconds per loop (0 = no animation) |
| `sweepWidth`, `sweepStrength` | 0.09, 0.45 | band size and brightness |
| `sweepAngle` | -50 | direction of travel in degrees; -50 crosses the 40° stripes, 40 runs along them |
| `fps` | 60 | live frame rate |

## How it works

- **Engine:** a single Metal fragment shader (`Sources/halftone/Shader.metal`). Per cell it samples the source's average color at the matching mip level. Brightness (HSV value) decides how many of the 2×2 blocks light up, a per-cell random order decides which ones, and the text mask dims the cells inside the letters.
- **Live mode:** one borderless window per display at the desktop window level. That puts it above the real wallpaper and below Finder's icons, and it ignores the mouse. It pauses while the desktop is fully covered, rebuilds when displays change, and watches the config file for changes.
- **Why not a dynamic HEIC:** macOS's multi-image HEIC wallpapers switch images on a time-of-day, solar or light/dark schedule, checked only a few times an hour, so they can't play a loop. Apple's moving wallpapers only work for Apple's own videos, so a desktop-level window is the only way to animate. Use `render --set-wallpaper` to get a static frame that shows on the lock screen and in Mission Control.
