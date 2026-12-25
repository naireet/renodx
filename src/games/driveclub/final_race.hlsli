#ifndef SRC_GAMES_DRIVECLUB_FINAL_RACE_HLSLI_
#define SRC_GAMES_DRIVECLUB_FINAL_RACE_HLSLI_

// Body of the game's final scene composites, written into the sRGB display target before the UI. There are
// eight variants: every combination of HEAT_HAZE (distortion and far blur), MOTION_BLUR and OVERLAY (a layer
// with alpha). Which one runs depends on the event, weather, camera and time of day. All end with lens
// bloom, exposure and the 32^3 grading LUT. Ported from the recompiled guest shaders. Each variant's file
// declares its bindings and, with HEAT_HAZE, its constant buffer order (FRAME_OFFSET_SHIFT, POST_OFFSET_SHIFT).

static uint post_offset;
float Post(uint i) { return asfloat(post_constants[i + post_offset]); }
float4 Post4(uint i) { return float4(Post(i), Post(i + 1u), Post(i + 2u), Post(i + 3u)); }

#ifdef HEAT_HAZE
static uint view_offset;
static uint frame_offset;
float View(uint i) { return asfloat(view_constants[i + view_offset]); }
#endif

float4 main([[vk::location(0)]] float4 attr: TEXCOORD0, float4 frag_position: SV_Position) : SV_Target {
  float2 uv = attr.xy;

#ifndef HEAT_HAZE
  post_offset = (push_data.buf_offsets0.x & 0xFFu) >> 2u;
  float2 scene_uv = uv;
#else
  view_offset = (push_data.buf_offsets0.x & 0xFFu) >> 2u;
  frame_offset = ((push_data.buf_offsets0.x >> FRAME_OFFSET_SHIFT) & 0xFFu) >> 2u;
  post_offset = ((push_data.buf_offsets0.x >> POST_OFFSET_SHIFT) & 0xFFu) >> 2u;

  // Heat haze: a scrolling distortion texture mapped around the camera by view direction.
  float3 view_dir = float3(
      View(64u) * attr.z + View(68u) * attr.w + 0.5f * View(72u) + View(76u),
      View(65u) * attr.z + View(69u) * attr.w + 0.5f * View(73u) + View(77u),
      View(66u) * attr.z + View(70u) * attr.w + 0.5f * View(74u) + View(78u));
  view_dir *= rsqrt(dot(view_dir, view_dir));
  float abs_x = abs(view_dir.x);
  float octant;
  if (view_dir.z >= 0.f) {
    float r = (view_dir.z - abs_x) / (abs_x + view_dir.z);
    octant = r * (0.1963f * r * r - 0.9817f) + 0.785398185f;
  } else {
    float r = (abs_x + view_dir.z) / (abs_x - view_dir.z);
    octant = r * (0.1963f * r * r - 0.9817f) + 2.35619449f;
  }
  float azimuth = 1.27323949f * ((view_dir.x < 0.f) ? -octant : octant) + 4.f;
  float elevation = rsqrt(view_dir.z * view_dir.z + view_dir.x * view_dir.x) * view_dir.y;
  float scroll = asfloat(frame_constants[146u + frame_offset]);

  float4 haze_transform = Post4(156u);
  float2 haze_uv = float2(haze_transform.x * azimuth, haze_transform.x * elevation - haze_transform.y * scroll);
  float2 haze_bias = float2(haze_transform.w * elevation - Post(160u) * scroll, haze_transform.w * azimuth);

  float depth = 1.f / (View(118u) * depth_texture.SampleLevel(point_sampler, uv, 0).x + View(119u));
  float eye_scale = View(59u) * depth + View(63u);
  float y_range = eye_scale / View(53u);
  float y_min = y_range * (1.f + View(57u));
  float y_view = uv.y * (-y_range * (1.f - View(57u)) - y_min) + y_min;
  float x_range = eye_scale / View(48u);
  float x_min = -x_range * (1.f - View(56u));
  float x_view = uv.x * (x_range * (1.f + View(56u)) - x_min) + x_min;
  float3 position = float3(
      View(32u) * x_view + View(36u) * y_view + View(40u) * depth,
      View(33u) * x_view + View(37u) * y_view + View(41u) * depth,
      View(34u) * x_view + View(38u) * y_view + View(42u) * depth);
  float height = rsqrt(dot(position, position)) * position.y;
  float inv_height = 1.f / height;
  float fog = saturate(0.086f * (inv_height - exp2(0.0360673778f * depth * height) * inv_height));
  float haze_strength = Post(14u) * Post(161u) * (1.f - abs(height));

  float4 haze_noise = distortion_texture.Sample(distortion_sampler, haze_uv);
  float4 haze = distortion_texture.Sample(distortion_sampler, haze_transform.z * haze_noise.xy + haze_bias);
  float2 offset = haze.xy * haze_strength * fog;
  float2 scene_uv = saturate(offset + uv);
#endif

  float4 scene = scene_texture.SampleLevel(scene_sampler, scene_uv, 0);
  float3 color = scene.rgb;

#ifdef MOTION_BLUR
  // Motion blur along the per-pixel velocity, kept only where the blurred luma lands inside the
  // pixel's stored luma range.
  float4 velocity = velocity_texture.SampleLevel(point_sampler, scene_uv, 0);
  float2 motion = 8.f * velocity.xy;
  float motion_length_sq = dot(motion, motion);
  [branch]
  if (motion_length_sq >= 4.f) {
    float2 step_near = velocity.xy * float2(0.000694444578f, 0.00123456807f);
    float2 step_far = velocity.xy * float2(0.00208333344f, 0.00370370364f);
    float3 tap_near_pos = scene_texture.SampleLevel(linear_sampler, scene_uv + step_near, 0).rgb;
    float3 tap_near_neg = scene_texture.SampleLevel(linear_sampler, scene_uv - step_near, 0).rgb;
    float3 tap_far_neg = scene_texture.SampleLevel(linear_sampler, scene_uv - step_far, 0).rgb;
    float3 tap_far_pos = scene_texture.SampleLevel(linear_sampler, scene_uv + step_far, 0).rgb;

    float2 jitter = float2(Post(58u), Post(59u)) * rsqrt(motion_length_sq) * motion;
    float4 velocity_far = velocity_texture.SampleLevel(linear_sampler, scene_uv + jitter * 1.41419995f, 0);

    float3 near_sum = tap_near_pos + tap_near_neg;
    float3 blurred = 0.25f * (near_sum + tap_far_pos + tap_far_neg);
    float luma = dot(blurred, float3(0.299f, 0.587f, 0.114f));
    float in_range = float(luma >= 0.5f * velocity.z + 0.5f) - float(luma >= 0.5f * velocity.w + 0.5f);
    float3 motion_color = (blurred - 0.5f * near_sum) * in_range + 0.5f * near_sum;

    float2 velocity_delta = 8.f * velocity_far.xy - motion;
    float coherence = saturate(1.f - 0.00694444450f * dot(velocity_delta, velocity_delta));
    color = (motion_color - scene.rgb) * (2.f * coherence * coherence - 1.f) + scene.rgb;
  }
#endif

  float4 blur_transform = Post4(44u);
#ifdef HEAT_HAZE
  float far_blur = saturate(Post(162u) * length(offset));
  [branch]
  if (far_blur > 0.f) {
    float4 blur_bounds = Post4(164u);
    float2 blur_uv = min(blur_bounds.zw, max(blur_bounds.xy, blur_transform.zw * scene_uv + blur_transform.xy));
    color = lerp(color, far_blur_texture.SampleLevel(linear_sampler, blur_uv, 0).rgb, far_blur);
  }
#endif

#ifdef OVERLAY
  float4 overlay = overlay_texture.Sample(linear_sampler, scene_uv);
  color = lerp(color, overlay.rgb, overlay.w);
#endif

  float3 bloom = bloom_texture.SampleLevel(linear_sampler, blur_transform.zw * uv + blur_transform.xy, 0).rgb;
  bool vanilla = UseVanilla(frag_position);
  float3 untonemapped = Post(146u) * color + bloom * (vanilla ? 1.f : CUSTOM_BLOOM);
  color = ToneMapComposite(untonemapped, Post(0u), lut_texture, linear_sampler, vanilla);

  // The guest target is a BGRA surface viewed as RGBA: the game writes channels reversed.
#ifdef MOTION_BLUR
  return float4(color.bgr, 1.f);
#else
  return float4(color.bgr, scene.a);
#endif
}

#endif  // SRC_GAMES_DRIVECLUB_FINAL_RACE_HLSLI_
