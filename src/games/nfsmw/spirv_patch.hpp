/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <algorithm>
#include <bit>
#include <cstddef>
#include <cstdint>
#include <initializer_list>
#include <map>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace renodx_custom::spirv_patch {

// SpeedBreaker keeps the scene in 32-bit words between its render target and every later read of it (guest memory, as
// on the Xbox 360), so light above 1.0 has to fit an 8-bit channel. Codes up to KNEE are stored as they are; above it
// a logarithm carries the rest, with the same slope at KNEE. STEEPNESS puts 1.0 exactly on 185/255, so flat SDR white
// (HUD, menus) stays free of dither, and the top of the range is about 4.1 (22x SDR white in linear light).
constexpr float KNEE = 0.5f;
constexpr float STEEPNESS = 6.32395946f;
// The Xbox 360 scene and front buffer surface. SpeedBreaker renders it at a whole multiple of this (its Internal
// Resolution); at 1x there is no host-resolution copy and nothing is encoded.
constexpr uint32_t SCENE_PITCH = 1280;
// What a pixel shader may write: keeps an unclamped float target free of NaN, negative light and alpha above 1, all of
// which the original 8-bit target removed.
constexpr float MAX_OUTPUT = 8.f;

enum class Kind : uint8_t {
  NONE,
  GUEST_PIXEL,
  RESOLVE,
  PRESENT_TONE,
  PRESENT_SCALE,
};

namespace internal {

enum Op : uint32_t {
  OP_NAME = 5,
  OP_MEMBER_NAME = 6,
  OP_EXT_INST_IMPORT = 11,
  OP_EXT_INST = 12,
  OP_ENTRY_POINT = 15,
  OP_CAPABILITY = 17,
  OP_TYPE_BOOL = 20,
  OP_TYPE_INT = 21,
  OP_TYPE_FLOAT = 22,
  OP_TYPE_VECTOR = 23,
  OP_TYPE_IMAGE = 25,
  OP_TYPE_SAMPLED_IMAGE = 27,
  OP_TYPE_POINTER = 32,
  OP_CONSTANT = 43,
  OP_CONSTANT_COMPOSITE = 44,
  OP_FUNCTION = 54,
  OP_VARIABLE = 59,
  OP_LOAD = 61,
  OP_STORE = 62,
  OP_ACCESS_CHAIN = 65,
  OP_VECTOR_SHUFFLE = 79,
  OP_COMPOSITE_CONSTRUCT = 80,
  OP_COMPOSITE_EXTRACT = 81,
  OP_SAMPLE_IMPLICIT_LOD = 87,
  OP_SAMPLE_EXPLICIT_LOD = 88,
  OP_IMAGE_FETCH = 95,
  OP_IMAGE = 100,
  OP_IMAGE_QUERY_SIZE_LOD = 103,
  OP_CONVERT_S_TO_F = 111,
  OP_F_ADD = 129,
  OP_F_SUB = 131,
  OP_I_MUL = 132,
  OP_F_MUL = 133,
  OP_S_REM = 138,
  OP_VECTOR_TIMES_SCALAR = 142,
  OP_DOT = 148,
  OP_LOGICAL_OR = 166,
  OP_LOGICAL_AND = 167,
  OP_SELECT = 169,
  OP_I_EQUAL = 170,
  OP_S_GREATER_THAN = 173,
  OP_BITWISE_AND = 199,
  OP_RETURN_VALUE = 254,
};

enum Glsl : uint32_t {
  GLSL_F_SIGN = 6,
  GLSL_FRACT = 10,
  GLSL_EXP = 27,
  GLSL_LOG = 28,
  GLSL_F_MIN = 37,
  GLSL_F_MAX = 40,
  GLSL_F_CLAMP = 43,
  GLSL_N_CLAMP = 81,
};

constexpr uint32_t CAPABILITY_IMAGE_QUERY = 50;
constexpr uint32_t STORAGE_CLASS_PUSH_CONSTANT = 9;
constexpr size_t HEADER_WORDS = 5;

struct Module {
  std::vector<uint32_t> words;
  // Instructions to insert before the instruction at a word offset of the original module.
  std::map<size_t, std::vector<uint32_t>> insertions;
  std::vector<uint32_t> declarations;
  std::vector<size_t> offsets;
  std::map<uint32_t, std::string> names;
  std::map<uint32_t, size_t> definitions;
  size_t first_function = 0;
  uint32_t glsl = 0;
  uint32_t main_function = 0;
  bool has_image_query = false;

