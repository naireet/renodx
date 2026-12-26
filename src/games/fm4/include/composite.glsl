// Shared tail of the game's final composites (generated from the recomp's translations by
// tools/gen_composites.py). Every variant tone maps with
//   V(x) = Hable(x) / white, graded = matrix * LUT(V(x)), code = sqrt(graded)
// which clips at SDR white, reached at the track's white point. The tracks' shoulders are strong: the
// scene at half the white point (sunlit asphalt) already shows at about 90 % of SDR white. So the curve
// is kept and light is added on top of it from EXTEND_FROM of the white point, slowly at first: large
// sunlit areas stay near SDR white, and the sun and glints beyond the white point reach the peak. The
// graded colour is scaled by extended / vanilla, so the SDR range keeps the vanilla grade.

layout(push_constant, std430) uniform Fm4ShaderInjection
{
    layout(offset = 12) float tone_map_type;
    layout(offset = 48) float highlight_range;
    layout(offset = 52) float hdr_output;
} fm4_injection;

const float FM4_CODE_KNEE = 0.8;
const float FM4_LINEAR_KNEE = FM4_CODE_KNEE * FM4_CODE_KNEE;
const float FM4_LINEAR_MAX = 16.0;
const float FM4_EXTEND_FROM = 0.5;
const float FM4_EXTEND_GAIN = 2.2;
const float FM4_EXTEND_LINEAR = 0.2;  // Bends the quadratic rise towards a line.
// marker.hlsli: tells the HUD mask pass that the pixel holds the encoded scene.
const float FM4_ENCODED_SCENE_ALPHA = 1.0 / 3.0;

// Exposed scene + bloom, in any channel order. A generated line sets it where the shader computes it, as
// the register is reused before the end.
vec3 fm4_untonemapped = vec3(0.0);

// params1: y = A, z = B; params_e: x = C*B, y = D*F, z = D*E, w = E/F.
float Fm4Hable(float x, vec4 params1, vec4 params_e)
{
    float a_x = params1.y * x;
    return (x * (a_x + params_e.x) + params_e.z) / (x * (a_x + params1.z) + params_e.y) - params_e.w;
}

// white: Hable(white point).
vec4 Fm4ExtendComposite(vec4 vanilla, float white, vec4 params1, vec4 params_e)
{
    if (fm4_injection.hdr_output == 0.0)
    {
        return vanilla;
    }
    vec3 graded = vanilla.xyz * vanilla.xyz;
    if (fm4_injection.tone_map_type != 0.0)
    {
        // Between the average and the largest channel, so saturated lights extend as well.
        float level = mix(dot(fm4_untonemapped, vec3(1.0 / 3.0)),
            max(fm4_untonemapped.x, max(fm4_untonemapped.y, fm4_untonemapped.z)), 0.5);

        // The white point: the scene value where the vanilla curve reaches SDR white.
        float q = white + params_e.w;
        float a = params1.y * (1.0 - q);
        float b = params_e.x - q * params1.z;
        float c = params_e.z - q * params_e.y;
        float white_point = (-b + sqrt(max(b * b - 4.0 * a * c, 0.0))) / (2.0 * a);
        float above = level / white_point - FM4_EXTEND_FROM;
        if (white_point > 0.0 && above > 0.0)
        {
            float curve = min(Fm4Hable(level, params1, params_e) / white, 1.0);
            float added = FM4_EXTEND_GAIN * above * above / (1.0 + FM4_EXTEND_LINEAR * above);
            graded *= 1.0 + fm4_injection.highlight_range * added / curve;
        }
    }

    vec3 highlights = FM4_CODE_KNEE
        + (1.0 - FM4_CODE_KNEE) * log2(max(graded, vec3(FM4_LINEAR_KNEE)) / FM4_LINEAR_KNEE)
            / log2(FM4_LINEAR_MAX / FM4_LINEAR_KNEE);
    // The log steps are about four 10-bit SDR steps wide: dither them for smooth skies.
    highlights += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 1023.0;
    vec3 code = mix(highlights, sqrt(graded), lessThanEqual(graded, vec3(FM4_LINEAR_KNEE)));
    return vec4(clamp(code, 0.0, 1.0), FM4_ENCODED_SCENE_ALPHA);
}