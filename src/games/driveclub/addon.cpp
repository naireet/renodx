/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <system_error>
#include <utility>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/date.hpp"
#include "../../utils/minhook.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"

namespace {

renodx::mods::shader::CustomShaders custom_shaders = {__ALL_CUSTOM_SHADERS};

ShaderInjectData shader_injection;

// The recomp's present chain only becomes HDR capable with its own HDR output on (launcher
// hdr=1, BB_HDR=1): the swapchain is then HDR10 and its inverse-tonemap pass is replaced here.
// With HDR off the add-on stays inert and the game looks vanilla.
bool hdr_output_enabled = false;
float force_dlss_hdr_input = 1.f;

void ApplyRecommendedLook() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 1.f},
      {"SceneGradeStrength", 100.f},
      {"LutScaling", 100.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
      {"FxBloom", 50.f},
      {"FxHighlightBoost", 0.f},
      {"ColorGradeTemperature", 50.f},
      {"ColorGradeTint", 50.f},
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
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "HDR is off in the DRIVECLUB launcher (hdr=0): this mod is inactive. Turn HDR on in the launcher and restart.",
            .section = "Status",
            .tint = 0xFF5F5F,
            .is_visible = []() { return !hdr_output_enabled; },
        },
    },
    renodx::templates::settings::CreateDefaultSettings({
        {"ToneMapType", &shader_injection.tone_map_type},
        {"ToneMapPeakNits", &shader_injection.peak_white_nits},
        {"ToneMapGameNits", &shader_injection.diffuse_white_nits},
        {"ToneMapGammaCorrection", &shader_injection.gamma_correction},
        {"SceneGradeStrength", &shader_injection.scene_grade_strength},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "OutputMode",
            .binding = &shader_injection.custom_output_sdr,
            .value_type = renodx::utils::settings::SettingValueType::INTEGER,
            .default_value = 0.f,
            .label = "Output Mode",
            .section = "Tone Mapping",
            .tooltip = "SDR keeps the picture within UI brightness for a quick comparison. For a real SDR signal turn HDR off in the launcher.",
            .labels = {"HDR", "SDR"},
        },
        new renodx::utils::settings::Setting{
            .key = "LutScaling",
            .binding = &shader_injection.custom_lut_scaling,
            .default_value = 100.f,
            .label = "LUT Highlight Extension",
            .section = "Scene Grading",
            .tooltip = "Compresses highlights into the game's grading LUT and expands them back out instead of clipping them.",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type > 0.f; },
            .parse = [](float value) { return value * 0.01f; },
            .is_visible = []() { return renodx::templates::settings::current_settings_mode >= 2.f; },
        },
    },
    renodx::templates::settings::CreateDefaultSettings({
        {"ColorGradeExposure", &shader_injection.tone_map_exposure},
        {"ColorGradeHighlights", &shader_injection.tone_map_highlights},
        {"ColorGradeShadows", &shader_injection.tone_map_shadows},
        {"ColorGradeContrast", &shader_injection.tone_map_contrast},
        {"ColorGradeSaturation", &shader_injection.tone_map_saturation},
        {"ColorGradeHighlightSaturation", &shader_injection.tone_map_highlight_saturation},
        {"ColorGradeBlowout", &shader_injection.tone_map_blowout},
        {"ColorGradeFlare", &shader_injection.tone_map_flare},
        {"FxBloom", &shader_injection.custom_bloom},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "ColorGradeTemperature",
            .binding = &shader_injection.custom_white_balance_temperature,
            .default_value = 50.f,
            .label = "Temperature",
            .section = "Color Grading",
            .tooltip = "Not in the original game. Warmer (higher) or cooler (lower) white. 50 = the game's own white (D65).",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type > 0.f; },
            .parse = [](float value) { return (value - 50.f) * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ColorGradeTint",
            .binding = &shader_injection.custom_white_balance_tint,
            .default_value = 50.f,
            .label = "Tint",
            .section = "Color Grading",
            .tooltip = "Not in the original game. Magenta (higher) or green (lower) white. 50 = the game's own white.",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type > 0.f; },
            .parse = [](float value) { return (value - 50.f) * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "FxHighlightBoost",
            .binding = &shader_injection.custom_highlight_boost,
            .default_value = 0.f,
            .label = "Highlight Boost",
            .section = "Effects",
            .tooltip = "Not in the original game. The game draws its sky capped near SDR white; this lifts near-white areas (sky, clouds) into HDR range. 0 = off.",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type > 0.f; },
            .parse = [](float value) { return value * 0.03f; },
        },
        new renodx::utils::settings::Setting{
            .key = "ForceDlssHdrInput",
            .binding = &force_dlss_hdr_input,
            .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
            .default_value = 1.f,
            .label = "DLSS HDR Input",
            .section = "Upscaling",
            .tooltip = "The recomp feeds DLSS the game's linear HDR scene but creates it in SDR mode, which clips highlights. "
                       "On: create DLSS with HDR input. Takes effect on the next game start.",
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
      {"SceneGradeStrength", 100.f},
      {"LutScaling", 0.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
      {"FxBloom", 50.f},
      {"FxHighlightBoost", 0.f},
      {"ColorGradeTemperature", 50.f},
      {"ColorGradeTint", 50.f},
  });
}

