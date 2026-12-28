// The recomp's HDR HUD mask pass: what of the frame is HUD, from how it differs from the snapshot taken before
// the HUD was drawn, written to the guest output's alpha (0 scene, 1 SDR graphics). That alpha has 2 bits, so the
// vanilla pass marks any change as HUD. An element fading in over a sky then flips it from the decoded highlights
// to their codes shown as SDR, several times darker. Here a pixel with some HUD on it stays part of the scene and
// is written as a blend of the two.
//
// The swap gamma pass before this one leaves 1 in the alpha on frames that don't show an encoded scene (movies,
// pictures, 2D screens). All of those is graphics.

#include "./encoding.hlsli"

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

// The code as an SDR display shows it, as in the HDR output pass: display = linear^1.1 = code^2.2.
static const float kDisplayGammaRatio = 1.1f;
// Half an 8-bit step is 0.002. The vanilla pass takes changes above 0.006 as HUD.
static const float kNoChange = 0.002f;
static const float kVanillaChange = 0.006f;
// Changes from here on are HUD that hides the scene, whatever its colour.
static const float kFullChange = 0.2f;

// The snapshot and the front buffer may not share the channel order.
float3 Sorted(float3 color) {
  float low = min(color.r, min(color.g, color.b));
  float high = max(color.r, max(color.g, color.b));
  return float3(low, color.r + color.g + color.b - low - high, high);
}

// How much brighter the encoded code is than the same code shown as SDR.
float HighlightGain(float3 sorted_code) {
  if (sorted_code.z <= FH1_CODE_KNEE) return 1.f;
  return dot(pow(DecodeFh1Scene(sorted_code), kDisplayGammaRatio), 1.f) / dot(pow(sorted_code, 2.2f), 1.f);
}

[numthreads(16, 8, 1)]
void main(uint3 thread: SV_DispatchThreadID) {
  if (any(thread.xy >= constants.size)) return;
  float4 color = guest_output[thread.xy];
  if (color.a > 0.5f) return;

  float3 after = Sorted(frame.Load(int3(thread.xy, 0)).rgb);
  float3 before = Sorted(scene.Load(int3(thread.xy, 0)).rgb);
  float3 difference = abs(after - before);
  float change = max(difference.x, max(difference.y, difference.z));
  if (change <= kNoChange) return;

  // Where both codes mean the same light, the vanilla mask is right.
  if (max(after.z, before.z) <= FH1_CODE_KNEE) {
    if (change > kVanillaChange) guest_output[thread.xy] = float4(color.rgb, 1.f);
    return;
  }

  // The least opacity that gets from the one colour to the other. Opaque grey needs less than it has, so the size of
  // the change counts as well.
  float3 least = difference / max(select(after > before, 1.f - before, before), 0.001f);
  float opacity = saturate(max(least.x, max(least.y, least.z))) * smoothstep(kNoChange, 0.01f, change);
  opacity = max(opacity, smoothstep(kNoChange, kFullChange, change));
  if (opacity > 0.999f) {
    guest_output[thread.xy] = float4(color.rgb, 1.f);
    return;
  }
  float3 with_scene_light = pow(DecodeFh1Scene(color.rgb), kDisplayGammaRatio) * (HighlightGain(before) / HighlightGain(after));
  float3 blended = lerp(with_scene_light, pow(color.rgb, 2.2f), opacity);
  guest_output[thread.xy] = float4(EncodeFh1Scene(pow(blended, 1.f / kDisplayGammaRatio)), 0.f);
}