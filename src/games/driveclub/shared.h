#ifndef SRC_GAMES_DRIVECLUB_SHARED_H_
#define SRC_GAMES_DRIVECLUB_SHARED_H_

// Shader injection rides on Vulkan push constants. Guest pipelines from the recomp's shader
// recompiler already have their own block, so replacements of guest shaders include
// guest_push_constants.hlsli before this file. The recomp's host passes use push
// descriptor layouts that RenoDX does not inject into, so their replacements skip this file.
// The total push constant budget is 256 bytes, so keep this struct small.
#ifndef PUSH_CONSTANTS_OFFSET
#define PUSH_CONSTANTS_OFFSET 0
#endif

struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float tone_map_type;

  float tone_map_exposure;
  float tone_map_highlights;
  float tone_map_shadows;
  float tone_map_contrast;

  float tone_map_saturation;
  float tone_map_highlight_saturation;
  float tone_map_blowout;
  float tone_map_flare;

  float gamma_correction;
  float scene_grade_strength;
  float custom_bloom;
  float custom_lut_scaling;

  float custom_highlight_boost;
  float custom_output_sdr;
  float custom_output_paper;
  float custom_white_balance_temperature;
  float custom_white_balance_tint;
  float custom_compare_rows;
};

// The Tone Mapper setting reaches the shaders times 3 (the settings template's parse): 0, 3 and 6.
#define TONE_MAP_TYPE_PSYCHOV35 6.f

#ifndef __cplusplus

#define RENODX_PEAK_WHITE_NITS               shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS            shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS           shader_injection.custom_output_paper
#define RENODX_TONE_MAP_TYPE                 shader_injection.tone_map_type
#define RENODX_TONE_MAP_EXPOSURE             shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_HIGHLIGHTS           shader_injection.tone_map_highlights
#define RENODX_TONE_MAP_SHADOWS              shader_injection.tone_map_shadows
#define RENODX_TONE_MAP_CONTRAST             shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_SATURATION           shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT              shader_injection.tone_map_blowout
#define RENODX_TONE_MAP_FLARE                shader_injection.tone_map_flare
#define RENODX_GAMMA_CORRECTION              shader_injection.gamma_correction
#define RENODX_COLOR_GRADE_STRENGTH          shader_injection.scene_grade_strength
#define CUSTOM_BLOOM                         shader_injection.custom_bloom
#define CUSTOM_LUT_SCALING                   shader_injection.custom_lut_scaling
#define CUSTOM_HIGHLIGHT_BOOST               shader_injection.custom_highlight_boost
#define CUSTOM_OUTPUT_SDR                    shader_injection.custom_output_sdr
#define CUSTOM_OUTPUT_PAPER                  shader_injection.custom_output_paper
#define CUSTOM_WHITE_BALANCE_TEMPERATURE     shader_injection.custom_white_balance_temperature
#define CUSTOM_WHITE_BALANCE_TINT            shader_injection.custom_white_balance_tint
#define CUSTOM_COMPARE_ROWS                  shader_injection.custom_compare_rows

// The game's final pass writes linear light into an sRGB render target and the UI blends in
// linear over it, so the upgraded intermediate stays linear end to end. 1.0 is the recomp's paper
// white (CUSTOM_OUTPUT_PAPER): its HDR output pass (output_0xB0DFAA64) multiplies by it after a
// fixed 2.2 gamma correction, so the intermediate pass pre-compensates that 2.2 and applies the
// user's gamma correction setting instead.
#define RENODX_INTERMEDIATE_ENCODING       0.f
#define RENODX_INTERMEDIATE_SCALING        (RENODX_DIFFUSE_WHITE_NITS / CUSTOM_OUTPUT_PAPER)
#define RENODX_SWAP_CHAIN_DECODING         0.f
#define RENODX_SWAP_CHAIN_GAMMA_CORRECTION renodx::draw::GAMMA_CORRECTION_GAMMA_2_2

#ifdef __SLANG__
struct PushData {
#ifdef PUSH_CONSTANTS_PREFIX
  PUSH_CONSTANTS_PREFIX
#endif
  [[vk::offset(PUSH_CONSTANTS_OFFSET)]]
  ShaderInjectData shader_injection;
};

[[vk::push_constant]]
PushData push_data;
#define shader_injection push_data.shader_injection
#endif

#include "../../shaders/renodx.hlsl"

#endif  // __cplusplus

#endif  // SRC_GAMES_DRIVECLUB_SHARED_H_
