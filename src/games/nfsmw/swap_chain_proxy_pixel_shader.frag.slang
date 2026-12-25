#include "./shared.h"

[[vk::binding(0, 0)]]
Texture2D t0 : register(t0);
[[vk::binding(1, 0)]]
SamplerState s0 : register(s0);

// The game has no tone mapper: its picture is display codes that used to stop at 1.0 (SDR white) and now run past it.
// Everything up to SDR white is kept as the game shows it; only the light above it is rolled off to the display peak.
float4 main(float4 vpos: SV_POSITION, float2 uv: TEXCOORD0)
    : SV_TARGET {
  float3 codes = max(0, t0.Sample(s0, uv).rgb);

  if (shader_injection.tone_map_type == 0.f) {
    codes = min(codes, 1.f);
  }

  float3 color = (shader_injection.gamma_correction != 0.f
                      ? renodx::color::gamma::DecodeSafe(codes, 2.2f)
                      : renodx::color::srgb::DecodeSafe(codes));

  if (shader_injection.tone_map_type != 0.f) {
    color = renodx::color::grade::UserColorGrading(
        color,
        shader_injection.tone_map_exposure,
        shader_injection.tone_map_highlights,
        shader_injection.tone_map_shadows,
        shader_injection.tone_map_contrast,
        shader_injection.tone_map_saturation,
        0.f,
        0.f);
    // Flare deepens the darkest light only by luminance, so black areas keep their colour.
    if (shader_injection.tone_map_flare != 0.f) {
      float y_normalized = max(renodx::color::y::from::BT709(color), 0.f) / 0.18f;
      color *= pow(y_normalized, shader_injection.tone_map_flare / max(y_normalized, 0.0001f));
    }
    color = max(0, renodx::color::bt2020::from::BT709(color));

    float peak = (shader_injection.output_hdr != 0.f
                      ? max(1.f, shader_injection.peak_white_nits / shader_injection.diffuse_white_nits)
                      : 1.f);
    float headroom = max(peak - 1.f, 0.0001f);
    float3 above = max(color - 1.f, 0.f);
    float3 per_channel = min(color, 1.f) + headroom * (1.f - exp(-above / headroom));

    float brightest = max(color.r, max(color.g, color.b));
    float rolled = min(brightest, 1.f) + headroom * (1.f - exp(-max(brightest - 1.f, 0.f) / headroom));
    float3 hue_kept = color * (rolled / max(brightest, 0.0001f));

    color = min(lerp(hue_kept, per_channel, shader_injection.tone_map_blowout), peak);
  } else {
    color = max(0, renodx::color::bt2020::from::BT709(color));
  }

  return float4(renodx::color::pq::EncodeSafe(color, shader_injection.diffuse_white_nits), 1.f);
}
