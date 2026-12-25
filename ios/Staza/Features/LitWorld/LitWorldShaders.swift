/// Metal source of the lit world: the light ride's city seen from above, drawn flat into map tiles.
/// A string for the same reason as `LightRideShaders`.
enum LitWorldShaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct Style { float4 windowA, windowB, windowC, trail, road, haze; };   // windowA.w: effect
struct Uniforms {
    float4 frame;    // size of the picture in pixels, pixels per point, pixels per metre
    float4 place;    // position in the world's pixels, wrapped, for noise that runs on across tiles
    Style styles[4];
};

static float hash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y);
}
static float fbm(float2 p) {
    float sum = 0, weight = 0.5;
    for (int i = 0; i < 4; i++) { sum += weight * noise(p); p = p * 2.03 + 17; weight *= 0.5; }
    return sum;
}
static float4 toClip(float2 pixel, float depth, constant Uniforms& u) {
    return float4(pixel.x / u.frame.x * 2 - 1, 1 - pixel.y / u.frame.y * 2, depth, 1);
}
// How much of each style lights a place. The sum is how lit it is.
static float4 lightAt(float2 pixel, constant Uniforms& u, texture2d<float> light) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return light.sample(s, pixel / u.frame.xy, level(0));
}
// Where two colours meet, every house and lamp takes one of them; the mix makes the soft edge.
static int pick(float4 light, float seed) {
    float at = seed * (light.x + light.y + light.z + light.w);
    return at < light.x ? 0 : at < light.x + light.y ? 1 : at < light.x + light.y + light.z ? 2 : 3;
}
static float total(float4 light) { return light.x + light.y + light.z + light.w; }
static float3 roadColor(float4 l, constant Uniforms& u) {
    return u.styles[0].road.rgb * l.x + u.styles[1].road.rgb * l.y + u.styles[2].road.rgb * l.z + u.styles[3].road.rgb * l.w;
}

struct ScreenOut { float4 position [[position]]; float2 uv; };
vertex ScreenOut screenVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    ScreenOut out;
    out.position = float4(p * 2 - 1, 0.999, 1);
    out.uv = float2(p.x, 1 - p.y);
    return out;
}

// MARK: Which ride lights what

struct ReachOut { float4 position [[position]]; float2 at; float2 a; float2 b; };
vertex ReachOut reachVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]],
                            const device float4* pieces [[buffer(1)]], constant float& reach [[buffer(2)]]) {
    float4 piece = pieces[instance];
    float2 along = piece.zw - piece.xy;
    float size = length(along);
    along = size > 0.001 ? along / size : float2(1, 0);
    float2 side = float2(-along.y, along.x), corner = float2(id & 1, id >> 1) * 2 - 1;
    float2 pixel = (corner.x < 0 ? piece.xy : piece.zw) + (along * corner.x + side * corner.y) * reach;
    ReachOut out;
    out.position = toClip(pixel, 0, u);
    out.at = pixel; out.a = piece.xy; out.b = piece.zw;
    return out;
}
fragment float4 reachFragment(ReachOut in [[stage_in]], constant float& reach [[buffer(2)]]) {
    float2 along = in.b - in.a, offset = in.at - in.a;
    float d = distance(offset, along * saturate(dot(offset, along) / max(dot(along, along), 0.001))) / reach;
    return 1 - smoothstep(0.30, 1.0, d);
}
struct LayerOut { float4 light [[color(0), index(0)]]; float4 cover [[color(0), index(1)]]; };
fragment LayerOut layerFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]], constant int& style [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float amount = source.sample(s, in.uv).r;
    LayerOut out;
    out.light = float4(style == 0, style == 1, style == 2, style == 3) * amount;
    out.cover = float4(amount);
    return out;
}

// MARK: Ground, water, roads, towns

