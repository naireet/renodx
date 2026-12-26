/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <initializer_list>
#include <map>
#include <optional>
#include <span>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

// Recognizes and edits the pixel shaders that Xenia-derived recompilations (ReXGlue, ShiftGlue) translate from
// Xbox 360 microcode to SPIR-V. The translation, and with it any hash of it, depends on the resolution scale and other
// host settings. What the microcode does with its constants and registers doesn't, so shaders are recognized by that.
namespace renodx::utils::xenos_spirv {

namespace internal {

enum Op : uint32_t {
  OP_NAME = 5,
  OP_EXT_INST_IMPORT = 11,
  OP_EXT_INST = 12,
  OP_ENTRY_POINT = 15,
  OP_TYPE_VOID = 19,
  OP_TYPE_INT = 21,
  OP_TYPE_FLOAT = 22,
  OP_TYPE_VECTOR = 23,
  OP_TYPE_STRUCT = 30,
  OP_TYPE_POINTER = 32,
  OP_TYPE_FUNCTION = 33,
  OP_CONSTANT_TRUE = 41,
  OP_CONSTANT = 43,
  OP_CONSTANT_NULL = 46,
  OP_UNDEF = 1,
  OP_FUNCTION = 54,
  OP_FUNCTION_END = 56,
  OP_FUNCTION_CALL = 57,
  OP_VARIABLE = 59,
  OP_LOAD = 61,
  OP_STORE = 62,
  OP_ACCESS_CHAIN = 65,
  OP_DECORATE = 71,
  OP_MEMBER_DECORATE = 72,
  OP_VECTOR_SHUFFLE = 79,
  OP_COMPOSITE_CONSTRUCT = 80,
  OP_COMPOSITE_EXTRACT = 81,
  OP_COMPOSITE_INSERT = 82,
  OP_SAMPLE_IMPLICIT_LOD = 87,
  OP_SAMPLE_EXPLICIT_LOD = 88,
  OP_F_MUL = 133,
  OP_LOOP_MERGE = 246,
  OP_SELECTION_MERGE = 247,
  OP_LABEL = 248,
  OP_BRANCH_CONDITIONAL = 250,
  OP_SWITCH = 251,
  OP_RETURN = 253,
};

enum StorageClass : uint32_t {
  STORAGE_INPUT = 1,
  STORAGE_OUTPUT = 3,
  STORAGE_PRIVATE = 6,
  STORAGE_PUSH_CONSTANT = 9,
};

enum Decoration : uint32_t {
  DECORATION_BLOCK = 2,
  DECORATION_LOCATION = 30,
  DECORATION_BINDING = 33,
  DECORATION_DESCRIPTOR_SET = 34,
  DECORATION_OFFSET = 35,
};

constexpr uint32_t MAGIC = 0x07230203u;
constexpr uint32_t VERSION_1_4 = 0x00010400u;
constexpr size_t HEADER_WORDS = 5;
constexpr size_t HEADER_GENERATOR = 2;
constexpr size_t HEADER_BOUND = 3;
// The translator's packed float constants.
constexpr uint32_t FLOAT_CONSTANTS_SET = 1;
constexpr uint32_t FLOAT_CONSTANTS_BINDING = 2;

struct Instruction {
  uint32_t op;
  size_t offset;
  uint32_t word_count;
};

struct Module {
  std::vector<uint32_t> words;
  std::vector<Instruction> instructions;
  std::unordered_map<uint32_t, std::string_view> names;
  // By (id, decoration).
  std::map<std::pair<uint32_t, uint32_t>, uint32_t> decorations;
  uint32_t entry_point = 0;
  uint32_t ext_inst_import = 0;
  size_t first_function = 0;

