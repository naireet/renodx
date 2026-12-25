// Scene copy that fed DLSS/TAA and the composites in 0.4.2. The game clamps every channel to [0, 1] (the
// console target was UNORM), flattening skies, sun and speculars before the composite sees them. Vanilla
// keeps the clamp; otherwise only negatives and the float16 range are clamped.
// Named by guest shader ID (see addon.cpp). Not seen in 0.5.1 so far.

#include "./guest_push_constants.hlsli"
#include "./shared.h"

[[vk::binding(0, 0)]]
Texture2D<float4> source_texture;
[[vk::binding(1, 0)]]
SamplerState source_sampler;

float4 main([[vk::location(0)]] float4 attr: TEXCOORD0) : SV_Target {
  float4 color = source_texture.Sample(source_sampler, attr.xy);
  float3 rgb = (RENODX_TONE_MAP_TYPE == 0.f) ? saturate(color.rgb) : color.rgb;
  rgb = select(rgb > 0.f, min(rgb, 65024.f), 0.f);

  // The guest target is a BGRA surface viewed as RGBA: the game writes channels reversed.
  return float4(rgb.bgr, saturate(color.a));
}
