#include <metal_stdlib>
using namespace metal;

// The mockup's three programs (reference/blade/engine.js, VS_LINE to FS_TEX), without what only the other looks
// used: metal, glow and haze. Colours are pre-multiplied and in the screen's own numbers, as in the mockup.

/// The same as ShaderUniforms in Swift. Change both.
struct ShaderUniforms {
    float4x4 viewProjection;
    float4 scan;            // axis, position, direction, falloff
    float4 cut;             // on, x, z
    float4 tint;
    float4 eye;
    float4 screen;          // width, height, pixels per point, how far lines are pulled forward
    float4 figureColor;     // the level's colour, how much of the number shows
    float4 figureSurface;   // height, lean, how high the waves are
    float4 figureRipple;    // where the two waves are
};
static_assert(sizeof(ShaderUniforms) == 192, "ShaderUniforms in Swift has 192 bytes");

/// LineInstance in Swift. Packed, because the colour starts at byte 40, where a float4 cannot.
struct Line {
    packed_float3 a, b;
    float part, width, light, kind;
    packed_float4 color;
    packed_float2 ends;
};
static_assert(sizeof(Line) == 64, "LineInstance in Swift has 64 bytes");

/// MeshVertex in Swift.
struct Corner {
    packed_float3 position, normal;
    float part, kind;
};
static_assert(sizeof(Corner) == 32, "MeshVertex in Swift has 32 bytes");

constant float3 faceColor = float3(0.012, 0.015, 0.018);
constant float3 scanColor = float3(1);

/// Skin in front of the cutting line is not there.
static bool isCutAway(float3 p, float kind, constant ShaderUniforms &u) {
    return kind < 0.5 && u.cut.x > 0.5 && p.x < u.cut.y && p.z > u.cut.z;
}

/// How far behind the scan line a point is. Below 0 it has not been drawn yet.
static float behindScan(float3 p, constant ShaderUniforms &u) {
    float along = u.scan.x < 0.5 ? p.x : u.scan.x < 1.5 ? p.y : p.z;
    return u.scan.y - along * u.scan.z;
}

// MARK: - Lines

struct LineOut {
    float4 position [[position]];
    float3 bike;                    // the point on the bike, before the part moved
    float4 color;
    float across;                   // pixels from the middle of the line
    float halfWidth [[flat]];
    float kind [[flat]];
};

/// Each line is a strip of two triangles, as wide on the screen as the line asks for whatever its distance.
vertex LineOut lineVertex(uint corner [[vertex_id]], uint index [[instance_id]],
                          const device Line *lines [[buffer(0)]],
                          constant ShaderUniforms &u [[buffer(1)]],
                          constant float4x4 *parts [[buffer(2)]],
                          constant float *dim [[buffer(3)]]) {
    const device Line &l = lines[index];
    float2 q = float2(corner & 1, corner < 2 ? -1 : 1);
    float3 a = l.a, b = l.b;
    int part = int(l.part + 0.5);
    float4 from = u.viewProjection * (parts[part] * float4(a, 1));
    float4 to = u.viewProjection * (parts[part] * float4(b, 1));
    LineOut out;

    // An end behind the camera has no place on the screen: the line starts where it comes into view.
    const float nearest = 0.06;
    float ta = 0, tb = 1;
    if (from.w < nearest && to.w < nearest) {
        out.position = float4(2, 2, 2, 1);
        out.bike = a;
        out.color = float4(0);
        out.across = 0;
        out.halfWidth = 0;
        out.kind = 0;
        return out;
    }
    if (from.w < nearest) { ta = (nearest - from.w) / (to.w - from.w); }
    if (to.w < nearest) { tb = (nearest - from.w) / (to.w - from.w); }
    float4 start = mix(from, to, ta), end = mix(from, to, tb);

    float2 size = u.screen.xy;
    float px = u.screen.z;
    float2 along = (end.xy / end.w - start.xy / start.w) * size * 0.5;
    float len = length(along);
    along = len > 1e-4 ? along / len : float2(1, 0);
    float2 side = float2(-along.y, along.x);

    float halfWidth = max(l.width, 0.01) * px * 0.5;
    float reach = halfWidth + 1;    // one pixel more on each side for the soft edge
    float4 p = mix(start, end, q.x);
    float2 shift = (q.x * 2 - 1) * along * min(reach, 1.5 * px) + side * q.y * reach;
    p.xy += shift / size * 2 * p.w;
    p.z -= u.screen.w * p.w;

    float t = mix(ta, tb, q.x);
    float4 color = l.color;
    float2 ends = l.ends;
    out.position = p;
    out.bike = mix(a, b, t);
    out.color = float4(color.rgb * u.tint.rgb, color.a * mix(ends.x, ends.y, t) * l.light * dim[part]);
    out.across = q.y * reach;
    out.halfWidth = halfWidth;
    out.kind = l.kind;
    return out;
}