  // Leaves no instructions if the code can't be read.
  explicit Module(std::span<const uint32_t> code) : words(code.begin(), code.end()) {
    if (words.size() <= HEADER_WORDS || words[0] != MAGIC) return;
    for (size_t at = HEADER_WORDS; at < words.size();) {
      const Instruction instruction = {.op = words[at] & 0xFFFFu, .offset = at, .word_count = words[at] >> 16u};
      if (instruction.word_count == 0 || at + instruction.word_count > words.size()) {
        instructions.clear();
        return;
      }
      instructions.push_back(instruction);
      const auto* operands = &words[at];
      switch (instruction.op) {
        case OP_NAME:
          names[operands[1]] = reinterpret_cast<const char*>(&operands[2]);
          break;
        case OP_EXT_INST_IMPORT:
          ext_inst_import = operands[1];
          break;
        case OP_ENTRY_POINT:
          entry_point = operands[2];
          break;
        case OP_DECORATE:
          decorations[{operands[1], operands[2]}] = (instruction.word_count > 3 ? operands[3] : 0u);
          break;
        case OP_FUNCTION:
          if (first_function == 0) {
            first_function = at;
          }
          break;
        default:
          break;
      }
      at += instruction.word_count;
    }
  }

  [[nodiscard]] std::optional<uint32_t> GetDecoration(uint32_t id, Decoration decoration) const {
    const auto found = decorations.find({id, decoration});
    if (found == decorations.end()) return std::nullopt;
    return found->second;
  }
};

// Collects additions to a module and writes it out with them.
struct Editor {
  Module* module;
  uint32_t next_id;
  // Before the instruction at a word offset.
  std::map<size_t, std::vector<uint32_t>> insertions = {};
  std::vector<uint32_t> declarations = {};
  std::vector<uint32_t> decorations = {};
  std::vector<uint32_t> global_variables = {};

  explicit Editor(Module* target) : module(target), next_id(target->words[HEADER_BOUND]) {}

  static void Emit(std::vector<uint32_t>* output, uint32_t op, std::initializer_list<uint32_t> operands) {
    output->push_back((static_cast<uint32_t>(operands.size() + 1) << 16u) | op);
    output->insert(output->end(), operands);
  }

  // Types other than structures may be declared only once.
  uint32_t FindOrDeclareType(uint32_t op, std::span<const uint32_t> operands) {
    const auto matches = [&](const uint32_t* candidate) {
      return candidate[0] == (((static_cast<uint32_t>(operands.size()) + 2u) << 16u) | op)
             && std::equal(operands.begin(), operands.end(), candidate + 2);
    };
    if (op != OP_TYPE_STRUCT) {
      for (const auto& instruction : module->instructions) {
        if (instruction.offset >= module->first_function) break;
        if (matches(&module->words[instruction.offset])) return module->words[instruction.offset + 1];
      }
      for (size_t at = 0; at < declarations.size(); at += declarations[at] >> 16u) {
        if (matches(&declarations[at])) return declarations[at + 1];
      }
    }
    const uint32_t id = next_id++;
    declarations.push_back(((static_cast<uint32_t>(operands.size()) + 2u) << 16u) | op);
    declarations.push_back(id);
    declarations.insert(declarations.end(), operands.begin(), operands.end());
    return id;
  }

  uint32_t FindOrDeclareType(uint32_t op, std::initializer_list<uint32_t> operands) {
    return FindOrDeclareType(op, std::span(operands.begin(), operands.size()));
  }

  uint32_t DeclareConstant(uint32_t type, uint32_t value) {
    const uint32_t id = next_id++;
    Emit(&declarations, OP_CONSTANT, {type, id, value});
    return id;
  }

  uint32_t DeclareVariable(uint32_t pointer_type, uint32_t storage_class) {
    const uint32_t id = next_id++;
    Emit(&declarations, OP_VARIABLE, {pointer_type, id, storage_class});
    global_variables.push_back(id);
    return id;
  }

