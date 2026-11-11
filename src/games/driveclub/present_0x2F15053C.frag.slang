// Recomp present pass (host post_process.frag): samples the guest display buffer and writes the
// swapchain-sized frame. Vanilla applies sRGB/TV-gamma encoding and the launcher's picture
// controls for SDR; with the upgraded float chain it passes linear through, as the recomp's own
// HDR mode does (power 1, contrast 1, brightness 0).

[[vk::binding(0, 0)]]
Sampler2D display_texture;

float4 main([[vk::location(0)]] float2 uv: TEXCOORD0) : SV_Target {
  float4 color = display_texture.Sample(uv);
  // The guest buffer was read through a BGRA view; the upgraded float view no longer swizzles.
  return float4(color.bgr, color.a);
}