fragment float4 groundFragment(ScreenOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> light [[texture(0)]]) {
    float2 pixel = in.uv * u.frame.xy, world = (pixel + u.place.xy) / u.frame.z;
    float4 l = lightAt(pixel, u, light);
    float3 color = roadColor(l, u) * (0.006 + 0.030 * fbm(world * 0.03 + 40));
    float near = smoothstep(0.35, 0.9, u.frame.w / u.frame.z);
    if (near > 0) {
        float2 meters = (pixel + u.place.xy) / u.frame.w;
        float crack = 1 - smoothstep(0.0, 0.06, abs(fbm(meters * 0.03) - 0.47));
        color += u.styles[3].windowA.rgb * crack * l.w * 0.10 * near;
        float2 grid = abs(fract(meters / 40) - 0.5) * 40;
        float line = 1 - smoothstep(0.0, 1.4 / u.frame.w + 0.1, 20 - max(grid.x, grid.y));
        color += u.styles[1].windowC.rgb * line * l.y * 0.10 * near;
    }
    return float4(color, 0);
}

struct FlatOut { float4 position [[position]]; float2 at; float4 look; };
vertex FlatOut waterVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device float2* points [[buffer(1)]]) {
    FlatOut out;
    out.position = toClip(points[id], 0.998, u);
    out.at = points[id];
    out.look = 0;
    return out;
}
fragment float4 waterFragment(FlatOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> light [[texture(0)]]) {
    float4 l = lightAt(in.at, u, light);
    float2 world = (in.at + u.place.xy) / u.frame.z;
    float glint = smoothstep(0.72, 0.95, noise(world * float2(0.35, 0.9)));
    float3 color = float3(0.010, 0.016, 0.034) * total(l) + roadColor(l, u) * (0.012 + 0.10 * glint);
    return float4(color, total(l));
}

struct RoadVertex { float4 place; float4 look; };   // xy, side, along (metres); brightness, half width in pixels
vertex FlatOut roadVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device RoadVertex* roads [[buffer(1)]]) {
    RoadVertex v = roads[id];
    FlatOut out;
    out.position = toClip(v.place.xy, 0.997, u);
    out.at = v.place.xy;
    out.look = float4(v.place.zw, v.look.xy);
    return out;
}
fragment float4 roadFragment(FlatOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> light [[texture(0)]]) {
    float4 l = lightAt(in.at, u, light);
    float side = abs(in.look.x), wide = smoothstep(2.0, 6.0, in.look.w / u.frame.z);
    float core = exp(-side * side * 9), body = 1 - smoothstep(0.55, 1.0, side);
    float pools = mix(1.0, 0.45 + 0.55 * pow(0.5 + 0.5 * cos(in.look.y * 0.1496), 2.0), wide);
    return float4(roadColor(l, u) * in.look.z * mix(core * 0.85, 0.20 * pools * body + 0.30 * core, wide), 0);
}

