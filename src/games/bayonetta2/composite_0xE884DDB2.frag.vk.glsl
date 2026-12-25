#version 460
// Bayonetta 2 final composite with a film overlay (B2recomp 0.3.5, translated guest shader, decompiled with spirv-cross).
// Vanilla maths verbatim; RenoDX changes are marked.
#extension GL_EXT_demote_to_helper_invocation : require
layout(set = 0, binding = 51, std430) readonly buffer CB11
{
    uint c11[];
} _209;
layout(set = 0, binding = 41, std430) readonly buffer CB1
{
    uint c1[];
} _330;
layout(set = 0, binding = 42, std430) readonly buffer CB2
{
    uint c2[];
} _791;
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
layout(set = 1, binding = 42) uniform sampler2D mx_t2_sampler2D;
layout(set = 1, binding = 43) uniform sampler2D mx_t3_sampler2D;
layout(set = 1, binding = 41) uniform sampler2D mx_t1_sampler2D;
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
    uint r7 = 0u;
    uint r8 = 0u;
    uint r9 = 0u;
    uint r10 = 0u;
    uint r11 = 0u;
    uint r12 = 0u;
    uint r13 = 0u;
    uint r14 = 0u;
    uint r15 = 0u;
    uint rz = 0u;
    r4 = 0u;
    float f = uintBitsToFloat(floatBitsToUint(gl_FragCoord.w));
    r2 = floatBitsToUint(f);
    r15 = 0u;
    float f_1 = 1.0 / uintBitsToFloat(r2);
    r2 = floatBitsToUint(f_1);
    float f_2 = uintBitsToFloat(floatBitsToUint(in_attr0.x));
    f_2 *= gl_FragCoord.w;
    f_2 *= uintBitsToFloat(r2);
    r5 = floatBitsToUint(f_2);
    float f_3 = uintBitsToFloat(floatBitsToUint(in_attr0.y));
    f_3 *= gl_FragCoord.w;
    f_3 *= uintBitsToFloat(r2);
    r8 = floatBitsToUint(f_3);
    vec4 tv = texture(mx_t0_sampler2D, vec2(uintBitsToFloat(r5), uintBitsToFloat(r8)));
    r10 = floatBitsToUint(tv.x);
    r11 = floatBitsToUint(tv.y);
    r9 = floatBitsToUint(tv.z);
    r3 = 0u;
    r0 = _209.c11[36];
    r1 = _209.c11[37];
    float f_4 = fma(uintBitsToFloat(r5), uintBitsToFloat(r0), uintBitsToFloat(_209.c11[38]));
    r0 = floatBitsToUint(f_4);
    float f_5 = fma(uintBitsToFloat(r8), uintBitsToFloat(r1), uintBitsToFloat(_209.c11[39]));
    r1 = floatBitsToUint(f_5);
    vec4 tv_1 = texture(mx_t2_sampler2D, vec2(clamp(uintBitsToFloat(r10), 0.0, 1.0), uintBitsToFloat(r4)));
    r10 = floatBitsToUint(tv_1.x * max(uintBitsToFloat(r10), 1.0));  // RenoDX: the curve ends at 1, the excess is carried past it
    vec4 tv_2 = texture(mx_t2_sampler2D, vec2(clamp(uintBitsToFloat(r11), 0.0, 1.0), uintBitsToFloat(r15)));
    r11 = floatBitsToUint(tv_2.x * max(uintBitsToFloat(r11), 1.0));  // RenoDX: the curve ends at 1, the excess is carried past it
    vec4 tv_3 = texture(mx_t2_sampler2D, vec2(clamp(uintBitsToFloat(r9), 0.0, 1.0), uintBitsToFloat(r3)));
    r9 = floatBitsToUint(tv_3.x * max(uintBitsToFloat(r9), 1.0));  // RenoDX: the curve ends at 1, the excess is carried past it
    vec4 tv_4 = texture(mx_t3_sampler2D, vec2(uintBitsToFloat(r0), uintBitsToFloat(r1)));
    r2 = floatBitsToUint(tv_4.x);
    r3 = floatBitsToUint(tv_4.y);
    r0 = floatBitsToUint(tv_4.z);
    r1 = floatBitsToUint(tv_4.w);
    vec4 tv_5 = texture(mx_t1_sampler2D, vec2(uintBitsToFloat(r5), uintBitsToFloat(r8)));
    r6 = floatBitsToUint(tv_5.x);
    r7 = floatBitsToUint(tv_5.y);
    r4 = floatBitsToUint(tv_5.z);
    r5 = floatBitsToUint(tv_5.w);
    float f_6 = uintBitsToFloat(r10) * 0.298911988735198974609375;
    r12 = floatBitsToUint(f_6);
    float f_7 = fma(uintBitsToFloat(r11), uintBitsToFloat(_330.c1[0]), uintBitsToFloat(r12));
    r12 = floatBitsToUint(f_7);
    float f_8 = fma(uintBitsToFloat(r9), uintBitsToFloat(_330.c1[1]), uintBitsToFloat(r12));
    r13 = floatBitsToUint(f_8);
    float f_9 = uintBitsToFloat(r10) + (-uintBitsToFloat(r13));
    r12 = floatBitsToUint(f_9);
    float f_10 = fma(uintBitsToFloat(r12), uintBitsToFloat(_209.c11[24]), uintBitsToFloat(r10));
    r12 = floatBitsToUint(f_10);
    float f_11 = uintBitsToFloat(r9) + (-uintBitsToFloat(r13));
    r10 = floatBitsToUint(f_11);
    float f_12 = fma(uintBitsToFloat(r10), uintBitsToFloat(_209.c11[26]), uintBitsToFloat(r9));
    r9 = floatBitsToUint(f_12);
    float f_13 = uintBitsToFloat(r8) * (-uintBitsToFloat(_209.c11[23]));
    r10 = floatBitsToUint(f_13);
    r8 = _209.c11[20];
    float f_14 = uintBitsToFloat(r11) + (-uintBitsToFloat(r13));
    r14 = floatBitsToUint(f_14);
    float f_15 = fma(uintBitsToFloat(r10), uintBitsToFloat(r8), uintBitsToFloat(_209.c11[20]));
    f_15 = clamp(f_15, 0.0, 1.0);
    r8 = floatBitsToUint(f_15);
    float f_16 = uintBitsToFloat(r8) * uintBitsToFloat(r8);
    r13 = floatBitsToUint(f_16);
    r8 = _209.c11[21];
    float f_17 = fma(uintBitsToFloat(r12), uintBitsToFloat(_209.c11[16]), uintBitsToFloat(r13));
    r12 = floatBitsToUint(f_17);
    r13 = _209.c11[22];
    float f_18 = fma(uintBitsToFloat(r10), uintBitsToFloat(r8), uintBitsToFloat(_209.c11[21]));
    f_18 = clamp(f_18, 0.0, 1.0);
    r8 = floatBitsToUint(f_18);
    float f_19 = fma(uintBitsToFloat(r10), uintBitsToFloat(r13), uintBitsToFloat(_209.c11[22]));
    f_19 = clamp(f_19, 0.0, 1.0);
    r10 = floatBitsToUint(f_19);
    float f_20 = fma(uintBitsToFloat(r14), uintBitsToFloat(_209.c11[25]), uintBitsToFloat(r11));
    r11 = floatBitsToUint(f_20);
    float f_21 = uintBitsToFloat(r8) * uintBitsToFloat(r8);
    r8 = floatBitsToUint(f_21);
    float f_22 = uintBitsToFloat(r10) * uintBitsToFloat(r10);
    r10 = floatBitsToUint(f_22);
    float f_23 = fma(uintBitsToFloat(r11), uintBitsToFloat(_209.c11[17]), uintBitsToFloat(r8));
    r13 = floatBitsToUint(f_23);
    float f_24 = fma(uintBitsToFloat(r9), uintBitsToFloat(_209.c11[18]), uintBitsToFloat(r10));
    r9 = floatBitsToUint(f_24);
    float f_25 = uintBitsToFloat(r5) * uintBitsToFloat(_209.c11[31]);
    r5 = floatBitsToUint(f_25);
    r8 = _209.c11[43];
    float f_26 = uintBitsToFloat(r2) * uintBitsToFloat(_209.c11[40]);
    r2 = floatBitsToUint(f_26);
    float f_27 = uintBitsToFloat(r3) * uintBitsToFloat(_209.c11[41]);
    r10 = floatBitsToUint(f_27);
    float f_28 = uintBitsToFloat(r1) * uintBitsToFloat(_209.c11[43]);
    r11 = floatBitsToUint(f_28);
    float f_29 = fma(uintBitsToFloat(r6), uintBitsToFloat(_209.c11[28]), uintBitsToFloat(r12));
    r6 = floatBitsToUint(f_29);
    float f_30 = fma(uintBitsToFloat(r7), uintBitsToFloat(_209.c11[29]), uintBitsToFloat(r13));
    r7 = floatBitsToUint(f_30);
    float f_31 = fma(uintBitsToFloat(r4), uintBitsToFloat(_209.c11[30]), uintBitsToFloat(r9));
    r4 = floatBitsToUint(f_31);
    float f_32 = uintBitsToFloat(r0) * uintBitsToFloat(_209.c11[42]);
    r1 = floatBitsToUint(f_32);
    float f_33 = uintBitsToFloat(r5) * uintBitsToFloat(_209.c11[35]);
    r3 = floatBitsToUint(f_33);
    float f_34 = fma(uintBitsToFloat(r2), uintBitsToFloat(r8), -uintBitsToFloat(_209.c11[43]));
    r5 = floatBitsToUint(f_34);
    float f_35 = fma(uintBitsToFloat(r10), uintBitsToFloat(r8), -uintBitsToFloat(_209.c11[43]));
    r10 = floatBitsToUint(f_35);
    float f_36 = fma(uintBitsToFloat(r11), uintBitsToFloat(r8), -uintBitsToFloat(_209.c11[43]));
    r9 = floatBitsToUint(f_36);
    float f_37 = uintBitsToFloat(r6) * uintBitsToFloat(_209.c11[32]);
    r0 = floatBitsToUint(f_37);
    float f_38 = uintBitsToFloat(r7) * uintBitsToFloat(_209.c11[33]);
    r7 = floatBitsToUint(f_38);
    float f_39 = uintBitsToFloat(r4) * uintBitsToFloat(_209.c11[34]);
    r2 = floatBitsToUint(f_39);
    float f_40 = fma(uintBitsToFloat(r1), uintBitsToFloat(r8), -uintBitsToFloat(_209.c11[43]));
    r8 = floatBitsToUint(f_40);
    float f_41 = fma(uintBitsToFloat(r3), uintBitsToFloat(r9), uintBitsToFloat(r3));
    r3 = floatBitsToUint(f_41);
    float f_42 = fma(uintBitsToFloat(r0), uintBitsToFloat(r5), uintBitsToFloat(r0));
    r0 = floatBitsToUint(f_42);
    float f_43 = fma(uintBitsToFloat(r7), uintBitsToFloat(r10), uintBitsToFloat(r7));
    r1 = floatBitsToUint(f_43);
    float f_44 = fma(uintBitsToFloat(r2), uintBitsToFloat(r8), uintBitsToFloat(r2));
    r2 = floatBitsToUint(f_44);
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
