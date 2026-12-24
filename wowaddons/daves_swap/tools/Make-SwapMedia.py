"""Generate handcrafted gold/brass TGA media for daves_swap.

Writes uncompressed 32-bit top-left-origin BGRA TGA textures into Media/:
  - icon.tga (64x64): Twin curved gold/brass layer-swap arrows forming a ring.
  - gear.tga (64x64): Gold/brass 8-tooth settings gear matching daves_sack/daves_map.
  - pill.tga (128x64): Symmetric anti-aliased beveled brass pill frame for 3-slicing.
"""

from __future__ import annotations

import math
import os
import struct


def _clamp_byte(v: float) -> int:
    iv = round(v)
    if iv < 0:
        return 0
    if iv > 255:
        return 255
    return iv


def _smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge1 == edge0:
        return 0.0 if x < edge0 else 1.0
    t = (x - edge0) / (edge1 - edge0)
    if t < 0.0:
        t = 0.0
    elif t > 1.0:
        t = 1.0
    return t * t * (3.0 - 2.0 * t)


def _sd_round_box(px: float, py: float, cx: float, cy: float, hx: float, hy: float, r: float) -> float:
    dx = abs(px - cx) - (hx - r)
    dy = abs(py - cy) - (hy - r)
    return math.hypot(max(dx, 0.0), max(dy, 0.0)) + min(max(dx, dy), 0.0) - r


def _sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = bax * bax + bay * bay
    h = 0.0 if denom <= 1e-8 else max(0.0, min(1.0, (pax * bax + pay * bay) / denom))
    return math.hypot(pax - bax * h, pay - bay * h)


def _sd_triangle(px: float, py: float, ax: float, ay: float, bx: float, by: float, cx: float, cy: float) -> float:
    d1 = _sd_segment(px, py, ax, ay, bx, by)
    d2 = _sd_segment(px, py, bx, by, cx, cy)
    d3 = _sd_segment(px, py, cx, cy, ax, ay)
    d = min(d1, d2, d3)
    # Sign test using barycentric cross products
    c1 = (bx - ax) * (py - ay) - (by - ay) * (px - ax)
    c2 = (cx - bx) * (py - by) - (cy - by) * (px - bx)
    c3 = (ax - cx) * (py - cy) - (ay - cy) * (px - cx)
    inside = (c1 >= 0.0 and c2 >= 0.0 and c3 >= 0.0) or (c1 <= 0.0 and c2 <= 0.0 and c3 <= 0.0)
    return -d if inside else d


def _sd_arc(px: float, py: float, cx: float, cy: float, radius: float, thickness: float, a0: float, a1: float) -> float:
    """Signed distance to a circular arc spanning angle [a0, a1] (radians, a0 < a1)."""
    dx = px - cx
    dy = py - cy
    ang = math.atan2(dy, dx)
    # Normalize ang into [a0 - pi, a0 + pi] or wrap relative to mid-angle
    mid = 0.5 * (a0 + a1)
    half = 0.5 * (a1 - a0)
    rel = (ang - mid + math.pi) % (2.0 * math.pi) - math.pi
    if abs(rel) <= half:
        dist = abs(math.hypot(dx, dy) - radius)
    else:
        ex0, ey0 = cx + radius * math.cos(a0), cy + radius * math.sin(a0)
        ex1, ey1 = cx + radius * math.cos(a1), cy + radius * math.sin(a1)
        dist = min(math.hypot(px - ex0, py - ey0), math.hypot(px - ex1, py - ey1))
    return dist - thickness


