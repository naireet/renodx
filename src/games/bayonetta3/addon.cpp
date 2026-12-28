/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID                   ImU64
#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <exception>
#include <filesystem>
#include <format>
#include <fstream>
#include <mutex>
#include <sstream>
#include <shared_mutex>
#include <string>
#include <system_error>
#include <vector>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/bitwise.hpp"
#include "../../utils/data.hpp"
#include "../../utils/date.hpp"
#include "../../utils/detour.hpp"
#include "../../utils/hash.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/resource.hpp"
#include "../../utils/resource_upgrade.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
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
            .tooltip = "Vanilla keeps the game's SDR curve. HDR extends its shoulder to peak brightness.",
            .labels = {"Vanilla", "HDR"},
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
        // The scene grade (include/renodx.glsl, in the FXAA stage before the HUD and menus draw). Shown in every
        // settings mode: there is no tone mapper choice to hide them behind.
        {"ColorGradeExposure", {.binding = &shader_injection.color_grade_exposure, .is_visible = [] { return true; }}},
        {"ColorGradeHighlights", {.binding = &shader_injection.color_grade_highlights, .is_visible = [] { return true; }}},
        {"ColorGradeShadows", {.binding = &shader_injection.color_grade_shadows, .is_visible = [] { return true; }}},
        {"ColorGradeContrast", {.binding = &shader_injection.color_grade_contrast}},
        {"ColorGradeSaturation", {.binding = &shader_injection.color_grade_saturation}},
        {"ColorGradeHighlightSaturation", {.binding = &shader_injection.color_grade_highlight_saturation, .is_visible = [] { return true; }}},
        {"ColorGradeBlowout", {.binding = &shader_injection.color_grade_blowout, .is_visible = [] { return true; }}},
        {"ColorGradeFlare", {.binding = &shader_injection.color_grade_flare, .is_visible = [] { return true; }}},
    }),
    {
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Recommended",
            .section = "Options",
            .group = "button-line-0",
            .tooltip = "The tested look: HDR tone mapping with the game's own grade (every color grading slider neutral)."
                       "\nLeaves brightness (peak, game and UI nits) and gamma correction untouched.",
            .on_change = []() {
              renodx::utils::settings::UpdateSettings({
                  {"ToneMapType", 1.f},
                  {"OutputMode", 1.f},
                  {"ColorGradeExposure", 1.f},
                  {"ColorGradeHighlights", 50.f},
                  {"ColorGradeShadows", 50.f},
                  {"ColorGradeContrast", 50.f},
                  {"ColorGradeSaturation", 50.f},
                  {"ColorGradeHighlightSaturation", 50.f},
                  {"ColorGradeBlowout", 0.f},
                  {"ColorGradeFlare", 0.f},
              });
            },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Reset All",
            .section = "Options",
            .group = "button-line-0",
            .tooltip = "Every setting back to its default, brightness included.",
            .on_change = []() { renodx::utils::settings::ResetSettings(); },
        },
    },
    {
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "B3-Express 0.5.0. Works with its pipeline libraries and shader preparation on.",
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

// The tone map and FXAA stages are swapped as modules, by the CRC32 of the recomp's SPIR-V. B3-Express makes every
// stage with vkCreateShaderModule, at draws and in its shader preparation workers, and links them through pipeline
// libraries, which RenoDX's pipeline replacement does not follow; its preparation compiles the replacements into the
// driver's cache like any other stage.
int32_t __stdcall OnCreateShaderModule(void* device, const ShaderModuleCreateInfo* create_info, const void* allocator, uint64_t* shader_module) {
  const auto original_hash = renodx::utils::hash::ComputeCRC32(
      reinterpret_cast<const uint8_t*>(create_info->code), create_info->code_size);
  const auto custom_shader = custom_shaders.find(original_hash);
  if (custom_shader == custom_shaders.end()) return original_create_shader_module(device, create_info, allocator, shader_module);

  auto replacement_create_info = *create_info;
  replacement_create_info.code_size = custom_shader->second.code.size();
  replacement_create_info.code = reinterpret_cast<const uint32_t*>(custom_shader->second.code.data());
  const auto result = original_create_shader_module(device, &replacement_create_info, allocator, shader_module);
  reshade::log::message(
      reshade::log::level::info,
      std::format("bayonetta3: stage 0x{:08X} replaced as a module, result {}", original_hash, result).c_str());
  return result;
}

// The guest pipeline layouts' one push constant range (32 bytes, every graphics stage) is widened by ShaderInjectData,
// and the add-on pushes it after each of the guest's pushes with that layout, so the replaced stages read the
// settings live (include/injection_members.glsl). Push constant contents outlive pipeline binds with the same layout.
constexpr uint32_t GUEST_PUSH_DWORDS = 8;
constexpr uint32_t INJECTION_DWORDS = sizeof(ShaderInjectData) / sizeof(uint32_t);

struct WidenedLayouts {
  std::shared_mutex mutex;
  std::vector<uint64_t> handles;
};
WidenedLayouts widened_layouts;
thread_local std::vector<reshade::api::pipeline_layout_param> widened_layout_params;

bool OnCreatePipelineLayout(reshade::api::device* device, uint32_t& param_count, reshade::api::pipeline_layout_param*& params) {
  if (device->get_api() != reshade::api::device_api::vulkan) return false;
  int32_t push_index = -1;
  for (uint32_t index = 0; index < param_count; ++index) {
    if (params[index].type != reshade::api::pipeline_layout_param_type::push_constants) continue;
    if (push_index != -1) return false;
    push_index = static_cast<int32_t>(index);
  }
  if (push_index == -1) return false;
  const auto& guest_range = params[push_index].push_constants;
  if (guest_range.binding != 0 || guest_range.count != GUEST_PUSH_DWORDS) return false;
  if (!renodx::utils::bitwise::HasAnyFlag(guest_range.visibility, reshade::api::shader_stage::pixel)) return false;

  widened_layout_params.assign(params, params + param_count);
  widened_layout_params[push_index].push_constants.count = GUEST_PUSH_DWORDS + INJECTION_DWORDS;
  params = widened_layout_params.data();
  return true;
}

void OnInitPipelineLayout(
    reshade::api::device* device,
    uint32_t param_count,
    const reshade::api::pipeline_layout_param* params,
    reshade::api::pipeline_layout layout) {
  for (uint32_t index = 0; index < param_count; ++index) {
    if (params[index].type != reshade::api::pipeline_layout_param_type::push_constants) continue;
    if (params[index].push_constants.binding != 0 || params[index].push_constants.count != GUEST_PUSH_DWORDS + INJECTION_DWORDS) continue;
    const std::unique_lock lock(widened_layouts.mutex);
    widened_layouts.handles.push_back(layout.handle);
    reshade::log::message(
        reshade::log::level::info,
        std::format("bayonetta3: guest pipeline layout 0x{:X} carries the settings at offset {}", layout.handle, GUEST_PUSH_DWORDS * 4).c_str());
    return;
  }
}

void OnDestroyPipelineLayout(reshade::api::device* device, reshade::api::pipeline_layout layout) {
  const std::unique_lock lock(widened_layouts.mutex);
  std::erase(widened_layouts.handles, layout.handle);
}

void OnPushConstants(
    reshade::api::command_list* cmd_list,
    reshade::api::shader_stage stages,
    reshade::api::pipeline_layout layout,
    uint32_t layout_param,
    uint32_t first,
    uint32_t count,
    const void* values) {
  if (first >= GUEST_PUSH_DWORDS) return;
  {
    const std::shared_lock lock(widened_layouts.mutex);
    if (std::ranges::find(widened_layouts.handles, layout.handle) == widened_layouts.handles.end()) return;
  }
  cmd_list->push_constants(stages, layout, layout_param, GUEST_PUSH_DWORDS, INJECTION_DWORDS, &shader_injection);
}

void OnInitDevice(reshade::api::device* device) {
  if (device->get_api() != reshade::api::device_api::vulkan || original_create_shader_module != nullptr) return;
#ifndef NDEBUG
  // Debug A/B: RENODX_BAYO3_NO_MODULES=1 keeps the game's tone maps.
  if (std::getenv("RENODX_BAYO3_NO_MODULES") != nullptr) return;
#endif
  const auto get_device_proc_address = reinterpret_cast<void*(__stdcall*)(void*, const char*)>(
      GetProcAddress(reshade::internal::get_reshade_module_handle(), "vkGetDeviceProcAddr"));
  if (get_device_proc_address == nullptr) {
    reshade::log::message(reshade::log::level::error, "bayonetta3: ReShade has no vkGetDeviceProcAddr, tone maps stay vanilla");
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
    reshade::log::message(reshade::log::level::error, std::format("bayonetta3: shader hook failed: {}", error.what()).c_str());
  }
}

// The window textures become RGBA16 UNORM, not float: the game's menus and HUD blend over them (alpha-over, additive and
// reverse-subtract, RGB only) and need the 8-bit target's clamp to 0..1. Light above 1.0 rides in alpha
// (fxaa_0x38ED1583.frag.vk.glsl) and the swapchain proxy restores it. No typeless anywhere: ReShade's Vulkan backend
// creates R16G16B16A16 typeless as SFLOAT, which would reinterpret the UNORM writes.
#define WINDOW_VIEW_UPGRADE(source, destination)                                                                   \
  {{reshade::api::resource_usage::shader_resource, reshade::api::format::source}, reshade::api::format::destination}, \
      {{reshade::api::resource_usage::unordered_access, reshade::api::format::source}, reshade::api::format::destination}, \
      {{reshade::api::resource_usage::render_target, reshade::api::format::source}, reshade::api::format::destination}
const renodx::utils::resource::ResourceViewUpgradeMap WINDOW_VIEW_UPGRADES = {
    WINDOW_VIEW_UPGRADE(r16g16b16a16_unorm, r16g16b16a16_unorm),
    WINDOW_VIEW_UPGRADE(r8g8b8a8_typeless, r16g16b16a16_unorm),
    WINDOW_VIEW_UPGRADE(r8g8b8a8_unorm, r16g16b16a16_unorm),
    WINDOW_VIEW_UPGRADE(r8g8b8a8_unorm_srgb, r16g16b16a16_unorm),
};

// RenoDX redirects the game's blit to the swapchain into the back buffer's clone. The window texture is a mutable
// image (reported as typeless), so the redirect treats an RGBA16F clone as copy-compatible and copies its UNORM bits
// as half floats. A clone in the same RGBA16 UNORM format makes that copy exact; the proxy samples the codes and the
// alpha carrier from it. Runs after the swapchain mod's init_device, before any swapchain exists.
void OnInitDeviceSwapChainClone(reshade::api::device* device) {
  auto* swapchain_data = renodx::utils::data::Get<renodx::mods::swapchain::DeviceData>(device);
  if (swapchain_data == nullptr) return;
  swapchain_data->swap_chain_clone_info.new_format = reshade::api::format::r16g16b16a16_unorm;
  swapchain_data->swap_chain_clone_info.view_upgrades = {
      WINDOW_VIEW_UPGRADE(b8g8r8a8_typeless, r16g16b16a16_unorm),
      WINDOW_VIEW_UPGRADE(b8g8r8a8_unorm, r16g16b16a16_unorm),
      WINDOW_VIEW_UPGRADE(b8g8r8a8_unorm_srgb, r16g16b16a16_unorm),
      WINDOW_VIEW_UPGRADE(r16g16b16a16_unorm, r16g16b16a16_unorm),
  };
}
#undef WINDOW_VIEW_UPGRADE

// The guest window textures are upgraded at creation (the rule in DllMain). One that rule missed, such as another
// guest window size or a wider aspect ratio, is cloned the first time it is blitted to the swapchain: it shows that
// one frame in SDR and HDR from then on.
renodx::utils::resource::ResourceUpgradeInfo missed_window_texture_target = {
    .new_format = reshade::api::format::r16g16b16a16_unorm,
    .view_upgrades = WINDOW_VIEW_UPGRADES,
    .use_resource_view_cloning_and_upgrade = true,
};

bool OnCopyTextureRegion(
    reshade::api::command_list* cmd_list,
    reshade::api::resource source,
    uint32_t source_subresource,
    const reshade::api::subresource_box* source_box,
    reshade::api::resource dest,
    uint32_t dest_subresource,
    const reshade::api::subresource_box* dest_box,
    reshade::api::filter_mode filter) {
  if (source.handle == 0u || !renodx::utils::swapchain::IsBackBuffer(dest)) return false;
#ifndef NDEBUG
  if (std::getenv("RENODX_BAYO3_NO_UPGRADE") != nullptr) return false;
#endif
  reshade::api::resource_desc missed_desc = {};
  renodx::utils::resource::UpdateResourceInfo(source, [&missed_desc](renodx::utils::resource::ResourceInfo* info) {
    if (info->upgraded || info->clone_enabled || info->clone_target != nullptr) return;
    if (info->desc.texture.format != reshade::api::format::r8g8b8a8_typeless
        && info->desc.texture.format != reshade::api::format::r8g8b8a8_unorm) {
      return;
    }
    info->clone_target = &missed_window_texture_target;
    missed_desc = info->desc;
  });
  if (missed_desc.type == reshade::api::resource_type::unknown) return false;
  renodx::utils::resource::upgrade::GetResourceClone(
      source,
      {
          .require_enabled = false,
          .allow_create = true,
          .activate = true,
      });
  reshade::log::message(
      reshade::log::level::warning,
      std::format("bayonetta3: window texture {}x{} missed at creation, cloned at its first present",
                  missed_desc.texture.width, missed_desc.texture.height)
          .c_str());
  return false;
}

#ifndef NDEBUG
// Debug builds only: <exe dir>\renodx-dev\bayonetta3-override.ini (Key=value lines) is applied to the
// live settings when it changes, so unattended captures can A/B settings without the overlay.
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
      renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev" / "bayonetta3-override.ini";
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
    reshade::log::message(reshade::log::level::info,
                          ("bayonetta3: dev override " + key + "=" + std::to_string(value)).c_str());
  }
}

