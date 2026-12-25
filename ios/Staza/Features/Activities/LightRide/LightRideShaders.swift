/// Metal source of the light ride, compiled when the scene opens. It is a string and not a `.metal`
/// file so the project also builds on machines without Xcode's separate Metal Toolchain download.
enum LightRideShaders {
    static let source = scene + LightRideMomentShaders.source

    private static let scene = #"""
#include <metal_stdlib>
using namespace metal;

constant int EFFECT_NEON = 1;
constant int EFFECT_AURORA = 2;
constant int EFFECT_EMBER = 3;

struct Uniforms {
    float4x4 viewProjection;
    float4 camera;       // xyz, time
    float4 right;        // xyz, tan(fov/2) * aspect
    float4 up;           // xyz, tan(fov/2)
    float4 forward;      // xyz, haze density
    float4 rider;        // xyz, ridden metres
    float4 field;        // minimum xy, 1 / size
    float4 windowA;      // rgb, effect
    float4 windowB;      // rgb, rise: 0 riding, 1 seen from above
    float4 windowC;      // rgb, number of waves
    float4 trail;
    float4 road;
    float4 haze;
    float4 skyTop;
    float4 scale;        // field: metres of a full arrival, metres of a full distance; pace of the wave, picture brightness
    float4 view;         // overview strength, camera height, ground half size, rider pulse
    float4 waves[8];     // two each: place xy, radius, front strength; reach
};

struct BuildingVertex { float3 position; float3 center; float4 wall; float2 normal; };
struct RoadVertex { float4 place; float2 look; };
struct TrailVertex { float4 place; float4 look; };

// The one place that moves the world. Bending it upwards or closing it to a planet goes here.
static float4 toClip(float3 world, constant Uniforms& u) {
    // Relative to the camera: exact also 50 km away from the origin.
    return u.viewProjection * float4(world - u.camera.xyz, 1);
}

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

struct Light { float age; float reach; float lit; float front; };
static Light lightFrom(float arrival, float away, constant Uniforms& u) {
    float pace = u.scale.z;
    Light l;
    l.age = u.rider.w - arrival;
    l.reach = 1 - smoothstep(260.0, 820.0, away);
    l.lit = smoothstep(0.0, 70.0 * pace, l.age) * l.reach;
    l.front = exp(-max(l.age, 0.0) / (42 * pace)) * smoothstep(-22.0 * pace, 16.0 * pace, l.age) * l.reach / sqrt(pace);
    return l;
}
static Light lightAt(float2 place, constant Uniforms& u, texture2d<float> field) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 v = field.sample(s, (place - u.field.xy) * u.field.zw) * u.scale.xyxy;
    // First pass of the ride, and a later one that comes closer.
    Light l = lightFrom(v.x, v.y, u), again = lightFrom(v.z, v.w, u);
    float front = max(l.front, again.front);
    if (again.lit > l.lit) l = again;
    // Waves from start gates and finds run in circles.
    for (int i = 0; i < int(u.windowC.w); i++) {
        float4 wave = u.waves[i * 2];
        float reach = u.waves[i * 2 + 1].x, away = distance(place, wave.xy), age = wave.z - away;
        float inside = 1 - smoothstep(reach * 0.5, reach, away), lit = smoothstep(0.0, 90.0, age) * inside * u.waves[i * 2 + 1].y;
        front = max(front, exp(-max(age, 0.0) / (30 + wave.z * 0.09)) * smoothstep(-26.0, 12.0, age) * inside * wave.w);
        if (lit > l.lit) { l.lit = lit; l.age = age; l.reach = inside; }
    }
    l.front = front;
    return l;
}

static float3 hazed(float3 color, float3 world, constant Uniforms& u) {
    float amount = 1 - exp(-distance(world, u.camera.xyz) * u.forward.w);
    // Ends in the sky's own horizon colour, so no line shows between ground and sky.
    return mix(color, u.haze.rgb + u.road.rgb * 0.05 * amount * amount, amount);
}
static float3 riderLight(float3 world, float3 normal, constant Uniforms& u) {
    float3 d = u.rider.xyz + float3(0, 0, 7) - world;
    float squared = dot(d, d);
    return u.trail.rgb * saturate(dot(normal, d / sqrt(squared)) * 0.85 + 0.15) * 200 / (squared + 200);
}

