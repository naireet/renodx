# RenoDX: The Legend of Zelda: Breath of the Wild

Supports Cemu (Wii U), Ryubing/Ryujinx (Switch) and the Savage Wind recomp (Switch 1.9.0, `savagewind.exe`).

## Savage Wind

- Turn off Savage Wind's own HDR (`hdr = off` in `savagewind.ini`). It only puts SDR in an HDR10 container.
- Keep Video > Colour neutral and don't use its LUTs. That grading runs on the scene before the tonemap and clips it at 1.0.
- Add the launch option `SAVAGEWIND_VK_NO_GPL` (start screen > Launch options, or a `SAVAGEWIND_VK_NO_GPL=1` line in
  `launch-flags.txt` next to `savagewind.exe`). With pipeline libraries on, ReShade can't see the game's shaders and
  nothing is replaced.
- Savage Wind keeps F12 (its console) for itself. Bind ReShade's screenshot key to something else, such as F10.

### Recommended look

Options > Recommended applies these values. It doesn't change peak, game or UI nits, or gamma correction.

| Setting | Value |
|---|---|
| Contrast | 44 |
| Shadows | 56 |
| Highlights | 46 |
| Exposure, Saturation, Highlight Saturation | 1, 50, 50 |
| SDR Blowout, Hue Shift, SDR Blend Factor | 65, 70, 18 |
| Flare, Vanilla Saturation, Bloom | 0, 100, 100 |

### Recapturing shaders after a Savage Wind update

Savage Wind translates the game's shaders itself, so an update can change their hashes. If the picture goes flat or
washed out after an update, check `ReShade.log` for `replacing 0x0144a67a`. If that line is missing, load DevKit
(`renodx-devkit.addon64`) with `SAVAGEWIND_VK_NO_GPL` set, snapshot a frame in the open world, and find:

- **Tonemap.** Reads the r11g11b10 scene and the 320x180 bloom and writes the 3840x2160 r10g10b10a2 target
  (`savagewind-tonemap_0x0144A67A.frag.slang`).
- **Final copy.** Copies that target (with the HUD) into the 8-bit sRGB game image that the present samples. Its
  vertex shader hash goes in the shader-hotswap target in `addon.cpp` (currently `0x27EB40BF`).
