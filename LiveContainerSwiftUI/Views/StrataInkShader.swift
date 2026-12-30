import Foundation

/// The effects of the home name, compiled on the iPhone. Tests/name-ink-tests compiles and draws them too.
enum StrataInkShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    #define TEX , texture2d<float> pic, texture2d<float> fld, texture2d<float> fig, sampler smp
    #define ARG , pic, fld, fig, smp
    #define PICTURE(uv, b) pic.sample(smp, uv, level(b)).xyz
    #define FIGURE(uv, b) fig.sample(smp, uv, level(b)).w
    #define FIELD(uv) fld.sample(smp, uv).xy
    // Shared by Metal on the iPhone and the preview: only what Metal and GLSL both know.
    struct Ink {
        float4 region;   // origin and size, in points
        float4 screen;   // size in points, picture ratio, has picture
        float4 look;     // style, unit, time, shade
        float4 more;     // strength, reveal, glint, has figure
        float4 light;    // direction, has own colour
        float4 top;
        float4 mid;
        float4 low;
    };
    float ink_hash(float2 p) {
        float3 q = fract(float3(p.x, p.y, p.x) * 0.1031);
        q = q + dot(q, float3(q.y, q.z, q.x) + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    float ink_step(float a, float b, float x) { float t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
    float ink_noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = mix(ink_hash(i), ink_hash(i + float2(1.0, 0.0)), u.x);
        float b = mix(ink_hash(i + float2(0.0, 1.0)), ink_hash(i + float2(1.0, 1.0)), u.x);
        return mix(a, b, u.y);
    }
    float ink_cloud(float2 p) { return ink_noise(p) * 0.5 + ink_noise(p * 2.03 + 7.1) * 0.3 + ink_noise(p * 4.1 + 3.7) * 0.2; }
    float ink_luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    float3 ink_rich(float3 c, float s) { float l = ink_luma(c); return max(float3(0.0, 0.0, 0.0), float3(l, l, l) + (c - l) * s); }
    float2 ink_uv(Ink k, float2 p) {
        float ratio = k.screen.x / k.screen.y;
        float2 uv = p / k.screen.xy - 0.5;
        if (ratio > k.screen.z) { uv.y = uv.y * k.screen.z / ratio; } else { uv.x = uv.x * ratio / k.screen.z; }
        return uv + 0.5;
    }
    float3 ink_picture(Ink k, float2 p, float blur TEX) {
        float2 uv = ink_uv(k, p);
        float3 plain = mix(k.top.xyz, k.low.xyz, clamp(uv.y, 0.0, 1.0)) * 0.55 + 0.10;
        float3 c = PICTURE(uv, blur);
        return mix(plain, c, k.screen.w) * (1.0 - k.look.w);
    }
    float2 ink_field(Ink k, float2 p TEX) { return FIELD((p - k.region.xy) / k.region.zw); }
    float ink_figure(Ink k, float2 p, float blur TEX) { return FIGURE(ink_uv(k, p), blur) * k.more.w; }
    float3 ink_ramp(Ink k, float y) { return y < 0.5 ? mix(k.top.xyz, k.mid.xyz, y * 2.0) : mix(k.mid.xyz, k.low.xyz, y * 2.0 - 1.0); }
    float ink_height(float d, float bevel) { float x = 1.0 - clamp(d / bevel, 0.0, 1.0); return sqrt(max(0.0, 1.0 - x * x)); }
    float3 ink_normal(Ink k, float2 p, float bevel, float steep TEX) {
        float e = max(0.6, k.look.y * 0.012);
        float l = ink_height(ink_field(k, p - float2(e, 0.0) ARG).y, bevel);
        float r = ink_height(ink_field(k, p + float2(e, 0.0) ARG).y, bevel);
        float u = ink_height(ink_field(k, p - float2(0.0, e) ARG).y, bevel);
        float d = ink_height(ink_field(k, p + float2(0.0, e) ARG).y, bevel);
        float slope = steep * bevel * k.look.y / (2.0 * e);
        return normalize(float3((l - r) * slope, (u - d) * slope, 1.0));
    }
    // What a polished surface sees: the picture itself, far out of focus, and two soft lamps.
    float3 ink_mirror(Ink k, float2 p, float3 n, float2 sun TEX) {
        float2 to = p + n.xy * float2(k.screen.x * 0.34, k.screen.y * 0.42);
        to = clamp(to, float2(0.0, 0.0), k.screen.xy);
        float3 c = ink_picture(k, to, 4.5 ARG);
        float lamp = ink_step(0.55, 0.98, dot(n.xy, sun) + 0.28);
        float rim = ink_step(0.62, 0.95, dot(n.xy, -sun));
        return c * 1.25 + float3(1.0, 0.98, 0.94) * lamp * 0.85 + c * rim * 0.9;
    }
    float3 ink_bright(float3 c, float goal) { float l = max(0.02, ink_luma(c)); return c * clamp(goal / l, 0.4, 5.0); }

    // Colour with its own cover: rgb already multiplied. Light alone has cover 0.
    float4 ink_over(float4 under, float4 top) { return top + under * (1.0 - top.w); }

    float4 ink_depth(Ink k, float2 p, float y, float2 sun TEX) {
        float unit = k.look.y;
        float2 f = ink_field(k, p ARG);
        float3 air = ink_picture(k, p, 5.0 ARG);
        float3 sky = ink_picture(k, float2(p.x, max(0.0, p.y - unit * 1.5)), 6.0 ARG);
        // The block reaches back into the picture, towards its middle.
        float2 far = k.screen.xy * float2(0.5, 0.62);
        float2 back = (far - p) / max(1.0, length(far - p)) * min(length(far - p) * 0.10, unit * 0.16);
        float side = 0.0;
        float deep = 1.0;
        for (int i = 1; i <= 14; i++) {
            float s = float(i) / 14.0;
            float c = ink_field(k, p - back * s ARG).x;
            if (c > side) { side = c; deep = s; }
        }
        float shadow = ink_step(-0.34, 0.10, ink_field(k, p - float2(-sun.x, -sun.y) * unit * 0.16 ARG).y);
        float4 col = float4(0.0, 0.0, 0.0, shadow * shadow * 0.42);
        float3 body = ink_ramp(k, y);
        body = mix(body, ink_bright(air, 0.62), k.light.z > 0.5 ? 0.18 : 0.42);
        float3 wall = body * mix(0.36, 0.12, deep) + air * 0.22;
        col = ink_over(col, float4(wall, 1.0) * side);
        // The face: lit from above, worn, with the picture's own grain.
        float3 n = ink_normal(k, p, 0.045, 0.75 ARG);
        float lit = 0.80 + 0.34 * dot(n.xy, sun) + 0.16 * (1.0 - y);
        float wear = ink_cloud(p / unit * 9.0) * 0.6 + ink_cloud(p / unit * 34.0) * 0.4;
        float3 face = body * lit * (0.86 + 0.26 * wear) * (0.72 + 0.55 * ink_luma(sky) + 0.12);
        face = face + float3(1.0, 0.97, 0.92) * pow(max(0.0, dot(n.xy, sun)), 2.0) * 0.55;
        // Light from the picture wraps around the edges.
        float wrap = exp(-max(0.0, f.y) * 26.0);
        face = mix(face, face * 0.4 + air * 1.35, wrap * 0.34);
        col = ink_over(col, float4(face, 1.0) * f.x);
        // Mist gathers at the foot.
        float mist = ink_step(0.42, 1.12, y + (ink_cloud(p / unit * 1.6 + float2(k.look.z * 0.02, 0.0)) - 0.5) * 0.9);
        float3 haze = air * 1.12 + 0.02;
        col = float4(mix(col.xyz, haze * col.w, mist * 0.72), col.w) * (1.0 - mist * 0.20);
        return col;
    }
    float4 ink_glass(Ink k, float2 p, float y, float2 sun TEX) {
        float unit = k.look.y;
        float2 f = ink_field(k, p ARG);
        float3 n = ink_normal(k, p, 0.13, 1.5 ARG);
        float drop = ink_step(-0.30, 0.10, ink_field(k, p + sun * unit * 0.07 ARG).y);
        float4 col = float4(0.0, 0.0, 0.0, drop * drop * 0.42);
        // Light gathered by the letters falls beside them.
        float2 q = p + sun * unit * 0.075;
        float caustic = ink_step(0.045, 0.0, abs(ink_field(k, q ARG).y - 0.02));
        float3 near = ink_picture(k, p, 3.0 ARG);
        col = col + float4(ink_bright(near, 0.5) * caustic * 0.10 * (1.0 - f.x), 0.0);
        // Bent, a little differently for each colour.
        float2 bend = n.xy * unit * 0.30;
        float3 seen;
        seen.x = ink_picture(k, p - bend * 0.92, 0.6 ARG).x;
        seen.y = ink_picture(k, p - bend, 0.6 ARG).y;
        seen.z = ink_picture(k, p - bend * 1.08, 0.6 ARG).z;
        seen = ink_rich(seen, 1.18) * 1.14 + 0.075;
        if (k.light.z > 0.5) { seen = mix(seen, seen * ink_ramp(k, y) * 1.7, 0.55); }
        float edge = 1.0 - n.z;
        float3 mirror = ink_mirror(k, p, n, sun ARG);
        float3 body = mix(seen, mirror, clamp(0.06 + edge * 0.85, 0.0, 0.85));
        float line = ink_step(0.030, 0.0, abs(f.y - 0.020));
        body = body + float3(1.0, 1.0, 1.0) * line * (0.20 + 0.65 * max(0.0, dot(n.xy, sun)));
        body = body - edge * ink_step(0.2, 0.9, dot(n.xy, -sun)) * 0.10;
        return ink_over(col, float4(max(body, float3(0.0, 0.0, 0.0)), 1.0) * f.x);
    }
    float4 ink_metal(Ink k, float2 p, float y, float2 sun TEX) {
        float unit = k.look.y;
        float2 f = ink_field(k, p ARG);
        float2 wave = float2(ink_cloud(p / unit * 1.3 + 2.0) - 0.5, ink_cloud(p / unit * 1.3 + 9.0) - 0.5);
        float3 n = ink_normal(k, p, 0.15, 1.35 ARG);
        n = normalize(float3(n.xy + wave * 0.42, n.z));
        float drop = ink_step(-0.26, 0.06, ink_field(k, p + sun * unit * 0.10 ARG).y);
        float4 col = float4(0.0, 0.0, 0.0, drop * drop * 0.55);
        float3 m = ink_mirror(k, p, n, sun ARG);
        // A horizon, as polished metal always shows one.
        float up = -n.y * 0.9 + (0.5 - y) * 0.75 + wave.x * 0.5;
        float band = ink_step(-0.10, 0.02, up) * (1.0 - ink_step(0.02, 0.62, up));
        float grey = 0.20 + 0.62 * ink_step(-0.02, 0.75, up) + 0.55 * band + 0.18 * ink_step(-0.10, -0.75, up);
        float3 own = k.light.z > 0.5 ? ink_bright(ink_ramp(k, 0.5), 0.72) : ink_bright(mix(ink_picture(k, p, 6.0 ARG), float3(0.6, 0.6, 0.6), 0.55), 0.70);
        float3 body = own * grey * 1.18 + m * own * 0.55;
        float spark = pow(max(0.0, dot(n.xy, sun)), 5.0) * 2.4;
        body = body + float3(1.0, 0.98, 0.95) * spark * 0.8;
        float brushed = ink_noise(float2(p.x / unit * 3.0, p.y / unit * 150.0)) - 0.5;
        body = body * (1.0 + brushed * 0.05);
        float line = ink_step(0.018, 0.0, f.y - 0.004);
        body = body * (1.0 - line * 0.35);
        return ink_over(col, float4(body, 1.0) * f.x);
    }
    float4 ink_light(Ink k, float2 p, float y, float2 sun TEX) {
        float unit = k.look.y;
        float2 f = ink_field(k, p ARG);
        float3 hue = ink_rich(ink_ramp(k, y), 1.55);
        hue = hue / max(0.2, max(hue.x, max(hue.y, hue.z)));
        // The tube follows the outline.
        float at = 0.036;
        float away = abs(f.y - at);
        float flick = 0.94 + 0.06 * ink_noise(float2(k.look.z * 3.0, 4.0));
        float tube = ink_step(0.026, 0.013, away);
        float hot = ink_step(0.016, 0.003, away);
        float glow = exp(-away * 19.0) * 0.62 + exp(-max(0.0, abs(f.y - at)) * 5.5) * 0.30;
        // It shines on what is in the picture, more on what faces it.
        float3 near = ink_picture(k, p, 0.0 ARG);
        float3 soft = ink_picture(k, p, 2.5 ARG);
        float relief = clamp(1.0 + (ink_luma(near) - ink_luma(soft)) * 5.0, 0.35, 2.2);
        float spill = exp(-max(0.0, -f.y) * 4.2);
        float3 lit = (near * 1.15 + 0.045) * hue * spill * relief * 1.05;
        float3 c = lit + hue * glow * 0.80;
        float shade = ink_step(-0.10, 0.06, ink_field(k, p + float2(0.0, -unit * 0.075) ARG).y - at + 0.03) * (1.0 - tube);
        float4 col = float4(c * flick, shade * 0.22 + clamp(glow * 0.25, 0.0, 0.3));
        float3 core = mix(hue * 1.1, float3(1.0, 1.0, 1.0), hot * 0.92);
        return ink_over(col, float4(core * flick, 1.0) * tube);
    }
    float4 ink_carved(Ink k, float2 p, float y, float2 sun TEX) {
        float unit = k.look.y;
        float2 f = ink_field(k, p ARG);
        float3 n = ink_normal(k, p, 0.10, 1.25 ARG);
        // Cut inwards: the walls face the other way.
        float3 ground = ink_picture(k, p + n.xy * unit * 0.07, 0.4 ARG);
        float wall = 1.0 - n.z;
        float shade = 0.0;
        for (int i = 1; i <= 8; i++) { shade = shade + (1.0 - ink_field(k, p + sun * unit * 0.022 * float(i) ARG).x); }
        shade = shade / 8.0;
        float dark = 1.0 - ink_step(0.08, 0.36, ink_luma(ink_picture(k, p, 5.0 ARG)));
        float3 body = ground * (0.60 - 0.42 * shade) + ink_bright(ink_picture(k, p, 5.0 ARG) + 0.01, 0.42) * dark * (1.0 - shade * 0.9) * 0.75;
        if (k.light.z > 0.5) { body = mix(body, ink_ramp(k, y) * (0.35 + ink_luma(ground)) * (1.0 - 0.6 * shade), 0.55); }
        float lit = max(0.0, dot(-n.xy, sun));
        body = body + (ink_bright(ink_picture(k, p, 4.0 ARG), 0.55) * 0.75 + 0.08) * lit * wall * 1.6 * (1.0 - shade * 0.4);
        float grain = ink_cloud(p / unit * 30.0) - 0.5;
        body = body * (1.0 + grain * 0.22);
        float lip = ink_step(-0.045, 0.0, f.y) * (1.0 - f.x);
        float2 e = float2(ink_field(k, p + float2(1.0, 0.0) ARG).y - ink_field(k, p - float2(1.0, 0.0) ARG).y, ink_field(k, p + float2(0.0, 1.0) ARG).y - ink_field(k, p - float2(0.0, 1.0) ARG).y);
        float4 col = float4(float3(1.0, 0.97, 0.92) * lip * max(0.0, -dot(normalize(e + 0.00001), sun)) * 0.30, lip * 0.10);
        return ink_over(col, float4(max(body, float3(0.0, 0.0, 0.0)), 1.0) * f.x);
    }
    float4 ink_painted(Ink k, float2 p, float y, float2 sun TEX) {
        float unit = k.look.y;
        float2 q = p / unit;
        // Edges that a brush leaves, and hairs that run along the stroke.
        float rough = (ink_cloud(q * 11.0) - 0.5) * 0.050 + (ink_cloud(q * 40.0) - 0.5) * 0.022;
        float2 f = ink_field(k, p ARG);
        float d = f.y + rough;
        float cover = ink_step(-0.006, 0.010, d);
        float2 along = float2(q.x * 0.94 - q.y * 0.34, q.y * 0.94 + q.x * 0.34);
        along.y = along.y + ink_cloud(q * 1.9) * 0.22;
        float hair = ink_noise(float2(along.x * 2.4, along.y * 34.0)) * 0.55 + ink_noise(float2(along.x * 4.0 + 5.0, along.y * 83.0)) * 0.45;
        float dry = ink_step(0.34, 0.62, hair * 0.50 + ink_cloud(q * 2.6 + 4.0) * 0.62 + clamp(d * 2.0, 0.0, 0.16));
        float3 near = ink_picture(k, p, 0.0 ARG);
        float3 soft = ink_picture(k, p, 3.5 ARG);
        float relief = (ink_luma(near) - ink_luma(soft)) * 1.9;
        // Paint pools towards one side of each letter.
        float pool = ink_cloud(q * 1.7 + 1.0);
        float3 paint = ink_ramp(k, clamp(y + (pool - 0.5) * 0.7, 0.0, 1.0));
        paint = paint * (0.80 + 0.30 * pool + 0.42 * (hair - 0.5)) * (0.80 + 0.42 * clamp(ink_luma(soft) * 1.5, 0.0, 1.0));
        paint = paint * clamp(1.0 + relief, 0.45, 1.6);
        float thick = ink_step(0.045, 0.0, d) * cover;
        paint = paint * (1.0 - thick * 0.26);
        float a = cover * mix(0.42, 0.97, dry);
        // Fine drops around it.
        float2 cell = floor(q * 13.0);
        float2 at = fract(q * 13.0) - 0.5 - (float2(ink_hash(cell), ink_hash(cell + 17.0)) - 0.5) * 0.7;
        float drop = step(0.90, ink_hash(cell + 41.0)) * ink_step(0.17, 0.12, length(at) / (0.3 + ink_hash(cell + 5.0))) * ink_step(-0.24, -0.03, f.y);
        a = max(a, drop * 0.8 * (1.0 - cover));
        return float4(paint, 1.0) * a;
    }
    float4 ink_main(Ink k, float2 p TEX) {
        float unit = k.look.y;
        float2 sun = normalize(float2(-0.55 + 0.35 * sin(k.look.z * 0.23), -0.83));
        float inset = k.light.w;
        float y = clamp((p.y - k.region.y - inset) / max(1.0, k.region.w - inset * 2.0), 0.0, 1.0);
        // One bit for each style: solid 1, glass 2, metal 4, neon 8, carved 16, painted 32. Any of them together.
        int style = int(k.look.x + 0.5);
        float4 col = float4(0.0, 0.0, 0.0, 0.0);
        float faces = 0.0;
        // Each surface gets an equal share of the letters. The solid block comes first, so the others lie on it.
        if ((style & 1) != 0) { faces = 1.0; col = ink_depth(k, p, y, sun ARG); }
        if ((style & 2) != 0) { faces += 1.0; col = ink_over(col, ink_glass(k, p, y, sun ARG) / faces); }
        if ((style & 4) != 0) { faces += 1.0; col = ink_over(col, ink_metal(k, p, y, sun ARG) / faces); }
        if ((style & 16) != 0) { faces += 1.0; col = ink_over(col, ink_carved(k, p, y, sun ARG) / faces); }
        if ((style & 32) != 0) { faces += 1.0; col = ink_over(col, ink_painted(k, p, y, sun ARG) / faces); }
        // Neon tubes run over whatever the letters are made of.
        if ((style & 8) != 0) { col = ink_over(col, ink_light(k, p, y, sun ARG)); }
        float x = (p.x - k.region.x) / k.region.z;
        // A quiet band of light, now and then.
        float at = (x + y * 0.12 - k.more.z) * 9.0;
        float band = exp(-at * at);
        float2 f = ink_field(k, p ARG);
        col = col + float4(1.0, 0.98, 0.94, 0.0) * band * f.x * 0.30 * (style == 32 ? 0.2 : 1.0);
        // It appears unevenly from one side, as if light found it.
        float come = ink_step(0.0, 0.34, k.more.y * 1.5 - x - (ink_cloud(p / unit * 2.2) - 0.5) * 0.35);
        col = col * come;
        if (k.more.w > 0.5) {
            // Whoever stands in front hides it, and throws a soft shadow on it.
            float thrown = ink_figure(k, p + sun * unit * 0.14, 3.0 ARG);
            col = float4(col.xyz * (1.0 - thrown * 0.55), col.w);
            col = col * (1.0 - ink_step(0.35, 0.65, ink_figure(k, p, 0.0 ARG)));
        }
        // Nothing may end at a straight line.
        float2 rim = min(p - k.region.xy, k.region.xy + k.region.zw - p) / max(1.0, inset);
        col = col * ink_step(0.0, 0.75, min(rim.x, rim.y));
        float grain = (ink_hash(p * 3.1 + fract(k.look.z)) - 0.5) * 0.030;
        col = float4(col.xyz + grain * col.w, col.w);
        return clamp(col * k.more.x, 0.0, 1.0);
    }
    struct InkOut { float4 position [[position]]; };
    vertex InkOut ink_vertex(uint id [[vertex_id]]) {
        InkOut out;
        out.position = float4(float2(float((id << 1) & 2), float(id & 2)) * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }
    fragment float4 ink_fragment(InkOut in [[stage_in]], constant float4 *u [[buffer(0)]],
                                 texture2d<float> pic [[texture(0)]], texture2d<float> fld [[texture(1)]], texture2d<float> fig [[texture(2)]]) {
        constexpr sampler smp(address::clamp_to_edge, filter::linear, mip_filter::linear);
        Ink k;
        k.region = u[0]; k.screen = u[1]; k.look = u[2]; k.more = u[3]; k.light = u[4]; k.top = u[5]; k.mid = u[6]; k.low = u[7];
        return ink_main(k, u[8].xy + in.position.xy / u[8].z ARG);
    }
    """
}
