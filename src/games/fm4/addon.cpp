/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <algorithm>
#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <filesystem>
#include <fstream>
#include <span>
#include <string>
#include <system_error>
#include <vector>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/date.hpp"
#include "../../utils/detour.hpp"
#include "../../utils/hash.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/resource.hpp"
#include "../../utils/resource_upgrade.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "../../utils/xenos_spirv.hpp"
#include "./guest_shaders.h"
#include "./shared.h"

namespace {

ShaderInjectData shader_injection;
static_assert(sizeof(ShaderInjectData) == 64, "The presenter's pass has no push constant space left (shared.h).");

// The recomp presents HDR itself (present_hdr = true): an scRGB swapchain fed by its HDR output
// pass, which is replaced here. With an SDR swapchain the composites stay vanilla.
bool hdr_swapchain = false;

// The swap gamma pass reads the front buffer without its alpha, so it can't see the composites' marker
// (the HUD mask can: it reads a copy of the scene from before the HUD). The renderer records composite
// and swap gamma in this order on one thread, so whether the frame's scene is encoded moves along here.
std::atomic_bool composite_drawn = false;
std::atomic_bool scene_encoded = false;
// The command list of the last swap gamma pass: with a temporal upscaler the pass runs a second time in
// the same list, on the scene without the HUD.
std::atomic<reshade::api::command_list*> swap_gamma_command_list = nullptr;

// Composites drawn since the last swap gamma pass. With FXAA the recomp runs another pass instead.
std::atomic_uint32_t composites_since_swap_gamma = 0;
constexpr uint32_t MAX_COMPOSITES_WITHOUT_SWAP_GAMMA = 64;
// False while the HUD can't be told from the scene (MSAA or FXAA): the game is then shown as SDR.
std::atomic_bool hud_separable = true;

float road_reflection_setting = 0.5f;

// The recomp's own passes, which don't depend on the resolution. The composites are encoded only when all
// three have turned up and are replaced.
constexpr uint32_t SWAP_GAMMA_HASH = 0x0D4A3B76u;
constexpr uint32_t HUD_MASK_HASH = 0xE604A6D1u;
constexpr uint32_t HDR_OUTPUT_HASH = 0x13CD997Bu;
std::atomic_bool swap_gamma_found = false;
std::atomic_bool hud_mask_found = false;
std::atomic_bool hdr_output_found = false;

// The hashes the edited game shaders are given (see OnCreateShaderModule), whatever the recomp's translation was.
constexpr uint32_t COMPOSITE_HASH = 0x464D3443u;
constexpr uint32_t ROAD_SURFACE_HASH = 0x464D3452u;
std::atomic_uint32_t edited_composites = 0;
std::atomic_uint32_t edited_road_surfaces = 0;

renodx::mods::shader::CustomShaders CreateCustomShaders() {
  renodx::mods::shader::CustomShaders shaders = {__ALL_CUSTOM_SHADERS};
  for (auto& [hash, shader] : shaders) {
    switch (hash) {
      case HUD_MASK_HASH:
      case HDR_OUTPUT_HASH:
        break;
      case SWAP_GAMMA_HASH:
        shader.on_replace = [](reshade::api::command_list* cmd_list) {
          const bool first_in_frame = swap_gamma_command_list.exchange(cmd_list) != cmd_list;
          if (first_in_frame) {
            scene_encoded = composite_drawn.exchange(false);
            composites_since_swap_gamma = 0;
          }
          return scene_encoded.load();
        };
        break;
      default:
        break;
    }
  }
  shaders.emplace(
      COMPOSITE_HASH,
      renodx::mods::shader::CustomShader{
          .crc32 = COMPOSITE_HASH,
          .on_inject = [](reshade::api::command_list* cmd_list) {
            // Without a temporal upscaler the recomp copies the scene from before the HUD, which the HUD mask
            // needs, only from a single-sampled front buffer.
            auto* device = cmd_list->get_device();
            const auto& render_targets = renodx::utils::swapchain::GetRenderTargets(cmd_list);
            bool single_sampled = true;
            if (!render_targets.empty() && render_targets[0].handle != 0u) {
              const auto resource = device->get_resource_from_view(render_targets[0]);
              single_sampled = device->get_resource_desc(resource).texture.samples <= 1;
            }
            const bool separable = single_sampled && ++composites_since_swap_gamma <= MAX_COMPOSITES_WITHOUT_SWAP_GAMMA;
            if (hud_separable.exchange(separable) && !separable && hdr_swapchain) {
              reshade::log::message(reshade::log::level::warning, "fm4: MSAA or post AA is on, the game is shown as SDR.");
            }
            const bool encode = hdr_swapchain && separable && swap_gamma_found && hud_mask_found && hdr_output_found;
            shader_injection.hdr_output = (encode ? 1.f : 0.f);
            return true;
          },
          .on_drawn = [](reshade::api::command_list*) { composite_drawn = shader_injection.hdr_output != 0.f; },
      });
  shaders.emplace(
      ROAD_SURFACE_HASH,
      renodx::mods::shader::CustomShader{
          .crc32 = ROAD_SURFACE_HASH,
          .on_inject = [](reshade::api::command_list*) {
            const bool vanilla = !hdr_swapchain || shader_injection.tone_map_type == 0.f;
            shader_injection.road_reflection = (vanilla ? 1.f : road_reflection_setting);
            return true;
          },
      });
  return shaders;
}

renodx::mods::shader::CustomShaders custom_shaders = CreateCustomShaders();

// Neutral: the SDR range is the game's own grade.
void ApplyRecommendedLook() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 1.f},
      {"HighlightRange", 100.f},
      {"Warmth", 0.f},
      {"RoadReflection", 50.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
  });
}

