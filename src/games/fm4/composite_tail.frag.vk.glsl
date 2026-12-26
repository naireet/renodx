#version 450
// Added by the add-on to the end of the game's final composites (addon.cpp, utils/xenos_spirv.hpp), which all
// tone map with
//   V(x) = Hable(x) / white, graded = matrix * LUT(V(x)), code = sqrt(graded)
// and clip at SDR white, reached at the track's white point. The tracks' shoulders are strong: the
// scene at half the white point (sunlit asphalt) already shows at about 90 % of SDR white. So the curve
// is kept and light is added on top of it from EXTEND_FROM of the white point, slowly at first: large
// sunlit areas stay near SDR white, and the sun and glints beyond the white point reach the peak. The
// graded colour is scaled by extended / vanilla, so the SDR range keeps the vanilla grade.

// ShaderInjectData in shared.h.
layout(push_constant, std430) uniform Fm4ShaderInjection
{
    layout(offset = 12) float tone_map_type;
    layout(offset = 48) float highlight_range;
    layout(offset = 52) float hdr_output;
} fm4_injection;

layout(location = 0) in vec4 vanilla;
// Exposed scene + bloom in xyz, in any channel order.
layout(location = 1) in vec4 exposed;
// Hable's constants. y = A, z = B; then x = C*B, y = D*F, z = D*E, w = E/F.
layout(location = 2) in vec4 params1;
layout(location = 3) in vec4 params_e;
// xy: scene coordinates.
layout(location = 4) in vec4 interpolator_0;
// z: Hable(white point).
layout(location = 5) in vec4 interpolator_1;

layout(location = 0) out vec4 color;

// encoding.hlsli
const float FM4_CODE_KNEE = 0.8;
const float FM4_LINEAR_KNEE = FM4_CODE_KNEE * FM4_CODE_KNEE;
const float FM4_LINEAR_MAX = 16.0;
// marker.hlsli
const float FM4_ENCODED_SCENE_ALPHA = 1.0 / 3.0;

const float FM4_EXTEND_FROM = 0.5;
const float FM4_EXTEND_GAIN = 2.2;
const float FM4_EXTEND_LINEAR = 0.2;  // Bends the quadratic rise towards a line.

void main()
{
    vec3 graded = vanilla.xyz * vanilla.xyz;
    if (fm4_injection.tone_map_type != 0.0)
    {
        // Between the average and the largest channel, so saturated lights extend as well.
        float level = mix(dot(exposed.xyz, vec3(1.0 / 3.0)), max(exposed.x, max(exposed.y, exposed.z)), 0.5);

        // The white point: the scene value where the vanilla curve reaches SDR white.
        float white = interpolator_1.z;
        float q = white + params_e.w;
        float a = params1.y * (1.0 - q);
        float b = params_e.x - q * params1.z;
        float c = params_e.z - q * params_e.y;
        float white_point = (-b + sqrt(max(b * b - 4.0 * a * c, 0.0))) / (2.0 * a);
        float above = level / white_point - FM4_EXTEND_FROM;
        if (white_point > 0.0 && above > 0.0)
        {
            float a_x = params1.y * level;
            float hable = (level * (a_x + params_e.x) + params_e.z) / (level * (a_x + params1.z) + params_e.y) - params_e.w;
            float added = FM4_EXTEND_GAIN * above * above / (1.0 + FM4_EXTEND_LINEAR * above);
            graded *= 1.0 + fm4_injection.highlight_range * added / min(hable / white, 1.0);
        }
    }

    vec3 highlights = FM4_CODE_KNEE
        + (1.0 - FM4_CODE_KNEE) * log2(max(graded, vec3(FM4_LINEAR_KNEE)) / FM4_LINEAR_KNEE)
            / log2(FM4_LINEAR_MAX / FM4_LINEAR_KNEE);
    // The log steps are about four 10-bit SDR steps wide: dither them for smooth skies.
    vec2 pixel = floor(interpolator_0.xy / max(fwidth(interpolator_0.xy), vec2(1e-6)));
    highlights += (fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))) - 0.5) / 1023.0;
    vec3 code = mix(highlights, sqrt(graded), lessThanEqual(graded, vec3(FM4_LINEAR_KNEE)));
    color = fm4_injection.hdr_output != 0.0 ? vec4(clamp(code, 0.0, 1.0), FM4_ENCODED_SCENE_ALPHA) : vanilla;
}
