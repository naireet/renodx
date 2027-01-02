# Killzone 2 (K2XPC) - RenoDX HDR

Status: **release candidate draft**. HDR10 output with RenoDRT tone mapping of the game's own over-white
brightness. Built against **K2XPC 1.1.0** (dodoflump/K2XPC).

## Requirements
- K2XPC **1.1.0**. The replaced shaders are keyed on hashes of K2XPC's own SPIR-V: a K2XPC update can change
  them (see "Recapturing hashes").
- ReShade with add-on support. A `ReShade.ini` next to `K2XPC.exe` is enough for the Vulkan layer to load.
- Windows HDR on. Game settings:
  - PC SETTINGS > DISPLAY MODE: BORDERLESS or FULLSCREEN;
  - POST PROCESSING > RESOLUTION: above ORIGINAL (the HDR source is K2XPC's full-size post pass);
  - PC SETTINGS > SATURATION: 100 (otherwise K2XPC draws the frame to the screen through its own pass).
- Add-on Output Mode: HDR (default) or SDR. SDR leaves the game untouched; it applies at the next start.

## How it works
- The engine keeps "how far above white" per pixel in the alpha of its 8-bit front buffer: brightness is
  rgb x (1 + a x 15.9375), which its bloom, motion blur and depth of field use. The SDR picture ignores it.
- `post_hd_0x1ED1E6D0.comp.vk.glsl`: K2XPC's post compute module (every op). FINAL now blends the front buffer in
  itself and writes that factor into alpha. INTEGRATE and ADD keep the bloom above white in their two glow images;
  every vanilla reader still sees it as 8 bits held it, and FINAL adds the rest to the factor, so the sun and lamps
  rise from halo to core. The add-on upgrades FINAL's image and the two glow images to RGBA16F by recognising the
  order post_hd makes its image set in, at any POST EFFECTS RESOLUTION and screen shape, and again after a change
  in game (ReShade.log: "post effects at WxH, glow and FINAL images to RGBA16F").
- `compose_0x9D4CF431.frag.slang`: the engine's last draw before the HUD (K2XPC program CE1376EE86C36C11). It
  adds lens reflections and grain as vanilla, decodes the over-white factor, tone maps (RenoDRT or PsychoV) and writes
  the whole frame. The front buffer is upgraded to RGBA16F only where this draw renders (shader-keyed hotswap),
  because the G-buffer shares its format and size.
- The HUD blends over it in the same gamma intermediate; RenoDX's proxy encodes HDR10 at present.
- Tone Mapper "Vanilla" gives the SDR picture (at UI brightness) for A/B.
- Tone Mapper "PsychoV-37" (option, RenoDRT stays the default; switches live): the same brightness as RenoDRT up to mid-grey, then
  PsychoV's own curve and colour, so very bright coloured lights turn paler. Same peak, game brightness and sliders; Highlight
  Saturation and Blowout are greyed out because it handles highlight colour itself. `psychov/` holds ShortFuse's experimental
  test37 (MIT), copied from mqhaji/renodx b2844a69 because it isn't in the shared shader library yet.

## Recommended look
Defaults are the recommended look (Recommended button restores them). "Highlights Above White" scales how much
of the game's over-white brightness reaches the picture (0 = PS3 SDR highlights).
"Depth of Field" (Effects, live) shrinks the game's depth of field blur discs (the weapon when aiming, distant and
cut-scene blur alike; one depth ramp per frame, whose near/far direction couldn't be proven): 100 = the game's own,
50 = a quarter of the disc size, 0 = sharp. It works where K2XPC runs its post effects on images (POST EFFECTS
RESOLUTION above ORIGINAL); the post compute module gets it as one more push constant after K2XPC's 48 bytes.

## Known issues
- When K2XPC runs its post effects the other way (POST RESOLUTION ORIGINAL, or an unrecognised effect graph) the
  picture stays SDR.
- Large out-of-focus discs (strong depth of field) keep the vanilla (SDR) brightness: K2XPC makes them in 8 bits.
  Motion blur and small discs carry the overbright of their samples.
- MSAA OFF: the picture stays SDR (ReShade.log says so), also after switching to OFF in game. With one sample the
  front buffer can't be told from the G-buffer and the packed depth at creation, and upgrading those broke them
  (see-through objects). K2XPC's docs: OFF isn't faster than ORIGINAL.

## Recapturing hashes after a K2XPC update
1. `KZ_SPV_DUMP=<dir>` writes every engine pipeline's SPIR-V as `<K2XPC hash>.frag.spv`. The RenoDX hash is the
   CRC32 of the file. The compose is K2XPC program `CE1376EE86C36C11`.
2. The post compute module is K2XPC host code: the DevKit lists it as the compute shader of the ~30 dispatches
   just before the compose. Re-copy `runtime/src/gpu/glsl/post_hd.comp` and re-apply the RenoDX changes (marked).
3. If `post_hd.cpp`'s `images()` changes the order it makes its images in, update `OnCreatePostImage` in
   `addon.cpp`; ReShade.log then shows "not recognised" or no "post effects at" line.

## Automation
- Run a staged copy (`K2XPC.exe <Update>\USRDIR\EBOOT.elf <userdata copy>`) with `KZ_DISC`, `KZ_PROGRAMS`,
  `KZ_GPU_CACHE`, `KZ_BUGS`, `KZ_KBM_LIVE=<file>`, `KZ_NO_UPDATE=1`, `KZ_MUTE=1`; redirect stderr to a file
  (K2XPC otherwise logs to `<install>\userdata\k2xpc.log`, which it holds exclusively).
- Intro: point `KZ_DISC` at a symlinked copy of `PS3_GAME` whose `USRDIR\MOVIES\GameIntro_PS3.avi` is
  `Dummy_PS3.avi`.
- Route: wait for `movie: the game lets the film be skipped now`, then Esc, Enter (SKIP), Enter x2 (title, main
  menu > CAMPAIGN > CONTINUE), Enter through scenes. In gameplay the log shows about 1,300+ draws per flip.
- F9 posted to the window writes a picture, every colour surface and a two-frame capture to `KZ_BUGS`.