// The default look of the add-on's first version (for 0.3.3): brighter midtones and more colour.
void ApplyBrighterLook() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 1.f},
      {"HighlightRange", 100.f},
      {"Warmth", 0.f},
      {"RoadReflection", 50.f},
      {"ColorGradeExposure", 1.25f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 55.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 58.f},
      {"ColorGradeHighlightSaturation", 52.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
  });
}

renodx::utils::settings::Settings settings = renodx::templates::settings::JoinSettings({
    {
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Recommended",
            .section = "Options",
            .group = "button-line-0",
            .tooltip = "The original's midtones and colour with real highlights (brightness levels are left alone).",
            .on_change = &ApplyRecommendedLook,
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Brighter",
            .section = "Options",
            .group = "button-line-0",
            .tooltip = "The look of this add-on's first version: brighter midtones and more colour than the original.",
            .on_change = &ApplyBrighterLook,
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "The game is presenting SDR: start it with present_hdr = true (fm4_static_recomp.toml) and Windows HDR on.",
            .section = "Status",
            .tint = 0xFF5F5F,
            .is_visible = []() { return !hdr_swapchain; },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "Shown as SDR: this version of the recomp has shaders the add-on doesn't know.",
            .section = "Status",
            .tint = 0xFF5F5F,
            .is_visible = []() {
              return hdr_swapchain && (edited_composites == 0 || !swap_gamma_found || !hdr_output_found);
            },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "Shown as SDR: MSAA or post AA is on. Set SHOWROOM MSAA, RACE MSAA and POST AA to OFF (F6, GRAPHICS).",
            .section = "Status",
            .tint = 0xFF5F5F,
            .is_visible = []() { return hdr_swapchain && !hud_separable; },
        },
    },
    renodx::templates::settings::CreateDefaultSettings({
        {"ToneMapType", {.binding = &shader_injection.tone_map_type}},
        {"ToneMapPeakNits", {.binding = &shader_injection.peak_white_nits}},
        {"ToneMapGameNits", {.binding = &shader_injection.diffuse_white_nits}},
        {"ToneMapUINits", {.binding = &shader_injection.graphics_white_nits}},
        {"ColorGradeExposure", {.binding = &shader_injection.tone_map_exposure}},
        {"ColorGradeHighlights", {.binding = &shader_injection.tone_map_highlights}},
        {"ColorGradeShadows", {.binding = &shader_injection.tone_map_shadows}},
        {"ColorGradeContrast", {.binding = &shader_injection.tone_map_contrast}},
        {"ColorGradeSaturation", {.binding = &shader_injection.tone_map_saturation}},
        {"ColorGradeHighlightSaturation", {.binding = &shader_injection.tone_map_highlight_saturation}},
        {"ColorGradeBlowout", {.binding = &shader_injection.tone_map_blowout}},
        {"ColorGradeFlare", {.binding = &shader_injection.tone_map_flare}},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "HighlightRange",
            .binding = &shader_injection.highlight_range,
            .default_value = 100.f,
            .label = "Highlight Range",
            .section = "Color Grading",
            .tooltip = "How much of the light the game clips at SDR white is restored. 0 keeps the SDR range.",
            .is_enabled = []() { return shader_injection.tone_map_type != 0.f; },
            .parse = [](float value) { return value * 0.01f; },
        },
        new renodx::utils::settings::Setting{
            .key = "Warmth",
            .binding = &shader_injection.tone_map_warmth,
            .default_value = 0.f,
            .label = "Warmth",
            .section = "Color Grading",
            .tooltip = "Warms the scene's white without changing its brightness. The HUD and menus stay as they are. 0 is the game's own.",
            .is_enabled = []() { return shader_injection.tone_map_type != 0.f; },
            .parse = [](float value) { return value * 0.01f; },
        },
        new renodx::utils::settings::Setting{
            .key = "RoadReflection",
            .binding = &road_reflection_setting,
            .default_value = 50.f,
            .label = "Road Reflection",
            .section = "Color Grading",
            .tooltip = "Strength of the sun and sky reflection on roads, their lines and shoulders. 100 is the game's own.",
            .is_enabled = []() { return shader_injection.tone_map_type != 0.f; },
            .parse = [](float value) { return value * 0.01f; },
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
      {"HighlightRange", 100.f},
      {"Warmth", 0.f},
      {"RoadReflection", 100.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
  });
}

void OnResetCommandList(reshade::api::command_list* cmd_list) {
  reshade::api::command_list* expected = cmd_list;
  swap_gamma_command_list.compare_exchange_strong(expected, nullptr);
}

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool resize) {
  const auto color_space = swapchain->get_color_space();
  hdr_swapchain = color_space == reshade::api::color_space::extended_srgb_linear
                  || color_space == reshade::api::color_space::hdr10_st2084;
  reshade::log::message(reshade::log::level::info,
                        (std::string("fm4: swapchain color space ") + std::to_string(static_cast<uint32_t>(color_space))
                         + (hdr_swapchain ? ", HDR output" : ", SDR output"))
                            .c_str());
}

