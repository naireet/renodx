// The recomp's swap gamma pass (front buffer through the guest's PWL gamma ramp into the guest
// output). As vanilla, plus the guest output's alpha: 0 where the replaced composites marked
// their HDR-encoded scene (front buffer alpha 1/3), 1 elsewhere, which the HDR output pass then
// shows as SDR UI. Vanilla writes 1 everywhere, so frames without a HUD (race intros) lost the
// scene's encoding.

#include "./encoding.hlsli"
#include "./marker.hlsli"

struct SwapGammaConstants {
  uint2 size;
};

[[vk::push_constant]]
SwapGammaConstants constants;

[[vk::binding(0, 1)]]
Texture2D<float4> front_buffer;
[[vk::binding(0, 0)]]
Buffer<uint4> gamma_ramp;
[[vk::binding(0, 2)]]
[[vk::image_format("rgb10a2")]]
RWTexture2D<float4> guest_output;

[numthreads(16, 8, 1)]
void main(uint3 thread: SV_DispatchThreadID) {
  if (any(thread.xy >= constants.size)) return;
  float4 color = front_buffer.Load(int3(thread.xy, 0));
  bool encoded = IsFm4EncodedScene(color.a);
  // The ramp isn't linear in the darks, so encoded pixels go through it at their SDR code (the
  // encoding's 0..FM4_SCENE_CODE_WHITE range unscaled), then are scaled back; codes above SDR white
  // (the HDR extension) pass unchanged.
  float3 code_in = encoded ? min(color.rgb / FM4_SCENE_CODE_WHITE, 1.f) : color.rgb;
  uint3 code = uint3(code_in * 1023.f + 0.5f);
  uint4 red = gamma_ramp[(code.r >> 3u) * 3u];
  uint4 green = gamma_ramp[(code.g >> 3u) * 3u + 1u];
  uint4 blue = gamma_ramp[(code.b >> 3u) * 3u + 2u];
  float3 base = float3(red.x, green.x, blue.x);
  float3 slope = float3((code.r & 7u) * red.y, (code.g & 7u) * green.y, (code.b & 7u) * blue.y);
  float3 output = saturate((base + slope * 0.125f) * 1.5273704775609076023101806640625e-05f);
  if (encoded) {
    output = select(color.rgb <= FM4_SCENE_CODE_WHITE, output * FM4_SCENE_CODE_WHITE, color.rgb);
  }
  guest_output[thread.xy] = float4(output, encoded ? 0.f : 1.f);
}
