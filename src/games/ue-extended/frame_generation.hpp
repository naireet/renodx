/*
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <d3d12.h>
#include <windows.h>

#include <array>
#include <atomic>
#include <bit>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <mutex>
#include <shared_mutex>
#include <span>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>

#include <include/reshade.hpp>

#include "../../utils/render.hpp"
#include "../../utils/resource.hpp"

// Games with native Streamline place its swapchain proxy above ReShade (game -> Streamline -> ReShade -> DXGI).
// With DLSS Frame Generation the game renders into Streamline-owned buffers; Streamline's present thread copies real
// and generated frames into the swapchain buffers, and ReShade's present event (where the swap chain proxy pass
// encodes HDR10) only sees the result. DLSS-G works on sRGB-encoded HDR above 1.0 there and clips it in generated
// frames only, so highlights flicker between real and generated frames. Encoding the game's frame at its own
// transition to PRESENT hands Streamline output-encoded [0, 1] frames; the proxy pass then only copies.
namespace frame_generation {

// Frame generation presents more than once per game frame; fall back to the regular proxy encode after this many
// presents without a pre-encoded frame.
static constexpr uint32_t MAX_PRESENTS_WITHOUT_ENCODE = 4;
static constexpr uint32_t MAX_LOGGED_EVENTS = 24;
static constexpr uint32_t PRESENTS_PER_SUMMARY = 2000;
static constexpr uint32_t MAX_SUMMARIES = 30;

struct EncodeState {
  std::shared_mutex mutex;
  reshade::api::device* device = nullptr;
  reshade::api::resource scratch = {0u};
  reshade::api::resource_desc scratch_desc = {};
  std::unordered_map<uint64_t, renodx::utils::render::RenderPass> passes_by_clone;
  // Resources copied into swapchain buffers: the buffers the game renders its final frame into.
  std::unordered_set<uint64_t> presentation_sources;
};

struct Counters {
  std::atomic_uint32_t presents = 0u;
  std::atomic_uint32_t encodes = 0u;
  std::atomic_uint32_t foreign_present_barriers = 0u;
  std::atomic_uint32_t uncloned_present_barriers = 0u;
  std::atomic_uint32_t unencodable_present_barriers = 0u;
  std::atomic_uint32_t logged_unencodable_barriers = 0u;
  std::atomic_uint32_t copies_from_cloned = 0u;
  std::atomic_uint32_t copies_from_uncloned = 0u;
  std::atomic_uint32_t preencoded_presents = 0u;
  std::atomic_uint32_t logged_barriers = 0u;
  std::atomic_uint32_t logged_copies = 0u;
  std::atomic_uint32_t summaries = 0u;
};

static EncodeState encode_state;
static Counters counters;
static bool enabled = false;
static std::span<const std::uint8_t> vertex_shader;
static std::span<const std::uint8_t> pixel_shader;
static float* shader_injection = nullptr;
static size_t shader_injection_size = 0;
static float* preencoded_flag = nullptr;
static renodx::utils::render::ConstantBuffersSlots constant_buffer_slot = {.slot = 13, .space = 50};
static std::atomic_uint32_t presents_since_encode = MAX_PRESENTS_WITHOUT_ENCODE;

static HMODULE ModuleFromAddress(const void* address) {
  HMODULE module = nullptr;
  GetModuleHandleExW(
      GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
      static_cast<LPCWSTR>(address),
      &module);
  return module;
}

// First stack frame outside this add-on and ReShade: the module that issued the API call.
static HMODULE FindCallerModule() {
  static const HMODULE addon_module = ModuleFromAddress(reinterpret_cast<const void*>(&ModuleFromAddress));
  const HMODULE reshade_module = reshade::internal::get_reshade_module_handle();
  std::array<void*, 32> frames = {};
  const auto frame_count = RtlCaptureStackBackTrace(0, static_cast<DWORD>(frames.size()), frames.data(), nullptr);
  for (uint32_t frame_index = 0; frame_index < frame_count; ++frame_index) {
    const HMODULE module = ModuleFromAddress(frames[frame_index]);
    if (module == nullptr || module == addon_module || module == reshade_module) continue;
    return module;
  }
  return nullptr;
}

static std::string ModuleName(HMODULE module) {
  std::array<wchar_t, MAX_PATH> path = {};
  GetModuleFileNameW(module, path.data(), static_cast<DWORD>(path.size()));
  return std::filesystem::path(path.data()).filename().string();
}

static void DestroyPasses(reshade::api::device* device) {
  for (auto& [clone, pass] : encode_state.passes_by_clone) {
    pass.DestroyAll(device);
  }
  encode_state.passes_by_clone.clear();
}

static void RecordPresentationCopy(reshade::api::resource source, reshade::api::resource dest) {
  bool dest_is_swap_chain = false;
  renodx::utils::resource::GetResourceInfo(dest, [&](const renodx::utils::resource::ResourceInfo& info) {
    dest_is_swap_chain = info.is_swap_chain && !info.destroyed;
  });
  if (!dest_is_swap_chain) return;

  reshade::api::resource_desc source_desc = {};
  reshade::api::resource source_clone = {0u};
  bool source_clone_enabled = false;
  renodx::utils::resource::GetResourceInfo(source, [&](const renodx::utils::resource::ResourceInfo& info) {
    source_desc = info.desc;
    source_clone = info.clone;
    source_clone_enabled = info.clone_enabled;
  });
  if (source_clone.handle == 0u) {
    counters.copies_from_uncloned.fetch_add(1u);
  } else {
    counters.copies_from_cloned.fetch_add(1u);
  }

  bool inserted = false;
  {
    std::unique_lock lock(encode_state.mutex);
    inserted = encode_state.presentation_sources.insert(source.handle).second;
  }
  if (!inserted && counters.logged_copies.load() >= MAX_LOGGED_EVENTS) return;
  if (counters.logged_copies.fetch_add(1u) >= MAX_LOGGED_EVENTS) return;
  std::stringstream s;
  s << "frame_generation::RecordPresentationCopy(" << (inserted ? "new source" : "copy");
  s << ", source: " << PRINT_PTR(source.handle);
  s << ", format: " << source_desc.texture.format;
  s << ", size: " << source_desc.texture.width << "x" << source_desc.texture.height;
  s << ", clone: " << PRINT_PTR(source_clone.handle) << (source_clone_enabled ? " (enabled)" : "");
  s << ", dest: " << PRINT_PTR(dest.handle);
  s << ", caller: " << ModuleName(FindCallerModule());
  s << ", thread: " << GetCurrentThreadId();
  s << ")";
  reshade::log::message(reshade::log::level::info, s.str().c_str());
}

static bool OnCopyResource(
    reshade::api::command_list* /*cmd_list*/,
    reshade::api::resource source,
    reshade::api::resource dest) {
  RecordPresentationCopy(source, dest);
  return false;
}

