// Bayonetta 3: the add-on's ShaderInjectData (shared.h) as members of a guest stage's own push_constant block.
// B3-Express pushes 32 bytes before every draw; the add-on widens that range and pushes these after the guest's on
// every guest push (addon.cpp OnPushConstants), so they change live. Keep the order in sync with shared.h.
layout(offset = 32) float peak_white_nits;
float diffuse_white_nits;
float graphics_white_nits;
float tone_map_type;
float gamma_correction;
float swap_chain_output_preset;
float output_hdr;
float debug_mode;
float color_grade_exposure;
float color_grade_highlights;
float color_grade_shadows;
float color_grade_contrast;
float color_grade_saturation;
float color_grade_highlight_saturation;
float color_grade_blowout;
float color_grade_flare;
