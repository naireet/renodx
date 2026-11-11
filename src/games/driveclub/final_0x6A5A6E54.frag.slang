// Final scene composite: depth-of-field/motion-blur blend, lens bloom, exposure and the 32^3
// grading LUT that doubles as the game's tonemapper, written into the sRGB display target.
// Interface mirrors the recompiled guest shader (bindings, AuxData push block, per-vertex
// barycentric attribute), so the replacement drops into the recomp's pipeline unchanged.

#define PUSH_CONSTANTS_OFFSET 128
#define PUSH_CONSTANTS_PREFIX                                   \
  float4 xy_offset_scale;                                       \
  uint4 ud_regs[4];                                             \
  uint4 buf_offsets0;                                           \
  uint4 buf_offsets1;                                           \
  uint2 buf_offsets2;                                           \
  uint motion_param;                                            \
  uint scene_size;
#include "./shared.h"

[[vk::binding(0, 0)]]
StructuredBuffer<uint> guest_constants;
[[vk::binding(1, 0)]]
Texture2D<float4> blur_texture;
[[vk::binding(2, 0)]]
Texture2D<float4> scene_texture;
[[vk::binding(3, 0)]]
Texture2D<float4> bloom_texture;
[[vk::binding(4, 0)]]
Texture3D<float4> lut_texture;
[[vk::binding(5, 0)]]
SamplerState linear_sampler;
[[vk::binding(6, 0)]]
SamplerState scene_sampler;

float3 SampleLUT(float3 color) {
  return lut_texture.Sample(linear_sampler, color * 0.96875f + 0.015625f).rgb;
}

float4 main(nointerpolation float4 attr0: TEXCOORD0, float3 barycentrics: SV_Barycentrics) : SV_Target {
  float4 v0 = GetAttributeAtVertex(attr0, 0);
  float4 v1 = GetAttributeAtVertex(attr0, 1);
  float4 v2 = GetAttributeAtVertex(attr0, 2);
  float2 uv = v0.xy + (v1.xy - v0.xy) * barycentrics.y + (v2.xy - v0.xy) * barycentrics.z;

  uint constants_offset = (push_data.buf_offsets0.x & 0xFFu) >> 2u;
  float4 bloom_transform = asfloat(uint4(
      guest_constants[44u + constants_offset],
      guest_constants[45u + constants_offset],
      guest_constants[46u + constants_offset],
      guest_constants[47u + constants_offset]));
  float exposure = asfloat(guest_constants[146u + constants_offset]);
  float lut_strength = asfloat(guest_constants[0u + constants_offset]);

  float4 blur = blur_texture.Sample(linear_sampler, uv);
  float4 scene = scene_texture.Sample(scene_sampler, uv);
  float3 bloom = bloom_texture.SampleLevel(linear_sampler, uv * bloom_transform.zw + bloom_transform.xy, 0).rgb;

  float3 composite = lerp(scene.rgb, blur.rgb, blur.a);
  float3 untonemapped = exposure * composite + bloom * CUSTOM_BLOOM;

  float3 color;
  [branch]
  if (RENODX_TONE_MAP_TYPE == 0.f) {
    // Vanilla: the LUT is sampled with clamp-to-edge addressing and the UNORM target clamps.
    color = saturate(lerp(untonemapped, SampleLUT(untonemapped), lut_strength));
  } else {
    [branch]
    if (CUSTOM_HIGHLIGHT_BOOST > 0.f) {
      // Opt-in: the sky shader caps near 1.0, so lift near-white smoothly into HDR range.
      float max_channel = renodx::math::Max(untonemapped);
      untonemapped *= 1.f + CUSTOM_HIGHLIGHT_BOOST * smoothstep(0.8f, 1.2f, max_channel);
    }

    // The LUT only covers [0, 1]. Compress the max channel into it, grade, then undo the
    // compression so highlights keep the LUT's hue and contrast without its hard clip.
    float lut_scale = lerp(1.f, renodx::tonemap::neutwo::ComputeMaxChannelScale(untonemapped), CUSTOM_LUT_SCALING);
    float3 lut_input = untonemapped * lut_scale;
    float3 graded = lerp(lut_input, SampleLUT(lut_input), lut_strength * RENODX_COLOR_GRADE_STRENGTH) / lut_scale;

    renodx::color::grade::Config grade_config = renodx::color::grade::config::Create();
    grade_config.exposure = RENODX_TONE_MAP_EXPOSURE;
    grade_config.highlights = RENODX_TONE_MAP_HIGHLIGHTS;
    grade_config.shadows = RENODX_TONE_MAP_SHADOWS;
    grade_config.contrast = RENODX_TONE_MAP_CONTRAST;
    grade_config.flare = 0.10f * pow(RENODX_TONE_MAP_FLARE, 10.f);
    grade_config.saturation = RENODX_TONE_MAP_SATURATION;
    grade_config.dechroma = RENODX_TONE_MAP_BLOWOUT;
    grade_config.blowout = -1.f * (RENODX_TONE_MAP_HIGHLIGHT_SATURATION - 1.f);
    color = renodx::color::grade::config::ApplyUserColorGrading(graded, grade_config);

    // SDR output keeps the scene within UI white: the HDR10 container then shows an SDR picture.
    float peak_nits = (CUSTOM_OUTPUT_SDR != 0.f) ? RENODX_GRAPHICS_WHITE_NITS : RENODX_PEAK_WHITE_NITS;
    float peak_ratio = peak_nits / RENODX_DIFFUSE_WHITE_NITS;
    [branch]
    if (RENODX_GAMMA_CORRECTION != 0.f) {
      peak_ratio = renodx::color::correct::Gamma(peak_ratio, true, RENODX_GAMMA_CORRECTION == 1.f ? 2.2f : 2.4f);
    }
    color = renodx::tonemap::neutwo::MaxChannel(max(0, color), peak_ratio);
  }

  color = renodx::draw::RenderIntermediatePass(color);

  // The guest target is a BGRA surface viewed as RGBA: the game writes channels reversed.
  return float4(color.bgr, scene.a);
}
