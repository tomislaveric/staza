/// Metal source for the staged moments and the final view; appended to `LightRideShaders`.
enum LightRideMomentShaders {
    static let source = #"""

// MARK: Collectibles: a shape of light points

struct ShapeIn {
    float4 place;   // xyz, turn
    float4 state;   // seconds since the collection, presence, size, repeat
};
vertex SpriteOut shapeVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]],
                             const device float4* points [[buffer(1)]], constant ShapeIn& shape [[buffer(2)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    float4 point = points[instance];
    float seed = hash(float2(instance * 0.731, instance * 0.317)), bright = point.w;
    float since = shape.state.x, presence = shape.state.y;
    float c = cos(shape.place.w), s = sin(shape.place.w);
    float3 local = point.xyz * shape.state.z;
    float3 home = shape.place.xyz + float3(local.x * c - local.y * s, local.x * s + local.y * c, local.z);
    // Drifts together out of the dark before the rider arrives.
    float3 drift = float3(hash(float2(seed, 1)), hash(float2(seed, 2)), hash(float2(seed, 3))) * 2 - 1;
    home += drift * 34 * pow(1 - presence, 2.0) + drift * 0.35 * sin(u.camera.w * 1.7 + seed * 60);

    // Lights up from the ground, floor by floor.
    float lit = smoothstep(0.0, 0.16, since - point.z * 0.42);
    float spark = lit * exp(-max(since - point.z * 0.42, 0.0) * 4.5);
    float gain = mix(0.30 + 0.20 * sin(u.camera.w * 3 + seed * 50), 1.05, lit) + spark * 1.5;
    // Part of the light goes with the rider.
    float leaves = seed > 0.55 && shape.state.w < 0.5 ? smoothstep(0.0, 1.0, (since - 0.75 - (seed - 0.55) * 1.1) / 0.75) : 0;
    float3 rider = u.rider.xyz + float3(0, 0, 3);
    float3 path = mix(home, rider, leaves) + (float3(0, 0, 26) + drift * 16) * sin(leaves * M_PI_F) * (1 - leaves * 0.4);
    gain *= 1 + 1.6 * sin(leaves * M_PI_F);
    if (leaves >= 1) gain = 0;

    float away = distance(path, u.camera.xyz);
    float size = max(0.42 + 0.35 * spark, away * 0.0030) * (0.7 + 0.6 * bright);
    float3 tint = seed < 0.62 ? u.windowB.rgb : (seed < 0.86 ? u.windowA.rgb : u.windowC.rgb);
    int effect = int(u.windowA.w);
    if (effect == EFFECT_NEON) tint = point.z < 0.5 ? mix(u.windowA.rgb, u.windowC.rgb, point.z) : mix(u.windowC.rgb, u.windowB.rgb, point.z);
    else if (effect == EFFECT_AURORA) tint = mix(u.windowA.rgb, u.windowC.rgb, saturate(point.z * 1.1 + 0.25 * sin(u.camera.w + point.x * 5)));
    else if (effect == EFFECT_EMBER) {
        // Embers rise from it.
        float rise = seed > 0.40 && seed <= 0.55 ? fract(u.camera.w * 0.35 + seed * 40) : 0;
        path.z += rise * 30 * lit;
        gain *= 1 - rise * lit;
        tint = mix(u.windowB.rgb, u.windowA.rgb, saturate(point.z));
    }
    tint = mix(tint, float3(1), 0.10 + 0.25 * spark);
    SpriteOut out;
    float3 world = path + (u.right.xyz * corner.x + u.up.xyz * corner.y) * size;
    out.position = gain * presence > 0.004 ? toClip(world, u) : float4(0, 0, -1, 1);
    out.uv = corner;
    out.color = tint * gain * presence * (0.35 + 0.9 * bright) * 0.85;
    return out;
}
fragment float4 shapeFragment(SpriteOut in [[stage_in]], constant float& strength [[buffer(1)]]) {
    float d = dot(in.uv, in.uv);
    return float4(in.color * (exp(-d * 7) * saturate(1 - d) + 1.6 * exp(-d * 40)) * strength, 0);
}

// MARK: Personal highlights: the gate

struct GateIn {
    float4 place;   // xyz of the middle of the line, turn (direction of travel)
    float4 state;   // seconds since the start, presence, half width, height
};
struct GateOut { float4 position [[position]]; float2 at; float3 world; };
vertex GateOut gateVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], constant GateIn& gate [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1);
    float open = smoothstep(0.0, 0.7, gate.state.x);
    float grow = 1 + 0.9 * open;
    float2 across = float2(sin(gate.place.w), -cos(gate.place.w));
    // The quad is larger than the gate: room for the glow.
    float2 at = float2((corner.x * 2 - 1) * 1.6, corner.y * 1.55);
    GateOut out;
    out.at = at;
    out.world = float3(gate.place.xy + across * at.x * gate.state.z * grow, gate.place.z + at.y * gate.state.w * grow);
    out.position = toClip(out.world, u);
    return out;
}
// Distance to an arch: two posts and a half circle, in units of the half width.
static float arch(float2 p, float radius, float post) {
    if (p.y < post) return abs(abs(p.x) - radius);
    return abs(length(p - float2(0, post)) - radius);
}
fragment float4 gateFragment(GateOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant GateIn& gate [[buffer(1)]]) {
    float since = gate.state.x, presence = gate.state.y, time = u.camera.w;
    float ratio = gate.state.w / gate.state.z;
    float2 p = float2(in.at.x, in.at.y * ratio);
    float post = ratio - 1;
    float d = arch(p, 0.93, post);
    // 0 at the foot, 1 at the top: the light climbs both posts and meets above as the start comes.
    float along = p.y < post ? p.y / (post + 1.46) : (post + atan2(p.y - post, abs(p.x)) * 0.93) / (post + 1.46);
    float charge = smoothstep(-1.9, -0.25, since), burning = smoothstep(charge, charge - 0.10, along);
    float tip = exp(-abs(along - charge) * 26) * step(charge, 0.995);
    float go = since < 0 ? smoothstep(-0.25, 0.0, since) : exp(-since * 3.2);
    int effect = int(u.windowA.w);
    float3 color = 0;
    float glow = exp(-d * 9) * 0.30 + exp(-d * 30) * 0.6;
    if (effect == EFFECT_NEON) {
        // Three tubes, each its own colour.
        for (int i = 0; i < 3; i++) {
            float tube = arch(p, 0.93 - i * 0.12, post);
            float3 hue = i == 0 ? u.windowA.rgb : (i == 1 ? u.windowC.rgb : u.windowB.rgb);
            float pulse = 0.75 + 0.25 * sin(time * 9 - i * 1.6);
            color += hue * (exp(-tube * tube * 6000) * 5 + exp(-tube * 26) * 0.7) * (0.12 + burning * pulse);
        }
    } else if (effect == EFFECT_AURORA) {
        // Light hangs from the arch like a curtain.
        float inside = step(abs(p.x), 0.93) * step(p.y < post ? abs(p.x) : length(p - float2(0, post)), 0.93);
        float top = post + sqrt(max(0.0, 0.865 - p.x * p.x));
        // Opens for the word in the gate, which would drown in it.
        float open = 1 - 0.75 * smoothstep(-0.5, -0.1, since);
        float curtain = open * inside * exp(-(top - p.y) * 1.9) * (0.35 + 0.65 * noise(float2(p.x * 13 + sin(p.y * 3 + time) * 0.7, time * 0.9)));
        color += mix(u.windowA.rgb, u.windowC.rgb, saturate(0.5 + 0.7 * (top - p.y))) * curtain * charge * 0.8;
        color += u.windowB.rgb * (exp(-d * d * 4000) * 2.0 + glow * 0.6) * (0.10 + burning);
    } else if (effect == EFFECT_EMBER) {
        // A burning ring with ragged flames.
        float2 q = float2(atan2(p.y - post, p.x) * 3, d * 7 - time * 1.6);
        float flame = smoothstep(0.25, 0.75, fbm(q * 2.0 + 9)) * exp(-d * 11);
        color += mix(u.windowA.rgb, u.windowB.rgb, exp(-d * 24)) * (flame * 3.6 + exp(-d * d * 3000) * 3 + glow * 0.6) * (0.08 + burning);
    } else {
        // Lamps on an arch.
        float bulbs = pow(0.5 + 0.5 * cos(along * 150), 3.0);
        color += u.windowB.rgb * exp(-d * d * 2200) * (0.5 + 5.5 * bulbs) * (0.08 + burning);
        color += u.trail.rgb * glow * (0.10 + burning);
    }
    color += mix(u.trail.rgb, float3(1), 0.4) * tip * exp(-d * 22) * 3;
    color *= 1 + 1.6 * go;
    float2 edge = smoothstep(float2(1.6, 1.55), float2(1.15, 1.30), float2(abs(in.at.x), in.at.y));
    float gone = since > 0 ? exp(-since * 4.0) : 1;
    return float4(color * presence * gone * edge.x * edge.y * smoothstep(-0.02, 0.05, in.at.y), 0);
}

