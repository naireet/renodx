// The presenter's HDR output pass (ShiftGlue ui/shaders/hdr_output.ps.glsl), which shows the SDR
// stand-in (guest output plus host UI, upgraded to RGBA16F so it keeps the 10-bit codes) on the
// scRGB or HDR10 swapchain. Vanilla expands SDR white with an inverse tone map. Here the scene
// pixels hold the composite's HDR encoding (encoding.hlsli) and are decoded to their nits, and
// the HUD and host UI (the stand-in's alpha) stay SDR at UI brightness. No calibration patterns or
// compare split.

#define PUSH_CONSTANTS_OFFSET 64
#define PUSH_CONSTANTS_PREFIX     \
  float4 rectangle;               \
  float paper_white_scale;        \
  float highlight_scale;          \
  float knee;                     \
  float knee_range_inv;           \
  float gamma;                    \
  float max_channel_weight;       \
  float compare_x;                \
  uint pattern;                   \
  float pattern_value;            \
  uint output_flags;              \
  float2 size;
#include "./shared.h"

static const uint kOutputPq = 1u;
static const uint kRotation90 = 1u;
static const uint kRotation270 = 2u;

[[vk::binding(0, 0)]]
Texture2D<float4> stand_in;

float4 main(float4 frag_coord: SV_Position) : SV_Target {
  int2 size = int2(push_data.size);
  int2 pixel = int2(frag_coord.xy);
  uint rotation = (push_data.output_flags >> 1u) & 3u;
  if (rotation == kRotation90) {
    pixel = int2(pixel.y, size.y - 1 - pixel.x);
  } else if (rotation == kRotation270) {
    pixel = int2(size.x - 1 - pixel.y, pixel.x);
  }
  float4 sdr = stand_in.Load(int3(pixel, 0));
  float ui = saturate(sdr.a);

  // Without injected settings (should the pass get none) fall back to the recomp's paper white.
  bool injected = CUSTOM_INJECTION_VALID == 1.f;
  float ui_nits = injected ? RENODX_GRAPHICS_WHITE_NITS : push_data.paper_white_scale * 80.f;
  float game_nits = injected ? RENODX_DIFFUSE_WHITE_NITS : ui_nits;

  float3 scene = pow(DecodeFm4Scene(sdr.rgb), FM4_DISPLAY_GAMMA_RATIO) * game_nits;
  float3 graphics = pow(saturate(sdr.rgb), 2.2f) * ui_nits;
  float3 nits = lerp(scene, graphics, ui);

  if ((push_data.output_flags & kOutputPq) == 0u) {
    return float4(nits / 80.f, 1.f);
  }
  float3 pq = renodx::color::pq::EncodeSafe(renodx::color::bt2020::from::BT709(nits), 1.f);
  return float4(pq, 1.f);
}
