#ifndef SRC_GAMES_NFSMW_SHARED_H_
#define SRC_GAMES_NFSMW_SHARED_H_

// Only RenoDX's own swapchain proxy pipeline reads this. The game's shaders are patched in place (spirv_patch.hpp)
// and take no injected constants.
struct ShaderInjectData {
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float tone_map_type;

  float gamma_correction;
  float tone_map_exposure;
  float tone_map_highlights;
  float tone_map_shadows;

  float tone_map_contrast;
  float tone_map_saturation;
  float tone_map_blowout;
  float output_hdr;
};

#ifndef __cplusplus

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

#endif  // SRC_GAMES_NFSMW_SHARED_H_
