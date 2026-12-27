// Replaces the recomp's HDR10 output pass (output_0xB0DFAA64) while DLSS Frame Generation is on: the frame is
// already PQ encoded by present_encoded, so only its level changes. See frame_generation.hlsli.

#include "./frame_generation.hlsli"

struct HdrParams {
  float paper_nits;
  float peak_nits;
  float has_hudless;
  float knee;
  float has_scene;
};

[[vk::push_constant]]
HdrParams params;

[[vk::binding(0, 0)]]
Sampler2D frame_texture;

float4 main([[vk::location(0)]] float2 uv: TEXCOORD0) : SV_Target {
  float3 nits = renodx::color::pq::DecodeSafe(frame_texture.Sample(uv).rgb, 1.f);
  return float4(renodx::color::pq::EncodeSafe(nits * (params.paper_nits / ENCODED_PAPER_NITS), 1.f), 1.f);
}
