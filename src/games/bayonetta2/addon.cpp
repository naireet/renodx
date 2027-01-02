/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID                   ImU64
#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include <cmath>
#include <string>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/date.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"

namespace {

#ifdef __ALL_CUSTOM_SHADERS
renodx::mods::shader::CustomShaders custom_shaders = {__ALL_CUSTOM_SHADERS};
#else
renodx::mods::shader::CustomShaders custom_shaders = {};
#endif

ShaderInjectData shader_injection;

// SDR output shows the vanilla picture, whatever the look.
bool IsGradingEnabled() {
  return shader_injection.tone_map_type >= 2.f && shader_injection.output_hdr != 0.f;
}

renodx::utils::settings::Settings settings = renodx::templates::settings::JoinSettings({
    {
        new renodx::utils::settings::Setting{
            .key = "ToneMapType",
            .binding = &shader_injection.tone_map_type,
            .value_type = renodx::utils::settings::SettingValueType::INTEGER,
            .default_value = 1.f,
            .label = "Tone Mapper",
            .section = "Tone Mapping",
            .tooltip = "Vanilla: clips at SDR white, as the game does.\n"
                       "HDR: the game's picture up to SDR white, then up to your peak.\n"
                       "Vanilla+: the game's picture up to mid-grey, then one smooth curve up to your peak.\n"
                       "PsychoV 31: like Vanilla+, with colors handled the way the eye sees them.",
            .labels = {"Vanilla", "HDR", "Vanilla+", "PsychoV 31"},
        },
        new renodx::utils::settings::Setting{
            .key = "Highlights",
            .binding = &shader_injection.highlights,
            .default_value = 50.f,
            .label = "Highlights",
            .section = "Tone Mapping",
            .tooltip = "For the HDR look. How fast light above SDR white climbs to peak brightness. 50 is the game's own light.",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type == 1.f && shader_injection.output_hdr != 0.f; },
            .parse = [](float value) { return value * 0.02f; },
        },
        // A Vulkan swapchain's colour space is fixed when it is created, so SDR output stays in the
        // HDR10 swapchain with the peak held at game brightness (shared.h RENODX_PEAK_WHITE_NITS).
        new renodx::utils::settings::Setting{
            .key = "OutputMode",
            .binding = &shader_injection.output_hdr,
            .value_type = renodx::utils::settings::SettingValueType::INTEGER,
            .default_value = 1.f,
            .can_reset = false,
            .label = "Output Mode",
            .section = "Options",
            .tooltip = "SDR holds the picture at Game Brightness for a quick A/B. The swapchain stays HDR10.",
            .labels = {"SDR", "HDR"},
        },
    },
    renodx::templates::settings::CreateDefaultSettings({
        {"ToneMapPeakNits", {.binding = &shader_injection.peak_white_nits}},
        {"ToneMapGameNits", {.binding = &shader_injection.diffuse_white_nits}},
        {"ToneMapUINits", {.binding = &shader_injection.graphics_white_nits}},
        {"ToneMapGammaCorrection", {.binding = &shader_injection.gamma_correction}},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "ColorGradeExposure",
            .binding = &shader_injection.grade_exposure,
            .default_value = 1.f,
            .label = "Exposure",
            .section = "Color Grading",
            .tooltip = "Brightness of the whole picture. 1.00 is the game's own.",
            .max = 2.f,
            .format = "%.2f",
            .is_enabled = &IsGradingEnabled,
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeHighlights",
            .binding = &shader_injection.grade_highlights,
            .default_value = 50.f,
            .label = "Highlights",
            .section = "Color Grading",
            .tooltip = "Raises or lowers bright areas. 50 changes nothing.",
            .is_enabled = &IsGradingEnabled,
            .parse = [](float value) { return value * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeShadows",
            .binding = &shader_injection.grade_shadows,
            .default_value = 50.f,
            .label = "Shadows",
            .section = "Color Grading",
            .tooltip = "Raises or lowers dark areas. 50 changes nothing.",
            .is_enabled = &IsGradingEnabled,
            .parse = [](float value) { return value * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeContrast",
            .binding = &shader_injection.grade_contrast,
            .default_value = 50.f,
            .label = "Contrast",
            .section = "Color Grading",
            .tooltip = "Spreads dark and bright apart around mid-grey. 50 changes nothing.",
            .is_enabled = &IsGradingEnabled,
            .parse = [](float value) { return value * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeSaturation",
            .binding = &shader_injection.grade_saturation,
            .default_value = 50.f,
            .label = "Saturation",
            .section = "Color Grading",
            .tooltip = "Color strength. 50 changes nothing, 0 is black and white.",
            .is_enabled = &IsGradingEnabled,
            .parse = [](float value) { return value * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeBlowout",
            .binding = &shader_injection.grade_dechroma,
            .default_value = 0.f,
            .label = "Blowout",
            .section = "Color Grading",
            .tooltip = "Fades very bright colors towards white. 0 is off.",
            .is_enabled = &IsGradingEnabled,
            .parse = [](float value) { return value * 0.01f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeFlare",
            .binding = &shader_injection.grade_flare,
            .default_value = 0.f,
            .label = "Flare",
            .section = "Color Grading",
            .tooltip = "Deepens near-black to counter haze. 0 is off.",
            .is_enabled = &IsGradingEnabled,
            .parse = [](float value) { return 0.1f * std::pow(value * 0.01f, 10.f); },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Reset Grading",
            .section = "Color Grading",
            .tooltip = "Puts these sliders back to where they change nothing.",
            .is_enabled = &IsGradingEnabled,
            .on_change = []() {
              renodx::utils::settings::UpdateSettings({
                  {"ColorGradeExposure", 1.f},
                  {"ColorGradeHighlights", 50.f},
                  {"ColorGradeShadows", 50.f},
                  {"ColorGradeContrast", 50.f},
                  {"ColorGradeSaturation", 50.f},
                  {"ColorGradeBlowout", 0.f},
                  {"ColorGradeFlare", 0.f},
              });
            },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "B2recomp 0.3.5. Start the game with SSBU_VK_GPL=0 so its shaders can be replaced, and hdr = off.",
            .section = "About",
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = std::string("Build: ") + renodx::utils::date::ISO_DATE_TIME,
            .section = "About",
        },
    },
});

void OnPresetOff() {
  renodx::utils::settings::UpdateSettings({{"ToneMapType", 0.f}});
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Bayonetta 2 (B2recomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      shader_injection.swap_chain_output_preset = 1.f;  // HDR10

      renodx::mods::swapchain::SetUseHDR10(true);
      renodx::mods::swapchain::use_resource_cloning = true;
      renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;
      renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;
      renodx::mods::swapchain::swapchain_proxy_compatibility_mode = false;

      // The scene image (RGBA8) the materials draw into and the window image (BGRA8) the final composite and the
      // HUD draw into. Both are 1280x720 x resolution_scale, so 3840x2160 at the default 3.0 whatever the display
      // is; the back buffer rule covers a scale that matches a smaller window.
      for (const auto old_format : {
               reshade::api::format::r8g8b8a8_typeless,
               reshade::api::format::r8g8b8a8_unorm,
               reshade::api::format::b8g8r8a8_typeless,
               reshade::api::format::b8g8r8a8_unorm,
           }) {
        for (const auto dimensions : {
                 renodx::utils::resource::ResourceUpgradeInfo::Dimensions{.width = 3840, .height = 2160},
                 renodx::utils::resource::ResourceUpgradeInfo::Dimensions{
                     .width = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
                     .height = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
                 },
             }) {
          renodx::mods::swapchain::resource_upgrade_infos.push_back({
              .old_format = old_format,
              .new_format = reshade::api::format::r16g16b16a16_float,
              .dimensions = dimensions,
              .usage_include = reshade::api::resource_usage::render_target,
          });
        }
      }

      // Vulkan: the guest layouts already push 16 bytes; RenoDX's injection is appended after them.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;
      break;
    case DLL_PROCESS_DETACH:
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  if (fdw_reason == DLL_PROCESS_DETACH) {
    reshade::unregister_addon(h_module);
  }

  return TRUE;
}