struct SpriteOut { float4 position [[position]]; float2 uv; float3 color; };
vertex SpriteOut lampVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]],
                            const device float4* lamps [[buffer(1)]], texture2d<float> light [[texture(0)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    float4 lamp = lamps[instance];   // xy, half size in pixels, seed
    float4 l = lightAt(lamp.xy, u, light);
    float on = total(l), seed = lamp.w;
    Style style = u.styles[pick(l, fract(seed * 57))];
    float3 tint = seed < 0.5 ? style.windowA.rgb : (seed < 0.9 ? style.windowB.rgb : style.windowC.rgb);
    SpriteOut out;
    // Fewer lamps towards the edge of the light, not only darker ones.
    float shown = smoothstep(seed * 0.7, seed * 0.7 + 0.3, on);
    out.position = shown > 0.01 ? toClip(lamp.xy + corner * lamp.z, 0.5, u) : float4(0, 0, -1, 1);
    out.uv = corner;
    out.color = tint * shown * 0.42;
    return out;
}
fragment float4 spriteFragment(SpriteOut in [[stage_in]]) {
    float d = dot(in.uv, in.uv);
    float glow = exp(-d * 5) * saturate(1 - d), core = exp(-d * 60);
    return float4(in.color * glow + (in.color + min(max(in.color.r, max(in.color.g, in.color.b)), 1.0)) * core * 1.4, 0);
}

// MARK: Buildings, leaning north so their front shows

struct BuildingVertex { float4 place; float4 center; float4 wall; };   // xy in pixels, z in metres; centre, seed, roof; along, length, height, facing
struct BuildingOut { float4 position [[position]]; float4 wall; float z; float4 center [[flat]]; float2 at; };
vertex BuildingOut buildingVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device BuildingVertex* vertices [[buffer(1)]]) {
    BuildingVertex v = vertices[id];
    float lift = v.place.z * u.frame.w * 0.62;
    BuildingOut out;
    // Further south and higher up is closer to the viewer.
    out.position = toClip(v.place.xy - float2(0, lift), 0.9 - 0.8 * saturate((v.place.y + lift * 0.4) / (u.frame.y * 1.4)), u);
    out.wall = v.wall; out.z = v.place.z; out.center = v.center; out.at = v.place.xy;
    return out;
}
fragment float4 buildingFragment(BuildingOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> light [[texture(0)]]) {
    float4 l = lightAt(in.center.xy, u, light);
    float seed = in.center.z, height = in.wall.z, z = clamp(in.z, 0.0, height);
    bool roof = in.center.w > 0.5;
    int index = pick(l, fract(seed * 31));
    Style style = u.styles[index];
    float on = smoothstep(0.05, 0.5, total(l)) * total(l);
    float pixel = 1 / u.frame.w, far = smoothstep(0.5, 1.6, pixel * u.frame.z);
    float awake = 0.16 + 1.7 * pow(fract(seed * 7.3), 5.0);   // some houses sleep, few are bright
    // Solid, so that houses hide what lies behind them.
    float3 color = style.haze.rgb * on * (roof ? 0.55 : 0.5);
    if (roof) {
        float3 hue = index == 1 ? (seed < 0.5 ? style.windowA.rgb : style.windowC.rgb) : style.windowA.rgb;
        color += hue * on * mix(0.022, 0.16 * awake, far);
    } else {
        float2 cell = float2(max(in.wall.y / max(round(in.wall.y / 2.7), 1.0), 0.5), 3.0);
        float2 grid = float2(in.wall.x, z) / cell, id = floor(grid), f = fract(grid), soft = clamp(fwidth(grid), 0.001, 1.0);
        float chance = hash(id + seed * 917 + in.wall.w * 31), tone = hash(id * 1.7 + seed * 311);
        float2 pane = smoothstep(float2(0.22, 0.26) - soft, float2(0.22, 0.26) + soft, f) * (1 - smoothstep(float2(0.78, 0.80) - soft, float2(0.78, 0.80) + soft, f));
        float blur = smoothstep(0.35, 0.9, max(soft.x, soft.y)), quiet = 0.38 + 0.34 * fract(seed * 7.3);
        float window = mix(pane.x * pane.y, 0.30, blur) * mix(step(quiet, chance), 1 - quiet, blur);
        float3 tint = tone < 0.55 ? style.windowA.rgb : (tone < 0.95 ? style.windowB.rgb : style.windowC.rgb);
        float edge = min(min(in.wall.x, in.wall.y - in.wall.x), height - z), rim = 1 - smoothstep(0.0, max(fwidth(edge) * 1.3, 0.12), edge);
        color += style.road.rgb * on * 0.20 * exp(-z / 4.5);
        if (index == 1) {
            float3 hue = seed < 0.5 ? style.windowA.rgb : (seed < 0.85 ? style.windowB.rgb : style.windowC.rgb);
            color += hue * on * (rim * 1.7 + window * 0.25 + 0.10);
        } else if (index == 3) {
            float vein = abs(fbm(float2(in.wall.x + seed * 200, z) * 0.22) - 0.48), crack = 1 - smoothstep(0.0, 0.04 + blur * 0.1, vein);
            color += mix(style.windowA.rgb, style.windowB.rgb, crack) * on * (crack * 2.0 + 0.15) + style.windowB.rgb * window * on * 0.5;
        } else {
            color += tint * window * on * (0.35 + 2.0 * pow(fract(tone * 13.7), 2.5)) * 1.5;
            if (index == 2) color += mix(style.windowA.rgb, style.windowC.rgb, saturate(z / max(height, 8.0))) * 0.14 * on;
        }
    }
    return float4(color, smoothstep(0.0, 0.25, total(l)));
}

// MARK: Rides and visited places

