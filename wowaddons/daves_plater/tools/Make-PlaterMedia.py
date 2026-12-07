"""Generate handcrafted 32-bit TGA textures for daves_plater in Dave's brass/gold HUD palette."""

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


def sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = bax * bax + bay * bay
    h = 0.0 if denom <= 1e-9 else max(0.0, min(1.0, (pax * bax + pay * bay) / denom))
    return math.hypot(pax - bax * h, pay - bay * h)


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


def make_bar(w: int, h: int, style: str) -> bytearray:
    """Neutral-white luminance statusbar textures so SetStatusBarColor tints them cleanly."""
    buf = bytearray(w * h * 4)
    for y in range(h):
        ny = (y + 0.5) / h  # 0 top -> 1 bottom
        for x in range(w):
            nx = (x + 0.5) / w
            if style == "brass":
                # Subtle brushed sheen + crisp bright top highlight + grounded bottom edge
                base = 0.94 - 0.16 * ny
                if ny < 0.16:
                    base += 0.12 * (1.0 - ny / 0.16)
                elif ny > 0.86:
                    base -= 0.14 * ((ny - 0.86) / 0.14)
                brush = (math.sin(nx * math.pi * 2.0) * 0.03) + (hash2(x // 4, y) - 0.5) * 0.035
                v = base + brush
            elif style == "gloss":
                # Smooth Plater-style glass highlight on upper half
                if ny < 0.48:
                    v = 0.98 + 0.08 * math.cos(ny / 0.48 * math.pi * 0.5)
                else:
                    v = 0.84 - 0.12 * ((ny - 0.48) / 0.52)
            elif style == "flat":
                # Clean modern minimalist bar with very faint depth gradient
                v = 0.97 - 0.07 * ny
            elif style == "bevel":
                # Carved beveled metallic face
                top = smoothstep(0.0, 0.22, ny)
                bot = 1.0 - smoothstep(0.76, 1.0, ny)
                v = 0.88 + 0.16 * (1.0 - top) - 0.20 * (1.0 - bot)
            else:  # grain
                n1 = hash2(x, y)
                n2 = hash2(x // 2, y // 2)
                v = 0.93 - 0.12 * ny + ((n1 * 0.4 + n2 * 0.6) - 0.5) * 0.10
            c = clamp_byte(v * 255.0)
            i = (y * w + x) * 4
            buf[i] = c
            buf[i + 1] = c
            buf[i + 2] = c
            buf[i + 3] = 255
    return buf


def make_pill(w: int = 128, h: int = 64) -> bytearray:
    """Uniform anti-aliased beveled brass pill matching daves_map/daves_sack."""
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
            # Dark outer outline on very rim
            t_outline = 1.0 - smoothstep(-2.1, -0.8, d_out)
            # Brass bevel shading
            ny = (py - 2.0) / (h - 4.0)
            nx = (px - 2.0) / (w - 4.0)
            diag = (1.0 - nx) * 0.35 + (1.0 - ny) * 0.65
            spec = 0.16 if (-3.8 < d_out < -1.4 and py < cy) else 0.0
            sh = max(0.0, min(1.0, diag + spec))
            br = 118.0 + (242.0 - 118.0) * sh
            bg = 86.0 + (200.0 - 86.0) * sh
            bb = 22.0 + (91.0 - 22.0) * sh
            # Mix outline into brass rim
            rr = br * (1.0 - t_outline) + 20.0 * t_outline
            rg = bg * (1.0 - t_outline) + 12.0 * t_outline
            rb = bb * (1.0 - t_outline) + 2.0 * t_outline
            # Recessed dark interior fill
            ir, ig, ib, ia = 15.0, 14.0, 12.0, 0.90
            r = rr * (1.0 - t_inner) + ir * t_inner
            g = rg * (1.0 - t_inner) + ig * t_inner
            b = rb * (1.0 - t_inner) + ib * t_inner
            a = a_out * (1.0 - t_inner + ia * t_inner)
            i = (y * w + x) * 4
            buf[i] = clamp_byte(b)
            buf[i + 1] = clamp_byte(g)
            buf[i + 2] = clamp_byte(r)
            buf[i + 3] = clamp_byte(a * 255.0)
    return buf


def shade_metal(px: float, py: float, size: float, d: float, palette: str) -> tuple[int, int, int, int]:
    """SDF metallic shading matching daves_sack gold/silver/crimson palettes."""
    alpha = 1.0 - smoothstep(-0.6, 0.7, d)
    if alpha <= 0.001:
        return 0, 0, 0, 0
    d_metal = d + 1.9
    t_metal = 1.0 - smoothstep(-0.6, 0.6, d_metal)
    nx = max(0.0, min(1.0, (px - size * 0.12) / (size * 0.76)))
    ny = max(0.0, min(1.0, (py - size * 0.10) / (size * 0.80)))
    diag = (1.0 - nx) * 0.55 + (1.0 - ny) * 0.45
    cyl = math.cos((nx - 0.45) * math.pi * 0.9) * 0.18
    bevel = 0.18 if (-4.2 < d_metal < -1.1 and py < size * 0.65) else 0.0
    s = max(0.0, min(1.0, diag + cyl + bevel))
    if palette == "gold":
        lo, hi, out = (118.0, 86.0, 22.0), (242.0, 200.0, 91.0), (20.0, 12.0, 2.0)
    elif palette == "silver":
        lo, hi, out = (116.0, 126.0, 140.0), (235.0, 242.0, 250.0), (16.0, 20.0, 26.0)
    else:  # boss crimson-gold
        lo, hi, out = (155.0, 32.0, 26.0), (248.0, 188.0, 74.0), (22.0, 8.0, 6.0)
    mr = lo[0] + (hi[0] - lo[0]) * s
    mg = lo[1] + (hi[1] - lo[1]) * s
    mb = lo[2] + (hi[2] - lo[2]) * s
    r = out[0] * (1.0 - t_metal) + mr * t_metal
    g = out[1] * (1.0 - t_metal) + mg * t_metal
    b = out[2] * (1.0 - t_metal) + mb * t_metal
    return clamp_byte(b), clamp_byte(g), clamp_byte(r), clamp_byte(alpha * 255.0)


def make_arrow(size: int, point_right: bool) -> bytearray:
    buf = bytearray(size * size * 4)
    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = (x + 0.5) if point_right else (size - (x + 0.5))
            # Crisp chevron pointing right toward tip at (25, 16)
            d1 = sd_segment(px, py, 8.0, 6.0, 24.0, 16.0) - 3.6
            d2 = sd_segment(px, py, 8.0, 26.0, 24.0, 16.0) - 3.6
            d3 = sd_segment(px, py, 8.0, 6.0, 13.0, 16.0) - 2.6
            d4 = sd_segment(px, py, 8.0, 26.0, 13.0, 16.0) - 2.6
            d = min(d1, d2, d3, d4)
            # Fill interior triangle of chevron
            if 8.0 <= px <= 24.0:
                t = (px - 8.0) / 16.0
                half_h = (1.0 - t) * 10.0
                inner_x = 8.0 + abs(py - 16.0) * 0.5
                if abs(py - 16.0) <= half_h and px >= inner_x:
                    d = min(d, -2.5)
            b, g, r, a = shade_metal(px, py, float(size), d, "gold")
            i = (y * size + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = b, g, r, a
    return buf


def make_crest(size: int, palette: str, is_boss: bool = False) -> bytearray:
    """Diamond/star dragon crest for Elite (gold), Rare (silver), and Boss (crowned star)."""
    buf = bytearray(size * size * 4)
    cx = cy = size * 0.5
    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            dx, dy = px - cx, py - cy
            ang = math.atan2(dy, dx)
            rad = math.hypot(dx, dy)
            spikes = 8 if is_boss else 4
            star_r = 16.0 + (9.5 if is_boss else 10.5) * (0.5 + 0.5 * math.cos(ang * spikes))
            d_star = rad - star_r
            # Inner decorative ring/diamond
            d_ring = abs(rad - 11.5) - 2.4
            d = min(d_star, d_ring)
            if is_boss:
                # Top crown prongs
                d_c1 = sd_segment(px, py, 20.0, 18.0, 15.0, 7.0) - 3.0
                d_c2 = sd_segment(px, py, 32.0, 16.0, 32.0, 5.0) - 3.4
                d_c3 = sd_segment(px, py, 44.0, 18.0, 49.0, 7.0) - 3.0
                d = min(d, d_c1, d_c2, d_c3)
            b, g, r, a = shade_metal(px, py, float(size), d, palette)
            i = (y * size + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = b, g, r, a
    return buf


def make_shield(size: int = 64) -> bytearray:
    """Uninterruptible cast shield in silver-brass metallic finish."""
    buf = bytearray(size * size * 4)
    cx = size * 0.5
    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            # Classic heater shield silhouette
            if py < 12.0:
                d = math.hypot(max(abs(px - cx) - 18.0, 0.0), 12.0 - py) - 2.0
            elif py <= 34.0:
                hw = 20.0 - (py - 12.0) * 0.14
                d = abs(px - cx) - hw
                if py < 14.0:
                    d = max(d, 11.0 - py)
            else:
                t = max(0.0, min(1.0, (py - 34.0) / 22.0))
                hw = max(0.0, 16.9 * (1.0 - t * t))
                d = abs(px - cx) - hw
                if py > 56.0:
                    d = max(d, py - 56.0)
            # Add top arch cutout slight crown and center ridge
            d = max(d, 9.0 - py)
            b, g, r, a = shade_metal(px, py, float(size), d, "silver")
            # Warm brass rim highlight on shield border
            if -5.5 < d < -1.8 and a > 0:
                b2, g2, r2, _ = shade_metal(px, py, float(size), d, "gold")
                b, g, r = b2, g2, r2
            i = (y * size + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = b, g, r, a
    return buf


def make_quest_bang(size: int = 64) -> bytearray:
    """Crisp gold '!' badge for quest-objective mobs."""
    buf = bytearray(size * size * 4)
    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            d_stem = sd_round_box(px, py, 32.0, 24.0, 5.2, 16.5, 4.2)
            d_dot = math.hypot(px - 32.0, py - 51.0) - 5.6
            d = min(d_stem, d_dot)
            b, g, r, a = shade_metal(px, py, float(size), d, "gold")
            i = (y * size + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = b, g, r, a
    return buf


def make_spark(w: int = 32, h: int = 64) -> bytearray:
    """Bright vertical cast-bar leading spark glow."""
    buf = bytearray(w * h * 4)
    cx, cy = w * 0.5, h * 0.5
    for y in range(h):
        ny = (y + 0.5 - cy) / (h * 0.5)
        for x in range(w):
            nx = (x + 0.5 - cx) / (w * 0.5)
            core = math.exp(-(nx * nx * 18.0 + ny * ny * 2.2))
            halo = math.exp(-(nx * nx * 4.5 + ny * ny * 1.4)) * 0.55
            intensity = min(1.0, core + halo)
            r = clamp_byte(255.0 * min(1.0, intensity * 1.15))
            g = clamp_byte(240.0 * intensity)
            b = clamp_byte(190.0 * intensity * intensity)
            a = clamp_byte(intensity * 255.0)
            i = (y * w + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = b, g, r, a
    return buf


def main() -> None:
    print(f"Generating daves_plater textures into {MEDIA_DIR}...")
    write_tga("bar_brass.tga", 256, 32, make_bar(256, 32, "brass"))
    write_tga("bar_gloss.tga", 256, 32, make_bar(256, 32, "gloss"))
    write_tga("bar_flat.tga", 64, 16, make_bar(64, 16, "flat"))
    write_tga("bar_bevel.tga", 256, 32, make_bar(256, 32, "bevel"))
    write_tga("bar_grain.tga", 256, 32, make_bar(256, 32, "grain"))
    write_tga("pill.tga", 128, 64, make_pill(128, 64))
    write_tga("arrow_left.tga", 32, 32, make_arrow(32, True))
    write_tga("arrow_right.tga", 32, 32, make_arrow(32, False))
    write_tga("crest_elite.tga", 64, 64, make_crest(64, "gold", False))
    write_tga("crest_rare.tga", 64, 64, make_crest(64, "silver", False))
    write_tga("crest_boss.tga", 64, 64, make_crest(64, "boss", True))
    write_tga("shield.tga", 64, 64, make_shield(64))
    write_tga("quest.tga", 64, 64, make_quest_bang(64))
    write_tga("spark.tga", 32, 64, make_spark(32, 64))
    print("Done.")


if __name__ == "__main__":
    main()
