/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID                   ImU64
#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <filesystem>
#include <format>
#include <fstream>
#include <span>
#include <string>
#include <system_error>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/date.hpp"
#include "../../utils/detour.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"
#include "./spirv_patch.hpp"

namespace {

ShaderInjectData shader_injection;

// Shaders patched so far, by spirv_patch::Kind.
std::array<std::atomic_uint32_t, 5> patched_shaders = {};

renodx::utils::settings::Settings settings = renodx::templates::settings::JoinSettings({
    {
        new renodx::utils::settings::Setting{
            .key = "ToneMapType",
            .binding = &shader_injection.tone_map_type,
            .value_type = renodx::utils::settings::SettingValueType::INTEGER,
            .default_value = 1.f,
            .label = "Tone Mapper",
            .section = "Tone Mapping",
            .tooltip = "Vanilla clips at SDR white, as the game does. HDR keeps the light its 8-bit scene threw away.",
            .labels = {"Vanilla", "HDR"},
        },
        // A Vulkan swapchain's colour space is fixed when it is created, so SDR output stays in the HDR10 swapchain
        // with the peak held at game brightness.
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
        {"ToneMapGammaCorrection", {.binding = &shader_injection.gamma_correction}},
        {"ColorGradeExposure", {.binding = &shader_injection.tone_map_exposure}},
        {"ColorGradeHighlights", {.binding = &shader_injection.tone_map_highlights}},
        {"ColorGradeShadows", {.binding = &shader_injection.tone_map_shadows}},
        {"ColorGradeContrast", {.binding = &shader_injection.tone_map_contrast}},
        {"ColorGradeSaturation", {.binding = &shader_injection.tone_map_saturation}},
        {"ColorGradeFlare", {.binding = &shader_injection.tone_map_flare}},
        {"ColorGradeBlowout", {.binding = &shader_injection.tone_map_blowout, .default_value = 50.f}},
    }),
    {
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "SpeedBreaker 0.2.8: needs HDR Output off and Internal Resolution above 1x.",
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
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 0.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeFlare", 0.f},
  });
}

// The console's colour surfaces of the 1280 pitch, at host resolution: the only render targets wider than 1280 in this
// format. Everything the game draws above SDR white is lost here in the original.
bool OnCreateResource(
    reshade::api::device* device,
    reshade::api::resource_desc& desc,
    reshade::api::subresource_data* initial_data,
    reshade::api::resource_usage initial_state) {
  if (desc.type != reshade::api::resource_type::texture_2d) return false;
  if (desc.texture.format != reshade::api::format::r8g8b8a8_unorm) return false;
  if (desc.texture.width <= renodx_custom::spirv_patch::SCENE_PITCH) return false;
  if ((desc.usage & reshade::api::resource_usage::render_target) == 0) return false;
  desc.texture.format = reshade::api::format::r16g16b16a16_float;
  reshade::log::message(
      reshade::log::level::info,
      std::format("nfsmw: scene target {}x{} upgraded to R16G16B16A16_FLOAT", desc.texture.width, desc.texture.height).c_str());
  return true;
}

bool OnCreateResourceView(
    reshade::api::device* device,
    reshade::api::resource resource,
    reshade::api::resource_usage usage_type,
    reshade::api::resource_view_desc& desc) {
  if (resource.handle == 0 || desc.format != reshade::api::format::r8g8b8a8_unorm) return false;
  const auto resource_desc = device->get_resource_desc(resource);
  if (resource_desc.type != reshade::api::resource_type::texture_2d) return false;
  if (resource_desc.texture.format != reshade::api::format::r16g16b16a16_float) return false;
  desc.format = reshade::api::format::r16g16b16a16_float;
  return true;
}

// VkShaderModuleCreateInfo.
struct ShaderModuleCreateInfo {
  uint32_t type;
  const void* next;
  uint32_t flags;
  size_t code_size;
  const uint32_t* code;
};

using CreateShaderModule = int32_t(__stdcall*)(void* device, const ShaderModuleCreateInfo* create_info, const void* allocator, uint64_t* shader_module);
CreateShaderModule original_create_shader_module = nullptr;