static bool OnCopyTextureRegion(
    reshade::api::command_list* /*cmd_list*/,
    reshade::api::resource source,
    uint32_t /*source_subresource*/,
    const reshade::api::subresource_box* /*source_box*/,
    reshade::api::resource dest,
    uint32_t /*dest_subresource*/,
    const reshade::api::subresource_box* /*dest_box*/,
    reshade::api::filter_mode /*filter*/) {
  RecordPresentationCopy(source, dest);
  return false;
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
    if (old_states[i] == reshade::api::resource_usage::general) continue;

    bool is_swap_chain = false;
    bool tracked = false;
    reshade::api::resource clone = {0u};
    reshade::api::resource_desc clone_desc = {};
    renodx::utils::resource::GetResourceInfo(resources[i], [&](const renodx::utils::resource::ResourceInfo& info) {
      if (info.destroyed) return;
      tracked = true;
      is_swap_chain = info.is_swap_chain;
      clone = info.clone;
      clone_desc = info.clone_desc;
    });
    if (!tracked) continue;

    bool is_presentation_source = is_swap_chain;
    if (!is_presentation_source) {
      std::shared_lock lock(encode_state.mutex);
      is_presentation_source = encode_state.presentation_sources.contains(resources[i].handle);
    }
    if (!is_presentation_source) continue;

    // Streamline transitions swapchain buffers and its own buffers from its present thread and plugins (including
    // NGX over-the-air copies such as 1B0_E658703.dll); only the game's transition marks a freshly rendered frame.
    static const HMODULE game_module = GetModuleHandleW(nullptr);
    static const HMODULE interposer_module = GetModuleHandleW(L"sl.interposer.dll");
    const HMODULE caller_module = FindCallerModule();
    const bool is_game_barrier = caller_module == game_module
                                 || (interposer_module != nullptr && caller_module == interposer_module);
    const bool can_encode = is_game_barrier && clone.handle != 0u;
    if (!is_game_barrier) {
      counters.foreign_present_barriers.fetch_add(1u);
    } else if (clone.handle == 0u) {
      counters.uncloned_present_barriers.fetch_add(1u);
    }
    if (counters.logged_barriers.fetch_add(1u) < MAX_LOGGED_EVENTS) {
      std::stringstream s;
      s << "frame_generation::OnBarrier(" << (can_encode ? "encode" : "skip");
      s << ", resource: " << PRINT_PTR(resources[i].handle);
      s << (is_swap_chain ? " (swapchain)" : " (source)");
      s << ", clone: " << PRINT_PTR(clone.handle);
      s << ", old_state: " << old_states[i];
      s << ", caller: " << ModuleName(caller_module);
      s << ", thread: " << GetCurrentThreadId();
      s << ")";
      reshade::log::message(reshade::log::level::info, s.str().c_str());
    }
    if (!can_encode) continue;

    // The encode below transitions the clone from the game's old state to copy_source and records a copy and a draw.
    // That is only valid for a freshly rendered frame (shader_resource or render_target) on a direct command list.
    // Other game transitions to PRESENT, such as COPY_SOURCE -> PRESENT after a photo/screenshot readback or a
    // transition recorded on a copy or compute list, would record an invalid barrier or draw and make the game's
    // Close() fail with E_INVALIDARG. Skip them; the frame's own transition or the present-time encode covers it.
    static constexpr auto ENCODABLE_OLD_STATES =
        reshade::api::resource_usage::shader_resource | reshade::api::resource_usage::render_target;
    const bool is_rendered_frame = old_states[i] != reshade::api::resource_usage::undefined
                                   && (old_states[i] & ~ENCODABLE_OLD_STATES) == reshade::api::resource_usage::undefined;
    auto* device = cmd_list->get_device();
    auto command_list_type = D3D12_COMMAND_LIST_TYPE_DIRECT;
    if (device->get_api() == reshade::api::device_api::d3d12) {
      command_list_type = std::bit_cast<ID3D12CommandList*>(static_cast<uintptr_t>(cmd_list->get_native()))->GetType();
    }
    if (!is_rendered_frame || command_list_type != D3D12_COMMAND_LIST_TYPE_DIRECT) {
      counters.unencodable_present_barriers.fetch_add(1u);
      if (counters.logged_unencodable_barriers.fetch_add(1u) < MAX_LOGGED_EVENTS) {
        std::stringstream s;
        s << "frame_generation::OnBarrier(skip unencodable";
        s << ", resource: " << PRINT_PTR(resources[i].handle);
        s << (is_swap_chain ? " (swapchain)" : " (source)");
        s << ", old_state: " << old_states[i];
        s << ", command_list_type: " << static_cast<uint32_t>(command_list_type);
        s << ", thread: " << GetCurrentThreadId();
        s << ")";
        reshade::log::message(reshade::log::level::warning, s.str().c_str());
      }
      continue;
    }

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

    // RenoDX does not mirror D3D12 barriers onto clones, so follow the game's view of the original resource:
    // the clone leaves in the state the game just transitioned it to.
    const std::array copy_resources = {clone, encode_state.scratch};
    const std::array copy_old_states = {old_states[i], reshade::api::resource_usage::shader_resource};
    const std::array copy_new_states = {reshade::api::resource_usage::copy_source, reshade::api::resource_usage::copy_dest};
    cmd_list->barrier(
        static_cast<uint32_t>(copy_resources.size()), copy_resources.data(), copy_old_states.data(), copy_new_states.data());
    cmd_list->copy_resource(clone, encode_state.scratch);
    const std::array draw_old_states = {reshade::api::resource_usage::copy_source, reshade::api::resource_usage::copy_dest};
    const std::array draw_new_states = {reshade::api::resource_usage::render_target, reshade::api::resource_usage::shader_resource};
    cmd_list->barrier(
        static_cast<uint32_t>(copy_resources.size()), copy_resources.data(), draw_old_states.data(), draw_new_states.data());

    const bool rendered = pass.Render(cmd_list);
    cmd_list->barrier(clone, reshade::api::resource_usage::render_target, new_states[i]);
    if (!rendered) {
      reshade::log::message(reshade::log::level::warning, "frame_generation::OnBarrier(Encode pass failed)");
      pass.DestroyAll(device);
      encode_state.passes_by_clone.erase(clone.handle);
      continue;
    }
    counters.encodes.fetch_add(1u);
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
  if (preencoded) counters.preencoded_presents.fetch_add(1u);

  if (counters.presents.fetch_add(1u) % PRESENTS_PER_SUMMARY != PRESENTS_PER_SUMMARY - 1) return;
  if (counters.summaries.fetch_add(1u) >= MAX_SUMMARIES) return;
  size_t source_count = 0;
  {
    std::shared_lock lock(encode_state.mutex);
    source_count = encode_state.presentation_sources.size();
  }
  std::stringstream s;
  s << "frame_generation::Summary(presents: " << counters.presents.load();
  s << ", preencoded presents: " << counters.preencoded_presents.load();
  s << ", encodes: " << counters.encodes.load();
  s << ", foreign present barriers: " << counters.foreign_present_barriers.load();
  s << ", uncloned present barriers: " << counters.uncloned_present_barriers.load();
  s << ", unencodable present barriers: " << counters.unencodable_present_barriers.load();
  s << ", copies to swapchain from cloned: " << counters.copies_from_cloned.load();
  s << ", from uncloned: " << counters.copies_from_uncloned.load();
  s << ", sources: " << source_count;
  s << ")";
  reshade::log::message(reshade::log::level::info, s.str().c_str());
}

