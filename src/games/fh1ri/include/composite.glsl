// Shared tail of the game's BloomTonemap composites (generated from the decompiles by
// tools/gen_composites.py). Every variant tone maps with
//   V(x) = Hable(x) / white, graded = matrix * LUT(V(x)), code = sqrt(graded)
// which clips at SDR white. Here the curve continues along its tangent above EXTEND_FROM, and the
// graded colour is scaled by extended / vanilla, so the SDR range keeps the vanilla grade and the
// light the game clipped is kept.

layout(push_constant, std430) uniform Fh1ShaderInjection
{
    layout(offset = 12) float tone_map_type;
    layout(offset = 48) float highlight_range;
    layout(offset = 52) float hdr_output;
} fh1_injection;

const float FH1_CODE_KNEE = 0.8;
const float FH1_LINEAR_KNEE = FH1_CODE_KNEE * FH1_CODE_KNEE;
const float FH1_LINEAR_MAX = 12.0;
const float FH1_EXTEND_FROM = 0.5;

// params1: y = A, z = B; params_e: x = C*B, y = D*F, z = D*E, w = E/F.
float Fh1Hable(float x, vec4 params1, vec4 params_e)
{
    float a_x = params1.y * x;
    return (x * (a_x + params_e.x) + params_e.z) / (x * (a_x + params1.z) + params_e.y) - params_e.w;
}

// Scene value where the vanilla curve gives FH1_EXTEND_FROM.
float Fh1SolveHable(float target, vec4 params1, vec4 params_e)
{
    float q = target + params_e.w;
    float a = params1.y * (1.0 - q);
    float b = params_e.x - q * params1.z;
    float c = params_e.z - q * params_e.y;
    return (-b + sqrt(max(b * b - 4.0 * a * c, 0.0))) / (2.0 * a);
}

vec3 Fh1EncodeScene(vec3 linear_color)
{
    linear_color = max(linear_color, vec3(0.0));
    vec3 highlights = FH1_CODE_KNEE
        + (1.0 - FH1_CODE_KNEE) * log2(max(linear_color, vec3(FH1_LINEAR_KNEE)) / FH1_LINEAR_KNEE)
            / log2(FH1_LINEAR_MAX / FH1_LINEAR_KNEE);
    // The log steps are about four 10-bit SDR steps wide: dither them for smooth skies.
    float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5;
    highlights += noise / 1023.0;
    return clamp(mix(highlights, sqrt(linear_color), lessThanEqual(linear_color, vec3(FH1_LINEAR_KNEE))), 0.0, 1.0);
}

// untonemapped: exposed scene + bloom, in any channel order. white: Hable(white point).
vec3 Fh1ExtendComposite(vec3 vanilla_code, vec3 untonemapped, float white, vec4 params1, vec4 params_e)
{
    if (fh1_injection.hdr_output == 0.0)
    {
        return vanilla_code;
    }
    vec3 graded = vanilla_code * vanilla_code;
    if (fh1_injection.tone_map_type != 0.0)
    {
        // Between the average and the largest channel, so saturated lights extend as well.
        float level = mix(dot(untonemapped, vec3(1.0 / 3.0)),
            max(untonemapped.x, max(untonemapped.y, untonemapped.z)), 0.5);
        float pivot = Fh1SolveHable(FH1_EXTEND_FROM * white, params1, params_e);
        if (level > pivot && pivot > 0.0)
        {
            float delta = pivot * 0.01;
            float slope = (Fh1Hable(pivot + delta, params1, params_e) - Fh1Hable(pivot - delta, params1, params_e))
                / (2.0 * delta * white);
            float extended = FH1_EXTEND_FROM + slope * (level - pivot);
            float vanilla = min(Fh1Hable(level, params1, params_e) / white, 1.0);
            graded *= mix(1.0, max(extended / vanilla, 1.0), fh1_injection.highlight_range);
        }
    }
    return Fh1EncodeScene(graded);
}
