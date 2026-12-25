// Final scene composite variant without extra effects. Named by guest shader ID (see addon.cpp).

#include "./guest_push_constants.hlsli"
#include "./composite.hlsli"

[[vk::binding(0, 0)]]
StructuredBuffer<uint> post_constants;
[[vk::binding(1, 0)]]
Texture2D<float4> scene_texture;
[[vk::binding(2, 0)]]
Texture2D<float4> bloom_texture;
[[vk::binding(3, 0)]]
Texture3D<float4> lut_texture;
[[vk::binding(4, 0)]]
SamplerState scene_sampler;
[[vk::binding(5, 0)]]
SamplerState linear_sampler;

#include "./final_race.hlsli"
