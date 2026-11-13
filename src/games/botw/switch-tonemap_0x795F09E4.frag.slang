#version 450
#include "./switch_tonemap.slang"

layout(set = 0, binding = 22, std140) uniform fp_c3 {
  vec4 uf_remappedPS[4096];
}
_409;

layout(set = 2, binding = 128) uniform sampler2D textureUnitPS0;
layout(set = 2, binding = 129) uniform sampler2D textureUnitPS1;

layout(location = 0) in float4 passParameterSem0;
layout(location = 0) out float4 passPixelColor0;

void main() {
  float2 uv = passParameterSem0.xy;
  float alpha = passParameterSem0.w;
  float3 glow = texture(textureUnitPS0, uv).xyz;
  float3 raw = texture(textureUnitPS1, uv).xyz;
  float3 untonemapped = glow + raw;

  float3 output = ApplySwitchToneMap(untonemapped, _409.uf_remappedPS[0].x, _409.uf_remappedPS[0].y);

  passPixelColor0 = float4(renodx::draw::RenderIntermediatePass(output), alpha);
}