// Debug builds only: the frame topology behind the alternating SDR-capped frames. Logs every large RGBA8 render
// target as it is created (with the back buffer's size at that moment and whether it was upgraded) and, for the
// first presents and whenever it changes, which image the recomp blits into the swapchain.
std::atomic<uint32_t> debug_presents = 0;

void OnInitResourceTopology(
    reshade::api::device* device,
    const reshade::api::resource_desc& desc,
    const reshade::api::subresource_data* initial_data,
    reshade::api::resource_usage initial_state,
    reshade::api::resource resource) {
  if (desc.type != reshade::api::resource_type::texture_2d || desc.texture.width < 1280) return;
  if (!renodx::utils::bitwise::HasAnyFlag(desc.usage, reshade::api::resource_usage::render_target)) return;
  if (desc.texture.format != reshade::api::format::r8g8b8a8_typeless
      && desc.texture.format != reshade::api::format::r8g8b8a8_unorm
      && desc.texture.format != reshade::api::format::r16g16b16a16_float) {
    return;
  }
  const auto back_buffer = renodx::utils::swapchain::GetBackBufferDesc(device);
  bool upgraded = false;
  bool has_clone_target = false;
  renodx::utils::resource::GetResourceInfo(resource, [&](const renodx::utils::resource::ResourceInfo& info) {
    upgraded = info.upgraded;
    has_clone_target = info.clone_target != nullptr;
  });
  std::stringstream s;
  s << "bayonetta3: rt " << desc.texture.width << "x" << desc.texture.height << " " << desc.texture.format
    << " handle 0x" << std::hex << resource.handle << std::dec
    << " back buffer " << back_buffer.texture.width << "x" << back_buffer.texture.height
    << " upgraded " << upgraded
    << " clone_target " << has_clone_target
    << " present " << debug_presents.load();
  reshade::log::message(reshade::log::level::info, s.str().c_str());
}