// MARK: Sky

struct ScreenOut { float4 position [[position]]; float2 uv; };
vertex ScreenOut screenVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    ScreenOut out;
    out.position = float4(p * 2 - 1, 1, 1);
    out.uv = float2(p.x, 1 - p.y);
    return out;
}
static float3 aurora(float angle, float h, constant Uniforms& u) {
    float fold = fbm(float2(angle * 1.4 + u.camera.w * 0.05, u.camera.w * 0.08)) * 2 - 1;
    float3 light = 0;
    for (int i = 0; i < 3; i++) {
        float base = 0.10 + 0.10 * i + fold * 0.10 + 0.03 * sin(angle * (2 + i) + u.camera.w * 0.4);
        float above = h - base;
        float curtain = above > 0 ? exp(-above * 9) : exp(above * 70);
        float rays = 0.45 + 0.55 * noise(float2(angle * 26 + fold * 9 + i * 31, u.camera.w * 0.5));
        light += mix(u.windowA.rgb, u.windowC.rgb, saturate(above * 4 + 0.15 * i)) * curtain * rays * 0.30;
    }
    return light;
}
fragment float4 skyFragment(ScreenOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 ndc = float2(in.uv.x, 1 - in.uv.y) * 2 - 1;
    float3 ray = normalize(u.forward.xyz + u.right.xyz * ndc.x * u.right.w + u.up.xyz * ndc.y * u.up.w);
    float h = max(ray.z, 0.0);
    float3 color = mix(u.haze.rgb, u.skyTop.rgb, smoothstep(0.0, 0.42, h));
    color += u.road.rgb * 0.05 * exp(-h * 14);
    if (h > 0.02) {
        float2 dome = float2(atan2(ray.y, ray.x) * 57, asin(ray.z) * 57) * 1.6;
        float star = hash(floor(dome));
        float2 local = fract(dome) - 0.5;
        float twinkle = 0.7 + 0.3 * sin(u.camera.w * 2 + star * 90);
        color += smoothstep(0.985, 1.0, star) * exp(-dot(local, local) * 60) * twinkle * smoothstep(0.02, 0.2, h) * 0.9;
    }
    int effect = int(u.windowA.w);
    if (effect == EFFECT_AURORA) {
        float around = atan2(ray.y, ray.x), seam = smoothstep(M_PI_F - 0.6, M_PI_F, around);
        float3 light = aurora(around * 4, h, u);
        // Due west the angle jumps by a full turn: fade over to the other side before it does.
        if (seam > 0) light = mix(light, aurora((around - 2 * M_PI_F) * 4, h, u), seam);
        color += light;
    } else if (effect == EFFECT_EMBER) {
        color += u.road.rgb * 0.10 * fbm(ray.xy * 5 / (h + 0.25) + u.camera.w * 0.04) * exp(-h * 4);
    }
    return float4(color, 1);
}

// MARK: Ground, water, roads

struct FlatOut { float4 position [[position]]; float3 world; float4 look; };
vertex FlatOut groundVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    FlatOut out;
    out.world = float3(u.camera.xy + corner * u.view.z, 0);
    out.position = toClip(out.world, u);
    out.look = 0;
    return out;
}
fragment float4 groundFragment(FlatOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> field [[texture(0)]]) {
    Light l = lightAt(in.world.xy, u, field);
    float fine = 1 - smoothstep(0.15, 0.6, max(fwidth(in.world.x), fwidth(in.world.y)) * 0.02);   // no noise finer than a pixel
    float3 color = u.haze.rgb * 0.28 * (0.7 + 0.6 * mix(0.47, fbm(in.world.xy * 0.02), fine));
    float blocks = 0.35 + 1.1 * mix(0.47, fbm(in.world.xy * 0.008 + 40), fine);
    color += u.road.rgb * (l.lit * mix(0.020, 0.13 * blocks, u.windowB.w) + l.front * 0.11);
    if (int(u.windowA.w) == EFFECT_NEON) {
        float2 grid = abs(fract(in.world.xy / 40) - 0.5) * 40, width = fwidth(in.world.xy) * 1.2 + 0.12;
        float line = max(1 - smoothstep(0.0, width.x, 20 - grid.x), 1 - smoothstep(0.0, width.y, 20 - grid.y));
        color += u.windowC.rgb * line * (l.lit * 0.10 + l.front * 1.2) / (1 + width.x) * fine;
    } else if (int(u.windowA.w) == EFFECT_EMBER) {
        float crack = 1 - smoothstep(0.0, 0.06, abs(fbm(in.world.xy * 0.03) - 0.47));
        color += u.windowA.rgb * crack * (l.lit * 0.12 + l.front * 1.0) * fine;
    }
    color += riderLight(in.world, float3(0, 0, 1), u) * 0.55;
    return float4(hazed(color, in.world, u), 1);
}

