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
    float2 size;        // drawable px
    float2 srcSize;     // source texture px
    float2 center;      // source point (0..1) at screen centre
    float  zoom;
    float  cell;        // cell pitch px
    float  glyph;       // glyph size / cell
    float  threshold;
    float  gain;
    float  gammaV;
    float  minBright;
    float  maxBright;
    float  saturation;
    float  jitter;
    float  dropout;
    float  textDim;
    float  time;
    float  sweepPeriod;
    float  sweepWidth;
    float  sweepStrength;
    float  sweepAngle;  // radians
    float4 accent;
    float4 background;
};

static uint hash2(uint2 p) {
    uint h = p.x * 1597334677u ^ p.y * 3812015801u;
    h ^= h >> 16; h *= 0x7feb352du;
    h ^= h >> 15; h *= 0x846ca68bu;
    h ^= h >> 16;
    return h;
}

fragment float4 fmain(VOut in [[stage_in]],
                      constant Params &P [[buffer(0)]],
                      texture2d<float> src  [[texture(0)]],
                      texture2d<float> mask [[texture(1)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);

    float2 px = in.pos.xy;                       // top-left origin
    float2 ci = floor(px / P.cell);
    float2 local = (px - ci * P.cell) / P.cell;  // 0..1 inside cell
    float2 cc = (ci + 0.5) * P.cell;             // cell centre px

    // Glyph: a 2x2 block grid centred in the cell.
    float2 gl = (local - 0.5) / P.glyph + 0.5;
    if (any(gl < 0.0) || any(gl >= 1.0)) return P.background;

    // Sample the source, aspect-fill, averaged over the cell via mip level.
    float scale = max(P.size.x / P.srcSize.x, P.size.y / P.srcSize.y) * P.zoom;
    float2 shown = P.size / scale;
    float2 off = P.center * P.srcSize - shown * 0.5;
    float2 suv = (off + cc / scale) / P.srcSize;
    float3 c = src.sample(s, suv, level(log2(max(P.cell / scale, 1.0)))).rgb;

    float mx = max(c.r, max(c.g, c.b));
    float3 hue = c / max(mx, 1e-4);
    hue = mix(P.accent.rgb, hue, smoothstep(0.02, 0.08, mx));
    float hl = dot(hue, float3(0.2126, 0.7152, 0.0722));
    hue = clamp(mix(float3(hl), hue, P.saturation), 0.0, 1.0);

    // Brightness = HSV value so saturated reds read as bright.
    float b = mx;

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

    float v = pow(clamp((b - P.threshold) * P.gain, 0.0, 1.0), P.gammaV);

    // How many of the 4 blocks are lit, with per-cell jitter; which ones via a per-cell random order.
    uint h = hash2(uint2(ci));
    float jit = (float(h & 0xffffu) / 65535.0 - 0.5) * P.jitter;
    int count = v <= 0.0 ? 0 : clamp(int(floor(v * 4.0 + 0.5 + jit)), 0, 4);
    // Whole-cell dropout, strongest in the midtones and gone at full brightness.
    uint h2 = hash2(uint2(ci) + uint2(7919u, 104729u));
    if (float(h2 & 0xffffu) / 65535.0 < P.dropout * (1.0 - v)) count = 0;

    int order[4] = {0, 1, 2, 3};
    uint r = h >> 16;
    for (int i = 3; i > 0; --i) {
        int j = int(r % uint(i + 1)); r /= uint(i + 1);
        int t = order[i]; order[i] = order[j]; order[j] = t;
    }
    int2 sb = int2(gl * 2.0);
    int idx = sb.y * 2 + sb.x;
    int rank = 0;
    for (int i = 0; i < 4; ++i) if (order[i] == idx) rank = i;
    if (rank >= count) return P.background;

    // Text knock-out, quantised to the cell grid.
    float m = mask.sample(s, cc / P.size, level(log2(max(P.cell * 0.5, 1.0)))).r;
    float textF = mix(1.0, P.textDim, smoothstep(0.3, 0.6, m));

    // Dot colour follows brightness linearly; dot fill follows the (gamma-shaped) v above.
    float lin = clamp((b - P.threshold) / max(1.0 - P.threshold, 1e-3), 0.0, 1.0);
    float bright = P.maxBright * mix(P.minBright, 1.0, lin);
    return float4(hue * bright * textF, 1.0);
}
