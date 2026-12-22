# Killzone 2 (K2XPC) - RenoDX HDR

Status: **draft (prep)**. The add-on loads, swaps K2XPC's 8-bit SDR swap chain for HDR10 through RenoDX's
proxy, and shows the vanilla picture at UI brightness. Scene tone mapping (replaced RSX programs and the
front-buffer upgrade) is added after the first capture: see "Open work".

## Requirements
- K2XPC **1.0.6** (dodoflump/K2XPC). Shader hashes are CRC32s of K2XPC's own runtime RSX-to-SPIR-V
  translation: a K2XPC update can change them (see "Recapturing hashes").
- ReShade with add-on support, Vulkan layer registered for `K2XPC.exe` (`C:\ProgramData\ReShade\ReShadeApps.ini`).
- Windows HDR on. Game DISPLAY MODE: BORDERLESS or FULLSCREEN.
- Output Mode (add-on Options): HDR (default) or SDR. SDR leaves the game untouched. A Vulkan swap chain
  cannot change colour space while running, so the change applies at the next start.

## How K2XPC draws a frame (from its source, `runtime/src/gpu`)
- The engine's RSX programs are translated to SPIR-V at run time (`shader_fp.cpp`). Every engine pipeline
  shares one layout: set 0 binding 2 = fragment constants (two vec4 of state, then `fc[]`), set 1 binding n =
  texture unit n, a 64-byte fragment push constant range (RenoDX injection goes after it, at offset 64).
- Deferred renderer with 8-bit A8R8G8B8 targets (`B8G8R8A8_UNORM` images). Post effects (motion blur, depth of
  field, bloom, lens reflections, grain weight) are K2XPC compute shaders over a mirror of guest memory and
  come back as `B8G8R8A8_UNORM` textures; their alpha means "how far above white" (brightness =
  rgb * (1 + a / 16), a in 0..255).
- The engine's last draws: colour grading by distance (program `FED13F696298E5AD`, off when COLOR GRADING is
  off), the compose of the post result over the frame (candidate `CE1376EE86C36C11`: post result + lens
  reflections x tint + grain), vignette, HUD.
- Flip: the front buffer surface is blitted (`vkCmdBlitImage`) into a `B8G8R8A8_UNORM` / sRGB swap chain,
  then K2XPC's overlay pass (FPS counter, trophies) draws into it.

## Recommended look
To be tuned in the look loop.

## Recapturing hashes after a K2XPC update
1. Run with `KZ_SPV_DUMP=<dir>`: every pipeline's shaders are written as `<K2XPC hash>.frag.spv`. The RenoDX
   hash of a file is the CRC32 of its bytes.
2. Press F9 in gameplay (with `KZ_BUGS=<dir>`): a two-frame capture (`.kzc`) and every colour surface. K2XPC's
   `tools/rsxdraws.py <file.kzc> 1` lists the frame's draws with targets, blend state and fragment program.
3. Map each K2XPC program hash to its microcode in `game\shaders\programs.bin`.

## Automation
To be filled in after the first launch.

## Open work
- Replace the compose and the pass that writes the full-resolution frame, upgrade the front buffer, tone map.