vertex FlatOut waterVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device float2* points [[buffer(1)]]) {
    FlatOut out;
    out.world = float3(points[id], 0);
    out.position = toClip(out.world, u);
    out.look = 0;
    return out;
}
fragment float4 waterFragment(FlatOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> field [[texture(0)]]) {
    Light l = lightAt(in.world.xy, u, field);
    float2 p = in.world.xy * 0.09;
    float ripple = noise(p + float2(u.camera.w * 0.35, 0)) - noise(p * 1.9 - float2(0, u.camera.w * 0.4));
    float3 view = normalize(u.camera.xyz - in.world);
    float mirror = powr(1 - saturate(view.z + ripple * 0.06), 4.0);
    float3 color = mix(u.haze.rgb * 0.10, u.haze.rgb * 1.5 + u.windowA.rgb * 0.02, mirror);
    // Lights of the shore as small glints; far away they melt into an even shimmer.
    float2 q = in.world.xy * float2(1.5, 1.9) + ripple * 2;
    float far = saturate(max(fwidth(q.x), fwidth(q.y)));
    float glint = mix(smoothstep(0.80, 0.97, noise(q + u.camera.w * 0.8)), 0.05, far);
    color += u.windowB.rgb * glint * (l.lit * 0.55 + l.front * 1.6) + u.road.rgb * (l.lit * 0.012 + l.front * 0.05);
    color += riderLight(in.world, float3(0, 0, 1), u) * (0.35 + 0.4 * ripple);
    return float4(hazed(color, in.world, u), 1);
}

vertex FlatOut roadVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device RoadVertex* roads [[buffer(1)]]) {
    RoadVertex v = roads[id];
    FlatOut out;
    out.world = float3(v.place.xy, 0.1);
    out.position = toClip(out.world, u);
    out.look = float4(v.place.zw, v.look);
    return out;
}
fragment float4 roadFragment(FlatOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> field [[texture(0)]]) {
    Light l = lightAt(in.world.xy, u, field);
    float side = abs(in.look.x), along = in.look.y, bright = in.look.z, seed = in.look.w;
    float body = 1 - smoothstep(0.55, 1.0, side);
    float core = exp(-side * side * 9);
    // Pools of lamp light, then light running down the road like traffic.
    float pools = 0.45 + 0.55 * pow(0.5 + 0.5 * cos(along * 0.1496), 2.0);
    float lane = in.look.x > 0 ? 1 : -1;
    float run = fract(along / 130 - lane * u.camera.w * 0.22 + seed * 7 + lane * 0.21);
    float traffic = exp(-run * 26) * smoothstep(0.0, 0.025, run) * exp(-(side - 0.45) * (side - 0.45) * 16) * bright;
    float3 color = u.haze.rgb * 0.9 * bright;
    color += u.road.rgb * bright * l.lit * (0.16 * pools * body + 0.22 * core) * (1 + 3.5 * u.windowB.w);
    color += mix(u.windowB.rgb, float3(1), 0.25) * traffic * l.lit * 2.4;
    color += mix(u.road.rgb, u.trail.rgb, 0.5) * l.front * (0.5 + 2.2 * core) * (0.4 + bright);
    color += riderLight(in.world, float3(0, 0, 1), u) * 0.9;
    return float4(hazed(color, in.world, u), body);
}

