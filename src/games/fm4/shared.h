#ifndef SRC_GAMES_FM4_SHARED_H_
#define SRC_GAMES_FM4_SHARED_H_

// Shader injection rides on Vulkan push constants. The recomp's guest pipelines have none, so the
// composite's injection starts at 0. The presenter's HDR output pass already uses bytes 0-63
// (vertex rectangle and HdrOutputConstants), so its replacement defines PUSH_CONSTANTS_OFFSET 64.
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
  float hdr_output;
  float debug_mode;
  float injection_valid;
};

#ifndef __cplusplus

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
#define CUSTOM_HDR_OUTPUT                    shader_injection.hdr_output
#define CUSTOM_DEBUG_MODE                    shader_injection.debug_mode
#define CUSTOM_INJECTION_VALID               shader_injection.injection_valid

// The composite tone maps in the game's linear domain (its gamma 2.0 code squared), and the HDR
// output pass shows that code as an SDR display does, with gamma 2.2: display = linear^1.1. The
// tone mapper's peak is set in the game's domain accordingly, with no further gamma correction.
#define FM4_DISPLAY_GAMMA_RATIO 1.1f
#define RENODX_PEAK_WHITE_NITS                                                                     \
  (shader_injection.diffuse_white_nits                                                             \
   * pow(shader_injection.peak_white_nits / shader_injection.diffuse_white_nits, 1.f / FM4_DISPLAY_GAMMA_RATIO))
#define RENODX_GAMMA_CORRECTION 0.f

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
#include "./encoding.hlsli"

#endif  // __cplusplus

#endif  // SRC_GAMES_FM4_SHARED_H_
