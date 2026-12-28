// Bayonetta 3: names for the injected push constants and the scene grade. Include after the stage's push_constant block
// (which includes injection_members.glsl) with RDX defined as that block's instance name.
#ifndef SRC_GAMES_BAYONETTA3_INCLUDE_RENODX_GLSL_
#define SRC_GAMES_BAYONETTA3_INCLUDE_RENODX_GLSL_

#define rdx_peak_nits        RDX.peak_white_nits
#define rdx_game_nits        RDX.diffuse_white_nits
#define rdx_ui_nits          RDX.graphics_white_nits
#define rdx_tone_map_type    RDX.tone_map_type
#define rdx_gamma_correction RDX.gamma_correction
#define rdx_output_hdr       RDX.output_hdr
#define rdx_debug_mode       RDX.debug_mode

// GLSL port of renodx::color::grade::config::ApplyUserColorGrading (src/shaders/colorgrade.hlsl) without hue
// correction, with the same OkLab and AP1 matrices (src/shaders/color/oklab.hlsl, clamp.hlsl). BT.709 light where
// 1.0 is game brightness; returns the input unchanged at neutral values.
vec3 RdxApplyUserColorGrading(
    vec3 color, float exposure, float highlights, float shadows, float contrast, float flare, float saturation,
    float dechroma, float blowout) {
  if (exposure == 1.0 && highlights == 1.0 && shadows == 1.0 && contrast == 1.0 && flare == 0.0 && saturation == 1.0
      && dechroma == 0.0 && blowout == 0.0) {
    return color;
  }
  color *= exposure;
  float y = dot(color, vec3(0.2126390059, 0.7151686788, 0.0721923153));
  float y_normalized = y / 0.18;

  float flare_ratio = y_normalized != 0.0 ? (y_normalized + flare) / y_normalized : 1.0;
  float y_contrasted = pow(max(y_normalized, 0.0), contrast * flare_ratio);

  float y_highlighted = mix(y_contrasted, pow(y_contrasted, highlights), clamp(y_contrasted, 0.0, 1.0));

  float y_shadowed = y_highlighted > 0.0 ? pow(y_highlighted, -1.0 * (shadows - 2.0)) : 0.0;
  y_shadowed = mix(y_shadowed, y_highlighted, clamp(y_highlighted, 0.0, 1.0));

  color *= y > 0.0 ? (y_shadowed * 0.18) / y : 0.0;

  if (saturation != 1.0 || dechroma != 0.0 || blowout != 0.0) {
    const mat3 BT709_TO_OKLAB_LMS = mat3(
        0.4122214708, 0.2119034982, 0.0883024619,
        0.5363325363, 0.6806995451, 0.2817188376,
        0.0514459929, 0.1073969566, 0.6299787005);
    const mat3 OKLAB_LMS_TO_OKLAB = mat3(
        0.2104542553, 1.9779984951, 0.0259040371,
        0.7936177850, -2.4285922050, 0.7827717662,
        -0.0040720468, 0.4505937099, -0.8086757660);
    const mat3 OKLAB_TO_OKLAB_LMS = mat3(
        1.0, 1.0, 1.0,
        0.3963377774, -0.1055613458, -0.0894841775,
        0.2158037573, -0.0638541728, -1.2914855480);
    const mat3 OKLAB_LMS_TO_BT709 = mat3(
        4.0767416621, -1.2684380046, -0.0041960863,
        -3.3077115913, 2.6097574011, -0.7034186147,
        0.2309699292, -0.3413193965, 1.7076147010);
    const mat3 BT709_TO_AP1 = mat3(
        0.6130974024, 0.0701937225, 0.0206155929,
        0.3395231462, 0.9163538791, 0.1095697729,
        0.0473794514, 0.0134523985, 0.8698146342);
    const mat3 AP1_TO_BT709 = mat3(
        1.7050509927, -0.1302564175, -0.0240033568,
        -0.6217921207, 1.1408047366, -0.1289689761,
        -0.0832588720, -0.0105483191, 1.1529723329);

    vec3 lms = BT709_TO_OKLAB_LMS * color;
    vec3 oklab = OKLAB_LMS_TO_OKLAB * (sign(lms) * pow(abs(lms), vec3(1.0 / 3.0)));

    if (dechroma != 0.0) {
      oklab.yz *= mix(1.0, 0.0, clamp(pow(y / (10000.0 / 100.0), 1.0 - dechroma), 0.0, 1.0));
    }
    if (blowout != 0.0) {
      float blowout_change = pow(1.0 - clamp(y * 100.0 / 10000.0, 0.0, 1.0), 100.0 * abs(blowout));
      if (blowout < 0.0) blowout_change = 2.0 - blowout_change;
      oklab.yz *= blowout_change;
    }
    oklab.yz *= saturation;

    lms = OKLAB_TO_OKLAB_LMS * oklab;
    color = AP1_TO_BT709 * max(BT709_TO_AP1 * (OKLAB_LMS_TO_BT709 * (lms * lms * lms)), vec3(0.0));
  }
  return color;
}

// The scene grade, applied to the FXAA stage's display codes (the tone map's encode, 1.0 = UI white, HDR above). The
// codes are decoded as the swapchain proxy decodes them and taken to game-brightness light, graded with the user's
// sliders (templates/settings.hpp parses: highlight saturation is blowout's inverse, flare as in draw.hlsl's
// ToneMapPass), held under peak with hue kept, and encoded back. Untouched at neutral values, so the default look is
// the game's.
vec3 RdxGradeScene(vec3 code) {
  float exposure = RDX.color_grade_exposure;
  float highlights = RDX.color_grade_highlights;
  float shadows = RDX.color_grade_shadows;
  float contrast = RDX.color_grade_contrast;
  float flare = 0.10 * pow(RDX.color_grade_flare, 10.0);
  float saturation = RDX.color_grade_saturation;
  float dechroma = RDX.color_grade_blowout;
  float blowout = -1.0 * (RDX.color_grade_highlight_saturation - 1.0);
  if (exposure == 1.0 && highlights == 1.0 && shadows == 1.0 && contrast == 1.0 && flare == 0.0 && saturation == 1.0
      && dechroma == 0.0 && blowout == 0.0) {
    return code;
  }

  bool hdr = rdx_output_hdr != 0.0;
  float game_scale = hdr ? rdx_ui_nits / rdx_game_nits : 1.0;
  float peak = hdr ? max(rdx_peak_nits / rdx_game_nits, 1.0) : 1.0;

  vec3 light;
  if (rdx_gamma_correction != 0.0) {
    light = pow(code, vec3(2.2));
  } else {
    light = mix(code / 12.92, pow((code + 0.055) / 1.055, vec3(2.4)), greaterThan(code, vec3(0.04045)));
  }
  light *= game_scale;

  light = RdxApplyUserColorGrading(light, exposure, highlights, shadows, contrast, flare, saturation, dechroma, blowout);
  float light_max = max(light.r, max(light.g, light.b));
  if (light_max > peak) light *= peak / light_max;

  light = max(light / game_scale, vec3(0.0));
  if (rdx_gamma_correction != 0.0) {
    return pow(light, vec3(1.0 / 2.2));
  }
  return mix(light * 12.92, 1.055 * pow(light, vec3(1.0 / 2.4)) - 0.055, greaterThan(light, vec3(0.0031308)));
}

#endif  // SRC_GAMES_BAYONETTA3_INCLUDE_RENODX_GLSL_
