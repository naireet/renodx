#version 450
// RenoDX: the game's showroom / menu backdrop composite (depth of field, Hable, LUT), the
// spirv-cross decompile of the recomp's translated guest shader 0xF92BFCA8. Only the end differs:
// with HDR output the vanilla gamma 2.0 code is stored in the scene encoding's SDR range
// (encoding.hlsli: FM4_SCENE_CODE_WHITE) and marked with alpha 1/3 (marker.hlsli), so the HDR
// output pass shows it at game brightness like the race composite's vanilla mode.
#extension GL_EXT_scalar_block_layout : require
#if defined(GL_EXT_control_flow_attributes)
#extension GL_EXT_control_flow_attributes : require
#define SPIRV_CROSS_FLATTEN [[flatten]]
#define SPIRV_CROSS_BRANCH [[dont_flatten]]
#define SPIRV_CROSS_UNROLL [[unroll]]
#define SPIRV_CROSS_LOOP [[dont_unroll]]
#else
#define SPIRV_CROSS_FLATTEN
#define SPIRV_CROSS_BRANCH
#define SPIRV_CROSS_UNROLL
#define SPIRV_CROSS_LOOP
#endif
#extension GL_EXT_spirv_intrinsics : require
layout(early_fragment_tests) in;

// RenoDX shader injection (shared.h ShaderInjectData), only the fields used here.
layout(push_constant, std430) uniform Fm4ShaderInjection
{
    layout(offset = 12) float tone_map_type;
    layout(offset = 16) float exposure;
    layout(offset = 32) float saturation;
    layout(offset = 52) float hdr_output;
} fm4_injection;

// encoding.hlsli EncodeFm4Scene: gamma 2.0 code scaled to 0.8 up to SDR white, log2 steps above.
vec3 EncodeFm4Scene(vec3 linear_color)
{
    linear_color = max(linear_color, vec3(0.0));
    vec3 sdr = 0.8 * sqrt(min(linear_color, vec3(1.0)));
    vec3 hdr = 0.8 + 0.2 * clamp(log2(max(linear_color, vec3(1.0))) / 4.0, 0.0, 1.0);
    return mix(hdr, sdr, lessThanEqual(linear_color, vec3(1.0)));
}
layout(set = 1, binding = 0, scalar) uniform XeSystemConstants
{
    layout(offset = 0) uint flags;
    layout(offset = 4) uint vertex_index_load_address;
    layout(offset = 8) uint vertex_index_endian;
    layout(offset = 12) uint line_loop_closing_index;
    layout(offset = 16) int vertex_base_index;
    layout(offset = 20) uint vertex_index_reset;
    layout(offset = 24) uint compute_memexport_vertex_count;
    layout(offset = 28) vec4 user_clip_planes[6];
    layout(offset = 496) uint vertex_index_min;
    layout(offset = 500) uint vertex_index_max;
    layout(offset = 124) vec3 ndc_scale;
    layout(offset = 136) float point_vertex_diameter_min;
    layout(offset = 140) vec3 ndc_offset;
    layout(offset = 152) float point_vertex_diameter_max;
    layout(offset = 156) vec2 point_constant_diameter;
    layout(offset = 164) vec2 point_screen_diameter_to_ndc_radius;
    layout(offset = 172) uint textures_resolution_scaled;
    layout(offset = 176) uvec4 texture_swizzled_signs[2];
    layout(offset = 208) uvec4 texture_swizzles[4];
    layout(offset = 272) float alpha_test_reference;
    layout(offset = 276) uint alpha_to_mask;
    layout(offset = 280) uint edram_32bpp_tile_pitch_dwords_scaled;
    layout(offset = 284) uint edram_depth_base_dwords_scaled;
    layout(offset = 288) vec4 color_exp_bias;
    layout(offset = 304) float edram_poly_offset_front_scale;
    layout(offset = 308) float edram_poly_offset_back_scale;
    layout(offset = 312) float edram_poly_offset_front_offset;
    layout(offset = 316) float edram_poly_offset_back_offset;
    layout(offset = 320) uvec2 edram_stencil_front;
    layout(offset = 328) uvec2 edram_stencil_back;
    layout(offset = 336) uvec4 edram_rt_base_dwords_scaled;
    layout(offset = 352) uvec4 edram_rt_format_flags;
    layout(offset = 368) uvec4 edram_rt_blend_factors_ops;
    layout(offset = 384) uvec4 edram_rt_keep_mask[2];
    layout(offset = 416) vec4 edram_rt_clamp[4];
    layout(offset = 480) vec4 edram_blend_constant;
} xe_uniform_system_constants;

layout(set = 1, binding = 2, std140) uniform XeFloatConstants
{
    vec4 float_constants[22];
} xe_uniform_float_constants;

layout(set = 1, binding = 3, std140) uniform XeBoolLoopConstants
{
    uvec4 bool_constants[2];
    uvec4 loop_constants[8];
} xe_uniform_bool_loop_constants;

layout(set = 1, binding = 4, std140) uniform XeFetchConstants
{
    uvec4 fetch_constants[48];
} xe_uniform_fetch_constants;

layout(set = 0, binding = 0, std430) restrict readonly buffer XeSharedMemory
{
    uint shared_memory[];
} xe_shared_memory;

layout(set = 3, binding = 12) uniform sampler xe_sampler0_fff;
layout(set = 3, binding = 0) uniform texture2DArray xe_texture0_2d_u;
layout(set = 3, binding = 1) uniform texture2DArray xe_texture0_2d_s;
layout(set = 3, binding = 13) uniform sampler xe_sampler1_fff;
layout(set = 3, binding = 2) uniform texture2DArray xe_texture1_2d_u;
layout(set = 3, binding = 3) uniform texture2DArray xe_texture1_2d_s;
layout(set = 3, binding = 14) uniform sampler xe_sampler4_fff;
layout(set = 3, binding = 4) uniform texture2DArray xe_texture4_2d_u;
layout(set = 3, binding = 5) uniform texture2DArray xe_texture4_2d_s;
layout(set = 3, binding = 15) uniform sampler xe_sampler2_fff;
layout(set = 3, binding = 6) uniform texture2DArray xe_texture2_2d_u;
layout(set = 3, binding = 7) uniform texture2DArray xe_texture2_2d_s;
layout(set = 3, binding = 16) uniform sampler xe_sampler7_fff;
layout(set = 3, binding = 8) uniform texture2DArray xe_texture7_2d_u;
layout(set = 3, binding = 9) uniform texture2DArray xe_texture7_2d_s;
layout(set = 3, binding = 10) uniform texture3D xe_texture7_3d_u;
layout(set = 3, binding = 11) uniform texture3D xe_texture7_3d_s;

layout(location = 0) in vec4 xe_in_interpolator_0;
layout(location = 1) in vec4 xe_in_interpolator_1;
layout(location = 0) invariant out vec4 xe_out_fragment_data_0;

spirv_instruction(set = "GLSL.std.450", id = 79) float spvNMin(float, float);
spirv_instruction(set = "GLSL.std.450", id = 79) vec2 spvNMin(vec2, vec2);
spirv_instruction(set = "GLSL.std.450", id = 79) vec3 spvNMin(vec3, vec3);
spirv_instruction(set = "GLSL.std.450", id = 79) vec4 spvNMin(vec4, vec4);
spirv_instruction(set = "GLSL.std.450", id = 80) float spvNMax(float, float);
spirv_instruction(set = "GLSL.std.450", id = 80) vec2 spvNMax(vec2, vec2);
spirv_instruction(set = "GLSL.std.450", id = 80) vec3 spvNMax(vec3, vec3);
spirv_instruction(set = "GLSL.std.450", id = 80) vec4 spvNMax(vec4, vec4);
spirv_instruction(set = "GLSL.std.450", id = 81) float spvNClamp(float, float, float);
spirv_instruction(set = "GLSL.std.450", id = 81) vec2 spvNClamp(vec2, vec2, vec2);
spirv_instruction(set = "GLSL.std.450", id = 81) vec3 spvNClamp(vec3, vec3, vec3);
spirv_instruction(set = "GLSL.std.450", id = 81) vec4 spvNClamp(vec4, vec4, vec4);

