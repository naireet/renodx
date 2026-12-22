#ifndef SRC_GAMES_BAYONETTA3_SHARED_H_
#define SRC_GAMES_BAYONETTA3_SHARED_H_

// Shader injection rides on Vulkan push constants. B3-Express's guest pipeline layouts already push
// 32 bytes to every graphics stage (viewport/depth at 0, alpha test and sprite flip at 16), so the
// replaced guest shaders define PUSH_CONSTANTS_OFFSET 32 before including this file. RenoDX's own
// swapchain proxy pipeline has no other push constants and uses 0.
#ifndef PUSH_CONSTANTS_OFFSET
#define PUSH_CONSTANTS_OFFSET 0
#endif

struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;

  float tone_map_exposure;
  float tone_map_highlights;
  float tone_map_shadows;
  float tone_map_contrast;

  float tone_map_saturation;
  float tone_map_highlight_saturation;
  float tone_map_blowout;
  float tone_map_flare;

  float scene_grade_strength;
  float gamma_correction;
  float swap_chain_output_preset;
  float output_hdr;
  float debug_mode;
};

#ifndef __cplusplus

#define RENODX_PEAK_WHITE_NITS \
  (shader_injection.output_hdr != 0.f ? shader_injection.peak_white_nits : shader_injection.diffuse_white_nits)
#define RENODX_DIFFUSE_WHITE_NITS            shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS           shader_injection.graphics_white_nits
#define RENODX_TONE_MAP_TYPE                 shader_injection.tone_map_type
#define RENODX_TONE_MAP_EXPOSURE             shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_HIGHLIGHTS           shader_injection.tone_map_highlights
#define RENODX_TONE_MAP_SHADOWS              shader_injection.tone_map_shadows
#define RENODX_TONE_MAP_CONTRAST             shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_SATURATION           shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT              shader_injection.tone_map_blowout
#define RENODX_TONE_MAP_FLARE                shader_injection.tone_map_flare
#define RENODX_COLOR_GRADE_STRENGTH          shader_injection.scene_grade_strength
#define RENODX_GAMMA_CORRECTION              shader_injection.gamma_correction
#define RENODX_SWAP_CHAIN_OUTPUT_PRESET      shader_injection.swap_chain_output_preset
#define RENODX_RENO_DRT_TONE_MAP_METHOD      renodx::tonemap::renodrt::config::tone_map_method::NEUTWO
#define CUSTOM_DEBUG_MODE                    shader_injection.debug_mode

#ifdef __SLANG__
struct PushData {
  [[vk::offset(PUSH_CONSTANTS_OFFSET)]]
  ShaderInjectData shader_injection;
};

[[vk::push_constant]]
PushData push_data;
#define shader_injection push_data.shader_injection
#endif

#include "../../shaders/renodx.hlsl"

#endif  // __cplusplus

#endif  // SRC_GAMES_BAYONETTA3_SHARED_H_
