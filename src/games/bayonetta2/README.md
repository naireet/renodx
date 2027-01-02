# RenoDX: Bayonetta 2 (B2recomp)

Experimental HDR mod for [B2recomp](https://github.com/K0NL/B2recomp) 0.3.5, the static recompilation of
Bayonetta 2 (Switch) with an NVN renderer on Vulkan. The recomp's own HDR output only expands its finished 8-bit
picture; this mod keeps the range the game itself computes.

## How it works

- The game has no tonemap. Its materials write display codes straight into an RGBA8 scene image, which cuts
  everything above SDR white. That image and the BGRA8 window image are upgraded to `RGBA16F`.
- The final composite is replaced: `0xAB8B5666` (grading curve, saturation, gradient, bloom), `0x6E8839CA` (with
  screen distortion), `0xE884DDB2` (with a film overlay) and `0x76343B20` (plain copy). The vanilla maths are kept.
  The looks live in `tonemap/tonemap.glsl`, shared by all four.
- The auto-exposure meter (`0x65868284`) and the bloom extract (`0x01329A9C`) clamp their input as the 8-bit image
  did, so exposure and bloom stay vanilla.
- The swapchain becomes HDR10. RenoDX's proxy decodes the game's codes, draws the HUD at UI brightness, clamps the
  final picture to peak and encodes PQ.

## Looks

| Tone Mapper | Picture |
|---|---|
| Vanilla | The game's own, cut at SDR white |
| HDR (default) | The game's own up to SDR white. Above it the largest channel rolls off to peak / game brightness, with half the hue taken from the game's own per-channel clip |
| Vanilla+ | The game's own up to mid-grey (0.18), then one smooth per-channel curve to the peak |
| PsychoV 31 | The same base and curve, applied in cone space above mid-grey and fitted to BT.709 |

The Color Grading sliders (exposure, highlights, shadows, contrast, saturation, blowout, flare) work on Vanilla+ and
PsychoV and change nothing at their defaults. They are greyed out for the other two looks and for SDR output.

The grading, the curve and the PsychoV 31 port are by Musa Haji and Carlos Lopez (MIT), from
[mqhaji/renodx](https://github.com/mqhaji/renodx) `src/games/rdr2vk`.

## Verification

Build `bayonetta2` (Release), start the game and switch the Tone Mapper in a bright scene: dark and mid tones must not
move, only the highlights. Saturation at 0 must give a black and white picture in Vanilla+ and PsychoV.

## Requirements

- `SSBU_VK_GPL=0` in the environment. With Vulkan pipeline libraries on, ReShade sees no shader code and nothing is
  replaced.
- `hdr = off` in `config\graphics.ini`.
- ReShade 6.9 with add-on support as a Vulkan layer, and a `ReShade.ini` beside `game_native.exe`.
- `resolution_scale = 3.0`, or a scale that matches the display. The scene image is 1280x720 times the scale, and only
  3840x2160 and display-sized images are upgraded.

## Known gaps

- The new looks were measured offline on colour ramps, not yet in the game.
- `0x6E8839CA` and `0xE884DDB2` were found in the shader cache and compile, but have not been seen in play.
- Other fullscreen effects (movies, fades, depth of field) are not replaced.

## Finding hashes after a recomp update

Hashes are the CRC32 of the runtime's SPIR-V files in `cache\vk\spv`. Decompile them with `spirv-cross -V`. The
final composites are the ones that index a grading curve texture three times.