  // crc32: what the result's CRC32, RenoDX's shader hash, comes out as. The header's generator word, which has no
  // meaning to a driver, is set accordingly.
  [[nodiscard]] std::vector<uint32_t> Build(uint32_t crc32) const {
    const auto& words = module->words;
    std::vector<uint32_t> output(words.begin(), words.begin() + HEADER_WORDS);
    bool decorated = false;
    for (const auto& [op, offset, word_count] : module->instructions) {
      const bool ends_decorations = op == OP_DECORATE || op == OP_MEMBER_DECORATE || (op >= OP_TYPE_VOID && op <= OP_TYPE_FUNCTION);
      if (ends_decorations && !decorated) {
        output.insert(output.end(), decorations.begin(), decorations.end());
        decorated = true;
      }
      if (offset == module->first_function) {
        output.insert(output.end(), declarations.begin(), declarations.end());
      }
      if (const auto insertion = insertions.find(offset); insertion != insertions.end()) {
        output.insert(output.end(), insertion->second.begin(), insertion->second.end());
      }
      const size_t start = output.size();
      output.insert(output.end(), words.begin() + offset, words.begin() + offset + word_count);
      if (op == OP_ENTRY_POINT && words[1] >= VERSION_1_4) {
        // From SPIR-V 1.4 on the interface lists every global variable.
        output[start] += static_cast<uint32_t>(global_variables.size()) << 16u;
        output.insert(output.end(), global_variables.begin(), global_variables.end());
      }
    }
    if (const auto insertion = insertions.find(words.size()); insertion != insertions.end()) {
      output.insert(output.end(), insertion->second.begin(), insertion->second.end());
    }
    output[HEADER_BOUND] = next_id;

    std::array<uint32_t, 256> table = {};
    std::array<uint8_t, 256> index_by_high_byte = {};
    for (uint32_t i = 0; i < table.size(); ++i) {
      uint32_t value = i;
      for (int bit = 0; bit < 8; ++bit) {
        value = (value >> 1u) ^ ((value & 1u) != 0u ? 0xEDB88320u : 0u);
      }
      table[i] = value;
      index_by_high_byte[value >> 24u] = static_cast<uint8_t>(i);
    }
    const auto* bytes = reinterpret_cast<const uint8_t*>(output.data());
    constexpr size_t GENERATOR_BYTE = HEADER_GENERATOR * sizeof(uint32_t);
    uint32_t state_before = 0xFFFFFFFFu;
    for (size_t i = 0; i < GENERATOR_BYTE; ++i) {
      state_before = table[(state_before ^ bytes[i]) & 0xFFu] ^ (state_before >> 8u);
    }
    uint32_t state = ~crc32;
    const auto step_back = [&](uint8_t byte) {
      const uint8_t index = index_by_high_byte[state >> 24u];
      state = ((state ^ table[index]) << 8u) | static_cast<uint8_t>(index ^ byte);
    };
    for (size_t i = output.size() * sizeof(uint32_t); i > GENERATOR_BYTE + sizeof(uint32_t); --i) {
      step_back(bytes[i - 1]);
    }
    for (size_t i = 0; i < sizeof(uint32_t); ++i) {
      step_back(0u);
    }
    output[HEADER_GENERATOR] = state ^ state_before;
    return output;
  }
};

}  // namespace internal

// A translated pixel shader and what it does, in order.
struct GuestShader {
  enum class EventType : uint8_t {
    CONSTANT,        // Reads a float constant (index: its place among those the shader uses).
    REGISTER_STORE,  // Writes a register.
    SAMPLE,          // Samples a texture.
  };
  struct Event {
    EventType type;
    uint32_t index;
    size_t instruction;
  };

  internal::Module module;
  std::vector<Event> events;
  uint32_t float_constants = 0;
  // Identifies the microcode; 0 if this isn't a translated pixel shader.
  uint64_t fingerprint = 0;