// Mirror of the recomp's DLSS bridge ABI (gpu/dlss_bridge/bbport_dlss_bridge.h), only as far as
// CreateFeature. Vulkan handles are kept opaque.
struct BbDlssFeature {
  uint32_t input_width;
  uint32_t input_height;
  uint32_t output_width;
  uint32_t output_height;
  int32_t quality;
  int32_t depth_inverted;
  uint32_t preset;
  int32_t hdr;
};

using BbDlssCreateFeature = int32_t (*)(void* command, const BbDlssFeature* feature);

struct BbDlssApi {
  uint32_t abi;
  void* configure;
  void* instance_extensions;
  void* device_extensions;
  void* initialize;
  BbDlssCreateFeature create_feature;
};

using BbDlssGetApi = const BbDlssApi* (*)();

BbDlssCreateFeature original_dlss_create_feature = nullptr;

int32_t DlssCreateFeatureWithHdrInput(void* command, const BbDlssFeature* feature) {
  BbDlssFeature hdr_feature = *feature;
  hdr_feature.hdr = 1;
  return original_dlss_create_feature(command, &hdr_feature);
}

renodx::utils::minhook::Function dlss_create_feature_hook = {
    BbDlssCreateFeature{nullptr},
    &DlssCreateFeatureWithHdrInput,
    &original_dlss_create_feature,
};
bool dlss_hook_installed = false;

#ifndef NDEBUG
// Debug builds only: <exe dir>\renodx-dev\driveclub-override.ini (Key=value lines) is applied to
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
      renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev" / "driveclub-override.ini";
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
    renodx::utils::settings::UpdateSetting(key, value);
    reshade::log::message(reshade::log::level::info, ("driveclub: dev override " + key + "=" + std::to_string(value)).c_str());
  }
}
#endif