void main()
{
    bool xe_var_predicate = false;
    uvec4 xe_var_loop_count = uvec4(0u);
    int xe_var_address_register = 0;
    ivec4 xe_var_loop_address = ivec4(0);
    float xe_var_previous_scalar = 0.0;
    int xe_var_vfetch_address = 0;
    float xe_var_tfetch_lod = 0.0;
    vec3 xe_var_tfetch_gradients_h = vec3(0.0);
    vec3 xe_var_tfetch_gradients_v = vec3(0.0);
    vec4 xe_var_registers[22];
    xe_var_registers[0] = xe_in_interpolator_0;
    xe_var_registers[1] = xe_in_interpolator_1;
    xe_var_registers[2] = vec4(0.0);
    xe_var_registers[3] = vec4(0.0);
    xe_var_registers[4] = vec4(0.0);
    xe_var_registers[5] = vec4(0.0);
    xe_var_registers[6] = vec4(0.0);
    xe_var_registers[7] = vec4(0.0);
    xe_var_registers[8] = vec4(0.0);
    xe_var_registers[9] = vec4(0.0);
    xe_var_registers[10] = vec4(0.0);
    xe_var_registers[11] = vec4(0.0);
    xe_var_registers[12] = vec4(0.0);
    xe_var_registers[13] = vec4(0.0);
    xe_var_registers[14] = vec4(0.0);
    xe_var_registers[15] = vec4(0.0);
    xe_var_registers[16] = vec4(0.0);
    xe_var_registers[17] = vec4(0.0);
    xe_var_registers[18] = vec4(0.0);
    xe_var_registers[19] = vec4(0.0);
    xe_var_registers[20] = vec4(0.0);
    xe_var_registers[21] = vec4(0.0);
    xe_out_fragment_data_0 = vec4(0.0);
    SPIRV_CROSS_LOOP
    for (;;)
    {
        bool _170 = (xe_uniform_system_constants.textures_resolution_scaled & 1u) != 0u;
        precise float _174 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _176 = (_170 ? _174 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[0].z, int(0u), int(13u)) + 1u);
        precise float _177 = xe_var_registers[0].xy.x + _176;
        precise float _178 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _180 = (_170 ? _178 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[0].z, int(13u), int(13u)) + 1u);
        precise float _181 = xe_var_registers[0].xy.y + _180;
        uint _184 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(0u), int(2u));
        bool _185 = _184 == 1u;
        uint _186 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(2u), int(2u));
        bool _187 = _186 == 1u;
        uint _190 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(4u), int(2u));
        bool _191 = _190 == 1u;
        precise float _203 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[1].x), int(12u), int(10u))) * 0.03125;
        float _204 = exp2(_203);
        vec2 _205 = vec2(_177, _181);
        precise vec2 _208 = dFdxCoarse(_205) * _204;
        precise vec2 _209 = dFdyCoarse(_205) * _204;
        vec3 _210 = vec3(_177, _181, 0.0);
        vec4 _216;
        SPIRV_CROSS_BRANCH
        if (!((_185 && _187) && _191))
        {
            _216 = textureGrad(sampler2DArray(xe_texture0_2d_u, xe_sampler0_fff), _210, _208, _209);
        }
        else
        {
            _216 = vec4(0.0);
        }
        vec4 _221;
        SPIRV_CROSS_BRANCH
        if ((_185 || _187) || _191)
        {
            _221 = textureGrad(sampler2DArray(xe_texture0_2d_s, xe_sampler0_fff), _210, _208, _209);
        }
        else
        {
            _221 = vec4(0.0);
        }
        float _261;
        SPIRV_CROSS_BRANCH
        switch (_184)
        {
            case 1u:
            {
                _261 = _221.x;
                break;
            }
            case 2u:
            {
                precise float _230 = _216.x * 2.0;
                precise float _231 = _230 + (-1.0);
                _261 = _231;
                break;
            }
            case 3u:
            {
                float _232 = spvNClamp(_216.x, 0.0, 1.0);
                bool _234 = _232 >= 0.752941191196441650390625;
                bool _242 = _232 >= 0.2509804069995880126953125;
                bool _249 = _232 >= 0.3764705955982208251953125;
                float _250 = _249 ? (_234 ? 0.0078125 : 0.00390625) : (_242 ? 0.001953125 : 0.0009765625);
                precise float _253 = _232 * 261120.0;
                precise float _254 = _253 * _250;
                precise float _255 = _254 + (_249 ? (_234 ? (-1024.0) : (-256.0)) : (_242 ? (-64.0) : 0.0));
                precise float _256 = _255 * _250;
                precise float _258 = _255 + trunc(_256);
                precise float _260 = _258 * 0.000977517105638980865478515625;
                _261 = _260;
                break;
            }
            default:
            {
                _261 = _216.x;
                break;
            }
        }
        float _287;
        SPIRV_CROSS_BRANCH
        switch (_186)
        {
            case 1u:
            {
                _287 = _221.y;
                break;
            }
            case 2u:
            {
                precise float _268 = _216.y * 2.0;
                precise float _269 = _268 + (-1.0);
                _287 = _269;
                break;
            }
            case 3u:
            {
                float _270 = spvNClamp(_216.y, 0.0, 1.0);
                bool _271 = _270 >= 0.752941191196441650390625;
                bool _274 = _270 >= 0.2509804069995880126953125;
                bool _277 = _270 >= 0.3764705955982208251953125;
                float _278 = _277 ? (_271 ? 0.0078125 : 0.00390625) : (_274 ? 0.001953125 : 0.0009765625);
                precise float _280 = _270 * 261120.0;
                precise float _281 = _280 * _278;
                precise float _282 = _281 + (_277 ? (_271 ? (-1024.0) : (-256.0)) : (_274 ? (-64.0) : 0.0));
                precise float _283 = _282 * _278;
                precise float _285 = _282 + trunc(_283);
                precise float _286 = _285 * 0.000977517105638980865478515625;
                _287 = _286;
                break;
            }
            default:
            {
                _287 = _216.y;
                break;
            }
        }
        float _313;
        SPIRV_CROSS_BRANCH
        switch (_190)
        {
            case 1u:
            {
                _313 = _221.z;
                break;
            }
            case 2u:
            {
                precise float _294 = _216.z * 2.0;
                precise float _295 = _294 + (-1.0);
                _313 = _295;
                break;
            }
            case 3u:
            {
                float _296 = spvNClamp(_216.z, 0.0, 1.0);
                bool _297 = _296 >= 0.752941191196441650390625;
                bool _300 = _296 >= 0.2509804069995880126953125;
                bool _303 = _296 >= 0.3764705955982208251953125;
                float _304 = _303 ? (_297 ? 0.0078125 : 0.00390625) : (_300 ? 0.001953125 : 0.0009765625);
                precise float _306 = _296 * 261120.0;
                precise float _307 = _306 * _304;
                precise float _308 = _307 + (_303 ? (_297 ? (-1024.0) : (-256.0)) : (_300 ? (-64.0) : 0.0));
                precise float _309 = _308 * _304;
                precise float _311 = _308 + trunc(_309);
                precise float _312 = _311 * 0.000977517105638980865478515625;
                _313 = _312;
                break;
            }
            default:
            {
                _313 = _216.z;
                break;
            }
        }
        float _321 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[0].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[0].w), int(13u), int(6u)));
        precise float _322 = _261 * _321;
        precise float _323 = _287 * _321;
        precise float _324 = _313 * _321;
        vec3 _325 = vec3(_322, _323, _324);
        xe_var_registers[2] = vec4(_325.x, xe_var_registers[2].y, _325.y, _325.z);
        bool _351 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
        precise float _352 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _354 = (_351 ? _352 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
        precise float _355 = xe_var_registers[0].xy.x + _354;
        precise float _356 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _358 = (_351 ? _356 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
        precise float _359 = xe_var_registers[0].xy.y + _358;
        uint _362 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
        bool _363 = _362 == 1u;
        precise float _370 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
        float _371 = exp2(_370);
        vec2 _372 = vec2(_355, _359);
        precise vec2 _375 = dFdxCoarse(_372) * _371;
        precise vec2 _376 = dFdyCoarse(_372) * _371;
        vec3 _377 = vec3(_355, _359, 0.0);
        vec4 _382;
        SPIRV_CROSS_BRANCH
        if (!_363)
        {
            _382 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _377, _375, _376);
        }
        else
        {
            _382 = vec4(0.0);
        }
        vec4 _387;
        SPIRV_CROSS_BRANCH
        if (_363)
        {
            _387 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _377, _375, _376);
        }
        else
        {
            _387 = vec4(0.0);
        }
        float _413;
        SPIRV_CROSS_BRANCH
        switch (_362)
        {
            case 1u:
            {
                _413 = _387.x;
                break;
            }
            case 2u:
            {
                precise float _394 = _382.x * 2.0;
                precise float _395 = _394 + (-1.0);
                _413 = _395;
                break;
            }
            case 3u:
            {
                float _396 = spvNClamp(_382.x, 0.0, 1.0);
                bool _397 = _396 >= 0.752941191196441650390625;
                bool _400 = _396 >= 0.2509804069995880126953125;
                bool _403 = _396 >= 0.3764705955982208251953125;
                float _404 = _403 ? (_397 ? 0.0078125 : 0.00390625) : (_400 ? 0.001953125 : 0.0009765625);
                precise float _406 = _396 * 261120.0;
                precise float _407 = _406 * _404;
                precise float _408 = _407 + (_403 ? (_397 ? (-1024.0) : (-256.0)) : (_400 ? (-64.0) : 0.0));
                precise float _409 = _408 * _404;
                precise float _411 = _408 + trunc(_409);
                precise float _412 = _411 * 0.000977517105638980865478515625;
                _413 = _412;
                break;
            }
            default:
            {
                _413 = _382.x;
                break;
            }
        }
        precise float _422 = _413 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
        vec4 _424 = xe_var_registers[2];
        _424.y = _422;
        xe_var_registers[2] = _424;
        precise float _433 = xe_uniform_float_constants.float_constants[21].x - xe_var_registers[2].y;
        xe_var_previous_scalar = _433;
        vec4 _435 = xe_var_registers[1];
        _435.y = _433;
        xe_var_registers[1] = _435;
        precise float _445 = (-xe_uniform_float_constants.float_constants[1].x) - (-xe_var_registers[1].y);
        xe_var_previous_scalar = _445;
        vec4 _447 = xe_var_registers[1];
        _447.x = _445;
        xe_var_registers[1] = _447;
        precise float _452 = 1.0 / xe_var_registers[1].x;
        xe_var_previous_scalar = _452;
        vec4 _454 = xe_var_registers[1];
        _454.x = _452;
        xe_var_registers[1] = _454;
        precise float _463 = -xe_var_registers[1].x;
        precise float _465 = _463 * xe_uniform_float_constants.float_constants[1].y;
        precise float _472 = ((spvNMin(abs(_463), abs(xe_uniform_float_constants.float_constants[1].y)) == 0.0) ? 0.0 : _465) + xe_uniform_float_constants.float_constants[0].x;
        vec4 _474 = xe_var_registers[1];
        _474.x = _472;
        xe_var_registers[1] = _474;
        float _481 = abs(xe_var_registers[1].x);
        precise float _483 = _481 * xe_uniform_float_constants.float_constants[0].y;
        vec4 _490 = xe_var_registers[1];
        _490.x = spvNClamp((spvNMin(_481, abs(xe_uniform_float_constants.float_constants[0].y)) == 0.0) ? 0.0 : _483, 0.0, 1.0);
        xe_var_registers[1] = _490;
        vec4 _501 = xe_var_registers[3];
        _501.x = float(xe_var_registers[1].x >= xe_uniform_float_constants.float_constants[21].y);
        xe_var_registers[3] = _501;
        precise vec3 _509 = xe_var_registers[2].xzw * xe_var_registers[2].xzw;
        bool _513 = xe_var_registers[3].x != 0.0;
        xe_var_predicate = _513;
        xe_var_previous_scalar = _513 ? 0.0 : 1.0;
        xe_var_registers[2] = vec4(_509.x, xe_var_registers[2].y, _509.y, _509.z);
        SPIRV_CROSS_BRANCH
        if (xe_var_predicate)
        {
            precise vec2 _527 = xe_var_registers[1].xx * xe_uniform_float_constants.float_constants[0].wz;
            vec2 _532 = mix(_527, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].xx), abs(xe_uniform_float_constants.float_constants[0].wz)), vec2(0.0)));
            xe_var_registers[1] = vec4(_532.x, _532.y, xe_var_registers[1].z, xe_var_registers[1].w);
            precise vec2 _542 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[17].xy;
            vec2 _547 = mix(_542, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[17].xy)), vec2(0.0)));
            xe_var_registers[3] = vec4(_547.x, _547.y, xe_var_registers[3].z, xe_var_registers[3].w);
            precise vec2 _557 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[15].xy;
            vec2 _562 = mix(_557, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[15].xy)), vec2(0.0)));
            xe_var_registers[5] = vec4(_562.x, _562.y, xe_var_registers[5].z, xe_var_registers[5].w);
            precise vec2 _572 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[18].xy;
            vec2 _577 = mix(_572, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[18].xy)), vec2(0.0)));
            vec4 _581 = xe_var_registers[1];
            precise float _584 = xe_uniform_float_constants.float_constants[10].x * _581.y;
            float _589 = (spvNMin(abs(xe_uniform_float_constants.float_constants[10].x), abs(_581.y)) == 0.0) ? 0.0 : _584;
            xe_var_previous_scalar = _589;
            xe_var_registers[4] = vec4(_577.x, _577.y, xe_var_registers[4].z, xe_var_registers[4].w);
            vec4 _594 = xe_var_registers[3];
            _594.z = _589;
            xe_var_registers[3] = _594;
            precise vec2 _602 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[16].xy;
            vec2 _607 = mix(_602, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[16].xy)), vec2(0.0)));
            vec4 _611 = xe_var_registers[1];
            precise float _614 = xe_uniform_float_constants.float_constants[12].x * _611.y;
            float _619 = (spvNMin(abs(xe_uniform_float_constants.float_constants[12].x), abs(_611.y)) == 0.0) ? 0.0 : _614;
            xe_var_previous_scalar = _619;
            xe_var_registers[6] = vec4(_607.x, _607.y, xe_var_registers[6].z, xe_var_registers[6].w);
            vec4 _624 = xe_var_registers[5];
            _624.z = _619;
            xe_var_registers[5] = _624;
            precise vec2 _632 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[7].xy;
            vec2 _637 = mix(_632, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[7].xy)), vec2(0.0)));
            vec4 _641 = xe_var_registers[1];
            precise float _644 = xe_uniform_float_constants.float_constants[9].x * _641.y;
            float _649 = (spvNMin(abs(xe_uniform_float_constants.float_constants[9].x), abs(_641.y)) == 0.0) ? 0.0 : _644;
            xe_var_previous_scalar = _649;
            xe_var_registers[7] = vec4(_637.x, _637.y, xe_var_registers[7].z, xe_var_registers[7].w);
            vec4 _654 = xe_var_registers[4];
            _654.z = _649;
            xe_var_registers[4] = _654;
            precise vec2 _662 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[14].xy;
            vec2 _667 = mix(_662, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[14].xy)), vec2(0.0)));
            vec4 _671 = xe_var_registers[1];
            precise float _674 = xe_uniform_float_constants.float_constants[11].x * _671.y;
            float _679 = (spvNMin(abs(xe_uniform_float_constants.float_constants[11].x), abs(_671.y)) == 0.0) ? 0.0 : _674;
            xe_var_previous_scalar = _679;
            xe_var_registers[8] = vec4(_667.x, _667.y, xe_var_registers[8].z, xe_var_registers[8].w);
            vec4 _684 = xe_var_registers[6];
            _684.z = _679;
            xe_var_registers[6] = _684;
            precise vec2 _692 = xe_var_registers[1].yx * xe_uniform_float_constants.float_constants[13].xy;
            vec2 _697 = mix(_692, vec2(0.0), equal(spvNMin(abs(xe_var_registers[1].yx), abs(xe_uniform_float_constants.float_constants[13].xy)), vec2(0.0)));
            vec4 _701 = xe_var_registers[1];
            precise float _704 = xe_uniform_float_constants.float_constants[8].x * _701.y;
            float _709 = (spvNMin(abs(xe_uniform_float_constants.float_constants[8].x), abs(_701.y)) == 0.0) ? 0.0 : _704;
            xe_var_previous_scalar = _709;
            xe_var_registers[8] = vec4(xe_var_registers[8].x, xe_var_registers[8].y, _697.x, _697.y);
            vec4 _714 = xe_var_registers[7];
            _714.z = _709;
            xe_var_registers[7] = _714;
            precise vec4 _721 = xe_var_registers[8] + xe_var_registers[0].xyxy;
            vec4 _725 = xe_var_registers[1];
            precise float _728 = xe_uniform_float_constants.float_constants[8].y * _725.x;
            float _733 = (spvNMin(abs(xe_uniform_float_constants.float_constants[8].y), abs(_725.x)) == 0.0) ? 0.0 : _728;
            xe_var_previous_scalar = _733;
            xe_var_registers[9] = _721;
            vec4 _736 = xe_var_registers[7];
            _736.w = _733;
            xe_var_registers[7] = _736;
            precise vec4 _743 = xe_var_registers[7] + xe_var_registers[0].xyxy;
            vec4 _747 = xe_var_registers[1];
            precise float _750 = xe_uniform_float_constants.float_constants[11].y * _747.x;
            float _755 = (spvNMin(abs(xe_uniform_float_constants.float_constants[11].y), abs(_747.x)) == 0.0) ? 0.0 : _750;
            xe_var_previous_scalar = _755;
            xe_var_registers[8] = _743;
            vec4 _758 = xe_var_registers[6];
            _758.w = _755;
            xe_var_registers[6] = _758;
            precise vec4 _765 = xe_var_registers[6] + xe_var_registers[0].xyxy;
            vec4 _769 = xe_var_registers[1];
            precise float _772 = xe_uniform_float_constants.float_constants[9].y * _769.x;
            float _777 = (spvNMin(abs(xe_uniform_float_constants.float_constants[9].y), abs(_769.x)) == 0.0) ? 0.0 : _772;
            xe_var_previous_scalar = _777;
            xe_var_registers[6] = _765;
            vec4 _780 = xe_var_registers[4];
            _780.w = _777;
            xe_var_registers[4] = _780;
            precise vec4 _787 = xe_var_registers[4] + xe_var_registers[0].xyxy;
            vec4 _791 = xe_var_registers[1];
            precise float _794 = xe_uniform_float_constants.float_constants[12].y * _791.x;
            float _799 = (spvNMin(abs(xe_uniform_float_constants.float_constants[12].y), abs(_791.x)) == 0.0) ? 0.0 : _794;
            xe_var_previous_scalar = _799;
            xe_var_registers[4] = _787;
            vec4 _802 = xe_var_registers[5];
            _802.w = _799;
            xe_var_registers[5] = _802;
            precise vec4 _809 = xe_var_registers[5] + xe_var_registers[0].xyxy;
            vec4 _813 = xe_var_registers[1];
            precise float _816 = xe_uniform_float_constants.float_constants[10].y * _813.x;
            float _821 = (spvNMin(abs(xe_uniform_float_constants.float_constants[10].y), abs(_813.x)) == 0.0) ? 0.0 : _816;
            xe_var_previous_scalar = _821;
            xe_var_registers[7] = _809;
            vec4 _824 = xe_var_registers[3];
            _824.w = _821;
            xe_var_registers[3] = _824;
            precise vec4 _831 = xe_var_registers[3] + xe_var_registers[0].xyxy;
            xe_var_registers[3] = _831;
            bool _856 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _857 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _859 = (_856 ? _857 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _860 = xe_var_registers[3].xy.x + _859;
            precise float _861 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _863 = (_856 ? _861 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _864 = xe_var_registers[3].xy.y + _863;
            uint _867 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _868 = _867 == 1u;
            uint _869 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _870 = _869 == 1u;
            uint _873 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _874 = _873 == 1u;
            precise float _883 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _884 = exp2(_883);
            vec2 _885 = vec2(_860, _864);
            precise vec2 _888 = dFdxCoarse(_885) * _884;
            precise vec2 _889 = dFdyCoarse(_885) * _884;
            vec3 _890 = vec3(_860, _864, 0.0);
            vec4 _895;
            SPIRV_CROSS_BRANCH
            if (!((_868 && _870) && _874))
            {
                _895 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _890, _888, _889);
            }
            else
            {
                _895 = vec4(0.0);
            }
            vec4 _900;
            SPIRV_CROSS_BRANCH
            if ((_868 || _870) || _874)
            {
                _900 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _890, _888, _889);
            }
            else
            {
                _900 = vec4(0.0);
            }
            float _926;
            SPIRV_CROSS_BRANCH
            switch (_867)
            {
                case 1u:
                {
                    _926 = _900.x;
                    break;
                }
                case 2u:
                {
                    precise float _907 = _895.x * 2.0;
                    precise float _908 = _907 + (-1.0);
                    _926 = _908;
                    break;
                }
                case 3u:
                {
                    float _909 = spvNClamp(_895.x, 0.0, 1.0);
                    bool _910 = _909 >= 0.752941191196441650390625;
                    bool _913 = _909 >= 0.2509804069995880126953125;
                    bool _916 = _909 >= 0.3764705955982208251953125;
                    float _917 = _916 ? (_910 ? 0.0078125 : 0.00390625) : (_913 ? 0.001953125 : 0.0009765625);
                    precise float _919 = _909 * 261120.0;
                    precise float _920 = _919 * _917;
                    precise float _921 = _920 + (_916 ? (_910 ? (-1024.0) : (-256.0)) : (_913 ? (-64.0) : 0.0));
                    precise float _922 = _921 * _917;
                    precise float _924 = _921 + trunc(_922);
                    precise float _925 = _924 * 0.000977517105638980865478515625;
                    _926 = _925;
                    break;
                }
                default:
                {
                    _926 = _895.x;
                    break;
                }
            }
            float _952;
            SPIRV_CROSS_BRANCH
            switch (_869)
            {
                case 1u:
                {
                    _952 = _900.y;
                    break;
                }
                case 2u:
                {
                    precise float _933 = _895.y * 2.0;
                    precise float _934 = _933 + (-1.0);
                    _952 = _934;
                    break;
                }
                case 3u:
                {
                    float _935 = spvNClamp(_895.y, 0.0, 1.0);
                    bool _936 = _935 >= 0.752941191196441650390625;
                    bool _939 = _935 >= 0.2509804069995880126953125;
                    bool _942 = _935 >= 0.3764705955982208251953125;
                    float _943 = _942 ? (_936 ? 0.0078125 : 0.00390625) : (_939 ? 0.001953125 : 0.0009765625);
                    precise float _945 = _935 * 261120.0;
                    precise float _946 = _945 * _943;
                    precise float _947 = _946 + (_942 ? (_936 ? (-1024.0) : (-256.0)) : (_939 ? (-64.0) : 0.0));
                    precise float _948 = _947 * _943;
                    precise float _950 = _947 + trunc(_948);
                    precise float _951 = _950 * 0.000977517105638980865478515625;
                    _952 = _951;
                    break;
                }
                default:
                {
                    _952 = _895.y;
                    break;
                }
            }
            float _978;
            SPIRV_CROSS_BRANCH
            switch (_873)
            {
                case 1u:
                {
                    _978 = _900.z;
                    break;
                }
                case 2u:
                {
                    precise float _959 = _895.z * 2.0;
                    precise float _960 = _959 + (-1.0);
                    _978 = _960;
                    break;
                }
                case 3u:
                {
                    float _961 = spvNClamp(_895.z, 0.0, 1.0);
                    bool _962 = _961 >= 0.752941191196441650390625;
                    bool _965 = _961 >= 0.2509804069995880126953125;
                    bool _968 = _961 >= 0.3764705955982208251953125;
                    float _969 = _968 ? (_962 ? 0.0078125 : 0.00390625) : (_965 ? 0.001953125 : 0.0009765625);
                    precise float _971 = _961 * 261120.0;
                    precise float _972 = _971 * _969;
                    precise float _973 = _972 + (_968 ? (_962 ? (-1024.0) : (-256.0)) : (_965 ? (-64.0) : 0.0));
                    precise float _974 = _973 * _969;
                    precise float _976 = _973 + trunc(_974);
                    precise float _977 = _976 * 0.000977517105638980865478515625;
                    _978 = _977;
                    break;
                }
                default:
                {
                    _978 = _895.z;
                    break;
                }
            }
            float _986 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _987 = _926 * _986;
            precise float _988 = _952 * _986;
            precise float _989 = _978 * _986;
            vec3 _990 = vec3(_987, _988, _989);
            xe_var_registers[5] = vec4(_990.x, _990.y, _990.z, xe_var_registers[5].w);
            bool _1013 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _1014 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1016 = (_1013 ? _1014 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _1017 = xe_var_registers[7].xy.x + _1016;
            precise float _1018 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1020 = (_1013 ? _1018 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _1021 = xe_var_registers[7].xy.y + _1020;
            uint _1024 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _1025 = _1024 == 1u;
            uint _1026 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _1027 = _1026 == 1u;
            uint _1030 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _1031 = _1030 == 1u;
            precise float _1040 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _1041 = exp2(_1040);
            vec2 _1042 = vec2(_1017, _1021);
            precise vec2 _1045 = dFdxCoarse(_1042) * _1041;
            precise vec2 _1046 = dFdyCoarse(_1042) * _1041;
            vec3 _1047 = vec3(_1017, _1021, 0.0);
            vec4 _1052;
            SPIRV_CROSS_BRANCH
            if (!((_1025 && _1027) && _1031))
            {
                _1052 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _1047, _1045, _1046);
            }
            else
            {
                _1052 = vec4(0.0);
            }
            vec4 _1057;
            SPIRV_CROSS_BRANCH
            if ((_1025 || _1027) || _1031)
            {
                _1057 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _1047, _1045, _1046);
            }
            else
            {
                _1057 = vec4(0.0);
            }
            float _1083;
            SPIRV_CROSS_BRANCH
            switch (_1024)
            {
                case 1u:
                {
                    _1083 = _1057.x;
                    break;
                }
                case 2u:
                {
                    precise float _1064 = _1052.x * 2.0;
                    precise float _1065 = _1064 + (-1.0);
                    _1083 = _1065;
                    break;
                }
                case 3u:
                {
                    float _1066 = spvNClamp(_1052.x, 0.0, 1.0);
                    bool _1067 = _1066 >= 0.752941191196441650390625;
                    bool _1070 = _1066 >= 0.2509804069995880126953125;
                    bool _1073 = _1066 >= 0.3764705955982208251953125;
                    float _1074 = _1073 ? (_1067 ? 0.0078125 : 0.00390625) : (_1070 ? 0.001953125 : 0.0009765625);
                    precise float _1076 = _1066 * 261120.0;
                    precise float _1077 = _1076 * _1074;
                    precise float _1078 = _1077 + (_1073 ? (_1067 ? (-1024.0) : (-256.0)) : (_1070 ? (-64.0) : 0.0));
                    precise float _1079 = _1078 * _1074;
                    precise float _1081 = _1078 + trunc(_1079);
                    precise float _1082 = _1081 * 0.000977517105638980865478515625;
                    _1083 = _1082;
                    break;
                }
                default:
                {
                    _1083 = _1052.x;
                    break;
                }
            }
            float _1109;
            SPIRV_CROSS_BRANCH
            switch (_1026)
            {
                case 1u:
                {
                    _1109 = _1057.y;
                    break;
                }
                case 2u:
                {
                    precise float _1090 = _1052.y * 2.0;
                    precise float _1091 = _1090 + (-1.0);
                    _1109 = _1091;
                    break;
                }
                case 3u:
                {
                    float _1092 = spvNClamp(_1052.y, 0.0, 1.0);
                    bool _1093 = _1092 >= 0.752941191196441650390625;
                    bool _1096 = _1092 >= 0.2509804069995880126953125;
                    bool _1099 = _1092 >= 0.3764705955982208251953125;
                    float _1100 = _1099 ? (_1093 ? 0.0078125 : 0.00390625) : (_1096 ? 0.001953125 : 0.0009765625);
                    precise float _1102 = _1092 * 261120.0;
                    precise float _1103 = _1102 * _1100;
                    precise float _1104 = _1103 + (_1099 ? (_1093 ? (-1024.0) : (-256.0)) : (_1096 ? (-64.0) : 0.0));
                    precise float _1105 = _1104 * _1100;
                    precise float _1107 = _1104 + trunc(_1105);
                    precise float _1108 = _1107 * 0.000977517105638980865478515625;
                    _1109 = _1108;
                    break;
                }
                default:
                {
                    _1109 = _1052.y;
                    break;
                }
            }
            float _1135;
            SPIRV_CROSS_BRANCH
            switch (_1030)
            {
                case 1u:
                {
                    _1135 = _1057.z;
                    break;
                }
                case 2u:
                {
                    precise float _1116 = _1052.z * 2.0;
                    precise float _1117 = _1116 + (-1.0);
                    _1135 = _1117;
                    break;
                }
                case 3u:
                {
                    float _1118 = spvNClamp(_1052.z, 0.0, 1.0);
                    bool _1119 = _1118 >= 0.752941191196441650390625;
                    bool _1122 = _1118 >= 0.2509804069995880126953125;
                    bool _1125 = _1118 >= 0.3764705955982208251953125;
                    float _1126 = _1125 ? (_1119 ? 0.0078125 : 0.00390625) : (_1122 ? 0.001953125 : 0.0009765625);
                    precise float _1128 = _1118 * 261120.0;
                    precise float _1129 = _1128 * _1126;
                    precise float _1130 = _1129 + (_1125 ? (_1119 ? (-1024.0) : (-256.0)) : (_1122 ? (-64.0) : 0.0));
                    precise float _1131 = _1130 * _1126;
                    precise float _1133 = _1130 + trunc(_1131);
                    precise float _1134 = _1133 * 0.000977517105638980865478515625;
                    _1135 = _1134;
                    break;
                }
                default:
                {
                    _1135 = _1052.z;
                    break;
                }
            }
            float _1143 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _1144 = _1083 * _1143;
            precise float _1145 = _1109 * _1143;
            precise float _1146 = _1135 * _1143;
            vec3 _1147 = vec3(_1144, _1145, _1146);
            xe_var_registers[21] = vec4(_1147.x, _1147.y, _1147.z, xe_var_registers[21].w);
            bool _1170 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _1171 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1173 = (_1170 ? _1171 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _1174 = xe_var_registers[4].zw.x + _1173;
            precise float _1175 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1177 = (_1170 ? _1175 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _1178 = xe_var_registers[4].zw.y + _1177;
            uint _1181 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _1182 = _1181 == 1u;
            precise float _1189 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _1190 = exp2(_1189);
            vec2 _1191 = vec2(_1174, _1178);
            precise vec2 _1194 = dFdxCoarse(_1191) * _1190;
            precise vec2 _1195 = dFdyCoarse(_1191) * _1190;
            vec3 _1196 = vec3(_1174, _1178, 0.0);
            vec4 _1201;
            SPIRV_CROSS_BRANCH
            if (!_1182)
            {
                _1201 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _1196, _1194, _1195);
            }
            else
            {
                _1201 = vec4(0.0);
            }
            vec4 _1206;
            SPIRV_CROSS_BRANCH
            if (_1182)
            {
                _1206 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _1196, _1194, _1195);
            }
            else
            {
                _1206 = vec4(0.0);
            }
            float _1232;
            SPIRV_CROSS_BRANCH
            switch (_1181)
            {
                case 1u:
                {
                    _1232 = _1206.x;
                    break;
                }
                case 2u:
                {
                    precise float _1213 = _1201.x * 2.0;
                    precise float _1214 = _1213 + (-1.0);
                    _1232 = _1214;
                    break;
                }
                case 3u:
                {
                    float _1215 = spvNClamp(_1201.x, 0.0, 1.0);
                    bool _1216 = _1215 >= 0.752941191196441650390625;
                    bool _1219 = _1215 >= 0.2509804069995880126953125;
                    bool _1222 = _1215 >= 0.3764705955982208251953125;
                    float _1223 = _1222 ? (_1216 ? 0.0078125 : 0.00390625) : (_1219 ? 0.001953125 : 0.0009765625);
                    precise float _1225 = _1215 * 261120.0;
                    precise float _1226 = _1225 * _1223;
                    precise float _1227 = _1226 + (_1222 ? (_1216 ? (-1024.0) : (-256.0)) : (_1219 ? (-64.0) : 0.0));
                    precise float _1228 = _1227 * _1223;
                    precise float _1230 = _1227 + trunc(_1228);
                    precise float _1231 = _1230 * 0.000977517105638980865478515625;
                    _1232 = _1231;
                    break;
                }
                default:
                {
                    _1232 = _1201.x;
                    break;
                }
            }
            precise float _1241 = _1232 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _1243 = xe_var_registers[20];
            _1243.x = _1241;
            xe_var_registers[20] = _1243;
            bool _1264 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _1265 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1267 = (_1264 ? _1265 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _1268 = xe_var_registers[7].zw.x + _1267;
            precise float _1269 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1271 = (_1264 ? _1269 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _1272 = xe_var_registers[7].zw.y + _1271;
            uint _1275 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _1276 = _1275 == 1u;
            precise float _1283 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _1284 = exp2(_1283);
            vec2 _1285 = vec2(_1268, _1272);
            precise vec2 _1288 = dFdxCoarse(_1285) * _1284;
            precise vec2 _1289 = dFdyCoarse(_1285) * _1284;
            vec3 _1290 = vec3(_1268, _1272, 0.0);
            vec4 _1295;
            SPIRV_CROSS_BRANCH
            if (!_1276)
            {
                _1295 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _1290, _1288, _1289);
            }
            else
            {
                _1295 = vec4(0.0);
            }
            vec4 _1300;
            SPIRV_CROSS_BRANCH
            if (_1276)
            {
                _1300 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _1290, _1288, _1289);
            }
            else
            {
                _1300 = vec4(0.0);
            }
            float _1326;
            SPIRV_CROSS_BRANCH
            switch (_1275)
            {
                case 1u:
                {
                    _1326 = _1300.x;
                    break;
                }
                case 2u:
                {
                    precise float _1307 = _1295.x * 2.0;
                    precise float _1308 = _1307 + (-1.0);
                    _1326 = _1308;
                    break;
                }
                case 3u:
                {
                    float _1309 = spvNClamp(_1295.x, 0.0, 1.0);
                    bool _1310 = _1309 >= 0.752941191196441650390625;
                    bool _1313 = _1309 >= 0.2509804069995880126953125;
                    bool _1316 = _1309 >= 0.3764705955982208251953125;
                    float _1317 = _1316 ? (_1310 ? 0.0078125 : 0.00390625) : (_1313 ? 0.001953125 : 0.0009765625);
                    precise float _1319 = _1309 * 261120.0;
                    precise float _1320 = _1319 * _1317;
                    precise float _1321 = _1320 + (_1316 ? (_1310 ? (-1024.0) : (-256.0)) : (_1313 ? (-64.0) : 0.0));
                    precise float _1322 = _1321 * _1317;
                    precise float _1324 = _1321 + trunc(_1322);
                    precise float _1325 = _1324 * 0.000977517105638980865478515625;
                    _1326 = _1325;
                    break;
                }
                default:
                {
                    _1326 = _1295.x;
                    break;
                }
            }
            precise float _1335 = _1326 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _1337 = xe_var_registers[20];
            _1337.y = _1335;
            xe_var_registers[20] = _1337;
            bool _1358 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _1359 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1361 = (_1358 ? _1359 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _1362 = xe_var_registers[6].zw.x + _1361;
            precise float _1363 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1365 = (_1358 ? _1363 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _1366 = xe_var_registers[6].zw.y + _1365;
            uint _1369 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _1370 = _1369 == 1u;
            precise float _1377 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _1378 = exp2(_1377);
            vec2 _1379 = vec2(_1362, _1366);
            precise vec2 _1382 = dFdxCoarse(_1379) * _1378;
            precise vec2 _1383 = dFdyCoarse(_1379) * _1378;
            vec3 _1384 = vec3(_1362, _1366, 0.0);
            vec4 _1389;
            SPIRV_CROSS_BRANCH
            if (!_1370)
            {
                _1389 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _1384, _1382, _1383);
            }
            else
            {
                _1389 = vec4(0.0);
            }
            vec4 _1394;
            SPIRV_CROSS_BRANCH
            if (_1370)
            {
                _1394 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _1384, _1382, _1383);
            }
            else
            {
                _1394 = vec4(0.0);
            }
            float _1420;
            SPIRV_CROSS_BRANCH
            switch (_1369)
            {
                case 1u:
                {
                    _1420 = _1394.x;
                    break;
                }
                case 2u:
                {
                    precise float _1401 = _1389.x * 2.0;
                    precise float _1402 = _1401 + (-1.0);
                    _1420 = _1402;
                    break;
                }
                case 3u:
                {
                    float _1403 = spvNClamp(_1389.x, 0.0, 1.0);
                    bool _1404 = _1403 >= 0.752941191196441650390625;
                    bool _1407 = _1403 >= 0.2509804069995880126953125;
                    bool _1410 = _1403 >= 0.3764705955982208251953125;
                    float _1411 = _1410 ? (_1404 ? 0.0078125 : 0.00390625) : (_1407 ? 0.001953125 : 0.0009765625);
                    precise float _1413 = _1403 * 261120.0;
                    precise float _1414 = _1413 * _1411;
                    precise float _1415 = _1414 + (_1410 ? (_1404 ? (-1024.0) : (-256.0)) : (_1407 ? (-64.0) : 0.0));
                    precise float _1416 = _1415 * _1411;
                    precise float _1418 = _1415 + trunc(_1416);
                    precise float _1419 = _1418 * 0.000977517105638980865478515625;
                    _1420 = _1419;
                    break;
                }
                default:
                {
                    _1420 = _1389.x;
                    break;
                }
            }
            precise float _1429 = _1420 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _1431 = xe_var_registers[20];
            _1431.z = _1429;
            xe_var_registers[20] = _1431;
            bool _1452 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _1453 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1455 = (_1452 ? _1453 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _1456 = xe_var_registers[3].zw.x + _1455;
            precise float _1457 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1459 = (_1452 ? _1457 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _1460 = xe_var_registers[3].zw.y + _1459;
            uint _1463 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _1464 = _1463 == 1u;
            precise float _1471 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _1472 = exp2(_1471);
            vec2 _1473 = vec2(_1456, _1460);
            precise vec2 _1476 = dFdxCoarse(_1473) * _1472;
            precise vec2 _1477 = dFdyCoarse(_1473) * _1472;
            vec3 _1478 = vec3(_1456, _1460, 0.0);
            vec4 _1483;
            SPIRV_CROSS_BRANCH
            if (!_1464)
            {
                _1483 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _1478, _1476, _1477);
            }
            else
            {
                _1483 = vec4(0.0);
            }
            vec4 _1488;
            SPIRV_CROSS_BRANCH
            if (_1464)
            {
                _1488 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _1478, _1476, _1477);
            }
            else
            {
                _1488 = vec4(0.0);
            }
            float _1514;
            SPIRV_CROSS_BRANCH
            switch (_1463)
            {
                case 1u:
                {
                    _1514 = _1488.x;
                    break;
                }
                case 2u:
                {
                    precise float _1495 = _1483.x * 2.0;
                    precise float _1496 = _1495 + (-1.0);
                    _1514 = _1496;
                    break;
                }
                case 3u:
                {
                    float _1497 = spvNClamp(_1483.x, 0.0, 1.0);
                    bool _1498 = _1497 >= 0.752941191196441650390625;
                    bool _1501 = _1497 >= 0.2509804069995880126953125;
                    bool _1504 = _1497 >= 0.3764705955982208251953125;
                    float _1505 = _1504 ? (_1498 ? 0.0078125 : 0.00390625) : (_1501 ? 0.001953125 : 0.0009765625);
                    precise float _1507 = _1497 * 261120.0;
                    precise float _1508 = _1507 * _1505;
                    precise float _1509 = _1508 + (_1504 ? (_1498 ? (-1024.0) : (-256.0)) : (_1501 ? (-64.0) : 0.0));
                    precise float _1510 = _1509 * _1505;
                    precise float _1512 = _1509 + trunc(_1510);
                    precise float _1513 = _1512 * 0.000977517105638980865478515625;
                    _1514 = _1513;
                    break;
                }
                default:
                {
                    _1514 = _1483.x;
                    break;
                }
            }
            precise float _1523 = _1514 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _1525 = xe_var_registers[20];
            _1525.w = _1523;
            xe_var_registers[20] = _1525;
            bool _1546 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _1547 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1549 = (_1546 ? _1547 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _1550 = xe_var_registers[3].zw.x + _1549;
            precise float _1551 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1553 = (_1546 ? _1551 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _1554 = xe_var_registers[3].zw.y + _1553;
            uint _1557 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _1558 = _1557 == 1u;
            uint _1559 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _1560 = _1559 == 1u;
            uint _1563 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _1564 = _1563 == 1u;
            precise float _1573 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _1574 = exp2(_1573);
            vec2 _1575 = vec2(_1550, _1554);
            precise vec2 _1578 = dFdxCoarse(_1575) * _1574;
            precise vec2 _1579 = dFdyCoarse(_1575) * _1574;
            vec3 _1580 = vec3(_1550, _1554, 0.0);
            vec4 _1585;
            SPIRV_CROSS_BRANCH
            if (!((_1558 && _1560) && _1564))
            {
                _1585 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _1580, _1578, _1579);
            }
            else
            {
                _1585 = vec4(0.0);
            }
            vec4 _1590;
            SPIRV_CROSS_BRANCH
            if ((_1558 || _1560) || _1564)
            {
                _1590 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _1580, _1578, _1579);
            }
            else
            {
                _1590 = vec4(0.0);
            }
            float _1616;
            SPIRV_CROSS_BRANCH
            switch (_1557)
            {
                case 1u:
                {
                    _1616 = _1590.x;
                    break;
                }
                case 2u:
                {
                    precise float _1597 = _1585.x * 2.0;
                    precise float _1598 = _1597 + (-1.0);
                    _1616 = _1598;
                    break;
                }
                case 3u:
                {
                    float _1599 = spvNClamp(_1585.x, 0.0, 1.0);
                    bool _1600 = _1599 >= 0.752941191196441650390625;
                    bool _1603 = _1599 >= 0.2509804069995880126953125;
                    bool _1606 = _1599 >= 0.3764705955982208251953125;
                    float _1607 = _1606 ? (_1600 ? 0.0078125 : 0.00390625) : (_1603 ? 0.001953125 : 0.0009765625);
                    precise float _1609 = _1599 * 261120.0;
                    precise float _1610 = _1609 * _1607;
                    precise float _1611 = _1610 + (_1606 ? (_1600 ? (-1024.0) : (-256.0)) : (_1603 ? (-64.0) : 0.0));
                    precise float _1612 = _1611 * _1607;
                    precise float _1614 = _1611 + trunc(_1612);
                    precise float _1615 = _1614 * 0.000977517105638980865478515625;
                    _1616 = _1615;
                    break;
                }
                default:
                {
                    _1616 = _1585.x;
                    break;
                }
            }
            float _1642;
            SPIRV_CROSS_BRANCH
            switch (_1559)
            {
                case 1u:
                {
                    _1642 = _1590.y;
                    break;
                }
                case 2u:
                {
                    precise float _1623 = _1585.y * 2.0;
                    precise float _1624 = _1623 + (-1.0);
                    _1642 = _1624;
                    break;
                }
                case 3u:
                {
                    float _1625 = spvNClamp(_1585.y, 0.0, 1.0);
                    bool _1626 = _1625 >= 0.752941191196441650390625;
                    bool _1629 = _1625 >= 0.2509804069995880126953125;
                    bool _1632 = _1625 >= 0.3764705955982208251953125;
                    float _1633 = _1632 ? (_1626 ? 0.0078125 : 0.00390625) : (_1629 ? 0.001953125 : 0.0009765625);
                    precise float _1635 = _1625 * 261120.0;
                    precise float _1636 = _1635 * _1633;
                    precise float _1637 = _1636 + (_1632 ? (_1626 ? (-1024.0) : (-256.0)) : (_1629 ? (-64.0) : 0.0));
                    precise float _1638 = _1637 * _1633;
                    precise float _1640 = _1637 + trunc(_1638);
                    precise float _1641 = _1640 * 0.000977517105638980865478515625;
                    _1642 = _1641;
                    break;
                }
                default:
                {
                    _1642 = _1585.y;
                    break;
                }
            }
            float _1668;
            SPIRV_CROSS_BRANCH
            switch (_1563)
            {
                case 1u:
                {
                    _1668 = _1590.z;
                    break;
                }
                case 2u:
                {
                    precise float _1649 = _1585.z * 2.0;
                    precise float _1650 = _1649 + (-1.0);
                    _1668 = _1650;
                    break;
                }
                case 3u:
                {
                    float _1651 = spvNClamp(_1585.z, 0.0, 1.0);
                    bool _1652 = _1651 >= 0.752941191196441650390625;
                    bool _1655 = _1651 >= 0.2509804069995880126953125;
                    bool _1658 = _1651 >= 0.3764705955982208251953125;
                    float _1659 = _1658 ? (_1652 ? 0.0078125 : 0.00390625) : (_1655 ? 0.001953125 : 0.0009765625);
                    precise float _1661 = _1651 * 261120.0;
                    precise float _1662 = _1661 * _1659;
                    precise float _1663 = _1662 + (_1658 ? (_1652 ? (-1024.0) : (-256.0)) : (_1655 ? (-64.0) : 0.0));
                    precise float _1664 = _1663 * _1659;
                    precise float _1666 = _1663 + trunc(_1664);
                    precise float _1667 = _1666 * 0.000977517105638980865478515625;
                    _1668 = _1667;
                    break;
                }
                default:
                {
                    _1668 = _1585.z;
                    break;
                }
            }
            float _1676 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _1677 = _1616 * _1676;
            precise float _1678 = _1642 * _1676;
            precise float _1679 = _1668 * _1676;
            vec3 _1680 = vec3(_1677, _1678, _1679);
            xe_var_registers[11] = vec4(_1680.x, _1680.y, _1680.z, xe_var_registers[11].w);
            bool _1703 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _1704 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1706 = (_1703 ? _1704 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _1707 = xe_var_registers[8].xy.x + _1706;
            precise float _1708 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1710 = (_1703 ? _1708 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _1711 = xe_var_registers[8].xy.y + _1710;
            uint _1714 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _1715 = _1714 == 1u;
            uint _1716 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _1717 = _1716 == 1u;
            uint _1720 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _1721 = _1720 == 1u;
            precise float _1730 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _1731 = exp2(_1730);
            vec2 _1732 = vec2(_1707, _1711);
            precise vec2 _1735 = dFdxCoarse(_1732) * _1731;
            precise vec2 _1736 = dFdyCoarse(_1732) * _1731;
            vec3 _1737 = vec3(_1707, _1711, 0.0);
            vec4 _1742;
            SPIRV_CROSS_BRANCH
            if (!((_1715 && _1717) && _1721))
            {
                _1742 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _1737, _1735, _1736);
            }
            else
            {
                _1742 = vec4(0.0);
            }
            vec4 _1747;
            SPIRV_CROSS_BRANCH
            if ((_1715 || _1717) || _1721)
            {
                _1747 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _1737, _1735, _1736);
            }
            else
            {
                _1747 = vec4(0.0);
            }
            float _1773;
            SPIRV_CROSS_BRANCH
            switch (_1714)
            {
                case 1u:
                {
                    _1773 = _1747.x;
                    break;
                }
                case 2u:
                {
                    precise float _1754 = _1742.x * 2.0;
                    precise float _1755 = _1754 + (-1.0);
                    _1773 = _1755;
                    break;
                }
                case 3u:
                {
                    float _1756 = spvNClamp(_1742.x, 0.0, 1.0);
                    bool _1757 = _1756 >= 0.752941191196441650390625;
                    bool _1760 = _1756 >= 0.2509804069995880126953125;
                    bool _1763 = _1756 >= 0.3764705955982208251953125;
                    float _1764 = _1763 ? (_1757 ? 0.0078125 : 0.00390625) : (_1760 ? 0.001953125 : 0.0009765625);
                    precise float _1766 = _1756 * 261120.0;
                    precise float _1767 = _1766 * _1764;
                    precise float _1768 = _1767 + (_1763 ? (_1757 ? (-1024.0) : (-256.0)) : (_1760 ? (-64.0) : 0.0));
                    precise float _1769 = _1768 * _1764;
                    precise float _1771 = _1768 + trunc(_1769);
                    precise float _1772 = _1771 * 0.000977517105638980865478515625;
                    _1773 = _1772;
                    break;
                }
                default:
                {
                    _1773 = _1742.x;
                    break;
                }
            }
            float _1799;
            SPIRV_CROSS_BRANCH
            switch (_1716)
            {
                case 1u:
                {
                    _1799 = _1747.y;
                    break;
                }
                case 2u:
                {
                    precise float _1780 = _1742.y * 2.0;
                    precise float _1781 = _1780 + (-1.0);
                    _1799 = _1781;
                    break;
                }
                case 3u:
                {
                    float _1782 = spvNClamp(_1742.y, 0.0, 1.0);
                    bool _1783 = _1782 >= 0.752941191196441650390625;
                    bool _1786 = _1782 >= 0.2509804069995880126953125;
                    bool _1789 = _1782 >= 0.3764705955982208251953125;
                    float _1790 = _1789 ? (_1783 ? 0.0078125 : 0.00390625) : (_1786 ? 0.001953125 : 0.0009765625);
                    precise float _1792 = _1782 * 261120.0;
                    precise float _1793 = _1792 * _1790;
                    precise float _1794 = _1793 + (_1789 ? (_1783 ? (-1024.0) : (-256.0)) : (_1786 ? (-64.0) : 0.0));
                    precise float _1795 = _1794 * _1790;
                    precise float _1797 = _1794 + trunc(_1795);
                    precise float _1798 = _1797 * 0.000977517105638980865478515625;
                    _1799 = _1798;
                    break;
                }
                default:
                {
                    _1799 = _1742.y;
                    break;
                }
            }
            float _1825;
            SPIRV_CROSS_BRANCH
            switch (_1720)
            {
                case 1u:
                {
                    _1825 = _1747.z;
                    break;
                }
                case 2u:
                {
                    precise float _1806 = _1742.z * 2.0;
                    precise float _1807 = _1806 + (-1.0);
                    _1825 = _1807;
                    break;
                }
                case 3u:
                {
                    float _1808 = spvNClamp(_1742.z, 0.0, 1.0);
                    bool _1809 = _1808 >= 0.752941191196441650390625;
                    bool _1812 = _1808 >= 0.2509804069995880126953125;
                    bool _1815 = _1808 >= 0.3764705955982208251953125;
                    float _1816 = _1815 ? (_1809 ? 0.0078125 : 0.00390625) : (_1812 ? 0.001953125 : 0.0009765625);
                    precise float _1818 = _1808 * 261120.0;
                    precise float _1819 = _1818 * _1816;
                    precise float _1820 = _1819 + (_1815 ? (_1809 ? (-1024.0) : (-256.0)) : (_1812 ? (-64.0) : 0.0));
                    precise float _1821 = _1820 * _1816;
                    precise float _1823 = _1820 + trunc(_1821);
                    precise float _1824 = _1823 * 0.000977517105638980865478515625;
                    _1825 = _1824;
                    break;
                }
                default:
                {
                    _1825 = _1742.z;
                    break;
                }
            }
            float _1833 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _1834 = _1773 * _1833;
            precise float _1835 = _1799 * _1833;
            precise float _1836 = _1825 * _1833;
            vec3 _1837 = vec3(_1834, _1835, _1836);
            xe_var_registers[14] = vec4(_1837.x, _1837.y, _1837.z, xe_var_registers[14].w);
            bool _1860 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _1861 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1863 = (_1860 ? _1861 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _1864 = xe_var_registers[8].xy.x + _1863;
            precise float _1865 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1867 = (_1860 ? _1865 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _1868 = xe_var_registers[8].xy.y + _1867;
            uint _1871 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _1872 = _1871 == 1u;
            precise float _1879 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _1880 = exp2(_1879);
            vec2 _1881 = vec2(_1864, _1868);
            precise vec2 _1884 = dFdxCoarse(_1881) * _1880;
            precise vec2 _1885 = dFdyCoarse(_1881) * _1880;
            vec3 _1886 = vec3(_1864, _1868, 0.0);
            vec4 _1891;
            SPIRV_CROSS_BRANCH
            if (!_1872)
            {
                _1891 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _1886, _1884, _1885);
            }
            else
            {
                _1891 = vec4(0.0);
            }
            vec4 _1896;
            SPIRV_CROSS_BRANCH
            if (_1872)
            {
                _1896 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _1886, _1884, _1885);
            }
            else
            {
                _1896 = vec4(0.0);
            }
            float _1922;
            SPIRV_CROSS_BRANCH
            switch (_1871)
            {
                case 1u:
                {
                    _1922 = _1896.x;
                    break;
                }
                case 2u:
                {
                    precise float _1903 = _1891.x * 2.0;
                    precise float _1904 = _1903 + (-1.0);
                    _1922 = _1904;
                    break;
                }
                case 3u:
                {
                    float _1905 = spvNClamp(_1891.x, 0.0, 1.0);
                    bool _1906 = _1905 >= 0.752941191196441650390625;
                    bool _1909 = _1905 >= 0.2509804069995880126953125;
                    bool _1912 = _1905 >= 0.3764705955982208251953125;
                    float _1913 = _1912 ? (_1906 ? 0.0078125 : 0.00390625) : (_1909 ? 0.001953125 : 0.0009765625);
                    precise float _1915 = _1905 * 261120.0;
                    precise float _1916 = _1915 * _1913;
                    precise float _1917 = _1916 + (_1912 ? (_1906 ? (-1024.0) : (-256.0)) : (_1909 ? (-64.0) : 0.0));
                    precise float _1918 = _1917 * _1913;
                    precise float _1920 = _1917 + trunc(_1918);
                    precise float _1921 = _1920 * 0.000977517105638980865478515625;
                    _1922 = _1921;
                    break;
                }
                default:
                {
                    _1922 = _1891.x;
                    break;
                }
            }
            precise float _1931 = _1922 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _1933 = xe_var_registers[19];
            _1933.x = _1931;
            xe_var_registers[19] = _1933;
            bool _1954 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _1955 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1957 = (_1954 ? _1955 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _1958 = xe_var_registers[4].xy.x + _1957;
            precise float _1959 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _1961 = (_1954 ? _1959 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _1962 = xe_var_registers[4].xy.y + _1961;
            uint _1965 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _1966 = _1965 == 1u;
            precise float _1973 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _1974 = exp2(_1973);
            vec2 _1975 = vec2(_1958, _1962);
            precise vec2 _1978 = dFdxCoarse(_1975) * _1974;
            precise vec2 _1979 = dFdyCoarse(_1975) * _1974;
            vec3 _1980 = vec3(_1958, _1962, 0.0);
            vec4 _1985;
            SPIRV_CROSS_BRANCH
            if (!_1966)
            {
                _1985 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _1980, _1978, _1979);
            }
            else
            {
                _1985 = vec4(0.0);
            }
            vec4 _1990;
            SPIRV_CROSS_BRANCH
            if (_1966)
            {
                _1990 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _1980, _1978, _1979);
            }
            else
            {
                _1990 = vec4(0.0);
            }
            float _2016;
            SPIRV_CROSS_BRANCH
            switch (_1965)
            {
                case 1u:
                {
                    _2016 = _1990.x;
                    break;
                }
                case 2u:
                {
                    precise float _1997 = _1985.x * 2.0;
                    precise float _1998 = _1997 + (-1.0);
                    _2016 = _1998;
                    break;
                }
                case 3u:
                {
                    float _1999 = spvNClamp(_1985.x, 0.0, 1.0);
                    bool _2000 = _1999 >= 0.752941191196441650390625;
                    bool _2003 = _1999 >= 0.2509804069995880126953125;
                    bool _2006 = _1999 >= 0.3764705955982208251953125;
                    float _2007 = _2006 ? (_2000 ? 0.0078125 : 0.00390625) : (_2003 ? 0.001953125 : 0.0009765625);
                    precise float _2009 = _1999 * 261120.0;
                    precise float _2010 = _2009 * _2007;
                    precise float _2011 = _2010 + (_2006 ? (_2000 ? (-1024.0) : (-256.0)) : (_2003 ? (-64.0) : 0.0));
                    precise float _2012 = _2011 * _2007;
                    precise float _2014 = _2011 + trunc(_2012);
                    precise float _2015 = _2014 * 0.000977517105638980865478515625;
                    _2016 = _2015;
                    break;
                }
                default:
                {
                    _2016 = _1985.x;
                    break;
                }
            }
            precise float _2025 = _2016 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2027 = xe_var_registers[19];
            _2027.y = _2025;
            xe_var_registers[19] = _2027;
            bool _2048 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _2049 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2051 = (_2048 ? _2049 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _2052 = xe_var_registers[3].xy.x + _2051;
            precise float _2053 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2055 = (_2048 ? _2053 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _2056 = xe_var_registers[3].xy.y + _2055;
            uint _2059 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _2060 = _2059 == 1u;
            precise float _2067 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _2068 = exp2(_2067);
            vec2 _2069 = vec2(_2052, _2056);
            precise vec2 _2072 = dFdxCoarse(_2069) * _2068;
            precise vec2 _2073 = dFdyCoarse(_2069) * _2068;
            vec3 _2074 = vec3(_2052, _2056, 0.0);
            vec4 _2079;
            SPIRV_CROSS_BRANCH
            if (!_2060)
            {
                _2079 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _2074, _2072, _2073);
            }
            else
            {
                _2079 = vec4(0.0);
            }
            vec4 _2084;
            SPIRV_CROSS_BRANCH
            if (_2060)
            {
                _2084 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _2074, _2072, _2073);
            }
            else
            {
                _2084 = vec4(0.0);
            }
            float _2110;
            SPIRV_CROSS_BRANCH
            switch (_2059)
            {
                case 1u:
                {
                    _2110 = _2084.x;
                    break;
                }
                case 2u:
                {
                    precise float _2091 = _2079.x * 2.0;
                    precise float _2092 = _2091 + (-1.0);
                    _2110 = _2092;
                    break;
                }
                case 3u:
                {
                    float _2093 = spvNClamp(_2079.x, 0.0, 1.0);
                    bool _2094 = _2093 >= 0.752941191196441650390625;
                    bool _2097 = _2093 >= 0.2509804069995880126953125;
                    bool _2100 = _2093 >= 0.3764705955982208251953125;
                    float _2101 = _2100 ? (_2094 ? 0.0078125 : 0.00390625) : (_2097 ? 0.001953125 : 0.0009765625);
                    precise float _2103 = _2093 * 261120.0;
                    precise float _2104 = _2103 * _2101;
                    precise float _2105 = _2104 + (_2100 ? (_2094 ? (-1024.0) : (-256.0)) : (_2097 ? (-64.0) : 0.0));
                    precise float _2106 = _2105 * _2101;
                    precise float _2108 = _2105 + trunc(_2106);
                    precise float _2109 = _2108 * 0.000977517105638980865478515625;
                    _2110 = _2109;
                    break;
                }
                default:
                {
                    _2110 = _2079.x;
                    break;
                }
            }
            precise float _2119 = _2110 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2121 = xe_var_registers[19];
            _2121.z = _2119;
            xe_var_registers[19] = _2121;
            bool _2142 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _2143 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2145 = (_2142 ? _2143 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _2146 = xe_var_registers[6].xy.x + _2145;
            precise float _2147 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2149 = (_2142 ? _2147 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _2150 = xe_var_registers[6].xy.y + _2149;
            uint _2153 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _2154 = _2153 == 1u;
            precise float _2161 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _2162 = exp2(_2161);
            vec2 _2163 = vec2(_2146, _2150);
            precise vec2 _2166 = dFdxCoarse(_2163) * _2162;
            precise vec2 _2167 = dFdyCoarse(_2163) * _2162;
            vec3 _2168 = vec3(_2146, _2150, 0.0);
            vec4 _2173;
            SPIRV_CROSS_BRANCH
            if (!_2154)
            {
                _2173 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _2168, _2166, _2167);
            }
            else
            {
                _2173 = vec4(0.0);
            }
            vec4 _2178;
            SPIRV_CROSS_BRANCH
            if (_2154)
            {
                _2178 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _2168, _2166, _2167);
            }
            else
            {
                _2178 = vec4(0.0);
            }
            float _2204;
            SPIRV_CROSS_BRANCH
            switch (_2153)
            {
                case 1u:
                {
                    _2204 = _2178.x;
                    break;
                }
                case 2u:
                {
                    precise float _2185 = _2173.x * 2.0;
                    precise float _2186 = _2185 + (-1.0);
                    _2204 = _2186;
                    break;
                }
                case 3u:
                {
                    float _2187 = spvNClamp(_2173.x, 0.0, 1.0);
                    bool _2188 = _2187 >= 0.752941191196441650390625;
                    bool _2191 = _2187 >= 0.2509804069995880126953125;
                    bool _2194 = _2187 >= 0.3764705955982208251953125;
                    float _2195 = _2194 ? (_2188 ? 0.0078125 : 0.00390625) : (_2191 ? 0.001953125 : 0.0009765625);
                    precise float _2197 = _2187 * 261120.0;
                    precise float _2198 = _2197 * _2195;
                    precise float _2199 = _2198 + (_2194 ? (_2188 ? (-1024.0) : (-256.0)) : (_2191 ? (-64.0) : 0.0));
                    precise float _2200 = _2199 * _2195;
                    precise float _2202 = _2199 + trunc(_2200);
                    precise float _2203 = _2202 * 0.000977517105638980865478515625;
                    _2204 = _2203;
                    break;
                }
                default:
                {
                    _2204 = _2173.x;
                    break;
                }
            }
            precise float _2213 = _2204 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2215 = xe_var_registers[19];
            _2215.w = _2213;
            xe_var_registers[19] = _2215;
            bool _2236 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _2237 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2239 = (_2236 ? _2237 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _2240 = xe_var_registers[8].zw.x + _2239;
            precise float _2241 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2243 = (_2236 ? _2241 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _2244 = xe_var_registers[8].zw.y + _2243;
            uint _2247 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _2248 = _2247 == 1u;
            uint _2249 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _2250 = _2249 == 1u;
            uint _2253 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _2254 = _2253 == 1u;
            precise float _2263 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _2264 = exp2(_2263);
            vec2 _2265 = vec2(_2240, _2244);
            precise vec2 _2268 = dFdxCoarse(_2265) * _2264;
            precise vec2 _2269 = dFdyCoarse(_2265) * _2264;
            vec3 _2270 = vec3(_2240, _2244, 0.0);
            vec4 _2275;
            SPIRV_CROSS_BRANCH
            if (!((_2248 && _2250) && _2254))
            {
                _2275 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _2270, _2268, _2269);
            }
            else
            {
                _2275 = vec4(0.0);
            }
            vec4 _2280;
            SPIRV_CROSS_BRANCH
            if ((_2248 || _2250) || _2254)
            {
                _2280 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _2270, _2268, _2269);
            }
            else
            {
                _2280 = vec4(0.0);
            }
            float _2306;
            SPIRV_CROSS_BRANCH
            switch (_2247)
            {
                case 1u:
                {
                    _2306 = _2280.x;
                    break;
                }
                case 2u:
                {
                    precise float _2287 = _2275.x * 2.0;
                    precise float _2288 = _2287 + (-1.0);
                    _2306 = _2288;
                    break;
                }
                case 3u:
                {
                    float _2289 = spvNClamp(_2275.x, 0.0, 1.0);
                    bool _2290 = _2289 >= 0.752941191196441650390625;
                    bool _2293 = _2289 >= 0.2509804069995880126953125;
                    bool _2296 = _2289 >= 0.3764705955982208251953125;
                    float _2297 = _2296 ? (_2290 ? 0.0078125 : 0.00390625) : (_2293 ? 0.001953125 : 0.0009765625);
                    precise float _2299 = _2289 * 261120.0;
                    precise float _2300 = _2299 * _2297;
                    precise float _2301 = _2300 + (_2296 ? (_2290 ? (-1024.0) : (-256.0)) : (_2293 ? (-64.0) : 0.0));
                    precise float _2302 = _2301 * _2297;
                    precise float _2304 = _2301 + trunc(_2302);
                    precise float _2305 = _2304 * 0.000977517105638980865478515625;
                    _2306 = _2305;
                    break;
                }
                default:
                {
                    _2306 = _2275.x;
                    break;
                }
            }
            float _2332;
            SPIRV_CROSS_BRANCH
            switch (_2249)
            {
                case 1u:
                {
                    _2332 = _2280.y;
                    break;
                }
                case 2u:
                {
                    precise float _2313 = _2275.y * 2.0;
                    precise float _2314 = _2313 + (-1.0);
                    _2332 = _2314;
                    break;
                }
                case 3u:
                {
                    float _2315 = spvNClamp(_2275.y, 0.0, 1.0);
                    bool _2316 = _2315 >= 0.752941191196441650390625;
                    bool _2319 = _2315 >= 0.2509804069995880126953125;
                    bool _2322 = _2315 >= 0.3764705955982208251953125;
                    float _2323 = _2322 ? (_2316 ? 0.0078125 : 0.00390625) : (_2319 ? 0.001953125 : 0.0009765625);
                    precise float _2325 = _2315 * 261120.0;
                    precise float _2326 = _2325 * _2323;
                    precise float _2327 = _2326 + (_2322 ? (_2316 ? (-1024.0) : (-256.0)) : (_2319 ? (-64.0) : 0.0));
                    precise float _2328 = _2327 * _2323;
                    precise float _2330 = _2327 + trunc(_2328);
                    precise float _2331 = _2330 * 0.000977517105638980865478515625;
                    _2332 = _2331;
                    break;
                }
                default:
                {
                    _2332 = _2275.y;
                    break;
                }
            }
            float _2358;
            SPIRV_CROSS_BRANCH
            switch (_2253)
            {
                case 1u:
                {
                    _2358 = _2280.z;
                    break;
                }
                case 2u:
                {
                    precise float _2339 = _2275.z * 2.0;
                    precise float _2340 = _2339 + (-1.0);
                    _2358 = _2340;
                    break;
                }
                case 3u:
                {
                    float _2341 = spvNClamp(_2275.z, 0.0, 1.0);
                    bool _2342 = _2341 >= 0.752941191196441650390625;
                    bool _2345 = _2341 >= 0.2509804069995880126953125;
                    bool _2348 = _2341 >= 0.3764705955982208251953125;
                    float _2349 = _2348 ? (_2342 ? 0.0078125 : 0.00390625) : (_2345 ? 0.001953125 : 0.0009765625);
                    precise float _2351 = _2341 * 261120.0;
                    precise float _2352 = _2351 * _2349;
                    precise float _2353 = _2352 + (_2348 ? (_2342 ? (-1024.0) : (-256.0)) : (_2345 ? (-64.0) : 0.0));
                    precise float _2354 = _2353 * _2349;
                    precise float _2356 = _2353 + trunc(_2354);
                    precise float _2357 = _2356 * 0.000977517105638980865478515625;
                    _2358 = _2357;
                    break;
                }
                default:
                {
                    _2358 = _2275.z;
                    break;
                }
            }
            float _2366 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _2367 = _2306 * _2366;
            precise float _2368 = _2332 * _2366;
            precise float _2369 = _2358 * _2366;
            vec3 _2370 = vec3(_2367, _2368, _2369);
            xe_var_registers[3] = vec4(_2370.x, _2370.y, _2370.z, xe_var_registers[3].w);
            bool _2393 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _2394 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2396 = (_2393 ? _2394 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _2397 = xe_var_registers[4].zw.x + _2396;
            precise float _2398 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2400 = (_2393 ? _2398 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _2401 = xe_var_registers[4].zw.y + _2400;
            uint _2404 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _2405 = _2404 == 1u;
            uint _2406 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _2407 = _2406 == 1u;
            uint _2410 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _2411 = _2410 == 1u;
            precise float _2420 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _2421 = exp2(_2420);
            vec2 _2422 = vec2(_2397, _2401);
            precise vec2 _2425 = dFdxCoarse(_2422) * _2421;
            precise vec2 _2426 = dFdyCoarse(_2422) * _2421;
            vec3 _2427 = vec3(_2397, _2401, 0.0);
            vec4 _2432;
            SPIRV_CROSS_BRANCH
            if (!((_2405 && _2407) && _2411))
            {
                _2432 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _2427, _2425, _2426);
            }
            else
            {
                _2432 = vec4(0.0);
            }
            vec4 _2437;
            SPIRV_CROSS_BRANCH
            if ((_2405 || _2407) || _2411)
            {
                _2437 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _2427, _2425, _2426);
            }
            else
            {
                _2437 = vec4(0.0);
            }
            float _2463;
            SPIRV_CROSS_BRANCH
            switch (_2404)
            {
                case 1u:
                {
                    _2463 = _2437.x;
                    break;
                }
                case 2u:
                {
                    precise float _2444 = _2432.x * 2.0;
                    precise float _2445 = _2444 + (-1.0);
                    _2463 = _2445;
                    break;
                }
                case 3u:
                {
                    float _2446 = spvNClamp(_2432.x, 0.0, 1.0);
                    bool _2447 = _2446 >= 0.752941191196441650390625;
                    bool _2450 = _2446 >= 0.2509804069995880126953125;
                    bool _2453 = _2446 >= 0.3764705955982208251953125;
                    float _2454 = _2453 ? (_2447 ? 0.0078125 : 0.00390625) : (_2450 ? 0.001953125 : 0.0009765625);
                    precise float _2456 = _2446 * 261120.0;
                    precise float _2457 = _2456 * _2454;
                    precise float _2458 = _2457 + (_2453 ? (_2447 ? (-1024.0) : (-256.0)) : (_2450 ? (-64.0) : 0.0));
                    precise float _2459 = _2458 * _2454;
                    precise float _2461 = _2458 + trunc(_2459);
                    precise float _2462 = _2461 * 0.000977517105638980865478515625;
                    _2463 = _2462;
                    break;
                }
                default:
                {
                    _2463 = _2432.x;
                    break;
                }
            }
            float _2489;
            SPIRV_CROSS_BRANCH
            switch (_2406)
            {
                case 1u:
                {
                    _2489 = _2437.y;
                    break;
                }
                case 2u:
                {
                    precise float _2470 = _2432.y * 2.0;
                    precise float _2471 = _2470 + (-1.0);
                    _2489 = _2471;
                    break;
                }
                case 3u:
                {
                    float _2472 = spvNClamp(_2432.y, 0.0, 1.0);
                    bool _2473 = _2472 >= 0.752941191196441650390625;
                    bool _2476 = _2472 >= 0.2509804069995880126953125;
                    bool _2479 = _2472 >= 0.3764705955982208251953125;
                    float _2480 = _2479 ? (_2473 ? 0.0078125 : 0.00390625) : (_2476 ? 0.001953125 : 0.0009765625);
                    precise float _2482 = _2472 * 261120.0;
                    precise float _2483 = _2482 * _2480;
                    precise float _2484 = _2483 + (_2479 ? (_2473 ? (-1024.0) : (-256.0)) : (_2476 ? (-64.0) : 0.0));
                    precise float _2485 = _2484 * _2480;
                    precise float _2487 = _2484 + trunc(_2485);
                    precise float _2488 = _2487 * 0.000977517105638980865478515625;
                    _2489 = _2488;
                    break;
                }
                default:
                {
                    _2489 = _2432.y;
                    break;
                }
            }
            float _2515;
            SPIRV_CROSS_BRANCH
            switch (_2410)
            {
                case 1u:
                {
                    _2515 = _2437.z;
                    break;
                }
                case 2u:
                {
                    precise float _2496 = _2432.z * 2.0;
                    precise float _2497 = _2496 + (-1.0);
                    _2515 = _2497;
                    break;
                }
                case 3u:
                {
                    float _2498 = spvNClamp(_2432.z, 0.0, 1.0);
                    bool _2499 = _2498 >= 0.752941191196441650390625;
                    bool _2502 = _2498 >= 0.2509804069995880126953125;
                    bool _2505 = _2498 >= 0.3764705955982208251953125;
                    float _2506 = _2505 ? (_2499 ? 0.0078125 : 0.00390625) : (_2502 ? 0.001953125 : 0.0009765625);
                    precise float _2508 = _2498 * 261120.0;
                    precise float _2509 = _2508 * _2506;
                    precise float _2510 = _2509 + (_2505 ? (_2499 ? (-1024.0) : (-256.0)) : (_2502 ? (-64.0) : 0.0));
                    precise float _2511 = _2510 * _2506;
                    precise float _2513 = _2510 + trunc(_2511);
                    precise float _2514 = _2513 * 0.000977517105638980865478515625;
                    _2515 = _2514;
                    break;
                }
                default:
                {
                    _2515 = _2432.z;
                    break;
                }
            }
            float _2523 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _2524 = _2463 * _2523;
            precise float _2525 = _2489 * _2523;
            precise float _2526 = _2515 * _2523;
            vec3 _2527 = vec3(_2524, _2525, _2526);
            xe_var_registers[15] = vec4(_2527.x, _2527.y, _2527.z, xe_var_registers[15].w);
            bool _2550 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _2551 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2553 = (_2550 ? _2551 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _2554 = xe_var_registers[8].zw.x + _2553;
            precise float _2555 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2557 = (_2550 ? _2555 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _2558 = xe_var_registers[8].zw.y + _2557;
            uint _2561 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _2562 = _2561 == 1u;
            precise float _2569 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _2570 = exp2(_2569);
            vec2 _2571 = vec2(_2554, _2558);
            precise vec2 _2574 = dFdxCoarse(_2571) * _2570;
            precise vec2 _2575 = dFdyCoarse(_2571) * _2570;
            vec3 _2576 = vec3(_2554, _2558, 0.0);
            vec4 _2581;
            SPIRV_CROSS_BRANCH
            if (!_2562)
            {
                _2581 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _2576, _2574, _2575);
            }
            else
            {
                _2581 = vec4(0.0);
            }
            vec4 _2586;
            SPIRV_CROSS_BRANCH
            if (_2562)
            {
                _2586 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _2576, _2574, _2575);
            }
            else
            {
                _2586 = vec4(0.0);
            }
            float _2612;
            SPIRV_CROSS_BRANCH
            switch (_2561)
            {
                case 1u:
                {
                    _2612 = _2586.x;
                    break;
                }
                case 2u:
                {
                    precise float _2593 = _2581.x * 2.0;
                    precise float _2594 = _2593 + (-1.0);
                    _2612 = _2594;
                    break;
                }
                case 3u:
                {
                    float _2595 = spvNClamp(_2581.x, 0.0, 1.0);
                    bool _2596 = _2595 >= 0.752941191196441650390625;
                    bool _2599 = _2595 >= 0.2509804069995880126953125;
                    bool _2602 = _2595 >= 0.3764705955982208251953125;
                    float _2603 = _2602 ? (_2596 ? 0.0078125 : 0.00390625) : (_2599 ? 0.001953125 : 0.0009765625);
                    precise float _2605 = _2595 * 261120.0;
                    precise float _2606 = _2605 * _2603;
                    precise float _2607 = _2606 + (_2602 ? (_2596 ? (-1024.0) : (-256.0)) : (_2599 ? (-64.0) : 0.0));
                    precise float _2608 = _2607 * _2603;
                    precise float _2610 = _2607 + trunc(_2608);
                    precise float _2611 = _2610 * 0.000977517105638980865478515625;
                    _2612 = _2611;
                    break;
                }
                default:
                {
                    _2612 = _2581.x;
                    break;
                }
            }
            precise float _2621 = _2612 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2623 = xe_var_registers[18];
            _2623.x = _2621;
            xe_var_registers[18] = _2623;
            bool _2644 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _2645 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2647 = (_2644 ? _2645 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _2648 = xe_var_registers[7].xy.x + _2647;
            precise float _2649 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2651 = (_2644 ? _2649 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _2652 = xe_var_registers[7].xy.y + _2651;
            uint _2655 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _2656 = _2655 == 1u;
            precise float _2663 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _2664 = exp2(_2663);
            vec2 _2665 = vec2(_2648, _2652);
            precise vec2 _2668 = dFdxCoarse(_2665) * _2664;
            precise vec2 _2669 = dFdyCoarse(_2665) * _2664;
            vec3 _2670 = vec3(_2648, _2652, 0.0);
            vec4 _2675;
            SPIRV_CROSS_BRANCH
            if (!_2656)
            {
                _2675 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _2670, _2668, _2669);
            }
            else
            {
                _2675 = vec4(0.0);
            }
            vec4 _2680;
            SPIRV_CROSS_BRANCH
            if (_2656)
            {
                _2680 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _2670, _2668, _2669);
            }
            else
            {
                _2680 = vec4(0.0);
            }
            float _2706;
            SPIRV_CROSS_BRANCH
            switch (_2655)
            {
                case 1u:
                {
                    _2706 = _2680.x;
                    break;
                }
                case 2u:
                {
                    precise float _2687 = _2675.x * 2.0;
                    precise float _2688 = _2687 + (-1.0);
                    _2706 = _2688;
                    break;
                }
                case 3u:
                {
                    float _2689 = spvNClamp(_2675.x, 0.0, 1.0);
                    bool _2690 = _2689 >= 0.752941191196441650390625;
                    bool _2693 = _2689 >= 0.2509804069995880126953125;
                    bool _2696 = _2689 >= 0.3764705955982208251953125;
                    float _2697 = _2696 ? (_2690 ? 0.0078125 : 0.00390625) : (_2693 ? 0.001953125 : 0.0009765625);
                    precise float _2699 = _2689 * 261120.0;
                    precise float _2700 = _2699 * _2697;
                    precise float _2701 = _2700 + (_2696 ? (_2690 ? (-1024.0) : (-256.0)) : (_2693 ? (-64.0) : 0.0));
                    precise float _2702 = _2701 * _2697;
                    precise float _2704 = _2701 + trunc(_2702);
                    precise float _2705 = _2704 * 0.000977517105638980865478515625;
                    _2706 = _2705;
                    break;
                }
                default:
                {
                    _2706 = _2675.x;
                    break;
                }
            }
            precise float _2715 = _2706 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2717 = xe_var_registers[18];
            _2717.y = _2715;
            xe_var_registers[18] = _2717;
            bool _2738 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _2739 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2741 = (_2738 ? _2739 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _2742 = xe_var_registers[9].xy.x + _2741;
            precise float _2743 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2745 = (_2738 ? _2743 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _2746 = xe_var_registers[9].xy.y + _2745;
            uint _2749 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _2750 = _2749 == 1u;
            precise float _2757 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _2758 = exp2(_2757);
            vec2 _2759 = vec2(_2742, _2746);
            precise vec2 _2762 = dFdxCoarse(_2759) * _2758;
            precise vec2 _2763 = dFdyCoarse(_2759) * _2758;
            vec3 _2764 = vec3(_2742, _2746, 0.0);
            vec4 _2769;
            SPIRV_CROSS_BRANCH
            if (!_2750)
            {
                _2769 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _2764, _2762, _2763);
            }
            else
            {
                _2769 = vec4(0.0);
            }
            vec4 _2774;
            SPIRV_CROSS_BRANCH
            if (_2750)
            {
                _2774 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _2764, _2762, _2763);
            }
            else
            {
                _2774 = vec4(0.0);
            }
            float _2800;
            SPIRV_CROSS_BRANCH
            switch (_2749)
            {
                case 1u:
                {
                    _2800 = _2774.x;
                    break;
                }
                case 2u:
                {
                    precise float _2781 = _2769.x * 2.0;
                    precise float _2782 = _2781 + (-1.0);
                    _2800 = _2782;
                    break;
                }
                case 3u:
                {
                    float _2783 = spvNClamp(_2769.x, 0.0, 1.0);
                    bool _2784 = _2783 >= 0.752941191196441650390625;
                    bool _2787 = _2783 >= 0.2509804069995880126953125;
                    bool _2790 = _2783 >= 0.3764705955982208251953125;
                    float _2791 = _2790 ? (_2784 ? 0.0078125 : 0.00390625) : (_2787 ? 0.001953125 : 0.0009765625);
                    precise float _2793 = _2783 * 261120.0;
                    precise float _2794 = _2793 * _2791;
                    precise float _2795 = _2794 + (_2790 ? (_2784 ? (-1024.0) : (-256.0)) : (_2787 ? (-64.0) : 0.0));
                    precise float _2796 = _2795 * _2791;
                    precise float _2798 = _2795 + trunc(_2796);
                    precise float _2799 = _2798 * 0.000977517105638980865478515625;
                    _2800 = _2799;
                    break;
                }
                default:
                {
                    _2800 = _2769.x;
                    break;
                }
            }
            precise float _2809 = _2800 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2811 = xe_var_registers[18];
            _2811.z = _2809;
            xe_var_registers[18] = _2811;
            bool _2832 = (xe_uniform_system_constants.textures_resolution_scaled & 2u) != 0u;
            precise float _2833 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2835 = (_2832 ? _2833 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(0u), int(13u)) + 1u);
            precise float _2836 = xe_var_registers[9].zw.x + _2835;
            precise float _2837 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2839 = (_2832 ? _2837 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[2].x, int(13u), int(13u)) + 1u);
            precise float _2840 = xe_var_registers[9].zw.y + _2839;
            uint _2843 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(8u), int(2u));
            bool _2844 = _2843 == 1u;
            precise float _2851 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].z), int(12u), int(10u))) * 0.03125;
            float _2852 = exp2(_2851);
            vec2 _2853 = vec2(_2836, _2840);
            precise vec2 _2856 = dFdxCoarse(_2853) * _2852;
            precise vec2 _2857 = dFdyCoarse(_2853) * _2852;
            vec3 _2858 = vec3(_2836, _2840, 0.0);
            vec4 _2863;
            SPIRV_CROSS_BRANCH
            if (!_2844)
            {
                _2863 = textureGrad(sampler2DArray(xe_texture1_2d_u, xe_sampler1_fff), _2858, _2856, _2857);
            }
            else
            {
                _2863 = vec4(0.0);
            }
            vec4 _2868;
            SPIRV_CROSS_BRANCH
            if (_2844)
            {
                _2868 = textureGrad(sampler2DArray(xe_texture1_2d_s, xe_sampler1_fff), _2858, _2856, _2857);
            }
            else
            {
                _2868 = vec4(0.0);
            }
            float _2894;
            SPIRV_CROSS_BRANCH
            switch (_2843)
            {
                case 1u:
                {
                    _2894 = _2868.x;
                    break;
                }
                case 2u:
                {
                    precise float _2875 = _2863.x * 2.0;
                    precise float _2876 = _2875 + (-1.0);
                    _2894 = _2876;
                    break;
                }
                case 3u:
                {
                    float _2877 = spvNClamp(_2863.x, 0.0, 1.0);
                    bool _2878 = _2877 >= 0.752941191196441650390625;
                    bool _2881 = _2877 >= 0.2509804069995880126953125;
                    bool _2884 = _2877 >= 0.3764705955982208251953125;
                    float _2885 = _2884 ? (_2878 ? 0.0078125 : 0.00390625) : (_2881 ? 0.001953125 : 0.0009765625);
                    precise float _2887 = _2877 * 261120.0;
                    precise float _2888 = _2887 * _2885;
                    precise float _2889 = _2888 + (_2884 ? (_2878 ? (-1024.0) : (-256.0)) : (_2881 ? (-64.0) : 0.0));
                    precise float _2890 = _2889 * _2885;
                    precise float _2892 = _2889 + trunc(_2890);
                    precise float _2893 = _2892 * 0.000977517105638980865478515625;
                    _2894 = _2893;
                    break;
                }
                default:
                {
                    _2894 = _2863.x;
                    break;
                }
            }
            precise float _2903 = _2894 * ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[1].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[2].y), int(13u), int(6u)));
            vec4 _2905 = xe_var_registers[18];
            _2905.w = _2903;
            xe_var_registers[18] = _2905;
            bool _2926 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _2927 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2929 = (_2926 ? _2927 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _2930 = xe_var_registers[6].zw.x + _2929;
            precise float _2931 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _2933 = (_2926 ? _2931 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _2934 = xe_var_registers[6].zw.y + _2933;
            uint _2937 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _2938 = _2937 == 1u;
            uint _2939 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _2940 = _2939 == 1u;
            uint _2943 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _2944 = _2943 == 1u;
            precise float _2953 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _2954 = exp2(_2953);
            vec2 _2955 = vec2(_2930, _2934);
            precise vec2 _2958 = dFdxCoarse(_2955) * _2954;
            precise vec2 _2959 = dFdyCoarse(_2955) * _2954;
            vec3 _2960 = vec3(_2930, _2934, 0.0);
            vec4 _2965;
            SPIRV_CROSS_BRANCH
            if (!((_2938 && _2940) && _2944))
            {
                _2965 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _2960, _2958, _2959);
            }
            else
            {
                _2965 = vec4(0.0);
            }
            vec4 _2970;
            SPIRV_CROSS_BRANCH
            if ((_2938 || _2940) || _2944)
            {
                _2970 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _2960, _2958, _2959);
            }
            else
            {
                _2970 = vec4(0.0);
            }
            float _2996;
            SPIRV_CROSS_BRANCH
            switch (_2937)
            {
                case 1u:
                {
                    _2996 = _2970.x;
                    break;
                }
                case 2u:
                {
                    precise float _2977 = _2965.x * 2.0;
                    precise float _2978 = _2977 + (-1.0);
                    _2996 = _2978;
                    break;
                }
                case 3u:
                {
                    float _2979 = spvNClamp(_2965.x, 0.0, 1.0);
                    bool _2980 = _2979 >= 0.752941191196441650390625;
                    bool _2983 = _2979 >= 0.2509804069995880126953125;
                    bool _2986 = _2979 >= 0.3764705955982208251953125;
                    float _2987 = _2986 ? (_2980 ? 0.0078125 : 0.00390625) : (_2983 ? 0.001953125 : 0.0009765625);
                    precise float _2989 = _2979 * 261120.0;
                    precise float _2990 = _2989 * _2987;
                    precise float _2991 = _2990 + (_2986 ? (_2980 ? (-1024.0) : (-256.0)) : (_2983 ? (-64.0) : 0.0));
                    precise float _2992 = _2991 * _2987;
                    precise float _2994 = _2991 + trunc(_2992);
                    precise float _2995 = _2994 * 0.000977517105638980865478515625;
                    _2996 = _2995;
                    break;
                }
                default:
                {
                    _2996 = _2965.x;
                    break;
                }
            }
            float _3022;
            SPIRV_CROSS_BRANCH
            switch (_2939)
            {
                case 1u:
                {
                    _3022 = _2970.y;
                    break;
                }
                case 2u:
                {
                    precise float _3003 = _2965.y * 2.0;
                    precise float _3004 = _3003 + (-1.0);
                    _3022 = _3004;
                    break;
                }
                case 3u:
                {
                    float _3005 = spvNClamp(_2965.y, 0.0, 1.0);
                    bool _3006 = _3005 >= 0.752941191196441650390625;
                    bool _3009 = _3005 >= 0.2509804069995880126953125;
                    bool _3012 = _3005 >= 0.3764705955982208251953125;
                    float _3013 = _3012 ? (_3006 ? 0.0078125 : 0.00390625) : (_3009 ? 0.001953125 : 0.0009765625);
                    precise float _3015 = _3005 * 261120.0;
                    precise float _3016 = _3015 * _3013;
                    precise float _3017 = _3016 + (_3012 ? (_3006 ? (-1024.0) : (-256.0)) : (_3009 ? (-64.0) : 0.0));
                    precise float _3018 = _3017 * _3013;
                    precise float _3020 = _3017 + trunc(_3018);
                    precise float _3021 = _3020 * 0.000977517105638980865478515625;
                    _3022 = _3021;
                    break;
                }
                default:
                {
                    _3022 = _2965.y;
                    break;
                }
            }
            float _3048;
            SPIRV_CROSS_BRANCH
            switch (_2943)
            {
                case 1u:
                {
                    _3048 = _2970.z;
                    break;
                }
                case 2u:
                {
                    precise float _3029 = _2965.z * 2.0;
                    precise float _3030 = _3029 + (-1.0);
                    _3048 = _3030;
                    break;
                }
                case 3u:
                {
                    float _3031 = spvNClamp(_2965.z, 0.0, 1.0);
                    bool _3032 = _3031 >= 0.752941191196441650390625;
                    bool _3035 = _3031 >= 0.2509804069995880126953125;
                    bool _3038 = _3031 >= 0.3764705955982208251953125;
                    float _3039 = _3038 ? (_3032 ? 0.0078125 : 0.00390625) : (_3035 ? 0.001953125 : 0.0009765625);
                    precise float _3041 = _3031 * 261120.0;
                    precise float _3042 = _3041 * _3039;
                    precise float _3043 = _3042 + (_3038 ? (_3032 ? (-1024.0) : (-256.0)) : (_3035 ? (-64.0) : 0.0));
                    precise float _3044 = _3043 * _3039;
                    precise float _3046 = _3043 + trunc(_3044);
                    precise float _3047 = _3046 * 0.000977517105638980865478515625;
                    _3048 = _3047;
                    break;
                }
                default:
                {
                    _3048 = _2965.z;
                    break;
                }
            }
            float _3056 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _3057 = _2996 * _3056;
            precise float _3058 = _3022 * _3056;
            precise float _3059 = _3048 * _3056;
            vec3 _3060 = vec3(_3057, _3058, _3059);
            xe_var_registers[13] = vec4(_3060.x, _3060.z, _3060.y, xe_var_registers[13].w);
            bool _3083 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _3084 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3086 = (_3083 ? _3084 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _3087 = xe_var_registers[7].zw.x + _3086;
            precise float _3088 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3090 = (_3083 ? _3088 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _3091 = xe_var_registers[7].zw.y + _3090;
            uint _3094 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _3095 = _3094 == 1u;
            uint _3096 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _3097 = _3096 == 1u;
            uint _3100 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _3101 = _3100 == 1u;
            precise float _3110 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _3111 = exp2(_3110);
            vec2 _3112 = vec2(_3087, _3091);
            precise vec2 _3115 = dFdxCoarse(_3112) * _3111;
            precise vec2 _3116 = dFdyCoarse(_3112) * _3111;
            vec3 _3117 = vec3(_3087, _3091, 0.0);
            vec4 _3122;
            SPIRV_CROSS_BRANCH
            if (!((_3095 && _3097) && _3101))
            {
                _3122 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _3117, _3115, _3116);
            }
            else
            {
                _3122 = vec4(0.0);
            }
            vec4 _3127;
            SPIRV_CROSS_BRANCH
            if ((_3095 || _3097) || _3101)
            {
                _3127 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _3117, _3115, _3116);
            }
            else
            {
                _3127 = vec4(0.0);
            }
            float _3153;
            SPIRV_CROSS_BRANCH
            switch (_3094)
            {
                case 1u:
                {
                    _3153 = _3127.x;
                    break;
                }
                case 2u:
                {
                    precise float _3134 = _3122.x * 2.0;
                    precise float _3135 = _3134 + (-1.0);
                    _3153 = _3135;
                    break;
                }
                case 3u:
                {
                    float _3136 = spvNClamp(_3122.x, 0.0, 1.0);
                    bool _3137 = _3136 >= 0.752941191196441650390625;
                    bool _3140 = _3136 >= 0.2509804069995880126953125;
                    bool _3143 = _3136 >= 0.3764705955982208251953125;
                    float _3144 = _3143 ? (_3137 ? 0.0078125 : 0.00390625) : (_3140 ? 0.001953125 : 0.0009765625);
                    precise float _3146 = _3136 * 261120.0;
                    precise float _3147 = _3146 * _3144;
                    precise float _3148 = _3147 + (_3143 ? (_3137 ? (-1024.0) : (-256.0)) : (_3140 ? (-64.0) : 0.0));
                    precise float _3149 = _3148 * _3144;
                    precise float _3151 = _3148 + trunc(_3149);
                    precise float _3152 = _3151 * 0.000977517105638980865478515625;
                    _3153 = _3152;
                    break;
                }
                default:
                {
                    _3153 = _3122.x;
                    break;
                }
            }
            float _3179;
            SPIRV_CROSS_BRANCH
            switch (_3096)
            {
                case 1u:
                {
                    _3179 = _3127.y;
                    break;
                }
                case 2u:
                {
                    precise float _3160 = _3122.y * 2.0;
                    precise float _3161 = _3160 + (-1.0);
                    _3179 = _3161;
                    break;
                }
                case 3u:
                {
                    float _3162 = spvNClamp(_3122.y, 0.0, 1.0);
                    bool _3163 = _3162 >= 0.752941191196441650390625;
                    bool _3166 = _3162 >= 0.2509804069995880126953125;
                    bool _3169 = _3162 >= 0.3764705955982208251953125;
                    float _3170 = _3169 ? (_3163 ? 0.0078125 : 0.00390625) : (_3166 ? 0.001953125 : 0.0009765625);
                    precise float _3172 = _3162 * 261120.0;
                    precise float _3173 = _3172 * _3170;
                    precise float _3174 = _3173 + (_3169 ? (_3163 ? (-1024.0) : (-256.0)) : (_3166 ? (-64.0) : 0.0));
                    precise float _3175 = _3174 * _3170;
                    precise float _3177 = _3174 + trunc(_3175);
                    precise float _3178 = _3177 * 0.000977517105638980865478515625;
                    _3179 = _3178;
                    break;
                }
                default:
                {
                    _3179 = _3122.y;
                    break;
                }
            }
            float _3205;
            SPIRV_CROSS_BRANCH
            switch (_3100)
            {
                case 1u:
                {
                    _3205 = _3127.z;
                    break;
                }
                case 2u:
                {
                    precise float _3186 = _3122.z * 2.0;
                    precise float _3187 = _3186 + (-1.0);
                    _3205 = _3187;
                    break;
                }
                case 3u:
                {
                    float _3188 = spvNClamp(_3122.z, 0.0, 1.0);
                    bool _3189 = _3188 >= 0.752941191196441650390625;
                    bool _3192 = _3188 >= 0.2509804069995880126953125;
                    bool _3195 = _3188 >= 0.3764705955982208251953125;
                    float _3196 = _3195 ? (_3189 ? 0.0078125 : 0.00390625) : (_3192 ? 0.001953125 : 0.0009765625);
                    precise float _3198 = _3188 * 261120.0;
                    precise float _3199 = _3198 * _3196;
                    precise float _3200 = _3199 + (_3195 ? (_3189 ? (-1024.0) : (-256.0)) : (_3192 ? (-64.0) : 0.0));
                    precise float _3201 = _3200 * _3196;
                    precise float _3203 = _3200 + trunc(_3201);
                    precise float _3204 = _3203 * 0.000977517105638980865478515625;
                    _3205 = _3204;
                    break;
                }
                default:
                {
                    _3205 = _3122.z;
                    break;
                }
            }
            float _3213 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _3214 = _3153 * _3213;
            precise float _3215 = _3179 * _3213;
            precise float _3216 = _3205 * _3213;
            vec3 _3217 = vec3(_3214, _3215, _3216);
            xe_var_registers[7] = vec4(_3217.x, _3217.z, xe_var_registers[7].z, _3217.y);
            bool _3240 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _3241 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3243 = (_3240 ? _3241 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _3244 = xe_var_registers[9].zw.x + _3243;
            precise float _3245 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3247 = (_3240 ? _3245 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _3248 = xe_var_registers[9].zw.y + _3247;
            uint _3251 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _3252 = _3251 == 1u;
            uint _3253 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _3254 = _3253 == 1u;
            uint _3257 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _3258 = _3257 == 1u;
            precise float _3267 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _3268 = exp2(_3267);
            vec2 _3269 = vec2(_3244, _3248);
            precise vec2 _3272 = dFdxCoarse(_3269) * _3268;
            precise vec2 _3273 = dFdyCoarse(_3269) * _3268;
            vec3 _3274 = vec3(_3244, _3248, 0.0);
            vec4 _3279;
            SPIRV_CROSS_BRANCH
            if (!((_3252 && _3254) && _3258))
            {
                _3279 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _3274, _3272, _3273);
            }
            else
            {
                _3279 = vec4(0.0);
            }
            vec4 _3284;
            SPIRV_CROSS_BRANCH
            if ((_3252 || _3254) || _3258)
            {
                _3284 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _3274, _3272, _3273);
            }
            else
            {
                _3284 = vec4(0.0);
            }
            float _3310;
            SPIRV_CROSS_BRANCH
            switch (_3251)
            {
                case 1u:
                {
                    _3310 = _3284.x;
                    break;
                }
                case 2u:
                {
                    precise float _3291 = _3279.x * 2.0;
                    precise float _3292 = _3291 + (-1.0);
                    _3310 = _3292;
                    break;
                }
                case 3u:
                {
                    float _3293 = spvNClamp(_3279.x, 0.0, 1.0);
                    bool _3294 = _3293 >= 0.752941191196441650390625;
                    bool _3297 = _3293 >= 0.2509804069995880126953125;
                    bool _3300 = _3293 >= 0.3764705955982208251953125;
                    float _3301 = _3300 ? (_3294 ? 0.0078125 : 0.00390625) : (_3297 ? 0.001953125 : 0.0009765625);
                    precise float _3303 = _3293 * 261120.0;
                    precise float _3304 = _3303 * _3301;
                    precise float _3305 = _3304 + (_3300 ? (_3294 ? (-1024.0) : (-256.0)) : (_3297 ? (-64.0) : 0.0));
                    precise float _3306 = _3305 * _3301;
                    precise float _3308 = _3305 + trunc(_3306);
                    precise float _3309 = _3308 * 0.000977517105638980865478515625;
                    _3310 = _3309;
                    break;
                }
                default:
                {
                    _3310 = _3279.x;
                    break;
                }
            }
            float _3336;
            SPIRV_CROSS_BRANCH
            switch (_3253)
            {
                case 1u:
                {
                    _3336 = _3284.y;
                    break;
                }
                case 2u:
                {
                    precise float _3317 = _3279.y * 2.0;
                    precise float _3318 = _3317 + (-1.0);
                    _3336 = _3318;
                    break;
                }
                case 3u:
                {
                    float _3319 = spvNClamp(_3279.y, 0.0, 1.0);
                    bool _3320 = _3319 >= 0.752941191196441650390625;
                    bool _3323 = _3319 >= 0.2509804069995880126953125;
                    bool _3326 = _3319 >= 0.3764705955982208251953125;
                    float _3327 = _3326 ? (_3320 ? 0.0078125 : 0.00390625) : (_3323 ? 0.001953125 : 0.0009765625);
                    precise float _3329 = _3319 * 261120.0;
                    precise float _3330 = _3329 * _3327;
                    precise float _3331 = _3330 + (_3326 ? (_3320 ? (-1024.0) : (-256.0)) : (_3323 ? (-64.0) : 0.0));
                    precise float _3332 = _3331 * _3327;
                    precise float _3334 = _3331 + trunc(_3332);
                    precise float _3335 = _3334 * 0.000977517105638980865478515625;
                    _3336 = _3335;
                    break;
                }
                default:
                {
                    _3336 = _3279.y;
                    break;
                }
            }
            float _3362;
            SPIRV_CROSS_BRANCH
            switch (_3257)
            {
                case 1u:
                {
                    _3362 = _3284.z;
                    break;
                }
                case 2u:
                {
                    precise float _3343 = _3279.z * 2.0;
                    precise float _3344 = _3343 + (-1.0);
                    _3362 = _3344;
                    break;
                }
                case 3u:
                {
                    float _3345 = spvNClamp(_3279.z, 0.0, 1.0);
                    bool _3346 = _3345 >= 0.752941191196441650390625;
                    bool _3349 = _3345 >= 0.2509804069995880126953125;
                    bool _3352 = _3345 >= 0.3764705955982208251953125;
                    float _3353 = _3352 ? (_3346 ? 0.0078125 : 0.00390625) : (_3349 ? 0.001953125 : 0.0009765625);
                    precise float _3355 = _3345 * 261120.0;
                    precise float _3356 = _3355 * _3353;
                    precise float _3357 = _3356 + (_3352 ? (_3346 ? (-1024.0) : (-256.0)) : (_3349 ? (-64.0) : 0.0));
                    precise float _3358 = _3357 * _3353;
                    precise float _3360 = _3357 + trunc(_3358);
                    precise float _3361 = _3360 * 0.000977517105638980865478515625;
                    _3362 = _3361;
                    break;
                }
                default:
                {
                    _3362 = _3279.z;
                    break;
                }
            }
            float _3370 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _3371 = _3310 * _3370;
            precise float _3372 = _3336 * _3370;
            precise float _3373 = _3362 * _3370;
            vec3 _3374 = vec3(_3371, _3372, _3373);
            xe_var_registers[8] = vec4(_3374.x, _3374.y, _3374.z, xe_var_registers[8].w);
            bool _3397 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _3398 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3400 = (_3397 ? _3398 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _3401 = xe_var_registers[9].xy.x + _3400;
            precise float _3402 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3404 = (_3397 ? _3402 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _3405 = xe_var_registers[9].xy.y + _3404;
            uint _3408 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _3409 = _3408 == 1u;
            uint _3410 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _3411 = _3410 == 1u;
            uint _3414 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _3415 = _3414 == 1u;
            precise float _3424 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _3425 = exp2(_3424);
            vec2 _3426 = vec2(_3401, _3405);
            precise vec2 _3429 = dFdxCoarse(_3426) * _3425;
            precise vec2 _3430 = dFdyCoarse(_3426) * _3425;
            vec3 _3431 = vec3(_3401, _3405, 0.0);
            vec4 _3436;
            SPIRV_CROSS_BRANCH
            if (!((_3409 && _3411) && _3415))
            {
                _3436 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _3431, _3429, _3430);
            }
            else
            {
                _3436 = vec4(0.0);
            }
            vec4 _3441;
            SPIRV_CROSS_BRANCH
            if ((_3409 || _3411) || _3415)
            {
                _3441 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _3431, _3429, _3430);
            }
            else
            {
                _3441 = vec4(0.0);
            }
            float _3467;
            SPIRV_CROSS_BRANCH
            switch (_3408)
            {
                case 1u:
                {
                    _3467 = _3441.x;
                    break;
                }
                case 2u:
                {
                    precise float _3448 = _3436.x * 2.0;
                    precise float _3449 = _3448 + (-1.0);
                    _3467 = _3449;
                    break;
                }
                case 3u:
                {
                    float _3450 = spvNClamp(_3436.x, 0.0, 1.0);
                    bool _3451 = _3450 >= 0.752941191196441650390625;
                    bool _3454 = _3450 >= 0.2509804069995880126953125;
                    bool _3457 = _3450 >= 0.3764705955982208251953125;
                    float _3458 = _3457 ? (_3451 ? 0.0078125 : 0.00390625) : (_3454 ? 0.001953125 : 0.0009765625);
                    precise float _3460 = _3450 * 261120.0;
                    precise float _3461 = _3460 * _3458;
                    precise float _3462 = _3461 + (_3457 ? (_3451 ? (-1024.0) : (-256.0)) : (_3454 ? (-64.0) : 0.0));
                    precise float _3463 = _3462 * _3458;
                    precise float _3465 = _3462 + trunc(_3463);
                    precise float _3466 = _3465 * 0.000977517105638980865478515625;
                    _3467 = _3466;
                    break;
                }
                default:
                {
                    _3467 = _3436.x;
                    break;
                }
            }
            float _3493;
            SPIRV_CROSS_BRANCH
            switch (_3410)
            {
                case 1u:
                {
                    _3493 = _3441.y;
                    break;
                }
                case 2u:
                {
                    precise float _3474 = _3436.y * 2.0;
                    precise float _3475 = _3474 + (-1.0);
                    _3493 = _3475;
                    break;
                }
                case 3u:
                {
                    float _3476 = spvNClamp(_3436.y, 0.0, 1.0);
                    bool _3477 = _3476 >= 0.752941191196441650390625;
                    bool _3480 = _3476 >= 0.2509804069995880126953125;
                    bool _3483 = _3476 >= 0.3764705955982208251953125;
                    float _3484 = _3483 ? (_3477 ? 0.0078125 : 0.00390625) : (_3480 ? 0.001953125 : 0.0009765625);
                    precise float _3486 = _3476 * 261120.0;
                    precise float _3487 = _3486 * _3484;
                    precise float _3488 = _3487 + (_3483 ? (_3477 ? (-1024.0) : (-256.0)) : (_3480 ? (-64.0) : 0.0));
                    precise float _3489 = _3488 * _3484;
                    precise float _3491 = _3488 + trunc(_3489);
                    precise float _3492 = _3491 * 0.000977517105638980865478515625;
                    _3493 = _3492;
                    break;
                }
                default:
                {
                    _3493 = _3436.y;
                    break;
                }
            }
            float _3519;
            SPIRV_CROSS_BRANCH
            switch (_3414)
            {
                case 1u:
                {
                    _3519 = _3441.z;
                    break;
                }
                case 2u:
                {
                    precise float _3500 = _3436.z * 2.0;
                    precise float _3501 = _3500 + (-1.0);
                    _3519 = _3501;
                    break;
                }
                case 3u:
                {
                    float _3502 = spvNClamp(_3436.z, 0.0, 1.0);
                    bool _3503 = _3502 >= 0.752941191196441650390625;
                    bool _3506 = _3502 >= 0.2509804069995880126953125;
                    bool _3509 = _3502 >= 0.3764705955982208251953125;
                    float _3510 = _3509 ? (_3503 ? 0.0078125 : 0.00390625) : (_3506 ? 0.001953125 : 0.0009765625);
                    precise float _3512 = _3502 * 261120.0;
                    precise float _3513 = _3512 * _3510;
                    precise float _3514 = _3513 + (_3509 ? (_3503 ? (-1024.0) : (-256.0)) : (_3506 ? (-64.0) : 0.0));
                    precise float _3515 = _3514 * _3510;
                    precise float _3517 = _3514 + trunc(_3515);
                    precise float _3518 = _3517 * 0.000977517105638980865478515625;
                    _3519 = _3518;
                    break;
                }
                default:
                {
                    _3519 = _3436.z;
                    break;
                }
            }
            float _3527 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _3528 = _3467 * _3527;
            precise float _3529 = _3493 * _3527;
            precise float _3530 = _3519 * _3527;
            vec3 _3531 = vec3(_3528, _3529, _3530);
            xe_var_registers[9] = vec4(_3531.x, _3531.y, _3531.z, xe_var_registers[9].w);
            bool _3554 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _3555 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3557 = (_3554 ? _3555 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _3558 = xe_var_registers[6].xy.x + _3557;
            precise float _3559 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3561 = (_3554 ? _3559 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _3562 = xe_var_registers[6].xy.y + _3561;
            uint _3565 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _3566 = _3565 == 1u;
            uint _3567 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _3568 = _3567 == 1u;
            uint _3571 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _3572 = _3571 == 1u;
            precise float _3581 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _3582 = exp2(_3581);
            vec2 _3583 = vec2(_3558, _3562);
            precise vec2 _3586 = dFdxCoarse(_3583) * _3582;
            precise vec2 _3587 = dFdyCoarse(_3583) * _3582;
            vec3 _3588 = vec3(_3558, _3562, 0.0);
            vec4 _3593;
            SPIRV_CROSS_BRANCH
            if (!((_3566 && _3568) && _3572))
            {
                _3593 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _3588, _3586, _3587);
            }
            else
            {
                _3593 = vec4(0.0);
            }
            vec4 _3598;
            SPIRV_CROSS_BRANCH
            if ((_3566 || _3568) || _3572)
            {
                _3598 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _3588, _3586, _3587);
            }
            else
            {
                _3598 = vec4(0.0);
            }
            float _3624;
            SPIRV_CROSS_BRANCH
            switch (_3565)
            {
                case 1u:
                {
                    _3624 = _3598.x;
                    break;
                }
                case 2u:
                {
                    precise float _3605 = _3593.x * 2.0;
                    precise float _3606 = _3605 + (-1.0);
                    _3624 = _3606;
                    break;
                }
                case 3u:
                {
                    float _3607 = spvNClamp(_3593.x, 0.0, 1.0);
                    bool _3608 = _3607 >= 0.752941191196441650390625;
                    bool _3611 = _3607 >= 0.2509804069995880126953125;
                    bool _3614 = _3607 >= 0.3764705955982208251953125;
                    float _3615 = _3614 ? (_3608 ? 0.0078125 : 0.00390625) : (_3611 ? 0.001953125 : 0.0009765625);
                    precise float _3617 = _3607 * 261120.0;
                    precise float _3618 = _3617 * _3615;
                    precise float _3619 = _3618 + (_3614 ? (_3608 ? (-1024.0) : (-256.0)) : (_3611 ? (-64.0) : 0.0));
                    precise float _3620 = _3619 * _3615;
                    precise float _3622 = _3619 + trunc(_3620);
                    precise float _3623 = _3622 * 0.000977517105638980865478515625;
                    _3624 = _3623;
                    break;
                }
                default:
                {
                    _3624 = _3593.x;
                    break;
                }
            }
            float _3650;
            SPIRV_CROSS_BRANCH
            switch (_3567)
            {
                case 1u:
                {
                    _3650 = _3598.y;
                    break;
                }
                case 2u:
                {
                    precise float _3631 = _3593.y * 2.0;
                    precise float _3632 = _3631 + (-1.0);
                    _3650 = _3632;
                    break;
                }
                case 3u:
                {
                    float _3633 = spvNClamp(_3593.y, 0.0, 1.0);
                    bool _3634 = _3633 >= 0.752941191196441650390625;
                    bool _3637 = _3633 >= 0.2509804069995880126953125;
                    bool _3640 = _3633 >= 0.3764705955982208251953125;
                    float _3641 = _3640 ? (_3634 ? 0.0078125 : 0.00390625) : (_3637 ? 0.001953125 : 0.0009765625);
                    precise float _3643 = _3633 * 261120.0;
                    precise float _3644 = _3643 * _3641;
                    precise float _3645 = _3644 + (_3640 ? (_3634 ? (-1024.0) : (-256.0)) : (_3637 ? (-64.0) : 0.0));
                    precise float _3646 = _3645 * _3641;
                    precise float _3648 = _3645 + trunc(_3646);
                    precise float _3649 = _3648 * 0.000977517105638980865478515625;
                    _3650 = _3649;
                    break;
                }
                default:
                {
                    _3650 = _3593.y;
                    break;
                }
            }
            float _3676;
            SPIRV_CROSS_BRANCH
            switch (_3571)
            {
                case 1u:
                {
                    _3676 = _3598.z;
                    break;
                }
                case 2u:
                {
                    precise float _3657 = _3593.z * 2.0;
                    precise float _3658 = _3657 + (-1.0);
                    _3676 = _3658;
                    break;
                }
                case 3u:
                {
                    float _3659 = spvNClamp(_3593.z, 0.0, 1.0);
                    bool _3660 = _3659 >= 0.752941191196441650390625;
                    bool _3663 = _3659 >= 0.2509804069995880126953125;
                    bool _3666 = _3659 >= 0.3764705955982208251953125;
                    float _3667 = _3666 ? (_3660 ? 0.0078125 : 0.00390625) : (_3663 ? 0.001953125 : 0.0009765625);
                    precise float _3669 = _3659 * 261120.0;
                    precise float _3670 = _3669 * _3667;
                    precise float _3671 = _3670 + (_3666 ? (_3660 ? (-1024.0) : (-256.0)) : (_3663 ? (-64.0) : 0.0));
                    precise float _3672 = _3671 * _3667;
                    precise float _3674 = _3671 + trunc(_3672);
                    precise float _3675 = _3674 * 0.000977517105638980865478515625;
                    _3676 = _3675;
                    break;
                }
                default:
                {
                    _3676 = _3593.z;
                    break;
                }
            }
            float _3684 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _3685 = _3624 * _3684;
            precise float _3686 = _3650 * _3684;
            precise float _3687 = _3676 * _3684;
            vec3 _3688 = vec3(_3685, _3686, _3687);
            xe_var_registers[6] = vec4(_3688.x, _3688.z, _3688.y, xe_var_registers[6].w);
            bool _3711 = (xe_uniform_system_constants.textures_resolution_scaled & 16u) != 0u;
            precise float _3712 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3714 = (_3711 ? _3712 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(0u), int(13u)) + 1u);
            precise float _3715 = xe_var_registers[4].xy.x + _3714;
            precise float _3716 = 0.00146484375 * 0.3333333432674407958984375;
            precise float _3718 = (_3711 ? _3716 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[6].z, int(13u), int(13u)) + 1u);
            precise float _3719 = xe_var_registers[4].xy.y + _3718;
            uint _3722 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(0u), int(2u));
            bool _3723 = _3722 == 1u;
            uint _3724 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(2u), int(2u));
            bool _3725 = _3724 == 1u;
            uint _3728 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(4u), int(2u));
            bool _3729 = _3728 == 1u;
            precise float _3738 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[7].x), int(12u), int(10u))) * 0.03125;
            float _3739 = exp2(_3738);
            vec2 _3740 = vec2(_3715, _3719);
            precise vec2 _3743 = dFdxCoarse(_3740) * _3739;
            precise vec2 _3744 = dFdyCoarse(_3740) * _3739;
            vec3 _3745 = vec3(_3715, _3719, 0.0);
            vec4 _3750;
            SPIRV_CROSS_BRANCH
            if (!((_3723 && _3725) && _3729))
            {
                _3750 = textureGrad(sampler2DArray(xe_texture4_2d_u, xe_sampler4_fff), _3745, _3743, _3744);
            }
            else
            {
                _3750 = vec4(0.0);
            }
            vec4 _3755;
            SPIRV_CROSS_BRANCH
            if ((_3723 || _3725) || _3729)
            {
                _3755 = textureGrad(sampler2DArray(xe_texture4_2d_s, xe_sampler4_fff), _3745, _3743, _3744);
            }
            else
            {
                _3755 = vec4(0.0);
            }
            float _3781;
            SPIRV_CROSS_BRANCH
            switch (_3722)
            {
                case 1u:
                {
                    _3781 = _3755.x;
                    break;
                }
                case 2u:
                {
                    precise float _3762 = _3750.x * 2.0;
                    precise float _3763 = _3762 + (-1.0);
                    _3781 = _3763;
                    break;
                }
                case 3u:
                {
                    float _3764 = spvNClamp(_3750.x, 0.0, 1.0);
                    bool _3765 = _3764 >= 0.752941191196441650390625;
                    bool _3768 = _3764 >= 0.2509804069995880126953125;
                    bool _3771 = _3764 >= 0.3764705955982208251953125;
                    float _3772 = _3771 ? (_3765 ? 0.0078125 : 0.00390625) : (_3768 ? 0.001953125 : 0.0009765625);
                    precise float _3774 = _3764 * 261120.0;
                    precise float _3775 = _3774 * _3772;
                    precise float _3776 = _3775 + (_3771 ? (_3765 ? (-1024.0) : (-256.0)) : (_3768 ? (-64.0) : 0.0));
                    precise float _3777 = _3776 * _3772;
                    precise float _3779 = _3776 + trunc(_3777);
                    precise float _3780 = _3779 * 0.000977517105638980865478515625;
                    _3781 = _3780;
                    break;
                }
                default:
                {
                    _3781 = _3750.x;
                    break;
                }
            }
            float _3807;
            SPIRV_CROSS_BRANCH
            switch (_3724)
            {
                case 1u:
                {
                    _3807 = _3755.y;
                    break;
                }
                case 2u:
                {
                    precise float _3788 = _3750.y * 2.0;
                    precise float _3789 = _3788 + (-1.0);
                    _3807 = _3789;
                    break;
                }
                case 3u:
                {
                    float _3790 = spvNClamp(_3750.y, 0.0, 1.0);
                    bool _3791 = _3790 >= 0.752941191196441650390625;
                    bool _3794 = _3790 >= 0.2509804069995880126953125;
                    bool _3797 = _3790 >= 0.3764705955982208251953125;
                    float _3798 = _3797 ? (_3791 ? 0.0078125 : 0.00390625) : (_3794 ? 0.001953125 : 0.0009765625);
                    precise float _3800 = _3790 * 261120.0;
                    precise float _3801 = _3800 * _3798;
                    precise float _3802 = _3801 + (_3797 ? (_3791 ? (-1024.0) : (-256.0)) : (_3794 ? (-64.0) : 0.0));
                    precise float _3803 = _3802 * _3798;
                    precise float _3805 = _3802 + trunc(_3803);
                    precise float _3806 = _3805 * 0.000977517105638980865478515625;
                    _3807 = _3806;
                    break;
                }
                default:
                {
                    _3807 = _3750.y;
                    break;
                }
            }
            float _3833;
            SPIRV_CROSS_BRANCH
            switch (_3728)
            {
                case 1u:
                {
                    _3833 = _3755.z;
                    break;
                }
                case 2u:
                {
                    precise float _3814 = _3750.z * 2.0;
                    precise float _3815 = _3814 + (-1.0);
                    _3833 = _3815;
                    break;
                }
                case 3u:
                {
                    float _3816 = spvNClamp(_3750.z, 0.0, 1.0);
                    bool _3817 = _3816 >= 0.752941191196441650390625;
                    bool _3820 = _3816 >= 0.2509804069995880126953125;
                    bool _3823 = _3816 >= 0.3764705955982208251953125;
                    float _3824 = _3823 ? (_3817 ? 0.0078125 : 0.00390625) : (_3820 ? 0.001953125 : 0.0009765625);
                    precise float _3826 = _3816 * 261120.0;
                    precise float _3827 = _3826 * _3824;
                    precise float _3828 = _3827 + (_3823 ? (_3817 ? (-1024.0) : (-256.0)) : (_3820 ? (-64.0) : 0.0));
                    precise float _3829 = _3828 * _3824;
                    precise float _3831 = _3828 + trunc(_3829);
                    precise float _3832 = _3831 * 0.000977517105638980865478515625;
                    _3833 = _3832;
                    break;
                }
                default:
                {
                    _3833 = _3750.z;
                    break;
                }
            }
            float _3841 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[6].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[6].w), int(13u), int(6u)));
            precise float _3842 = _3781 * _3841;
            precise float _3843 = _3807 * _3841;
            precise float _3844 = _3833 * _3841;
            vec3 _3845 = vec3(_3842, _3843, _3844);
            xe_var_registers[4] = vec4(_3845.x, _3845.y, _3845.z, xe_var_registers[4].w);
            precise vec3 _3855 = xe_var_registers[4].xzy * xe_var_registers[4].xzy;
            xe_var_registers[4] = vec4(_3855.x, _3855.y, _3855.z, xe_var_registers[4].w);
            precise vec3 _3865 = xe_var_registers[9].xzy * xe_var_registers[9].xzy;
            precise float _3869 = xe_var_registers[6].x * xe_var_registers[6].x;
            xe_var_previous_scalar = _3869;
            xe_var_registers[9] = vec4(_3865.x, _3865.y, _3865.z, xe_var_registers[9].w);
            vec4 _3874 = xe_var_registers[6];
            _3874.x = _3869;
            xe_var_registers[6] = _3874;
            precise vec3 _3882 = xe_var_registers[8].xzy * xe_var_registers[8].xzy;
            precise float _3886 = xe_var_registers[6].y * xe_var_registers[6].y;
            xe_var_previous_scalar = _3886;
            xe_var_registers[10] = vec4(_3882.x, _3882.y, _3882.z, xe_var_registers[10].w);
            vec4 _3891 = xe_var_registers[6];
            _3891.y = _3886;
            xe_var_registers[6] = _3891;
            precise vec4 _3899 = (-xe_var_registers[18]) + xe_uniform_float_constants.float_constants[21].xxxx;
            precise float _3903 = xe_var_registers[7].x * xe_var_registers[7].x;
            xe_var_previous_scalar = _3903;
            xe_var_registers[8] = _3899;
            vec4 _3906 = xe_var_registers[12];
            _3906.x = _3903;
            xe_var_registers[12] = _3906;
            precise vec4 _3914 = xe_var_registers[8] + (-xe_uniform_float_constants.float_constants[1].xxxx);
            precise float _3918 = xe_var_registers[7].y * xe_var_registers[7].y;
            xe_var_previous_scalar = _3918;
            xe_var_registers[8] = _3914;
            vec4 _3921 = xe_var_registers[12];
            _3921.y = _3918;
            xe_var_registers[12] = _3921;
            precise vec3 _3929 = xe_var_registers[15].xzy * xe_var_registers[15].xzy;
            precise float _3933 = 1.0 / xe_var_registers[8].x;
            xe_var_previous_scalar = _3933;
            xe_var_registers[15] = vec4(_3929.x, _3929.y, _3929.z, xe_var_registers[15].w);
            vec4 _3938 = xe_var_registers[8];
            _3938.x = _3933;
            xe_var_registers[8] = _3938;
            precise vec3 _3946 = xe_var_registers[3].xzy * xe_var_registers[3].xzy;
            precise float _3950 = 1.0 / xe_var_registers[8].y;
            xe_var_previous_scalar = _3950;
            xe_var_registers[16] = vec4(_3946.x, _3946.y, _3946.z, xe_var_registers[16].w);
            vec4 _3955 = xe_var_registers[8];
            _3955.y = _3950;
            xe_var_registers[8] = _3955;
            precise vec4 _3963 = (-xe_var_registers[19]) + xe_uniform_float_constants.float_constants[21].xxxx;
            precise float _3967 = 1.0 / xe_var_registers[8].z;
            xe_var_previous_scalar = _3967;
            xe_var_registers[3] = _3963;
            vec4 _3970 = xe_var_registers[8];
            _3970.z = _3967;
            xe_var_registers[8] = _3970;
            precise vec4 _3978 = xe_var_registers[3] + (-xe_uniform_float_constants.float_constants[1].xxxx);
            precise float _3982 = 1.0 / xe_var_registers[8].w;
            xe_var_previous_scalar = _3982;
            xe_var_registers[3] = _3978;
            vec4 _3985 = xe_var_registers[8];
            _3985.w = _3982;
            xe_var_registers[8] = _3985;
            precise vec3 _3993 = xe_var_registers[14].xyz * xe_var_registers[14].xyz;
            precise float _3997 = 1.0 / xe_var_registers[3].x;
            xe_var_previous_scalar = _3997;
            xe_var_registers[17] = vec4(_3993.x, _3993.y, _3993.z, xe_var_registers[17].w);
            vec4 _4002 = xe_var_registers[3];
            _4002.x = _3997;
            xe_var_registers[3] = _4002;
            precise vec3 _4010 = xe_var_registers[11].xzy * xe_var_registers[11].xzy;
            precise float _4014 = 1.0 / xe_var_registers[3].y;
            xe_var_previous_scalar = _4014;
            xe_var_registers[14] = vec4(_4010.x, _4010.y, _4010.z, xe_var_registers[14].w);
            vec4 _4019 = xe_var_registers[3];
            _4019.y = _4014;
            xe_var_registers[3] = _4019;
            precise vec4 _4027 = (-xe_var_registers[20]) + xe_uniform_float_constants.float_constants[21].xxxx;
            precise float _4031 = 1.0 / xe_var_registers[3].z;
            xe_var_previous_scalar = _4031;
            xe_var_registers[11] = _4027;
            vec4 _4034 = xe_var_registers[3];
            _4034.z = _4031;
            xe_var_registers[3] = _4034;
            precise vec4 _4042 = xe_var_registers[11] + (-xe_uniform_float_constants.float_constants[1].xxxx);
            precise float _4046 = 1.0 / xe_var_registers[3].w;
            xe_var_previous_scalar = _4046;
            xe_var_registers[11] = _4042;
            vec4 _4049 = xe_var_registers[3];
            _4049.w = _4046;
            xe_var_registers[3] = _4049;
            precise vec3 _4057 = xe_var_registers[21].xyz * xe_var_registers[21].xyz;
            precise float _4061 = 1.0 / xe_var_registers[11].x;
            xe_var_previous_scalar = _4061;
            xe_var_registers[7] = vec4(_4057.x, _4057.y, _4057.z, xe_var_registers[7].w);
            vec4 _4066 = xe_var_registers[11];
            _4066.x = _4061;
            xe_var_registers[11] = _4066;
            precise float _4079 = 1.0 / xe_var_registers[11].y;
            xe_var_previous_scalar = _4079;
            xe_var_registers[18] = vec4(greaterThan(xe_var_registers[2].yyyy, xe_var_registers[18].xwyz));
            vec4 _4082 = xe_var_registers[11];
            _4082.y = _4079;
            xe_var_registers[11] = _4082;
            precise float _4095 = 1.0 / xe_var_registers[11].z;
            xe_var_previous_scalar = _4095;
            xe_var_registers[19] = vec4(greaterThan(xe_var_registers[2].yyyy, xe_var_registers[19].xwyz));
            vec4 _4098 = xe_var_registers[11];
            _4098.z = _4095;
            xe_var_registers[11] = _4098;
            precise float _4111 = 1.0 / xe_var_registers[11].w;
            xe_var_previous_scalar = _4111;
            xe_var_registers[20] = vec4(greaterThan(xe_var_registers[2].yyyy, xe_var_registers[20].xwyz));
            vec4 _4114 = xe_var_registers[11];
            _4114.w = _4111;
            xe_var_registers[11] = _4114;
            precise vec4 _4122 = -xe_var_registers[11];
            precise vec4 _4124 = _4122 * xe_uniform_float_constants.float_constants[1].yyyy;
            precise vec4 _4131 = mix(_4124, vec4(0.0), equal(spvNMin(abs(_4122), abs(xe_uniform_float_constants.float_constants[1].yyyy)), vec4(0.0))) + xe_uniform_float_constants.float_constants[0].xxxx;
            xe_var_registers[11] = _4131;
            precise vec4 _4139 = -xe_var_registers[3];
            precise vec4 _4141 = _4139 * xe_uniform_float_constants.float_constants[1].yyyy;
            precise vec4 _4148 = mix(_4141, vec4(0.0), equal(spvNMin(abs(_4139), abs(xe_uniform_float_constants.float_constants[1].yyyy)), vec4(0.0))) + xe_uniform_float_constants.float_constants[0].xxxx;
            xe_var_registers[3] = _4148;
            precise vec4 _4156 = -xe_var_registers[8];
            precise vec4 _4158 = _4156 * xe_uniform_float_constants.float_constants[1].yyyy;
            precise vec4 _4165 = mix(_4158, vec4(0.0), equal(spvNMin(abs(_4156), abs(xe_uniform_float_constants.float_constants[1].yyyy)), vec4(0.0))) + xe_uniform_float_constants.float_constants[0].xxxx;
            xe_var_registers[8] = _4165;
            vec4 _4171 = abs(xe_var_registers[8]);
            precise vec4 _4173 = _4171 * xe_uniform_float_constants.float_constants[0].yyyy;
            precise float _4181 = xe_var_registers[7].w * xe_var_registers[7].w;
            xe_var_previous_scalar = _4181;
            xe_var_registers[8] = spvNClamp(mix(_4173, vec4(0.0), equal(spvNMin(_4171, abs(xe_uniform_float_constants.float_constants[0].yyyy)), vec4(0.0))), vec4(0.0), vec4(1.0));
            vec4 _4185 = xe_var_registers[12];
            _4185.z = _4181;
            xe_var_registers[12] = _4185;
            vec4 _4191 = abs(xe_var_registers[3]);
            precise vec4 _4193 = _4191 * xe_uniform_float_constants.float_constants[0].yyyy;
            precise float _4201 = xe_var_registers[13].x * xe_var_registers[13].x;
            xe_var_previous_scalar = _4201;
            xe_var_registers[3] = spvNClamp(mix(_4193, vec4(0.0), equal(spvNMin(_4191, abs(xe_uniform_float_constants.float_constants[0].yyyy)), vec4(0.0))), vec4(0.0), vec4(1.0));
            vec4 _4205 = xe_var_registers[13];
            _4205.x = _4201;
            xe_var_registers[13] = _4205;
            vec4 _4211 = abs(xe_var_registers[11]);
            precise vec4 _4213 = _4211 * xe_uniform_float_constants.float_constants[0].yyyy;
            precise float _4221 = xe_var_registers[13].y * xe_var_registers[13].y;
            xe_var_previous_scalar = _4221;
            xe_var_registers[11] = spvNClamp(mix(_4213, vec4(0.0), equal(spvNMin(_4211, abs(xe_uniform_float_constants.float_constants[0].yyyy)), vec4(0.0))), vec4(0.0), vec4(1.0));
            vec4 _4225 = xe_var_registers[13];
            _4225.y = _4221;
            xe_var_registers[13] = _4225;
            xe_var_registers[11] = mix(xe_var_registers[11].xwyz, xe_uniform_float_constants.float_constants[21].xxxx, greaterThan(xe_var_registers[20], vec4(0.0)));
            xe_var_registers[3] = mix(xe_var_registers[3].xwyz, xe_uniform_float_constants.float_constants[21].xxxx, greaterThan(xe_var_registers[19], vec4(0.0)));
            xe_var_registers[8] = mix(xe_var_registers[8].xwyz, xe_uniform_float_constants.float_constants[21].xxxx, greaterThan(xe_var_registers[18], vec4(0.0)));
            precise float _4268 = xe_var_registers[3].zwy.x * xe_uniform_float_constants.float_constants[21].xxx.x;
            precise float _4276 = xe_var_registers[3].zwy.y * xe_uniform_float_constants.float_constants[21].xxx.y;
            precise float _4282 = ((spvNMin(abs(xe_var_registers[3].zwy.x), abs(xe_uniform_float_constants.float_constants[21].xxx.x)) == 0.0) ? 0.0 : _4268) + ((spvNMin(abs(xe_var_registers[3].zwy.y), abs(xe_uniform_float_constants.float_constants[21].xxx.y)) == 0.0) ? 0.0 : _4276);
            precise float _4285 = xe_var_registers[3].zwy.z * xe_uniform_float_constants.float_constants[21].xxx.z;
            precise float _4291 = _4282 + ((spvNMin(abs(xe_var_registers[3].zwy.z), abs(xe_uniform_float_constants.float_constants[21].xxx.z)) == 0.0) ? 0.0 : _4285);
            precise float _4295 = xe_var_registers[13].z * xe_var_registers[13].z;
            xe_var_previous_scalar = _4295;
            vec4 _4297 = xe_var_registers[7];
            _4297.w = _4291;
            xe_var_registers[7] = _4297;
            vec4 _4300 = xe_var_registers[13];
            _4300.z = _4295;
            xe_var_registers[13] = _4300;
            precise vec3 _4308 = xe_var_registers[14].xzy * xe_var_registers[11].yyy;
            vec3 _4313 = mix(_4308, vec3(0.0), equal(spvNMin(abs(xe_var_registers[14].xzy), abs(xe_var_registers[11].yyy)), vec3(0.0)));
            xe_var_previous_scalar = xe_var_registers[7].x;
            xe_var_registers[14] = vec4(_4313.x, _4313.y, _4313.z, xe_var_registers[14].w);
            precise float _4328 = xe_var_registers[8].zwy.x * xe_uniform_float_constants.float_constants[21].xxx.x;
            precise float _4336 = xe_var_registers[8].zwy.y * xe_uniform_float_constants.float_constants[21].xxx.y;
            precise float _4342 = ((spvNMin(abs(xe_var_registers[8].zwy.x), abs(xe_uniform_float_constants.float_constants[21].xxx.x)) == 0.0) ? 0.0 : _4328) + ((spvNMin(abs(xe_var_registers[8].zwy.y), abs(xe_uniform_float_constants.float_constants[21].xxx.y)) == 0.0) ? 0.0 : _4336);
            precise float _4345 = xe_var_registers[8].zwy.z * xe_uniform_float_constants.float_constants[21].xxx.z;
            precise float _4351 = _4342 + ((spvNMin(abs(xe_var_registers[8].zwy.z), abs(xe_uniform_float_constants.float_constants[21].xxx.z)) == 0.0) ? 0.0 : _4345);
            vec4 _4353 = xe_var_registers[8];
            float _4355 = xe_var_previous_scalar;
            precise float _4356 = _4353.z * _4355;
            float _4361 = (spvNMin(abs(_4353.z), abs(_4355)) == 0.0) ? 0.0 : _4356;
            xe_var_previous_scalar = _4361;
            vec4 _4363 = xe_var_registers[14];
            _4363.w = _4351;
            xe_var_registers[14] = _4363;
            vec4 _4366 = xe_var_registers[7];
            _4366.x = _4361;
            xe_var_registers[7] = _4366;
            precise vec3 _4376 = xe_var_registers[17].xyz * xe_var_registers[3].xxx;
            precise vec3 _4383 = mix(_4376, vec3(0.0), equal(spvNMin(abs(xe_var_registers[17].xyz), abs(xe_var_registers[3].xxx)), vec3(0.0))) + xe_var_registers[2].xzw;
            xe_var_registers[2] = vec4(_4383.x, _4383.y, _4383.z, xe_var_registers[2].w);
            precise float _4395 = xe_var_registers[11].zwyx.x * xe_uniform_float_constants.float_constants[21].xxxx.x;
            precise float _4403 = xe_var_registers[11].zwyx.y * xe_uniform_float_constants.float_constants[21].xxxx.y;
            precise float _4409 = ((spvNMin(abs(xe_var_registers[11].zwyx.x), abs(xe_uniform_float_constants.float_constants[21].xxxx.x)) == 0.0) ? 0.0 : _4395) + ((spvNMin(abs(xe_var_registers[11].zwyx.y), abs(xe_uniform_float_constants.float_constants[21].xxxx.y)) == 0.0) ? 0.0 : _4403);
            precise float _4412 = xe_var_registers[11].zwyx.z * xe_uniform_float_constants.float_constants[21].xxxx.z;
            precise float _4418 = _4409 + ((spvNMin(abs(xe_var_registers[11].zwyx.z), abs(xe_uniform_float_constants.float_constants[21].xxxx.z)) == 0.0) ? 0.0 : _4412);
            precise float _4421 = xe_var_registers[11].zwyx.w * xe_uniform_float_constants.float_constants[21].xxxx.w;
            precise float _4427 = _4418 + ((spvNMin(abs(xe_var_registers[11].zwyx.w), abs(xe_uniform_float_constants.float_constants[21].xxxx.w)) == 0.0) ? 0.0 : _4421);
            xe_var_previous_scalar = xe_var_registers[7].y;
            vec4 _4432 = xe_var_registers[2];
            _4432.w = _4427;
            xe_var_registers[2] = _4432;
            precise float _4440 = xe_uniform_float_constants.float_constants[21].x + xe_var_registers[2].w;
            vec4 _4442 = xe_var_registers[8];
            float _4444 = xe_var_previous_scalar;
            precise float _4445 = _4442.z * _4444;
            float _4450 = (spvNMin(abs(_4442.z), abs(_4444)) == 0.0) ? 0.0 : _4445;
            xe_var_previous_scalar = _4450;
            vec4 _4452 = xe_var_registers[2];
            _4452.w = _4440;
            xe_var_registers[2] = _4452;
            vec4 _4455 = xe_var_registers[7];
            _4455.y = _4450;
            xe_var_registers[7] = _4455;
            precise vec3 _4465 = xe_var_registers[16].xyz * xe_var_registers[8].xxx;
            precise vec3 _4472 = mix(_4465, vec3(0.0), equal(spvNMin(abs(xe_var_registers[16].xyz), abs(xe_var_registers[8].xxx)), vec3(0.0))) + xe_var_registers[2].xzy;
            xe_var_registers[2] = vec4(_4472.x, _4472.y, _4472.z, xe_var_registers[2].w);
            precise vec3 _4484 = xe_var_registers[15].xzy * xe_var_registers[11].xxx;
            precise vec3 _4491 = mix(_4484, vec3(0.0), equal(spvNMin(abs(xe_var_registers[15].xzy), abs(xe_var_registers[11].xxx)), vec3(0.0))) + xe_var_registers[2].xzy;
            xe_var_registers[2] = vec4(_4491.x, _4491.y, _4491.z, xe_var_registers[2].w);
            precise vec4 _4501 = xe_var_registers[2].xzyw + xe_var_registers[14].xzyw;
            xe_var_previous_scalar = xe_var_registers[7].z;
            xe_var_registers[2] = _4501;
            precise float _4512 = xe_var_registers[2].w + xe_var_registers[8].x;
            vec4 _4514 = xe_var_registers[8];
            float _4516 = xe_var_previous_scalar;
            precise float _4517 = _4514.z * _4516;
            float _4522 = (spvNMin(abs(_4514.z), abs(_4516)) == 0.0) ? 0.0 : _4517;
            xe_var_previous_scalar = _4522;
            vec4 _4524 = xe_var_registers[2];
            _4524.w = _4512;
            xe_var_registers[2] = _4524;
            vec4 _4527 = xe_var_registers[7];
            _4527.z = _4522;
            xe_var_registers[7] = _4527;
            precise vec3 _4537 = xe_var_registers[13].xzy * xe_var_registers[11].www;
            precise vec3 _4544 = mix(_4537, vec3(0.0), equal(spvNMin(abs(xe_var_registers[13].xzy), abs(xe_var_registers[11].www)), vec3(0.0))) + xe_var_registers[2].xzy;
            xe_var_registers[2] = vec4(_4544.x, _4544.y, _4544.z, xe_var_registers[2].w);
            precise vec3 _4556 = xe_var_registers[12].xyz * xe_var_registers[11].zzz;
            precise vec3 _4563 = mix(_4556, vec3(0.0), equal(spvNMin(abs(xe_var_registers[12].xyz), abs(xe_var_registers[11].zzz)), vec3(0.0))) + xe_var_registers[2].xzy;
            xe_var_registers[2] = vec4(_4563.x, _4563.y, _4563.z, xe_var_registers[2].w);
            precise vec3 _4575 = xe_var_registers[10].xzy * xe_var_registers[8].yyy;
            precise vec3 _4582 = mix(_4575, vec3(0.0), equal(spvNMin(abs(xe_var_registers[10].xzy), abs(xe_var_registers[8].yyy)), vec3(0.0))) + xe_var_registers[2].xzy;
            xe_var_registers[2] = vec4(_4582.x, _4582.y, _4582.z, xe_var_registers[2].w);
            precise vec3 _4594 = xe_var_registers[9].xyz * xe_var_registers[8].www;
            precise vec3 _4601 = mix(_4594, vec3(0.0), equal(spvNMin(abs(xe_var_registers[9].xyz), abs(xe_var_registers[8].www)), vec3(0.0))) + xe_var_registers[2].xzy;
            xe_var_registers[2] = vec4(_4601.x, _4601.y, _4601.z, xe_var_registers[2].w);
            precise vec4 _4611 = xe_var_registers[2].wxzy + xe_var_registers[7].wxyz;
            precise float _4615 = xe_var_registers[6].z * xe_var_registers[6].z;
            xe_var_previous_scalar = _4615;
            xe_var_registers[2] = _4611;
            vec4 _4618 = xe_var_registers[6];
            _4618.z = _4615;
            xe_var_registers[6] = _4618;
            precise vec3 _4628 = xe_var_registers[6].xyz * xe_var_registers[3].yyy;
            precise vec3 _4635 = mix(_4628, vec3(0.0), equal(spvNMin(abs(xe_var_registers[6].xyz), abs(xe_var_registers[3].yyy)), vec3(0.0))) + xe_var_registers[2].ywz;
            xe_var_registers[2] = vec4(xe_var_registers[2].x, _4635.x, _4635.y, _4635.z);
            precise float _4645 = xe_var_registers[2].x + xe_var_registers[3].x;
            vec4 _4647 = xe_var_registers[2];
            _4647.x = _4645;
            xe_var_registers[2] = _4647;
            precise vec3 _4655 = xe_var_registers[5].xzy * xe_var_registers[5].xzy;
            precise float _4659 = 1.0 / xe_var_registers[2].x;
            xe_var_previous_scalar = _4659;
            xe_var_registers[5] = vec4(_4655.x, _4655.y, _4655.z, xe_var_registers[5].w);
            vec4 _4664 = xe_var_registers[2];
            _4664.x = _4659;
            xe_var_registers[2] = _4664;
            precise vec3 _4674 = xe_var_registers[5].xzy * xe_var_registers[3].www;
            precise vec3 _4681 = mix(_4674, vec3(0.0), equal(spvNMin(abs(xe_var_registers[5].xzy), abs(xe_var_registers[3].www)), vec3(0.0))) + xe_var_registers[2].ywz;
            xe_var_registers[2] = vec4(xe_var_registers[2].x, _4681.x, _4681.y, _4681.z);
            precise vec3 _4693 = xe_var_registers[4].xyz * xe_var_registers[3].zzz;
            precise vec3 _4700 = mix(_4693, vec3(0.0), equal(spvNMin(abs(xe_var_registers[4].xyz), abs(xe_var_registers[3].zzz)), vec3(0.0))) + xe_var_registers[2].ywz;
            xe_var_registers[2] = vec4(xe_var_registers[2].x, _4700.x, _4700.y, _4700.z);
            precise vec3 _4710 = xe_var_registers[2].ywz * xe_var_registers[2].xxx;
            vec3 _4715 = mix(_4710, vec3(0.0), equal(spvNMin(abs(xe_var_registers[2].ywz), abs(xe_var_registers[2].xxx)), vec3(0.0)));
            xe_var_registers[2] = vec4(_4715.x, xe_var_registers[2].y, _4715.y, _4715.z);
        }
        bool _4741 = (xe_uniform_system_constants.textures_resolution_scaled & 4u) != 0u;
        precise float _4742 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _4744 = (_4741 ? _4742 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[3].z, int(0u), int(13u)) + 1u);
        precise float _4745 = xe_var_registers[0].zw.x + _4744;
        precise float _4746 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _4748 = (_4741 ? _4746 : 0.00146484375) / float(bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[3].z, int(13u), int(13u)) + 1u);
        precise float _4749 = xe_var_registers[0].zw.y + _4748;
        uint _4752 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(16u), int(2u));
        bool _4753 = _4752 == 1u;
        uint _4755 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(18u), int(2u));
        bool _4756 = _4755 == 1u;
        uint _4760 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].x, int(20u), int(2u));
        bool _4761 = _4760 == 1u;
        precise float _4770 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[4].x), int(12u), int(10u))) * 0.03125;
        float _4771 = exp2(_4770);
        vec2 _4772 = vec2(_4745, _4749);
        precise vec2 _4775 = dFdxCoarse(_4772) * _4771;
        precise vec2 _4776 = dFdyCoarse(_4772) * _4771;
        vec3 _4777 = vec3(_4745, _4749, 0.0);
        vec4 _4782;
        SPIRV_CROSS_BRANCH
        if (!((_4753 && _4756) && _4761))
        {
            _4782 = textureGrad(sampler2DArray(xe_texture2_2d_u, xe_sampler2_fff), _4777, _4775, _4776);
        }
        else
        {
            _4782 = vec4(0.0);
        }
        vec4 _4787;
        SPIRV_CROSS_BRANCH
        if ((_4753 || _4756) || _4761)
        {
            _4787 = textureGrad(sampler2DArray(xe_texture2_2d_s, xe_sampler2_fff), _4777, _4775, _4776);
        }
        else
        {
            _4787 = vec4(0.0);
        }
        float _4813;
        SPIRV_CROSS_BRANCH
        switch (_4752)
        {
            case 1u:
            {
                _4813 = _4787.x;
                break;
            }
            case 2u:
            {
                precise float _4794 = _4782.x * 2.0;
                precise float _4795 = _4794 + (-1.0);
                _4813 = _4795;
                break;
            }
            case 3u:
            {
                float _4796 = spvNClamp(_4782.x, 0.0, 1.0);
                bool _4797 = _4796 >= 0.752941191196441650390625;
                bool _4800 = _4796 >= 0.2509804069995880126953125;
                bool _4803 = _4796 >= 0.3764705955982208251953125;
                float _4804 = _4803 ? (_4797 ? 0.0078125 : 0.00390625) : (_4800 ? 0.001953125 : 0.0009765625);
                precise float _4806 = _4796 * 261120.0;
                precise float _4807 = _4806 * _4804;
                precise float _4808 = _4807 + (_4803 ? (_4797 ? (-1024.0) : (-256.0)) : (_4800 ? (-64.0) : 0.0));
                precise float _4809 = _4808 * _4804;
                precise float _4811 = _4808 + trunc(_4809);
                precise float _4812 = _4811 * 0.000977517105638980865478515625;
                _4813 = _4812;
                break;
            }
            default:
            {
                _4813 = _4782.x;
                break;
            }
        }
        float _4839;
        SPIRV_CROSS_BRANCH
        switch (_4755)
        {
            case 1u:
            {
                _4839 = _4787.y;
                break;
            }
            case 2u:
            {
                precise float _4820 = _4782.y * 2.0;
                precise float _4821 = _4820 + (-1.0);
                _4839 = _4821;
                break;
            }
            case 3u:
            {
                float _4822 = spvNClamp(_4782.y, 0.0, 1.0);
                bool _4823 = _4822 >= 0.752941191196441650390625;
                bool _4826 = _4822 >= 0.2509804069995880126953125;
                bool _4829 = _4822 >= 0.3764705955982208251953125;
                float _4830 = _4829 ? (_4823 ? 0.0078125 : 0.00390625) : (_4826 ? 0.001953125 : 0.0009765625);
                precise float _4832 = _4822 * 261120.0;
                precise float _4833 = _4832 * _4830;
                precise float _4834 = _4833 + (_4829 ? (_4823 ? (-1024.0) : (-256.0)) : (_4826 ? (-64.0) : 0.0));
                precise float _4835 = _4834 * _4830;
                precise float _4837 = _4834 + trunc(_4835);
                precise float _4838 = _4837 * 0.000977517105638980865478515625;
                _4839 = _4838;
                break;
            }
            default:
            {
                _4839 = _4782.y;
                break;
            }
        }
        float _4865;
        SPIRV_CROSS_BRANCH
        switch (_4760)
        {
            case 1u:
            {
                _4865 = _4787.z;
                break;
            }
            case 2u:
            {
                precise float _4846 = _4782.z * 2.0;
                precise float _4847 = _4846 + (-1.0);
                _4865 = _4847;
                break;
            }
            case 3u:
            {
                float _4848 = spvNClamp(_4782.z, 0.0, 1.0);
                bool _4849 = _4848 >= 0.752941191196441650390625;
                bool _4852 = _4848 >= 0.2509804069995880126953125;
                bool _4855 = _4848 >= 0.3764705955982208251953125;
                float _4856 = _4855 ? (_4849 ? 0.0078125 : 0.00390625) : (_4852 ? 0.001953125 : 0.0009765625);
                precise float _4858 = _4848 * 261120.0;
                precise float _4859 = _4858 * _4856;
                precise float _4860 = _4859 + (_4855 ? (_4849 ? (-1024.0) : (-256.0)) : (_4852 ? (-64.0) : 0.0));
                precise float _4861 = _4860 * _4856;
                precise float _4863 = _4860 + trunc(_4861);
                precise float _4864 = _4863 * 0.000977517105638980865478515625;
                _4865 = _4864;
                break;
            }
            default:
            {
                _4865 = _4782.z;
                break;
            }
        }
        float _4873 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[3].y), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[3].w), int(13u), int(6u)));
        precise float _4874 = _4813 * _4873;
        precise float _4875 = _4839 * _4873;
        precise float _4876 = _4865 * _4873;
        vec3 _4877 = vec3(_4874, _4875, _4876);
        xe_var_registers[0] = vec4(xe_var_registers[0].x, _4877.x, _4877.y, _4877.z);
        float _4884 = exp2(xe_var_registers[1].w);
        xe_var_previous_scalar = _4884;
        vec4 _4886 = xe_var_registers[0];
        _4886.x = _4884;
        xe_var_registers[0] = _4886;
        precise vec3 _4896 = xe_var_registers[0].yzw * xe_var_registers[0].yzw;
        precise vec3 _4898 = _4896 + xe_var_registers[2].xzw;
        xe_var_registers[1] = vec4(_4898.x, _4898.y, xe_var_registers[1].z, _4898.z);
        precise float _4908 = xe_uniform_float_constants.float_constants[19].y * xe_var_registers[0].x;
        float _4913 = (spvNMin(abs(xe_uniform_float_constants.float_constants[19].y), abs(xe_var_registers[0].x)) == 0.0) ? 0.0 : _4908;
        xe_var_previous_scalar = _4913;
        vec4 _4915 = xe_var_registers[2];
        _4915.w = _4913;
        xe_var_registers[2] = _4915;
        precise vec3 _4925 = xe_var_registers[2].www * xe_var_registers[1].xyw;
        precise vec3 _4932 = mix(_4925, vec3(0.0), equal(spvNMin(abs(xe_var_registers[2].www), abs(xe_var_registers[1].xyw)), vec3(0.0))) + xe_uniform_float_constants.float_constants[19].zzz;
        xe_var_registers[2] = vec4(_4932.x, _4932.y, _4932.z, xe_var_registers[2].w);
        precise vec3 _4942 = xe_var_registers[1].xyw * xe_var_registers[0].xxx;
        vec3 _4947 = mix(_4942, vec3(0.0), equal(spvNMin(abs(xe_var_registers[1].xyw), abs(xe_var_registers[0].xxx)), vec3(0.0)));
        precise float _4951 = 1.0 / xe_var_registers[1].z;
        xe_var_previous_scalar = _4951;
        xe_var_registers[0] = vec4(_4947.x, _4947.y, _4947.z, xe_var_registers[0].w);
        vec4 _4956 = xe_var_registers[0];
        _4956.w = _4951;
        xe_var_registers[0] = _4956;
        precise vec3 _4966 = xe_var_registers[2].www * xe_var_registers[1].xyw;
        precise vec3 _4973 = mix(_4966, vec3(0.0), equal(spvNMin(abs(xe_var_registers[2].www), abs(xe_var_registers[1].xyw)), vec3(0.0))) + xe_uniform_float_constants.float_constants[20].xxx;
        xe_var_registers[1] = vec4(_4973.x, _4973.y, _4973.z, xe_var_registers[1].w);
        precise vec3 _4985 = xe_var_registers[0].xyz * xe_var_registers[1].xyz;
        precise vec3 _4992 = mix(_4985, vec3(0.0), equal(spvNMin(abs(xe_var_registers[0].xyz), abs(xe_var_registers[1].xyz)), vec3(0.0))) + xe_uniform_float_constants.float_constants[20].zzz;
        xe_var_registers[1] = vec4(_4992.x, _4992.y, _4992.z, xe_var_registers[1].w);
        precise vec3 _5004 = xe_var_registers[0].xyz * xe_var_registers[2].xyz;
        precise vec3 _5011 = mix(_5004, vec3(0.0), equal(spvNMin(abs(xe_var_registers[0].xyz), abs(xe_var_registers[2].xyz)), vec3(0.0))) + xe_uniform_float_constants.float_constants[20].yyy;
        xe_var_registers[0] = vec4(_5011.x, _5011.y, _5011.z, xe_var_registers[0].w);
        precise float _5018 = 1.0 / xe_var_registers[0].x;
        xe_var_previous_scalar = _5018;
        vec4 _5020 = xe_var_registers[0];
        _5020.x = _5018;
        xe_var_registers[0] = _5020;
        precise float _5025 = 1.0 / xe_var_registers[0].y;
        xe_var_previous_scalar = _5025;
        vec4 _5027 = xe_var_registers[0];
        _5027.y = _5025;
        xe_var_registers[0] = _5027;
        precise float _5035 = xe_var_registers[0].w * xe_uniform_float_constants.float_constants[2].x;
        precise float _5044 = 1.0 / xe_var_registers[0].z;
        xe_var_previous_scalar = _5044;
        vec4 _5046 = xe_var_registers[0];
        _5046.w = (spvNMin(abs(xe_var_registers[0].w), abs(xe_uniform_float_constants.float_constants[2].x)) == 0.0) ? 0.0 : _5035;
        xe_var_registers[0] = _5046;
        vec4 _5049 = xe_var_registers[0];
        _5049.z = _5044;
        xe_var_registers[0] = _5049;
        precise vec3 _5059 = xe_var_registers[1].xyz * xe_var_registers[0].xyz;
        precise vec3 _5067 = mix(_5059, vec3(0.0), equal(spvNMin(abs(xe_var_registers[1].xyz), abs(xe_var_registers[0].xyz)), vec3(0.0))) + (-xe_uniform_float_constants.float_constants[20].www);
        xe_var_registers[0] = vec4(_5067.x, _5067.y, _5067.z, xe_var_registers[0].w);
        precise vec3 _5079 = xe_var_registers[0].www * xe_var_registers[0].xyz;
        precise vec3 _5086 = mix(_5079, vec3(0.0), equal(spvNMin(abs(xe_var_registers[0].www), abs(xe_var_registers[0].xyz)), vec3(0.0))) + xe_uniform_float_constants.float_constants[3].xxx;
        xe_var_registers[0] = vec4(_5086.x, _5086.y, _5086.z, xe_var_registers[0].w);
        bool _5106 = bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].w, int(9u), int(2u)) == 2u;
        float _5125 = float((_5106 ? bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].x, int(22u), int(10u)) : bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].x, int(26u), int(6u))) + 1u);
        bool _5136 = (xe_uniform_system_constants.textures_resolution_scaled & 128u) != 0u;
        precise float _5137 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _5139 = (_5136 ? _5137 : 0.00146484375) / float((_5106 ? bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].x, int(0u), int(11u)) : bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].x, int(0u), int(13u))) + 1u);
        precise float _5140 = xe_var_registers[0].xyz.x + _5139;
        precise float _5141 = 0.00146484375 * 0.3333333432674407958984375;
        precise float _5143 = (_5136 ? _5141 : 0.00146484375) / float((_5106 ? bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].x, int(11u), int(11u)) : bitfieldExtract(xe_uniform_fetch_constants.fetch_constants[11].x, int(13u), int(13u))) + 1u);
        precise float _5144 = xe_var_registers[0].xyz.y + _5143;
        float _5152;
        SPIRV_CROSS_BRANCH
        if (_5106)
        {
            precise float _5148 = 0.00146484375 / _5125;
            precise float _5149 = xe_var_registers[0].xyz.z + _5148;
            _5152 = _5149;
        }
        else
        {
            precise float _5150 = xe_var_registers[0].xyz.z * _5125;
            precise float _5151 = _5150 + 0.00146484375;
            _5152 = _5151;
        }
        uint _5156 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(24u), int(2u));
        bool _5157 = _5156 == 1u;
        uint _5158 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(26u), int(2u));
        bool _5159 = _5158 == 1u;
        uint _5163 = bitfieldExtract(xe_uniform_system_constants.texture_swizzled_signs[0].y, int(28u), int(2u));
        bool _5164 = _5163 == 1u;
        bool _5166 = (_5157 || _5159) || _5164;
        bool _5167 = !((_5157 && _5159) && _5164);
        precise float _5173 = float(bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[11].z), int(12u), int(10u))) * 0.03125;
        float _5174 = exp2(_5173);
        vec3 _5175 = vec3(_5140, _5144, _5152);
        precise vec3 _5178 = dFdxCoarse(_5175) * _5174;
        precise vec3 _5179 = dFdyCoarse(_5175) * _5174;
        vec4 _5245;
        vec4 _5246;
        SPIRV_CROSS_BRANCH
        if (_5106)
        {
            vec3 _5182 = vec3(_5140, _5144, _5152);
            vec4 _5188;
            SPIRV_CROSS_BRANCH
            if (_5167)
            {
                _5188 = textureGrad(sampler3D(xe_texture7_3d_u, xe_sampler7_fff), _5182, _5178, _5179);
            }
            else
            {
                _5188 = vec4(0.0);
            }
            vec4 _5193;
            SPIRV_CROSS_BRANCH
            if (_5166)
            {
                _5193 = textureGrad(sampler3D(xe_texture7_3d_s, xe_sampler7_fff), _5182, _5178, _5179);
            }
            else
            {
                _5193 = vec4(0.0);
            }
            _5245 = _5188;
            _5246 = _5193;
        }
        else
        {
            precise float _5200 = spvNMax(_5178.z, _5179.z) * _5125;
            bool _5206 = (_5200 < 1.0) ? ((xe_uniform_fetch_constants.fetch_constants[11].z & 2u) != 0u) : ((xe_uniform_fetch_constants.fetch_constants[11].z & 1u) != 0u);
            precise float _5208 = _5152 - 0.5;
            float _5209 = _5206 ? _5208 : _5152;
            float _5210 = floor(_5209);
            vec3 _5211 = vec3(_5140, _5144, _5210);
            vec4 _5216;
            SPIRV_CROSS_BRANCH
            if (_5167)
            {
                _5216 = textureGrad(sampler2DArray(xe_texture7_2d_u, xe_sampler7_fff), _5211, _5178.xy, _5179.xy);
            }
            else
            {
                _5216 = vec4(0.0);
            }
            vec4 _5221;
            SPIRV_CROSS_BRANCH
            if (_5166)
            {
                _5221 = textureGrad(sampler2DArray(xe_texture7_2d_s, xe_sampler7_fff), _5211, _5178.xy, _5179.xy);
            }
            else
            {
                _5221 = vec4(0.0);
            }
            vec4 _5243;
            vec4 _5244;
            SPIRV_CROSS_BRANCH
            if (_5206)
            {
                vec3 _5225 = vec3(_5140, _5144, _5210 + 1.0);
                float _5226 = fract(_5209);
                vec4 _5234;
                SPIRV_CROSS_BRANCH
                if (_5167)
                {
                    vec4 _5230 = textureGrad(sampler2DArray(xe_texture7_2d_u, xe_sampler7_fff), _5225, _5178.xy, _5179.xy);
                    precise vec4 _5231 = _5230 - _5216;
                    precise vec4 _5232 = _5231 * _5226;
                    precise vec4 _5233 = _5230 + _5232;
                    _5234 = _5233;
                }
                else
                {
                    _5234 = vec4(0.0);
                }
                vec4 _5242;
                SPIRV_CROSS_BRANCH
                if (_5166)
                {
                    vec4 _5238 = textureGrad(sampler2DArray(xe_texture7_2d_s, xe_sampler7_fff), _5225, _5178.xy, _5179.xy);
                    precise vec4 _5239 = _5238 - _5221;
                    precise vec4 _5240 = _5239 * _5226;
                    precise vec4 _5241 = _5238 + _5240;
                    _5242 = _5241;
                }
                else
                {
                    _5242 = vec4(0.0);
                }
                _5243 = _5234;
                _5244 = _5242;
            }
            else
            {
                _5243 = _5216;
                _5244 = _5221;
            }
            _5245 = _5243;
            _5246 = _5244;
        }
        float _5272;
        SPIRV_CROSS_BRANCH
        switch (_5156)
        {
            case 1u:
            {
                _5272 = _5246.x;
                break;
            }
            case 2u:
            {
                precise float _5253 = _5245.x * 2.0;
                precise float _5254 = _5253 + (-1.0);
                _5272 = _5254;
                break;
            }
            case 3u:
            {
                float _5255 = spvNClamp(_5245.x, 0.0, 1.0);
                bool _5256 = _5255 >= 0.752941191196441650390625;
                bool _5259 = _5255 >= 0.2509804069995880126953125;
                bool _5262 = _5255 >= 0.3764705955982208251953125;
                float _5263 = _5262 ? (_5256 ? 0.0078125 : 0.00390625) : (_5259 ? 0.001953125 : 0.0009765625);
                precise float _5265 = _5255 * 261120.0;
                precise float _5266 = _5265 * _5263;
                precise float _5267 = _5266 + (_5262 ? (_5256 ? (-1024.0) : (-256.0)) : (_5259 ? (-64.0) : 0.0));
                precise float _5268 = _5267 * _5263;
                precise float _5270 = _5267 + trunc(_5268);
                precise float _5271 = _5270 * 0.000977517105638980865478515625;
                _5272 = _5271;
                break;
            }
            default:
            {
                _5272 = _5245.x;
                break;
            }
        }
        float _5298;
        SPIRV_CROSS_BRANCH
        switch (_5158)
        {
            case 1u:
            {
                _5298 = _5246.y;
                break;
            }
            case 2u:
            {
                precise float _5279 = _5245.y * 2.0;
                precise float _5280 = _5279 + (-1.0);
                _5298 = _5280;
                break;
            }
            case 3u:
            {
                float _5281 = spvNClamp(_5245.y, 0.0, 1.0);
                bool _5282 = _5281 >= 0.752941191196441650390625;
                bool _5285 = _5281 >= 0.2509804069995880126953125;
                bool _5288 = _5281 >= 0.3764705955982208251953125;
                float _5289 = _5288 ? (_5282 ? 0.0078125 : 0.00390625) : (_5285 ? 0.001953125 : 0.0009765625);
                precise float _5291 = _5281 * 261120.0;
                precise float _5292 = _5291 * _5289;
                precise float _5293 = _5292 + (_5288 ? (_5282 ? (-1024.0) : (-256.0)) : (_5285 ? (-64.0) : 0.0));
                precise float _5294 = _5293 * _5289;
                precise float _5296 = _5293 + trunc(_5294);
                precise float _5297 = _5296 * 0.000977517105638980865478515625;
                _5298 = _5297;
                break;
            }
            default:
            {
                _5298 = _5245.y;
                break;
            }
        }
        float _5324;
        SPIRV_CROSS_BRANCH
        switch (_5163)
        {
            case 1u:
            {
                _5324 = _5246.z;
                break;
            }
            case 2u:
            {
                precise float _5305 = _5245.z * 2.0;
                precise float _5306 = _5305 + (-1.0);
                _5324 = _5306;
                break;
            }
            case 3u:
            {
                float _5307 = spvNClamp(_5245.z, 0.0, 1.0);
                bool _5308 = _5307 >= 0.752941191196441650390625;
                bool _5311 = _5307 >= 0.2509804069995880126953125;
                bool _5314 = _5307 >= 0.3764705955982208251953125;
                float _5315 = _5314 ? (_5308 ? 0.0078125 : 0.00390625) : (_5311 ? 0.001953125 : 0.0009765625);
                precise float _5317 = _5307 * 261120.0;
                precise float _5318 = _5317 * _5315;
                precise float _5319 = _5318 + (_5314 ? (_5308 ? (-1024.0) : (-256.0)) : (_5311 ? (-64.0) : 0.0));
                precise float _5320 = _5319 * _5315;
                precise float _5322 = _5319 + trunc(_5320);
                precise float _5323 = _5322 * 0.000977517105638980865478515625;
                _5324 = _5323;
                break;
            }
            default:
            {
                _5324 = _5245.z;
                break;
            }
        }
        float _5332 = ldexp(uintBitsToFloat(xe_uniform_fetch_constants.fetch_constants[10].w), bitfieldExtract(int(xe_uniform_fetch_constants.fetch_constants[11].y), int(13u), int(6u)));
        precise float _5333 = _5272 * _5332;
        precise float _5334 = _5298 * _5332;
        precise float _5335 = _5324 * _5332;
        vec3 _5336 = vec3(_5333, _5334, _5335);
        xe_var_registers[1] = vec4(_5336.x, _5336.y, _5336.z, vec2(0.0, 1.0).y);
        precise float _5347 = xe_uniform_float_constants.float_constants[6].zxyw.x * xe_var_registers[1].zxyw.x;
        precise float _5355 = xe_uniform_float_constants.float_constants[6].zxyw.y * xe_var_registers[1].zxyw.y;
        precise float _5361 = ((spvNMin(abs(xe_uniform_float_constants.float_constants[6].zxyw.x), abs(xe_var_registers[1].zxyw.x)) == 0.0) ? 0.0 : _5347) + ((spvNMin(abs(xe_uniform_float_constants.float_constants[6].zxyw.y), abs(xe_var_registers[1].zxyw.y)) == 0.0) ? 0.0 : _5355);
        precise float _5364 = xe_uniform_float_constants.float_constants[6].zxyw.z * xe_var_registers[1].zxyw.z;
        precise float _5370 = _5361 + ((spvNMin(abs(xe_uniform_float_constants.float_constants[6].zxyw.z), abs(xe_var_registers[1].zxyw.z)) == 0.0) ? 0.0 : _5364);
        precise float _5373 = xe_uniform_float_constants.float_constants[6].zxyw.w * xe_var_registers[1].zxyw.w;
        precise float _5379 = _5370 + ((spvNMin(abs(xe_uniform_float_constants.float_constants[6].zxyw.w), abs(xe_var_registers[1].zxyw.w)) == 0.0) ? 0.0 : _5373);
        vec4 _5382 = xe_var_registers[0];
        _5382.x = spvNClamp(_5379, 0.0, 1.0);
        xe_var_registers[0] = _5382;
        precise float _5392 = xe_uniform_float_constants.float_constants[5].zxyw.x * xe_var_registers[1].zxyw.x;
        precise float _5400 = xe_uniform_float_constants.float_constants[5].zxyw.y * xe_var_registers[1].zxyw.y;
        precise float _5406 = ((spvNMin(abs(xe_uniform_float_constants.float_constants[5].zxyw.x), abs(xe_var_registers[1].zxyw.x)) == 0.0) ? 0.0 : _5392) + ((spvNMin(abs(xe_uniform_float_constants.float_constants[5].zxyw.y), abs(xe_var_registers[1].zxyw.y)) == 0.0) ? 0.0 : _5400);
        precise float _5409 = xe_uniform_float_constants.float_constants[5].zxyw.z * xe_var_registers[1].zxyw.z;
        precise float _5415 = _5406 + ((spvNMin(abs(xe_uniform_float_constants.float_constants[5].zxyw.z), abs(xe_var_registers[1].zxyw.z)) == 0.0) ? 0.0 : _5409);
        precise float _5418 = xe_uniform_float_constants.float_constants[5].zxyw.w * xe_var_registers[1].zxyw.w;
        precise float _5424 = _5415 + ((spvNMin(abs(xe_uniform_float_constants.float_constants[5].zxyw.w), abs(xe_var_registers[1].zxyw.w)) == 0.0) ? 0.0 : _5418);
        vec4 _5427 = xe_var_registers[0];
        _5427.y = spvNClamp(_5424, 0.0, 1.0);
        xe_var_registers[0] = _5427;
        precise float _5437 = xe_uniform_float_constants.float_constants[4].zxyw.x * xe_var_registers[1].zxyw.x;
        precise float _5445 = xe_uniform_float_constants.float_constants[4].zxyw.y * xe_var_registers[1].zxyw.y;
        precise float _5451 = ((spvNMin(abs(xe_uniform_float_constants.float_constants[4].zxyw.x), abs(xe_var_registers[1].zxyw.x)) == 0.0) ? 0.0 : _5437) + ((spvNMin(abs(xe_uniform_float_constants.float_constants[4].zxyw.y), abs(xe_var_registers[1].zxyw.y)) == 0.0) ? 0.0 : _5445);
        precise float _5454 = xe_uniform_float_constants.float_constants[4].zxyw.z * xe_var_registers[1].zxyw.z;
        precise float _5460 = _5451 + ((spvNMin(abs(xe_uniform_float_constants.float_constants[4].zxyw.z), abs(xe_var_registers[1].zxyw.z)) == 0.0) ? 0.0 : _5454);
        precise float _5463 = xe_uniform_float_constants.float_constants[4].zxyw.w * xe_var_registers[1].zxyw.w;
        precise float _5469 = _5460 + ((spvNMin(abs(xe_uniform_float_constants.float_constants[4].zxyw.w), abs(xe_var_registers[1].zxyw.w)) == 0.0) ? 0.0 : _5463);
        vec4 _5472 = xe_var_registers[0];
        _5472.z = spvNClamp(_5469, 0.0, 1.0);
        xe_var_registers[0] = _5472;
        float _5477 = sqrt(xe_var_registers[0].z);
        xe_var_previous_scalar = _5477;
        xe_out_fragment_data_0 = vec4(xe_out_fragment_data_0.x, vec2(0.0, 1.0).x, vec2(0.0, 1.0).x, vec2(0.0, 1.0).y);
        vec4 _5480 = xe_out_fragment_data_0;
        _5480.x = _5477;
        xe_out_fragment_data_0 = _5480;
        float _5485 = sqrt(xe_var_registers[0].y);
        xe_var_previous_scalar = _5485;
        vec4 _5486 = xe_out_fragment_data_0;
        _5486.y = _5485;
        xe_out_fragment_data_0 = _5486;
        float _5491 = sqrt(xe_var_registers[0].x);
        xe_var_previous_scalar = _5491;
        vec4 _5492 = xe_out_fragment_data_0;
        _5492.z = _5491;
        xe_out_fragment_data_0 = _5492;
        break;
    }
    precise vec4 _5499 = xe_out_fragment_data_0 * xe_uniform_system_constants.color_exp_bias.x;
    vec3 _5540;
    SPIRV_CROSS_BRANCH
    if ((xe_uniform_system_constants.flags & 524288u) != 0u)
    {
        vec3 _5506 = spvNClamp(_5499.xyz, vec3(0.0), vec3(1.0));
        bvec3 _5509 = greaterThanEqual(_5506, vec3(0.500488758087158203125));
        bvec3 _5521 = greaterThanEqual(_5506, vec3(0.062561094760894775390625));
        bvec3 _5532 = greaterThanEqual(_5506, vec3(0.12512218952178955078125));
        precise vec3 _5536 = _5506 * mix(mix(vec3(1023.0), vec3(511.5), _5521), mix(vec3(255.75), vec3(127.875), _5509), _5532);
        precise vec3 _5538 = trunc(_5536) * 0.0039215688593685626983642578125;
        precise vec3 _5539 = _5538 + mix(mix(vec3(0.0), vec3(0.12549020349979400634765625), _5521), mix(vec3(0.2509804069995880126953125), vec3(0.501960813999176025390625), _5509), _5532);
        _5540 = _5539;
    }
    else
    {
        _5540 = _5499.xyz;
    }
    xe_out_fragment_data_0 = vec4(_5540.x, _5540.y, _5540.z, _5499.w);
    if (fm4_injection.hdr_output != 0.0)
    {
        // Vanilla code in the encoding's SDR range; RenoDRT mode applies the user's exposure and
        // saturation in the game's linear (code squared) domain, as the race composite grades.
        vec3 vanilla_linear = xe_out_fragment_data_0.xyz * xe_out_fragment_data_0.xyz;
        if (fm4_injection.tone_map_type != 0.0)
        {
            vanilla_linear *= fm4_injection.exposure;
            float luminance = dot(vanilla_linear, vec3(0.2126, 0.7152, 0.0722));
            vanilla_linear = max(vec3(0.0), mix(vec3(luminance), vanilla_linear, fm4_injection.saturation));
        }
        xe_out_fragment_data_0 = vec4(EncodeFm4Scene(vanilla_linear), 0.3333333432674407958984375);
    }
}
