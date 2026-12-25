#ifndef SRC_GAMES_DRIVECLUB_GUEST_PUSH_CONSTANTS_HLSLI_
#define SRC_GAMES_DRIVECLUB_GUEST_PUSH_CONSTANTS_HLSLI_

// The recomp's guest push constants (Shader::PushData). The shaders declare 128 bytes, but the pipeline
// layout has reserved 144 since 0.5.1 (VR members), and RenoDX appends its constants after the layout's range.
#define PUSH_CONSTANTS_OFFSET 144
#define PUSH_CONSTANTS_PREFIX                                   \
  float4 xy_offset_scale;                                       \
  uint4 ud_regs[4];                                             \
  uint4 buf_offsets0;                                           \
  uint4 buf_offsets1;                                           \
  uint2 buf_offsets2;                                           \
  uint motion_param;                                            \
  uint scene_size;

#endif  // SRC_GAMES_DRIVECLUB_GUEST_PUSH_CONSTANTS_HLSLI_
