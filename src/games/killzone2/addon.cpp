/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID                   ImU64
#define RENODX_MODS_SWAPCHAIN_VERSION 2

#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <string>
#include <string_view>
#include <system_error>
#include <unordered_map>
#include <unordered_set>
#include <vector>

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

// Depth of Field (0 to 1): how strong K2XPC's depth of field is (the weapon when aiming, distant and cut-scene blur). Read by the post compute module, not the
// tone mapping, so it rides on that module's own push constants (OnCreatePostLayout, OnPushPostConstants).
float aim_depth_of_field = 1.f;

// PsychoV has its own highlight colour, so RenoDRT's highlight saturation and blowout do nothing there.
bool IsNotPsychoV() {
  return shader_injection.tone_map_type != TONE_MAP_TYPE_PSYCHOV;
}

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
        {"ToneMapType",
         {
             .binding = &shader_injection.tone_map_type,
             .tooltip = "Vanilla: the game's SDR picture. RenoDRT (default): highlights keep their full colour. PsychoV-35: same brightness up to mid-grey, and very bright coloured lights turn paler, as the eye sees them.",
             .labels = {"Vanilla", "RenoDRT", "PsychoV-35"},
             .parse = [](float value) { return (value == 2.f ? TONE_MAP_TYPE_PSYCHOV : (value * 3.f)); },
         }},
        {"ToneMapPeakNits", {.binding = &shader_injection.peak_white_nits}},
        {"ToneMapGameNits", {.binding = &shader_injection.diffuse_white_nits}},
        {"ToneMapUINits", {.binding = &shader_injection.graphics_white_nits}},
        {"ToneMapGammaCorrection", {.binding = &shader_injection.gamma_correction}},
        {"ColorGradeExposure", {.binding = &shader_injection.tone_map_exposure}},
        {"ColorGradeHighlights", {.binding = &shader_injection.tone_map_highlights}},
        {"ColorGradeShadows", {.binding = &shader_injection.tone_map_shadows}},
        {"ColorGradeContrast", {.binding = &shader_injection.tone_map_contrast}},
        {"ColorGradeSaturation", {.binding = &shader_injection.tone_map_saturation}},
        {"ColorGradeHighlightSaturation", {.binding = &shader_injection.tone_map_highlight_saturation, .is_enabled = &IsNotPsychoV}},
        {"ColorGradeBlowout", {.binding = &shader_injection.tone_map_blowout, .is_enabled = &IsNotPsychoV}},
        {"ColorGradeFlare", {.binding = &shader_injection.tone_map_flare}},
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
            .key = "FxAimDepthOfField",
            .binding = &aim_depth_of_field,
            .default_value = 100.f,
            .label = "Depth of Field",
            .section = "Effects",
            .tooltip = "Strength of the game's depth of field, the blur on the weapon when aiming as well as distant and cut-scene blur: smaller blur discs, not a blend. 100 = the game's own, 0 = sharp. Needs DEPTH OF FIELD on and POST EFFECTS RESOLUTION above ORIGINAL.",
            .max = 100.f,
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
      {"FxAimDepthOfField", 100.f},
  });
}

// MSAA OFF: the engine's one-sample surfaces of picture size (G-buffer, the depth packed into four bytes) share the front buffer's
// format and size, and RGBA16F breaks what they pack (see-through objects, 2026-12-28). Then the front buffer rules stay off and the
// picture is SDR. K2XPC writes port_settings.txt when MSAA changes in the menu and makes every surface again, so the file is read
// again (when it changed) before each candidate is created. The rules have no index, so their completed flag is only used here.
std::filesystem::path port_settings_path;

