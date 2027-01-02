/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#include <array>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <span>
#include <string>
#include <string_view>
#include <system_error>
#include <unordered_map>
#include <utility>
#include <vector>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <nvsdk_ngx_defs.h>
#include <nvsdk_ngx_defs_dlssg.h>
#include <nvsdk_ngx_params.h>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/date.hpp"
#include "../../utils/hash.hpp"
#include "../../utils/minhook.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/resource.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"

namespace {

renodx::mods::shader::CustomShaders custom_shaders;

// Replacements for the game's own (guest) shaders by the guest shader ID, which the recomp's shader
// recompiler writes into every module as an OpString. The ID comes from the game's binary, so it
// survives recomp updates, while the CRC32 of the translated SPIR-V changes with nearly all of them.
std::unordered_map<uint32_t, std::span<const uint8_t>> guest_shaders;

// Swaps the guest shader before RenoDX sees the pipeline. RenoDX then tracks the replacement under
// the replacement's own CRC32, so this must be registered before the RenoDX modules' handlers.
bool OnCreatePipeline(
    reshade::api::device* device,
    reshade::api::pipeline_layout layout,
    uint32_t subobject_count,
    const reshade::api::pipeline_subobject* subobjects) {
  constexpr uint32_t SPIRV_MAGIC = 0x07230203;
  constexpr uint32_t OP_STRING = 7;
  constexpr uint32_t OP_TYPE_VOID = 19;
  bool replaced = false;
  for (const auto& subobject : std::span(subobjects, subobject_count)) {
    if (subobject.type != reshade::api::pipeline_subobject_type::pixel_shader) continue;
    auto* desc = static_cast<reshade::api::shader_desc*>(subobject.data);
    const std::span words(static_cast<const uint32_t*>(desc->code), desc->code_size / sizeof(uint32_t));
    if (words.size() < 6 || words[0] != SPIRV_MAGIC) continue;

    for (size_t position = 5; position < words.size();) {
      const uint32_t opcode = words[position] & 0xFFFFu;
      const uint32_t word_count = words[position] >> 16u;
      if (word_count == 0 || opcode == OP_TYPE_VOID) break;
      if (opcode == OP_STRING && word_count > 2) {
        const std::string_view text(reinterpret_cast<const char*>(&words[position + 2]));
        const auto shader = (text.starts_with("0x"))
                                ? guest_shaders.find(static_cast<uint32_t>(std::strtoul(text.data(), nullptr, 16)))
                                : guest_shaders.end();
        if (shader != guest_shaders.end()) {
          reshade::log::message(
              reshade::log::level::info, ("driveclub: replacing guest shader " + std::string(text)).c_str());
          desc->code = shader->second.data();
          desc->code_size = shader->second.size();
          desc->entry_point = "main";
          replaced = true;
          break;
        }
      }
      position += word_count;
    }
  }
  return replaced;
}

ShaderInjectData shader_injection;

// Bloom of everything but the menus' 3D scene, and of that scene (the car select's showroom). OnPresentSelectBloom
// picks the one the composites get.
float bloom_strength = 1.f;
float menu_bloom_strength = 1.f;
// Where the recomp loaded the game's executable, 0 until it is found.
uintptr_t game_image = 0;

// The recomp's present chain only becomes HDR capable with its own HDR output on (launcher
// hdr=1, DC_HDR=1): the swapchain is then HDR10 and its inverse-tonemap pass is replaced here.
// With HDR off the add-on stays inert and the game looks vanilla.
bool hdr_output_enabled = false;
float force_dlss_hdr_input = 1.f;
// DLSS Frame Generation was on at start (launcher, Frame generation). The presenter's frames are then
// encoded before it instead of after it (frame_generation.hlsli).
bool encode_before_frame_generation = false;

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
      {"FxMenuBloom", 50.f},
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
        {
            "ToneMapType",
            {
                .binding = &shader_injection.tone_map_type,
                .tooltip = "Vanilla: the original game. RenoDRT: the original picture with highlights extended to the peak. "
                           "PsychoV-35: the same picture and sliders, mapped to the display with a model of the eye's cones.",
                .labels = {"Vanilla", "RenoDRT", "PsychoV-35"},
            },
        },
        {"ToneMapPeakNits", {.binding = &shader_injection.peak_white_nits}},
        {"ToneMapGameNits", {.binding = &shader_injection.diffuse_white_nits}},
        {"ToneMapGammaCorrection", {.binding = &shader_injection.gamma_correction}},
        {"SceneGradeStrength", {.binding = &shader_injection.scene_grade_strength}},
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
        {"FxBloom", &bloom_strength},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "FxMenuBloom",
            .binding = &menu_bloom_strength,
            .default_value = 50.f,
            .label = "Menu Bloom",
            .section = "Effects",
            .tooltip = "Bloom of the 3D scene behind the menus, such as the car select, in place of Bloom. Lower removes the "
                       "haze around bright cars. Races are not affected. 50 = the original game.",
            .max = 100.f,
            .is_enabled = []() { return shader_injection.tone_map_type > 0.f && game_image != 0; },
            .parse = [](float value) { return value * 0.02f; },
        },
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
            .key = "CompareRows",
            .binding = &shader_injection.custom_compare_rows,
            .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
            .default_value = 0.f,
            .label = "Compare Rows",
            .section = "Effects",
            .tooltip = "Draws every other row as the original game, for measuring both pictures in one screenshot.",
            .is_visible = []() { return false; },
        },
        new renodx::utils::settings::Setting{
            .key = "ForceDlssHdrInput",
            .binding = &force_dlss_hdr_input,
            .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
            .default_value = 1.f,
            .label = "DLSS HDR Input",
            .section = "Upscaling",
            .tooltip = "The recomp feeds DLSS the game's linear HDR scene but creates it in SDR mode, which clips highlights. "
                       "On: create DLSS and DLSS Frame Generation with HDR input. Takes effect on the next game start.",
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
      {"FxMenuBloom", 50.f},
      {"FxHighlightBoost", 0.f},
      {"ColorGradeTemperature", 50.f},
      {"ColorGradeTint", 50.f},
  });
}

