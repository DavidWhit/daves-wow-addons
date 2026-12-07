"""Generate handcrafted 32-bit TGA textures for daves_battletext in Dave's brass/gold HUD palette."""

from __future__ import annotations

import math
import os
import struct

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
MEDIA_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", "Media"))


def clamp_byte(v: float) -> int:
    iv = round(v)
    return 0 if iv < 0 else (255 if iv > 255 else iv)


def smoothstep(e0: float, e1: float, x: float) -> float:
    if e1 == e0:
        return 0.0 if x < e0 else 1.0
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def sd_round_box(px: float, py: float, cx: float, cy: float, hx: float, hy: float, r: float) -> float:
    dx = abs(px - cx) - (hx - r)
    dy = abs(py - cy) - (hy - r)
    return math.hypot(max(dx, 0.0), max(dy, 0.0)) + min(max(dx, dy), 0.0) - r


def write_tga(filename: str, w: int, h: int, bgra: bytearray) -> None:
    os.makedirs(MEDIA_DIR, exist_ok=True)
    path = os.path.join(MEDIA_DIR, filename)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x28)
    with open(path, "wb") as f:
        f.write(header)
        f.write(bgra)
    print(f"  wrote {filename} ({w}x{h})")


def hash2(x: int, y: int) -> float:
    n = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFFFF) / float(0xFFFFFF)


def make_pill(w: int = 128, h: int = 64) -> bytearray:
    buf = bytearray(w * h * 4)
    cx, cy = w * 0.5, h * 0.5
    hx, hy = w * 0.5 - 2.0, h * 0.5 - 2.0
    corner_r = 12.0
    border_w = 5.4
    for y in range(h):
        py = y + 0.5
        for x in range(w):
            px = x + 0.5
            d_out = sd_round_box(px, py, cx, cy, hx, hy, corner_r)
            a_out = 1.0 - smoothstep(-0.7, 0.7, d_out)
            if a_out <= 0.001:
                continue
            d_in = sd_round_box(px, py, cx, cy, hx - border_w, hy - border_w, max(2.0, corner_r - border_w))
            t_inner = 1.0 - smoothstep(-0.7, 0.7, d_in)
            t_outline = 1.0 - smoothstep(-2.1, -0.8, d_out)
            ny = (py - 2.0) / (h - 4.0)
            nx = (px - 2.0) / (w - 4.0)
            diag = (1.0 - nx) * 0.35 + (1.0 - ny) * 0.65
            spec = 0.16 if (-3.8 < d_out < -1.4 and py < cy) else 0.0
            sh = max(0.0, min(1.0, diag + spec))
            br = 118.0 + (242.0 - 118.0) * sh
            bg = 86.0 + (200.0 - 86.0) * sh
            bb = 22.0 + (91.0 - 22.0) * sh
            rr = br * (1.0 - t_outline) + 20.0 * t_outline
            rg = bg * (1.0 - t_outline) + 12.0 * t_outline
            rb = bb * (1.0 - t_outline) + 2.0 * t_outline
            ir, ig, ib, ia = 15.0, 14.0, 12.0, 0.90
            r = rr * (1.0 - t_inner) + ir * t_inner
            g = rg * (1.0 - t_inner) + ig * t_inner
            b = rb * (1.0 - t_inner) + ib * t_inner
            a = a_out * (1.0 - t_inner + ia * t_inner)
            i = (y * w + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = clamp_byte(b), clamp_byte(g), clamp_byte(r), clamp_byte(a * 255.0)
    return buf


def make_bar_brass(w: int = 256, h: int = 32) -> bytearray:
    buf = bytearray(w * h * 4)
    for y in range(h):
        ny = (y + 0.5) / h
        for x in range(w):
            nx = (x + 0.5) / w
            base = 0.94 - 0.16 * ny
            if ny < 0.16:
                base += 0.12 * (1.0 - ny / 0.16)
            elif ny > 0.86:
                base -= 0.14 * ((ny - 0.86) / 0.14)
            brush = (math.sin(nx * math.pi * 2.0) * 0.03) + (hash2(x // 4, y) - 0.5) * 0.035
            c = clamp_byte((base + brush) * 255.0)
            i = (y * w + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = c, c, c, 255
    return buf


def make_icon_border(size: int = 64) -> bytearray:
    """Thin beveled metallic gold frame around combat text spell icons (transparent center)."""
    buf = bytearray(size * size * 4)
    cx = cy = size * 0.5
    hx = hy = size * 0.5 - 2.0
    border = 5.5
    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            d_out = sd_round_box(px, py, cx, cy, hx, hy, 7.0)
            d_in = sd_round_box(px, py, cx, cy, hx - border, hy - border, 3.0)
            a_ring = (1.0 - smoothstep(-0.7, 0.7, d_out)) * smoothstep(-0.7, 0.7, d_in)
            if a_ring <= 0.001:
                continue
            t_out = 1.0 - smoothstep(-1.9, -0.7, d_out)
            t_in = 1.0 - smoothstep(0.6, 1.8, d_in)
            edge = max(t_out, t_in)
            sh = max(0.0, min(1.0, (1.0 - px / size) * 0.45 + (1.0 - py / size) * 0.55))
            r = (118.0 + 124.0 * sh) * (1.0 - edge) + 20.0 * edge
            g = (86.0 + 114.0 * sh) * (1.0 - edge) + 12.0 * edge
            b = (22.0 + 69.0 * sh) * (1.0 - edge) + 2.0 * edge
            i = (y * size + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = clamp_byte(b), clamp_byte(g), clamp_byte(r), clamp_byte(a_ring * 255.0)
    return buf


def make_crit_glow(w: int = 128, h: int = 64) -> bytearray:
    """Soft golden radial bloom behind critical hits (additive blend)."""
    buf = bytearray(w * h * 4)
    cx, cy = w * 0.5, h * 0.5
    for y in range(h):
        ny = (y + 0.5 - cy) / (h * 0.5)
        for x in range(w):
            nx = (x + 0.5 - cx) / (w * 0.5)
            r2 = nx * nx + ny * ny
            v = math.exp(-r2 * 3.6) * max(0.0, 1.0 - r2)
            i = (y * w + x) * 4
            buf[i] = clamp_byte(70.0 * v)
            buf[i + 1] = clamp_byte(195.0 * v)
            buf[i + 2] = clamp_byte(255.0 * v)
            buf[i + 3] = clamp_byte(200.0 * v)
    return buf


def main() -> None:
    print(f"Generating daves_battletext textures into {MEDIA_DIR}...")
    write_tga("pill.tga", 128, 64, make_pill(128, 64))
    write_tga("bar_brass.tga", 256, 32, make_bar_brass(256, 32))
    write_tga("icon_border.tga", 64, 64, make_icon_border(64))
    write_tga("crit_glow.tga", 128, 64, make_crit_glow(128, 64))
    print("Done.")


if __name__ == "__main__":
    main()
