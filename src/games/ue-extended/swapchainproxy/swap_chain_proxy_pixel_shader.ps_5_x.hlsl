#define SWAP_CHAIN_INJECTION
#include "./swap_chain_encode.hlsli"

// Texture2D t0 : register(t0);
// SamplerState s0 : register(s0);
// float4 main(float4 vpos : SV_POSITION, float2 uv : TEXCOORD0)
//     : SV_TARGET {
//   return renodx::draw::SwapChainPass(t0.Sample(s0, uv));
// }

Texture2D t0 : register(t0);
SamplerState s0 : register(s0);
float4 main(float4 vpos: SV_POSITION, float2 uv: TEXCOORD0) : SV_TARGET {
  float4 color = t0.Sample(s0, uv);

  // Already encoded before frame generation (see frame_generation.hpp)
  [branch]
  if (swap_chain_preencoded != 0.f) return float4(color.rgb, 1.f);

  color = EncodeSwapChainOutput(color);
  color.a = 1.f;

  return color;
}