def _shade_gold(px: float, py: float, d: float, size: float = 64.0) -> tuple[int, int, int, int]:
    """Shade a signed distance field in Dave's signature gold/brass palette."""
    alpha_f = 1.0 - _smoothstep(-0.65, 0.75, d)
    if alpha_f <= 0.002:
        return (0, 0, 0, 0)

    outline_r, outline_g, outline_b = 20.0, 12.0, 2.0
    d_metal = d + 1.9
    metal_f = 1.0 - _smoothstep(-0.7, 0.7, d_metal)

    # Diagonal lighting from top-left to bottom-right
    diag = (1.0 - (px - 6.0) / (size - 12.0)) * 0.55 + (1.0 - (py - 6.0) / (size - 12.0)) * 0.45
    diag = max(0.0, min(1.0, diag))

    # Subtle cylindrical ridge along interior depth
    depth = max(0.0, min(1.0, -d_metal / 6.0))
    cyl = math.sin(depth * math.pi * 0.5)

    # Upper-left bevel specular boost near metal rim
    bevel = 0.0
    if -4.2 < d_metal < -0.8:
        bevel = 0.18 * diag

    lit = max(0.0, min(1.0, 0.18 + 0.62 * diag + 0.18 * cyl + bevel))
    mr = 118.0 + (242.0 - 118.0) * lit
    mg = 86.0 + (200.0 - 86.0) * lit
    mb = 22.0 + (91.0 - 22.0) * lit

    r = outline_r * (1.0 - metal_f) + mr * metal_f
    g = outline_g * (1.0 - metal_f) + mg * metal_f
    b = outline_b * (1.0 - metal_f) + mb * metal_f
    return (_clamp_byte(b), _clamp_byte(g), _clamp_byte(r), _clamp_byte(alpha_f * 255.0))


def write_tga(path: str, width: int, height: int, bgra: bytearray) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x28)
    with open(path, "wb") as f:
        f.write(header)
        f.write(bgra)


def build_swap_icon(size: int = 64) -> bytearray:
    """Twin curved brass swap arrows + small central diamond accent."""
    bgra = bytearray(size * size * 4)
    cx, cy = size * 0.5, size * 0.5
    rad = 20.0
    thick = 4.2

    # Upper arc: from -152 deg to -22 deg (sweeps across top, arrowhead on right at -22 deg)
    a0_top = math.radians(-156.0)
    a1_top = math.radians(-28.0)
    # Arrowhead at a1_top pointing clockwise (tangent direction)
    tx1 = cx + rad * math.cos(a1_top)
    ty1 = cy + rad * math.sin(a1_top)
    tang1_x, tang1_y = -math.sin(a1_top), math.cos(a1_top)
    rad1_x, rad1_y = math.cos(a1_top), math.sin(a1_top)
    tip1 = (tx1 + tang1_x * 9.5, ty1 + tang1_y * 9.5)
    wing1_a = (tx1 - tang1_x * 2.5 + rad1_x * 8.2, ty1 - tang1_y * 2.5 + rad1_y * 8.2)
    wing1_b = (tx1 - tang1_x * 2.5 - rad1_x * 8.2, ty1 - tang1_y * 2.5 - rad1_y * 8.2)

    # Lower arc: from +24 deg to +152 deg (sweeps across bottom, arrowhead on left at +152 deg)
    a0_bot = math.radians(24.0)
    a1_bot = math.radians(152.0)
    tx2 = cx + rad * math.cos(a1_bot)
    ty2 = cy + rad * math.sin(a1_bot)
    tang2_x, tang2_y = -math.sin(a1_bot), math.cos(a1_bot)
    rad2_x, rad2_y = math.cos(a1_bot), math.sin(a1_bot)
    tip2 = (tx2 + tang2_x * 9.5, ty2 + tang2_y * 9.5)
    wing2_a = (tx2 - tang2_x * 2.5 + rad2_x * 8.2, ty2 - tang2_y * 2.5 + rad2_y * 8.2)
    wing2_b = (tx2 - tang2_x * 2.5 - rad2_x * 8.2, ty2 - tang2_y * 2.5 - rad2_y * 8.2)

    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            d_arc1 = _sd_arc(px, py, cx, cy, rad, thick, a0_top, a1_top)
            d_tri1 = _sd_triangle(px, py, tip1[0], tip1[1], wing1_a[0], wing1_a[1], wing1_b[0], wing1_b[1]) - 1.1
            d_arc2 = _sd_arc(px, py, cx, cy, rad, thick, a0_bot, a1_bot)
            d_tri2 = _sd_triangle(px, py, tip2[0], tip2[1], wing2_a[0], wing2_a[1], wing2_b[0], wing2_b[1]) - 1.1
            # Central faceted diamond representing a world shard
            d_gem = (abs(px - cx) + abs(py - cy)) * 0.7071 - 5.2
            d = min(d_arc1, d_tri1, d_arc2, d_tri2, d_gem)
            b, g, r, a = _shade_gold(px, py, d, size)
            off = (y * size + x) * 4
            bgra[off : off + 4] = bytes((b, g, r, a))
    return bgra