// The presenter's HDR stand-in (B8G8R8A8 at the swapchain's size, written through a UNORM view and
// sampled through an sRGB one) would cut the composites' 10-bit HDR codes to 8 bits.
std::vector<renodx::utils::resource::ResourceUpgradeInfo> resource_upgrade_infos = {
    {
        .old_format = reshade::api::format::b8g8r8a8_unorm,
        .new_format = reshade::api::format::r16g16b16a16_float,
        .dimensions = {
            .width = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
            .height = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
        },
        .usage_include = reshade::api::resource_usage::render_target | reshade::api::resource_usage::shader_resource,
    },
    {
        .old_format = reshade::api::format::b8g8r8a8_typeless,
        .new_format = reshade::api::format::r16g16b16a16_float,
        .dimensions = {
            .width = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
            .height = renodx::utils::resource::ResourceUpgradeInfo::BACK_BUFFER,
        },
        .usage_include = reshade::api::resource_usage::render_target | reshade::api::resource_usage::shader_resource,
    },
};

// VkShaderModuleCreateInfo, so that the add-on doesn't need Vulkan's headers.
struct ShaderModuleCreateInfo {
  uint32_t type;
  const void* next;
  uint32_t flags;
  size_t code_size;
  const uint32_t* code;
};
using CreateShaderModule = int32_t(__stdcall*)(void* device, const ShaderModuleCreateInfo* create_info, const void* allocator, uint64_t* shader_module);
CreateShaderModule original_create_shader_module = nullptr;

// Edits the game's shaders before ReShade and the driver see them, so the pipelines stay the game's own. The edited
// code gets a fixed hash, under which RenoDX passes it the settings.
int32_t __stdcall OnCreateShaderModule(
    void* device, const ShaderModuleCreateInfo* create_info, const void* allocator, uint64_t* shader_module) {
  const std::span code(create_info->code, create_info->code_size / sizeof(uint32_t));
  switch (renodx::utils::hash::ComputeCRC32(reinterpret_cast<const uint8_t*>(code.data()), code.size_bytes())) {
    case SWAP_GAMMA_HASH: swap_gamma_found = true; break;
    case HUD_MASK_HASH:   hud_mask_found = true; break;
    case HDR_OUTPUT_HASH: hdr_output_found = true; break;
    default:              break;
  }

  renodx::utils::xenos_spirv::GuestShader shader(code);
  std::vector<uint32_t> edited;
  if (shader.fingerprint != 0) {
    const auto composite = std::ranges::lower_bound(fm4::COMPOSITES, shader.fingerprint, {}, &fm4::Composite::fingerprint);
    const auto road_surface = std::ranges::lower_bound(fm4::ROAD_SURFACES, shader.fingerprint, {}, &fm4::RoadSurface::fingerprint);
    if (composite != fm4::COMPOSITES.end() && composite->fingerprint == shader.fingerprint) {
      const std::span<const uint8_t> tail = __composite_tail;
      edited = shader.AppendTail(
          std::span(reinterpret_cast<const uint32_t*>(tail.data()), tail.size() / sizeof(uint32_t)),
          {.constant_index = composite->constant_index, .register_store = composite->register_store},
          COMPOSITE_HASH);
      if (edited.empty()) {
        reshade::log::message(reshade::log::level::warning, "fm4: a composite isn't as expected, its scenes are shown as SDR.");
      } else if (++edited_composites == 1) {
        reshade::log::message(reshade::log::level::info, "fm4: first composite edited.");
      }
    } else if (road_surface != fm4::ROAD_SURFACES.end() && road_surface->fingerprint == shader.fingerprint) {
      constexpr uint32_t W = 3;
      edited = shader.ScaleConstant(
          road_surface->constant_index, W, offsetof(ShaderInjectData, road_reflection), ROAD_SURFACE_HASH);
      if (edited.empty()) {
        reshade::log::message(reshade::log::level::warning, "fm4: a road surface isn't as expected, it stays vanilla.");
      } else if (++edited_road_surfaces == 1) {
        reshade::log::message(reshade::log::level::info, "fm4: first road surface edited.");
      }
    }
  }
  if (edited.empty()) return original_create_shader_module(device, create_info, allocator, shader_module);
  auto edited_create_info = *create_info;
  edited_create_info.code_size = edited.size() * sizeof(uint32_t);
  edited_create_info.code = edited.data();
  return original_create_shader_module(device, &edited_create_info, allocator, shader_module);
}

