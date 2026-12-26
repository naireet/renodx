// inspect_guest_shaders <dir of *.frag> [<table> <tail.spv> <out dir>]
// Runs utils/xenos_spirv.hpp, as the add-on does, over a folder of translated shaders. Prints per file its name,
// fingerprint and what the add-on would do with it: "-" nothing, "C" composite, "R" road surface, "!" recognized but
// not as expected. Edited shaders go to <out dir>. <table> has lines "C <fingerprint> <constant> <register store>" and
// "R <fingerprint> <constant>".
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <string>
#include <vector>

#include "../../../utils/xenos_spirv.hpp"

namespace {

std::vector<uint32_t> Read(const std::filesystem::path& path) {
  std::ifstream file(path, std::ios::binary);
  const std::vector<char> bytes{std::istreambuf_iterator<char>(file), {}};
  std::vector<uint32_t> words(bytes.size() / sizeof(uint32_t));
  std::memcpy(words.data(), bytes.data(), words.size() * sizeof(uint32_t));
  return words;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc != 2 && argc != 5) return 2;
  struct Edit {
    char kind;
    uint32_t constant_index;
    uint32_t register_store;
  };
  std::map<uint64_t, Edit> table;
  std::vector<uint32_t> tail;
  if (argc == 5) {
    std::ifstream file(argv[2]);
    std::string kind;
    std::string fingerprint;
    while (file >> kind >> fingerprint) {
      Edit edit = {.kind = kind[0]};
      file >> edit.constant_index;
      if (edit.kind == 'C') {
        file >> edit.register_store;
      }
      table[std::strtoull(fingerprint.c_str(), nullptr, 16)] = edit;
    }
    tail = Read(argv[3]);
    std::filesystem::create_directories(argv[4]);
  }
  for (const auto& entry : std::filesystem::directory_iterator(argv[1])) {
    if (entry.path().extension() != ".frag") continue;
    const auto code = Read(entry.path());
    renodx::utils::xenos_spirv::GuestShader shader(code);
    char kind = '-';
    if (const auto found = table.find(shader.fingerprint); shader.fingerprint != 0 && found != table.end()) {
      const Edit& edit = found->second;
      const auto edited = (edit.kind == 'C'
                               ? shader.AppendTail(tail, {.constant_index = edit.constant_index, .register_store = edit.register_store}, 0x464D3443u)
                               : shader.ScaleConstant(edit.constant_index, 3, 60, 0x464D3452u));
      kind = (edited.empty() ? '!' : edit.kind);
      std::ofstream output(std::filesystem::path(argv[4]) / entry.path().filename(), std::ios::binary);
      output.write(reinterpret_cast<const char*>(edited.data()), static_cast<std::streamsize>(edited.size() * sizeof(uint32_t)));
    }
    std::printf("%s %016llX %c\n", entry.path().filename().string().c_str(), static_cast<unsigned long long>(shader.fingerprint), kind);
  }
  return 0;
}
