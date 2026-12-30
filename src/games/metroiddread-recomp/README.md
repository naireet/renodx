# Metroid Dread (SwitchRecomp)

For Metroid Dread Recomp 0.8.0 with its Native Vulkan renderer and its own HDR switched on. The recomp already makes real
HDR from the game's scene light, but its highlight curve sends ordinary lights (visor, suit, arm cannon) almost straight to
the peak, where they go flat. This add-on replaces that roll-off and nothing else.

Unchanged: everything below the knee (100 nits at 200 nits paper white), the hue and paleness of bright colours, the HUD, the
camera effects, and the peak and paper white, which stay the recomp's own (`hdr_peak`, `hdr_paper_white`).

| Setting | Meaning |
|---|---|
| Highlight Roll-off | Game = the recomp's own curve, RenoDX = the new one (default) |
| Highlight Brightness | 50 = neutral. Higher sends lights to the peak sooner, lower keeps them calmer |

## Build and check

- Target: `metroiddread-recomp`, giving `renodx-metroiddread-recomp.addon64`. Copy it next to `Metroid Dread.exe`; delete it to undo.
- `ReShade.log` must show the add-on registered and `metroiddread-recomp: drawing the normal tone map` once a 3D scene is up.
  The camera-effects line appears in scenes that use that pass.

## Shaders

| Hash | Pass |
|---|---|
| `0x0D30FBBF` | normal tone map (`tonemap_hdr_spv.h`) |
| `0x6507B900` | camera-effects tone map (`tonemap_fx_spv.h`, the same source with `SWR_TM_FX`) |

The hashes are the CRC32 of the SPIR-V words in those headers of the recomp's tag. After a recomp update, compute them again and
compare `tonemap_hdr.frag` with `tonemap.glsli`. `tonemap.glsli` is the recomp's GPL-3.0-or-later source with the changes
marked `RenoDX`.
