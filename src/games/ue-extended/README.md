# RenoDX: Unreal Engine Extended (naireet fork notes)

Imported from marat569/renodx@19146a1 (the source of the v0.2026.1005.2217 release). Fork-specific changes are listed below.

## Frame Generation Compatibility (Stellar Blade)

`[renodx] FrameGenerationCompatibility` (global, default on for Stellar Blade and its demo; HDR10 output and the SDR upgrade path only).

- Why: games with native Streamline sit above ReShade. With DLSS Frame Generation the game renders into Streamline-owned buffers and Streamline's present thread copies real and generated frames into the swapchain. The swap chain proxy normally PQ-encodes at ReShade's present, after DLSS-G has already interpolated the sRGB-encoded HDR (> 1.0) frame and clipped highlights in generated frames, so bright lights flicker between real and generated frames.
- What: `frame_generation.hpp` learns which buffers are copied into swapchain buffers and, on the game's own transition of those buffers to PRESENT, encodes their clones with `EncodeSwapChainOutput` (shared with the proxy shader). The proxy pass then passes through while pre-encoded frames keep arriving (falls back to the normal encode after 4 presents without one). Barriers issued by Streamline (including NGX over-the-air plugins such as `1B0_E658703.dll`) are ignored by caller module.
- Only transitions of a freshly rendered frame (old state `shader_resource`/`render_target`) on a direct command list are encoded. Others, such as `COPY_SOURCE -> PRESENT` after the photo-mode/quest selfie readback, would record an invalid clone barrier (`copy_source -> copy_source`) or a draw on a copy/compute list, which makes UE's `CommandList->Close()` fail with `E_INVALIDARG`; they are skipped and logged as `OnBarrier(skip unencodable ...)`.
- Engine.ini `[SystemSettings]`: `r.Streamline.TagSceneColorWithoutHUD=0` and `r.Streamline.TagUIColorAlpha=0`, so DLSS-G only sees the encoded final frame.
- The proxy-only flag lives after `ShaderInjectData` (`SwapChainInjectData`, `c9.x`) so game shader root signatures keep their size.

### Verification

1. Build `ue-extended` (`cmake --build --preset clang-x64-release --target ue-extended`) and replace `renodx-ue-extended.addon64`.
2. Run with DLSS Frame Generation on and the game's HDR off; bright point lights must not flicker.
3. `ReShade.log` logs up to 24 `RecordPresentationCopy`/`OnBarrier` lines and a `frame_generation::Summary` every 2000 presents. Expect `encodes > 0`, `preencoded presents` close to `presents`, and `copies to swapchain from uncloned: 0`.
4. Take a photo-mode picture or the quest selfie with Frame Generation on; the game must not crash, and `unencodable present barriers` stays near 0 in normal play.
