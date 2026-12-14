#include "./swap_chain_encode.hlsli"

// Encodes the backbuffer clone in place (via a scratch copy) before Streamline frame generation reads it.
Texture2D t0 : register(t0);
float4 main(float4 vpos: SV_POSITION, float2 uv: TEXCOORD0) : SV_TARGET {
  float4 color = t0.Load(int3(vpos.xy, 0));
  return float4(EncodeSwapChainOutput(color).rgb, color.a);
}