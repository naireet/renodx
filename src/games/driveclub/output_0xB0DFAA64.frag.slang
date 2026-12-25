// Recomp HDR10 output pass (host hdr_output.frag). Vanilla inverse-tonemaps the finished SDR
// frame; here the frame already holds the linear HDR scene and UI (upgraded to float, 1.0 = the
// recomp's paper white), so this only applies a 2.2 gamma correction (the composite pre-compensates
// it and applies the user's setting), scales to paper white and encodes Rec.2020 PQ for the
// recomp's HDR10 swapchain. Host pass layouts use push descriptors and get no RenoDX injection,
// so the recomp's own Params are used. Its peak is ignored: the composite already rolls highlights
// off to the RenoDX peak.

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
  color = renodx::color::correct::GammaSafe(color, false, 2.2f);
  color = renodx::color::bt2020::from::BT709(color * params.paper_nits);
  return float4(renodx::color::pq::EncodeSafe(color, 1.f), 1.f);
}
