/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 *
 * Push constants and looks shared by the four final composites.
 */
#ifndef SRC_GAMES_BAYONETTA2_TONEMAP_TONEMAP_GLSL_
#define SRC_GAMES_BAYONETTA2_TONEMAP_TONEMAP_GLSL_

#include "./grading.glsl"

layout(push_constant, std430) uniform MXPC
{
    uvec2 mx_alpha;
    float mx_point_size;
    // RenoDX injection (ShaderInjectData in shared.h), appended after the guest's 16 bytes.
    layout(offset = 16) float rdx_peak_nits;
    float rdx_game_nits;
    float rdx_ui_nits;
    float rdx_tone_map_type;
    float rdx_gamma_correction;
    float rdx_swap_chain_output_preset;
    float rdx_output_hdr;
    float rdx_highlights;
    float rdx_grade_exposure;
    float rdx_grade_highlights;
    float rdx_grade_shadows;
    float rdx_grade_contrast;
    float rdx_grade_saturation;
    float rdx_grade_dechroma;
    float rdx_grade_flare;
} _25;

// Looks 2 (Vanilla+) and 3 (PsychoV 31) share the grading, the anchor, the shoulder and the white clip, so they match
// in brightness: the picture is the game's own up to mid-grey and rolls off to the peak above it.
vec3 ApplyGradedToneMap(vec3 linear_color) {
    const float MID_GRAY = 0.18;
    const float SHOULDER_STRENGTH = 1.5;
    const float WHITE_CLIP = 100.0;
    float peak = max(_25.rdx_peak_nits / _25.rdx_game_nits, 1.0);

    vec3 graded = ApplyAnchoredTonalGrading(
        linear_color * _25.rdx_grade_exposure, vec3(MID_GRAY), vec3(MID_GRAY),
        max(_25.rdx_grade_contrast, 0.01),  // at zero contrast black would be 0 * log2(0)
        _25.rdx_grade_flare, 1.0, 1.0, _25.rdx_grade_highlights, _25.rdx_grade_shadows);
    vec3 tonemapped = ApplyAnchoredSaturationGrading(
        CInfinityRollOff(graded, vec3(peak), vec3(MID_GRAY), SHOULDER_STRENGTH, vec3(WHITE_CLIP)), graded, MID_GRAY,
        _25.rdx_grade_saturation, 1.0, _25.rdx_grade_dechroma);

    float graded_max = max(graded.r, max(graded.g, graded.b));
    if (_25.rdx_tone_map_type == 3.0 && graded_max > MID_GRAY) {
        vec3 psychov = custom_psychotm_test31(
            graded, peak, 1.0, 1.0, 1.0, 1.0, 0.0, 1.0, 1.0, _25.rdx_grade_saturation, 1.0, _25.rdx_grade_dechroma,
            vec3(MID_GRAY), vec3(MID_GRAY), 0.0, 1.0, 0, SHOULDER_STRENGTH, 1.0, 0.5, 0.0, 1, 1.0, WHITE_CLIP);
        // Fitted to BT.709 (0), the game's own gamut, so no color gets more saturated than in the game.
        // PsychoV's gamut fit also touches saturated colors below mid-grey; it takes over between there and SDR white.
        float weight = rdr2_test31_renodx_tonemap_psychov_custom_psycho31_CInfinityTransition_1(
            log2(graded_max / MID_GRAY) / log2(1.0 / MID_GRAY));
        tonemapped = mix(tonemapped, psychov, weight);
    }

    // Raised saturation can push a channel past the peak.
    return tonemapped * min(1.0, peak / max(tonemapped.r, max(tonemapped.g, max(tonemapped.b, 1e-6))));
}
// The game has no tonemap. Its materials write display codes and the 8-bit scene image cut them at 1; that image is
// RGBA16F now, so the range is here. Takes and returns display codes.
vec3 ApplyToneMap(vec3 rdx_code) {
    rdx_code = clamp(mix(rdx_code, vec3(0.0), isnan(rdx_code)), vec3(0.0), vec3(16.0));
    if (_25.rdx_tone_map_type == 0.0 || _25.rdx_output_hdr == 0.0) {
        return min(rdx_code, vec3(1.0));
    }

    bool rdx_srgb = _25.rdx_gamma_correction == 0.0;
    vec3 rdx_linear = rdx_srgb
        ? mix(rdx_code / 12.92, pow((rdx_code + 0.055) / 1.055, vec3(2.4)), greaterThan(rdx_code, vec3(0.04045)))
        : pow(rdx_code, vec3(2.2));

    if (_25.rdx_tone_map_type >= 2.0) {
        rdx_linear = ApplyGradedToneMap(rdx_linear) * (_25.rdx_game_nits / _25.rdx_ui_nits);
        // The saturation slider can leave BT.709, so the sign is kept; the proxy fits it to BT.2020.
        vec3 rdx_abs = abs(rdx_linear);
        return sign(rdx_linear)
               * (rdx_srgb
                      ? mix(rdx_abs * 12.92, 1.055 * pow(rdx_abs, vec3(1.0 / 2.4)) - 0.055, greaterThan(rdx_abs, vec3(0.0031308)))
                      : pow(rdx_abs, vec3(1.0 / 2.2)));
    }

    // Look 1: up to SDR white the picture is the game's own. Above it the largest channel rolls off to peak / game
    // brightness.
    float rdx_max = max(rdx_linear.r, max(rdx_linear.g, rdx_linear.b));
    if (rdx_max > 1.0) {
        float rdx_range = max(_25.rdx_peak_nits / _25.rdx_game_nits - 1.0, 1e-3);
        float rdx_over = (rdx_max - 1.0) * _25.rdx_highlights;
        // Half the hue comes from the game's own per-channel clip, which turns bright gold yellow, not orange.
        rdx_linear = mix(rdx_linear / rdx_max, min(rdx_linear, vec3(1.0)), 0.5)
                     * (1.0 + rdx_range * (1.0 - exp(-rdx_over / rdx_range)));
    }
    rdx_linear *= _25.rdx_game_nits / _25.rdx_ui_nits;
    return rdx_srgb
        ? mix(rdx_linear * 12.92, 1.055 * pow(rdx_linear, vec3(1.0 / 2.4)) - 0.055, greaterThan(rdx_linear, vec3(0.0031308)))
        : pow(rdx_linear, vec3(1.0 / 2.2));
}

#endif  // SRC_GAMES_BAYONETTA2_TONEMAP_TONEMAP_GLSL_
