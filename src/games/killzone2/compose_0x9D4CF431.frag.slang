// Killzone 2 compose (K2XPC fragment program CE1376EE86C36C11): the engine's last draw before the HUD. Vanilla adds the post
// effects image (premultiplied), lens reflections and film grain over the front buffer with blend ONE / ONE_MINUS_SRC_ALPHA.
// The replaced post FINAL pass (post_hd_0x1ED1E6D0) already blends the front buffer in and passes the picture's overbright
// factor in alpha, so this writes the whole frame (alpha 1) tone mapped for HDR.
#define PUSH_CONSTANTS_OFFSET 64
#include "./shared.h"
#include "../../shaders/tonemap/psychov/test35.hlsl"

[[vk::binding(0, 1)]]
Sampler2D lens_texture;
[[vk::binding(1, 1)]]
Sampler2D frame_texture;
[[vk::binding(2, 1)]]
Sampler2D noise_texture;

// PsychoV-35 on the same base as RenoDRT: up to mid-grey the brightness is RenoDRT's, above it PsychoV's own curve takes over (fully
// from paper white), so switching changes highlights and colour, not the overall brightness.
float3 PsychoVToneMap(float3 untonemapped) {
  if (all(untonemapped <= 0.f)) return 0.f;

  renodx::draw::Config config = renodx::draw::BuildConfig();
  config.tone_map_type = renodx::draw::TONE_MAP_TYPE_RENO_DRT;
  config.tone_map_saturation = 1.f;
  config.tone_map_highlight_saturation = 1.f;
  config.tone_map_blowout = 0.f;
  float base_y = renodx::color::y::from::BT709(renodx::draw::ToneMapPass(untonemapped, config));

  float peak = max(1.f, config.peak_white_nits / config.diffuse_white_nits);
  // RenderIntermediatePass applies the gamma correction after this, so aim at the value it turns into the peak.
  if (config.gamma_correction != 0.f) {
    peak = renodx::color::correct::Gamma(peak, true, config.gamma_correction == 1.f ? 2.2f : 2.4f);
  }

  // Graded around mid-grey as RenoDRT does. Lowered shadows can take near-black below zero, which test35 turns into NaN.
  float3 graded = max(0.f, renodx::color::grade::UserColorGrading(
      untonemapped, config.tone_map_exposure, config.tone_map_highlights, config.tone_map_shadows, 1.f, 1.f, 0.f, 0.f));
  // Contrast 0 would divide by zero. After the saturation: test35's defaults up to the 0.18 anchors, BT.2020 target (1), and
  // automatic compression (0), which keeps paper white closest to the original on a 600-nit peak.
  float3 color = renodx::tonemap::psychov::psychotm_test35(
      graded, peak, 1.f, 1.f, 1.f, max(config.tone_map_contrast, 0.01f), RENODX_TONE_MAP_SATURATION,
      1.f, 100.f, 1.f, 1.f, 0, 1.f, 0.18f, 0.18f, 1.f, 1, 1.f, 0.f);

  float base_ratio = renodx::math::DivideSafe(base_y, renodx::color::y::from::BT709(color), 1.f);
  float psychov_amount = smoothstep(log2(0.18f), 0.f, log2(max(renodx::math::Max(color), 0.18f)));
  return color * lerp(base_ratio, 1.f, psychov_amount);
}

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

  float3 tonemapped = RENODX_TONE_MAP_TYPE == TONE_MAP_TYPE_PSYCHOV ? PsychoVToneMap(untonemapped) : renodx::draw::ToneMapPass(untonemapped);
  return float4(renodx::draw::RenderIntermediatePass(tonemapped), 1.f);
}
