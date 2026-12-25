#version 460
// Bayonetta 2 plain scene copy to the window image (B2recomp 0.3.5, translated guest shader, decompiled with spirv-cross).
// Vanilla maths verbatim; RenoDX changes are marked.
#extension GL_EXT_demote_to_helper_invocation : require
layout(set = 0, binding = 51, std430) readonly buffer CB11
{
    uint c11[];
} _214;
layout(set = 0, binding = 42, std430) readonly buffer CB2
{
    uint c2[];
} _294;
layout(push_constant, std430) uniform MXPC
{
    uvec2 mx_alpha;
    float mx_point_size;
    // RenoDX injection (ShaderInjectData in shared.h), appended after the guest's 16 bytes.
    layout(offset = 16) float rdx_peak_nits;
    float rdx_game_nits;
    float rdx_ui_nits;
    float rdx_tone_map_type;
    float rdx_gamma_correction;
    float rdx_swap_chain_output_preset;
    float rdx_output_hdr;
    float rdx_highlights;
} _25;
layout(set = 1, binding = 40) uniform sampler2D mx_t0_sampler2D;
layout(location = 0) in vec4 in_attr0;
layout(location = 0) out vec4 frag0;
bool cz;
bool cs;
bool ccf;
bool cov;
bool mx_alpha_ok(float a)
{
    uint f = _25.mx_alpha.x;
    float r = uintBitsToFloat(_25.mx_alpha.y);
    bool _44;
    if ((f == 0u) || (f >= 8u))
    {
        _44 = true;
    }
    else
    {
        bool _51;
        if (f == 1u)
        {
            _51 = false;
        }
        else
        {
            bool _58;
            if (f == 2u)
            {
                _58 = a < r;
            }
            else
            {
                bool _68;
                if (f == 3u)
                {
                    _68 = a == r;
                }
                else
                {
                    bool _78;
                    if (f == 4u)
                    {
                        _78 = a <= r;
                    }
                    else
                    {
                        bool _88;
                        if (f == 5u)
                        {
                            _88 = a > r;
                        }
                        else
                        {
                            bool _98;
                            if (f == 6u)
                            {
                                _98 = a != r;
                            }
                            else
                            {
                                _98 = a >= r;
                            }
                            _88 = _98;
                        }
                        _78 = _88;
                    }
                    _68 = _78;
                }
                _58 = _68;
            }
            _51 = _58;
        }
        _44 = _51;
    }
    return _44;
}
void main()
{
    cz = false;
    cs = false;
    ccf = false;
    cov = false;
    uint r0 = 0u;
    uint r1 = 0u;
    uint r2 = 0u;
    uint r3 = 0u;
    uint r4 = 0u;
    uint r5 = 0u;
    uint r6 = 0u;
    uint rz = 0u;
    float f = uintBitsToFloat(floatBitsToUint(gl_FragCoord.w));
    r6 = floatBitsToUint(f);
    float f_1 = uintBitsToFloat(floatBitsToUint(in_attr0.x));
    f_1 *= gl_FragCoord.w;
    r4 = floatBitsToUint(f_1);
    float f_2 = uintBitsToFloat(floatBitsToUint(in_attr0.y));
    f_2 *= gl_FragCoord.w;
    r0 = floatBitsToUint(f_2);
    float f_3 = 1.0 / uintBitsToFloat(r6);
    r5 = floatBitsToUint(f_3);
    float f_4 = uintBitsToFloat(r5) * uintBitsToFloat(r4);
    r4 = floatBitsToUint(f_4);
    float f_5 = uintBitsToFloat(r5) * uintBitsToFloat(r0);
    r5 = floatBitsToUint(f_5);
    vec4 tv = texture(mx_t0_sampler2D, vec2(uintBitsToFloat(r4), uintBitsToFloat(r5)));
    r0 = floatBitsToUint(tv.x);
    r1 = floatBitsToUint(tv.y);
    r2 = floatBitsToUint(tv.z);
    r3 = floatBitsToUint(tv.w);
    float f_6 = uintBitsToFloat(r0) * uintBitsToFloat(_214.c11[16]);
    r0 = floatBitsToUint(f_6);
    float f_7 = uintBitsToFloat(r1) * uintBitsToFloat(_214.c11[17]);
    r1 = floatBitsToUint(f_7);
    float f_8 = uintBitsToFloat(r2) * uintBitsToFloat(_214.c11[18]);
    r2 = floatBitsToUint(f_8);
    float f_9 = uintBitsToFloat(r3) * uintBitsToFloat(_214.c11[19]);
    r3 = floatBitsToUint(f_9);
    // RenoDX: the game has no tonemap. Its materials write display codes and the 8-bit scene image cut them at 1; that
    // image is RGBA16F now, so the range is here. Up to SDR white the picture is the game's own. Above it the largest
    // channel rolls off to peak / game brightness.
    {
        vec3 rdx_code = vec3(uintBitsToFloat(r0), uintBitsToFloat(r1), uintBitsToFloat(r2));
        rdx_code = clamp(mix(rdx_code, vec3(0.0), isnan(rdx_code)), vec3(0.0), vec3(16.0));
        if (_25.rdx_tone_map_type != 0.0 && _25.rdx_output_hdr != 0.0) {
            bool rdx_srgb = _25.rdx_gamma_correction == 0.0;
            vec3 rdx_linear = rdx_srgb
                ? mix(rdx_code / 12.92, pow((rdx_code + 0.055) / 1.055, vec3(2.4)), greaterThan(rdx_code, vec3(0.04045)))
                : pow(rdx_code, vec3(2.2));
            float rdx_max = max(rdx_linear.r, max(rdx_linear.g, rdx_linear.b));
            if (rdx_max > 1.0) {
                float rdx_range = max(_25.rdx_peak_nits / _25.rdx_game_nits - 1.0, 1e-3);
                float rdx_over = (rdx_max - 1.0) * _25.rdx_highlights;
                // Half the hue comes from the game's own per-channel clip, which turns bright gold yellow, not orange.
                rdx_linear = mix(rdx_linear / rdx_max, min(rdx_linear, vec3(1.0)), 0.5)
                             * (1.0 + rdx_range * (1.0 - exp(-rdx_over / rdx_range)));
            }
            rdx_linear *= _25.rdx_game_nits / _25.rdx_ui_nits;
            rdx_code = rdx_srgb
                ? mix(rdx_linear * 12.92, 1.055 * pow(rdx_linear, vec3(1.0 / 2.4)) - 0.055, greaterThan(rdx_linear, vec3(0.0031308)))
                : pow(rdx_linear, vec3(1.0 / 2.2));
        } else {
            rdx_code = min(rdx_code, vec3(1.0));
        }
        r0 = floatBitsToUint(rdx_code.r);
        r1 = floatBitsToUint(rdx_code.g);
        r2 = floatBitsToUint(rdx_code.b);
        r3 = floatBitsToUint(clamp(uintBitsToFloat(r3), 0.0, 1.0));
    }
    if (true)
    {
        frag0 = vec4(uintBitsToFloat(r0), uintBitsToFloat(r1), uintBitsToFloat(r2), uintBitsToFloat(r3));
        float param = frag0.w;
        if (!mx_alpha_ok(param))
        {
            demote;
        }
        return;
    }
    frag0 = vec4(uintBitsToFloat(r0), uintBitsToFloat(r1), uintBitsToFloat(r2), uintBitsToFloat(r3));
    float param_1 = frag0.w;
    if (!mx_alpha_ok(param_1))
    {
        demote;
    }
}
