"""Extract dense gathering node farming clusters from QuestieDB WoW: Forever spawns.

Uses aspect-corrected 2D Gaussian Kernel Density Estimation (KDE) local-peak basin
clustering on deduplicated Mining ore veins, Herbalism herb nodes, and Fishing pool
spawns to identify genuine high-density farming pockets per zone without painting
isolated stray nodes or percolating across an entire zone.
"""

from __future__ import annotations

import math
from collections import Counter, defaultdict

# WoW outdoor zone maps are 1002x668 (exact 3:2 width:height aspect ratio).
ZONE_ASPECT = 1.5

FISH_NODE_MAP = {
    "school of tastyfish": "Tastyfish",
    "sagefish school": "Sagefish",
    "greater sagefish school": "Greater Sagefish",
    "school of deviate fish": "Deviate Fish",
    "oily blackmouth school": "Oily Blackmouth",
    "firefin snapper school": "Firefin Snapper",
    "stonescale eel swarm": "Stonescale Eel",
    "patch of elemental water": "Elemental Water",
    "floating wreckage": "Floating Wreckage",
    "shipwreck debris": "Shipwreck Debris",
    "floating debris": "Floating Debris",
    "fresh wreckage": "Wreckage",
}

RARE_ORE_PROCS = {"Silver", "Gold", "Truesilver"}
SIGNATURE_RARE_MATS = {
    "Black Lotus",
    "Dark Iron",
    "Heavy Thorium",
    "Ghost Mushroom",
    "Grave Moss",
    "Demonsage",
    "Marefoil",
    "Elemental Water",
    "Deviate Fish",
}


def _wdist(ax: float, ay: float, bx: float, by: float) -> float:
    """Euclidean distance in zone-height percent units (0..100 Y, 0..150 X)."""
    return math.hypot((ax - bx) * ZONE_ASPECT, ay - by)


def _dedup_spots(pts: list[tuple[float, float, str]], radius: float = 1.4):
    """Merge co-located same-skill spawn coordinates into unique physical spots.

    Preserves every material type observed at a shared spawn anchor (for example,
    Mithril + Truesilver + Rich Thorium sharing the same node spot).
    """
    spots: list[list] = []  # [sum_x, sum_y, count, Counter(mat)]
    for x, y, mat in sorted(pts):
        best = None
        best_d = radius
        for sp in spots:
            d = _wdist(x, y, sp[0] / sp[2], sp[1] / sp[2])
            if d <= best_d:
                best = sp
                best_d = d
        if best is not None:
            best[0] += x
            best[1] += y
            best[2] += 1
            best[3][mat] += 1
        else:
            spots.append([x, y, 1, Counter({mat: 1})])
    return [(sp[0] / sp[2], sp[1] / sp[2], sp[3]) for sp in spots]