fragment float4 lineFragment(LineOut in [[stage_in]], constant ShaderUniforms &u [[buffer(1)]]) {
    if (isCutAway(in.bike, in.kind, u)) { discard_fragment(); return float4(0); }
    float behind = behindScan(in.bike, u);
    if (behind < 0) { discard_fragment(); return float4(0); }
    // Lines thinner than a pixel get fainter instead of thinner.
    float cover = saturate(in.halfWidth + 0.5 - abs(in.across)) * min(1.0, in.halfWidth * 2);
    float glow = exp(-behind * u.scan.w);
    float3 color = mix(in.color.rgb, scanColor, saturate(glow));
    float alpha = cover * (in.color.a + glow * 1.2);
    if (alpha < 0.003) { discard_fragment(); return float4(0); }
    // Light on the wire may be brighter than 1, which pushes its colour toward white.
    return float4(color * alpha, min(alpha, 1.0));
}

// MARK: - Solids

struct SolidOut {
    float4 position [[position]];
    float3 normal;
    float3 world;
    float3 bike;
    float kind [[flat]];
};

vertex SolidOut solidVertex(uint index [[vertex_id]],
                            const device Corner *corners [[buffer(0)]],
                            constant ShaderUniforms &u [[buffer(1)]],
                            constant float4x4 *parts [[buffer(2)]]) {
    const device Corner &c = corners[index];
    float3 position = c.position, normal = c.normal;
    float4x4 m = parts[int(c.part + 0.5)];
    float4 world = m * float4(position, 1);
    SolidOut out;
    // The order of the two products is that of lineVertex, so both round alike and lines do not flicker on the skin.
    out.position = u.viewProjection * world;
    out.normal = (m * float4(normal, 0)).xyz;
    out.world = world.xyz;
    out.bike = position;
    out.kind = c.kind;
    return out;
}

/// Nearly black, a touch lighter at the edges. The solids are there to hide the lines behind them.
fragment float4 solidFragment(SolidOut in [[stage_in]], constant ShaderUniforms &u [[buffer(1)]]) {
    if (isCutAway(in.bike, in.kind, u) || behindScan(in.bike, u) < 0) { discard_fragment(); return float4(0); }
    float facing = abs(dot(normalize(in.normal), normalize(u.eye.xyz - in.world)));
    float edge = saturate(1 - facing);
    edge = edge * edge * edge;
    return float4(faceColor * (1 + edge * 1.6), 1);
}

// MARK: - The battery number

struct FigureOut {
    float4 position [[position]];
    float2 at;                      // 0 to 1 from the top left of the square
};

/// A square of 1.10 m behind the bike. The camera lies on its side, so the figures stand along the bike.
vertex FigureOut figureVertex(uint corner [[vertex_id]], constant ShaderUniforms &u [[buffer(1)]]) {
    const float side = 1.10;
    float2 at = float2(corner & 1, corner < 2 ? 0 : 1);
    float3 place = float3(0.60 - side * 0.5 + side * (1 - at.y), 1.10 - side * at.x, -0.62);
    FigureOut out;
    out.position = u.viewProjection * float4(place, 1);
    out.at = at;
    return out;
}

fragment float4 figureFragment(FigureOut in [[stage_in]], constant ShaderUniforms &u [[buffer(1)]],
                               texture2d<float> figures [[texture(0)]]) {
    constexpr sampler linearly(filter::linear, address::clamp_to_edge);
    float cover = figures.sample(linearly, in.at).r * u.figureColor.a;
    // The mockup's square had 512 dots, and its waves are measured in those.
    float2 dot512 = in.at * 512;
    float x = dot512.x;
    float wave = (x - 256) * u.figureSurface.y * 0.35 + sin(x / 60 + u.figureRipple.x) * 5 + sin(x / 33 - u.figureRipple.y) * 3;
    float depth = dot512.y - (u.figureSurface.x * 512 + wave * u.figureSurface.z);
    float soft = max(fwidth(depth), 1e-4);
    float wet = saturate(depth / soft + 0.5);
    float crest = wet * saturate((3 - depth) / soft + 0.5) * u.figureSurface.z;
    float3 color = mix(float3(25, 29, 32) / 255, u.figureColor.rgb * mix(0.36, 0.62, crest), wet);
    return float4(color * cover, cover);
}
