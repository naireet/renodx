#ifndef SRC_GAMES_BAYONETTA2_SHARED_H_
#define SRC_GAMES_BAYONETTA2_SHARED_H_

// Shader injection rides on Vulkan push constants. B2recomp's guest pipeline layouts already push 16 bytes to
// every graphics stage (alpha test, point size), so the replaced guest shaders read these members from offset 16
// (tonemap/tonemap.glsl mirrors the order). RenoDX's own swapchain proxy pipeline has no other push constants
// and uses 0.
struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;

  float gamma_correction;
  float swap_chain_output_preset;
  float output_hdr;
  float highlights;

  float grade_exposure;
  float grade_highlights;
  float grade_shadows;
  float grade_contrast;

  float grade_saturation;
  float grade_dechroma;
  float grade_flare;
};

#ifndef __cplusplus

// The window image holds the game's display codes (HDR above 1.0, with the HUD blended over them). The proxy
// decodes them as an SDR display would and scales to UI brightness.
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

#endif  // SRC_GAMES_BAYONETTA2_SHARED_H_
