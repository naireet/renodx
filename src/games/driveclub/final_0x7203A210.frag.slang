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
#include "./composite.hlsli"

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

float4 main(
    nointerpolation float4 attr0: TEXCOORD0,
    float3 barycentrics: SV_Barycentrics,
    float4 frag_position: SV_Position) : SV_Target {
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
  bool vanilla = UseVanilla(frag_position);
  if (vanilla) composite = saturate(composite);  // The original's scene copy, see scene_copy_0x62234E9D.
  float3 untonemapped = exposure * composite + bloom * (vanilla ? 1.f : CUSTOM_BLOOM);

  float3 color = ToneMapComposite(untonemapped, lut_strength, lut_texture, linear_sampler, vanilla);

  // The guest target is a BGRA surface viewed as RGBA: the game writes channels reversed.
  return float4(color.bgr, scene.a);
}
