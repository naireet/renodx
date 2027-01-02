/*
 * Copyright (C) 2026 Musa Haji
 * SPDX-License-Identifier: MIT
 *
 * From mqhaji/renodx 9b587bb8, src/games/rdr2vk/tonemap/tonemap.glsl. Linear BT.709 grading around an anchor.
 */
#ifndef SRC_GAMES_BAYONETTA2_TONEMAP_GRADING_GLSL_
#define SRC_GAMES_BAYONETTA2_TONEMAP_GRADING_GLSL_

#include "./psychov31.glsl"

vec3 ApplyAnchoredTonalGrading(
    vec3 color, vec3 anchor_in, vec3 anchor_out,
    float contrast, float flare, float highlight_contrast, float shadow_contrast,
    float highlights, float shadows) {
  if (contrast == 1.0 && flare == 0.0
      && highlight_contrast == 1.0 && shadow_contrast == 1.0
      && highlights == 1.0 && shadows == 1.0
      && all(equal(anchor_in, anchor_out))) return color;

  vec3 normalized = color / anchor_in;
  vec3 graded_normalized = normalized;
  if (contrast != 1.0 || flare > 0.0) {
    vec3 exponent = vec3(contrast);
    if (flare > 0.0) {
      vec3 shadow_distance = clamp(1.0 - normalized, vec3(0.0), vec3(1.0));
      vec3 flat_shadow_weight = exp2(-normalized / shadow_distance);
      exponent *= fma(flat_shadow_weight, flare / (normalized + flare), vec3(1.0));
    }
    vec3 input_stops = log2(normalized);
    vec3 highlight_stops = max(input_stops, vec3(0.0));
    vec3 output_highlight_stops = highlight_stops;
    if (contrast != 1.0) {
      vec3 displacement = (contrast - 1.0) * highlight_stops;
      vec3 displacement_magnitude = abs(displacement);
      output_highlight_stops += displacement
                                / fma(displacement_magnitude, exp2(-1.0 / displacement_magnitude), vec3(1.0));
    }
    graded_normalized = exp2(fma(exponent, min(input_stops, vec3(0.0)), output_highlight_stops));
  }
  if (highlight_contrast != 1.0) {
    vec3 distance = max(graded_normalized - 1.0, vec3(0.0));
    vec3 distance_squared = distance * distance;
    vec3 flat_distance = (1.0 + distance_squared) * exp2(-1.0 / distance_squared);
    graded_normalized += distance * (pow(1.0 + flat_distance, vec3(0.5 * (highlight_contrast - 1.0))) - 1.0);
  }
  if (shadow_contrast != 1.0) {
    vec3 distance = clamp(1.0 - graded_normalized, vec3(0.0), vec3(1.0));
    vec3 distance_squared = distance * distance;
    vec3 flat_distance = distance_squared * distance * exp2(1.0 - 1.0 / distance_squared);
    graded_normalized *= pow(1.0 + flat_distance, vec3(1.0 - shadow_contrast));
  }
  if (highlights != 1.0 || shadows != 1.0) {
    vec3 tonal_stops = log2(graded_normalized);
    vec3 tonal_displacement = vec3(0.0);
    if (highlights != 1.0) {
      float adjustment = highlights - 1.0;
      vec3 weight = rdr2_test31_renodx_tonemap_psychov_custom_psycho31_CInfinityTransition_0(
          (tonal_stops - 1.0) / 7.0);
      tonal_displacement = fma(vec3(adjustment * fma(1.5, abs(adjustment), 0.5)), weight, tonal_displacement);
    }
    if (shadows != 1.0) {
      float adjustment = shadows - 1.0;
      vec3 weight = rdr2_test31_renodx_tonemap_psychov_custom_psycho31_CInfinityTransition_0(
          (-1.0 - tonal_stops) / 7.0);
      tonal_displacement = fma(vec3(adjustment * fma(1.5, abs(adjustment), 0.5)), weight, tonal_displacement);
    }
    graded_normalized *= exp2(tonal_displacement);
  }
  return graded_normalized * anchor_out;
}