bool OnCopyTextureRegionTopology(
    reshade::api::command_list* cmd_list,
    reshade::api::resource source,
    uint32_t source_subresource,
    const reshade::api::subresource_box* source_box,
    reshade::api::resource dest,
    uint32_t dest_subresource,
    const reshade::api::subresource_box* dest_box,
    reshade::api::filter_mode filter) {
  if (!renodx::utils::swapchain::IsBackBuffer(dest)) return false;
  // The recomp rotates three window textures, so a change of source is normal: log the first presents, every 600th,
  // and any blit from a texture that is still RGBA8.
  static uint32_t logged = 0;
  const auto present = debug_presents.load();
  bool source_is_8_bit = false;
  renodx::utils::resource::GetResourceInfo(source, [&source_is_8_bit](const renodx::utils::resource::ResourceInfo& info) {
    source_is_8_bit = !info.clone_enabled
                      && (info.desc.texture.format == reshade::api::format::r8g8b8a8_typeless
                          || info.desc.texture.format == reshade::api::format::r8g8b8a8_unorm);
  });
  if (logged >= 40 && present % 600 != 0 && !source_is_8_bit) return false;
  ++logged;
  std::stringstream s;
  s << "bayonetta3: present " << present << " blit 0x" << std::hex << source.handle << std::dec;
  const bool source_tracked = renodx::utils::resource::GetResourceInfo(source, [&s](const renodx::utils::resource::ResourceInfo& info) {
    s << " " << info.desc.texture.width << "x" << info.desc.texture.height << " " << info.desc.texture.format
      << " upgraded " << info.upgraded << " clone_enabled " << info.clone_enabled;
  });
  if (!source_tracked) {
    s << " (untracked)";
  }
  bool dest_clone_enabled = false;
  renodx::utils::resource::GetResourceInfo(dest, [&dest_clone_enabled](const renodx::utils::resource::ResourceInfo& info) {
    dest_clone_enabled = info.clone_enabled;
  });
  s << " -> back buffer 0x" << std::hex << dest.handle << std::dec << " clone_enabled " << dest_clone_enabled;
  reshade::log::message(reshade::log::level::info, s.str().c_str());
  return false;
}

