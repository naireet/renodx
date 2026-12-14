/*
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <windows.h>

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <mutex>
#include <shared_mutex>
#include <span>
#include <sstream>
#include <unordered_map>

#include <include/reshade.hpp>

#include "../../utils/render.hpp"
#include "../../utils/resource.hpp"

// Games with native Streamline place its swapchain proxy above ReShade (game -> Streamline -> ReShade -> DXGI).
// DLSS Frame Generation then reads the backbuffer clone before ReShade's present event, where the swap chain proxy
// pass normally encodes HDR10. The clone still holds sRGB-encoded HDR above 1.0 at that point, and DLSS-G clips it
// in generated frames only, so highlights flicker between real and generated frames. Encoding the clone at the
// game's own transition to PRESENT hands Streamline output-encoded [0, 1] frames; the proxy pass then only copies.
namespace frame_generation {

// Frame generation presents more than once per game frame; fall back to the regular proxy encode after this many
// presents without a pre-encoded frame.
static constexpr uint32_t MAX_PRESENTS_WITHOUT_ENCODE = 4;
static constexpr uint32_t MAX_LOGGED_BARRIERS = 8;

struct EncodeState {
  std::shared_mutex mutex;
  reshade::api::device* device = nullptr;
  reshade::api::resource scratch = {0u};
  reshade::api::resource_desc scratch_desc = {};
  std::unordered_map<uint64_t, renodx::utils::render::RenderPass> passes_by_clone;
};

static EncodeState encode_state;
static bool enabled = false;
static std::span<const std::uint8_t> vertex_shader;
static std::span<const std::uint8_t> pixel_shader;
static float* shader_injection = nullptr;
static size_t shader_injection_size = 0;
static float* preencoded_flag = nullptr;
static renodx::utils::render::ConstantBuffersSlots constant_buffer_slot = {.slot = 13, .space = 50};
static std::atomic_uint32_t presents_since_encode = MAX_PRESENTS_WITHOUT_ENCODE;
static std::atomic_uint32_t logged_barriers = 0u;

static void DestroyPasses(reshade::api::device* device) {
  for (auto& [clone, pass] : encode_state.passes_by_clone) {
    pass.DestroyAll(device);
  }
  encode_state.passes_by_clone.clear();
}

static void OnBarrier(
    reshade::api::command_list* cmd_list,
    uint32_t count,
    const reshade::api::resource* resources,
    const reshade::api::resource_usage* old_states,
    const reshade::api::resource_usage* new_states) {
  // D3D12 PRESENT and COMMON share a value that ReShade reports as general.
  for (uint32_t i = 0; i < count; ++i) {
    if (new_states[i] != reshade::api::resource_usage::general) continue;

    reshade::api::resource clone = {0u};
    reshade::api::resource_desc clone_desc = {};
    renodx::utils::resource::GetResourceInfo(resources[i], [&](const renodx::utils::resource::ResourceInfo& info) {
      if (!info.is_swap_chain || info.destroyed) return;
      clone = info.clone;
      clone_desc = info.clone_desc;
    });
    if (clone.handle == 0u) continue;

    // Streamline issues its own present transitions for generated frames from inside the game's Present call; only
    // the game's transition marks a freshly rendered frame. The first stack frame outside this add-on and ReShade is
    // the module that issued the barrier.
    const auto module_from_address = [](const void* address) {
      HMODULE module = nullptr;
      GetModuleHandleExW(
          GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
          static_cast<LPCWSTR>(address),
          &module);
      return module;
    };
    static const HMODULE addon_module = module_from_address(reinterpret_cast<const void*>(&OnBarrier));
    static const HMODULE game_module = GetModuleHandleW(nullptr);
    const HMODULE reshade_module = reshade::internal::get_reshade_module_handle();
    std::array<void*, 32> frames = {};
    const auto frame_count = RtlCaptureStackBackTrace(0, static_cast<DWORD>(frames.size()), frames.data(), nullptr);
    HMODULE caller_module = nullptr;
    for (uint32_t frame_index = 0; frame_index < frame_count; ++frame_index) {
      const HMODULE module = module_from_address(frames[frame_index]);
      if (module == nullptr || module == addon_module || module == reshade_module) continue;
      caller_module = module;
      break;
    }
    const bool is_game_barrier = (caller_module == game_module);
    if (logged_barriers.fetch_add(1u) < MAX_LOGGED_BARRIERS) {
      std::array<wchar_t, MAX_PATH> caller_path = {};
      GetModuleFileNameW(caller_module, caller_path.data(), static_cast<DWORD>(caller_path.size()));
      std::stringstream s;
      s << "frame_generation::OnBarrier(" << (is_game_barrier ? "encode" : "skip");
      s << ", backbuffer: " << PRINT_PTR(resources[i].handle);
      s << ", old_state: " << old_states[i];
      s << ", caller: " << std::filesystem::path(caller_path.data()).filename().string();
      s << ", thread: " << GetCurrentThreadId();
      s << ")";
      reshade::log::message(reshade::log::level::info, s.str().c_str());
    }
    if (!is_game_barrier) continue;

    auto* device = cmd_list->get_device();
    std::unique_lock lock(encode_state.mutex);
    if (encode_state.scratch.handle == 0u
        || encode_state.scratch_desc.texture.width != clone_desc.texture.width
        || encode_state.scratch_desc.texture.height != clone_desc.texture.height
        || encode_state.scratch_desc.texture.format != clone_desc.texture.format) {
      if (encode_state.scratch.handle != 0u) {
        encode_state.device->destroy_resource(encode_state.scratch);
        encode_state.scratch = {0u};
      }
      auto scratch_desc = clone_desc;
      scratch_desc.usage = reshade::api::resource_usage::shader_resource | reshade::api::resource_usage::copy_dest;
      scratch_desc.flags = reshade::api::resource_flags::none;
      scratch_desc.heap = reshade::api::memory_heap::gpu_only;
      if (!device->create_resource(
              scratch_desc,
              nullptr,
              reshade::api::resource_usage::shader_resource,
              &encode_state.scratch)) {
        reshade::log::message(reshade::log::level::error, "frame_generation::OnBarrier(Failed to create scratch texture)");
        return;
      }
      encode_state.device = device;
      encode_state.scratch_desc = scratch_desc;
      DestroyPasses(device);
    }

    auto& pass = encode_state.passes_by_clone[clone.handle];
    if (pass.render_target_slots.resources.empty()) {
      pass.render_target_slots.resources = {clone};
      pass.shader_resource_slots.resources = {encode_state.scratch};
      pass.render_target_load_op = reshade::api::render_pass_load_op::discard;
      pass.pipeline_subobjects.vertex_shader = vertex_shader;
      pass.pipeline_subobjects.pixel_shader = pixel_shader;
      pass.push_constants[constant_buffer_slot] = std::span<const float>(shader_injection, shader_injection_size);
    }

    // The game never transitions the clone, so it is in COMMON here; return it there for Streamline.
    const std::array copy_resources = {clone, encode_state.scratch};
    const std::array copy_old_states = {reshade::api::resource_usage::general, reshade::api::resource_usage::shader_resource};
    const std::array copy_new_states = {reshade::api::resource_usage::copy_source, reshade::api::resource_usage::copy_dest};
    cmd_list->barrier(
        static_cast<uint32_t>(copy_resources.size()), copy_resources.data(), copy_old_states.data(), copy_new_states.data());
    cmd_list->copy_resource(clone, encode_state.scratch);
    const std::array draw_old_states = {reshade::api::resource_usage::copy_source, reshade::api::resource_usage::copy_dest};
    const std::array draw_new_states = {reshade::api::resource_usage::render_target, reshade::api::resource_usage::shader_resource};
    cmd_list->barrier(
        static_cast<uint32_t>(copy_resources.size()), copy_resources.data(), draw_old_states.data(), draw_new_states.data());

    if (!pass.Render(cmd_list)) {
      reshade::log::message(reshade::log::level::warning, "frame_generation::OnBarrier(Encode pass failed)");
      pass.DestroyAll(device);
      encode_state.passes_by_clone.erase(clone.handle);
      cmd_list->barrier(clone, reshade::api::resource_usage::render_target, reshade::api::resource_usage::general);
      continue;
    }
    cmd_list->barrier(clone, reshade::api::resource_usage::render_target, reshade::api::resource_usage::general);
    presents_since_encode.store(0u);
  }
}

// Must run before the swap chain proxy pass so it reads the current flag.
static void OnPresent(
    reshade::api::command_queue* /*queue*/,
    reshade::api::swapchain* /*swapchain*/,
    const reshade::api::rect* /*source_rect*/,
    const reshade::api::rect* /*dest_rect*/,
    uint32_t /*dirty_rect_count*/,
    const reshade::api::rect* /*dirty_rects*/) {
  const bool preencoded = presents_since_encode.fetch_add(1u) < MAX_PRESENTS_WITHOUT_ENCODE;
  *preencoded_flag = preencoded ? 1.f : 0.f;
}