def build_gear_icon(size: int = 64) -> bytearray:
    """8-tooth gold/brass settings gear icon."""
    bgra = bytearray(size * size * 4)
    cx, cy = size * 0.5, size * 0.5

    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            dx, dy = px - cx, py - cy
            dist = math.hypot(dx, dy)
            ang = math.atan2(dy, dx)

            # Outer ring + 8 rounded teeth
            d_body = dist - 18.8
            # Fold angle to nearest of 8 teeth
            sector = (2.0 * math.pi) / 8.0
            a_local = ((ang + sector * 0.5) % sector) - sector * 0.5
            rx = dist * math.cos(a_local)
            ry = dist * math.sin(a_local)
            d_tooth = _sd_round_box(rx, ry, 21.8, 0.0, 5.0, 4.0, 1.8)
            d_outer = min(d_body, d_tooth)
            # Center cutout hole
            d_hole = 9.0 - dist
            d = max(d_outer, d_hole)

            b, g, r, a = _shade_gold(px, py, d, size)
            off = (y * size + x) * 4
            bgra[off : off + 4] = bytes((b, g, r, a))
    return bgra


def build_pill(width: int = 128, height: int = 64) -> bytearray:
    """Symmetric anti-aliased beveled brass pill frame for 3-slicing (2:1 aspect)."""
    bgra = bytearray(width * height * 4)
    cx, cy = width * 0.5, height * 0.5
    hx, hy = width * 0.5 - 2.0, height * 0.5 - 2.0
    corner_r = 12.0
    border_w = 5.4

    for y in range(height):
        py = y + 0.5
        for x in range(width):
            px = x + 0.5
            d_outer = _sd_round_box(px, py, cx, cy, hx, hy, corner_r)
            outer_a = 1.0 - _smoothstep(-0.7, 0.7, d_outer)
            if outer_a <= 0.002:
                continue

            d_inner = d_outer + border_w
            is_fill = 1.0 - _smoothstep(-0.7, 0.7, d_inner)

            # Recessed dark warm charcoal fill
            fill_r, fill_g, fill_b, fill_a = 15.0, 14.0, 12.0, 0.90

            # Brass bevel rim (symmetric top-to-bottom light gradient)
            vt = 1.0 - (py / height)
            rim_pos = max(0.0, min(1.0, -d_outer / border_w))
            ridge = math.sin(rim_pos * math.pi)
            lit = max(0.0, min(1.0, 0.25 + 0.45 * vt + 0.30 * ridge))
            rim_r = 112.0 + (235.0 - 112.0) * lit
            rim_g = 82.0 + (192.0 - 82.0) * lit
            rim_b = 24.0 + (88.0 - 24.0) * lit
            # Dark outer 1px outline
            edge_dark = 1.0 - _smoothstep(-1.4, -0.3, d_outer)
            rim_r = 22.0 * (1.0 - edge_dark) + rim_r * edge_dark
            rim_g = 14.0 * (1.0 - edge_dark) + rim_g * edge_dark
            rim_b = 4.0 * (1.0 - edge_dark) + rim_b * edge_dark

            r = rim_r * (1.0 - is_fill) + fill_r * is_fill
            g = rim_g * (1.0 - is_fill) + fill_g * is_fill
            b = rim_b * (1.0 - is_fill) + fill_b * is_fill
            a = outer_a * (1.0 * (1.0 - is_fill) + fill_a * is_fill)

            off = (y * width + x) * 4
            bgra[off : off + 4] = bytes((_clamp_byte(b), _clamp_byte(g), _clamp_byte(r), _clamp_byte(a * 255.0)))
    return bgra


def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    media = os.path.normpath(os.path.join(here, "..", "Media"))
    write_tga(os.path.join(media, "icon.tga"), 64, 64, build_swap_icon(64))
    write_tga(os.path.join(media, "gear.tga"), 64, 64, build_gear_icon(64))
    write_tga(os.path.join(media, "pill.tga"), 128, 64, build_pill(128, 64))
    print(f"Wrote icon.tga, gear.tga, pill.tga into {media}")


if __name__ == "__main__":
    main()
