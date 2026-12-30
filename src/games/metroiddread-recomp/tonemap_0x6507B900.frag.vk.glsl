#version 450
#extension GL_GOOGLE_include_directive : require
// The recomp's camera-effects tone map pass (tonemap_fx_spv.h)
#define SWR_TM_FX
#include "./tonemap.glsli"
