/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <atomic>
#include <string>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../utils/date.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"

namespace {

// The game picks one of its two tone map passes per scene. The first draw of each is logged, so ReShade.log shows
// which ones ran.
template <uint32_t shader_hash>
bool LogFirstDraw(reshade::api::command_list* cmd_list) {
  static std::atomic_bool logged = false;
  if (!logged.exchange(true)) {
    const std::string pass_name = (shader_hash == 0x0D30FBBF ? "normal" : "camera-effects");
    reshade::log::message(reshade::log::level::info, ("metroiddread-recomp: drawing the " + pass_name + " tone map").c_str());
  }
  return true;
}

renodx::mods::shader::CustomShaders custom_shaders = {
    {0x0D30FBBF, {.crc32 = 0x0D30FBBF, .code = __0x0D30FBBF, .on_inject = &LogFirstDraw<0x0D30FBBF>}},
    {0x6507B900, {.crc32 = 0x6507B900, .code = __0x6507B900, .on_inject = &LogFirstDraw<0x6507B900>}},
};

ShaderInjectData shader_injection;

renodx::utils::settings::Settings settings = {
    new renodx::utils::settings::Setting{
        .key = "HighlightRollOff",
        .binding = &shader_injection.highlight_roll_off,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Highlight Roll-off",
        .section = "Highlights",
        .tooltip = "Game is the recomp's own HDR curve. RenoDX spreads bright lights out up to the peak.",
        .labels = {"Game", "RenoDX"},
    },
    new renodx::utils::settings::Setting{
        .key = "HighlightBrightness",
        .binding = &shader_injection.highlight_brightness,
        .default_value = 50.f,
        .label = "Highlight Brightness",
        .section = "Highlights",
        .tooltip = "How soon lights approach the peak. 50 is neutral. Dark areas, midtones and the peak don't change.",
        .is_enabled = [] { return shader_injection.highlight_roll_off != 0.f; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Made for Metroid Dread Recomp 0.8.0 (Native Vulkan, HDR on). Peak and paper white are the game's own.",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = std::string("Build: ") + renodx::utils::date::ISO_DATE_TIME,
        .section = "About",
    },
};

void OnPresetOff() {
  renodx::utils::settings::UpdateSettings({{"HighlightRollOff", 0.f}});
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Metroid Dread (SwitchRecomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;
      break;
    case DLL_PROCESS_DETACH:
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  if (fdw_reason == DLL_PROCESS_DETACH) {
    reshade::unregister_addon(h_module);
  }

  return TRUE;
}