  explicit Module(std::span<const uint32_t> source) : words(source.begin(), source.end()) {
    for (size_t at = HEADER_WORDS; at < words.size();) {
      const uint32_t count = words[at] >> 16;
      if (count == 0 || at + count > words.size()) {
        offsets.clear();
        return;
      }
      offsets.push_back(at);
      switch (words[at] & 0xFFFFu) {
        case OP_NAME:
          names[words[at + 1]] = reinterpret_cast<const char*>(&words[at + 2]);
          break;
        case OP_CAPABILITY:
          has_image_query |= words[at + 1] == CAPABILITY_IMAGE_QUERY;
          break;
        case OP_EXT_INST_IMPORT:
          glsl = words[at + 1];
          break;
        case OP_ENTRY_POINT:
          main_function = words[at + 2];
          break;
        case OP_TYPE_BOOL:
        case OP_TYPE_INT:
        case OP_TYPE_FLOAT:
        case OP_TYPE_VECTOR:
        case OP_TYPE_IMAGE:
        case OP_TYPE_SAMPLED_IMAGE:
        case OP_TYPE_POINTER:
          definitions[words[at + 1]] = at;
          break;
        case OP_VARIABLE:
        case OP_LOAD:
          definitions[words[at + 2]] = at;
          break;
        case OP_FUNCTION:
          if (first_function == 0) {
            first_function = at;
          }
          break;
        default:
          break;
      }
      at += count;
    }
  }

  uint32_t NewId() { return words[3]++; }

  // Non-aggregate types must be unique in a module: reuse the module's own, declare it otherwise.
  uint32_t Type(uint32_t op, std::initializer_list<uint32_t> operands) {
    const uint32_t header = (static_cast<uint32_t>(2 + operands.size()) << 16) | op;
    const auto matches = [&](const std::vector<uint32_t>& code, size_t at) {
      return code[at] == header && std::equal(operands.begin(), operands.end(), code.begin() + at + 2);
    };
    for (const auto& [id, at] : definitions) {
      if (matches(words, at)) return id;
    }
    for (size_t at = 0; at < declarations.size(); at += declarations[at] >> 16) {
      if (matches(declarations, at)) return declarations[at + 1];
    }
    const uint32_t id = NewId();
    declarations.insert(declarations.end(), {header, id});
    declarations.insert(declarations.end(), operands);
    return id;
  }

  uint32_t Bool() { return Type(OP_TYPE_BOOL, {}); }
  uint32_t Int() { return Type(OP_TYPE_INT, {32, 1}); }
  uint32_t Uint() { return Type(OP_TYPE_INT, {32, 0}); }
  uint32_t Float() { return Type(OP_TYPE_FLOAT, {32}); }
  uint32_t Vector(uint32_t component, uint32_t count) { return Type(OP_TYPE_VECTOR, {component, count}); }

  uint32_t Constant(uint32_t type, uint32_t bits) {
    const uint32_t id = NewId();
    declarations.insert(declarations.end(), {(4u << 16) | OP_CONSTANT, type, id, bits});
    return id;
  }
  uint32_t ConstantFloat(float value) { return Constant(Float(), std::bit_cast<uint32_t>(value)); }
  uint32_t ConstantVector(std::initializer_list<float> values) {
    std::vector<uint32_t> components;
    for (const float value : values) {
      components.push_back(ConstantFloat(value));
    }
    const uint32_t count = static_cast<uint32_t>(components.size());
    const uint32_t type = Vector(Float(), count);
    const uint32_t id = NewId();
    declarations.insert(declarations.end(), {((3 + count) << 16) | OP_CONSTANT_COMPOSITE, type, id});
    declarations.insert(declarations.end(), components.begin(), components.end());
    return id;
  }

