#version 450
// Added by the add-on to the end of the game's BloomTonemap composites (addon.cpp, utils/xenos_spirv.hpp), which
// all tone map with
//   V(x) = Hable(x) / white, graded = matrix * LUT(V(x)), code = sqrt(graded)
// and clip at SDR white. Here the curve continues along its tangent above EXTEND_FROM, and the graded
// colour is scaled by extended / vanilla, so the SDR range keeps the vanilla grade and the light the game
// clipped is kept.

// ShaderInjectData in shared.h.
layout(push_constant, std430) uniform Fh1ShaderInjection
{
    layout(offset = 12) float tone_map_type;
    layout(offset = 48) float highlight_range;
    layout(offset = 52) float hdr_output;
} fh1_injection;

layout(location = 0) in vec4 vanilla;
// Exposed scene + bloom in xyz, in any channel order.
layout(location = 1) in vec4 exposed;
// filmicParams1: y = A, z = B. filmicParamsE: x = C*B, y = D*F, z = D*E, w = E/F.
layout(location = 2) in vec4 params1;
layout(location = 3) in vec4 params_e;
// xy: scene coordinates.
layout(location = 4) in vec4 interpolator_0;
// z: Hable(white point).
layout(location = 5) in vec4 interpolator_1;

layout(location = 0) out vec4 color;

// encoding.hlsli
const float FH1_CODE_KNEE = 0.8;
const float FH1_LINEAR_KNEE = FH1_CODE_KNEE * FH1_CODE_KNEE;
const float FH1_LINEAR_MAX = 12.0;
const float FH1_EXTEND_FROM = 0.5;

float Hable(float x)
{
    float a_x = params1.y * x;
    return (x * (a_x + params_e.x) + params_e.z) / (x * (a_x + params1.z) + params_e.y) - params_e.w;
}

void main()
{
    vec3 graded = vanilla.xyz * vanilla.xyz;
    if (fh1_injection.tone_map_type != 0.0)
    {
        // Between the average and the largest channel, so saturated lights extend as well.
        float level = mix(dot(exposed.xyz, vec3(1.0 / 3.0)), max(exposed.x, max(exposed.y, exposed.z)), 0.5);

        // The scene value where the vanilla curve gives EXTEND_FROM.
        float white = interpolator_1.z;
        float q = FH1_EXTEND_FROM * white + params_e.w;
        float a = params1.y * (1.0 - q);
        float b = params_e.x - q * params1.z;
        float c = params_e.z - q * params_e.y;
        float pivot = (-b + sqrt(max(b * b - 4.0 * a * c, 0.0))) / (2.0 * a);
        if (level > pivot && pivot > 0.0)
        {
            float delta = pivot * 0.01;
            float slope = (Hable(pivot + delta) - Hable(pivot - delta)) / (2.0 * delta * white);
            float extended = FH1_EXTEND_FROM + slope * (level - pivot);
            graded *= mix(1.0, max(extended / min(Hable(level) / white, 1.0), 1.0), fh1_injection.highlight_range);
        }
    }

    vec3 highlights = FH1_CODE_KNEE
        + (1.0 - FH1_CODE_KNEE) * log2(max(graded, vec3(FH1_LINEAR_KNEE)) / FH1_LINEAR_KNEE)
            / log2(FH1_LINEAR_MAX / FH1_LINEAR_KNEE);
    // The log steps are about four 10-bit SDR steps wide: dither them for smooth skies.
    vec2 pixel = floor(interpolator_0.xy / max(fwidth(interpolator_0.xy), vec2(1e-6))) + 0.5;
    highlights += (fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))) - 0.5) / 1023.0;
    vec3 code = mix(highlights, sqrt(graded), lessThanEqual(graded, vec3(FH1_LINEAR_KNEE)));
    color = fh1_injection.hdr_output != 0.0 ? vec4(clamp(code, 0.0, 1.0), vanilla.w) : vanilla;
}
