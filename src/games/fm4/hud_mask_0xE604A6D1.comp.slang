// The recomp's HDR HUD mask (ShiftGlue graphics/shaders/hdr_hud_mask.cs.glsl), run on the guest
// output and on the HUD-less image for the upscaler: alpha 1 where the frame differs from the
// snapshot taken before the HUD. As vanilla, and also 1 where the snapshot is not the replaced
// composites' HDR-encoded scene, so an unreplaced composite is shown as SDR (and kept out of the
// upscaler's history, as the HUD is) instead of being decoded as HDR.

#include "./marker.hlsli"

struct HdrHudMaskConstants {
  uint2 size;
};

[[vk::push_constant]]
HdrHudMaskConstants constants;

[[vk::binding(0, 0)]]
Texture2D<float4> frame;
[[vk::binding(1, 0)]]
Texture2D<float4> scene;
[[vk::binding(2, 0)]]
[[vk::image_format("rgb10a2")]]
RWTexture2D<float4> guest_output;

float3 Sorted(float3 v) {
  float low = min(v.r, min(v.g, v.b));
  float high = max(v.r, max(v.g, v.b));
  return float3(low, v.r + v.g + v.b - low - high, high);
}

bool Changed(int2 pixel) {
  pixel = clamp(pixel, int2(0, 0), int2(constants.size) - 1);
  float3 difference = abs(Sorted(frame.Load(int3(pixel, 0)).rgb) - Sorted(scene.Load(int3(pixel, 0)).rgb));
  return max(difference.x, max(difference.y, difference.z)) > 0.006f;
}

[numthreads(16, 8, 1)]
void main(uint3 thread: SV_DispatchThreadID) {
  if (any(thread.xy >= constants.size)) return;
  int2 pixel = int2(thread.xy);
  bool hud = !IsFm4EncodedScene(scene.Load(int3(pixel, 0)).a);
  for (int y = -1; y <= 1 && !hud; ++y) {
    for (int x = -1; x <= 1 && !hud; ++x) {
      hud = Changed(pixel + int2(x, y));
    }
  }
  float4 color = guest_output[pixel];
  color.a = hud ? 1.f : 0.f;
  guest_output[pixel] = color;
}
