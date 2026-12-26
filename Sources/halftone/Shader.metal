#include <metal_stdlib>
using namespace metal;

struct VOut { float4 pos [[position]]; };

vertex VOut vmain(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

struct Params {
    float4 accent;
    float4 background;
    float4 levels;      // brightness at which the 1st..4th cell of each 2x2 block lights
    float2 size;        // drawable px
    float2 srcSize;     // source texture px
    float2 center;      // source point (0..1) at screen centre
    float2 gridOffset;  // px
    float  zoom;
    float  cell;        // cell pitch px
    float  glyph;       // dot size / cell
    float  minBright;
    float  maxBright;
    float  brightRange;
    float  saturation;
    float  textTop;     // cap-height line, px
    float  textBase;    // baseline, px
    float  dimTop;
    float  dimBottom;
    float  time;
    float  sweepPeriod;
    float  sweepWidth;
    float  sweepStrength;
    float  sweepAngle;  // radians
    float  glow;        // ember strength, 0 = off
    float  glowHeight;  // fraction of screen height
    float  glowTime;    // seconds * speed, wraps at 512
    float  accentBlur;  // take the accent from the source, blurred by this fraction of screen height; 0 = use `accent`
};

static float hash(int2 p) {
    uint h = uint(p.x) * 1597334677u ^ uint(p.y & 255) * 3812015801u;  // y repeats every 256 so the scroll loops cleanly
    h ^= h >> 15; h *= 0x7feb352du;
    h ^= h >> 15;
    return float(h & 0xffffu) / 65535.0;
}

static float noise(float2 p) {
    int2 i = int2(floor(p));
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + int2(1, 0)), f.x),
               mix(hash(i + int2(0, 1)), hash(i + int2(1, 1)), f.x), f.y);
}

// Colour at full brightness, in w how much there was to go on. Near-black is background, whatever its tint.
static float4 vividColour(float3 c) {
    c = max(c - 0.045, 0.0);
    float mx = max(c.r, max(c.g, c.b));
    float found = smoothstep(0.004, 0.03, mx);
    c /= max(mx, 1e-4);
    // Blended hues go grey, so win most of the saturation back, except where the source is grey itself.
    float mn = min(c.r, min(c.g, c.b));
    float3 vivid = (c - mn) / max(1.0 - mn, 1e-4);
    return float4(mix(c, vivid, 0.8 * smoothstep(0.1, 0.35, 1.0 - mn)), found);
}

// Colour of the source around `uv`, as if the art were lighting the spot. Black only darkens an average,
// so scaling back up recovers the hue of whatever is near. Failing that, the whole image's, then the accent.
static float3 nearbyColour(texture2d<float> src, sampler s, float2 uv, float radius, constant Params &P) {
    float3 sum = 0.0;
    float total = 0.0;
    float lod = log2(max(radius * 0.5, 1.0));
    for (int y = -3; y <= 3; y++)
        for (int x = -3; x <= 3; x++) {
            float2 o = float2(x, y) * 0.5;  // in radii
            float w = exp(-dot(o, o));
            sum += w * src.sample(s, uv + o * radius / P.srcSize, level(lod)).rgb;
            total += w;
        }
    float4 near = vividColour(sum / total);
    float4 all = vividColour(src.sample(s, float2(0.5), level(16.0)).rgb);
    return mix(mix(P.accent.rgb, all.rgb, all.w), near.rgb, near.w);
}

// 2x2 ordered dither, order and phase fitted to Raycast's halftone wallpaper ([row & 1][col & 1]):
// 1 lit = top-right of each block, 2 = checkerboard, 3 = full row + every-other row, 4 = solid.
constant int ditherRank[2][2] = { {2, 0}, {1, 3} };

