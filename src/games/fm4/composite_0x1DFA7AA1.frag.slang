// The game's final scene composite (FM4 races, replays, showroom), recompiled for the ShiftGlue
// Xenia-style renderer: scene and bloom (both gamma 2.0 coded) are exposed and tone mapped by the
// Hable/Uncharted 2 curve, graded by a 3D LUT and a colour matrix, then written as gamma 2.0 into
// the 2_10_10_10 front surface the HUD is drawn over. Interface mirrored from the translated guest
// shader (descriptor sets 1 and 3, interpolators 0 and 1); the guest's signed and biased texture
// variants are not used by this draw and are left out.

#include "./marker.hlsli"
#include "./shared.h"

struct XeSystemConstants {
  uint4 raw[32];
};

struct XeFloatConstants {
  float4 c[7];
};

struct XeFetchConstants {
  uint4 fc[48];
};

[[vk::binding(0, 1)]]
ConstantBuffer<XeSystemConstants> xe_system;
[[vk::binding(2, 1)]]
ConstantBuffer<XeFloatConstants> xe_float;
[[vk::binding(4, 1)]]
ConstantBuffer<XeFetchConstants> xe_fetch;

[[vk::binding(0, 3)]]
Texture2DArray<float4> scene_texture;
[[vk::binding(2, 3)]]
Texture2DArray<float4> bloom_texture;
[[vk::binding(6, 3)]]
Texture3D<float4> lut_texture;
[[vk::binding(8, 3)]]
SamplerState scene_sampler;
[[vk::binding(9, 3)]]
SamplerState bloom_sampler;
[[vk::binding(10, 3)]]
SamplerState lut_sampler;

static const float kHalfTexel = 0.00146484375f;

uint Bits(uint value, uint offset, uint count) {
  return (value >> offset) & ((1u << count) - 1u);
}

int SignedBits(uint value, uint offset, uint count) {
  return int(value << (32u - offset - count)) >> (32u - count);
}

// Xenia's PWL gamma to linear (texture sign mode 3).
float PwlGammaToLinear(float gamma) {
  gamma = saturate(gamma);
  bool high = gamma >= 0.752941191196441650390625f;
  bool mid_low = gamma >= 0.2509804069995880126953125f;
  bool mid = gamma >= 0.3764705955982208251953125f;
  float scale = mid ? (high ? 0.0078125f : 0.00390625f) : (mid_low ? 0.001953125f : 0.0009765625f);
  float value = gamma * 261120.f * scale + (mid ? (high ? -1024.f : -256.f) : (mid_low ? -64.f : 0.f));
  value += trunc(value * scale);
  return value * 0.000977517105638980865478515625f;
}

float3 DecodeFetch(float4 sampled, uint signs) {
  float3 color = sampled.rgb;
  [unroll]
  for (uint i = 0; i < 3; ++i) {
    uint mode = Bits(signs, i * 2u, 2u);
    if (mode == 2u) color[i] = color[i] * 2.f - 1.f;
    if (mode == 3u) color[i] = PwlGammaToLinear(color[i]);
  }
  return color;
}

// Exponent bias of a fetch constant (dword 1 scaled by the signed exponent in dword 3).
float FetchBias(uint dword1, uint dword3) {
  return ldexp(asfloat(dword1), SignedBits(dword3, 13u, 6u));
}

float3 Sample2D(Texture2DArray<float4> tex, SamplerState samp, float2 uv, uint dword2, uint dword4, bool scaled,
                uint signs) {
  float offset = scaled ? kHalfTexel * (1.f / 3.f) : kHalfTexel;
  uv += offset / float2(Bits(dword2, 0u, 13u) + 1u, Bits(dword2, 13u, 13u) + 1u);
  float lod_scale = exp2(float(SignedBits(dword4, 12u, 10u)) * 0.03125f);
  float3 coord = float3(uv, 0.f);
  return DecodeFetch(tex.SampleGrad(samp, coord, ddx_coarse(uv) * lod_scale, ddy_coarse(uv) * lod_scale), signs);
}

// Hable / Uncharted 2: c5.y = A, c5.z = B, c6.x = C*B, c6.y = D*F, c6.z = D*E, c6.w = E/F.
float3 Hable(float3 x, float4 c5, float4 c6) {
  float3 a_x = c5.y * x;
  return (x * (a_x + c6.x) + c6.z) / (x * (a_x + c5.z) + c6.y) - c6.w;
}

// Scene exposure where the vanilla tone map (normalized by its white) outputs 0.18.
float SolveMidGray(float4 c5, float4 c6, float white) {
  float target = 0.18f * white + c6.w;
  float x = 0.5f;
  [unroll]
  for (int i = 0; i < 8; ++i) {
    float n = x * (c5.y * x + c6.x) + c6.z;
    float d = x * (c5.y * x + c5.z) + c6.y;
    float dn = 2.f * c5.y * x + c6.x;
    float dd = 2.f * c5.y * x + c5.z;
    float f = n / d - target;
    float df = (dn * d - n * dd) / (d * d);
    x = max(x - f / df, 1e-4f);
  }
  return x;
}