// Mirror of the recomp's DLSS bridge ABI (gpu/dlss_bridge/dlss_bridge.h, ABI 2 and up), only as far
// as FrameGenEvaluate. Vulkan handles are kept opaque and formats are VkFormat values.
struct DcDlssFeature {
  uint32_t input_width;
  uint32_t input_height;
  uint32_t output_width;
  uint32_t output_height;
  int32_t quality;
  int32_t depth_inverted;
  uint32_t preset;
  int32_t hdr;
};

struct DcDlssImage {
  void* image;
  void* view;
  uint32_t subresource_range[5];
  uint32_t format;
  uint32_t width;
  uint32_t height;
};

struct DcDlssgFeature {
  uint32_t width;
  uint32_t height;
  uint32_t format;
  uint32_t render_width;
  uint32_t render_height;
};

struct DcDlssgEvaluate {
  DcDlssImage backbuffer;
  DcDlssImage depth;
  DcDlssImage motion;
  DcDlssImage output;
  DcDlssImage hudless;
  float jitter_x;
  float jitter_y;
  float camera_near;
  float camera_far;
  float camera_fov;
  int32_t depth_inverted;
  int32_t reset;
  uint32_t multi_frame_count;
  uint32_t multi_frame_index;
  int32_t has_matrices;
  float view_to_clip[4][4];
  float clip_to_prev_clip[4][4];
  float prev_clip_to_clip[4][4];
};

using DcDlssCreateFeature = int32_t (*)(void* command, const DcDlssFeature* feature);
using DcDlssFrameGenCreate = int32_t (*)(void* command, const DcDlssgFeature* feature);
using DcDlssFrameGenEvaluate = int32_t (*)(void* command, const DcDlssgEvaluate* evaluate);

struct DcDlssApi {
  uint32_t abi;
  void* configure;
  void* instance_extensions;
  void* device_extensions;
  void* initialize;
  DcDlssCreateFeature create_feature;
  void* evaluate;
  void* release_feature;
  void* shutdown;
  void* frame_gen_max_count;
  DcDlssFrameGenCreate frame_gen_create;
  DcDlssFrameGenEvaluate frame_gen_evaluate;
};

using DcDlssGetApi = const DcDlssApi* (*)();
using NgxVulkanEvaluateFeature = NVSDK_NGX_Result(NVSDK_CONV*)(
    void* command, const NVSDK_NGX_Handle* feature, const NVSDK_NGX_Parameter* parameters, void* callback);

