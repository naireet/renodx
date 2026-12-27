#include "./shared.h"

[[vk::binding(0, 0)]]
Texture2D t0 : register(t0);
[[vk::binding(1, 0)]]
SamplerState s0 : register(s0);

// The replaced FXAA stage (fxaa_0x38ED1583.frag.vk.glsl) stores light above 1.0 in the window texture's alpha:
// rgb scaled to a maximum of 1, alpha the scale above 1 over 7. Its top-left block holds the marker alpha, so an image
// it did not write this frame (movies, loading screens, clears) decodes as plain SDR. The game's menus and HUD blend
// over rgb only; where they dim a highlight its maximum drops below 1 and the headroom fades with it, so a light fade
// dims the highlight gradually and opaque UI stays SDR.
static const float CARRIER_MARKER = 0.3125f;

float4 main(float4 vpos: SV_POSITION, float2 uv: TEXCOORD0)
    : SV_TARGET {
  float4 color = t0.Sample(s0, uv);
  bool carrier = abs(t0.Load(int3(1, 1, 0)).a - CARRIER_MARKER) < 0.002f && abs(color.a - CARRIER_MARKER) >= 0.002f;
  if (shader_injection.debug_mode == 2.f) return float4(renodx::draw::SwapChainPass(color.aaa, vpos.xy), 1.f);
  if (shader_injection.debug_mode == 3.f) return float4(renodx::draw::SwapChainPass(float3(carrier ? 1.f : 0.f, max(color.r, max(color.g, color.b)), 0.f), vpos.xy), 1.f);
  if (carrier) {
    float max_channel = max(color.r, max(color.g, color.b));
    color.rgb *= 1.f + saturate(color.a) * 7.f * smoothstep(0.6f, 1.f, max_channel);
  }
  color.rgb = renodx::draw::SwapChainPass(color.rgb, vpos.xy);
  return color;
}
