#ifndef SRC_GAMES_FH1RI_GUEST_SHADERS_H_
#define SRC_GAMES_FH1RI_GUEST_SHADERS_H_

#include <array>
#include <cstdint>

// The game's pixel shaders the add-on looks for, by utils/xenos_spirv.hpp's fingerprint, which is the same at
// every render scale. From the recomp's translations at 1x to 8x (README.md, "Finding the shaders again").
namespace fh1ri {

struct Composite {
  uint64_t fingerprint;
  // filmicParams1, followed by filmicParamsE.
  uint32_t constant_index;
  // The register store that holds the exposed scene and bloom.
  uint32_t register_store;
};

// The BloomTonemap variants, sorted by fingerprint. Left out: the watermark, depth of field and vignette one
// (0x6B6441D9271F475E), which holds the exposed colour in yzw. It is shown as SDR.
constexpr std::array<Composite, 13> COMPOSITES = {{
    {.fingerprint = 0x0283CDC3FC4142D5ull, .constant_index = 13, .register_store = 45},  // watermark, depth of field
    {.fingerprint = 0x1D3E62E77897CE69ull, .constant_index = 7, .register_store = 8},  // watermark
    {.fingerprint = 0x332372B20C44E8F7ull, .constant_index = 11, .register_store = 46},  // blur, vignette
    {.fingerprint = 0x59469535CDFA4CCAull, .constant_index = 12, .register_store = 45},  // depth of field
    {.fingerprint = 0x75D545D66E34DE1Eull, .constant_index = 10, .register_store = 8},  // vignette
    {.fingerprint = 0x85129EC89917E8E6ull, .constant_index = 25, .register_store = 134},  // photo mode, vignette
    {.fingerprint = 0x94B65D0E30709B24ull, .constant_index = 11, .register_store = 8},  // watermark, vignette
    {.fingerprint = 0xB45E9C2CE1EB682Dull, .constant_index = 7, .register_store = 46},  // blur
    {.fingerprint = 0xBD3359AF72E41DC7ull, .constant_index = 6, .register_store = 8},  // base
    {.fingerprint = 0xCC6CF3E5B3E12602ull, .constant_index = 26, .register_store = 134},  // watermark, photo mode, vignette
    {.fingerprint = 0xDBC71EE149F7BC15ull, .constant_index = 22, .register_store = 134},  // watermark, photo mode
    {.fingerprint = 0xDC597D2E247EE69Bull, .constant_index = 21, .register_store = 135},  // photo mode
    {.fingerprint = 0xE5E1DE252849476Eull, .constant_index = 16, .register_store = 48},  // depth of field, vignette
}};

// The YCbCr decode of the full-screen SDR movies.
constexpr uint64_t MOVIE_DECODE = 0x7760C578EBA7CECDull;

// A textured UI quad: the movie's frames, and other pictures.
constexpr uint64_t UI_IMAGE = 0x9991949346CA11E1ull;

}  // namespace fh1ri

#endif  // SRC_GAMES_FH1RI_GUEST_SHADERS_H_
