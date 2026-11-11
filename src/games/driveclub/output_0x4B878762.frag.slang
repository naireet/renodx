// Recomp HDR10 output pass (host hdr_output.frag). Vanilla inverse-tonemaps the finished SDR
// frame; here the frame already holds the linear HDR scene and UI (upgraded to float, 1.0 = UI
// white), so this only applies gamma correction, scales to the recomp's paper white and encodes
// Rec.2020 PQ for its HDR10 swapchain. Host pass layouts use push descriptors and get no RenoDX
// injection, so the recomp's own paper/peak (hdr.ini, launcher hdr_peak) drive the output.

#include "../../shaders/renodx.hlsl"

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
  float3 color = frame_texture.Sample(uv).rgb;
  // Matches RENODX_SWAP_CHAIN_GAMMA_CORRECTION in shared.h: sRGB to 2.2 display emulation.
  color = renodx::color::correct::GammaSafe(color, false, 2.2f);
  color = renodx::color::bt2020::from::BT709(color * params.paper_nits);
  color = min(max(0, color), params.peak_nits);
  return float4(renodx::color::pq::EncodeSafe(color, 1.f), 1.f);
}
