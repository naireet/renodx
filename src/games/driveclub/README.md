# RenoDX: DRIVECLUB (PC recomp)

Experimental HDR mod for the [driveclub-recomp](https://github.com/OverkillLabs3/driveclub-recomp)
0.5.1 (Vulkan, `runtime\DriveClubGame.exe`). Recomp 0.4.x needs the previous add-on: 0.5.0 renamed the
recomp's environment variables and DLSS interface and changed its shaders.

## How it works

- The game renders its scene in linear HDR (`R11G11B10F`, render resolution). In 0.4.2 a copy pass
  clamped it to [0, 1] before DLSS and the final composite. That pass hasn't been seen in 0.5.1, but its
  replacement is still included and keeps the clamp only with Tone Mapper set to Vanilla.
- The game's final composite adds bloom and exposure and applies a 32³ LUT that also acts as its
  tonemapper. It writes linear light into the sRGB display buffer, and then the UI is drawn on top.
  It has eight variants, every combination of heat haze, motion blur and an overlay. Which one runs
  changes with the event, weather and time of day, so all are replaced (`final_race.hlsli`,
  `composite.hlsli`). A variant that isn't replaced shows the plain SDR picture. Everything the
  original could show (0 to 1) goes through the LUT unchanged. Brighter pixels enter it scaled to its
  edge by one gain, which is undone afterwards, with half of the original's drift towards white. The
  result rolls off to the peak brightness setting from paper white up. The display buffer and the recomp's presenter frame are upgraded to `RGBA16F`.
- The recomp's present pass (`0x2F15053C`) passes linear light through. Its HDR output pass
  (`0xB0DFAA64`, `hdr_output.frag`, which normally inverse-tonemaps the SDR frame) is replaced with a
  fixed 2.2 gamma correction, the recomp's own paper white scale and a Rec.2020 PQ encode. The
  swapchain is the recomp's own HDR10 swapchain; RenoDX does not modify it.
- Host passes get no RenoDX constant injection (push-descriptor layouts). The add-on therefore reads
  the recomp's paper white (`data\user\hdr.ini`, `paper=`) at start, and the composite scales
  against it. That way scene white lands at Game Brightness, and the HUD stays at the recomp's
  paper white.
- The recomp creates DLSS in SDR mode for scaled presets even though its input is the linear HDR
  scene, which clips highlights. The mod hooks `DcDlssGetApi()->CreateFeature` in
  `driveclub_dlss.dll` and sets `hdr = 1` (DLSS `IsHDR` with auto exposure). The game log then shows
  `DLSS ... HDR input`.
- DLSS Frame Generation (launcher, Frame generation) takes the presenter's frames after the UI is drawn
  and before the HDR output pass. DLSS-G needs finished HDR10 there, so with `DC_FRAME_GEN=dlss` at start
  the mod encodes PQ in the present pass (`present_encoded`), and the output pass (`output_encoded`) only
  rescales to paper white. It also upgrades the generated image to 16-bit and sets
  `DLSSG.ColorBuffersHDR`. With Frame Generation off, the original passes run unchanged.
  - Tested at 2x: generated and real frames reach the same brightness at peak 600 and 2300 (within 1.2%).
  - Use 2x with a frame cap of 60 (60 to 120). Uncapped 2x sends its frames out in uneven pairs.
  - Turn it on in the launcher, not in the in-game menu. With it on, the recomp's own overlay is
    expected to show at peak brightness (not tested).
  - 3x and 4x are not tested. FSR 3.1 Frame Generation and the MFG Unlocker modes (Streamline) are not
    handled.

The recomp's own passes are matched by the CRC32 of their SPIR-V, which a recomp update can change. Find
them offline by scanning `DriveClubGame.exe` for the embedded module. The game's shaders are matched by
the guest shader ID instead, an `OpString` in the translated SPIR-V that stays the same across recomp
versions, and their files are named by it. Their inputs can still change: 0.5.0 dropped per-vertex
barycentrics, and 0.5.1 grew the push constant range from 128 to 144 bytes
(`guest_push_constants.hlsli`).

| Final composite | Guest ID | Seen running in 0.5.1 |
|---|---|---|
| No extra effects | `0xEB15E997` | no |
| Overlay | `0x8DA23E5F` | yes |
| Motion blur | `0x897E7F5F` | no |
| Motion blur, overlay | `0xCF007151` | no |
| Heat haze | `0x5F715FAE` | yes |
| Heat haze, overlay | `0x4C3EF398` | yes |
| Heat haze, motion blur | `0x3A2D0397` | no |
| Heat haze, motion blur, overlay | `0x4443BE6B` | no |

The five unseen ones are ported from the 0.4.2 shaders. `ReShade.log` lists each replaced variant as
`driveclub: replacing guest shader <ID>`. To find the passes from scratch, use DevKit:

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
- **Tone Mapper: PsychoV-37** is an experimental alternative to the default RenoDRT look. Both use the game's LUT
  grade, the same sliders and the same peak, and match at mid-grey and below. Only the roll-off and the colour of bright
  light differ: strong colours turn paler as they approach the peak, and they may use BT.2020. The model is
  PsychoV test37 by Carlos Lopez (MIT), copied into `psychov/` from `mqhaji/renodx` b2844a69. Checked offline
  only, not in the game yet:

  | Grey input (1 = paper white 200) | RenoDRT, peak 600 | PsychoV, peak 600 | RenoDRT, peak 2300 | PsychoV, peak 2300 |
  |---|---|---|---|---|
  | 0.18 | 36.5 nits | 36.5 nits | 36.5 nits | 36.5 nits |
  | 1 | 200 nits | 192 nits | 200 nits | 200 nits |
  | 4 | 527 nits | 479 nits | 736 nits | 721 nits |
  | 16 | 596 nits | 590 nits | 1852 nits | 1806 nits |
- **Temperature** and **Tint** (Color Grading, 50 = the game's own D65 white) warm/cool and magenta/green the picture
  with a Bradford white-balance shift. Not in the original game; ignored with Tone Mapper set to Vanilla.
- **Menu Bloom** (Effects, 50 = the original game) sets the bloom of the 3D scene behind the menus, such as the
  car select, in place of **Bloom**. Lower removes the haze around bright cars there. Races keep **Bloom**. The
  mod tells the two apart by the loaded track in game memory (game version 1.28, as the recomp's Discord status
  does): `ReShade.log` shows `driveclub: track "canada_landscape_gui", Menu Bloom`. If it can't read the track, it
  uses **Bloom**. The car select fades to its own bloom while it changes cars, so a low value should darken that
  moment. Not tested in the game yet.
- **Highlight Boost** (off by default) is not in the original game: it lifts near-white areas into
  HDR range.

- `CompareRows=1` in `[renodx-preset1]` (not in the menu) draws every other row as the original game, so
  one screenshot holds both pictures of the same frame. Both rows get the same bloom texture. With DLSS upscaling
  that is the original's, because the game makes its bloom before the recomp runs DLSS. With DLAA, DLSS comes first,
  so the mod's HDR input could change the bloom in both rows.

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

Measured on 0.5.1 with `CompareRows=1` (Chile circuit, 18:00, sun in view, 200-nit paper white; original and
mod in the same frame, HUD excluded except for the maximum):

| | Original | Mod, peak 600 | Mod, peak 2300 |
|---|---|---|---|
| Median | 6.2–7.0 nits | 7.0 nits | 6.3 nits |
| p99 | 194 nits | 431 nits | 653 nits |
| Maximum channel | 201 nits | 601 nits | 2293 nits |
| Pixels within 2 % of peak | - | 0.05 % | 0.01 % |

## Automation

The recomp has a native benchmark hook that drives an AI race with no input and exits when done
(`src/runtime_benchmark.c`):

```powershell
$env:DC_BENCHMARK = 'track=canada_road_circuit_02_n,car=fe_458,tod=12,weather=Clear,seconds=600,timeout=420'
& 'D:\Recomps\DriveClub-Recomp\Launch-DriveClub-RenoDX.cmd' --play
```

- `--play` skips the launcher window. `tod=<hour>` (22 for night), `weather=Clear|Cloudy|Overcast|Stormy`,
  `rain=Light|Mid|Heavy`, `mode=TimeTrial|Race`, `view=chase|driverhead|attach`, `drive=ai|none`.
  `seconds` counts from game start, including loading (about 30 s). The game log ends with a
  `Benchmark: result ...` line.
- The race is reached about 15–20 s after start. Detect it by the game log's `Benchmark: racing at` line.
- Debug builds apply `<runtime>\renodx-dev\driveclub-override.ini` (`Key=value` lines, for example
  `ToneMapType=0`) whenever the file changes. This allows vanilla/RenoDX A/B captures without the
  overlay. Overrides are not saved.
- Snapshots are taken at host present boundaries, so the guest frame order in them is rotated. Find
  the composite by hash rather than by position from the end.