  std::vector<uint32_t> Finish() const {
    std::vector<uint32_t> output(words.begin(), words.begin() + HEADER_WORDS);
    if (!has_image_query) {
      output.insert(output.end(), {(2u << 16) | OP_CAPABILITY, CAPABILITY_IMAGE_QUERY});
    }
    for (const size_t at : offsets) {
      if (at == first_function) {
        output.insert(output.end(), declarations.begin(), declarations.end());
      }
      if (const auto pair = insertions.find(at); pair != insertions.end()) {
        output.insert(output.end(), pair->second.begin(), pair->second.end());
      }
      output.insert(output.end(), words.begin() + at, words.begin() + at + (words[at] >> 16));
    }
    return output;
  }
};

struct Emitter {
  Module* module;
  std::vector<uint32_t>* out;

  uint32_t Emit(uint32_t op, uint32_t type, std::initializer_list<uint32_t> operands, uint32_t id = 0) const {
    const uint32_t result = (id == 0 ? module->NewId() : id);
    out->insert(out->end(), {(static_cast<uint32_t>(3 + operands.size()) << 16) | op, type, result});
    out->insert(out->end(), operands);
    return result;
  }
  uint32_t EmitGlsl(uint32_t instruction, uint32_t type, std::initializer_list<uint32_t> operands) const {
    const uint32_t result = module->NewId();
    out->insert(out->end(), {(static_cast<uint32_t>(5 + operands.size()) << 16) | OP_EXT_INST, type, result, module->glsl, instruction});
    out->insert(out->end(), operands);
    return result;
  }
  uint32_t EmitSelect(uint32_t condition, uint32_t type, uint32_t components, uint32_t if_true, uint32_t if_false, uint32_t id = 0) const {
    const uint32_t bool_vector = module->Vector(module->Bool(), components);
    const uint32_t splat = (components == 3
                                ? Emit(OP_COMPOSITE_CONSTRUCT, bool_vector, {condition, condition, condition})
                                : Emit(OP_COMPOSITE_CONSTRUCT, bool_vector, {condition, condition, condition, condition}));
    return Emit(OP_SELECT, type, {splat, if_true, if_false}, id);
  }

  // Whether a sampled image is a host-resolution copy of the scene: wider than the console's 1280, and either 16:9 or a
  // multiple of 1280 (Internal Resolution can differ per axis, such as 2x3).
  uint32_t EmitIsScene(uint32_t sampled_image, uint32_t sampled_image_type) const {
    const uint32_t int_type = module->Int();
    const uint32_t bool_type = module->Bool();
    const uint32_t image = Emit(OP_IMAGE, module->words[module->definitions[sampled_image_type] + 2], {sampled_image});
    const uint32_t size = Emit(OP_IMAGE_QUERY_SIZE_LOD, module->Vector(int_type, 2), {image, module->Constant(int_type, 0)});
    const uint32_t width = Emit(OP_COMPOSITE_EXTRACT, int_type, {size, 0});
    const uint32_t height = Emit(OP_COMPOSITE_EXTRACT, int_type, {size, 1});
    const uint32_t is_scaled = Emit(OP_S_GREATER_THAN, bool_type, {width, module->Constant(int_type, SCENE_PITCH)});
    const uint32_t width_9 = Emit(OP_I_MUL, int_type, {width, module->Constant(int_type, 9)});
    const uint32_t height_16 = Emit(OP_I_MUL, int_type, {height, module->Constant(int_type, 16)});
    const uint32_t is_wide = Emit(OP_I_EQUAL, bool_type, {width_9, height_16});
    const uint32_t remainder = Emit(OP_S_REM, int_type, {width, module->Constant(int_type, SCENE_PITCH)});
    const uint32_t is_multiple = Emit(OP_I_EQUAL, bool_type, {remainder, module->Constant(int_type, 0)});
    const uint32_t is_scene_shape = Emit(OP_LOGICAL_OR, bool_type, {is_wide, is_multiple});
    return Emit(OP_LOGICAL_AND, bool_type, {is_scaled, is_scene_shape});
  }