void OnPresentTopology(
    reshade::api::command_queue* queue,
    reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect,
    const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count,
    const reshade::api::rect* dirty_rects) {
  ++debug_presents;
}

// Debug builds only: every large image copy apart from the present blit (format pairs, compared with and without
// RENODX_BAYO3_NO_UPGRADE, show which copies the upgrade turns into a mismatch).
bool OnCopyFormatMismatch(
    reshade::api::command_list* cmd_list,
    reshade::api::resource source,
    uint32_t source_subresource,
    const reshade::api::subresource_box* source_box,
    reshade::api::resource dest,
    uint32_t dest_subresource,
    const reshade::api::subresource_box* dest_box,
    reshade::api::filter_mode filter) {
  if (source.handle == 0u || dest.handle == 0u || renodx::utils::swapchain::IsBackBuffer(dest)) return false;
  reshade::api::resource_desc source_desc = {};
  reshade::api::resource_desc dest_desc = {};
  bool source_upgraded = false;
  renodx::utils::resource::GetResourceInfo(source, [&](const renodx::utils::resource::ResourceInfo& info) {
    source_desc = info.desc;
    source_upgraded = info.upgraded;
  });
  renodx::utils::resource::GetResourceInfo(dest, [&](const renodx::utils::resource::ResourceInfo& info) { dest_desc = info.desc; });
  if (source_desc.texture.width < 1280 && dest_desc.texture.width < 1280) return false;
  static std::atomic<uint32_t> logged = 0;
  if (logged.fetch_add(1) >= 300) return false;
  std::stringstream s;
  s << "bayonetta3: copy " << (dest_box == nullptr && source_box == nullptr ? "whole " : "region ") << source_desc.texture.width << "x"
    << source_desc.texture.height << " " << source_desc.texture.format << " usage 0x" << std::hex
    << static_cast<uint32_t>(source_desc.usage) << std::dec << " upgraded " << source_upgraded << " -> "
    << dest_desc.texture.width << "x" << dest_desc.texture.height << " " << dest_desc.texture.format << " usage 0x"
    << std::hex << static_cast<uint32_t>(dest_desc.usage) << std::dec << " filter " << static_cast<int>(filter)
    << " present " << debug_presents.load();
  reshade::log::message(reshade::log::level::info, s.str().c_str());
  return false;
}

