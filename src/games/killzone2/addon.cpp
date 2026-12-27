/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID                   ImU64
#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <string_view>
#include <system_error>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/date.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"

namespace {

renodx::mods::shader::CustomShaders custom_shaders = {__ALL_CUSTOM_SHADERS};

ShaderInjectData shader_injection;

// K2XPC presents an 8-bit SDR swap chain and has no HDR mode of its own. HDR swaps it for HDR10
// through RenoDX's proxy; SDR leaves the game untouched. A Vulkan swap chain cannot change its
// colour space live, so the choice applies at the next game start.
float output_mode_hdr = 1.f;

void ApplyRecommendedLook() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 1.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
      {"FxOverbright", 100.f},
  });
}

renodx::utils::settings::Settings settings = renodx::templates::settings::JoinSettings({
    {
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Recommended",
            .section = "Options",
            .group = "button-line-0",
            .tooltip = "Restores the recommended look (grading only; brightness levels are left alone).",
            .on_change = &ApplyRecommendedLook,
        },
        new renodx::utils::settings::Setting{
            .key = "OutputMode",
            .binding = &output_mode_hdr,
            .value_type = renodx::utils::settings::SettingValueType::INTEGER,
            .default_value = 1.f,
            .label = "Output Mode",
            .section = "Options",
            .tooltip = "HDR: HDR10 output with RenoDX tone mapping. SDR: the game's own SDR picture, add-on inactive. Applies at the next game start.",
            .labels = {"SDR", "HDR"},
        },
    },
    renodx::templates::settings::CreateDefaultSettings({
        {"ToneMapType", &shader_injection.tone_map_type},
        {"ToneMapPeakNits", &shader_injection.peak_white_nits},
        {"ToneMapGameNits", &shader_injection.diffuse_white_nits},
        {"ToneMapUINits", &shader_injection.graphics_white_nits},
        {"ToneMapGammaCorrection", &shader_injection.gamma_correction},
        {"ColorGradeExposure", &shader_injection.tone_map_exposure},
        {"ColorGradeHighlights", &shader_injection.tone_map_highlights},
        {"ColorGradeShadows", &shader_injection.tone_map_shadows},
        {"ColorGradeContrast", &shader_injection.tone_map_contrast},
        {"ColorGradeSaturation", &shader_injection.tone_map_saturation},
        {"ColorGradeHighlightSaturation", &shader_injection.tone_map_highlight_saturation},
        {"ColorGradeBlowout", &shader_injection.tone_map_blowout},
        {"ColorGradeFlare", &shader_injection.tone_map_flare},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "FxOverbright",
            .binding = &shader_injection.custom_overbright,
            .default_value = 100.f,
            .label = "Highlights Above White",
            .section = "Effects",
            .tooltip = "How much of the game's own over-white brightness (kept per pixel for its bloom and blur) reaches the HDR picture. 0 = capped at SDR white as on the PS3.",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type > 0.f; },
            .parse = [](float value) { return value * 0.01f; },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "SDR output is selected: this mod stays inactive until HDR is selected and the game restarts.",
            .section = "Status",
            .tint = 0xFF5F5F,
            .is_visible = []() { return output_mode_hdr == 0.f; },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = std::string("Build: ") + renodx::utils::date::ISO_DATE_TIME,
            .section = "About",
        },
    },
});

void OnPresetOff() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 0.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
      {"FxOverbright", 0.f},
  });
}

