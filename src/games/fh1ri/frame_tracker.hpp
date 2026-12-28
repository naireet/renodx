/*
 * Copyright (C) 2026 RenoDX contributors
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <cstdint>

namespace fh1ri {

// Follows the passes of each guest frame to decide whether the composites encode the scene as HDR, and whether
// the picture handed to the presenter is that scene. DLSS drops the front buffer's alpha, so the pixels can't
// carry a marker. The recomp records the passes on one thread, in the order of the functions below.
//
// Encoding is a latch, so that the picture never alternates between HDR and SDR. It needs the passes that undo it:
// the known swap gamma, and the HUD mask, which the recomp skips at some output sizes (1080p).
struct FrameTracker {
  // About a third of a second of frames with a HUD mask turns encoding on.
  static constexpr uint32_t MASKED_FRAMES_TO_ENCODE = 30;
  // Frames in a row that should have got a HUD mask but didn't turn it off.
  static constexpr uint32_t MISSED_MASKS_TO_STOP = 3;
  // A few seconds of composites without a swap turn it off. The recomp doesn't present the frames it draws while
  // it builds pipelines, which happens often until the shader cache of an output size is filled, so a short
  // run of them says nothing.
  static constexpr uint32_t COMPOSITES_WITHOUT_SWAP_TO_STOP = 600;

  bool encoding = false;
  // The frame at the last swap shows the encoded scene. Otherwise all of it is SDR graphics.
  bool scene_presented = false;

  // The current frame.
  bool composite_encoded = false;
  bool ui_image_drawn = false;
  bool snapshot_taken = false;
  bool snapshot_has_ui_image = false;
  bool mask_expected = false;
  // Something of the frame was drawn. Between frames, Streamline makes copies like the snapshot.
  bool frame_started = false;

  uint32_t masked_frames = 0;
  uint32_t missed_masks = 0;
  uint32_t composites_since_swap = 0;

  void StopEncoding() {
    encoding = false;
    masked_frames = 0;
  }

  // Returns whether this composite encodes.
  bool OnComposite(bool hdr_swapchain) {
    if (composites_since_swap >= COMPOSITES_WITHOUT_SWAP_TO_STOP) {
      StopEncoding();
    } else {
      ++composites_since_swap;
    }
    composite_encoded = hdr_swapchain && encoding;
    frame_started = true;
    // Left over if the previous frame wasn't presented.
    ui_image_drawn = false;
    snapshot_taken = false;
    snapshot_has_ui_image = false;
    return composite_encoded;
  }

  void OnUiImage() {
    ui_image_drawn = true;
    frame_started = true;
  }

  // The recomp copies the frame for its HUD mask before the first HUD draw, except when that draw is a full-screen
  // movie image: then the copy follows it, and the image covers the scene.
  void OnSnapshot() {
    if (!frame_started) return;
    snapshot_taken = true;
    snapshot_has_ui_image = ui_image_drawn;
  }

  // Returns whether the frame shows the encoded scene.
  bool OnSwapGamma(bool movie_playing) {
    if (mask_expected && ++missed_masks >= MISSED_MASKS_TO_STOP) {
      StopEncoding();
    }
    composites_since_swap = 0;
    frame_started = false;
    // UI over a scene without a snapshot can't be told from it.
    const bool covered = snapshot_has_ui_image || (ui_image_drawn && !snapshot_taken);
    scene_presented = composite_encoded && !covered && !movie_playing;
    mask_expected = snapshot_taken || (composite_encoded && ui_image_drawn);
    composite_encoded = false;
    ui_image_drawn = false;
    snapshot_taken = false;
    snapshot_has_ui_image = false;
    return scene_presented;
  }

  // A swap gamma that isn't replaced. The FXAA ones take the place of the known one, the 8-bit one only shows
  // pictures that aren't the scene.
  void OnOtherSwapGamma(bool fxaa) {
    OnSwapGamma(true);
    mask_expected = false;
    if (fxaa) {
      StopEncoding();
    }
  }

  void OnHudMask() {
    mask_expected = false;
    missed_masks = 0;
    if (!encoding && ++masked_frames >= MASKED_FRAMES_TO_ENCODE) {
      encoding = true;
    }
  }
};

}  // namespace fh1ri