fragment float4 fmain(VOut in [[stage_in]],
                      constant Params &P [[buffer(0)]],
                      texture2d<float> src  [[texture(0)]],
                      texture2d<float> mask [[texture(1)]],
                      sampler srcSampler    [[sampler(0)]]) {  // clamps, repeats or mirrors, per `tile`
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);

    float2 px = in.pos.xy - P.gridOffset;        // top-left origin
    float2 ci = floor(px / P.cell);
    float2 local = (px - ci * P.cell) / P.cell;  // 0..1 inside cell
    float2 cc = (ci + 0.5) * P.cell + P.gridOffset;  // cell centre, screen px

    // Solid square dot centred in the cell.
    if (any(abs(local - 0.5) * 2.0 >= P.glyph)) return P.background;

    // Sample the source, aspect-fill, averaged over the cell via mip level.
    float scale = max(P.size.x / P.srcSize.x, P.size.y / P.srcSize.y) * P.zoom;
    float2 shown = P.size / scale;
    float2 off = P.center * P.srcSize - shown * 0.5;
    float2 suv = (off + cc / scale) / P.srcSize;
    float3 c = src.sample(srcSampler, suv, level(log2(max(P.cell / scale, 1.0)))).rgb;

    float mx = max(c.r, max(c.g, c.b));
    // Brightness = HSV value so saturated reds read as bright.
    float b = mx;
    float g = 0.0;

    // Embers: accent-coloured light rising from the bottom edge, so text there has dots to be cut from.
    if (P.glow > 0.0) {
        float2 q = cc / P.size.y;
        float n = 0.65 * noise(q * float2(5.0, 4.0) + float2(0.0, P.glowTime * 0.5))
                + 0.35 * noise(q * float2(13.0, 9.0) + float2(40.0, P.glowTime));
        float h = (1.0 - q.y) / max(P.glowHeight, 1e-3);  // 0 at the bottom edge, 1 at the glow's top
        g = P.glow * (1.0 - smoothstep(0.35, 1.0, h + (n - 0.5) * 0.7));
        b = max(b, g);
    }

    // Scanline sweep: a soft band, perpendicular to the travel direction, crossing the screen once per period.
    if (P.sweepPeriod > 0.0 && P.sweepStrength > 0.0) {
        float2 dir = float2(cos(P.sweepAngle), sin(P.sweepAngle));
        float2 q = cc / P.size.y;
        float2 ext = P.size / P.size.y;
        float p0 = dot(float2(0, 0), dir), p1 = dot(float2(ext.x, 0), dir);
        float p2 = dot(float2(0, ext.y), dir), p3 = dot(ext, dir);
        float pmin = min(min(p0, p1), min(p2, p3)), pmax = max(max(p0, p1), max(p2, p3));
        float w = max(P.sweepWidth, 1e-3);
        float phase = fract(P.time / P.sweepPeriod);
        float pos = mix(pmin - 3.0 * w, pmax + 3.0 * w, phase);
        float d = (dot(q, dir) - pos) / w;
        b += P.sweepStrength * exp(-d * d);
    }

    // Ordered dither: each cell of the 2x2 block has its own brightness threshold.
    int2 par = int2(ci) & 1;
    if (b <= P.levels[ditherRank[par.y][par.x]]) return P.background;

    // Colour: the source's own hue, or the accent where the source is black or the embers cover it.
    float3 accent = P.accent.rgb;
    if (P.accentBlur > 0.0 && (mx < 0.115 || (g > 0.0 && mx < 0.5)))
        accent = nearbyColour(src, srcSampler, suv, P.accentBlur * P.size.y / scale, P);
    float2 dark = P.accentBlur > 0.0 ? float2(0.09, 0.115) : float2(0.02, 0.08);
    float3 hue = mix(accent, c / max(mx, 1e-4), smoothstep(dark.x, dark.y, mx));
    float hl = dot(hue, float3(0.2126, 0.7152, 0.0722));
    hue = clamp(mix(float3(hl), hue, P.saturation), 0.0, 1.0);
    hue = mix(hue, accent, clamp(g * 2.0, 0.0, 1.0) * (1.0 - smoothstep(0.1, 0.5, mx)));

    // Text knock-out, quantised to the cell grid, dimmed on a vertical gradient (cap line -> baseline).
    float m = mask.sample(s, cc / P.size, level(log2(max(P.cell * 0.5, 1.0)))).r;
    float t = (cc.y - P.textTop) / max(P.textBase - P.textTop, 1.0);
    float dim = clamp(mix(P.dimTop, P.dimBottom, t), 0.0, 1.0);
    float textF = mix(1.0, dim, smoothstep(0.3, 0.6, m));

    float bright = P.maxBright * mix(P.minBright, 1.0, clamp((b - P.levels.x) / max(P.brightRange, 1e-3), 0.0, 1.0));
    return float4(hue * bright * textF, 1.0);
}