static void OnDestroySwapchain(reshade::api::swapchain* swapchain, bool /*resize*/) {
  std::unique_lock lock(encode_state.mutex);
  DestroyPasses(swapchain->get_device());
  presents_since_encode.store(MAX_PRESENTS_WITHOUT_ENCODE);
}

static void OnDestroyDevice(reshade::api::device* device) {
  std::unique_lock lock(encode_state.mutex);
  if (encode_state.device != device) return;
  DestroyPasses(device);
  if (encode_state.scratch.handle != 0u) {
    device->destroy_resource(encode_state.scratch);
    encode_state.scratch = {0u};
  }
  encode_state.device = nullptr;
}

template <typename T>
static void Use(DWORD fdw_reason, T* injection, float* new_preencoded_flag) {
  if (!enabled) return;
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      shader_injection = reinterpret_cast<float*>(injection);
      shader_injection_size = sizeof(T) / sizeof(uint32_t);
      preencoded_flag = new_preencoded_flag;
      reshade::register_event<reshade::addon_event::barrier>(OnBarrier);
      reshade::register_event<reshade::addon_event::present>(OnPresent);
      reshade::register_event<reshade::addon_event::destroy_swapchain>(OnDestroySwapchain);
      reshade::register_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      reshade::log::message(reshade::log::level::info, "frame_generation::Use(Encoding before frame generation)");
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::barrier>(OnBarrier);
      reshade::unregister_event<reshade::addon_event::present>(OnPresent);
      reshade::unregister_event<reshade::addon_event::destroy_swapchain>(OnDestroySwapchain);
      reshade::unregister_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      break;
  }
}

}  // namespace frame_generation
