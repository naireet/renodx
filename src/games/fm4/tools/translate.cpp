// translate.exe <shaders.xsh> <pairs: .xpso or text "hash modification" lines> <out dir> <scale> [--no-2x-msaa]
// The recomp's own Xbox 360 -> SPIR-V translator, offline, at any resolution scale. Same file names as --dump_shaders.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <memory>
#include <set>
#include <sstream>
#include <string>
#include <vector>

#include <rex/graphics/pipeline/shader/spirv.h>
#include <rex/graphics/pipeline/shader/spirv_translator.h>
#include <rex/string/buffer.h>

using namespace rex::graphics;

static std::vector<uint8_t> Read(const char* path) {
  std::ifstream file(path, std::ios::binary);
  return {std::istreambuf_iterator<char>(file), {}};
}

int main(int argc, char** argv) {
  if (argc < 5) return 2;
  const auto store = Read(argv[1]);
  struct Entry { uint32_t count; bool pixel; const uint8_t* code; };
  std::map<uint64_t, Entry> shaders;
  for (size_t at = 8; at + 12 <= store.size();) {
    uint64_t hash; uint32_t packed;
    std::memcpy(&hash, &store[at], 8); std::memcpy(&packed, &store[at + 8], 4);
    const uint32_t count = packed & 0x7FFFFFFF;
    shaders[hash] = {count, (packed >> 31) != 0, &store[at + 12]};
    at += 12 + size_t(count) * 4;
  }
  std::set<std::pair<uint64_t, uint64_t>> pairs;
  if (std::string(argv[2]).ends_with(".xpso")) {
    const auto pipelines = Read(argv[2]);
    for (size_t at = 12; at + 68 <= pipelines.size(); at += 68) {
      uint64_t values[5]; std::memcpy(values, &pipelines[at], sizeof(values));
      if (values[3]) pairs.insert({values[3], values[4]});
    }
  } else {
    std::ifstream file(argv[2]); std::string line;
    while (std::getline(file, line)) {
      std::istringstream words(line); std::string hash, modification;
      if (words >> hash >> modification && hash[0] != '#') pairs.insert({std::strtoull(hash.c_str(), nullptr, 16), std::strtoull(modification.c_str(), nullptr, 16)});
    }
  }
  const uint32_t scale = uint32_t(std::atoi(argv[4]));
  const bool msaa_2x = !(argc > 5 && std::string(argv[5]) == "--no-2x-msaa");
  std::filesystem::create_directories(argv[3]);
  // An RTX card's features: the file hashes then match those in ReShade.log.
  SpirvShaderTranslator::Features features(true);
  features.denorm_flush_to_zero_float32 = false;
  SpirvShaderTranslator translator(features, msaa_2x, msaa_2x, false, scale, scale);
  rex::string::StringBuffer disassembly;
  std::map<uint64_t, std::unique_ptr<SpirvShader>> loaded;
  size_t written = 0, failed = 0, missing = 0;
  for (const auto& [hash, modification] : pairs) {
    const auto found = shaders.find(hash);
    if (found == shaders.end()) { ++missing; continue; }
    auto& shader = loaded[hash];
    if (!shader) {
      shader = std::make_unique<SpirvShader>(rex::graphics::xenos::ShaderType::kPixel, hash, reinterpret_cast<const uint32_t*>(found->second.code), found->second.count);
      shader->AnalyzeUcode(disassembly);
    }
    bool is_new = false;
    auto* translation = shader->GetOrCreateTranslation(modification, &is_new);
    if (!translator.TranslateAnalyzedShader(*translation)) { ++failed; continue; }
    char name[96]; std::snprintf(name, sizeof(name), "shader_%016llX_%016llX.spirv.bin.frag", (unsigned long long)hash, (unsigned long long)modification);
    std::ofstream output(std::filesystem::path(argv[3]) / name, std::ios::binary);
    const auto& binary = translation->translated_binary();
    output.write(reinterpret_cast<const char*>(binary.data()), std::streamsize(binary.size()));
    ++written;
  }
  std::printf("%ux: %zu shaders in the store, %zu translated, %zu failed, %zu missing\n", scale, shaders.size(), written, failed, missing);
}
