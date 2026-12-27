#ifndef SRC_GAMES_DRIVECLUB_FRAME_GENERATION_HLSLI_
#define SRC_GAMES_DRIVECLUB_FRAME_GENERATION_HLSLI_

#include "../../shaders/renodx.hlsl"

// DLSS Frame Generation runs between the recomp's present pass and its HDR output pass. It takes encoded
// HDR10/BT.2100 colour, not linear values above 1.0, which it clips in generated frames only. So with it on,
// the present pass already encodes the frame and its copy without the UI (present_encoded), and the output
// pass only rescales real and generated frames to the recomp's paper white (output_encoded).
// The present pass doesn't know the paper white, so 1.0 is encoded as this level.
static const float ENCODED_PAPER_NITS = 200.f;

#endif  // SRC_GAMES_DRIVECLUB_FRAME_GENERATION_HLSLI_
