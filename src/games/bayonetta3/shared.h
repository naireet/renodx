#ifndef SRC_GAMES_BAYONETTA3_SHARED_H_
#define SRC_GAMES_BAYONETTA3_SHARED_H_

// Shader injection rides on Vulkan push constants. B3-Express's guest pipeline layouts push 32 bytes to every
// graphics stage (viewport/depth at 0, alpha test and sprite flip at 16); the add-on widens that range and pushes
// this struct at offset 32 after each guest push (addon.cpp OnPushConstants). The replaced guest stages read it
// through include/injection_members.glsl, which mirrors this order. RenoDX's own swapchain proxy pipeline has no
// other push constants and reads it from 0.
struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;

  float gamma_correction;
  float swap_chain_output_preset;
  float output_hdr;
  float debug_mode;

  float color_grade_exposure;
  float color_grade_highlights;
  float color_grade_shadows;
  float color_grade_contrast;

  float color_grade_saturation;
  float color_grade_highlight_saturation;
  float color_grade_blowout;
  float color_grade_flare;
};

#ifndef __cplusplus

// The window image holds the game's display codes (the tonemap's sRGB encode, HDR above 1.0, with the
// HUD blended over them). The proxy decodes them as an SDR display would and scales to UI brightness.
#define RENODX_PEAK_WHITE_NITS \
  (shader_injection.output_hdr != 0.f ? shader_injection.peak_white_nits : shader_injection.diffuse_white_nits)
#define RENODX_DIFFUSE_WHITE_NITS          shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS         shader_injection.graphics_white_nits
#define RENODX_SWAP_CHAIN_OUTPUT_PRESET    shader_injection.swap_chain_output_preset
#define RENODX_SWAP_CHAIN_DECODING         (shader_injection.gamma_correction != 0.f ? 2.f : 1.f)
#define RENODX_SWAP_CHAIN_GAMMA_CORRECTION 0.f

#ifdef __SLANG__
struct PushData {
  ShaderInjectData shader_injection;
};

[[vk::push_constant]]
PushData push_data;
#define shader_injection push_data.shader_injection
#endif

#include "../../shaders/renodx.hlsl"

#endif  // __cplusplus

#endif  // SRC_GAMES_BAYONETTA3_SHARED_H_
