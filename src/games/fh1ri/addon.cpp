/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <filesystem>
#include <format>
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
#include "../../utils/platform.hpp"
#include "../../utils/resource.hpp"
#include "../../utils/resource_upgrade.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "../../utils/xenos_spirv.hpp"
#include "./frame_tracker.hpp"
#include "./guest_shaders.h"
#include "./shared.h"

namespace {

ShaderInjectData shader_injection;

// The recomp presents HDR itself (present_hdr = true): an scRGB swapchain fed by its HDR output
// pass, which is replaced here. With an SDR swapchain the composites stay vanilla.
bool hdr_swapchain = false;

// Used on the thread that records the guest's frames only.
fh1ri::FrameTracker frame_tracker;

// The recomp's host passes, shared with FM4's (ShiftGlue) build of the same presenter.
constexpr uint32_t SWAP_GAMMA_HASH = 0x0D4A3B76u;
// The same pass on the frame before its HUD, for frame generation.
constexpr uint32_t HUDLESS_SWAP_GAMMA_HASH = 0xB3AF0CAAu;
constexpr uint32_t HUD_MASK_HASH = 0xE604A6D1u;
constexpr uint32_t HDR_OUTPUT_HASH = 0x4EFBC028u;
constexpr uint32_t SWAP_GAMMA_FXAA_HASH = 0xE5734D57u;
constexpr uint32_t SWAP_GAMMA_8BIT_HASH = 0xED2A9D4Eu;
constexpr uint32_t SWAP_GAMMA_8BIT_FXAA_HASH = 0x22652818u;

// The hashes the game's own shaders are given when they are created (OnCreateShaderModule): the recomp's
// translation, and so its hash, depends on the render scale.
constexpr uint32_t COMPOSITE_HASH = 0x46483143u;
constexpr uint32_t MOVIE_DECODE_HASH = 0x4648314Du;
constexpr uint32_t UI_IMAGE_HASH = 0x46483155u;
std::atomic_uint32_t edited_composites = 0;

// Full-screen SDR movies (main menu, cutscenes) are drawn over the composited scene. The guest's YCbCr
// decode runs for every new movie frame.
constexpr auto MOVIE_TIMEOUT = std::chrono::seconds(1);
std::atomic<std::chrono::steady_clock::time_point> last_movie_decode = std::chrono::steady_clock::time_point{};

// Passes seen since the last test log line (OnPresentDevOverride).
std::atomic_uint32_t composite_count = 0;
std::atomic_uint32_t movie_decode_count = 0;
std::atomic_uint32_t encoded_frame_count = 0;
std::atomic_uint32_t sdr_frame_count = 0;

// Frame generation, which the recomp does (frame-generation.ini). It gets the finished HDR10 picture: this add-on's
// HDR output pass runs before it, once for the frame and once for the frame without its HUD.
std::atomic_uint32_t hdr_output_count = 0;
// Counted here, below Streamline, and so independent of what it reports.
std::atomic_uint32_t presents_per_second = 0;
float show_frame_generation = 0.f;
constexpr auto NOTICE_TIME = std::chrono::seconds(5);

enum class FrameGeneration : uint8_t {
  NOT_IN_USE = 0,
  PAUSED = 1,
  GENERATING = 2,
};

FrameGeneration GetFrameGeneration(std::span<char> text) {
  static const auto get_status = reinterpret_cast<int (*)(char*, uint32_t)>(
      GetProcAddress(GetModuleHandleW(L"rexruntime.dll"), "rexui_FrameGenerationStatus"));
  if (get_status == nullptr) return FrameGeneration::NOT_IN_USE;
  return static_cast<FrameGeneration>(get_status(text.data(), static_cast<uint32_t>(text.size())));
}

bool IsFrameGenerationInUse() {
  std::array<char, 256> text = {};
  return GetFrameGeneration(text) != FrameGeneration::NOT_IN_USE;
}

// The number of the recomp's last message for the player, 0 for none.
uint32_t GetFrameGenerationNotice(std::span<char> text) {
  static const auto get_notice = reinterpret_cast<uint32_t (*)(char*, uint32_t)>(
      GetProcAddress(GetModuleHandleW(L"rexruntime.dll"), "rexui_FrameGenerationNotice"));
  if (get_notice == nullptr) return 0;
  return get_notice(text.data(), static_cast<uint32_t>(text.size()));
}

// ReShade draws this on every shown frame, real or generated, after frame generation.
void OnFrameGenerationStatus(reshade::api::effect_runtime* runtime) {
  std::array<char, 256> text = {};
  if (show_frame_generation != 0.f && GetFrameGeneration(text) != FrameGeneration::NOT_IN_USE) {
    ImGui::Text("%s   counted %u", text.data(), presents_per_second.load());
  }

  static uint32_t shown_notice = 0;
  static std::chrono::steady_clock::time_point notice_end;
  const auto now = std::chrono::steady_clock::now();
  const uint32_t notice = GetFrameGenerationNotice(text);
  if (notice != shown_notice) {
    shown_notice = notice;
    notice_end = now + NOTICE_TIME;
  }
  if (notice == 0 || now >= notice_end) return;

  const ImVec2 display_size = ImGui::GetIO().DisplaySize;
  const float font_size = display_size.y / 40.f;
  // ReShade's own font scale comes on top of the size asked for. Long messages get smaller to fit.
  ImGui::PushFont(nullptr, font_size);
  float scale = font_size / ImGui::GetFontSize();
  scale *= (std::min)(1.f, (display_size.x * 0.8f) / (ImGui::CalcTextSize(text.data()).x * scale));
  ImGui::PopFont();
  ImGui::PushFont(nullptr, font_size * scale);
  const ImVec2 text_size = ImGui::CalcTextSize(text.data());
  const ImVec2 position = {display_size.x - text_size.x - (font_size * 1.5f), font_size * 1.5f};
  auto* draw_list = ImGui::GetForegroundDrawList(nullptr);
  draw_list->AddRectFilled(
      {position.x - (font_size * 0.6f), position.y - (font_size * 0.4f)},
      {position.x + text_size.x + (font_size * 0.6f), position.y + text_size.y + (font_size * 0.4f)},
      IM_COL32(0, 0, 0, 190), font_size * 0.3f);
  draw_list->AddText(position, IM_COL32(255, 255, 255, 255), text.data());
  ImGui::PopFont();
}

// Every shown frame, generated ones included.
void OnFrameGenerationPresent(reshade::api::effect_runtime* runtime) {
  using Clock = std::chrono::steady_clock;
  static Clock::time_point last_present;
  static Clock::time_point last_log;
  static std::vector<float> gaps;
  const auto now = Clock::now();
  if (last_present != Clock::time_point{}) {
    gaps.push_back(std::chrono::duration<float, std::milli>(now - last_present).count());
  }
  last_present = now;
  const auto elapsed = now - last_log;
  if (elapsed < std::chrono::seconds(1) || gaps.empty()) return;
  last_log = now;
  presents_per_second = static_cast<uint32_t>(
      (static_cast<float>(gaps.size()) / std::chrono::duration<float>(elapsed).count()) + 0.5f);

  std::ranges::sort(gaps);
  std::array<char, 256> text = {};
  GetFrameGeneration(text);
  reshade::log::message(
      reshade::log::level::info,
      std::format("fh1ri: shown {}, gap median {:.1f} 95% {:.1f} longest {:.1f} ms, HDR output passes with and without HUD {} | {}",
                  gaps.size(), gaps[gaps.size() / 2], gaps[gaps.size() * 95 / 100], gaps.back(),
                  hdr_output_count.exchange(0), text.data())
          .c_str());
  gaps.clear();

  // An effect would run after frame generation, on real and generated frames apart.
  if (!IsFrameGenerationInUse() || !runtime->get_effects_state()) return;
  bool has_active_technique = false;
  runtime->enumerate_techniques(
      nullptr,
      [&has_active_technique](reshade::api::effect_runtime* effect_runtime, reshade::api::effect_technique technique) {
        has_active_technique = has_active_technique || effect_runtime->get_technique_state(technique);
      });
  if (has_active_technique) {
    runtime->set_effects_state(false);
    reshade::log::message(reshade::log::level::warning,
                          "fh1ri: ReShade effects switched off, they can't run with frame generation.");
  }
}

// Test aid, see OnPresentDevOverride: the game's pixel shaders between the last composite and the snapshot (or the
// swap), and a log line whenever the way frames are made up changes.
bool trace_frames = false;
bool trace_draws = false;
std::vector<uint32_t> traced_draws;
std::atomic_uint32_t longest_run_without_swap = 0;
std::atomic_uint32_t long_runs_without_swap = 0;

void TraceFrame(bool movie_playing) {
  if (!trace_frames) return;
  longest_run_without_swap = (std::max)(longest_run_without_swap.load(), frame_tracker.composites_since_swap);
  if (frame_tracker.composites_since_swap > 8) {
    ++long_runs_without_swap;
  }
  static std::string last_frame;
  static uint64_t frame_index = 0;
  static uint32_t line_count = 0;
  ++frame_index;
  std::string frame = std::format(
      "encoding {} composite {} ui image {} snapshot {} with image {} mask missed {} movie {} | after composite:",
      frame_tracker.encoding, frame_tracker.composite_encoded, frame_tracker.ui_image_drawn, frame_tracker.snapshot_taken,
      frame_tracker.snapshot_has_ui_image, frame_tracker.mask_expected, movie_playing);
  for (const auto hash : traced_draws) {
    frame += std::format(" {:08X}", hash);
  }
  traced_draws.clear();
  trace_draws = false;
  if (frame == last_frame || ++line_count > 2000) return;
  last_frame = frame;
  reshade::log::message(reshade::log::level::info, std::format("fh1ri: frame {}: {}", frame_index, frame).c_str());
}

void TraceDraw(reshade::api::command_list* cmd_list) {
  if (!trace_draws || traced_draws.size() >= 12) return;
  traced_draws.push_back(renodx::utils::state::GetCurrentShaderHash(cmd_list, reshade::api::pipeline_stage::pixel_shader));
}

bool OnTraceDraw(reshade::api::command_list* cmd_list, uint32_t, uint32_t, uint32_t, uint32_t) {
  TraceDraw(cmd_list);
  return false;
}

bool OnTraceDrawIndexed(reshade::api::command_list* cmd_list, uint32_t, uint32_t, uint32_t, int32_t, uint32_t) {
  TraceDraw(cmd_list);
  return false;
}

renodx::mods::shader::CustomShaders CreateCustomShaders() {
  renodx::mods::shader::CustomShaders shaders = {__ALL_CUSTOM_SHADERS};
  for (auto& [hash, shader] : shaders) {
    switch (hash) {
      case HDR_OUTPUT_HASH:
        shader.on_drawn = [](reshade::api::command_list*) { ++hdr_output_count; };
        break;
      case SWAP_GAMMA_HASH:
        shader.on_replace = [](reshade::api::command_list*) {
          const bool movie_playing = std::chrono::steady_clock::now() - last_movie_decode.load() < MOVIE_TIMEOUT;
          TraceFrame(movie_playing);
          const bool scene_presented = frame_tracker.OnSwapGamma(movie_playing);
          if (scene_presented) {
            ++encoded_frame_count;
          } else {
            ++sdr_frame_count;
          }
          return scene_presented;
        };
        break;
      case HUD_MASK_HASH:
        shader.on_replace = [](reshade::api::command_list*) {
          frame_tracker.OnHudMask();
          return hdr_swapchain;
        };
        break;
      default:
        break;
    }
  }

  // The game's composites, already edited: this only passes them the settings.
  shaders[COMPOSITE_HASH] = {
      .crc32 = COMPOSITE_HASH,
      .on_draw = [](reshade::api::command_list*) {
        shader_injection.hdr_output = (frame_tracker.OnComposite(hdr_swapchain) ? 1.f : 0.f);
        ++composite_count;
        traced_draws.clear();
        trace_draws = trace_frames;
        return true;
      },
  };

  // Follows the frame's own swap gamma and HUD mask, and shows the same scene.
  shaders[HUDLESS_SWAP_GAMMA_HASH] = shaders[SWAP_GAMMA_HASH];
  shaders[HUDLESS_SWAP_GAMMA_HASH].crc32 = HUDLESS_SWAP_GAMMA_HASH;
  shaders[HUDLESS_SWAP_GAMMA_HASH].on_replace = [](reshade::api::command_list*) {
    return frame_tracker.scene_presented;
  };

  // Watched only.
  shaders[MOVIE_DECODE_HASH] = {
      .crc32 = MOVIE_DECODE_HASH,
      .on_replace = [](reshade::api::command_list*) { return false; },
      .on_drawn = [](reshade::api::command_list*) {
        last_movie_decode = std::chrono::steady_clock::now();
        ++movie_decode_count;
      },
  };
  shaders[UI_IMAGE_HASH] = {
      .crc32 = UI_IMAGE_HASH,
      .on_replace = [](reshade::api::command_list*) { return false; },
      .on_drawn = [](reshade::api::command_list*) { frame_tracker.OnUiImage(); },
  };
  for (const uint32_t hash : {SWAP_GAMMA_FXAA_HASH, SWAP_GAMMA_8BIT_HASH, SWAP_GAMMA_8BIT_FXAA_HASH}) {
    shaders[hash] = {
        .crc32 = hash,
        .on_replace = [hash](reshade::api::command_list*) {
          TraceFrame(false);
          frame_tracker.OnOtherSwapGamma(hash != SWAP_GAMMA_8BIT_HASH);
          ++sdr_frame_count;
          return false;
        },
    };
  }
  return shaders;
}

renodx::mods::shader::CustomShaders custom_shaders = CreateCustomShaders();

constexpr float RECOMMENDED_EXPOSURE = 1.f;
constexpr float RECOMMENDED_SHADOWS = 50.f;
constexpr float RECOMMENDED_CONTRAST = 50.f;
constexpr float RECOMMENDED_SATURATION = 50.f;
constexpr float RECOMMENDED_HIGHLIGHT_SATURATION = 50.f;

void ApplyRecommendedLook() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 1.f},
      {"HighlightRange", 100.f},
      {"ColorGradeExposure", RECOMMENDED_EXPOSURE},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", RECOMMENDED_SHADOWS},
      {"ColorGradeContrast", RECOMMENDED_CONTRAST},
      {"ColorGradeSaturation", RECOMMENDED_SATURATION},
      {"ColorGradeHighlightSaturation", RECOMMENDED_HIGHLIGHT_SATURATION},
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
            .tooltip = "Restores the recommended look (grading only; brightness levels are left alone).",
            .on_change = &ApplyRecommendedLook,
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "The game is presenting SDR: start it with present_hdr = true (forza.toml) and Windows HDR on.",
            .section = "Status",
            .tint = 0xFF5F5F,
            .is_visible = []() { return !hdr_swapchain; },
        },
    },
    // Neutral defaults: the SDR range is the vanilla grade.
    renodx::templates::settings::CreateDefaultSettings({
        {"ToneMapType", {.binding = &shader_injection.tone_map_type}},
        {"ToneMapPeakNits", {.binding = &shader_injection.peak_white_nits}},
        {"ToneMapGameNits", {.binding = &shader_injection.diffuse_white_nits}},
        {"ToneMapUINits", {.binding = &shader_injection.graphics_white_nits}},
        {"ColorGradeExposure", {.binding = &shader_injection.tone_map_exposure, .default_value = RECOMMENDED_EXPOSURE}},
        {"ColorGradeHighlights", {.binding = &shader_injection.tone_map_highlights}},
        {"ColorGradeShadows", {.binding = &shader_injection.tone_map_shadows, .default_value = RECOMMENDED_SHADOWS}},
        {"ColorGradeContrast", {.binding = &shader_injection.tone_map_contrast, .default_value = RECOMMENDED_CONTRAST}},
        {"ColorGradeSaturation", {.binding = &shader_injection.tone_map_saturation, .default_value = RECOMMENDED_SATURATION}},
        {"ColorGradeHighlightSaturation",
         {.binding = &shader_injection.tone_map_highlight_saturation, .default_value = RECOMMENDED_HIGHLIGHT_SATURATION}},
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
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Switch on/off (F10)",
            .section = "Frame Generation",
            .tooltip = "DLSS Frame Generation for this session. It starts as set in frame-generation.ini.",
            .on_change = []() {
              const auto toggle = reinterpret_cast<void (*)()>(
                  GetProcAddress(GetModuleHandleW(L"rexruntime.dll"), "rexui_FrameGenerationToggle"));
              if (toggle != nullptr) {
                toggle();
              }
            },
            .is_visible = &IsFrameGenerationInUse,
        },
        new renodx::utils::settings::Setting{
            .key = "FrameGenerationStatusLine",
            .binding = &show_frame_generation,
            .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
            .default_value = 0.f,
            .label = "Always show the status line",
            .section = "Frame Generation",
            .is_visible = &IsFrameGenerationInUse,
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

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool resize) {
  const auto color_space = swapchain->get_color_space();
  hdr_swapchain = color_space == reshade::api::color_space::extended_srgb_linear
                  || color_space == reshade::api::color_space::hdr10_st2084;
  reshade::log::message(reshade::log::level::info,
                        (std::string("fh1ri: swapchain color space ") + std::to_string(static_cast<uint32_t>(color_space))
                         + (hdr_swapchain ? ", HDR output" : ", SDR output"))
                            .c_str());

  static bool frame_generation_registered = false;
  if (!frame_generation_registered && (IsFrameGenerationInUse() || GetFrameGenerationNotice({}) != 0)) {
    frame_generation_registered = true;
    reshade::register_overlay("OSD", OnFrameGenerationStatus);
    reshade::register_event<reshade::addon_event::reshade_present>(OnFrameGenerationPresent);
  }
}

// The recomp's copy of the front buffer before the HUD, the only 10-bit image it just copies to and samples.
bool OnCopyTextureRegion(
    reshade::api::command_list* cmd_list,
    reshade::api::resource source,
    uint32_t source_subresource,
    const reshade::api::subresource_box* source_box,
    reshade::api::resource dest,
    uint32_t dest_subresource,
    const reshade::api::subresource_box* dest_box,
    reshade::api::filter_mode filter) {
  const auto desc = cmd_list->get_device()->get_resource_desc(dest);
  if (desc.type == reshade::api::resource_type::texture_2d
      && desc.texture.format == reshade::api::format::r10g10b10a2_unorm
      && desc.usage == (reshade::api::resource_usage::copy_dest | reshade::api::resource_usage::shader_resource)) {
    frame_tracker.OnSnapshot();
    trace_draws = false;
  }
  return false;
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

// Edits the game's shaders before ReShade and the driver see them, so the pipelines stay the game's own.
int32_t __stdcall OnCreateShaderModule(
    void* device, const ShaderModuleCreateInfo* create_info, const void* allocator, uint64_t* shader_module) {
  renodx::utils::xenos_spirv::GuestShader shader(std::span(create_info->code, create_info->code_size / sizeof(uint32_t)));
  std::vector<uint32_t> edited;
  if (shader.fingerprint == fh1ri::MOVIE_DECODE) {
    edited = shader.WithHash(MOVIE_DECODE_HASH);
  } else if (shader.fingerprint == fh1ri::UI_IMAGE) {
    edited = shader.WithHash(UI_IMAGE_HASH);
  } else if (shader.fingerprint != 0) {
    const auto composite = std::ranges::lower_bound(fh1ri::COMPOSITES, shader.fingerprint, {}, &fh1ri::Composite::fingerprint);
    if (composite != fh1ri::COMPOSITES.end() && composite->fingerprint == shader.fingerprint) {
      const std::span<const uint8_t> tail = __composite_tail;
      edited = shader.AppendTail(
          std::span(reinterpret_cast<const uint32_t*>(tail.data()), tail.size() / sizeof(uint32_t)),
          {.constant_index = composite->constant_index, .register_store = composite->register_store},
          COMPOSITE_HASH);
      if (edited.empty()) {
        reshade::log::message(reshade::log::level::warning, "fh1ri: a composite isn't as expected, its scenes are shown as SDR.");
      } else {
        ++edited_composites;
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
                        upgrades_set ? "fh1ri: HDR stand-in upgrade armed." : "fh1ri: HDR stand-in upgrade not set.");

  if (device->get_api() != reshade::api::device_api::vulkan || original_create_shader_module != nullptr) return;
  const auto get_device_proc_address = reinterpret_cast<void*(__stdcall*)(void*, const char*)>(
      GetProcAddress(reshade::internal::get_reshade_module_handle(), "vkGetDeviceProcAddr"));
  if (get_device_proc_address == nullptr) {
    reshade::log::message(reshade::log::level::error, "fh1ri: ReShade has no vkGetDeviceProcAddr, the game is shown as SDR.");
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
    reshade::log::message(reshade::log::level::error, std::format("fh1ri: shader hook failed: {}", error.what()).c_str());
  }
}

// Test aid: with a <exe dir>\renodx-dev folder present at launch, fh1ri-override.ini in it (Key=value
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
  if (frame % 600 == 0) {
    reshade::log::message(
        reshade::log::level::info,
        std::format("fh1ri: composites edited {}, drawn {}, movie decodes {}, encoded frames {}, SDR frames {}, "
                    "longest run without a swap {} composites, over 8: {}",
                    edited_composites.load(), composite_count.exchange(0), movie_decode_count.exchange(0),
                    encoded_frame_count.exchange(0), sdr_frame_count.exchange(0), longest_run_without_swap.exchange(0),
                    long_runs_without_swap.exchange(0))
            .c_str());
  }
  const auto path = renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev" / "fh1ri-override.ini";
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
    reshade::log::message(reshade::log::level::info, ("fh1ri: dev override " + key + "=" + std::to_string(value)).c_str());
  }
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Forza Horizon (ReImagined static recomp)";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      // Lets the presenter pass tell real injected values from an empty push constant range.
      shader_injection.injection_valid = 1.f;

      // Vulkan: the presenter's HDR output layout already has push constants; append after them.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_overlay("OSD", OnFrameGenerationStatus);
      reshade::unregister_event<reshade::addon_event::reshade_present>(OnFrameGenerationPresent);
      reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
      if (original_create_shader_module != nullptr) {
        renodx::utils::detour::Uninstall(std::array{
            renodx::utils::detour::Function(
                &original_create_shader_module, &OnCreateShaderModule,
                renodx::utils::detour::ThreadPolicy::CALLER_GUARANTEES_QUIESCENCE),
        });
      }
      reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
      reshade::unregister_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegion);
      reshade::unregister_event<reshade::addon_event::present>(OnPresentDevOverride);
      reshade::unregister_event<reshade::addon_event::draw>(OnTraceDraw);
      reshade::unregister_event<reshade::addon_event::draw_indexed>(OnTraceDrawIndexed);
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
    reshade::register_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegion);
    std::error_code error;
    if (std::filesystem::is_directory(renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev", error)) {
      trace_frames = true;
      reshade::register_event<reshade::addon_event::present>(OnPresentDevOverride);
      reshade::register_event<reshade::addon_event::draw>(OnTraceDraw);
      reshade::register_event<reshade::addon_event::draw_indexed>(OnTraceDrawIndexed);
    }
  } else if (fdw_reason == DLL_PROCESS_DETACH) {
    reshade::unregister_addon(h_module);
  }

  return TRUE;
}
