// Replaces the recomp's present pass (present_0x2F15053C) while DLSS Frame Generation is on: the same picture,
// PQ encoded. See frame_generation.hlsli. The gamma correction is the one of output_0xB0DFAA64.

#include "./frame_generation.hlsli"

[[vk::binding(0, 0)]]
Sampler2D display_texture;

float4 main([[vk::location(0)]] float2 uv: TEXCOORD0) : SV_Target {
  float4 color = display_texture.Sample(uv);
  // The guest buffer was read through a BGRA view; the upgraded float view no longer swizzles.
  float3 linear_color = renodx::color::correct::GammaSafe(color.bgr, false, 2.2f);
  linear_color = renodx::color::bt2020::from::BT709(linear_color * ENCODED_PAPER_NITS);
  return float4(saturate(renodx::color::pq::EncodeSafe(linear_color, 1.f)), color.a);
}