#ifndef NDEBUG
// Debug builds only: <exe dir>\renodx-dev\killzone2-override.ini (Key=value lines) is applied to
// the live settings when it changes, so unattended captures can A/B settings without the overlay.
void OnPresentDevOverride(
    reshade::api::command_queue* queue,
    reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect,
    const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count,
    const reshade::api::rect* dirty_rects) {
  static uint32_t frame = 0;
  static std::filesystem::file_time_type applied_write_time;
  if (++frame % 60 != 0) return;
  const auto path =
      renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev" / "killzone2-override.ini";
  std::error_code error;
  const auto write_time = std::filesystem::last_write_time(path, error);
  if (error || write_time == applied_write_time) return;
  applied_write_time = write_time;
  std::ifstream file(path);
  std::string line;
  while (std::getline(file, line)) {
    const auto separator = line.find('=');
    if (separator == std::string::npos) continue;
    const auto key = line.substr(0, separator);
    const float value = std::strtof(line.c_str() + separator + 1, nullptr);
    if (key == "DebugMode") {
      shader_injection.debug_mode = value;
    } else {
      renodx::utils::settings::UpdateSetting(key, value);
    }
    reshade::log::message(reshade::log::level::info, ("killzone2: dev override " + key + "=" + std::to_string(value)).c_str());
  }
}
#endif

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Killzone 2 (K2XPC PC recomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH: {
      if (!reshade::register_addon(h_module)) return FALSE;

      renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
      if (output_mode_hdr == 0.f) {
        reshade::log::message(reshade::log::level::info, "killzone2: SDR output selected, staying inactive.");
        return TRUE;
      }

      // The game writes the swap chain image twice: a blit of its front buffer, then K2XPC's own
      // overlay render pass (FPS counter, trophies) with a B8G8R8A8 attachment. Cloning gives both
      // an RGBA16F stand-in, and the proxy encodes it to the HDR10 swap chain at present.
      renodx::mods::swapchain::use_resource_cloning = true;
      renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;
      renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;
      renodx::mods::swapchain::SetUseHDR10(true);
      renodx::mods::swapchain::prevent_full_screen = false;
      renodx::mods::swapchain::force_borderless = false;

      // The post FINAL image (storage R8G8B8A8, picture size): the replaced pass writes the whole frame and its overbright
      // factor into it. Only FINAL writes an image of the full picture size; the other post images are a quarter of it.
      renodx::mods::swapchain::resource_upgrade_infos.push_back({
          .old_format = reshade::api::format::r8g8b8a8_unorm,
          .new_format = reshade::api::format::r16g16b16a16_float,
          .usage_include = reshade::api::resource_usage::unordered_access,
      });
      // The front buffer (B8G8R8A8, picture size, one sample): the compose and the HUD draw into it and K2XPC blits it to the
      // screen. It is upgraded when created, not cloned later: a clone promoted mid-game left the scene copies in the original
      // and showed a stale frame (2026-12-26). K2XPC creates it at its first flip, before the swap chain exists, so the rule is
      // pinned to the picture height from port_settings.txt; a second rule on the back buffer catches surfaces made again after
      // a resolution change. The G-buffer shares format and size but has two samples except at MSAA OFF, which stays SDR.
      int picture_height = 0;
      int post_height = 1080;
      int msaa = 0;
      {
        int argument_count = 0;
        LPWSTR* arguments = CommandLineToArgvW(GetCommandLineW(), &argument_count);
        auto user_folder = renodx::utils::platform::GetCurrentProcessPath().parent_path() / "userdata";
        if (arguments != nullptr && argument_count >= 3 && std::wstring_view(arguments[1]).substr(0, 2) != L"--") {
          user_folder = arguments[2];
        }
        if (arguments != nullptr) LocalFree(arguments);
        std::ifstream port_settings(user_folder / "port_settings.txt");
        std::string key;
        int value = 0;
        while (port_settings >> key >> value) {
          if (key == "resolution") picture_height = value;
          if (key == "post_resolution") post_height = value;
          if (key == "msaa") msaa = value;
        }
        if (const char* height = std::getenv("KZ_HEIGHT"); height != nullptr) picture_height = std::atoi(height);
        if (const char* height = std::getenv("KZ_POST_HEIGHT"); height != nullptr) post_height = std::atoi(height);
        if (picture_height == 0) picture_height = GetSystemMetrics(SM_CYSCREEN);
      }
      reshade::log::message(reshade::log::level::info,
                            ("killzone2: picture height " + std::to_string(picture_height) + ", msaa " + std::to_string(msaa)).c_str());
      if (msaa == 1) {
        reshade::log::message(reshade::log::level::warning, "killzone2: MSAA OFF: the front buffer can't be told from the G-buffer, so HDR is off.");
      } else {
        constexpr auto ANY = renodx::utils::resource::ResourceUpgradeInfo::ANY;
        constexpr auto BACK_BUFFER = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER;
        for (const int16_t height : {static_cast<int16_t>(picture_height), BACK_BUFFER}) {
          renodx::mods::swapchain::resource_upgrade_infos.push_back({
              .old_format = reshade::api::format::b8g8r8a8_typeless,
              .new_format = reshade::api::format::r16g16b16a16_float,
              .dimensions = {.width = ANY, .height = height, .depth = ANY},
              .min_dimensions = {.width = 1280, .height = 720, .depth = ANY},
              .usage_include = reshade::api::resource_usage::render_target,
              .samples = 1,
          });
        }
      }

      // The glow (post_hd's im.i[0] from INTEGRATE and im.i[1] from ADD, storage R8G8B8A8, 320T x 180T): RGBA16F keeps the bloom above
      // white that the sun's overbright comes from. post_hd makes velocity, focus and glow images of that size in turns, so the glow
      // ones are the 3rd and 6th; images made again after a POST EFFECTS RESOLUTION change stay 8-bit and the sun clips at white.
      if (const int post_scale = post_height == 0 ? 1 : std::max(1, std::min(post_height, picture_height) / 360); post_scale >= 2) {
        const int inner = post_scale == 6 ? 3 : post_scale == 4 ? 2 : post_scale;
        for (const int32_t index : {2, 5}) {
          renodx::mods::swapchain::resource_upgrade_infos.push_back({
              .old_format = reshade::api::format::r8g8b8a8_unorm,
              .new_format = reshade::api::format::r16g16b16a16_float,
              .index = index,
              .dimensions = {.width = static_cast<int16_t>(320 * inner), .height = static_cast<int16_t>(180 * inner), .depth = renodx::utils::resource::ResourceUpgradeInfo::ANY},
              .usage_include = reshade::api::resource_usage::unordered_access,
          });
        }
      }

      // Vulkan: engine pipelines carry a 64-byte fragment push constant range; append after it.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;

#ifndef NDEBUG
      reshade::register_event<reshade::addon_event::present>(OnPresentDevOverride);
#endif
      break;
    }
    case DLL_PROCESS_DETACH:
      if (output_mode_hdr != 0.f) {
#ifndef NDEBUG
        reshade::unregister_event<reshade::addon_event::present>(OnPresentDevOverride);
#endif
        renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
        renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);
      }
      renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
      reshade::unregister_addon(h_module);
      return TRUE;
    default:
      return TRUE;
  }

  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  return TRUE;
}
