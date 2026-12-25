/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID                   ImU64
#define RENODX_MODS_SWAPCHAIN_VERSION 2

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

renodx::utils::settings::Settings settings = renodx::templates::settings::JoinSettings({
    {
        new renodx::utils::settings::Setting{
            .key = "ToneMapType",
            .binding = &shader_injection.tone_map_type,
            .value_type = renodx::utils::settings::SettingValueType::INTEGER,
            .default_value = 1.f,
            .label = "Tone Mapper",
            .section = "Tone Mapping",
            .tooltip = "Vanilla clips at SDR white, as the game does. HDR keeps the range the 8-bit scene image threw away.",
            .labels = {"Vanilla", "HDR"},
        },
        new renodx::utils::settings::Setting{
            .key = "Highlights",
            .binding = &shader_injection.highlights,
            .default_value = 50.f,
            .label = "Highlights",
            .section = "Tone Mapping",
            .tooltip = "How fast light above SDR white climbs to peak brightness. 50 is the game's own light.",
            .max = 100.f,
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
