#ifndef SRC_GAMES_DRIVECLUB_COMPOSITE_HLSLI_
#define SRC_GAMES_DRIVECLUB_COMPOSITE_HLSLI_

#include "./shared.h"

// Tail shared by the game's final composites: exposure * scene + bloom goes through the 32^3
// grading LUT that doubles as the game's tonemapper. Returns the colour for the display target.
float3 ToneMapComposite(float3 untonemapped, float lut_strength, Texture3D<float4> lut_texture, SamplerState lut_sampler) {
  float3 color;
  [branch]
  if (RENODX_TONE_MAP_TYPE == 0.f) {
    // Vanilla: the LUT is sampled with clamp-to-edge addressing and the UNORM target clamps.
    float3 lut = lut_texture.Sample(lut_sampler, untonemapped * 0.96875f + 0.015625f).rgb;
    color = saturate(lerp(untonemapped, lut, lut_strength));
  } else {
    [branch]
    if (CUSTOM_HIGHLIGHT_BOOST > 0.f) {
      // Opt-in: the game exposes skies just under 1.0, so lift near-white smoothly into HDR range.
      float max_channel = renodx::math::Max(untonemapped);
      untonemapped *= 1.f + CUSTOM_HIGHLIGHT_BOOST * smoothstep(0.8f, 1.2f, max_channel);
    }

    // The LUT only covers [0, 1]. Compress the max channel into it, grade, then undo the
    // compression so highlights keep the LUT's hue and contrast without its hard clip.
    float lut_scale = lerp(1.f, renodx::tonemap::neutwo::ComputeMaxChannelScale(untonemapped), CUSTOM_LUT_SCALING);
    float3 lut_input = untonemapped * lut_scale;
    float3 lut = lut_texture.Sample(lut_sampler, lut_input * 0.96875f + 0.015625f).rgb;
    float3 graded = lerp(lut_input, lut, lut_strength * RENODX_COLOR_GRADE_STRENGTH) / lut_scale;

    renodx::color::grade::Config grade_config = renodx::color::grade::config::Create();
    grade_config.exposure = RENODX_TONE_MAP_EXPOSURE;
    grade_config.highlights = RENODX_TONE_MAP_HIGHLIGHTS;
    grade_config.shadows = RENODX_TONE_MAP_SHADOWS;
    grade_config.contrast = RENODX_TONE_MAP_CONTRAST;
    grade_config.flare = 0.10f * pow(RENODX_TONE_MAP_FLARE, 10.f);
    grade_config.saturation = RENODX_TONE_MAP_SATURATION;
    grade_config.dechroma = RENODX_TONE_MAP_BLOWOUT;
    grade_config.blowout = -1.f * (RENODX_TONE_MAP_HIGHLIGHT_SATURATION - 1.f);
    color = renodx::color::grade::config::ApplyUserColorGrading(graded, grade_config);

    [branch]
    if (CUSTOM_WHITE_BALANCE_TEMPERATURE != 0.f || CUSTOM_WHITE_BALANCE_TINT != 0.f) {
      // White balance: move D65 along the daylight locus (±60 mired, positive = warmer) and the
      // green/magenta axis, then Bradford-adapt so D65 neutrals land on that white.
      const float d65_mired = 1e6f / 6504.f;
      float kelvin = 1e6f / (d65_mired + CUSTOM_WHITE_BALANCE_TEMPERATURE * 60.f);
      float3 inv = float3(1e3f / kelvin, 1e6f / (kelvin * kelvin), 1e9f / (kelvin * kelvin * kelvin));
      float locus_x = (kelvin <= 7000.f)
                          ? dot(inv, float3(0.09911f, 2.9678f, -4.6070f)) + 0.244063f
                          : dot(inv, float3(0.24748f, 1.9018f, -2.0064f)) + 0.237040f;
      float locus_y = -3.f * locus_x * locus_x + 2.87f * locus_x - 0.275f;
      // Locus at 6504 K, so the neutral setting is exactly D65.
      const float2 locus_d65 = float2(0.312714f, 0.329119f);
      float2 white_xy = renodx::color::WHITE_POINT_D65 + float2(locus_x, locus_y) - locus_d65;
      white_xy.y -= CUSTOM_WHITE_BALANCE_TINT * 0.02f;

      float3 lms_d65 = mul(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT,
                           renodx::color::xyz::from::xyY(float3(renodx::color::WHITE_POINT_D65, 1.f)));
      float3 lms_white = mul(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT,
                             renodx::color::xyz::from::xyY(float3(white_xy, 1.f)));
      float3 lms = mul(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT, mul(renodx::color::BT709_TO_XYZ_MAT, color));
      lms *= lms_white / lms_d65;
      color = mul(renodx::color::XYZ_TO_BT709_MAT,
                  mul(renodx::math::Invert3x3(renodx::color::XYZ_D65_TO_BRADFORD_LMS_MAT), lms));
    }

    // SDR output keeps the scene within the recomp's paper white: the HDR10 container then shows
    // an SDR picture.
    float peak_nits = (CUSTOM_OUTPUT_SDR != 0.f) ? CUSTOM_OUTPUT_PAPER : RENODX_PEAK_WHITE_NITS;
    float peak_ratio = peak_nits / RENODX_DIFFUSE_WHITE_NITS;
    [branch]
    if (RENODX_GAMMA_CORRECTION != 0.f) {
      peak_ratio = renodx::color::correct::Gamma(peak_ratio, true, RENODX_GAMMA_CORRECTION == 1.f ? 2.2f : 2.4f);
    }
    color = renodx::tonemap::neutwo::MaxChannel(max(0, color), peak_ratio);
  }

  return renodx::draw::RenderIntermediatePass(color);
}

#endif  // SRC_GAMES_DRIVECLUB_COMPOSITE_HLSLI_
