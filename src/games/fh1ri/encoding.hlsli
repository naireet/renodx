#ifndef SRC_GAMES_FH1RI_ENCODING_HLSLI_
#define SRC_GAMES_FH1RI_ENCODING_HLSLI_

// The recomp carries the frame from the game's composite to the presenter in 10-bit UNORM (EDRAM,
// DLSS output, resolve, swap texture, guest output), so no float survives. The composites
// (composite_tail.frag.vk.glsl, keep in sync) store the scene in that range: the game's own gamma 2.0
// code unchanged up to FH1_CODE_KNEE, then log2 steps up to FH1_LINEAR_MAX times SDR white. Codes
// below the knee stay vanilla, so translucent HUD and the guest's gamma ramp work as before.
static const float FH1_CODE_KNEE = 0.8f;
static const float FH1_LINEAR_KNEE = FH1_CODE_KNEE * FH1_CODE_KNEE;
static const float FH1_LINEAR_MAX = 12.f;

// Returns the square of the game's code: 1.0 is the game's SDR white.
float3 DecodeFh1Scene(float3 code) {
  code = saturate(code);
  float3 highlights = FH1_LINEAR_KNEE
                      * exp2((code - FH1_CODE_KNEE) / (1.f - FH1_CODE_KNEE) * log2(FH1_LINEAR_MAX / FH1_LINEAR_KNEE));
  return select(code <= FH1_CODE_KNEE, code * code, highlights);
}

float3 EncodeFh1Scene(float3 color) {
  float3 highlights = FH1_CODE_KNEE
                      + (1.f - FH1_CODE_KNEE) * log2(max(color, FH1_LINEAR_KNEE) / FH1_LINEAR_KNEE)
                            / log2(FH1_LINEAR_MAX / FH1_LINEAR_KNEE);
  return saturate(select(color <= FH1_LINEAR_KNEE, sqrt(max(color, 0.f)), highlights));
}
#endif  // SRC_GAMES_FH1RI_ENCODING_HLSLI_
