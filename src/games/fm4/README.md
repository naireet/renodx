# Forza Motorsport 4 (PC static recomp)

RenoDX HDR for [i2kiselev/fm4-static-recomp](https://github.com/i2kiselev/fm4-static-recomp)
**0.3.3** (ShiftGlue SDK `d16189ff`, Vulkan). Hashes are tied to that build (see
[Recapturing hashes](#recapturing-hashes-after-a-recomp-update)).

## How it works

The recomp keeps the frame in 10-bit UNORM from the game's composite to the presenter: the 360
front buffer (`k_2_10_10_10`) is resolved through guest memory, gamma-ramped into the guest output
(`A2B10G10R10`), upscaled (DLSS/FSR) and painted. No float format survives that path, so resource
upgrades alone can't carry HDR. Instead:

1. **Composite** (`composite_0x1DFA7AA1`, races): the game's scene² + bloom² × exposure → Hable →
   3D LUT → matrix → `sqrt` is ported with its Xenia interface. RenoDRT replaces the Hable/LUT
   tone map (`ToneMapPass(untonemapped, graded)`, mid gray matched to the vanilla curve) and the
   result is written in the **scene encoding** (`encoding.hlsli`): the game's own gamma 2.0 code
   scaled to 0.8 up to SDR white, log2 steps above it up to 16× SDR white. The pixel's alpha is
   set to 1/3 as a marker (`marker.hlsli`).
2. **Showroom / pre-race / photo composite** (`composite_showroom_0xF92BFCA8`, GLSL decompile with
   depth of field): vanilla, stored in the encoding's SDR range with the marker.
3. **Swap gamma** (`swap_gamma_0x0D4A3B76`) and **HUD mask** (`hud_mask_0xE604A6D1`), the
   recomp's host compute passes: as vanilla, but the guest output's alpha (the UI mask) is 0 only
   where the marker is, so frames without a HUD keep their HDR scene and any composite that isn't
   replaced shows as plain SDR (kept out of the upscaler's history, like the HUD) instead of being
   decoded as HDR.
4. **HDR output** (`hdr_output_0x13CD997B`, the recomp's own scRGB presenter pass, which vanilla
   uses to inverse-tone-map SDR): decodes scene pixels to Game Brightness / Peak Brightness and
   shows the HUD and host menus (F6) as SDR at UI Brightness. The presenter's 8-bit stand-in image
   is upgraded to RGBA16F so the 10-bit codes reach it intact.

With an SDR swapchain (Windows HDR off) the composites stay vanilla.

## Requirements

- `present_hdr = true` in `out\build\win-amd64-release\fm4_static_recomp.toml` (or
  `--present_hdr=true`), Windows HDR on. The recomp's `present_hdr_highlights` / `_paper_white_nits`
  / `_peak_nits` no longer matter: RenoDX's Peak / Game / UI Brightness do.
- ReShade through the global Vulkan layer (the exe in `C:\ProgramData\ReShade\ReShadeApps.ini`).
- Any upscaler works; DLSS (DLAA at 3×) was tested.

## Recommended look

Tone Mapper **RenoDRT**, every grading slider at its default (the **Recommended** button). That is
the vanilla look in the SDR range with highlights rolled off to the peak.

## Known limits

- The showroom, menus with a 3D car, pre-race fly-bys and photo mode use the depth-of-field
  composite, which is vanilla SDR range (no HDR highlights) for now.
- Behind translucent HUD elements the scene is shown with the UI decode, about 0.6× as bright.
- With FXAA instead of an upscaler the recomp uses another swap gamma variant (not replaced):
  frames without a HUD (fly-bys) then show at UI decode.

## Recapturing hashes after a recomp update

Guest shader hashes are CRC32s of the recomp's own SPIR-V translation; host pass hashes come from
the SDK embedded in `rexruntime.dll` / `rexgpu-fh1.dll`.

1. Host passes, offline: `spvfind.py rexruntime.dll HdrOutputConstants` (output pass),
   `spvfind.py rexgpu-fh1.dll HdrHudMaskConstants` (HUD mask). The swap gamma is the compute
   dispatched first after the HUD in a DevKit snapshot (`srv=2 uav=1`), twice per frame.
2. Composites: in a DevKit snapshot of a race, the draw right before the snapshot `Copy` (VS/GS/PS
   triple, PS reads a 3D LUT); the same in the paint showroom for the depth-of-field variant.
3. **Use only snapshots and decompiles.** DevKit resource probes stall a present past 250 ms; the
   recomp then resizes its window, the swapchain is recreated mid-readback and the driver faults.

## Automation

`FM4_STATIC_RECOMP_INPUT_SCRIPT=<file>` replaces the input system with a scripted pad, focus
independent; the file is re-read when it changes, so steps can be appended live
(`<start s> <duration s> A|B|START|RIGHT|RT=0.6 ...`, seconds since process start). Writing a path
into `<file>.shot` saves the guest output as a BMP. Posting `WM_KEYDOWN`/`WM_KEYUP` F12 to the game
window makes ReShade save an HDR (PQ) screenshot without focusing it.

Route with `fm4_skip_intro = true`: wait 25 s, A, START (video → title), A (title, 10 s), RIGHT ×3
+ A (Free Play), A (Quick Race), A (Abarth), A (131, paint showroom), A (paint), A (assists),
A (Bernese Alps), A (Festival Circuit, ~40 s load + fly-by), START, A (Start Race, 10 s), A ×3 at
3 s (intro cameras) → race with HUD.

## Verification (manual)

Build `fm4` (`build\Release\renodx-fm4.addon64`), deploy next to `fm4_static_recomp.exe`, start
with `present_hdr = true`. ReShade.log should list `replacing 0x...` for the five hashes above and
`fm4: swapchain color space 2, HDR output`. In a race the sky and sun reflections exceed UI white,
the HUD sits at UI Brightness, and Tone Mapper Vanilla reproduces the SDR picture.
