#ifndef SRC_GAMES_FM4_SHARED_H_
#define SRC_GAMES_FM4_SHARED_H_

// Shader injection rides on Vulkan push constants. The recomp's guest pipelines have none, so the
// composites' injection starts at 0 (composite_tail.frag.vk.glsl mirrors the offsets it reads). The
// presenter's HDR output pass already uses bytes 0-63 (vertex rectangle and HdrOutputConstants), so its
// replacement defines PUSH_CONSTANTS_OFFSET 64. Together that is 128 bytes, all that every Vulkan driver
// is guaranteed to take: reuse a field rather than add one.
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

  float highlight_range;
  float hdr_output;
  float tone_map_warmth;
  float road_reflection;  // Read by the edited road surface shaders (utils/xenos_spirv.hpp).
};

#ifndef __cplusplus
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