#ifndef SRC_GAMES_FM4_ENCODING_HLSLI_
#define SRC_GAMES_FM4_ENCODING_HLSLI_

// The recomp carries the frame from the game's composite to the presenter through 10-bit UNORM
// surfaces and guest memory (resolves, DLSS, the swap texture, the guest output), so no float format
// survives. The composites (composite_tail.frag.vk.glsl, keep in sync) store the scene in that range: the
// game's own gamma 2.0 code unchanged up to FM4_CODE_KNEE, then log2 steps up to FM4_LINEAR_MAX times
// SDR white. Codes below the knee stay vanilla, so translucent HUD and the guest's gamma ramp work as
// in the original.
static const float FM4_CODE_KNEE = 0.8f;
static const float FM4_LINEAR_KNEE = FM4_CODE_KNEE * FM4_CODE_KNEE;
static const float FM4_LINEAR_MAX = 16.f;

// Returns the square of the game's code: 1.0 is the game's SDR white.
float3 DecodeFm4Scene(float3 code) {
  code = saturate(code);
  float3 highlights = FM4_LINEAR_KNEE
                      * exp2((code - FM4_CODE_KNEE) / (1.f - FM4_CODE_KNEE) * log2(FM4_LINEAR_MAX / FM4_LINEAR_KNEE));
  return select(code <= FM4_CODE_KNEE, code * code, highlights);
}

#endif  // SRC_GAMES_FM4_ENCODING_HLSLI_