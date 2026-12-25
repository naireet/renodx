// The presenter's HDR output pass (SDK patch 0091, ui/shaders/hdr_output.ps.glsl): the SDR stand-in
// (guest output plus host UI, upgraded to RGBA16F so it keeps the 10-bit codes) to the scRGB
// swapchain. Vanilla expands SDR white with an inverse tone map. Here scene pixels are decoded from
// the composites' encoding, graded and rolled off to the peak; the HUD and host UI (the stand-in's
// alpha) stay SDR at UI brightness. No calibration patterns or compare split.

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
  float pad0;                     \
  float2 size;
#include "./shared.h"

// The game's gamma 2.0 code as an SDR display shows it (2.2): display = linear^1.1.
static const float kDisplayGammaRatio = 1.1f;

[[vk::binding(0, 0)]]
Texture2D<float4> stand_in;

// Rolls the largest channel off to the peak, starting at paper white, and keeps the hue.
float3 RollOff(float3 color, float peak) {
  float level = renodx::math::Max(color);
  float start = min(1.f, peak * 0.5f);
  if (level <= start) return color;
  float range = max(peak - start, 0.001f);
  return color * ((start + range * (1.f - exp(-(level - start) / range))) / level);
}

float4 main(float4 frag_coord: SV_Position) : SV_Target {
  float4 color = stand_in.Load(int3(int2(frag_coord.xy), 0));
  float ui = saturate(color.a);

  // Without injected settings (should the pass get none) fall back to the recomp's paper white.
  bool injected = shader_injection.injection_valid == 1.f;
  float ui_nits = injected ? shader_injection.graphics_white_nits : push_data.paper_white_scale * 80.f;
  float game_nits = injected ? shader_injection.diffuse_white_nits : ui_nits;

  float3 scene = pow(DecodeFh1Scene(color.rgb), kDisplayGammaRatio);
  if (injected && shader_injection.tone_map_type != 0.f) {
    renodx::color::grade::Config config = renodx::color::grade::config::Create();
    config.exposure = shader_injection.tone_map_exposure;
    config.highlights = shader_injection.tone_map_highlights;
    config.shadows = shader_injection.tone_map_shadows;
    config.contrast = shader_injection.tone_map_contrast;
    config.flare = 0.10f * pow(shader_injection.tone_map_flare, 10.f);  // RenoDRT's slider response
    config.saturation = shader_injection.tone_map_saturation;
    config.dechroma = shader_injection.tone_map_blowout;
    config.blowout = -1.f * (shader_injection.tone_map_highlight_saturation - 1.f);
    config.hue_correction_strength = 0.f;
    scene = max(0.f, renodx::color::grade::config::ApplyUserColorGrading(scene, config));
    scene = RollOff(scene, shader_injection.peak_white_nits / game_nits);
  } else {
    scene = min(scene, 1.f);
  }

  float3 graphics = pow(saturate(color.rgb), 2.2f);
  return float4(lerp(scene * game_nits, graphics * ui_nits, ui) / 80.f, 1.f);
}