void OnInitDevice(reshade::api::device* device) {
  const bool upgrades_set = renodx::utils::resource::upgrade::SetUpgradeInfos(device, resource_upgrade_infos);
  reshade::log::message(upgrades_set ? reshade::log::level::info : reshade::log::level::error,
                        upgrades_set ? "fm4: HDR stand-in upgrade armed." : "fm4: HDR stand-in upgrade not set.");

  if (device->get_api() != reshade::api::device_api::vulkan || original_create_shader_module != nullptr) return;
  const auto get_device_proc_address = reinterpret_cast<void*(__stdcall*)(void*, const char*)>(
      GetProcAddress(reshade::internal::get_reshade_module_handle(), "vkGetDeviceProcAddr"));
  if (get_device_proc_address == nullptr) {
    reshade::log::message(reshade::log::level::error, "fm4: ReShade has no vkGetDeviceProcAddr, the game is shown as SDR.");
    return;
  }
  original_create_shader_module = reinterpret_cast<CreateShaderModule>(
      get_device_proc_address(reinterpret_cast<void*>(device->get_native()), "vkCreateShaderModule"));
  try {
    renodx::utils::detour::Install(std::array{
        renodx::utils::detour::Function(&original_create_shader_module, &OnCreateShaderModule),
    });
  } catch (const std::exception& error) {
    original_create_shader_module = nullptr;
    reshade::log::message(reshade::log::level::error, (std::string("fm4: shader hook failed: ") + error.what()).c_str());
  }
}

// Test aid: with a <exe dir>\renodx-dev folder present at launch, fm4-override.ini in it (Key=value
// lines) is applied to the live settings when it changes, so unattended captures can compare settings.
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
  const auto path = renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev" / "fm4-override.ini";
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
    reshade::log::message(reshade::log::level::info, ("fm4: dev override " + key + "=" + std::to_string(value)).c_str());
  }
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Forza Motorsport 4 (PC static recomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      // Vulkan: the presenter's HDR output layout already has push constants; append after them.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      if (original_create_shader_module != nullptr) {
        renodx::utils::detour::Uninstall(std::array{
            renodx::utils::detour::Function(
                &original_create_shader_module, &OnCreateShaderModule,
                renodx::utils::detour::ThreadPolicy::CALLER_GUARANTEES_QUIESCENCE),
        });
      }
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::unregister_event<reshade::addon_event::reset_command_list>(OnResetCommandList);
      reshade::unregister_event<reshade::addon_event::present>(OnPresentDevOverride);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::utils::resource::Use(fdw_reason);
  renodx::utils::swapchain::Use(fdw_reason);
  renodx::utils::resource::upgrade::Use(fdw_reason);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  // After the utilities: their init_device handlers create the per-device data SetUpgradeInfos fills.
  if (fdw_reason == DLL_PROCESS_ATTACH) {
    reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
    reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
    reshade::register_event<reshade::addon_event::reset_command_list>(OnResetCommandList);
    std::error_code error;
    if (std::filesystem::is_directory(renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev", error)) {
      reshade::register_event<reshade::addon_event::present>(OnPresentDevOverride);
    }
  } else if (fdw_reason == DLL_PROCESS_DETACH) {
    reshade::unregister_addon(h_module);
  }

  return TRUE;
}