bool OnCreateFrontBuffer(
    reshade::api::device* device,
    reshade::api::resource_desc& desc,
    reshade::api::subresource_data* initial_data,
    reshade::api::resource_usage initial_state) {
  if (desc.type != reshade::api::resource_type::texture_2d
      || desc.texture.format != reshade::api::format::b8g8r8a8_typeless
      || desc.texture.samples != 1
      || !renodx::utils::bitwise::HasAnyFlag(desc.usage, reshade::api::resource_usage::render_target)) {
    return false;
  }
  static std::mutex mutex;
  static std::filesystem::file_time_type read_time;
  static int msaa_off = -1;
  std::scoped_lock lock(mutex);
  std::error_code error;
  const auto write_time = std::filesystem::last_write_time(port_settings_path, error);
  if (msaa_off == -1 || (!error && write_time != read_time)) {
    if (!error) read_time = write_time;
    std::ifstream port_settings(port_settings_path);
    std::string key;
    int value = 0;
    int off = 0;
    while (port_settings >> key >> value) {
      if (key == "msaa") off = value == 1 ? 1 : 0;
    }
    if (off != msaa_off) {
      msaa_off = off;
      reshade::log::message(off != 0 ? reshade::log::level::warning : reshade::log::level::info,
                            off != 0 ? "killzone2: MSAA OFF: the front buffer can't be told from the G-buffer, so the picture is SDR."
                                     : "killzone2: MSAA on: the front buffer is upgraded to RGBA16F.");
    }
  }
  auto* data = renodx::utils::data::Get<renodx::utils::resource::upgrade::DeviceData>(device);
  if (data == nullptr) return false;
  for (size_t index = 0; index < data->upgrade_infos.size() && index < data->upgrade_completed.size(); ++index) {
    if (data->upgrade_infos[index].old_format != reshade::api::format::b8g8r8a8_typeless) continue;
    data->upgrade_completed[index].store(msaa_off != 0, std::memory_order_release);
  }
  return false;
}

// post_hd's storage images (R8G8B8A8, always 16:9; their size follows POST EFFECTS RESOLUTION, not the screen). images() makes a
// set in one order each time that setting changes: velocity, focus, glow (320T x 180T) and lens (160T x 90T) twice, the lens
// input, the far discs, FINAL's image (640S x 360S), the grain. A glow image is the only third one in a row of one size, and
// FINAL's is the fourth after the second glow. Both go to RGBA16F: FINAL's for the overbright factor, the glow (INTEGRATE, ADD)
// for the bloom above white. The others stay 8-bit, as their readers count in whole steps of 255.
struct PostImages {
  std::mutex mutex;
  std::unordered_set<uint64_t> upgraded;
  uint32_t width = 0;
  uint32_t height = 0;
  uint32_t glow_width = 0;
  int run = 0;
  int glows = 0;
  int since_glow = 0;
};
PostImages post_images;
thread_local bool post_image_pending = false;

bool OnCreatePostImage(
    reshade::api::device* device,
    reshade::api::resource_desc& desc,
    reshade::api::subresource_data* initial_data,
    reshade::api::resource_usage initial_state) {
  post_image_pending = false;
  if (desc.type != reshade::api::resource_type::texture_2d
      || desc.texture.format != reshade::api::format::r8g8b8a8_unorm
      || !renodx::utils::bitwise::HasAnyFlag(desc.usage, reshade::api::resource_usage::unordered_access)) {
    return false;
  }
  const uint32_t width = desc.texture.width;
  const uint32_t height = desc.texture.height;
  const std::string size = std::to_string(width) + "x" + std::to_string(height);
  std::scoped_lock lock(post_images.mutex);
  auto& s = post_images;
  if (width == s.width && height == s.height) {
    ++s.run;
  } else {
    s.width = width;
    s.height = height;
    s.run = 1;
  }
  ++s.since_glow;
  if (width * 9 != height * 16) return false;
  if (s.run == 3) {
    if (s.glows == 1 && s.since_glow != 4) {
      reshade::log::message(reshade::log::level::warning, ("killzone2: post effects images at " + size + " out of order: the bloom may clip at white.").c_str());
    }
    s.glows = s.glows == 1 && s.since_glow == 4 ? 2 : 1;
    s.since_glow = 0;
    s.glow_width = width;
  } else if (s.glows == 2 && s.since_glow == 4) {
    s.glows = 0;
    if (width < s.glow_width * 2) {
      reshade::log::message(reshade::log::level::warning,
                            ("killzone2: post effects image " + size + " not recognised as FINAL's: the picture stays SDR.").c_str());
      return false;
    }
    reshade::log::message(reshade::log::level::info, ("killzone2: post effects at " + size + ", glow and FINAL images to RGBA16F.").c_str());
  } else {
    return false;
  }
  desc.texture.format = reshade::api::format::r16g16b16a16_float;
  post_image_pending = true;
  return true;
}

void OnInitPostImage(
    reshade::api::device* device,
    const reshade::api::resource_desc& desc,
    const reshade::api::subresource_data* initial_data,
    reshade::api::resource_usage initial_state,
    reshade::api::resource resource) {
  if (!post_image_pending) return;
  post_image_pending = false;
  std::scoped_lock lock(post_images.mutex);
  post_images.upgraded.insert(resource.handle);
}

void OnDestroyPostImage(reshade::api::device* device, reshade::api::resource resource) {
  std::scoped_lock lock(post_images.mutex);
  post_images.upgraded.erase(resource.handle);
}