  // Up to KNEE unchanged; above it KNEE + (exp(STEEPNESS * (rgb - KNEE)) - 1) / STEEPNESS.
  uint32_t EmitDecode(uint32_t rgb) const {
    const uint32_t vector = module->Vector(module->Float(), 3);
    const uint32_t knee = module->ConstantVector({KNEE, KNEE, KNEE});
    const uint32_t zero = module->ConstantVector({0.f, 0.f, 0.f});
    const uint32_t one = module->ConstantVector({1.f, 1.f, 1.f});
    const uint32_t difference = Emit(OP_F_SUB, vector, {rgb, knee});
    const uint32_t over = EmitGlsl(GLSL_F_MAX, vector, {difference, zero});
    const uint32_t exponent = Emit(OP_VECTOR_TIMES_SCALAR, vector, {over, module->ConstantFloat(STEEPNESS)});
    const uint32_t power = EmitGlsl(GLSL_EXP, vector, {exponent});
    const uint32_t power_less_one = Emit(OP_F_SUB, vector, {power, one});
    const uint32_t light = Emit(OP_VECTOR_TIMES_SCALAR, vector, {power_less_one, module->ConstantFloat(1.f / STEEPNESS)});
    const uint32_t base = EmitGlsl(GLSL_F_MIN, vector, {rgb, knee});
    return Emit(OP_F_ADD, vector, {base, light});
  }

  // The inverse, dithered above KNEE by the pixel's own position (interleaved gradient noise, one 8-bit step).
  uint32_t EmitEncode(uint32_t rgb, uint32_t pixel) const {
    const uint32_t float_type = module->Float();
    const uint32_t vector = module->Vector(float_type, 3);
    const uint32_t knee = module->ConstantVector({KNEE, KNEE, KNEE});
    const uint32_t zero = module->ConstantVector({0.f, 0.f, 0.f});
    const uint32_t one = module->ConstantVector({1.f, 1.f, 1.f});
    const uint32_t difference = Emit(OP_F_SUB, vector, {rgb, knee});
    const uint32_t over = EmitGlsl(GLSL_F_MAX, vector, {difference, zero});
    const uint32_t scaled = Emit(OP_VECTOR_TIMES_SCALAR, vector, {over, module->ConstantFloat(STEEPNESS)});
    const uint32_t scaled_plus_one = Emit(OP_F_ADD, vector, {scaled, one});
    const uint32_t logarithm = EmitGlsl(GLSL_LOG, vector, {scaled_plus_one});
    const uint32_t code = Emit(OP_VECTOR_TIMES_SCALAR, vector, {logarithm, module->ConstantFloat(1.f / STEEPNESS)});
    const uint32_t base = EmitGlsl(GLSL_F_MIN, vector, {rgb, knee});
    const uint32_t encoded = Emit(OP_F_ADD, vector, {base, code});

    const uint32_t position = Emit(OP_CONVERT_S_TO_F, module->Vector(float_type, 2), {pixel});
    const uint32_t line = Emit(OP_DOT, float_type, {position, module->ConstantVector({0.06711056f, 0.00583715f})});
    const uint32_t gradient = EmitGlsl(GLSL_FRACT, float_type, {line});
    const uint32_t gradient_scaled = Emit(OP_F_MUL, float_type, {gradient, module->ConstantFloat(52.9829189f)});
    const uint32_t noise = EmitGlsl(GLSL_FRACT, float_type, {gradient_scaled});
    const uint32_t centered = Emit(OP_F_SUB, float_type, {noise, module->ConstantFloat(0.5f)});
    // Just under one step, so a value that sits on a step (SDR white) never leaves it.
    const uint32_t offset = Emit(OP_F_MUL, float_type, {centered, module->ConstantFloat(0.96f / 255.f)});
    const uint32_t is_over = EmitGlsl(GLSL_F_SIGN, vector, {over});
    const uint32_t dither = Emit(OP_VECTOR_TIMES_SCALAR, vector, {is_over, offset});
    return Emit(OP_F_ADD, vector, {encoded, dither});
  }
};

}  // namespace internal

