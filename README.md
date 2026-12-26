# halftone-wallpaper

Turns any image into the style of Raycast's halftone wallpaper: square dots on a 2×2 ordered-dither grid, colored by the image underneath, with your text knocked out as a dark-to-light gradient. It can draw that live as an animated macOS wallpaper (a scanline sweep at 60 fps) or render still PNGs.

## Quick start

Everything stays in this folder: the build goes in `.build/`, settings in `halftone.json`, and renders in `out/`.

```sh
swift build -c release                    # build (once, and again after code changes)
./halftone set source=/path/to/art.png    # pick an image
./halftone live                           # animated wallpaper on every display (Ctrl-C to stop)
```

Change things while `live` is running (from another terminal) and it reloads in about 0.15 s:

```sh
./halftone set text="Ship it"
./halftone set source=/path/to/other.png
./halftone set textY=0.3 textSize=0.2 font="Helvetica Neue Bold"
./halftone unset textY            # back to default
./halftone config                 # show every setting and its current value
```

Still images (any `key=value` works as a one-off override):

```sh
./halftone render                                   # main display size, out/<source>-halftone.png
./halftone render source=art.png text="Hello" --size 5120x2880 --out hello.png
./halftone render --time 3 --set-wallpaper          # capture mid-sweep and set as the static desktop picture
```

## Saved looks

Save the current settings under a name and switch back to them later. A running `live` changes over right away.

```sh
./halftone save xmas        # saves again over the same name to update it
./halftone load xmas
./halftone load previous    # back to what you had before the last load
./halftone looks            # list them
```

`load` replaces every setting, not just the ones that differ. Looks are JSON files in `looks/`; delete a file to remove its look. They aren't tracked by git, and they point to your images rather than copying them.

## Use your own image

Render a PNG from any HEIC, PNG or JPEG:

```sh
./halftone render source=/path/to/art.png --size 5120x2880 --out out/art.png
```

The image fills the frame, centered, with no text. Add `text="Hello"` for text, or `zoom`, `centerX` and `centerY` to crop. `render` never changes your saved settings, but it does start from them, so anything you've saved in `halftone.json` applies too.

Paths dragged into the terminal work with or without quotes around them. If a path isn't found as written, it's tried again with the shell's backslashes removed.

Convert several images at once (zsh):

```sh
for f in *.heic; do
  ./halftone render source="$f" --out "out/${f:r}-halftone.png"
done
```

Use an image as the live wallpaper (saved to `halftone.json`):

```sh
./halftone set source=/path/to/art.png
./halftone live
```

### Too many or too few dots

Brighter parts of your image get more dots, and dark parts stay black. `levels` controls how bright is bright enough:

![Dot patterns produced by three levels settings across a black-to-bright strip](docs/levels.svg)

- **Dots fill the background?** Use higher numbers: `levels="0.25 0.35 0.5 0.955"`
- **Only a few stray dots?** Raise just the first number, keeping it below the second: `levels="0.14 0.155 0.30 0.955"`
- **Faint details missing?** Use lower numbers: `levels="0.05 0.09 0.2 0.8"`

```sh
./halftone render source=/path/to/art.png levels="0.05 0.09 0.2 0.8"
```

The four numbers are where each denser pattern starts, from 0 (black) to 1 (full brightness): sparse dots, checkerboard, mostly filled, solid. To fine-tune, start with the first one, since everything darker than it stays black.

## Text over dark images

Text is cut out of the dots, so it disappears where the image is black. Embers along the bottom edge give it something to be cut from:

```sh
./halftone set text="merry christmas" glow=0.6 glowHeight=0.4   # glow=0 turns them off
./halftone set accent=image                                     # color them from the art nearby
```

If the tops of the letters fade out, raise `glowHeight` or lower the text with a larger `textY`. If the bottoms do, lower `textDimBottom`.

## Tiling and motion

```sh
./halftone set tile=repeat zoom=0.25           # a grid of small copies
./halftone set tile=mirror moveX=0.02          # drift right, one screen height every 50 seconds
./halftone set moveX=-0.03 moveY=0.01          # left and slightly down
./halftone unset tile zoom moveX moveY         # back to one still image
```

The dots and text stay put while the image moves beneath them. If a repeated image shows a hard seam, use `tile=mirror`. A moving image wraps around even with `tile=none`, so set `moveX=0 moveY=0` to keep a single copy on screen.

## Recreate the Raycast wallpaper

No images are included in this repo. Download the `cube_prod.heic` wallpaper from Raycast, put it in this folder, and run `./halftone live` or `./halftone render`. It's the default `source`, so there's nothing to set.

Any file named `cube_prod.heic`, in any folder, gets a built-in preset that lines it up with Raycast's halftone version: `zoom=1.9596 centerX=0.5324 centerY=0.1246 text=Raycast`. Your own settings override it. Presets live in `imagePresets` in `Sources/halftone/Config.swift`; add an entry there to give another image its own defaults.

## Settings

Settings apply in this order, later ones winning: defaults, the image's preset, `halftone.json`, then `key=value` on the command line. `halftone.json` is created by `./halftone set` and isn't tracked by git. The dot pattern and text defaults were fitted to Raycast's halftone wallpaper, called "the reference" below.

| key | default | what it does |
|---|---|---|
| `source` | cube_prod.heic | image to convert (HEIC/PNG/JPEG); aspect-filled to the screen |
| `text` | none | text knocked out of the dot field (`""` for none) |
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
| `tile` | none | what lies past the image's edges: `none` continues the border color, `repeat` tiles the image, `mirror` flips every other copy so edges always meet. `zoom` sets the tile size: 0.5 is half of fill-the-screen |
| `moveX`, `moveY` | 0, 0 | drift of the image under the dots, in screen heights per second: positive is right / down, negative left / up. With `tile=none` the image repeats along the axis it moves on, so it never runs out |
| `accent`, `background` | #E6283C, #000000 | color of the sweep and embers over black areas, or `image` to pick it up from the art nearby; background |
| `accentBlur` | 0.4 | with `accent=image`, how far around each dot to look for color, as a fraction of screen height. Lower follows the art more closely, higher is smoother |
| `sweepPeriod` | 7 | seconds per loop (0 = no animation) |
| `sweepWidth`, `sweepStrength` | 0.09, 0.45 | band size and brightness |
| `sweepAngle` | -50 | direction of travel in degrees; -50 crosses the 40° stripes, 40 runs along them |
| `glow`, `glowHeight`, `glowSpeed` | 0, 0.5, 1 | embers rising from the bottom in the `accent` color, which make text visible over dark images: strength (0 = off, try 0.6), height as a fraction of the screen, flicker speed |
| `fps` | 60 | live frame rate |

## How it works

- **Engine:** a single Metal fragment shader (`Sources/halftone/Shader.metal`). Per cell it samples the source's average color at the matching mip level. Brightness (HSV value) is compared against that cell's threshold in the 2×2 dither, and the text mask dims cells inside the letters along a vertical gradient.
- **Live mode:** one borderless window per display at the desktop window level. That puts it above the real wallpaper and below Finder's icons, and it ignores the mouse. It pauses while the desktop is fully covered, draws only when something changes if the sweep, embers and motion are off, rebuilds when displays change, and watches the config file for changes.
- **Why not a dynamic HEIC:** macOS's multi-image HEIC wallpapers switch images on a time-of-day, solar or light/dark schedule, checked only a few times an hour, so they can't play a loop. Apple's moving wallpapers only work for Apple's own videos, so a desktop-level window is the only way to animate. Use `./halftone render --set-wallpaper` to get a static frame that shows on the lock screen and in Mission Control.