bool OnCreatePostImageView(
    reshade::api::device* device,
    reshade::api::resource resource,
    reshade::api::resource_usage usage_type,
    reshade::api::resource_view_desc& desc) {
  if (desc.format == reshade::api::format::r16g16b16a16_float) return false;
  std::scoped_lock lock(post_images.mutex);
  if (!post_images.upgraded.contains(resource.handle)) return false;
  desc.format = reshade::api::format::r16g16b16a16_float;
  return true;
}

// The post compute module's layout (one 48-byte compute push range at 0, gpu/post_hd.cpp) grows by one value, Depth of Field,
// and each push K2XPC makes to it is followed by that value. Other K2XPC compute layouts with the same range only grow too. This runs
// before RenoDX's own layout change (registered first), which then puts its range after ours.
std::mutex post_layouts_mutex;
std::unordered_set<uint64_t> post_layouts;
thread_local std::vector<reshade::api::pipeline_layout_param> post_layout_params;
thread_local bool post_layout_pending = false;

bool IsPostPushRange(const reshade::api::pipeline_layout_param& param, uint32_t count) {
  return param.type == reshade::api::pipeline_layout_param_type::push_constants
         && param.push_constants.visibility == reshade::api::shader_stage::compute
         && param.push_constants.binding == 0
         && param.push_constants.count == count;
}

bool OnCreatePostLayout(reshade::api::device* device, uint32_t& param_count, reshade::api::pipeline_layout_param*& params) {
  post_layout_pending = false;
  if (device->get_api() != reshade::api::device_api::vulkan) return false;
  for (uint32_t index = 0; index < param_count; ++index) {
    if (!IsPostPushRange(params[index], 12)) continue;
    post_layout_params.assign(params, params + param_count);
    post_layout_params[index].push_constants.count = 13;
    params = post_layout_params.data();
    post_layout_pending = true;
    return true;
  }
  return false;
}

void OnInitPostLayout(
    reshade::api::device* device,
    uint32_t param_count,
    const reshade::api::pipeline_layout_param* params,
    reshade::api::pipeline_layout layout) {
  if (!post_layout_pending) return;
  post_layout_pending = false;
  {
    std::scoped_lock lock(post_layouts_mutex);
    post_layouts.insert(layout.handle);
  }
  reshade::log::message(reshade::log::level::info, "killzone2: post effects layout found, Depth of Field strength is live.");
}

void OnDestroyPostLayout(reshade::api::device* device, reshade::api::pipeline_layout layout) {
  std::scoped_lock lock(post_layouts_mutex);
  post_layouts.erase(layout.handle);
}

void OnPushPostConstants(
    reshade::api::command_list* cmd_list,
    reshade::api::shader_stage stages,
    reshade::api::pipeline_layout layout,
    uint32_t layout_param,
    uint32_t first,
    uint32_t count,
    const void* values) {
  if (stages != reshade::api::shader_stage::compute || first != 0) return;
  {
    std::scoped_lock lock(post_layouts_mutex);
    if (!post_layouts.contains(layout.handle)) return;
  }
  cmd_list->push_constants(reshade::api::shader_stage::compute, layout, layout_param, 12, 1, &aim_depth_of_field);
}

// The same value again whenever a post compute pipeline is bound, so it doesn't depend on the push event alone.
std::unordered_map<uint64_t, uint64_t> post_pipelines;  // pipeline -> layout

void OnInitPostPipeline(
    reshade::api::device* device,
    reshade::api::pipeline_layout layout,
    uint32_t subobject_count,
    const reshade::api::pipeline_subobject* subobjects,
    reshade::api::pipeline pipeline) {
  std::scoped_lock lock(post_layouts_mutex);
  if (post_layouts.contains(layout.handle)) post_pipelines[pipeline.handle] = layout.handle;
}

void OnDestroyPostPipeline(reshade::api::device* device, reshade::api::pipeline pipeline) {
  std::scoped_lock lock(post_layouts_mutex);
  post_pipelines.erase(pipeline.handle);
}

