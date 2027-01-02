/*
 * Copyright (C) 2026 Musa Haji
 * SPDX-License-Identifier: MIT
 *
 * From mqhaji/renodx 9b587bb8, src/games/rdr2vk/tonemap/c_infinity_rolloff.glsl.
 */
#ifndef SRC_GAMES_BAYONETTA2_TONEMAP_C_INFINITY_ROLLOFF_GLSL_
#define SRC_GAMES_BAYONETTA2_TONEMAP_C_INFINITY_ROLLOFF_GLSL_

float DivideSafe(float dividend, float divisor, float fallback) {
  return divisor == 0.0 ? fallback : dividend / divisor;
}

vec3 CInfinityRollOffDivideSafe(vec3 numerator, vec3 denominator) {
  return vec3(
      DivideSafe(numerator.x, denominator.x, 0.0),
      DivideSafe(numerator.y, denominator.y, 0.0),
      DivideSafe(numerator.z, denominator.z, 0.0));
}

float CInfinityRollOffDivideSafe(float numerator, float denominator) {
  return DivideSafe(numerator, denominator, 0.0);
}

// Identity through anchor; approaches peak asymptotically.
// Requires anchor < peak and compression_strength >= 1.
#define C_INFINITY_ROLLOFF_GENERATOR(T)                                                              \
  T CInfinityRollOff(T color, T peak, T anchor, float compression_strength) {                        \
    T shoulder_range = peak - anchor;                                                                \
    T distance_from_anchor = max(color - anchor, T(0.0));                                            \
    T inverse_position = shoulder_range * (T(1.0) / (compression_strength * distance_from_anchor));  \
    T flat_weight = exp2(-inverse_position);                                                         \
    T response_denominator = fma(T(compression_strength), inverse_position, flat_weight);            \
    return fma(shoulder_range, T(1.0) / response_denominator, min(color, anchor));                   \
  }                                                                                                  \
  T CInfinityRollOff(T color, T peak) {                                                              \
    return CInfinityRollOff(color, peak, T(0.18), 1.5);                                              \
  }                                                                                                  \
  T CInfinityRollOff(T color, T peak, T anchor) {                                                    \
    return CInfinityRollOff(color, peak, anchor, 1.5);                                               \
  }                                                                                                  \
  T CInfinityRollOff(T color, T peak, T anchor, float compression_strength, T clip) {                \
    T shoulder_range = peak - anchor;                                                                \
    T clip_range = clip - anchor;                                                                    \
    T clipped_distance = min(max(color - anchor, T(0.0)), clip_range);                               \
    T remaining_distance = clip_range - clipped_distance;                                            \
    T numerator = shoulder_range * remaining_distance;                                               \
    T denominator = abs(clip - peak) * clipped_distance;                                             \
    T inverse_position = CInfinityRollOffDivideSafe(numerator, denominator);                         \
    T flat_weight = exp2(-inverse_position / compression_strength);                                  \
    T transition = clipped_distance * flat_weight / (clip_range * (flat_weight + inverse_position)); \
    return fma(peak - clip, transition, min(color, clip));                                           \
  }

C_INFINITY_ROLLOFF_GENERATOR(float)
C_INFINITY_ROLLOFF_GENERATOR(vec3)

#undef C_INFINITY_ROLLOFF_GENERATOR

#endif  // SRC_GAMES_BAYONETTA2_TONEMAP_C_INFINITY_ROLLOFF_GLSL_