  explicit GuestShader(std::span<const uint32_t> code) : module(code) {
    using namespace internal;
    uint32_t registers = 0;
    std::unordered_set<uint32_t> int_types;
    std::unordered_map<uint32_t, uint32_t> constants;
    std::unordered_map<uint32_t, uint32_t> register_pointers;
    for (size_t i = 0; i < module.instructions.size(); ++i) {
      const auto* words = &module.words[module.instructions[i].offset];
      std::optional<Event> event;
      switch (module.instructions[i].op) {
        case OP_TYPE_INT:
          int_types.insert(words[1]);
          break;
        case OP_CONSTANT:
          if (int_types.contains(words[1])) {
            constants[words[2]] = words[3];
          }
          break;
        case OP_VARIABLE:
          // The recomp's own shaders and the add-on's have push constants, translated ones don't.
          if (words[3] == STORAGE_PUSH_CONSTANT) return;
          if (module.GetDecoration(words[2], DECORATION_DESCRIPTOR_SET) == FLOAT_CONSTANTS_SET
              && module.GetDecoration(words[2], DECORATION_BINDING) == FLOAT_CONSTANTS_BINDING) {
            float_constants = words[2];
          } else if (const auto name = module.names.find(words[2]); name != module.names.end() && name->second == "xe_var_registers") {
            registers = words[2];
          }
          break;
        case OP_ACCESS_CHAIN: {
          const uint32_t index_id = words[module.instructions[i].word_count - 1];
          const auto index = constants.find(index_id);
          const uint32_t value = (index != constants.end() ? index->second : UINT32_MAX);
          if (words[3] == float_constants && float_constants != 0) {
            event = Event{.type = EventType::CONSTANT, .index = value, .instruction = i};
          } else if (words[3] == registers && registers != 0) {
            register_pointers[words[2]] = value;
          }
          break;
        }
        case OP_STORE:
          if (const auto pointer = register_pointers.find(words[1]); pointer != register_pointers.end()) {
            event = Event{.type = EventType::REGISTER_STORE, .index = pointer->second, .instruction = i};
          }
          break;
        case OP_SAMPLE_IMPLICIT_LOD:
        case OP_SAMPLE_EXPLICIT_LOD:
          event = Event{.type = EventType::SAMPLE, .index = 0, .instruction = i};
          break;
        default:
          break;
      }
      // Before the first of the others, registers only receive the interpolators, whose number isn't fixed.
      if (event && (!events.empty() || event->type != EventType::REGISTER_STORE)) {
        events.push_back(*event);
      }
    }
    if (float_constants == 0 || registers == 0 || events.empty()) return;

    fingerprint = 0xCBF29CE484222325ull;
    for (const auto& event : events) {
      fingerprint = (fingerprint ^ ((static_cast<uint64_t>(event.type) << 32u) | event.index)) * 0x100000001B3ull;
    }
  }

  // Changes only the hash, for shaders to watch rather than edit.
  std::vector<uint32_t> WithHash(uint32_t crc32) {
    return internal::Editor(&module).Build(crc32);
  }

