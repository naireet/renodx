// Scene copy into the buffer that feeds DLSS/TAA and the final composite. The recompiled guest
// shader clamps every channel to [0, 1] (the console target was UNORM), flattening skies, sun and
// speculars at 1.0 before the composite ever sees them. Vanilla keeps the clamp; otherwise only
// negatives and the float16 range are clamped so highlights reach the RenoDX tonemapper.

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
Texture2D<float4> source_texture;
[[vk::binding(1, 0)]]
SamplerState source_sampler;

float4 main(nointerpolation float4 attr0: TEXCOORD0, float3 barycentrics: SV_Barycentrics) : SV_Target {
  float4 v0 = GetAttributeAtVertex(attr0, 0);
  float4 v1 = GetAttributeAtVertex(attr0, 1);
  float4 v2 = GetAttributeAtVertex(attr0, 2);
  float2 uv = v0.xy + (v1.xy - v0.xy) * barycentrics.y + (v2.xy - v0.xy) * barycentrics.z;

  float4 color = source_texture.Sample(source_sampler, uv);
  float3 rgb = (RENODX_TONE_MAP_TYPE == 0.f) ? saturate(color.rgb) : color.rgb;
  rgb = select(rgb > 0.f, min(rgb, 65024.f), 0.f);

  // The guest target is a BGRA surface viewed as RGBA: the game writes channels reversed.
  return float4(rgb.bgr, saturate(color.a));
}