// MARK: Fountains behind the main gate

constant uint SPARKS = 56;   // `LightRideRenderer.sparks`
vertex SpriteOut fountainVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]],
                                const device float4* fountains [[buffer(1)]], constant float2& state [[buffer(2)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    float4 fountain = fountains[instance / SPARKS];   // xy, delay, seed
    float seed = hash(float2(instance % SPARKS, fountain.w)), other = hash(float2(seed * 91, fountain.w + 3)), third = hash(float2(other * 57, seed));
    float age = state.x - fountain.z - seed * 1.1, life = 1.0 + 0.5 * third;
    float2 aside = float2(cos(other * 2 * M_PI_F), sin(other * 2 * M_PI_F)) * (2 + 7 * third);
    float3 place = float3(fountain.xy + aside * age, 1 + (34 + 20 * other) * age - 23 * age * age);
    float shown = age > 0 && age < life && place.z > 0 ? smoothstep(0.0, 0.05, age) * pow(1 - age / life, 1.4) * state.y : 0;
    float size = max(0.55, distance(place, u.camera.xyz) * 0.0030) * (0.7 + 0.6 * third);
    float3 tint = seed < 0.6 ? u.windowB.rgb : (seed < 0.85 ? u.windowA.rgb : u.windowC.rgb);
    SpriteOut out;
    out.position = shown > 0.004 ? toClip(place + (u.right.xyz * corner.x + u.up.xyz * corner.y) * size, u) : float4(0, 0, -1, 1);
    out.uv = corner;
    out.color = mix(tint, float3(1), 0.25 * shown) * shown * 1.9;
    return out;
}

// MARK: Words in the scene

struct WordIn {
    float4 place;   // xyz of the middle, strength
    float4 size;    // half width, half height, sweep 0...1, warmth
};
vertex GateOut wordVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], constant WordIn& word [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1);
    GateOut out;
    out.at = float2(corner.x, 1 - corner.y);
    float2 offset = (corner * 2 - 1) * word.size.xy;
    out.world = word.place.xyz + u.right.xyz * offset.x + u.up.xyz * offset.y;
    out.position = toClip(out.world, u);
    return out;
}
fragment float4 wordFragment(GateOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant WordIn& word [[buffer(1)]],
                             texture2d<float> glyphs [[texture(1)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float letter = glyphs.sample(s, in.at).r, halo = glyphs.sample(s, in.at, level(4)).r;
    // Written by a light that runs through the word.
    float shown = smoothstep(0.0, 0.18, word.size.z * 1.2 - in.at.x), pen = exp(-abs(word.size.z * 1.2 - 0.09 - in.at.x) * 16) * step(word.size.z, 0.999);
    float3 color = mix(u.trail.rgb, float3(1), word.size.w);
    return float4((color * letter * (1.5 + pen * 3) + u.trail.rgb * halo * 0.30) * shown * word.place.w, 0);
}

// MARK: The whole ride from above

struct OverviewRoad { float4 place; float2 normal; };
vertex SpriteOut overviewRoadVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device OverviewRoad* roads [[buffer(1)]]) {
    OverviewRoad v = roads[id];
    float away = distance(float3(v.place.xy, 0), u.camera.xyz);
    SpriteOut out;
    out.position = toClip(float3(v.place.xy + v.normal * v.place.z * away * 0.0016, 0.1), u);
    out.uv = float2(v.place.z, 0);
    out.color = u.road.rgb * v.place.w * u.view.x * 0.55;
    return out;
}
fragment float4 overviewRoadFragment(SpriteOut in [[stage_in]]) { return float4(in.color * exp(-in.uv.x * in.uv.x * 5), 0); }

vertex FlatOut overviewWaterVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]], const device float2* points [[buffer(1)]]) {
    FlatOut out;
    out.world = float3(points[id], 0);
    out.position = toClip(out.world, u);
    out.look = 0;
    return out;
}
fragment float4 overviewWaterFragment(FlatOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    return float4(u.haze.rgb * 0.9 + u.windowC.rgb * 0.012, u.view.x * 0.9);
}