def _extract_skill_clusters(
    spots: list[tuple[float, float, Counter]],
    skill: str,
    tier_idx: dict[str, int],
) -> list[dict]:
    n = len(spots)
    if n < 3:
        return []

    is_fish = skill == "f"
    gw, gh = 60, 40
    sigma = 4.8 if is_fish else 3.8
    inv2s2 = 1.0 / (2.0 * sigma * sigma)
    cut2 = 9.0 * sigma * sigma
    grid = [[0.0] * gw for _ in range(gh)]

    for sx, sy, _ in spots:
        gx0 = max(0, int((sx - 3.0 * sigma / ZONE_ASPECT) / 100.0 * gw))
        gx1 = min(gw - 1, int((sx + 3.0 * sigma / ZONE_ASPECT) / 100.0 * gw))
        gy0 = max(0, int((sy - 3.0 * sigma) / 100.0 * gh))
        gy1 = min(gh - 1, int((sy + 3.0 * sigma) / 100.0 * gh))
        for gy in range(gy0, gy1 + 1):
            cy = (gy + 0.5) / gh * 100.0
            dy2 = (cy - sy) ** 2
            row = grid[gy]
            for gx in range(gx0, gx1 + 1):
                cx = (gx + 0.5) / gw * 100.0
                dx = (cx - sx) * ZONE_ASPECT
                d2 = dx * dx + dy2
                if d2 <= cut2:
                    row[gx] += math.exp(-d2 * inv2s2)

    abs_min = 1.45 if is_fish else 2.2
    peaks: list[tuple[float, float, float]] = []
    max_val = 0.0
    for gy in range(gh):
        for gx in range(gw):
            v = grid[gy][gx]
            if v > max_val:
                max_val = v
            if v < abs_min:
                continue
            is_max = True
            for ny in range(max(0, gy - 1), min(gh, gy + 2)):
                for nx in range(max(0, gx - 1), min(gw, gx + 2)):
                    if grid[ny][nx] > v:
                        is_max = False
                        break
                if not is_max:
                    break
            if is_max:
                cx = (gx + 0.5) / gw * 100.0
                cy = (gy + 0.5) / gh * 100.0
                peaks.append((v, cx, cy))

    if not peaks:
        return []
    peaks.sort(reverse=True)

    min_sep = 11.5 if is_fish else 13.5
    rel_cut = max_val * (0.35 if is_fish else 0.38)
    peak_min = 1.45 if is_fish else 2.4
    max_peaks = 5 if is_fish else 7
    chosen: list[tuple[float, float, float]] = []
    for v, cx, cy in peaks:
        if v < peak_min or (len(chosen) >= 2 and v < rel_cut):
            continue
        if any(_wdist(cx, cy, px, py) < min_sep for _, px, py in chosen):
            continue
        chosen.append((v, cx, cy))
        if len(chosen) >= max_peaks:
            break

    if not chosen:
        return []

    cap_r = 15.5 if is_fish else 12.0
    buckets: list[list[tuple[float, float, Counter]]] = [[] for _ in chosen]
    for sp in spots:
        sx, sy, _ = sp
        best_i = -1
        best_d = cap_r
        for idx, (_v, px, py) in enumerate(chosen):
            d = _wdist(sx, sy, px, py)
            if d < best_d:
                best_d = d
                best_i = idx
        if best_i >= 0:
            buckets[best_i].append(sp)

    clusters: list[dict] = []
    for idx, grp in enumerate(buckets):
        min_cnt = 3 if is_fish else 5
        if len(grp) < min_cnt:
            if not (len(chosen) <= 2 and len(grp) >= 3):
                continue

        xs = [p[0] for p in grp]
        ys = [p[1] for p in grp]
        span = _wdist(min(xs), min(ys), max(xs), max(ys))
        if span > 15.0 and len(grp) >= 10:
            # Split elongated ridges / coastlines into 2 compact overlapping lobes
            s0 = grp[0]
            a = max(grp, key=lambda p: _wdist(p[0], p[1], s0[0], s0[1]))
            b = max(grp, key=lambda p: _wdist(p[0], p[1], a[0], a[1]))
            ca, cb = (a[0], a[1]), (b[0], b[1])
            ga: list = []
            gb: list = []
            for _ in range(6):
                ga, gb = [], []
                for p in grp:
                    if _wdist(p[0], p[1], ca[0], ca[1]) <= _wdist(p[0], p[1], cb[0], cb[1]):
                        ga.append(p)
                    else:
                        gb.append(p)
                if ga:
                    ca = (sum(p[0] for p in ga) / len(ga), sum(p[1] for p in ga) / len(ga))
                if gb:
                    cb = (sum(p[0] for p in gb) / len(gb), sum(p[1] for p in gb) / len(gb))
            sub_groups = [g for g in (ga, gb) if len(g) >= 3] or [grp]
        else:
            sub_groups = [grp]

        lobes: list[float] = []
        for g in sub_groups:
            cx = sum(p[0] for p in g) / len(g)
            cy = sum(p[1] for p in g) / len(g)
            dists = sorted(_wdist(p[0], p[1], cx, cy) for p in g)
            r80 = dists[min(len(dists) - 1, int(len(dists) * 0.80))]
            rad = max(3.8, min(8.6, r80 + 1.8))
            lobes.extend((
                max(0.01, min(0.99, round(cx / 100.0, 4))),
                max(0.01, min(0.99, round(cy / 100.0, 4))),
                round(rad / 100.0, 4),
            ))

        spot_mats: Counter[str] = Counter()
        for _, _, mc in grp:
            for mat in mc.keys():
                spot_mats[mat] += 1

        def _mat_rank(mat: str):
            sc = spot_mats[mat]
            is_rare_proc = skill == "m" and mat in RARE_ORE_PROCS
            eff = sc * (0.72 if is_rare_proc else 1.0)
            return (-round(eff, 2), -sc, -tier_idx.get(mat, 0), mat)

        ranked = sorted(spot_mats.keys(), key=_mat_rank)
        filtered = [m for m in ranked if spot_mats[m] >= 2 or m in SIGNATURE_RARE_MATS or len(grp) < 6]
        if not filtered:
            filtered = ranked
        top_mats = filtered[:5]

        peak_val = chosen[idx][0]
        tier = 3 if peak_val >= max_val * 0.80 else (2 if peak_val >= max_val * 0.56 else 1)
        clusters.append({
            "s": skill,
            "n": len(grp),
            "d": tier,
            "m": top_mats,
            "b": lobes,
            "_peak": peak_val,
        })

    clusters.sort(key=lambda c: (-c["_peak"], -c["n"]))
    limit = 4 if is_fish else 5
    out = clusters[:limit]
    for c in out:
        c.pop("_peak", None)
    return out