// Linear BT.709 grading; anchor_y is the positive input anchor of grading_source.
vec3 ApplyAnchoredSaturationGrading(
    vec3 color, vec3 grading_source, float anchor_y,
    float saturation, float highlight_saturation, float dechroma) {
  if (saturation == 1.0 && highlight_saturation == 1.0 && dechroma == 0.0) return color;

  // Transpose row-listed HLSL matrices for GLSL matrix * column-vector multiplication.
  const mat3 bt709_to_xyz = transpose(mat3(
      0.4123907993, 0.3575843394, 0.1804807884,
      0.2126390059, 0.7151686788, 0.0721923154,
      0.0193308187, 0.1191947798, 0.9505321522));
  const mat3 xyz_to_lms = transpose(mat3(
      0.2670502842655792, 0.8471990148492798, -0.03470416612462053,
      -0.38706882411220156, 1.165429935890458, 0.10302286696614202,
      0.026727793989083093, -0.02729131667566509, 0.5333267257603284));
  const mat3 xyz_to_bt709 = transpose(mat3(
      3.2409699419, -1.5373831776, -0.4986107603,
      -0.9692436363, 1.8759675015, 0.0415550574,
      0.0556300797, -0.2039769589, 1.0569715142));
  const mat3 bt709_to_lms = xyz_to_lms * bt709_to_xyz;
  vec3 anchor_lms = bt709_to_lms * vec3(anchor_y);
  float effective_purity_scale = saturation;

  if (dechroma != 0.0 || highlight_saturation != 1.0) {
    const float INVERSE_HIGHLIGHT_RANGE_STOPS = 1.0 / (2.75 * log2(10.0));
    const float HIGHLIGHT_ROLLOFF_CUBIC_BLEND = 0.5;
    const float HIGHLIGHT_PURITY_STRENGTH = 2.0 / 3.0;

    float source_relative_yf = max(
        rdr2_test31_renodx_color_yf_from_LMS_0((bt709_to_lms * grading_source) / anchor_lms)
            / rdr2_test31_renodx_color_yf_from_LMS_0(vec3(1.0)),
        0.0);
    float rolloff_position = clamp(log2(max(source_relative_yf, 1.0)) * INVERSE_HIGHLIGHT_RANGE_STOPS, 0.0, 1.0);
    float rolloff_position_squared = rolloff_position * rolloff_position;
    float rolloff = rolloff_position_squared * rolloff_position
        * fma(rolloff_position, fma(6.0, rolloff_position, -15.0), 10.0);

    if (dechroma != 0.0) {
      effective_purity_scale *= fma(-dechroma, rolloff, 1.0);
    }
    if (highlight_saturation != 1.0) {
      float highlight_rolloff = rolloff * rolloff
          * fma(HIGHLIGHT_ROLLOFF_CUBIC_BLEND, rolloff, 1.0 - HIGHLIGHT_ROLLOFF_CUBIC_BLEND);
      effective_purity_scale *= fma(highlight_saturation - 1.0, highlight_rolloff * HIGHLIGHT_PURITY_STRENGTH, 1.0);
    }
  }
  if (effective_purity_scale == 1.0) return color;

  // Preserve physiological Yf, including signed and zero-Yf colors, without dividing by pixel Yf.
  vec3 graded_lms = rdr2_test31_renodx_tonemap_psychov_psycho30_ApplyAdaptiveRelativePurity_0(
      bt709_to_lms * color, anchor_lms, effective_purity_scale) * anchor_lms;
  return xyz_to_bt709 * (inverse(xyz_to_lms) * graded_lms);
}

#endif  // SRC_GAMES_BAYONETTA2_TONEMAP_GRADING_GLSL_
