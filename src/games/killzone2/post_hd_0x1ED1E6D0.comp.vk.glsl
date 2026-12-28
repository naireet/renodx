#version 450
// The post effects above the console's size (POST RESOLUTION), on images. The formulas are post.comp's; what is different is the work (docs/POST.md, "On images"):
// pictures are read where the RSX drew them and the results are written into the textures its last draw reads, blurred pictures are no finer than their blur, and motion blur, depth of field and the
// bloom over them are one pass. T times the console's size: the blurred pictures; S times: the picture itself.
layout(local_size_x = 8, local_size_y = 8) in;
layout(constant_id = 0) const int OP = 0;
const int BLUR = 0, BLUR_ALPHA = 1, FUZZY = 2, CAPTURE = 3, UP_ADD = 4, INTEGRATE = 5, LENS_IN = 6, LENS = 7, ADD = 8, GRAIN = 9, FAR_SOURCE = 10, FAR_BLUR = 11, FINAL = 12;
layout(set = 0, binding = 0) uniform sampler2D A;
layout(set = 0, binding = 1) uniform sampler2D B;
layout(set = 0, binding = 2) uniform sampler2D C;
layout(set = 0, binding = 3) uniform sampler2D D;
layout(set = 0, binding = 4) uniform sampler2D E;
// RenoDX: no format, so the full-size FINAL image can be upgraded to RGBA16F (NVIDIA writes in the view's format).
layout(set = 0, binding = 5) uniform writeonly image2D narrow; // 0 to 255, whole numbers as on the console
layout(set = 0, binding = 6, rgba16f) uniform writeonly image2D wide; // 0 to 4095.9, the console's 12.4 fixed point
layout(std430, set = 0, binding = 7) readonly buffer P { vec4 v[]; } par;
// RenoDX: dof, the add-on's Aim Depth of Field (0 to 1), pushed after K2XPC's 48 bytes (addon.cpp grows the range).
layout(push_constant) uniform K { int w, h, n, at; float a, b, c, d; int flags, F; float rx, ry; float dof; };
#define PAR(k) par.v[(k) >> 2][(k) & 3]
const vec3 LUM = vec3(0.299999982, 0.589999974, 0.109999999);
// RenoDX: the scale for how far out of focus a pixel is: dof where the blur is near (FUZZY marks it red), else 1. Scaling that amount
// shrinks the disc and its fade-in together, as a weaker blur would, instead of mixing a sharp and a blurred picture.
float near_scale(vec4 f) { return f.r > 0.5 / 255.0 ? dof : 1.0; }
void put(ivec2 p, vec4 v) { imageStore(narrow, p, floor(clamp(v, 0.0, 255.0) + 0.002) / 255.0); }
// RenoDX: as put, but colour above 255 is kept for the overbright where the image is upgraded to RGBA16F (the glow, INTEGRATE and ADD); in 8 bits it clips as before.
void put_over(ivec2 p, vec4 v) { vec4 q = floor(clamp(v, 0.0, 255.0) + 0.002); imageStore(narrow, p, vec4(mix(q.rgb, v.rgb, greaterThan(v.rgb, vec3(255.0))), q.a) / 255.0); }
vec4 clip8(vec4 t) { return floor(min(t, 1.0) * 255.0 + 0.5); } // RenoDX: what 8 bits held of a put_over texel, in steps of 255 (RGBA16F holds k/255 only nearly)
vec4 fixed4(vec4 v) { return floor(clamp(v, 0.0, 4095.9) * 16.0 + 0.02) / 16.0; } // the console rounds down at every step; without that the glow comes out half a step of 255 brighter
vec4 texel(sampler2D t, ivec2 p) { return texelFetch(t, clamp(p, ivec2(0), textureSize(t, 0) - 1), 0); }
float curve(int at, float d) { int i = int(d); return mix(PAR(at + i), PAR(at + min(i + 1, 127)), d - float(i)); }
float depth_of(vec4 t) { if ((flags & 8) != 0) return t.r; /* drawn as a 32-bit float (some missions), not as four bytes */ uvec4 b = uvec4(t * 255.0 + 0.5); return uintBitsToFloat(b.a << 24 | b.r << 16 | b.g << 8 | b.b); }
float weight(float alpha) { return 1.0 + alpha * 15.9375; } // alpha says how much brighter than white a pixel is