// Finds which of SpeedBreaker's shaders this is from the names its GLSL compiler leaves in the SPIR-V, patches it, and
// returns the new code. Every colour target of this game is k_8_8_8_8, so every pixel shader output can be clamped.
inline std::optional<std::vector<uint32_t>> Patch(std::span<const uint32_t> code, Kind* kind) {
  using namespace internal;  // NOLINT(google-build-using-namespace)
  *kind = Kind::NONE;
  if (code.size() < HEADER_WORDS || code[0] != 0x07230203u) return std::nullopt;

  Module module(code);
  if (module.offsets.empty() || module.glsl == 0 || module.first_function == 0) return std::nullopt;

  const auto find_name = [&module](std::string_view prefix) -> uint32_t {
    for (const auto& [id, name] : module.names) {
      if (name.starts_with(prefix)) return id;
    }
    return 0;
  };
  const uint32_t tone_function = find_name("toneOf(");
  if (find_name("XenosConstants") != 0 && find_name("o_c0") != 0) {
    *kind = Kind::GUEST_PIXEL;
  } else if (find_name("pack32(") != 0 && find_name("px(") != 0) {
    *kind = Kind::RESOLVE;
  } else if (tone_function != 0 && find_name("toneTable") != 0) {
    *kind = Kind::PRESENT_TONE;
  } else if (find_name("catmullRom(") != 0) {
    *kind = Kind::PRESENT_SCALE;
  } else {
    return std::nullopt;
  }

  // Materials (the shaders with cube or volume textures) never read the scene back.
  const bool decodes_scene = find_name("tcube_") == 0 && find_name("t3d_") == 0;
  const uint32_t float_type = module.Float();
  const uint32_t vector_3 = module.Vector(float_type, 3);
  const uint32_t vector_4 = module.Vector(float_type, 4);
  const auto is_op = [&module](uint32_t id, uint32_t op) {
    const auto definition = module.definitions.find(id);
    return definition != module.definitions.end() && (module.words[definition->second] & 0xFFFFu) == op;
  };

  // The resolve's push constants, and which of its members decide what is encoded.
  uint32_t push_constants = 0;
  uint32_t member_pitch = UINT32_MAX;
  uint32_t member_format = UINT32_MAX;
  uint32_t member_flags = UINT32_MAX;
  if (*kind == Kind::RESOLVE) {
    for (const size_t at : module.offsets) {
      const uint32_t op = module.words[at] & 0xFFFFu;
      if (op == OP_MEMBER_NAME) {
        const std::string_view name = reinterpret_cast<const char*>(&module.words[at + 3]);
        if (name == "destPitch") {
          member_pitch = module.words[at + 2];
        } else if (name == "format") {
          member_format = module.words[at + 2];
        } else if (name == "flags") {
          member_flags = module.words[at + 2];
        }
      } else if (op == OP_VARIABLE && module.words[at + 3] == STORAGE_CLASS_PUSH_CONSTANT) {
        push_constants = module.words[at + 2];
      }
    }
    if (push_constants == 0 || member_pitch == UINT32_MAX || member_format == UINT32_MAX || member_flags == UINT32_MAX) {
      return std::nullopt;
    }
  }

  // The present pass's source picture (sampler2D src) and output.
  uint32_t source_variable = 0;
  uint32_t source_type = 0;
  uint32_t color_output = 0;
  if (*kind == Kind::PRESENT_TONE || *kind == Kind::PRESENT_SCALE) {
    for (const auto& [id, name] : module.names) {
      if (!is_op(id, OP_VARIABLE)) continue;
      if (name == "src") {
        source_variable = id;
        const uint32_t pointer_type = module.words[module.definitions[id] + 1];
        source_type = module.words[module.definitions[pointer_type] + 3];
      } else if (name == "color") {
        color_output = id;
      }
    }
    if (source_variable == 0 || !is_op(source_type, OP_TYPE_SAMPLED_IMAGE)) return std::nullopt;
  }

  uint32_t function = 0;
  uint32_t tone_input = 0;
  bool changed = false;
  for (size_t index = 0; index + 1 < module.offsets.size(); ++index) {
    const size_t at = module.offsets[index];
    const size_t next = module.offsets[index + 1];
    const uint32_t op = module.words[at] & 0xFFFFu;
    if (op == OP_FUNCTION) {
      function = module.words[at + 2];
    }

    switch (*kind) {
      case Kind::GUEST_PIXEL:
        if ((op == OP_SAMPLE_IMPLICIT_LOD || op == OP_SAMPLE_EXPLICIT_LOD) && decodes_scene && module.words[at + 1] == vector_4) {
          const uint32_t sampled_image = module.words[at + 3];
          if (!is_op(sampled_image, OP_LOAD)) continue;
          const uint32_t sampled_image_type = module.words[module.definitions[sampled_image] + 1];
          const uint32_t result = module.words[at + 2];
          const uint32_t raw = module.NewId();
          module.words[at + 2] = raw;
          const Emitter emitter = {.module = &module, .out = &module.insertions[next]};
          const uint32_t is_scene = emitter.EmitIsScene(sampled_image, sampled_image_type);
          const uint32_t rgb = emitter.Emit(OP_VECTOR_SHUFFLE, vector_3, {raw, raw, 0, 1, 2});
          const uint32_t light = emitter.EmitDecode(rgb);
          const uint32_t decoded = emitter.Emit(OP_VECTOR_SHUFFLE, vector_4, {light, raw, 0, 1, 2, 6});
          emitter.EmitSelect(is_scene, vector_4, 4, decoded, raw, result);
          changed = true;
        } else if (op == OP_STORE) {
          const auto name = module.names.find(module.words[at + 1]);
          if (name == module.names.end() || name->second.size() != 4 || !name->second.starts_with("o_c")) continue;
          const Emitter emitter = {.module = &module, .out = &module.insertions[at]};
          module.words[at + 2] = emitter.EmitGlsl(
              GLSL_N_CLAMP, vector_4,
              {module.words[at + 2], module.ConstantVector({0.f, 0.f, 0.f, 0.f}),
               module.ConstantVector({MAX_OUTPUT, MAX_OUTPUT, MAX_OUTPUT, 1.f})});
          changed = true;
        }
        break;
      case Kind::RESOLVE:
        if (op == OP_IMAGE_FETCH && module.words[at + 1] == vector_4) {
          const uint32_t bool_type = module.Bool();
          const uint32_t int_type = module.Int();
          const uint32_t uint_type = module.Uint();
          const uint32_t pointer_type = module.Type(OP_TYPE_POINTER, {STORAGE_CLASS_PUSH_CONSTANT, uint_type});
          const uint32_t result = module.words[at + 2];
          const uint32_t pixel = module.words[at + 4];
          const uint32_t raw = module.NewId();
          module.words[at + 2] = raw;
          const Emitter emitter = {.module = &module, .out = &module.insertions[next]};
          const auto load_member = [&](uint32_t member) {
            const uint32_t pointer = emitter.Emit(OP_ACCESS_CHAIN, pointer_type, {push_constants, module.Constant(int_type, member)});
            return emitter.Emit(OP_LOAD, uint_type, {pointer});
          };
          const uint32_t format = load_member(member_format);
          const uint32_t is_format_6 = emitter.Emit(OP_I_EQUAL, bool_type, {format, module.Constant(uint_type, 6)});
          const uint32_t is_format_14 = emitter.Emit(OP_I_EQUAL, bool_type, {format, module.Constant(uint_type, 14)});
          const uint32_t is_8888 = emitter.Emit(OP_LOGICAL_OR, bool_type, {is_format_6, is_format_14});
          const uint32_t flags = load_member(member_flags);
          const uint32_t depth_flag = emitter.Emit(OP_BITWISE_AND, uint_type, {flags, module.Constant(uint_type, 2)});
          const uint32_t is_color = emitter.Emit(OP_I_EQUAL, bool_type, {depth_flag, module.Constant(uint_type, 0)});
          const uint32_t is_color_8888 = emitter.Emit(OP_LOGICAL_AND, bool_type, {is_8888, is_color});
          // Guest memory's own 1x copy (bloom, exposure, CPU reads) keeps what the 8-bit target held.
          const uint32_t clamped = emitter.EmitGlsl(
              GLSL_N_CLAMP, vector_4, {raw, module.ConstantVector({0.f, 0.f, 0.f, 0.f}), module.ConstantVector({1.f, 1.f, 1.f, 1.f})});
          uint32_t color = clamped;
          if (function == module.main_function) {
            const uint32_t pitch = load_member(member_pitch);
            const uint32_t is_scene_pitch = emitter.Emit(OP_I_EQUAL, bool_type, {pitch, module.Constant(uint_type, SCENE_PITCH)});
            const uint32_t rgb = emitter.Emit(OP_VECTOR_SHUFFLE, vector_3, {raw, raw, 0, 1, 2});
            const uint32_t light = emitter.EmitGlsl(
                GLSL_N_CLAMP, vector_3,
                {rgb, module.ConstantVector({0.f, 0.f, 0.f}), module.ConstantVector({MAX_OUTPUT, MAX_OUTPUT, MAX_OUTPUT})});
            const uint32_t encoded_rgb = emitter.EmitEncode(light, pixel);
            const uint32_t encoded = emitter.Emit(OP_VECTOR_SHUFFLE, vector_4, {encoded_rgb, clamped, 0, 1, 2, 6});
            color = emitter.EmitSelect(is_scene_pitch, vector_4, 4, encoded, clamped);
          }
          emitter.EmitSelect(is_color_8888, vector_4, 4, color, raw, result);
          changed = true;
        }
        break;
      case Kind::PRESENT_TONE:
        if (function != tone_function) continue;
        if (op == OP_EXT_INST && module.words[at + 4] == GLSL_F_CLAMP && module.words[at + 1] == vector_3 && tone_input == 0) {
          const Emitter emitter = {.module = &module, .out = &module.insertions[at]};
          const uint32_t encoded = module.words[at + 5];
          const uint32_t source = emitter.Emit(OP_LOAD, source_type, {source_variable});
          const uint32_t is_scene = emitter.EmitIsScene(source, source_type);
          const uint32_t decoded = emitter.EmitDecode(encoded);
          tone_input = emitter.EmitSelect(is_scene, vector_3, 3, decoded, encoded);
          module.words[at + 5] = tone_input;
          changed = true;
        } else if (op == OP_RETURN_VALUE && tone_input != 0) {
          // The tone table (the console's display gamma) ends at 1.0, where it is the identity: carry the rest past it.
          const Emitter emitter = {.module = &module, .out = &module.insertions[at]};
          const uint32_t difference = emitter.Emit(OP_F_SUB, vector_3, {tone_input, module.ConstantVector({1.f, 1.f, 1.f})});
          const uint32_t above = emitter.EmitGlsl(GLSL_F_MAX, vector_3, {difference, module.ConstantVector({0.f, 0.f, 0.f})});
          module.words[at + 1] = emitter.Emit(OP_F_ADD, vector_3, {module.words[at + 1], above});
        }
        break;
      case Kind::PRESENT_SCALE:
        if (op == OP_STORE && color_output != 0 && module.words[at + 1] == color_output) {
          const Emitter emitter = {.module = &module, .out = &module.insertions[at]};
          const uint32_t encoded = module.words[at + 2];
          const uint32_t source = emitter.Emit(OP_LOAD, source_type, {source_variable});
          const uint32_t is_scene = emitter.EmitIsScene(source, source_type);
          const uint32_t rgb = emitter.Emit(OP_VECTOR_SHUFFLE, vector_3, {encoded, encoded, 0, 1, 2});
          const uint32_t light = emitter.EmitDecode(rgb);
          const uint32_t decoded = emitter.Emit(OP_VECTOR_SHUFFLE, vector_4, {light, encoded, 0, 1, 2, 6});
          module.words[at + 2] = emitter.EmitSelect(is_scene, vector_4, 4, decoded, encoded);
          changed = true;
        }
        break;
      case Kind::NONE:
        break;
    }
  }

  if (!changed) return std::nullopt;
  return module.Finish();
}

}  // namespace renodx_custom::spirv_patch