// MARK: Buildings

// Centroid: on tiny far-away walls the pixel centre lies outside the wall and its values run off.
struct BuildingOut { float4 position [[position]]; float3 world [[centroid_perspective]]; float4 wall [[centroid_perspective]]; float3 normal; float3 center [[flat]]; };
vertex BuildingOut buildingVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device BuildingVertex* vertices [[buffer(1)]]) {
    BuildingVertex v = vertices[id];
    BuildingOut out;
    out.world = v.position;
    out.position = toClip(v.position, u);
    out.wall = v.wall;
    out.normal = all(v.normal == 0) ? float3(0, 0, 1) : float3(v.normal, 0);
    out.center = v.center;
    return out;
}
fragment float4 buildingFragment(BuildingOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> field [[texture(0)]]) {
    Light l = lightAt(in.center.xy, u, field);
    int effect = int(u.windowA.w);
    float seed = in.center.z, z = clamp(in.wall.y, 0.0, in.wall.w), height = in.wall.w;
    bool roof = in.normal.z > 0.5;
    float moon = saturate(dot(in.normal, normalize(float3(-0.4, 0.5, 0.75))));
    float3 color = u.haze.rgb * (0.22 + 0.75 * moon);
    // Street light washes up the walls.
    color += roof ? u.road.rgb * l.lit * mix(0.012, 0.05, u.windowB.w) * (0.4 + 1.2 * seed) : u.road.rgb * l.lit * 0.20 * exp(-z / 4.5);

    if (!roof) {
        float2 cell = float2(max(in.wall.z / max(round(in.wall.z / 2.7), 1.0), 0.5), 3.0);
        float2 grid = in.wall.xy / cell, id = floor(grid), f = fract(grid);
        float2 soft = clamp(fwidth(grid), 0.001, 1.0);
        float pick = hash(id + seed * 917 + in.normal.xy * 31), tone = hash(id * 1.7 + seed * 311);
        float climb = l.age * 0.55 - z;   // light rises through the floors
        float switched = smoothstep(0.0, 6.0, climb - pick * 45);
        float2 pane = smoothstep(float2(0.22, 0.26) - soft, float2(0.22, 0.26) + soft, f)
                    * (1 - smoothstep(float2(0.78, 0.80) - soft, float2(0.78, 0.80) + soft, f));
        float far = smoothstep(0.35, 0.9, max(soft.x, soft.y));
        float mask = mix(pane.x * pane.y, 0.30, far);
        float quiet = 0.38 + 0.34 * fract(seed * 7.3);   // some houses sleep, some are awake
        float occupied = mix(step(quiet, pick), 1 - quiet, far);
        float fits = step(3.2, height) * step(1.6, in.wall.z) * step(z, height - 0.4);
        float3 tint = tone < 0.55 ? u.windowA.rgb : (tone < 0.95 ? u.windowB.rgb : u.windowC.rgb);
        float glow = (0.22 + 2.0 * pow(fract(tone * 13.7), 2.5)) * mix(0.65 + 0.55 * f.y, 1.0, far) * (1 + 1.2 * u.windowB.w);
        float edge = min(min(in.wall.x, in.wall.z - in.wall.x), height - z);
        float edgeWidth = max(fwidth(edge) * 1.3, 0.12);
        float rim = (1 - smoothstep(0.0, edgeWidth, edge)) / (1 + fwidth(edge) * 1.5);
        float sweep = exp(-abs(climb) / 1.6) * l.reach * step(0.0, l.age);

        if (effect == EFFECT_NEON) {
            float floors = (1 - smoothstep(0.03, 0.03 + soft.y * 1.5, min(f.y, 1 - f.y))) * (1 - far);
            float3 hue = seed < 0.5 ? u.windowA.rgb : (seed < 0.85 ? u.windowB.rgb : u.windowC.rgb);
            float pulse = 0.75 + 0.25 * sin(u.camera.w * 3 + seed * 40);
            float on = smoothstep(0.0, 4.0, climb) * l.reach;
            color += hue * on * (rim * 2.6 * pulse + floors * 0.30 + mask * occupied * fits * 0.10);
            color += hue * sweep * 4.0;
        } else if (effect == EFFECT_EMBER) {
            float2 q = float2(in.wall.x + seed * 200, z) * 0.22;
            float vein = abs(fbm(q + float2(0, -u.camera.w * 0.05)) - 0.48);
            float crack = 1 - smoothstep(0.0, 0.035 + far * 0.1, vein);
            float on = smoothstep(0.0, 5.0, climb) * l.reach, heat = 0.65 + 0.35 * noise(float2(seed * 50, u.camera.w * 1.7));
            color += mix(u.windowA.rgb, u.windowB.rgb, crack) * on * crack * heat * 2.3 * mix(1.0, 0.45, saturate(z / height));
            color += u.windowA.rgb * on * 0.16 * exp(-z / 7);
            color += u.windowB.rgb * mask * occupied * fits * on * 0.35;
            color += u.windowB.rgb * sweep * 3.0;
        } else {
            color += tint * mask * occupied * fits * glow * switched * l.reach;
            color += u.trail.rgb * sweep * 2.2 + u.windowB.rgb * rim * l.front * 1.6;
            if (effect == EFFECT_AURORA) {
                float veil = noise(float2(in.wall.x * 0.25 + seed * 60, u.camera.w * 0.7));
                color += mix(u.windowA.rgb, u.windowC.rgb, saturate(z / max(height, 8.0))) * veil * 0.14 * switched * l.reach;
            }
        }
    } else {
        color += (effect == EFFECT_NEON ? u.windowC.rgb : u.trail.rgb) * l.front * 0.22;
    }
    color += riderLight(in.world, in.normal, u) * (roof ? 0.12 : 0.55);
    return float4(hazed(color, in.world, u), 1);
}

