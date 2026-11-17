# RenoDX: DRIVECLUB (PC recomp)

Experimental HDR mod for the [driveclub-recomp](https://github.com/OverkillLabs3/driveclub-recomp)
(tested on 0.4.2, Vulkan, `runtime\DriveClubGame.exe`).

## How it works

- The game renders its scene in linear HDR (`R11G11B10F`, render resolution). A copy pass
  (`0x6BD7AA38`) then clamps it to [0, 1] into the buffer that DLSS/TAA and the final composite read,
  because the console's target was UNORM. That clamp flattened skies, sun and speculars at SDR white.
  The mod keeps the clamp only with Tone Mapper set to Vanilla.
- The game's final composite adds bloom and exposure and applies a 32³ LUT that also acts as its
  tonemapper. It writes linear light into the sRGB display buffer, and then the UI is drawn on top.
  There are two variants: `0xC1BE3894` in races (with heat haze, motion blur and far blur) and
  `0x6A5A6E54` in the front end. Both are replaced and share `composite.hlsli`. The LUT is sampled
  through a max-channel (Neutwo) compression and expanded back, then display-mapped to the peak
  brightness setting. The display buffer and the recomp's presenter frame are upgraded to `RGBA16F`.
- The recomp's present pass (`0x2F15053C`) passes linear light through. Its HDR output pass
  (`0x4B878762`, `hdr_output.frag`, which normally inverse-tonemaps the SDR frame) is replaced with a
  fixed 2.2 gamma correction, the recomp's own paper white scale and a Rec.2020 PQ encode. The
  swapchain is the recomp's own HDR10 swapchain; RenoDX does not modify it.
- Host passes get no RenoDX constant injection (push-descriptor layouts). The add-on therefore reads
  the recomp's paper white (`data\user\hdr.ini`, `paper=`) at start, and the composite scales
  against it. That way scene white lands at Game Brightness, and the HUD stays at the recomp's
  paper white.
- The recomp creates DLSS in SDR mode for scaled presets even though its input is the linear HDR
  scene, which clips highlights. The mod hooks `BbDlssGetApi()->CreateFeature` in
  `driveclub_dlss.dll` and sets `hdr = 1` (DLSS `IsHDR` with auto exposure). The game log then shows
  `DLSS ... HDR input`.

Shader hashes are CRC32s of the recomp's translated SPIR-V (guest shaders) and of its embedded host
SPIR-V. A recomp update that changes its shader recompiler or host shaders can change them. Host pass
hashes can be found offline by scanning `DriveClubGame.exe` for the embedded SPIR-V module. To
recapture guest hashes, follow the Automation recipe below, then use DevKit:

- The composite is the first draw into the display buffer (`RGBA8` at output size, `RGBA16F` once
  upgraded). It reads the post-DLSS scene and a 3D LUT, and ends with the LUT lerp and a `.bgr` write.
- The clamp pass is a full-screen copy from one 1440p/render-size `R11G11B10F` target to another,
  with per-channel `min(max(x, 0), 1)` on its colour output.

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

- Peak and Game brightness are the usual RenoDX settings (`[renodx-preset1]` in `ReShade.ini`,
  written per streaming client by Streaming Profile Manager). The recomp's `hdr_peak` is not used.
  The HUD and the output scale follow the recomp's paper white (launcher `hdr_paper`, Page Up /
  Page Down in game), read when the game starts.
- **Recommended** (Options) restores the recommended look. It only touches grading keys, never the
  brightness levels.
- **Tone Mapper: Vanilla** keeps the game's clamp and LUT tonemap at SDR range. **Preset Off** also
  resets grading. **Output Mode: SDR** limits the picture to paper white for a quick A/B.
- **Temperature** and **Tint** (Color Grading, 50 = the game's own D65 white) warm/cool and magenta/green the picture
  with a Bradford white-balance shift. Not in the original game; ignored with Tone Mapper set to Vanilla.
- **Highlight Boost** (off by default) is not in the original game: it lifts near-white areas into
  HDR range.

## Build and verify

```powershell
cmake --preset clang-x64
cmake --build --preset clang-x64-debug --target driveclub
```

1. Copy `build\Debug\renodx-driveclub.addon64` to `<recomp>\runtime\`.
2. Start through the wrapper with launcher HDR on.
3. `runtime\ReShade.log` should show `driveclub: recomp paper white <n>` and
   `driveclub: DLSS is created with HDR input.`. The recomp log should show `DLSS ... HDR input`.
4. In a race, the sky, sun and headlights should go above paper white without clipping, and the HUD
   should stay at paper white. With Tone Mapper set to Vanilla, the picture should match the vanilla
   SDR look.

Measured on 0.4.2 (noon, clear, Canada circuit, 600-nit peak, 200-nit paper white, four
vanilla/RenoDX frame pairs):

| | Vanilla | RenoDX |
|---|---|---|
| Post-DLSS scene max | 1.0 | 27.8 |
| p99.9 | 200 nits | 233–359 nits |
| Max | 200 nits | 515–602 nits |
| Sky p99 (top of frame, HUD excluded) | 0.99× paper | 1.45× paper |
| Mean median | 32 nits | 34 nits |

No frame had pixels near the peak.

## Automation

The recomp has a native benchmark hook that drives an AI race with no input and exits when done
(`src/runtime_benchmark.c`):

```powershell
$env:BB_BENCHMARK = 'track=canada_road_circuit_02_n,car=fe_458,tod=12,weather=Clear,seconds=600,timeout=420'
& 'D:\DriveClub-Recomp\Launch-DriveClub-RenoDX.cmd' --play
```

- `--play` skips the launcher window. `tod=<hour>` (22 for night), `weather=Clear|Cloudy|Overcast|Stormy`,
  `rain=Light|Mid|Heavy`, `mode=TimeTrial|Race`, `view=chase|driverhead|attach`, `drive=ai|none`.
  `seconds` counts from game start, including loading (about 30 s). The game log ends with a
  `Benchmark: result ...` line.
- The race is reached about 15–20 s after DevKit starts listening. Detect it by waiting for the race
  composite hash `0xC1BE3894` in a DevKit snapshot.
- Debug builds apply `<runtime>\renodx-dev\driveclub-override.ini` (`Key=value` lines, for example
  `ToneMapType=0`) whenever the file changes. This allows vanilla/RenoDX A/B captures without the
  overlay. Overrides are not saved.
- Snapshots are taken at host present boundaries, so the guest frame order in them is rotated. Find
  the composite by hash rather than by position from the end.