def build_gather_clusters(
    objs: dict,
    area_to_uimap: dict,
    ore_node_map: dict[str, str],
    herb_node_map: dict[str, str],
    ore_tier_order: tuple[str, ...],
    herb_tier_order: tuple[str, ...],
    city_maps: set[int],
    dict_to_list,
) -> tuple[dict[int, list[dict]], dict[str, int]]:
    """Build per-zone farming node clusters `[uiMapID] = { {s, n, d, m, b}, ... }`."""
    raw_pts: dict[str, dict[int, list[tuple[float, float, str]]]] = {
        "m": defaultdict(list),
        "h": defaultdict(list),
        "f": defaultdict(list),
    }

    for _oid, row in objs.items():
        nm = row.get(1)
        sp = row.get(4)
        if not isinstance(nm, str) or not isinstance(sp, dict):
            continue
        nl = nm.strip().lower()
        skill: str | None = None
        mat: str | None = None
        if nl in ore_node_map:
            skill, mat = "m", ore_node_map[nl]
        elif nl in herb_node_map:
            skill, mat = "h", herb_node_map[nl]
        elif nl in FISH_NODE_MAP:
            skill, mat = "f", FISH_NODE_MAP[nl]
        if not skill or not mat:
            continue

        for aid, coords in sp.items():
            if not isinstance(aid, int) or not isinstance(coords, dict):
                continue
            um = area_to_uimap.get(aid, 0)
            if not um or um <= 0 or um in (947, 1414, 1415) or um in city_maps:
                continue
            for pt in dict_to_list(coords):
                if isinstance(pt, dict) and isinstance(pt.get(1), (int, float)) and isinstance(pt.get(2), (int, float)):
                    x, y = float(pt[1]), float(pt[2])
                    if 0.0 <= x <= 100.0 and 0.0 <= y <= 100.0:
                        raw_pts[skill][um].append((x, y, mat))

    tier_maps = {
        "m": {name: idx for idx, name in enumerate(ore_tier_order)},
        "h": {name: idx for idx, name in enumerate(herb_tier_order)},
        "f": {},
    }

    out: dict[int, list[dict]] = {}
    stats = {"zones": 0, "clusters": 0, "lobes": 0, "m": 0, "h": 0, "f": 0}
    all_maps = sorted(set(raw_pts["m"].keys()) | set(raw_pts["h"].keys()) | set(raw_pts["f"].keys()))
    for um in all_maps:
        zone_cls: list[dict] = []
        for skill in ("m", "h", "f"):
            pts = raw_pts[skill].get(um)
            if not pts:
                continue
            spots = _dedup_spots(pts)
            cls = _extract_skill_clusters(spots, skill, tier_maps[skill])
            if cls:
                zone_cls.extend(cls)
                stats[skill] += len(cls)
        if zone_cls:
            out[um] = zone_cls
            stats["zones"] += 1
            stats["clusters"] += len(zone_cls)
            stats["lobes"] += sum(len(c["b"]) // 3 for c in zone_cls)

    return out, stats
