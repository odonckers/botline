# Oxi · Lookout

Bundle the six PNGs by exact filename on macOS and iOS. Load locally. If a frame is missing, keep the still. If a still is missing, keep the host name and connection status visible.

| File | Pixels | Placement |
| --- | --- | --- |
| `Oxi.png` | 832 × 488 | Aspect fit 104∶61. The design grid is 416 × 244. |
| `header.png` | 627 × 627 | Aspect fit 1∶1. Retain the black field and built-in padding. |
| `beacon-0.png` … `beacon-3.png` | 96 × 96 | Overlay at (560, 0) from the scene’s top left. Scene insets in pixels are top 0, left 560, bottom 392, right 176. |

Use nearest sampling, zero cap insets and no cropping. Apply the same transform to scene and overlay, including any letterboxing. For bottom-left coordinates the overlay origin is (560, 392). Keep controls outside the art.

Play 0, 1, 2, 3, 2, 1 once at 125 ms per frame on entering Connecting. Replace the overlay each step. Remove it after 750 ms or immediately on exit, hide or deactivation. With Reduce Motion enabled, show only the still. Observe changes live. Keep decorative art out of VoiceOver and announce the actual connection state separately.

## Source and verification

[botd.sh Highlands artwork](https://github.com/odonckers/botd/tree/cacac987f8df730e60831b671266a2c1e73dafc6/site/public/highlands) © 2026 Owen Donckers, [MIT](../../../../LICENSE). Both stills are byte copies. The beacon uses zero-based coalesced frames 0, 5, 10 and 15 of `Oxi.gif`. Each lossless PNG contains the 56 × 56 crop at (580, 2) placed at (20, 2) on transparent pixels.

Run `shasum -a 256 -c SHA256SUMS` here. To check registration, composite each overlay on the still at source size. The 96 × 96 region must match the corresponding GIF crop exactly. Frame 0 must leave the still unchanged.