void OnInitViewOfUpgraded(
    reshade::api::device* device,
    reshade::api::resource resource,
    reshade::api::resource_usage usage_type,
    const reshade::api::resource_view_desc& desc,
    reshade::api::resource_view view) {
  if (resource.handle == 0u) return;
  if (desc.format == reshade::api::format::r16g16b16a16_float || desc.format == reshade::api::format::r16g16b16a16_typeless) return;
  reshade::api::resource_desc resource_desc = {};
  renodx::utils::resource::GetResourceInfo(resource, [&](const renodx::utils::resource::ResourceInfo& info) { resource_desc = info.desc; });
  if (resource_desc.texture.format != reshade::api::format::r16g16b16a16_typeless
      && resource_desc.texture.format != reshade::api::format::r16g16b16a16_float) {
    return;
  }
  static std::atomic<uint32_t> logged = 0;
  if (logged.fetch_add(1) >= 200) return;
  std::stringstream s;
  s << "bayonetta3: view " << desc.format << " usage " << static_cast<uint32_t>(usage_type) << " on upgraded "
    << resource_desc.texture.width << "x" << resource_desc.texture.height << " present " << debug_presents.load();
  reshade::log::message(reshade::log::level::info, s.str().c_str());
}
#endif

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Bayonetta 3 (B3-Express recomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH: {
      if (!reshade::register_addon(h_module)) return FALSE;

      shader_injection.swap_chain_output_preset = 1.f;  // HDR10

      renodx::mods::swapchain::SetUseHDR10(true);
      renodx::mods::swapchain::use_resource_cloning = true;
      renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;
      renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;
      renodx::mods::swapchain::swapchain_proxy_compatibility_mode = false;

      // The game's window textures hold the tone map's and FXAA's output with the HUD over it and are blitted to the
      // swapchain. B3-Express makes them the guest window (1600x900) times its resolution option, whatever the
      // display or swapchain size (nvn_res.c rp_scale_of), so the rule follows that option: --resolution=X on the
      // command line, else the game's ini beside the exe, clamped as the recomp clamps it.
      float resolution = 1.f;
      const std::wstring command_line = GetCommandLineW();
      if (const auto option = command_line.find(L"--resolution="); option != std::wstring::npos) {
        resolution = std::wcstof(command_line.c_str() + option + std::wcslen(L"--resolution="), nullptr);
      } else {
        std::ifstream game_ini(renodx::utils::platform::GetCurrentProcessPath().replace_extension(".ini"));
        for (std::string line; std::getline(game_ini, line);) {
          if (line.starts_with("resolution=")) {
            resolution = std::strtof(line.c_str() + std::strlen("resolution="), nullptr);
          }
        }
      }
      resolution = std::isfinite(resolution) ? std::clamp(resolution, 0.25f, 4.f) : 1.f;
      const auto window_texture_width = static_cast<int16_t>((1600.f * resolution) + 0.5f);
      const auto window_texture_height = static_cast<int16_t>((900.f * resolution) + 0.5f);
      for (const auto old_format : {reshade::api::format::r8g8b8a8_typeless, reshade::api::format::r8g8b8a8_unorm}) {
#ifndef NDEBUG
        // Debug A/B: RENODX_BAYO3_NO_UPGRADE=1 leaves every image as the game made it.
        if (std::getenv("RENODX_BAYO3_NO_UPGRADE") != nullptr) break;
#endif
        renodx::mods::swapchain::resource_upgrade_infos.push_back({
            .old_format = old_format,
            .new_format = reshade::api::format::r16g16b16a16_unorm,
            .view_upgrades = WINDOW_VIEW_UPGRADES,
            .dimensions = {.width = window_texture_width, .height = window_texture_height},
            .usage_include = reshade::api::resource_usage::render_target,
        });
      }
      reshade::log::message(
          reshade::log::level::info,
          std::format("bayonetta3: resolution {}, window textures {}x{}", resolution, window_texture_width, window_texture_height)
              .c_str());
      break;
    }
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegion);
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDeviceSwapChainClone);
      reshade::unregister_event<reshade::addon_event::push_constants>(OnPushConstants);
      reshade::unregister_event<reshade::addon_event::destroy_pipeline_layout>(OnDestroyPipelineLayout);
      reshade::unregister_event<reshade::addon_event::init_pipeline_layout>(OnInitPipelineLayout);
      reshade::unregister_event<reshade::addon_event::create_pipeline_layout>(OnCreatePipelineLayout);
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      if (original_create_shader_module != nullptr) {
        renodx::utils::detour::Uninstall(std::array{
            renodx::utils::detour::Function(
                &original_create_shader_module, &OnCreateShaderModule,
                renodx::utils::detour::ThreadPolicy::CALLER_GUARANTEES_QUIESCENCE),
        });
      }
