#version 450
#include "./switch_tonemap.slang"

// Savage Wind's translation of BotW's Switch tonemap (switch-tonemap_0x795F09E4 under Ryubing).
layout(set = 1, binding = 1, std140) uniform luma_weights_buffer {
  uvec4 data[16];
}
luma_weights;

layout(set = 1, binding = 3, std140) uniform saturation_grade_buffer {
  uvec4 data[16];
}
saturation_grade;

// Savage Wind's own colour pass appended to the shader: mix(c, a * pow(luma, b.w) + b * luma, a.w).
layout(set = 1, binding = 19, std140) uniform savagewind_colour_buffer {
  vec4 data[2];
}
savagewind_colour;

layout(set = 1, binding = 32) uniform sampler2D scene_texture;
layout(set = 1, binding = 33) uniform sampler2D bloom_texture;

layout(location = 0) in vec4 texcoord;
layout(location = 0) out vec4 output_color;

void main() {
  float2 uv = texcoord.xy;
  float3 scene = min(texture(scene_texture, uv).rgb, 10000.f);
  float3 bloom = texture(bloom_texture, uv).rgb * CUSTOM_BLOOM;
  float3 untonemapped = scene + bloom;

  float3 output = ApplySwitchToneMap(
      untonemapped,
      uintBitsToFloat(saturation_grade.data[0].x),
      uintBitsToFloat(saturation_grade.data[0].y));

  if (savagewind_colour.data[0].w > 0.f) {
    float luma = max(0.f, dot(output, float3(0.299f, 0.587f, 0.114f)));
    float3 coloured = savagewind_colour.data[0].xyz * pow(luma, savagewind_colour.data[1].w) + savagewind_colour.data[1].xyz * luma;
    output = lerp(output, coloured, savagewind_colour.data[0].w);
  }

  output_color = float4(renodx::draw::RenderIntermediatePass(output), 0.f);
}