constexpr uint32_t VK_FORMAT_R8G8B8A8_UNORM_VALUE = 37;
constexpr uint32_t VK_FORMAT_R16G16B16A16_SFLOAT_VALUE = 97;

DcDlssCreateFeature original_dlss_create_feature = nullptr;
DcDlssFrameGenCreate original_dlss_frame_gen_create = nullptr;
DcDlssFrameGenEvaluate original_dlss_frame_gen_evaluate = nullptr;
NgxVulkanEvaluateFeature original_ngx_evaluate_feature = nullptr;
thread_local bool evaluating_frame_gen = false;

int32_t DlssCreateFeatureWithHdrInput(void* command, const DcDlssFeature* feature) {
  DcDlssFeature hdr_feature = *feature;
  hdr_feature.hdr = 1;
  return original_dlss_create_feature(command, &hdr_feature);
}

NVSDK_NGX_Result NVSDK_CONV NgxEvaluateFeatureWithHdrColor(
    void* command, const NVSDK_NGX_Handle* feature, const NVSDK_NGX_Parameter* parameters, void* callback) {
  if (evaluating_frame_gen) {
    const_cast<NVSDK_NGX_Parameter*>(parameters)->Set(NVSDK_NGX_DLSSG_Parameter_ColorBuffersHDR, 1u);
  }
  return original_ngx_evaluate_feature(command, feature, parameters, callback);
}

renodx::utils::minhook::Function ngx_evaluate_feature_hook = {
    NgxVulkanEvaluateFeature{nullptr},
    &NgxEvaluateFeatureWithHdrColor,
    &original_ngx_evaluate_feature,
};

// Frame Generation runs on the presenter's frames before the recomp's HDR output pass. The recomp
// describes them as R8G8B8A8 SDR, but they are upgraded to RGBA16F and hold PQ, so NGX is told the real
// format and that the colour is HDR. The bridge has no field for the latter.
int32_t DlssFrameGenCreateWithHdrColor(void* command, const DcDlssgFeature* feature) {
  if (ngx_evaluate_feature_hook.target == nullptr) {
    HMODULE ngx = GetModuleHandleW(L"_nvngx.dll");
    if (ngx != nullptr) {
      ngx_evaluate_feature_hook.target =
          reinterpret_cast<void*>(GetProcAddress(ngx, "NVSDK_NGX_VULKAN_EvaluateFeature"));
    }
    try {
      renodx::utils::minhook::Create(ngx_evaluate_feature_hook);
      renodx::utils::minhook::Enable(ngx_evaluate_feature_hook);
      reshade::log::message(reshade::log::level::info, "driveclub: DLSS Frame Generation runs on HDR colour.");
    } catch (const std::exception& e) {
      reshade::log::message(
          reshade::log::level::warning, (std::string("driveclub: Frame Generation HDR hook failed: ") + e.what()).c_str());
    }
  }
  DcDlssgFeature hdr_feature = *feature;
  if (hdr_feature.format == VK_FORMAT_R8G8B8A8_UNORM_VALUE) {
    hdr_feature.format = VK_FORMAT_R16G16B16A16_SFLOAT_VALUE;
  }
  return original_dlss_frame_gen_create(command, &hdr_feature);
}

int32_t DlssFrameGenEvaluateWithHdrColor(void* command, const DcDlssgEvaluate* evaluate) {
  DcDlssgEvaluate hdr_evaluate = *evaluate;
  // An image that wasn't upgraded keeps its format: 8 bits clip highlights at paper white, in generated
  // frames only when it is the output.
  std::string upgraded_images;
  for (auto& [name, image] : {
           std::pair{"frame", &hdr_evaluate.backbuffer},
           std::pair{"generated", &hdr_evaluate.output},
           std::pair{"without UI", &hdr_evaluate.hudless},
       }) {
    if (image->image == nullptr) continue;
    const auto* info = renodx::utils::resource::GetResourceInfo({reinterpret_cast<uint64_t>(image->image)});
    const bool is_upgraded = info != nullptr && info->upgraded;
    if (is_upgraded) {
      image->format = VK_FORMAT_R16G16B16A16_SFLOAT_VALUE;
    }
    upgraded_images += std::string(" ") + name + "=" + (is_upgraded ? "16-bit" : "8-bit");
  }
  static std::string logged_images;
  if (upgraded_images != logged_images) {
    logged_images = upgraded_images;
    reshade::log::message(reshade::log::level::info, ("driveclub: Frame Generation images:" + upgraded_images).c_str());
  }
  evaluating_frame_gen = true;
  const int32_t result = original_dlss_frame_gen_evaluate(command, &hdr_evaluate);
  evaluating_frame_gen = false;
  return result;
}