float3 SampleLut(float3 coord, uint4 signs, bool scaled) {
  uint4 fc10 = xe_fetch.fc[10];
  uint4 fc11 = xe_fetch.fc[11];
  float offset = scaled ? kHalfTexel * (1.f / 3.f) : kHalfTexel;
  float3 size = float3(Bits(fc11.x, 0u, 11u) + 1u, Bits(fc11.x, 11u, 11u) + 1u, Bits(fc11.x, 22u, 10u) + 1u);
  coord.xy += offset / size.xy;
  coord.z += kHalfTexel / size.z;
  float lod_scale = exp2(float(SignedBits(fc11.z, 12u, 10u)) * 0.03125f);
  float4 lut = lut_texture.SampleGrad(lut_sampler, coord, ddx_coarse(coord) * lod_scale, ddy_coarse(coord) * lod_scale);
  return DecodeFetch(lut, Bits(signs.y, 24u, 6u)) * FetchBias(fc10.w, fc11.y);
}

float3 LinearToPwlGamma(float3 value) {
  value = saturate(value);
  bool3 high = value >= 0.500488758087158203125f;
  bool3 low = value >= 0.062561094760894775390625f;
  bool3 mid = value >= 0.12512218952178955078125f;
  float3 scale = select(mid, select(high, 127.875f, 255.75f), select(low, 511.5f, 1023.f));
  float3 offset = select(mid, select(high, 0.501960813999176025390625f, 0.2509804069995880126953125f),
                         select(low, 0.12549020349979400634765625f, 0.f));
  return trunc(value * scale) * 0.0039215688593685626983642578125f + offset;
}

[earlydepthstencil]
float4 main([[vk::location(0)]] float4 interpolator0: TEXCOORD0,
            [[vk::location(1)]] float4 interpolator1: TEXCOORD1) : SV_Target {
  float4 c[7] = xe_float.c;
  uint resolution_scaled = xe_system.raw[10].w;
  uint4 signs = xe_system.raw[11];
  uint4 fc0 = xe_fetch.fc[0];
  uint4 fc1 = xe_fetch.fc[1];
  uint4 fc3 = xe_fetch.fc[3];
  uint4 fc4 = xe_fetch.fc[4];

  float3 scene = Sample2D(scene_texture, scene_sampler, interpolator0.xy, fc0.z, fc1.x, (resolution_scaled & 1u) != 0u,
                          Bits(signs.x, 0u, 6u))
                 * FetchBias(fc0.y, fc0.w);
  float3 bloom = Sample2D(bloom_texture, bloom_sampler, interpolator0.zw, fc3.z, fc4.x, (resolution_scaled & 4u) != 0u,
                          Bits(signs.x, 16u, 6u))
                 * FetchBias(fc3.y, fc3.w);

  // Both are gamma 2.0 coded; the exposure is a log2 from the vertex shader.
  float3 untonemapped = (scene * scene + bloom * bloom) * exp2(interpolator1.w);
  float white = interpolator1.z;  // Hable(white point)
  float3 tonemapped = Hable(untonemapped, c[5], c[6]);
  float3 lut_input = (c[0].x / white) * tonemapped + c[1].x;

  float4 lut = float4(SampleLut(lut_input, signs, (resolution_scaled & 128u) != 0u), 1.f);
  float3 graded = saturate(float3(dot(c[2], lut), dot(c[3], lut), dot(c[4], lut)));
  float3 output = sqrt(graded);

  [branch]
  if (CUSTOM_HDR_OUTPUT != 0.f) {
    [branch]
    if (CUSTOM_DEBUG_MODE == 1.f) {
      output = interpolator0.x;
    } else if (CUSTOM_DEBUG_MODE == 2.f) {
      output = float3(1.f, 0.f, 0.f);
    } else if (RENODX_TONE_MAP_TYPE == 0.f) {
      output *= FM4_SCENE_CODE_WHITE;
    } else {
      // RenoDRT's neutral SDR is the reference for the vanilla grade (Hable toe, LUT and matrix),
      // so the SDR range keeps the vanilla look and only the highlights extend.
      float mid_gray_scale = 0.18f / SolveMidGray(c[5], c[6], white);
      float3 hdr = renodx::draw::ToneMapPass(untonemapped * mid_gray_scale, graded);
      output = EncodeFm4Scene(hdr);
    }
  }

  float4 color = float4(output, 1.f) * asfloat(xe_system.raw[18].x);  // color_exp_bias.x
  if (CUSTOM_HDR_OUTPUT != 0.f) {
    color.a = FM4_ENCODED_SCENE_ALPHA;
  }
  if ((xe_system.raw[0].x & 524288u) != 0u) {
    color.rgb = LinearToPwlGamma(color.rgb);
  }
  return color;
}
