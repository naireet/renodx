#version 460
// Bayonetta 2 bloom extract (scene alpha is the glow mask) (B2recomp 0.3.5, translated guest shader, decompiled with spirv-cross).
// Vanilla maths verbatim; RenoDX changes are marked.
#extension GL_EXT_demote_to_helper_invocation : require
layout(set = 0, binding = 51, std430) readonly buffer CB11
{
    uint c11[];
} _186;
layout(set = 0, binding = 41, std430) readonly buffer CB1
{
    uint c1[];
} _499;
layout(set = 0, binding = 42, std430) readonly buffer CB2
{
    uint c2[];
} _693;
layout(push_constant, std430) uniform MXPC
{
    uvec2 mx_alpha;
    float mx_point_size;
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
    uint r7 = 0u;
    uint r8 = 0u;
    uint r9 = 0u;
    uint r10 = 0u;
    uint r11 = 0u;
    uint rz = 0u;
    r2 = 1073741824u;
    float f = uintBitsToFloat(floatBitsToUint(gl_FragCoord.w));
    r9 = floatBitsToUint(f);
    float f_1 = 1.0 / uintBitsToFloat(r9);
    r10 = floatBitsToUint(f_1);
    float f_2 = uintBitsToFloat(floatBitsToUint(in_attr0.x));
    f_2 *= gl_FragCoord.w;
    f_2 *= uintBitsToFloat(r10);
    r0 = floatBitsToUint(f_2);
    float f_3 = uintBitsToFloat(floatBitsToUint(in_attr0.y));
    f_3 *= gl_FragCoord.w;
    f_3 *= uintBitsToFloat(r10);
    r1 = floatBitsToUint(f_3);
    float f_4 = fma(uintBitsToFloat(r2), -uintBitsToFloat(_186.c11[22]), uintBitsToFloat(r0));
    r4 = floatBitsToUint(f_4);
    float f_5 = fma(uintBitsToFloat(r2), -uintBitsToFloat(_186.c11[23]), uintBitsToFloat(r1));
    r6 = floatBitsToUint(f_5);
    float f_6 = fma(uintBitsToFloat(r2), uintBitsToFloat(_186.c11[22]), uintBitsToFloat(r0));
    r0 = floatBitsToUint(f_6);
    float f_7 = fma(uintBitsToFloat(r2), uintBitsToFloat(_186.c11[23]), uintBitsToFloat(r1));
    r1 = floatBitsToUint(f_7);
    vec4 tv = clamp(texture(mx_t0_sampler2D, vec2(uintBitsToFloat(r4), uintBitsToFloat(r6))), 0.0, 1.0);  // RenoDX: as the 8-bit scene did, so the bloom stays vanilla
    r6 = floatBitsToUint(tv.x);
    r7 = floatBitsToUint(tv.y);
    r4 = floatBitsToUint(tv.z);
    r5 = floatBitsToUint(tv.w);
    vec4 tv_1 = clamp(texture(mx_t0_sampler2D, vec2(uintBitsToFloat(r0), uintBitsToFloat(r1))), 0.0, 1.0);  // RenoDX: as the 8-bit scene did, so the bloom stays vanilla
    r0 = floatBitsToUint(tv_1.x);
    r1 = floatBitsToUint(tv_1.y);
    r2 = floatBitsToUint(tv_1.z);
    r3 = floatBitsToUint(tv_1.w);
    float f_8 = uintBitsToFloat(r6) * uintBitsToFloat(r5);
    r8 = floatBitsToUint(f_8);
    float f_9 = uintBitsToFloat(r0) * uintBitsToFloat(r3);
    r9 = floatBitsToUint(f_9);
    float f_10 = uintBitsToFloat(r7) * uintBitsToFloat(r5);
    r7 = floatBitsToUint(f_10);
    float f_11 = uintBitsToFloat(r1) * uintBitsToFloat(r3);
    r10 = floatBitsToUint(f_11);
    float _312;
    if (false)
    {
        _312 = min(uintBitsToFloat(r8), uintBitsToFloat(r9));
    }
    else
    {
        _312 = max(uintBitsToFloat(r8), uintBitsToFloat(r9));
    }
    float f_12 = _312;
    r11 = floatBitsToUint(f_12);
    float f_13 = uintBitsToFloat(r4) * uintBitsToFloat(r5);
    r8 = floatBitsToUint(f_13);
    float f_14 = uintBitsToFloat(r2) * uintBitsToFloat(r3);
    r9 = floatBitsToUint(f_14);
    float _346;
    if (false)
    {
        _346 = min(uintBitsToFloat(r7), uintBitsToFloat(r10));
    }
    else
    {
        _346 = max(uintBitsToFloat(r7), uintBitsToFloat(r10));
    }
    float f_15 = _346;
    r7 = floatBitsToUint(f_15);
    float _364;
    if (false)
    {
        _364 = min(uintBitsToFloat(r5), uintBitsToFloat(r3));
    }
    else
    {
        _364 = max(uintBitsToFloat(r5), uintBitsToFloat(r3));
    }
    float f_16 = _364;
    r5 = floatBitsToUint(f_16);
    float f_17 = (-uintBitsToFloat(r0)) + uintBitsToFloat(r11);
    r11 = floatBitsToUint(f_17);
    float _391;
    if (false)
    {
        _391 = min(uintBitsToFloat(r8), uintBitsToFloat(r9));
    }
    else
    {
        _391 = max(uintBitsToFloat(r8), uintBitsToFloat(r9));
    }
    float f_18 = _391;
    r8 = floatBitsToUint(f_18);
    float f_19 = (-uintBitsToFloat(r1)) + uintBitsToFloat(r7);
    r7 = floatBitsToUint(f_19);
    float f_20 = fma(uintBitsToFloat(r5), uintBitsToFloat(r11), uintBitsToFloat(r0));
    r0 = floatBitsToUint(f_20);
    float f_21 = (-uintBitsToFloat(r2)) + uintBitsToFloat(r8);
    r8 = floatBitsToUint(f_21);
    float f_22 = fma(uintBitsToFloat(r5), uintBitsToFloat(r7), uintBitsToFloat(r1));
    r1 = floatBitsToUint(f_22);
    float f_23 = uintBitsToFloat(r0) * 0.298911988735198974609375;
    r6 = floatBitsToUint(f_23);
    r9 = _186.c11[16];
    float f_24 = fma(uintBitsToFloat(r5), uintBitsToFloat(r8), uintBitsToFloat(r2));
    r2 = floatBitsToUint(f_24);
    float f_25 = (-uintBitsToFloat(r3)) + uintBitsToFloat(r5);
    r4 = floatBitsToUint(f_25);
    float _476;
    if (false)
    {
        _476 = min(uintBitsToFloat(r0), uintBitsToFloat(r1));
    }
    else
    {
        _476 = max(uintBitsToFloat(r0), uintBitsToFloat(r1));
    }
    float f_26 = _476;
    r7 = floatBitsToUint(f_26);
    float f_27 = fma(uintBitsToFloat(r1), uintBitsToFloat(_499.c1[0]), uintBitsToFloat(r6));
    r8 = floatBitsToUint(f_27);
    r10 = _186.c11[17];
    float f_28 = (-uintBitsToFloat(r9)) + uintBitsToFloat(_186.c11[18]);
    r6 = floatBitsToUint(f_28);
    float f_29 = fma(uintBitsToFloat(r5), uintBitsToFloat(r4), uintBitsToFloat(r3));
    r3 = floatBitsToUint(f_29);
    float _533;
    if (false)
    {
        _533 = min(uintBitsToFloat(r2), uintBitsToFloat(r7));
    }
    else
    {
        _533 = max(uintBitsToFloat(r2), uintBitsToFloat(r7));
    }
    float f_30 = _533;
    r7 = floatBitsToUint(f_30);
    float f_31 = fma(uintBitsToFloat(r2), uintBitsToFloat(_499.c1[1]), uintBitsToFloat(r8));
    r8 = floatBitsToUint(f_31);
    float f_32 = (-uintBitsToFloat(r10)) + uintBitsToFloat(_186.c11[19]);
    r4 = floatBitsToUint(f_32);
    float f_33 = fma(uintBitsToFloat(r3), uintBitsToFloat(r6), uintBitsToFloat(_186.c11[16]));
    r6 = floatBitsToUint(f_33);
    float f_34 = uintBitsToFloat(r7) + uintBitsToFloat(r8);
    r7 = floatBitsToUint(f_34);
    float f_35 = fma(uintBitsToFloat(r3), uintBitsToFloat(r4), uintBitsToFloat(_186.c11[17]));
    r4 = floatBitsToUint(f_35);
    float f_36 = fma(uintBitsToFloat(r7), 0.5, -uintBitsToFloat(r6));
    r6 = floatBitsToUint(f_36);
    float f_37 = uintBitsToFloat(r4) * uintBitsToFloat(r6);
    f_37 = clamp(f_37, 0.0, 1.0);
    r7 = floatBitsToUint(f_37);
    float f_38 = (uintBitsToFloat(r0) * 2.0) * uintBitsToFloat(r7);
    r0 = floatBitsToUint(f_38);
    float f_39 = (uintBitsToFloat(r1) * 2.0) * uintBitsToFloat(r7);
    r1 = floatBitsToUint(f_39);
    float f_40 = (uintBitsToFloat(r2) * 2.0) * uintBitsToFloat(r7);
    r2 = floatBitsToUint(f_40);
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