int32_t __stdcall OnCreateShaderModule(void* device, const ShaderModuleCreateInfo* create_info, const void* allocator, uint64_t* shader_module) {
  auto kind = renodx_custom::spirv_patch::Kind::NONE;
  const auto patched = renodx_custom::spirv_patch::Patch(
      std::span(create_info->code, create_info->code_size / sizeof(uint32_t)), &kind);
  if (!patched.has_value()) return original_create_shader_module(device, create_info, allocator, shader_module);

  const auto kind_index = static_cast<size_t>(kind);
  if (patched_shaders[kind_index].fetch_add(1) == 0) {
    static constexpr std::array KIND_NAMES = {"none", "game pixel", "resolve", "present tone", "present scale"};
    reshade::log::message(reshade::log::level::info, std::format("nfsmw: first {} shader patched", KIND_NAMES[kind_index]).c_str());
  }
  auto patched_create_info = *create_info;
  patched_create_info.code_size = patched->size() * sizeof(uint32_t);
  patched_create_info.code = patched->data();
  return original_create_shader_module(device, &patched_create_info, allocator, shader_module);
}

// The shaders are changed as modules, not in create_pipeline: ReShade rebuilds a changed Vulkan pipeline from its own
// description, which has no primitive restart (the game's strips need it) and no variable rate shading.
void OnInitDevice(reshade::api::device* device) {
  if (device->get_api() != reshade::api::device_api::vulkan || original_create_shader_module != nullptr) return;
  const auto get_device_proc_address = reinterpret_cast<void*(__stdcall*)(void*, const char*)>(
      GetProcAddress(reshade::internal::get_reshade_module_handle(), "vkGetDeviceProcAddr"));
  if (get_device_proc_address == nullptr) {
    reshade::log::message(reshade::log::level::error, "nfsmw: ReShade has no vkGetDeviceProcAddr, shaders stay vanilla");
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
    reshade::log::message(reshade::log::level::error, std::format("nfsmw: shader hook failed: {}", error.what()).c_str());
  }
}

// Testing aid: with RENODX_NFSMW_LIVE=<file> set, its Key=value lines are applied to the settings whenever it changes,
// so one unattended run can compare peaks and looks on the same scene.
void OnPresent(
    reshade::api::command_queue* queue,
    reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect,
    const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count,
    const reshade::api::rect* dirty_rects) {
  static uint32_t frame = 0;
  static std::filesystem::file_time_type applied_time;
  if (++frame % 30 != 0) return;
  const std::filesystem::path path = std::getenv("RENODX_NFSMW_LIVE");
  std::error_code error;
  const auto write_time = std::filesystem::last_write_time(path, error);
  if (error || write_time == applied_time) return;
  applied_time = write_time;
  std::ifstream file(path);
  std::string line;
  while (std::getline(file, line)) {
    const auto separator = line.find('=');
    if (separator == std::string::npos) continue;
    renodx::utils::settings::UpdateSetting(line.substr(0, separator), std::strtof(line.c_str() + separator + 1, nullptr));
    reshade::log::message(reshade::log::level::info, std::format("nfsmw: live setting {}", line).c_str());
  }
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Need for Speed Most Wanted 2005 (SpeedBreaker)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      // SpeedBreaker presents an 8-bit SDR swapchain: its last pass and its own menus draw into an RGBA16F stand-in,
      // and the proxy encodes that for the HDR10 swapchain.
      renodx::mods::swapchain::SetUseHDR10(true);
      renodx::mods::swapchain::use_resource_cloning = true;
      renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;
      renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;
      renodx::mods::swapchain::swapchain_proxy_compatibility_mode = false;

      reshade::register_event<reshade::addon_event::create_resource>(OnCreateResource);
      reshade::register_event<reshade::addon_event::create_resource_view>(OnCreateResourceView);
      reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
      if (std::getenv("RENODX_NFSMW_LIVE") != nullptr) {
        reshade::register_event<reshade::addon_event::present>(OnPresent);
      }
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::present>(OnPresent);
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      if (original_create_shader_module != nullptr) {
        renodx::utils::detour::Uninstall(std::array{
            renodx::utils::detour::Function(
                &original_create_shader_module, &OnCreateShaderModule,
                renodx::utils::detour::ThreadPolicy::CALLER_GUARANTEES_QUIESCENCE),
        });
      }
      reshade::unregister_event<reshade::addon_event::create_resource_view>(OnCreateResourceView);
      reshade::unregister_event<reshade::addon_event::create_resource>(OnCreateResource);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);

  if (fdw_reason == DLL_PROCESS_DETACH) {
    reshade::unregister_addon(h_module);
  }

  return TRUE;
}