void OnInitDevice(reshade::api::device* device) {
  if (dlss_hook_installed || force_dlss_hdr_input == 0.f) return;

  // The bridge is loaded before the device exists: the recomp queries its Vulkan extensions.
  HMODULE bridge = GetModuleHandleW(L"driveclub_dlss.dll");
  if (bridge == nullptr) return;
  auto get_api = reinterpret_cast<BbDlssGetApi>(GetProcAddress(bridge, "BbDlssGetApi"));
  if (get_api == nullptr) return;
  const BbDlssApi* api = get_api();
  if (api == nullptr || api->create_feature == nullptr) return;

  try {
    dlss_create_feature_hook.target = reinterpret_cast<void*>(api->create_feature);
    renodx::utils::minhook::Initialize();
    renodx::utils::minhook::Create(dlss_create_feature_hook);
    renodx::utils::minhook::Enable(dlss_create_feature_hook);
    dlss_hook_installed = true;
    reshade::log::message(reshade::log::level::info, "driveclub: DLSS is created with HDR input.");
  } catch (const std::exception& e) {
    reshade::log::message(reshade::log::level::warning, (std::string("driveclub: DLSS HDR hook failed: ") + e.what()).c_str());
  }
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for DRIVECLUB (PC recomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH: {
      if (!reshade::register_addon(h_module)) return FALSE;

      const char* bb_hdr = std::getenv("BB_HDR");
      hdr_output_enabled = bb_hdr != nullptr && std::string_view(bb_hdr) == "1";

      renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
      if (!hdr_output_enabled) {
        reshade::log::message(reshade::log::level::warning, "driveclub: BB_HDR is not 1, staying inactive.");
        break;
      }

      // The recomp's HDR output pass (replaced by output_0x4B878762) scales the frame by its own
      // paper white, which it reads from data\user\hdr.ini at start (launcher hdr_paper, Page Up /
      // Page Down in game). Host passes get no RenoDX constants, so the guest composite is scaled
      // against that paper white instead: scene white lands at Game Brightness, UI at paper white.
      shader_injection.custom_output_paper = 200.f;
      if (const char* user_directory = std::getenv("BB_GPU_USER_DIR"); user_directory != nullptr) {
        std::ifstream hdr_ini(std::filesystem::path(user_directory) / "hdr.ini");
        std::string line;
        while (std::getline(hdr_ini, line)) {
          if (!line.starts_with("paper=")) continue;
          if (const float paper_nits = std::strtof(line.c_str() + 6, nullptr); paper_nits > 0.f) {
            shader_injection.custom_output_paper = paper_nits;
          }
          break;
        }
      }
      reshade::log::message(reshade::log::level::info,
                            ("driveclub: recomp paper white " + std::to_string(shader_injection.custom_output_paper)).c_str());

      // The recomp already presents HDR10 (A2B10G10R10 + ST2084): leave the swapchain alone and
      // only upgrade the RGBA8 images between the game's final pass and the HDR output pass.
      renodx::mods::swapchain::SetUseHDR10(true);
      renodx::mods::swapchain::set_color_space = false;
      renodx::mods::swapchain::prevent_full_screen = false;
      renodx::mods::swapchain::force_borderless = false;
      // Guest display buffer (output size, storage capable) and its pre-UI (hudless) copy.
      renodx::mods::swapchain::resource_upgrade_infos.push_back({
          .old_format = reshade::api::format::r8g8b8a8_typeless,
          .new_format = reshade::api::format::r16g16b16a16_float,
          .usage_include = reshade::api::resource_usage::render_target | reshade::api::resource_usage::copy_dest,
      });
      // Presenter frames: fitted to the window at the game's aspect ratio, so either their width
      // or their height is the back buffer's. Never match on usage alone: the recomp drops storage
      // usage from sRGB guest textures too, and upgrading those makes every texture upload create a
      // transfer bridge image on the game's loading threads, which crashed the driver during load.
      constexpr auto BACK_BUFFER = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER;
      constexpr auto ANY = renodx::utils::resource::ResourceUpgradeInfo::ANY;
      for (const auto& [width, height] : {std::pair{BACK_BUFFER, ANY}, std::pair{ANY, BACK_BUFFER}}) {
        renodx::mods::swapchain::resource_upgrade_infos.push_back({
            .old_format = reshade::api::format::r8g8b8a8_typeless,
            .new_format = reshade::api::format::r16g16b16a16_float,
            .dimensions = {.width = width, .height = height, .depth = ANY},
            .usage_include = reshade::api::resource_usage::render_target,
            .usage_exclude = reshade::api::resource_usage::unordered_access,
        });
      }

      // Vulkan: guest pipelines carry their own push constants; append the injection after them.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;

      reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
#ifndef NDEBUG
      reshade::register_event<reshade::addon_event::present>(OnPresentDevOverride);
#endif
      break;
    }
    case DLL_PROCESS_DETACH:
      if (hdr_output_enabled) {
        reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
#ifndef NDEBUG
        reshade::unregister_event<reshade::addon_event::present>(OnPresentDevOverride);
#endif
        // On process exit (lpv_reserved set) the bridge may already be unmapped: leave it.
        if (dlss_hook_installed && lpv_reserved == nullptr) {
          renodx::utils::minhook::Disable(dlss_create_feature_hook);
          renodx::utils::minhook::Remove(dlss_create_feature_hook);
          renodx::utils::minhook::Uninitialize();
          dlss_hook_installed = false;
        }
      }
      renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
      reshade::unregister_addon(h_module);
      break;
  }

  if (hdr_output_enabled) {
    renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
    renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);
  }

  return TRUE;
}
