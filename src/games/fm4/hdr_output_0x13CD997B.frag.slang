// The presenter's HDR output pass (ShiftGlue ui/shaders/hdr_output.ps.glsl): the SDR stand-in (guest
// output plus host UI, upgraded to RGBA16F so it keeps the 10-bit codes) to the scRGB or HDR10
// swapchain. Vanilla expands SDR white with an inverse tone map. Here scene pixels are decoded from the
// composites' encoding, graded and rolled off to the peak; the HUD and host UI (the stand-in's alpha)
// stay SDR at UI brightness. No calibration patterns or compare split.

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

// The game's gamma 2.0 code as an SDR display shows it (2.2): display = linear^1.1.
static const float kDisplayGammaRatio = 1.1f;

// Channel gains of the Warmth slider's far end, before they are scaled to keep white's luminance.
static const float3 kWarmWhite = float3(1.0816f, 1.f, 0.876f);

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
  float4 color = stand_in.Load(int3(pixel, 0));

  // Without injected settings (should the pass get none) fall back to the recomp's paper white. The
  // setting's minimum is 48 nits.
  bool injected = shader_injection.diffuse_white_nits > 0.f;
  float ui_nits = injected ? shader_injection.graphics_white_nits : push_data.paper_white_scale * 80.f;
  float game_nits = injected ? shader_injection.diffuse_white_nits : ui_nits;

  float3 scene = pow(DecodeFm4Scene(color.rgb), kDisplayGammaRatio);
  if (injected && shader_injection.tone_map_type != 0.f) {
    if (shader_injection.tone_map_warmth != 0.f) {
      // White moves from D65 to about 6100 K at 0.5 and 5750 K at 1, at the same luminance.
      float3 white = pow(kWarmWhite, shader_injection.tone_map_warmth);
      scene *= white / renodx::color::y::from::BT709(white);
    }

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

    // Roll the largest channel off to the peak from paper white up, keeping the hue.
    float peak = shader_injection.peak_white_nits / game_nits;
    float level = renodx::math::Max(scene);
    float start = min(1.f, peak * 0.5f);
    if (level > start) {
      float range = max(peak - start, 0.001f);
      scene *= (start + range * (1.f - exp(-(level - start) / range))) / level;
    }
  } else {
    scene = min(scene, 1.f);
  }

  float3 graphics = pow(saturate(color.rgb), 2.2f);
  float3 nits = lerp(scene * game_nits, graphics * ui_nits, saturate(color.a));
  if ((push_data.output_flags & kOutputPq) == 0u) {
    return float4(nits / 80.f, 1.f);
  }
  float3 pq = renodx::color::pq::EncodeSafe(renodx::color::bt2020::from::BT709(nits), 1.f);
  return float4(pq, 1.f);
}