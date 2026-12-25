// The recomp's HDR HUD mask pass, replaced only on frames without an HDR-encoded scene (movies, 2D
// screens): everything is UI, so its SDR whites aren't decoded as highlights.

struct HdrHudMaskConstants {
  uint2 size;
};

[[vk::push_constant]]
HdrHudMaskConstants constants;

[[vk::binding(2, 0)]]
[[vk::image_format("rgb10a2")]]
RWTexture2D<float4> guest_output;

[numthreads(16, 8, 1)]
void main(uint3 thread: SV_DispatchThreadID) {
  if (any(thread.xy >= constants.size)) return;
  guest_output[thread.xy] = float4(guest_output[thread.xy].rgb, 1.f);
}