#ifndef NDEBUG
      reshade::unregister_event<reshade::addon_event::present>(OnPresentDevOverride);
      reshade::unregister_event<reshade::addon_event::present>(OnPresentTopology);
      reshade::unregister_event<reshade::addon_event::init_resource>(OnInitResourceTopology);
      reshade::unregister_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegionTopology);
      reshade::unregister_event<reshade::addon_event::copy_texture_region>(OnCopyFormatMismatch);
      reshade::unregister_event<reshade::addon_event::init_resource_view>(OnInitViewOfUpgraded);
#endif
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);

  if (fdw_reason == DLL_PROCESS_ATTACH) {
    reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
    reshade::register_event<reshade::addon_event::create_pipeline_layout>(OnCreatePipelineLayout);
    reshade::register_event<reshade::addon_event::init_pipeline_layout>(OnInitPipelineLayout);
    reshade::register_event<reshade::addon_event::destroy_pipeline_layout>(OnDestroyPipelineLayout);
    reshade::register_event<reshade::addon_event::push_constants>(OnPushConstants);
    reshade::register_event<reshade::addon_event::init_device>(OnInitDeviceSwapChainClone);
    // After the resource upgrade's own copy handler, so the blit that finds a missed window texture still reads the
    // original and the new clone is first drawn into by the next frame.
    reshade::register_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegion);
#ifndef NDEBUG
    reshade::register_event<reshade::addon_event::present>(OnPresentDevOverride);
    reshade::register_event<reshade::addon_event::present>(OnPresentTopology);
    reshade::register_event<reshade::addon_event::init_resource>(OnInitResourceTopology);
    reshade::register_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegionTopology);
    reshade::register_event<reshade::addon_event::copy_texture_region>(OnCopyFormatMismatch);
    reshade::register_event<reshade::addon_event::init_resource_view>(OnInitViewOfUpgraded);
#endif
  } else if (fdw_reason == DLL_PROCESS_DETACH) {
    reshade::unregister_addon(h_module);
  }

  return TRUE;
}