void main() {
  ivec2 p = ivec2(gl_GlobalInvocationID.xy); if (p.x >= w || p.y >= h) return; vec2 size = vec2(w, h), uv = (vec2(p) + 0.5) / size;
  if (OP == BLUR) { // par[at + k]: {place, weight} of each sample, in pixels of this picture along (a, b); flags 1: wide. Reading a picture twice as large this way halves it too: a sample lies between four of its pixels
    vec4 s = vec4(0); uv *= vec2(rx, ry); /* the part of A that is read */ for (int k = 0; k < n; k++) { vec4 g = par.v[at + k]; s += textureLod(A, uv + vec2(a, b) * g.x, 0.0) * g.y; }
    if ((flags & 1) != 0) imageStore(wide, p, fixed4(s)); else put(p, min(floor(s * 255.0 * c + 0.002), vec4(255)) * d); // c: gain, d: strength of the result
  } else if (OP == BLUR_ALPHA) { // the outer ones of alpha count up to twice (g.z)
    vec4 s = vec4(0); for (int k = 0; k < n; k++) { vec4 g = par.v[at + k]; s += textureLod(A, uv + vec2(a, b) * g.x, 0.0) * g.yyyz; } put(p, s * 255.0);
  } else if (OP == FUZZY) { // depth -> how far out of focus. n x n pixels of the depth for each
    float s = 0.0; for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) s += floor(clamp(a * depth_of(texel(A, p * n + ivec2(x, y))) + b, 0.0, 1.0) * c * 255.0); put(p, vec4(a < 0.0 ? 255.0 : 0.0, 0, 0, s / float(n * n))); // RenoDX: red marks near blur (less out of focus further away: the weapon when aiming); nothing else reads it
  } else if (OP == CAPTURE) { // what shines: brightness, over-brightness and a curve over the depth. A: the picture, 2n x 2n pixels, B: the depth, n x n
    vec4 s = vec4(0); vec2 one = 1.0 / vec2(textureSize(A, 0));
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { ivec2 q = p * n + ivec2(x, y); vec4 t = textureLod(A, vec2(q * 2 + 1) * one, 0.0); float z = clamp(depth_of(texel(B, q)) * 127.0 - 0.5, 0.0, 127.0);
      float k = clamp(t.a * 4.0 + clamp(dot(t.rgb, LUM) * a + b, 0.0, 1.0), 0.0, 1.0) * curve(at, z); s += vec4(t.rgb, 1.0) * k; }
    imageStore(wide, p, fixed4(s * (255.0 / float(n * n))));
  } else if (OP == UP_ADD) { // a level of the glow with its strength (par[at]), and the sum of the smaller ones, half as large, on top (par[n])
    imageStore(wide, p, fixed4(fixed4(texelFetch(A, p, 0) * par.v[at]) + fixed4(textureLod(B, (vec2(p) + 0.5) * 0.5 / vec2(textureSize(B, 0)), 0.0) * par.v[n])));
  } else if (OP == INTEGRATE) { // the same for the largest level, and back to 8 bits; a: the strength of the whole
    vec4 s = fixed4(texelFetch(A, p, 0) * par.v[at]) + fixed4(textureLod(B, (vec2(p) + 0.5) * 0.5 / vec2(textureSize(B, 0)), 0.0) * par.v[n]); vec3 u = floor(s.rgb + 0.01) * a, t = min(u, vec3(1.0)); put_over(p, vec4(u, dot(t, LUM)) * 255.0);
  } else if (OP == LENS_IN) { // half as large, dark towards the edge
    // RenoDX: the mean of the 2x2 pixels the console's bilinear read lands between, each as 8 bits held it, as A may hold more (put_over).
    vec2 q = uv * 2.0 - 1.0 / size - 1.0; float d2 = dot(q, q); d2 *= d2; vec3 m = vec3(0); for (int k = 0; k < 4; k++) m += clip8(texel(A, p * 2 + ivec2(k & 1, k >> 1))).rgb;
    put(p, vec4(floor(m * 0.25 + 0.5) * clamp(1.0 - d2 * d2, 0.0, 1.0), 0));
  } else if (OP == LENS) { // eight reflections of the picture, scaled about its middle
    const vec3 TINT[8] = { vec3(21, 9, 27), vec3(16, 12, 30), vec3(12, 16, 24), vec3(24, 21, 21), vec3(30, 21, 12), vec3(30, 9, 6), vec3(30, 18, 9), vec3(30, 9, 6) };
    const float AT[8] = { -0.238095239, -0.277777761, -0.384615391, -0.555555522, -0.714285672, -0.769230783, 2.5, 1.25 };
    vec3 s = vec3(0); for (int k = 0; k < 8; k++) s += textureLod(A, (uv - 0.5) * 2.0 * AT[k] + 0.5, 0.0).rgb * TINT[k]; put(p, vec4(s * (255.0 / 256.0), 0));
  } else if (OP == ADD) { // flags 1: A counts, 2: B counts
    // RenoDX: A rounded, not floored (RGBA16F holds k/255 a little below it), and kept above white.
    vec4 s = vec4(0); if ((flags & 1) != 0) s += floor(texelFetch(A, p, 0) * 255.0 + 0.5); if ((flags & 2) != 0) s += textureLod(B, uv, 0.0) * 255.0; put_over(p, s);
  } else if (OP == GRAIN) { // how strong the grain is, by brightness: the mean of 2n x 2n samples between four pixels each; flags 1: FILM GRAIN off, 2: LENS REFLECTIONS off
    vec3 s = vec3(0); vec2 one = 1.0 / vec2(textureSize(A, 0)); if ((flags & 1) == 0) for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) s += textureLod(A, vec2((p * n + ivec2(x, y)) * 2 + 1) * one, 0.0).rgb;
    float l = dot(s / float(n * n), LUM), g = min(curve(at, clamp(l * 127.0 - 0.5, 0.0, 127.0)) * 2.0, 255.0); put(p, vec4((flags & 2) != 0 ? vec3(0) : texelFetch(B, p, 0).rgb * 255.0, (flags & 1) != 0 ? 0.0 : g));
  } else if (OP == FAR_SOURCE) { // the mean of F x F pixels as the disc weighs them, times that weight. B: how far out of focus
    float g = textureLod(B, uv, 0.0).a; if (g < 0.5 / 255.0) { imageStore(wide, p, vec4(0)); return; }
    vec4 s = vec4(0); for (int y = 0; y < F; y++) for (int x = 0; x < F; x++) { vec4 t = texel(A, p * F + ivec2(x, y)); s += vec4(t.rgb, 1.0) * weight(t.a); } imageStore(wide, p, s * g);
  } else if (OP == FAR_BLUR) { // the disc on that picture; alpha says whether there is one. a: pixels between two points of the console's grid, at the largest
    vec4 focus = textureLod(B, uv, 0.0); float reach = focus.a * a * near_scale(focus); if (reach * float(F) < 1.4) { imageStore(narrow, p, vec4(0)); return; }
    int m = reach > 1.6 ? 2 : 1, e = 3 * m + m / 2; float lim = 3.3 * float(m); vec4 s = vec4(0); vec2 one = vec2(rx, ry) * reach / float(m) / size;
    for (int y = -e; y <= e; y++) for (int x = -e; x <= e; x++) if (float(x * x + y * y) <= lim * lim) s += textureLod(A, uv + vec2(x, y) * one, 0.0);
    imageStore(narrow, p, s.a > 0.001 ? vec4(s.rgb / s.a, 1.0) : vec4(0));
  } else if (OP == FINAL) { // A: the picture, B: velocity, C: how far out of focus, D: large discs, E: bloom and reflections. flags 1: motion blur, 2: depth of field, 4: E
    vec4 o = vec4(0); // what is laid over the picture: colour times alpha, alpha
    // RenoDX: ob, the overbright of what motion blur and depth of field lay over, times its share of the pixel. Their colour is the
    // samples' mean weighted by weight(a); times the mean weight that is the samples' true mean, so the blurred share keeps its overbright.
    float ob = 0.0;
    if ((flags & 1) != 0) { // samples along the velocity, as many as it covers pixels
      vec3 v = floor(textureLod(B, uv, 0.0).arg * 255.0 + 0.02);
      if (v.x > 0.0) { vec2 reach = (v.yz - 128.0) * vec2(a, b); int m = clamp(int(ceil(length(reach) * 2.0)) + 1, 1, n); vec4 s = vec4(0);
        for (int k = 0; k < m; k++) { vec4 t = texel(A, ivec2(floor(vec2(p) + reach * (m > 1 ? float(2 * k + 1 - m) / float(m - 1) : 0.0) + 0.5))); s += vec4(t.rgb, 1.0) * weight(t.a); }
        o = floor(vec4(min(s.rgb / s.a * 255.0 + 0.002, vec3(255)) * (v.x + 1.0) / 256.0, v.x)); ob = (s.a / float(m) - 1.0) * (v.x / 255.0); } }
    if ((flags & 2) != 0) { // up to 37 samples in a disc whose size is how far out of focus the pixel is
      vec4 focus = textureLod(C, uv, 0.0); float fz = floor(focus.a * 255.0 + 0.02) * near_scale(focus); if (fz > 0.0) {
        float reach = fz * c, t = min(fz * (1.00392163 / 16.0), 1.0), mean = 1.0; vec4 s = vec4(0); // mean: the samples' mean weight (the large discs, D, are 8-bit: none)
        if (reach >= 2.0) { s = textureLod(D, uv, 0.0); if (s.a > 0.01) s.rgb /= s.a; else s.a = 0.0; }
        if (s.a == 0.0) { float fsum = 0.0; for (int y = -3; y <= 3; y++) for (int x = -3; x <= 3; x++) { if (x * x + y * y > 10) continue; ivec2 q = ivec2(floor(vec2(p) + vec2(x, y) * vec2(rx, ry) * reach + 0.5)); vec4 k = texel(A, q); float f = textureLod(C, (vec2(q) + 0.5) / size, 0.0).a; s += vec4(k.rgb, 1.0) * weight(k.a) * f; fsum += f; } s.rgb /= max(s.a, 1e-4); mean = fsum > 1e-4 ? s.a / fsum : 1.0; }
        o = floor(min(o * (1.0 - t) + vec4(min(s.rgb, vec3(1.0)) * 255.0, 255.0) * t + 0.002, vec4(255))); ob = ob * (1.0 - t) + (mean - 1.0) * t; } }
    float cover = o.a / 255.0; vec3 glow = vec3(0); // RenoDX: what motion blur and depth of field cover, and the glow above white
    if ((flags & 4) != 0) {
      // RenoDX: E can hold the glow above white (put_over). The console's bilinear read sees it clipped, so filter by hand: clipped for the blend, the rest for the overbright.
      vec2 f = uv * vec2(textureSize(E, 0)) - 0.5; ivec2 q = ivec2(floor(f)); f -= vec2(q);
      vec4 e00 = texel(E, q), e10 = texel(E, q + ivec2(1, 0)), e01 = texel(E, q + ivec2(0, 1)), e11 = texel(E, q + ivec2(1, 1));
      vec4 e = mix(mix(clip8(e00), clip8(e10), f.x), mix(clip8(e01), clip8(e11), f.x), f.y) / 255.0;
      glow = mix(mix(max(e00.rgb - 1.0, 0.0), max(e10.rgb - 1.0, 0.0), f.x), mix(max(e01.rgb - 1.0, 0.0), max(e11.rgb - 1.0, 0.0), f.x), f.y);
      vec4 g = floor(e * 255.0 + 0.02); o = min(floor(o * (256.0 - g.a) / 256.0) + g, vec4(255)); }
    // RenoDX: the picture A is the front buffer the engine's compose blends this over (dst * (1 - o.a)). That blend happens here so the
    // replaced compose (0x9D4CF431) writes the whole frame. Alpha carries how much brighter than this vanilla rgb the pixel is: the picture's
    // own overbright (1 + a * 15.9375) where motion blur and depth of field don't cover it, theirs (ob) where they do, and the glow above
    // white. The bloom doesn't hide the overbright under it: the console's blend puts its clipped glow there instead, which left the sun a
    // flat disc at white; and a blurred share at 1 left a hard grey patch over the sun while the camera turned.
    vec4 picture = texelFetch(A, p, 0); o /= 255.0;
    vec3 rgb = picture.rgb * (1.0 - o.a) + o.rgb;
    float overbright = (weight(picture.a) - 1.0) * (1.0 - cover) + ob + dot(glow, LUM) / max(dot(rgb, LUM), 1.0 / 255.0);
    imageStore(narrow, p, vec4(rgb, 1.0 + overbright));
  }
}
