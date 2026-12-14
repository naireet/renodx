#ifndef SRC_GAMES_FM4_ENCODING_HLSLI_
#define SRC_GAMES_FM4_ENCODING_HLSLI_

// The recomp carries the frame from the game's composite to the presenter through 10-bit UNORM
// surfaces and guest memory (resolves, the swap texture, the guest output), so no float format
// survives. The composite stores the HDR scene in that range instead: the game's own gamma 2.0
// (sqrt) code scaled to FM4_SCENE_CODE_WHITE up to SDR white, and log2 steps above it up to
// 2^FM4_SCENE_LOG2_MAX times SDR white. The presenter's HDR output pass decodes it. Values are
// "vanilla linear": the square of the game's code, 1.0 at the game's SDR white.
static const float FM4_SCENE_CODE_WHITE = 0.8f;
static const float FM4_SCENE_LOG2_MAX = 4.f;

float3 EncodeFm4Scene(float3 linear_color) {
  linear_color = max(0.f, linear_color);
  float3 sdr = FM4_SCENE_CODE_WHITE * sqrt(min(linear_color, 1.f));
  float3 hdr = FM4_SCENE_CODE_WHITE
               + (1.f - FM4_SCENE_CODE_WHITE) * saturate(log2(max(linear_color, 1.f)) / FM4_SCENE_LOG2_MAX);
  return select(linear_color <= 1.f, sdr, hdr);
}

float3 DecodeFm4Scene(float3 code) {
  code = saturate(code);
  float3 sdr = code / FM4_SCENE_CODE_WHITE;
  sdr *= sdr;
  float3 hdr = exp2((code - FM4_SCENE_CODE_WHITE) / (1.f - FM4_SCENE_CODE_WHITE) * FM4_SCENE_LOG2_MAX);
  return select(code <= FM4_SCENE_CODE_WHITE, sdr, hdr);
}

#endif  // SRC_GAMES_FM4_ENCODING_HLSLI_