static void OnDestroySwapchain(reshade::api::swapchain* swapchain, bool /*resize*/) {
  std::unique_lock lock(encode_state.mutex);
  DestroyPasses(swapchain->get_device());
  encode_state.presentation_sources.clear();
  presents_since_encode.store(MAX_PRESENTS_WITHOUT_ENCODE);
}

static void OnDestroyResource(reshade::api::device* /*device*/, reshade::api::resource resource) {
  {
    std::shared_lock lock(encode_state.mutex);
    if (!encode_state.presentation_sources.contains(resource.handle)) return;
  }
  std::unique_lock lock(encode_state.mutex);
  encode_state.presentation_sources.erase(resource.handle);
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
      reshade::register_event<reshade::addon_event::copy_resource>(OnCopyResource);
      reshade::register_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegion);
      reshade::register_event<reshade::addon_event::barrier>(OnBarrier);
      reshade::register_event<reshade::addon_event::present>(OnPresent);
      reshade::register_event<reshade::addon_event::destroy_swapchain>(OnDestroySwapchain);
      reshade::register_event<reshade::addon_event::destroy_resource>(OnDestroyResource);
      reshade::register_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      reshade::log::message(reshade::log::level::info, "frame_generation::Use(Encoding before frame generation)");
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::copy_resource>(OnCopyResource);
      reshade::unregister_event<reshade::addon_event::copy_texture_region>(OnCopyTextureRegion);
      reshade::unregister_event<reshade::addon_event::barrier>(OnBarrier);
      reshade::unregister_event<reshade::addon_event::present>(OnPresent);
      reshade::unregister_event<reshade::addon_event::destroy_swapchain>(OnDestroySwapchain);
      reshade::unregister_event<reshade::addon_event::destroy_resource>(OnDestroyResource);
      reshade::unregister_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
      break;
  }
}

}  // namespace frame_generation