struct TrailVertex { float4 place; float4 look; };   // xy, normal; side, style
struct TrailOut { float4 position [[position]]; float side; int style [[flat]]; };
vertex TrailOut trailVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device TrailVertex* points [[buffer(1)]], constant float& width [[buffer(2)]]) {
    TrailVertex v = points[id];
    TrailOut out;
    out.position = toClip(v.place.xy + v.place.zw * v.look.x * width, 0.996, u);
    out.side = v.look.x;
    out.style = int(v.look.y);
    return out;
}
fragment float4 trailFragment(TrailOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant float& strength [[buffer(1)]]) {
    float side = abs(in.side);
    float core = exp(-side * side * 60), halo = exp(-side * side * 7) * (1 - smoothstep(0.7, 1.0, side));
    float3 trail = u.styles[in.style].trail.rgb;
    // Covers what is below it: a road ridden a hundred times is not a hundred times as bright.
    float cover = saturate(core * 1.4 + halo * 0.45);
    return float4((trail * (halo * 0.34 + core * 1.7) + float3(1) * core * 0.25) * strength, cover * strength);
}

struct MarkIn { float4 place; };   // xy, half size, style
struct MarkOut { float4 position [[position]]; float2 uv; float3 color; };
vertex MarkOut markVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]], const device MarkIn* marks [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    MarkIn mark = marks[instance];
    MarkOut out;
    out.position = toClip(mark.place.xy + corner * mark.place.z, 0.1, u);
    out.uv = corner;
    out.color = mix(u.styles[int(mark.place.w)].windowB.rgb, float3(1), 0.35);
    return out;
}
fragment float4 markFragment(MarkOut in [[stage_in]]) {
    float2 p = abs(in.uv);
    float d = length(p), fall = saturate(1 - d);
    float rays = (exp(-p.x * 34) * exp(-p.y * 3.2) + exp(-p.y * 34) * exp(-p.x * 3.2)) * fall;
    return float4(in.color * (exp(-d * d * 90) * 3 + rays * 2.2 + exp(-d * 9) * 0.5 * fall), 0);
}

// MARK: Bloom and final picture

fragment float4 downFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]], constant float& first [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 t = 1 / float2(source.get_width(), source.get_height());
    float3 c = source.sample(s, in.uv).rgb * 4;
    for (int i = 0; i < 4; i++) c += source.sample(s, in.uv + (float2(i & 1, i >> 1) * 2 - 1) * t).rgb;
    c /= 8;
    if (first > 0) {
        c = select(float3(0), c, isfinite(c));
        float peak = max(c.r, max(c.g, c.b));
        c *= max(peak - 0.45, 0.0) / max(peak, 0.001);
        c = min(c, 14.0);
    }
    return float4(c, 1);
}
fragment float4 upFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 t = 1 / float2(source.get_width(), source.get_height());
    float3 c = source.sample(s, in.uv).rgb * 4;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        if (x == 0 && y == 0) continue;
        c += source.sample(s, in.uv + float2(x, y) * t).rgb * ((x == 0 || y == 0) ? 2 : 1);
    }
    return float4(c / 16, 1);
}
// Cuts the margin off and turns light into a picture that can lie on a dark map.
fragment float4 finalFragment(ScreenOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant float4& crop [[buffer(1)]],
                              texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]],
                              texture2d<float> wide [[texture(2)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = crop.xy + in.uv * crop.zw;
    float4 own = scene.sample(s, uv);
    // Where hundreds of rides lie side by side, the eye closes a little: they keep their colours
    // instead of melting into white. A few rides do not reach this.
    float3 around = wide.sample(s, uv).rgb;
    float exposure = 1 / (1 + 9 * max(max(around.r, max(around.g, around.b)) - 0.35, 0.0));
    float3 c = (own.rgb + bloom.sample(s, uv).rgb * 0.42 * exposure) * 1.15 * exposure;
    c = saturate((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14));
    c = select(1.055 * pow(c, 1 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    float alpha = saturate(max(max(c.r, max(c.g, c.b)), own.a));
    c += (hash(in.position.xy) - 0.5) * 0.010 * alpha;
    return float4(clamp(c, 0.0, alpha), alpha);
}
"""#
}