void OnBindPostPipeline(reshade::api::command_list* cmd_list, reshade::api::pipeline_stage stages, reshade::api::pipeline pipeline) {
  if (!renodx::utils::bitwise::HasAnyFlag(stages, reshade::api::pipeline_stage::compute_shader)) return;
  uint64_t layout = 0;
  {
    std::scoped_lock lock(post_layouts_mutex);
    const auto found = post_pipelines.find(pipeline.handle);
    if (found == post_pipelines.end()) return;
    layout = found->second;
  }
  cmd_list->push_constants(reshade::api::shader_stage::compute, reshade::api::pipeline_layout{layout}, 0, 12, 1, &aim_depth_of_field);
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

      // The front buffer (B8G8R8A8, picture size, one sample): the compose and the HUD draw into it and K2XPC blits it to the
      // screen. It is upgraded when created, not cloned later: a clone promoted mid-game left the scene copies in the original
      // and showed a stale frame (2026-12-26). K2XPC creates it at its first flip, before the swap chain exists, so the rule is
      // pinned to the picture height from port_settings.txt; a second rule on the back buffer catches surfaces made again after
      // a resolution change. The G-buffer shares format and size but has two samples except at MSAA OFF, which stays SDR.
      int picture_height = 0;
      int msaa = 0;
      {
        int argument_count = 0;
        LPWSTR* arguments = CommandLineToArgvW(GetCommandLineW(), &argument_count);
        auto user_folder = renodx::utils::platform::GetCurrentProcessPath().parent_path() / "userdata";
        if (arguments != nullptr && argument_count >= 3 && std::wstring_view(arguments[1]).substr(0, 2) != L"--") {
          user_folder = arguments[2];
        }
        if (arguments != nullptr) LocalFree(arguments);
        port_settings_path = user_folder / "port_settings.txt";
        std::ifstream port_settings(port_settings_path);
        std::string key;
        int value = 0;
        while (port_settings >> key >> value) {
          if (key == "resolution") picture_height = value;
          if (key == "msaa") msaa = value;
        }
        if (const char* height = std::getenv("KZ_HEIGHT"); height != nullptr) picture_height = std::atoi(height);
        if (picture_height == 0) picture_height = GetSystemMetrics(SM_CYSCREEN);
      }
      reshade::log::message(reshade::log::level::info,
                            ("killzone2: picture height " + std::to_string(picture_height) + ", msaa " + std::to_string(msaa)).c_str());
      // Both rules always exist; OnCreateFrontBuffer turns them off while MSAA is OFF, also after a live switch.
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

      reshade::register_event<reshade::addon_event::create_resource>(OnCreateFrontBuffer);
      reshade::register_event<reshade::addon_event::create_resource>(OnCreatePostImage);
      reshade::register_event<reshade::addon_event::init_resource>(OnInitPostImage);
      reshade::register_event<reshade::addon_event::destroy_resource>(OnDestroyPostImage);
      reshade::register_event<reshade::addon_event::create_resource_view>(OnCreatePostImageView);
      reshade::register_event<reshade::addon_event::create_pipeline_layout>(OnCreatePostLayout);
      reshade::register_event<reshade::addon_event::init_pipeline_layout>(OnInitPostLayout);
      reshade::register_event<reshade::addon_event::destroy_pipeline_layout>(OnDestroyPostLayout);
      reshade::register_event<reshade::addon_event::push_constants>(OnPushPostConstants);
      reshade::register_event<reshade::addon_event::init_pipeline>(OnInitPostPipeline);
      reshade::register_event<reshade::addon_event::destroy_pipeline>(OnDestroyPostPipeline);
      reshade::register_event<reshade::addon_event::bind_pipeline>(OnBindPostPipeline);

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
        reshade::unregister_event<reshade::addon_event::create_resource>(OnCreateFrontBuffer);
        reshade::unregister_event<reshade::addon_event::create_resource>(OnCreatePostImage);
        reshade::unregister_event<reshade::addon_event::init_resource>(OnInitPostImage);
        reshade::unregister_event<reshade::addon_event::destroy_resource>(OnDestroyPostImage);
        reshade::unregister_event<reshade::addon_event::create_resource_view>(OnCreatePostImageView);
        reshade::unregister_event<reshade::addon_event::create_pipeline_layout>(OnCreatePostLayout);
        reshade::unregister_event<reshade::addon_event::init_pipeline_layout>(OnInitPostLayout);
        reshade::unregister_event<reshade::addon_event::destroy_pipeline_layout>(OnDestroyPostLayout);
        reshade::unregister_event<reshade::addon_event::push_constants>(OnPushPostConstants);
        reshade::unregister_event<reshade::addon_event::init_pipeline>(OnInitPostPipeline);
        reshade::unregister_event<reshade::addon_event::destroy_pipeline>(OnDestroyPostPipeline);
        reshade::unregister_event<reshade::addon_event::bind_pipeline>(OnBindPostPipeline);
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
