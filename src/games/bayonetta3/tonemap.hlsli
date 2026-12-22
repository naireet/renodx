#ifndef SRC_GAMES_BAYONETTA3_TONEMAP_HLSLI_
#define SRC_GAMES_BAYONETTA3_TONEMAP_HLSLI_

#include "./shared.h"

// Tail shared by the game's four tonemap stages (B3-Express nvn_res.c post_stage; Witch Time
// nvn_vk_m4.c stage_fx). Vanilla puts each scene channel through a toe, a straight part and an
// exponential shoulder that ends at SDR white, multiplies grain and vignette, clamps to [0, 1],
// encodes sRGB and, in three of the four, samples a grading LUT. The game's RGBA8 target then
// carries sRGB codes that the HUD is blended over and the window shows as they are.
//
// untonemapped: linear scene going into the curve, with grain and vignette applied.
// neutral_sdr:  linear vanilla curve output, with grain and vignette, before the clamp and LUT.
// vanilla_srgb: the stage's own final output (sRGB codes, LUT included).
// Returns the colour for the upgraded target, in RenoDX's intermediate encoding.
float3 Bayo3ToneMap(float3 untonemapped, float3 neutral_sdr, float3 vanilla_srgb) {
  [branch]
  if (CUSTOM_DEBUG_MODE == 1.f) return float3(1.f, 0.f, 0.f);

  // The upgraded target no longer clamps, so Vanilla clamps as the RGBA8 target did.
  float3 graded_sdr = renodx::color::srgb::Decode(saturate(vanilla_srgb));

  float3 color;
  [branch]
  if (RENODX_TONE_MAP_TYPE == 0.f) {
    color = graded_sdr;
  } else {
    color = renodx::draw::ToneMapPass(untonemapped, graded_sdr, saturate(neutral_sdr));
  }
  return renodx::draw::RenderIntermediatePass(color);
}

#endif  // SRC_GAMES_BAYONETTA3_TONEMAP_HLSLI_
