# Forza Horizon (ReImagined static recomp)

RenoDX HDR for [ForzaHorizon1-ReImagined](https://github.com/FH1-ReImagined/ForzaHorizon1-ReImagined)
**0.5.0** (Vulkan, xenos plugin). Hashes are tied to that build and to the scene's render scale (see
[Recapturing hashes](#recapturing-hashes)).

## How it works

The recomp's own HDR expands the game's tone-mapped SDR picture. This add-on takes the light above
SDR white from before the game's tone map instead.

1. **Composites** (`composite_*`): the game's `BloomTonemap` pass, with one shader per combination of
   motion blur, depth of field and vignette. All of them do scene² + bloom² × exposure → Hable →
   colour grading LUT → matrix → `sqrt`, clipping at SDR white. The replacements are the vanilla
   shaders plus one call (`include/composite.glsl`): above half of SDR white the Hable curve
   continues along its tangent, and the graded colour is scaled by extended / vanilla.
2. **Encoding** (`encoding.hlsli`): the frame stays 10-bit UNORM from there to the presenter (DLSS
   runs after the tone map, before the HUD). Codes up to 0.8 are the game's own; the range above holds
   log2 steps up to 12× SDR white. FM4's add-on scales the whole range instead, which needs a marker
   in alpha; DLSS drops alpha, so here the add-on tracks per frame whether the scene is encoded.
3. **Swap gamma** (`swap_gamma_0x0D4A3B76`) and **HUD mask** (`hud_mask_0xE604A6D1`), the recomp's
   host compute passes: the first is replaced on frames with an encoded scene, the second on frames
   without one, so movies and 2D screens show as SDR. A full-screen movie (main menu, cutscenes) is drawn
   over a composited scene, so a movie decode within the last second also counts as no scene.
4. **HDR output** (`hdr_output_0x4EFBC028`): decodes the scene, applies the grading sliders and rolls
   off to Peak Brightness. The HUD and host menus stay SDR at UI Brightness. The presenter's 8-bit
   stand-in image is upgraded to RGBA16F so the 10-bit codes reach it.

## Requirements

- `present_hdr = true` in `forza.toml` (launcher: Settings > Graphics > HDR), Windows HDR on, Vulkan.
  The other `present_hdr_*` keys no longer matter: Peak / Game / UI Brightness do.
- ReShade 6.9 through the global Vulkan layer (a `ReShade.ini` next to `forza.exe`).

## Look

The defaults are neutral: up to about half of SDR white the picture is the game's own grade, with no added
saturation and no raised blacks; only the clipped highlights change. Contrast and Flare (deeper
shadows) are there to taste.

## Known limits

- The composites' hashes belong to a 2x scene raster (4K output with DLSS Quality). Another DLSS mode or
  resolution can translate them differently; the game then shows plain SDR at UI Brightness.
- Not replaced, shown as SDR: the vignette-only composite and the photo mode ones (never seen in a
  capture; the generator knows them).
- The brightest value the encoding holds is about 15x Game Brightness (1770 nits at 200 / peak 2300).
- The recomp's calibration patterns and SDR / HDR compare split are gone.

## Recapturing hashes

1. Start the game with `--dump_shaders=<dir>` and wait for the title screen: the shader warm-up
   writes every translation the shader cache knows. The CRC32 of a file is its ReShade hash. The scene and
   the UI have separate translators that write the same file names, so UI shaders are overwritten; the
   composites are scene shaders.
2. Delete `composite_*.glsl` and run `python tools/gen_composites.py <dir>`. It finds the composites by
   microcode hash, which doesn't change with the recomp.
3. Host passes, offline: look for `HdrOutputConstants` in `rexruntime.dll` and `HdrHudMaskConstants` in
   `rexgpu-xenos.dll`.

## Automation

`FORZA_AUTOPRESS_FIFO=<file>` makes the game tail a plain file of `INPUT[:seconds]` lines (`START`,
`A`, `RT:8`). Title → `START`, `A`, `A` → free roam. Point `--user_data_root` at a copy of the saves.
