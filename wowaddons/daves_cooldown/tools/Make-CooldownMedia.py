"""Generate uncompressed 32-bit BGRA TGA icon border for daves_cooldown.

Textures written to wowaddons/daves_cooldown/Media/:
  - IconFrame.tga (64x64) Crisp beveled dark bronze border overlay for standard WoW skill icons

Stdlib-only Python 3.
"""

from __future__ import annotations

import math
import os
import struct


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def write_tga(path: str, width: int, height: int, rgba: bytearray) -> None:
    """Write uncompressed 32-bit BGRA TGA with top-left origin (descriptor 0x28)."""
    header = struct.pack(
        "<BBBHHBHHHHBB",
        0, 0, 2,
        0, 0, 0,
        0, 0,
        width, height,
        32, 0x28,
    )
    bgra = bytearray(len(rgba))
    bgra[0::4] = rgba[2::4]
    bgra[1::4] = rgba[1::4]
    bgra[2::4] = rgba[0::4]
    bgra[3::4] = rgba[3::4]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(header)
        f.write(bgra)


def rounded_box_sdf(px: float, py: float, hx: float, hy: float, r: float) -> float:
    qx = abs(px) - hx + r
    qy = abs(py) - hy + r
    outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
    inside = min(max(qx, qy), 0.0)
    return outside + inside - r


def make_icon_frame(size: int = 64) -> bytearray:
    """Subtle dark metallic beveled border framing a standard WoW skill icon."""
    buf = bytearray(size * size * 4)
    half = size * 0.5
    outer_h = half - 1.0
    inner_h = half - 3.8
    corner_r = 2.8
    inner_r = 1.4

    for y in range(size):
        py = (y + 0.5) - half
        for x in range(size):
            px = (x + 0.5) - half
            d_out = rounded_box_sdf(px, py, outer_h, outer_h, corner_r)
            d_in = rounded_box_sdf(px, py, inner_h, inner_h, inner_r)

            outer_a = 1.0 - smoothstep(-0.7, 0.8, d_out)
            inner_cut = 1.0 - smoothstep(-0.7, 0.7, d_in)
            ring_a = clamp(outer_a * (1.0 - inner_cut))

            inner_shadow = clamp((1.0 - smoothstep(-2.4, 0.4, d_in)) * inner_cut) * 0.36
            outer_shadow = clamp((1.0 - smoothstep(-0.4, 1.8, d_out)) * (1.0 - outer_a)) * 0.52

            diag = clamp((-px - py) / (size * 1.1) + 0.5)
            bevel = math.exp(-(((d_out + 1.55) / 0.85) ** 2))
            shade = 0.20 + 0.24 * diag + 0.22 * bevel * (0.45 + 0.55 * diag)
            r = clamp(shade * 1.08)
            g = clamp(shade * 0.96)
            b = clamp(shade * 0.78)

            total_a = clamp(ring_a + inner_shadow + outer_shadow)
            if total_a > 1e-4:
                w_ring = ring_a / total_a
                rr = r * w_ring + 0.04 * (1.0 - w_ring)
                gg = g * w_ring + 0.03 * (1.0 - w_ring)
                bb = b * w_ring + 0.02 * (1.0 - w_ring)
            else:
                rr = gg = bb = 0.0

            idx = (y * size + x) * 4
            buf[idx] = int(round(rr * 255.0))
            buf[idx + 1] = int(round(gg * 255.0))
            buf[idx + 2] = int(round(bb * 255.0))
            buf[idx + 3] = int(round(total_a * 255.0))
    return buf


def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.normpath(os.path.join(here, "..", "Media", "IconFrame.tga"))
    rgba = make_icon_frame(64)
    write_tga(out, 64, 64, rgba)
    print(f"Wrote {out} (64x64, {len(rgba) + 18} bytes)")


if __name__ == "__main__":
    main()