  // Multiplies one component of a float constant by a float push constant, wherever the shader reads it.
  // Returns nothing if the shader doesn't read it as expected.
  std::vector<uint32_t> ScaleConstant(
      uint32_t constant_index, uint32_t component, uint32_t push_constant_offset, uint32_t crc32) {
    using namespace internal;
    Editor editor(&module);
    std::unordered_set<uint32_t> pointers;
    uint32_t member_index = 0;
    for (const auto& event : events) {
      if (event.type != EventType::CONSTANT) continue;
      const auto& chain = module.instructions[event.instruction];
      const auto* words = &module.words[chain.offset];
      // The block's only member, then the constant.
      if (chain.word_count != 6 || event.index == UINT32_MAX) return {};
      member_index = words[4];
      if (event.index == constant_index) {
        pointers.insert(words[2]);
      }
    }

    const uint32_t float_type = editor.FindOrDeclareType(OP_TYPE_FLOAT, {32u});
    const uint32_t float4_type = editor.FindOrDeclareType(OP_TYPE_VECTOR, {float_type, 4u});
    const uint32_t block_type = editor.FindOrDeclareType(OP_TYPE_STRUCT, {float_type});
    Editor::Emit(&editor.decorations, OP_MEMBER_DECORATE, {block_type, 0u, DECORATION_OFFSET, push_constant_offset});
    Editor::Emit(&editor.decorations, OP_DECORATE, {block_type, DECORATION_BLOCK});
    const uint32_t block = editor.DeclareVariable(
        editor.FindOrDeclareType(OP_TYPE_POINTER, {STORAGE_PUSH_CONSTANT, block_type}), STORAGE_PUSH_CONSTANT);
    const uint32_t float_pointer_type = editor.FindOrDeclareType(OP_TYPE_POINTER, {STORAGE_PUSH_CONSTANT, float_type});
    const uint32_t one = editor.DeclareConstant(float_type, 0x3F800000u);

    bool found = false;
    for (const auto& [op, offset, word_count] : module.instructions) {
      if (op != OP_LOAD || !pointers.contains(module.words[offset + 3])) continue;
      found = true;
      const uint32_t result = module.words[offset + 2];
      const uint32_t loaded = editor.next_id++;
      const uint32_t scale_pointer = editor.next_id++;
      const uint32_t scale = editor.next_id++;
      const uint32_t factors = editor.next_id++;
      module.words[offset + 2] = loaded;
      auto* after = &editor.insertions[offset + word_count];
      Editor::Emit(after, OP_ACCESS_CHAIN, {float_pointer_type, scale_pointer, block, member_index});
      Editor::Emit(after, OP_LOAD, {float_type, scale, scale_pointer});
      Editor::Emit(after, OP_COMPOSITE_CONSTRUCT,
                   {float4_type, factors, component == 0 ? scale : one, component == 1 ? scale : one,
                    component == 2 ? scale : one, component == 3 ? scale : one});
      Editor::Emit(after, OP_F_MUL, {float4_type, result, loaded, factors});
    }
    if (!found) return {};
    return editor.Build(crc32);
  }

  struct TailArguments {
    // First of two consecutive float constants (place among those the shader uses).
    uint32_t constant_index;
    // Which of the shader's register stores holds the value to pass on, counted among the events.
    uint32_t register_store;
  };

