// Final scene composite variant with heat haze, motion blur and overlay. Named by guest shader ID (see addon.cpp).

#define HEAT_HAZE
#define MOTION_BLUR
#define OVERLAY

#include "./guest_push_constants.hlsli"
#include "./composite.hlsli"

[[vk::binding(0, 0)]]
StructuredBuffer<uint> view_constants;
[[vk::binding(1, 0)]]
StructuredBuffer<uint> frame_constants;
[[vk::binding(2, 0)]]
StructuredBuffer<uint> post_constants;
[[vk::binding(3, 0)]]
Texture2D<float4> depth_texture;
[[vk::binding(4, 0)]]
Texture2D<float4> distortion_texture;
[[vk::binding(5, 0)]]
Texture2D<float4> velocity_texture;
[[vk::binding(6, 0)]]
Texture2D<float4> scene_texture;
[[vk::binding(7, 0)]]
Texture2D<float4> far_blur_texture;
[[vk::binding(8, 0)]]
Texture2D<float4> overlay_texture;
[[vk::binding(9, 0)]]
Texture2D<float4> bloom_texture;
[[vk::binding(10, 0)]]
Texture3D<float4> lut_texture;
[[vk::binding(11, 0)]]
SamplerState point_sampler;
[[vk::binding(12, 0)]]
SamplerState distortion_sampler;
[[vk::binding(13, 0)]]
SamplerState linear_sampler;
#define scene_sampler point_sampler

#define FRAME_OFFSET_SHIFT 8u
#define POST_OFFSET_SHIFT  16u

#include "./final_race.hlsli"