renodx::utils::minhook::Function dlss_create_feature_hook = {
    DcDlssCreateFeature{nullptr},
    &DlssCreateFeatureWithHdrInput,
    &original_dlss_create_feature,
};
renodx::utils::minhook::Function dlss_frame_gen_create_hook = {
    DcDlssFrameGenCreate{nullptr},
    &DlssFrameGenCreateWithHdrColor,
    &original_dlss_frame_gen_create,
};
renodx::utils::minhook::Function dlss_frame_gen_evaluate_hook = {
    DcDlssFrameGenEvaluate{nullptr},
    &DlssFrameGenEvaluateWithHdrColor,
    &original_dlss_frame_gen_evaluate,
};
bool dlss_hook_installed = false;

// The menus and the races share composites, so the shader can't tell them apart. The loaded track can: behind the
// menus it is a "<country>_landscape_gui". The recomp's Discord status reads it the same way (runtime_discord.c, game
// version 1.28). Anything unreadable counts as a race, so a failure leaves Menu Bloom without effect.
void OnPresentSelectBloom(
    reshade::api::command_queue* queue,
    reshade::api::swapchain* swapchain,
    const reshade::api::rect* source_rect,
    const reshade::api::rect* dest_rect,
    uint32_t dirty_rect_count,
    const reshade::api::rect* dirty_rects) {
  static bool is_menu_scene = false;
  static std::chrono::steady_clock::time_point last_check;
  const auto now = std::chrono::steady_clock::now();
  if (now - last_check >= std::chrono::milliseconds(100)) {
    last_check = now;

    // Fails instead of faulting on memory the game has freed.
    const auto read = [](uintptr_t address, void* value, size_t size) {
      SIZE_T read_size = 0;
      const BOOL succeeded =
          ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<const void*>(address), value, size, &read_size);
      return succeeded != FALSE && read_size == size;
    };

    static bool searched_image = false;
    if (!searched_image) {
      searched_image = true;
      // The recomp keeps the executable below 64 GiB (runtime_low_map). It is recognised by the start of the camera
      // setup function, which the recomp only patches in VR.
      constexpr uintptr_t LOW_MEMORY_START = 0x0800000000;
      constexpr uintptr_t LOW_MEMORY_END = 0x1000000000;
      constexpr uintptr_t SIGNATURE_OFFSET = 0x72D9E0;
      constexpr std::array<uint8_t, 13> SIGNATURE = {
          0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56, 0x53, 0x50, 0x49, 0x89, 0xD6};
      MEMORY_BASIC_INFORMATION region = {};
      for (uintptr_t address = LOW_MEMORY_START; address < LOW_MEMORY_END; address += region.RegionSize) {
        if (VirtualQuery(reinterpret_cast<const void*>(address), &region, sizeof(region)) == 0) break;
        address = reinterpret_cast<uintptr_t>(region.BaseAddress);
        if (region.State != MEM_COMMIT || region.AllocationBase != region.BaseAddress) continue;
        std::array<uint8_t, SIGNATURE.size()> code = {};
        if (read(address + SIGNATURE_OFFSET, code.data(), code.size()) && code == SIGNATURE) {
          game_image = address;
          break;
        }
      }
      if (game_image == 0) {
        reshade::log::message(
            reshade::log::level::warning, "driveclub: game version not recognised, Menu Bloom has no effect.");
      }
    }

    uintptr_t game = 0;
    uintptr_t world = 0;
    uintptr_t race_settings = 0;
    std::array<uint64_t, 2> track_length_and_capacity = {};
    std::string track_name;
    if (game_image != 0
        && read(game_image + 0x1911100, &game, sizeof(game))
        && read(game + 0x968, &world, sizeof(world))
        && read(world + 0xF8, &race_settings, sizeof(race_settings))
        && read(race_settings + 0x108, track_length_and_capacity.data(), sizeof(track_length_and_capacity))) {
      // The track's name is a std::string of the game: up to 15 characters in place, longer text behind a pointer.
      const auto [length, capacity] = track_length_and_capacity;
      uintptr_t text_address = race_settings + 0xF8;
      const bool has_text = length < 64 && capacity >= length
                            && (capacity <= 15 || read(text_address, &text_address, sizeof(text_address)));
      if (has_text) {
        track_name.resize(length);
        if (!read(text_address, track_name.data(), length)) {
          track_name.clear();
        }
      }
    }
    is_menu_scene = track_name.find("landscape") != std::string::npos;

    static std::string logged_track_name;
    if (track_name != logged_track_name) {
      logged_track_name = track_name;
      reshade::log::message(
          reshade::log::level::info,
          ("driveclub: track \"" + track_name + "\", " + (is_menu_scene ? "Menu Bloom" : "Bloom")).c_str());
    }
  }
  // Every frame, so a slider moved in the overlay shows at once.
  shader_injection.custom_bloom = (is_menu_scene ? menu_bloom_strength : bloom_strength);
}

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