  // Runs another fragment shader's main at the end of this one. Its inputs are, by location: 0 this shader's color
  // output, 1 the register store, 2 and 3 the float constants, 4 and 5 this shader's inputs 0 and 1. Its output at
  // location 0 becomes the color output. It may have a push constant block, and no other resources.
  // Returns nothing if either shader isn't as expected.
  std::vector<uint32_t> AppendTail(std::span<const uint32_t> tail_code, const TailArguments& arguments, uint32_t crc32) {
    using namespace internal;
    const Module tail(tail_code);
    if (tail.instructions.empty() || tail.ext_inst_import == 0 || module.ext_inst_import == 0) return {};

    // What this shader provides.
    uint32_t color_output = 0;
    std::array<uint32_t, 2> inputs = {};
    std::optional<Event> store;
    uint32_t store_count = 0;
    std::optional<Event> constant;
    for (const auto& event : events) {
      if (event.type == EventType::REGISTER_STORE && store_count++ == arguments.register_store) {
        store = event;
      } else if (event.type == EventType::CONSTANT) {
        constant = event;
      }
    }
    if (!store || !constant) return {};
    for (const auto& [op, offset, word_count] : module.instructions) {
      if (op != OP_VARIABLE) continue;
      const auto* words = &module.words[offset];
      const auto location = module.GetDecoration(words[2], DECORATION_LOCATION);
      if (!location) continue;
      if (words[3] == STORAGE_OUTPUT && *location == 0) {
        color_output = words[2];
      } else if (words[3] == STORAGE_INPUT && *location < inputs.size()) {
        inputs[*location] = words[2];
      }
    }
    if (color_output == 0 || inputs[0] == 0 || inputs[1] == 0) return {};

    Editor editor(&module);
    const auto* constant_chain = &module.words[module.instructions[constant->instruction].offset];
    if (module.instructions[constant->instruction].word_count != 6) return {};
    const uint32_t constant_pointer_type = constant_chain[1];
    const uint32_t member_index = constant_chain[4];
    uint32_t index_type = 0;
    for (const auto& [op, offset, word_count] : module.instructions) {
      if (op == OP_CONSTANT && module.words[offset + 2] == constant_chain[5]) {
        index_type = module.words[offset + 1];
      }
    }
    if (index_type == 0) return {};

    // Copies the tail's declarations and functions with new ids. Its inputs and output become private variables.
    std::unordered_map<uint32_t, uint32_t> ids = {{tail.ext_inst_import, module.ext_inst_import}};
    const auto map_id = [&](uint32_t id) {
      const auto [entry, inserted] = ids.try_emplace(id, editor.next_id);
      if (inserted) {
        ++editor.next_id;
      }
      return entry->second;
    };
    std::array<uint32_t, 6> tail_inputs = {};
    uint32_t tail_output = 0;
    std::vector<uint32_t> functions;
    for (const auto& [op, offset, word_count] : tail.instructions) {
      std::vector<uint32_t> words(tail.words.begin() + offset, tail.words.begin() + offset + word_count);
      if (offset < tail.first_function) {
        const bool is_type = op >= OP_TYPE_VOID && op <= OP_TYPE_FUNCTION;
        const bool is_constant = (op >= OP_CONSTANT_TRUE && op <= OP_CONSTANT_NULL) || op == OP_UNDEF;
        if (!is_type && !is_constant && op != OP_VARIABLE) continue;
        if (is_type) {
          if (op == OP_TYPE_POINTER) {
            if (words[2] == STORAGE_INPUT || words[2] == STORAGE_OUTPUT) {
              words[2] = STORAGE_PRIVATE;
            }
            words[3] = map_id(words[3]);
          } else if (op == OP_TYPE_VECTOR) {
            words[2] = map_id(words[2]);
          } else if (op != OP_TYPE_INT && op != OP_TYPE_FLOAT) {
            for (size_t i = 2; i < words.size(); ++i) {
              words[i] = map_id(words[i]);
            }
          }
          ids[words[1]] = editor.FindOrDeclareType(op, std::span(words).subspan(2));
          continue;
        }
        const uint32_t tail_id = words[2];
        words[1] = map_id(words[1]);
        words[2] = map_id(words[2]);
        if (op == OP_VARIABLE) {
          const auto location = tail.GetDecoration(tail_id, DECORATION_LOCATION);
          if (words[3] == STORAGE_INPUT && location && *location < tail_inputs.size()) {
            tail_inputs[*location] = words[2];
            words[3] = STORAGE_PRIVATE;
          } else if (words[3] == STORAGE_OUTPUT && location == 0u) {
            tail_output = words[2];
            words[3] = STORAGE_PRIVATE;
          } else if (words[3] != STORAGE_PUSH_CONSTANT) {
            return {};
          }
          editor.global_variables.push_back(words[2]);
        } else if (op != OP_CONSTANT) {
          for (size_t i = 3; i < words.size(); ++i) {
            words[i] = map_id(words[i]);
          }
        }
        editor.declarations.insert(editor.declarations.end(), words.begin(), words.end());
        continue;
      }

      // The operands that are numbers instead of ids.
      size_t literal_begin = words.size();
      size_t literal_end = words.size();
      switch (op) {
        case OP_SWITCH:
          return {};
        case OP_EXT_INST:
          literal_begin = 4;
          literal_end = 5;
          break;
        case OP_FUNCTION:
        case OP_VARIABLE:
          literal_begin = 3;
          literal_end = 4;
          break;
        case OP_SELECTION_MERGE:
          literal_begin = 2;
          break;
        case OP_LOOP_MERGE:
        case OP_STORE:
          literal_begin = 3;
          break;
        case OP_LOAD:
        case OP_COMPOSITE_EXTRACT:
        case OP_BRANCH_CONDITIONAL:
          literal_begin = 4;
          break;
        case OP_COMPOSITE_INSERT:
        case OP_VECTOR_SHUFFLE:
          literal_begin = 5;
          break;
        default:
          break;
      }
      for (size_t i = 1; i < words.size(); ++i) {
        if (i < literal_begin || i >= literal_end) {
          words[i] = map_id(words[i]);
        }
      }
      functions.insert(functions.end(), words.begin(), words.end());
    }
    if (tail_output == 0 || std::ranges::find(tail_inputs, 0u) != tail_inputs.end()) return {};
    for (const auto& [op, offset, word_count] : tail.instructions) {
      const bool is_block_decoration = op == OP_MEMBER_DECORATE
                                       || (op == OP_DECORATE && tail.words[offset + 2] == DECORATION_BLOCK);
      if (!is_block_decoration) continue;
      const auto id = ids.find(tail.words[offset + 1]);
      if (id == ids.end()) continue;
      const size_t start = editor.decorations.size();
      editor.decorations.insert(
          editor.decorations.end(), tail.words.begin() + offset, tail.words.begin() + offset + word_count);
      editor.decorations[start + 1] = id->second;
    }

    const uint32_t float_type = editor.FindOrDeclareType(OP_TYPE_FLOAT, {32u});
    const uint32_t float4_type = editor.FindOrDeclareType(OP_TYPE_VECTOR, {float_type, 4u});
    const uint32_t void_type = editor.FindOrDeclareType(OP_TYPE_VOID, {});

    const auto& store_instruction = module.instructions[store->instruction];
    Editor::Emit(&editor.insertions[store_instruction.offset + store_instruction.word_count], OP_STORE,
                 {tail_inputs[1], module.words[store_instruction.offset + 2]});

    std::vector<uint32_t> call;
    const auto pass_on = [&](uint32_t pointer, uint32_t tail_input) {
      const uint32_t value = editor.next_id++;
      Editor::Emit(&call, OP_LOAD, {float4_type, value, pointer});
      Editor::Emit(&call, OP_STORE, {tail_input, value});
    };
    pass_on(color_output, tail_inputs[0]);
    for (uint32_t i = 0; i < 2; ++i) {
      const uint32_t pointer = editor.next_id++;
      Editor::Emit(&call, OP_ACCESS_CHAIN,
                   {constant_pointer_type, pointer, float_constants, member_index,
                    editor.DeclareConstant(index_type, arguments.constant_index + i)});
      pass_on(pointer, tail_inputs[2 + i]);
      pass_on(inputs[i], tail_inputs[4 + i]);
    }
    Editor::Emit(&call, OP_FUNCTION_CALL, {void_type, editor.next_id++, map_id(tail.entry_point)});
    const uint32_t result = editor.next_id++;
    Editor::Emit(&call, OP_LOAD, {float4_type, result, tail_output});
    Editor::Emit(&call, OP_STORE, {color_output, result});

    bool in_main = false;
    uint32_t return_count = 0;
    for (const auto& [op, offset, word_count] : module.instructions) {
      if (op == OP_FUNCTION) {
        in_main = module.words[offset + 2] == module.entry_point;
      } else if (op == OP_RETURN && in_main) {
        ++return_count;
        editor.insertions[offset] = call;
      }
    }
    // The call's ids can be defined only once.
    if (return_count != 1) return {};
    editor.insertions[module.words.size()] = functions;
    return editor.Build(crc32);
  }
};

}  // namespace renodx::utils::xenos_spirv
