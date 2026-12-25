// Final scene composite variant with motion blur and overlay. Named by guest shader ID (see addon.cpp).

#define MOTION_BLUR
#define OVERLAY

#include "./guest_push_constants.hlsli"
#include "./composite.hlsli"

[[vk::binding(0, 0)]]
StructuredBuffer<uint> post_constants;
[[vk::binding(1, 0)]]
Texture2D<float4> velocity_texture;
[[vk::binding(2, 0)]]
Texture2D<float4> scene_texture;
[[vk::binding(3, 0)]]
Texture2D<float4> overlay_texture;
[[vk::binding(4, 0)]]
Texture2D<float4> bloom_texture;
[[vk::binding(5, 0)]]
Texture3D<float4> lut_texture;
[[vk::binding(6, 0)]]
SamplerState point_sampler;
[[vk::binding(7, 0)]]
SamplerState linear_sampler;
#define scene_sampler point_sampler

#include "./final_race.hlsli"
