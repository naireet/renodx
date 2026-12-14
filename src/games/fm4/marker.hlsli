#ifndef SRC_GAMES_FM4_MARKER_HLSLI_
#define SRC_GAMES_FM4_MARKER_HLSLI_

// The replaced composites write this alpha (2-bit code 1 of the 2_10_10_10 front surface) where
// the pixel holds the HDR scene encoding; vanilla composites and UI write other values. The swap
// gamma and HUD mask passes turn it into the guest output's UI mask.
static const float FM4_ENCODED_SCENE_ALPHA = 1.f / 3.f;

bool IsFm4EncodedScene(float alpha) {
  return abs(alpha - FM4_ENCODED_SCENE_ALPHA) < (1.f / 6.f);
}

#endif  // SRC_GAMES_FM4_MARKER_HLSLI_
