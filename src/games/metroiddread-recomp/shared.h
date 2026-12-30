#ifndef SRC_GAMES_METROIDDREAD_RECOMP_SHARED_H_
#define SRC_GAMES_METROIDDREAD_RECOMP_SHARED_H_

// Read by the GLSL replacements too. The recomp's graphics layouts push 48 bytes, and RenoDX's injection
// is appended after them, so tonemap.glsli places this struct at offset 48.
struct ShaderInjectData {
  float highlight_roll_off;
  float highlight_brightness;
};

#endif  // SRC_GAMES_METROIDDREAD_RECOMP_SHARED_H_
