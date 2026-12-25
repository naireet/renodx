// The recomp's swap gamma pass (front buffer through the guest's PWL gamma ramp into the guest
// output). As vanilla, except that where the replaced composites marked their encoded scene (front
// buffer alpha 1/3) codes above the encoding's knee pass the ramp unchanged and the guest output's
// alpha (the UI mask) is 0. Elsewhere it is 1, as vanilla writes everywhere, which the HDR output pass
// shows as SDR UI.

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
  uint3 code = uint3(color.rgb * 1023.f + 0.5f);
  uint4 red = gamma_ramp[(code.r >> 3u) * 3u];
  uint4 green = gamma_ramp[(code.g >> 3u) * 3u + 1u];
  uint4 blue = gamma_ramp[(code.b >> 3u) * 3u + 2u];
  float3 base = float3(red.x, green.x, blue.x);
  float3 slope = float3((code.r & 7u) * red.y, (code.g & 7u) * green.y, (code.b & 7u) * blue.y);
  float3 output = saturate((base + slope * 0.125f) * 1.5273704775609076023101806640625e-05f);
  bool encoded = IsFm4EncodedScene(color.a);
  if (encoded) {
    output = lerp(output, color.rgb, saturate((color.rgb - (FM4_CODE_KNEE - 0.1f)) / 0.1f));
  }
  guest_output[thread.xy] = float4(output, encoded ? 0.f : 1.f);
}