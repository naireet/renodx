#ifndef SRC_GAMES_KILLZONE2_SHARED_H_
#define SRC_GAMES_KILLZONE2_SHARED_H_

// Shader injection rides on Vulkan push constants. Every K2XPC engine pipeline shares one layout
// whose fragment push constant range is 64 bytes (gpu/vk.cpp, UtilPush for helper passes), so
// replacements of translated RSX programs define PUSH_CONSTANTS_OFFSET 64 before including this
// file. The swap chain proxy runs in RenoDX's own layout at offset 0. NVIDIA allows 256 bytes in
// total: keep this struct small.
#ifndef PUSH_CONSTANTS_OFFSET
#define PUSH_CONSTANTS_OFFSET 0
#endif

// Tone Mapper setting 2. RenoDX's own types end at 3 (RenoDRT).
#define TONE_MAP_TYPE_PSYCHOV 4.f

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

  float gamma_correction;
  float custom_overbright;
  float debug_mode;
};

#ifndef __cplusplus

#define RENODX_PEAK_WHITE_NITS               shader_injection.peak_white_nits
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
#define RENODX_GAMMA_CORRECTION              shader_injection.gamma_correction
#define CUSTOM_OVERBRIGHT                    shader_injection.custom_overbright
#define DEBUG_MODE                           shader_injection.debug_mode

// The game draws display-encoded (gamma) colour into its 8-bit front buffer, the HUD blends over
// it in that encoding, and K2XPC blits the result into the swap chain. Replaced passes keep that
// gamma intermediate (scaled so UI white stays 1.0); the proxy decodes it and encodes PQ.
#define RENODX_SWAP_CHAIN_OUTPUT_PRESET SWAP_CHAIN_OUTPUT_PRESET_HDR10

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

#endif  // SRC_GAMES_KILLZONE2_SHARED_H_
