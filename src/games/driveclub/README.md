# RenoDX: DRIVECLUB (PC recomp)

Experimental HDR mod for the [driveclub-recomp](https://github.com/OverkillLabs3/driveclub-recomp)
(tested on 0.4.2, Vulkan, `runtime\DriveClubGame.exe`).

## How it works

- The game renders its scene in linear HDR (`R11G11B10F`, render resolution), the recomp runs DLSS on
  it, and the game's final pass (`0x6A5A6E54`) adds bloom and exposure and applies a 32³ LUT that also
  acts as its tonemapper. It writes linear light into the sRGB display buffer, and then the UI is drawn
  on top.
- The mod replaces that final pass. The LUT is sampled through a max-channel (Neutwo) compression and
  expanded back, then display-mapped to the peak brightness setting. The display buffer and the
  recomp's presenter frame are upgraded to `RGBA16F`.
- The recomp's present pass (`0x2F15053C`) passes linear light through. Its HDR output pass
  (`0x4B878762`, `hdr_output.frag`, which normally inverse-tonemaps the SDR frame) is replaced with a
  plain 2.2 gamma correction, scaling to paper white and a Rec.2020 PQ encode. The swapchain is the
  recomp's own HDR10 swapchain; RenoDX does not modify it.
- The recomp creates DLSS in SDR mode for scaled presets even though its input is the linear HDR
  scene, which clips highlights. The mod hooks `BbDlssGetApi()->CreateFeature` in
  `driveclub_dlss.dll` and sets `hdr = 1` (DLSS `IsHDR` with auto exposure). The game log then shows
  `DLSS ... HDR input`.

Shader hashes are CRC32s of the recomp's translated SPIR-V (guest shaders) and of its embedded host
SPIR-V. A recomp update that changes its shader recompiler or host shaders can change them. Host pass
hashes can be found offline by scanning `DriveClubGame.exe` for the embedded SPIR-V module.

## Requirements

- Launcher `HDR = on` (`hdr=1`). With HDR off the add-on stays inactive and the game is vanilla.
- ReShade 6.x with add-on support as a Vulkan layer, with `DriveClubGame.exe` in `ReShadeApps.ini`.
- The launcher sets `VK_LOADER_LAYERS_DISABLE=~implicit~` unless overlays are allowed, which blocks
  ReShade. Start the game through a wrapper that pre-sets the variables:

  ```bat
  set "VK_LOADER_LAYERS_DISABLE=~implicit~,VK_LAYER_AMD_switchable_graphics"
  set "VK_LOADER_LAYERS_ENABLE=VK_LAYER_reshade"
  start "" /D "%~dp0" "%~dp0DriveClub.exe" %*
  ```

## Settings

- Peak, Game and UI brightness come from the launcher's `hdr_peak` and the recomp's paper white
  (`data\user\hdr.ini`) on every start while **Use Launcher HDR Levels** is on.
- The final output is scaled by the recomp's paper white (Page Up / Page Down in game) and clamped to
  its peak.
- **Tone Mapper: Vanilla** keeps the game's LUT tonemap at SDR range. **Preset Off** also resets
  grading.

## Build and verify

```powershell
cmake --preset clang-x64
cmake --build --preset clang-x64-debug --target driveclub
```

1. Copy `build\Debug\renodx-driveclub.addon64` to `<recomp>\runtime\`.
2. Start through the wrapper with launcher HDR on.
3. `runtime\ReShade.log` should show `driveclub: DLSS is created with HDR input.`, and the recomp log
   should show `DLSS ... HDR input`.
4. In a race, the sky, sun and headlights should go above UI white without clipping, and the HUD
   should stay at paper white. With Tone Mapper set to Vanilla, the picture should match the vanilla
   SDR look.