vertex SpriteOut overviewLightVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]],
                                     const device float4* lights [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    float4 light = lights[instance];
    float3 center = float3(light.xy, 1);
    float away = distance(center, u.camera.xyz), seed = light.w;
    // Towns wake up one light after the other while the camera rises.
    float on = smoothstep(seed * 0.7, seed * 0.7 + 0.3, u.view.x) * light.z * (0.75 + 0.25 * sin(u.camera.w * (1 + 2 * seed) + seed * 90));
    float3 tint = seed < 0.5 ? u.windowA.rgb : (seed < 0.9 ? u.windowB.rgb : u.windowC.rgb);
    SpriteOut out;
    out.position = on > 0.002 ? toClip(center + (u.right.xyz * corner.x + u.up.xyz * corner.y) * away * (0.0020 + 0.0022 * fract(seed * 17)), u) : float4(0, 0, -1, 1);
    out.uv = corner;
    out.color = tint * on * 0.26;
    return out;
}

// Every moment of the ride as a star.
struct MarkIn { float4 place; float4 look; };   // xyz, size; strength, burst 0...1
struct MarkOut { float4 position [[position]]; float2 uv; float3 color; float burst; };
vertex MarkOut markVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms& u [[buffer(0)]], const device MarkIn* marks [[buffer(1)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2 - 1;
    MarkIn mark = marks[instance];
    float away = distance(mark.place.xyz, u.camera.xyz);
    MarkOut out;
    out.position = mark.look.x > 0.002 ? toClip(mark.place.xyz + (u.right.xyz * corner.x + u.up.xyz * corner.y) * away * mark.place.w, u) : float4(0, 0, -1, 1);
    out.uv = corner;
    out.color = mix(u.windowB.rgb, float3(1), 0.35) * mark.look.x;
    out.burst = mark.look.y;
    return out;
}
fragment float4 markFragment(MarkOut in [[stage_in]]) {
    float2 p = abs(in.uv);
    float d = length(p), fall = saturate(1 - d);
    float rays = (exp(-p.x * 34) * exp(-p.y * 3.2) + exp(-p.y * 34) * exp(-p.x * 3.2)) * fall;
    float ring = in.burst < 1 ? exp(-pow((d - in.burst * 0.9) * 22, 2.0)) * (1 - in.burst) : 0;
    return float4(in.color * (exp(-d * d * 90) * 3 + rays * 2.2 + exp(-d * 9) * 0.5 * fall + ring), 0);
}
"""#
}
