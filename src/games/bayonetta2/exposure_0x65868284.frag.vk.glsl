#version 460
// Bayonetta 2 auto-exposure meter: the last scene image averaged into 32x32 (B2recomp 0.3.5, translated guest shader, decompiled with spirv-cross).
// Vanilla maths verbatim; RenoDX changes are marked.
#extension GL_EXT_demote_to_helper_invocation : require
layout(set = 0, binding = 41, std430) readonly buffer CB1
{
    uint c1[];
} _185;
layout(set = 0, binding = 42, std430) readonly buffer CB2
{
    uint c2[];
} _329;
layout(push_constant, std430) uniform MXPC
{
    uvec2 mx_alpha;
    float mx_point_size;
} _25;
layout(set = 1, binding = 40) uniform sampler2D mx_t0_sampler2D;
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
    uint rz = 0u;
    bool p0 = false;
    uint pc = 1u;
    for (;;)
    {
        switch (pc)
        {
            case 1u:
            {
                r0 = 0u;
                r1 = 0u;
                r2 = 0u;
                r3 = 0u;
                r4 = 1050253722u;
            }
            case 7u:
            {
                r6 = r0;
                r7 = r1;
                r8 = r2;
                r9 = r3;
                r5 = 1050253722u;
            }
            case 14u:
            {
                vec4 tv = clamp(texture(mx_t0_sampler2D, vec2(uintBitsToFloat(r5), uintBitsToFloat(r4))), 0.0, 1.0);  // RenoDX: as the 8-bit scene did, so the exposure stays vanilla
                r0 = floatBitsToUint(tv.x);
                r1 = floatBitsToUint(tv.y);
                r2 = floatBitsToUint(tv.z);
                r3 = floatBitsToUint(tv.w);
                float f = uintBitsToFloat(r5) + 0.0500000007450580596923828125;
                r5 = floatBitsToUint(f);
                bool cmp = uintBitsToFloat(r5) >= uintBitsToFloat(_185.c1[0]);
                p0 = cmp && true;
                float f_1 = uintBitsToFloat(r6) + uintBitsToFloat(r0);
                r6 = floatBitsToUint(f_1);
                float f_2 = uintBitsToFloat(r7) + uintBitsToFloat(r1);
                r7 = floatBitsToUint(f_2);
                float f_3 = uintBitsToFloat(r8) + uintBitsToFloat(r2);
                r8 = floatBitsToUint(f_3);
                float f_4 = uintBitsToFloat(r9) + uintBitsToFloat(r3);
                r9 = floatBitsToUint(f_4);
                if (!p0)
                {
                    if (true)
                    {
                        pc = 14u;
                        continue;
                    }
                }
                float f_5 = uintBitsToFloat(r4) + 0.0500000007450580596923828125;
                r4 = floatBitsToUint(f_5);
                bool cmp_1 = uintBitsToFloat(r4) > uintBitsToFloat(_185.c1[1]);
                p0 = cmp_1 && true;
                r0 = r6;
                r1 = r7;
                r2 = r8;
                r3 = r9;
                if (!p0)
                {
                    if (true)
                    {
                        pc = 7u;
                        continue;
                    }
                }
                float f_6 = uintBitsToFloat(r0) * 0.015625;
                r0 = floatBitsToUint(f_6);
                float f_7 = uintBitsToFloat(r1) * 0.015625;
                r1 = floatBitsToUint(f_7);
                float f_8 = uintBitsToFloat(r2) * 0.015625;
                r2 = floatBitsToUint(f_8);
                float f_9 = uintBitsToFloat(r3) * 0.015625;
                r3 = floatBitsToUint(f_9);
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
                float _309 = uintBitsToFloat(r0);
                float _311 = uintBitsToFloat(r1);
                float _313 = uintBitsToFloat(r2);
                float _315 = uintBitsToFloat(r3);
                vec4 _316 = vec4(_309, _311, _313, _315);
                frag0 = _316;
                float _319 = frag0.w;
                float param_1 = _319;
                bool _320 = mx_alpha_ok(param_1);
                bool _321 = !_320;
                if (_321)
                {
                    demote;
                }
                return;
            }
            default:
            {
                float _309 = uintBitsToFloat(r0);
                float _311 = uintBitsToFloat(r1);
                float _313 = uintBitsToFloat(r2);
                float _315 = uintBitsToFloat(r3);
                vec4 _316 = vec4(_309, _311, _313, _315);
                frag0 = _316;
                float _319 = frag0.w;
                float param_1 = _319;
                bool _320 = mx_alpha_ok(param_1);
                bool _321 = !_320;
                if (_321)
                {
                    demote;
                }
                return;
            }
        }
    }
}