#ifndef NDEBUG
// Debug builds only: when <exe dir>\renodx-dev\capture.request exists, the next presented images are
// saved as raw back buffer pixels (present-<n>.<width>x<height>.a2b10g10r10). With Frame Generation the
// recomp presents generated and real frames in turn, so neighbours show whether they match.
void OnReShadePresentCapture(reshade::api::effect_runtime* runtime) {
  constexpr size_t CAPTURE_COUNT = 6;
  static std::vector<std::vector<uint32_t>> captures;
  static uint32_t frame = 0;
  const auto directory = renodx::utils::platform::GetCurrentProcessPath().parent_path() / "renodx-dev";
  std::error_code error;
  if (captures.empty()) {
    if (++frame % 30 != 0 || !std::filesystem::remove(directory / "capture.request", error)) return;
    captures.reserve(CAPTURE_COUNT);
  }
  uint32_t width = 0;
  uint32_t height = 0;
  runtime->get_screenshot_width_and_height(&width, &height);
  auto& pixels = captures.emplace_back(static_cast<size_t>(width) * height);
  if (!runtime->capture_screenshot(pixels.data())) {
    reshade::log::message(reshade::log::level::warning, "driveclub: present capture failed.");
  }
  if (captures.size() < CAPTURE_COUNT) return;
  for (size_t i = 0; i < captures.size(); ++i) {
    std::ofstream file(
        directory / ("present-" + std::to_string(i) + "." + std::to_string(width) + "x" + std::to_string(height) + ".a2b10g10r10"),
        std::ios::binary);
    file.write(reinterpret_cast<const char*>(captures[i].data()), static_cast<std::streamsize>(captures[i].size() * sizeof(uint32_t)));
  }
  captures.clear();
  reshade::log::message(reshade::log::level::info, "driveclub: present capture saved.");
}
#endif