// MARK: Route, lamps, rider

struct TrailOut { float4 position [[position]]; float3 world; float4 look; };
vertex TrailOut trailVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device TrailVertex* points [[buffer(1)]]) {
    TrailVertex v = points[id];
    float away = distance(float3(v.place.xy, 1), u.camera.xyz);
    TrailOut out;
    // Never thinner than a few pixels, so the route still reads from high above.
    float width = max(3.2 + 1.6 * v.look.z, away * (0.0085 - 0.003 * u.view.x));
    out.world = float3(v.place.xy + v.place.zw * v.look.x * width, 1.2);
    out.position = toClip(out.world, u);
    out.look = v.look;
    return out;
}
fragment float4 trailFragment(TrailOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant float& strength [[buffer(1)]]) {
    float side = abs(in.look.x), behind = u.rider.w - in.look.y, highlight = in.look.z, pace = u.scale.z;
    float blur = smoothstep(2.0, 7.0, fwidth(in.look.y));   // dashes and pulses melt before they flicker
    if (behind < 0) {
        float dash = mix(smoothstep(0.35, 0.5, abs(fract(in.look.y / 16) - 0.5) * 2), 0.55, blur) * (1 - smoothstep(0.10, 0.22, side));
        return float4(mix(u.trail.rgb, u.windowB.rgb, highlight * 0.6) * dash * (0.25 + 0.5 * highlight) * exp(behind / (260 * pace)) * strength, 0);
    }
    float core = exp(-side * side * 60), halo = exp(-side * side * 7) * (1 - smoothstep(0.7, 1.0, side));
    float fresh = exp(-behind / (110 * pace));
    float flow = mix(0.75 + 0.25 * sin(in.look.y * 0.09 - u.camera.w * 7), 0.75, blur);
    float3 color = u.trail.rgb * (halo * (0.30 + 0.9 * fresh) + core * (1.5 + 5.0 * fresh) * flow);
    color += float3(1) * core * fresh * 1.6;
    if (highlight > 0) {
        // A highlight keeps burning: hotter core, and two rails with light chasing along them.
        float rail = exp(-(side - 0.62) * (side - 0.62) * 160);
        float chase = mix(pow(0.5 + 0.5 * sin(in.look.y * 0.05 - u.camera.w * 9), 6.0), 0.3, blur);
        color += highlight * (mix(u.trail.rgb, u.windowB.rgb, 0.5) * (halo * 0.5 + rail * (0.6 + 3.2 * chase)) + float3(1) * core * 1.1);
    }
    // Sinks into the haze far away, less than the ground does.
    return float4(color * strength * exp(-distance(in.world, u.camera.xyz) * u.forward.w * 0.8), 0);
}

