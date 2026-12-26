// Killzone 2 compose (K2XPC fragment program CE1376EE86C36C11): the engine's last draw before the HUD. Vanilla adds the post
// effects image (premultiplied), lens reflections and film grain over the front buffer with blend ONE / ONE_MINUS_SRC_ALPHA.
// The replaced post FINAL pass (post_hd_0x1ED1E6D0) already blends the front buffer in and passes the picture's overbright
// factor in alpha, so this writes the whole frame (alpha 1) tone mapped for HDR.
#define PUSH_CONSTANTS_OFFSET 64
#include "./shared.h"

[[vk::binding(0, 1)]]
Sampler2D lens_texture;
[[vk::binding(1, 1)]]
Sampler2D frame_texture;
[[vk::binding(2, 1)]]
Sampler2D noise_texture;

float4 main(
    [[vk::location(4)]] float4 frame_uv: TEXCOORD0,
    [[vk::location(5)]] float4 lens_uv: TEXCOORD1,
    [[vk::location(6)]] float4 noise_uv: TEXCOORD2) : SV_Target {
  float4 frame = frame_texture.Sample(frame_uv.xy);
  float3 lens = lens_texture.Sample(lens_uv.xy).rgb;
  float grain = noise_texture.Sample(noise_uv.xy).x - 0.5f;
  float grain_strength = lens_texture.Sample(frame_uv.xy).a;

  float3 vanilla = frame.rgb + lens * float3(0.199951171875f, 0.0799560546875f, 0.03997802734375f) + grain * grain_strength;

  if (DEBUG_MODE == 1.f) return float4(1.f, 0.f, 0.f, 1.f);
  if (DEBUG_MODE == 3.f) return float4(frame.a < 1.f ? 1.f : 0.f, saturate(frame.a - 1.f), frame.a >= 1.f ? 0.25f : 0.f, 1.f);
  // Alpha below 1: the post effects ran K2XPC's other path (ORIGINAL post resolution, an unknown graph). The image is then
  // the vanilla premultiplied overlay, so keep the vanilla blend.
  if (frame.a < 1.f) return float4(vanilla, frame.a);
  if (RENODX_TONE_MAP_TYPE == 0.f) return float4(saturate(vanilla), 1.f);

  // How far above white the picture is: the engine keeps it per pixel for its bloom and blur (alpha, 1 + a * 15.9375).
  float overbright = 1.f + max(frame.a - 1.f, 0.f) * CUSTOM_OVERBRIGHT;
  float3 untonemapped = renodx::color::srgb::DecodeSafe(max(vanilla, 0.f)) * overbright;
  if (DEBUG_MODE == 2.f) untonemapped = (overbright - 1.f).xxx;

  float3 tonemapped = renodx::draw::ToneMapPass(untonemapped);
  return float4(renodx::draw::RenderIntermediatePass(tonemapped), 1.f);
}