void OnInitDevice(reshade::api::device* device) {
  if (dlss_hook_installed || force_dlss_hdr_input == 0.f) return;

  // The bridge is loaded before the device exists: the recomp queries its Vulkan extensions.
  HMODULE bridge = GetModuleHandleW(L"driveclub_dlss.dll");
  if (bridge == nullptr) return;
  auto get_api = reinterpret_cast<DcDlssGetApi>(GetProcAddress(bridge, "DcDlssGetApi"));
  if (get_api == nullptr) return;
  const DcDlssApi* api = get_api();
  if (api == nullptr || api->abi < 2 || api->create_feature == nullptr) return;

  try {
    dlss_create_feature_hook.target = reinterpret_cast<void*>(api->create_feature);
    renodx::utils::minhook::Initialize();
    renodx::utils::minhook::Create(dlss_create_feature_hook);
    renodx::utils::minhook::Enable(dlss_create_feature_hook);
    dlss_frame_gen_create_hook.target = reinterpret_cast<void*>(api->frame_gen_create);
    dlss_frame_gen_evaluate_hook.target = reinterpret_cast<void*>(api->frame_gen_evaluate);
    for (const auto* hook : {&dlss_frame_gen_create_hook, &dlss_frame_gen_evaluate_hook}) {
      renodx::utils::minhook::Create(*hook);
      renodx::utils::minhook::Enable(*hook);
    }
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

      const char* dc_hdr = std::getenv("DC_HDR");
      hdr_output_enabled = dc_hdr != nullptr && std::string_view(dc_hdr) == "1";

      renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
      if (!hdr_output_enabled) {
        reshade::log::message(reshade::log::level::warning, "driveclub: DC_HDR is not 1, staying inactive.");
        break;
      }

      // The recomp's HDR output pass (replaced by output_0xB0DFAA64) scales the frame by its own
      // paper white, which it reads from data\user\hdr.ini at start (launcher hdr_paper, Page Up /
      // Page Down in game). Host passes get no RenoDX constants, so the guest composite is scaled
      // against that paper white instead: scene white lands at Game Brightness, UI at paper white.
      shader_injection.custom_output_paper = 200.f;
      if (const char* user_directory = std::getenv("DC_GPU_USER_DIR"); user_directory != nullptr) {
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

      const char* frame_generation = std::getenv("DC_FRAME_GEN");
      encode_before_frame_generation = frame_generation != nullptr && std::string_view(frame_generation) == "dlss";
      if (encode_before_frame_generation) {
        // The images Frame Generation writes. Unlike the presenter's other frames the recomp creates them
        // without the mutable format flag, so their format is typed here and the rules above skip them.
        for (const auto& [width, height] : {std::pair{BACK_BUFFER, ANY}, std::pair{ANY, BACK_BUFFER}}) {
          renodx::mods::swapchain::resource_upgrade_infos.push_back({
              .old_format = reshade::api::format::r8g8b8a8_unorm,
              .new_format = reshade::api::format::r16g16b16a16_float,
              .dimensions = {.width = width, .height = height, .depth = ANY},
              .usage_include = reshade::api::resource_usage::unordered_access,
          });
        }
      }

      // Vulkan: guest pipelines carry their own push constants; append the injection after them.
      renodx::mods::shader::allow_multiple_push_constants = true;
      renodx::mods::shader::minimum_constant_buffer_stages = reshade::api::shader_stage::pixel;

      reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);

      for (const auto& [hash, shader] : renodx::mods::shader::CustomShaders{__ALL_CUSTOM_SHADERS}) {
        if (hash == 0x2F15053C || hash == 0xB0DFAA64) {  // The recomp's present and HDR output passes.
          if (encode_before_frame_generation) {
            const std::span<const uint8_t> code = (hash == 0x2F15053C ? __present_encoded : __output_encoded);
            custom_shaders.emplace(hash, renodx::mods::shader::CreateCustomShader(hash, code));
          } else {
            custom_shaders.emplace(hash, shader);
          }
          continue;
        }
        guest_shaders.emplace(hash, shader.code);
        const uint32_t replacement_hash = renodx::utils::hash::ComputeCRC32(shader.code.data(), shader.code.size());
        custom_shaders.emplace(
            replacement_hash, renodx::mods::shader::CreateCustomShader(replacement_hash, shader.code));
      }
      reshade::register_event<reshade::addon_event::create_pipeline>(OnCreatePipeline);
      shader_injection.custom_bloom = bloom_strength;
      reshade::register_event<reshade::addon_event::present>(OnPresentSelectBloom);
#ifndef NDEBUG
      reshade::register_event<reshade::addon_event::present>(OnPresentDevOverride);
      reshade::register_event<reshade::addon_event::reshade_present>(OnReShadePresentCapture);
#endif
      break;
    }
    case DLL_PROCESS_DETACH:
      if (hdr_output_enabled) {
        reshade::unregister_event<reshade::addon_event::present>(OnPresentSelectBloom);
        reshade::unregister_event<reshade::addon_event::create_pipeline>(OnCreatePipeline);
        reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
#ifndef NDEBUG
        reshade::unregister_event<reshade::addon_event::reshade_present>(OnReShadePresentCapture);
        reshade::unregister_event<reshade::addon_event::present>(OnPresentDevOverride);
#endif
        // On process exit (lpv_reserved set) the bridge may already be unmapped: leave it.
        if (dlss_hook_installed && lpv_reserved == nullptr) {
          renodx::utils::minhook::Uninitialize();  // Disables and removes every hook.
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