struct SpriteOut { float4 position [[position]]; float2 uv; float3 color; };
vertex SpriteOut lampVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]],
                            const device float4* lamps [[buffer(1)]], texture2d<float> field [[texture(0)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    float4 lamp = lamps[instance];
    Light l = lightAt(lamp.xy, u, field);
    float away = distance(lamp.xyz, u.camera.xyz);
    bool firefly = lamp.w < 0;   // parks and woods have fireflies instead of lamps
    float seed = abs(lamp.w);
    if (firefly) lamp.xyz += float3(sin(u.camera.w * 0.7 + seed * 80), cos(u.camera.w * 0.6 + seed * 50), 0.6 * sin(u.camera.w + seed * 30)) * 1.6;
    float on = smoothstep(0.0, 14.0, l.age - seed * (firefly ? 90 : 30)) * l.reach;
    if (firefly) on *= 0.30 + 0.45 * pow(0.5 + 0.5 * sin(u.camera.w * (1.2 + seed * 2) + seed * 200), 2.0);
    float size = max(firefly ? 0.7 : 1.5, away * (firefly ? 0.0018 : 0.0030)) * (1 + l.front * 2);
    float3 world = lamp.xyz + (u.right.xyz * corner.x + u.up.xyz * corner.y) * size;
    SpriteOut out;
    out.position = on > 0.001 ? toClip(world, u) : float4(0, 0, -1, 1);
    out.uv = corner;
    out.color = mix(u.road.rgb, u.windowB.rgb, firefly ? 1.0 : 0.5) * on * (0.9 + 5 * l.front) * exp(-away * u.forward.w * 1.1);
    return out;
}
struct RiderIn { float size; float gain; float lift; };
vertex SpriteOut riderVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], constant RiderIn& r [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    float3 center = u.rider.xyz + float3(0, 0, r.lift);
    float size = max(r.size, distance(center, u.camera.xyz) * r.size * 0.0042);
    SpriteOut out;
    out.position = toClip(center + (u.right.xyz * corner.x + u.up.xyz * corner.y) * size, u);
    out.uv = corner;
    out.color = u.trail.rgb * r.gain * (1 + u.view.w);
    return out;
}
fragment float4 spriteFragment(SpriteOut in [[stage_in]]) {
    float d = dot(in.uv, in.uv);
    float glow = exp(-d * 5) * saturate(1 - d), core = exp(-d * 60);
    return float4(in.color * glow + (in.color + min(max(in.color.r, max(in.color.g, in.color.b)), 1.0)) * core * 1.4, 0);
}

// MARK: Bloom and final picture

fragment float4 downFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]], constant float& first [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 t = 1 / float2(source.get_width(), source.get_height());
    float3 c = source.sample(s, in.uv).rgb * 4;
    for (int i = 0; i < 4; i++) c += source.sample(s, in.uv + (float2(i & 1, i >> 1) * 2 - 1) * t).rgb;
    c /= 8;
    if (first > 0) {
        // One bad pixel would spread over the whole picture here.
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
fragment float4 finalFragment(ScreenOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant float& bloomGain [[buffer(1)]],
                              texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 off = in.uv - 0.5;
    float edge = dot(off, off);
    float2 split = off * edge * 0.010;
    float3 c = float3(scene.sample(s, in.uv - split).r, scene.sample(s, in.uv).g, scene.sample(s, in.uv + split).b);
    c += bloom.sample(s, in.uv).rgb * bloomGain;
    c *= 1 - edge * 0.85;
    c *= 1.15 * u.scale.w;
    c = saturate((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14));
    c = select(1.055 * pow(c, 1 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    c += (hash(in.position.xy + fract(u.camera.w) * 100) - 0.5) * 0.014;
    return float4(c, 1);
}
"""#
}
