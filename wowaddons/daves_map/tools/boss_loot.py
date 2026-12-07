"""Build Classic & WoW: Forever dungeon boss/rare loot tables for daves_map_data.

Combines:
  1. Hoizame/AtlasLootClassic (curated Classic Vanilla dungeon/raid boss & rare
     item lists + drop rates — parsed strictly as declarative data, never executed)
  2. Questie/QuestieDB Forever (WoW: Forever custom dungeon boss loot + new Forever
     custom items added to Classic bosses, plus fallback item names)
"""

from __future__ import annotations

import concurrent.futures
import os
import re
import ssl
import urllib.request

ATLASLOOT_BASE = "https://raw.githubusercontent.com/Hoizame/AtlasLootClassic/master/AtlasLootClassic_DungeonsAndRaids"
ATLASLOOT_COLL_BASE = "https://raw.githubusercontent.com/Hoizame/AtlasLootClassic/master/AtlasLootClassic_Collections"
ATLASLOOT_FILES = (
    (f"{ATLASLOOT_BASE}/data.lua", "atlasloot/data.lua"),
    (f"{ATLASLOOT_BASE}/droprate.lua", "atlasloot/droprate.lua"),
    (f"{ATLASLOOT_BASE}/droprate_override.lua", "atlasloot/droprate_override.lua"),
    (f"{ATLASLOOT_COLL_BASE}/data.lua", "atlasloot/collections_data.lua"),
)

# Encounters whose Places.lua name maps to one or more AtlasLootClassic boss names
ATLAS_ALIASES: dict[str, tuple[str, ...]] = {
    "sneed": ("Sneed", "Sneed's Shredder"),
    "the lost dwarves": ("Baelog", "Olaf", "Baelog's Chest"),
    "atal'ai defenders": ("Balcony Minibosses",),
    "jammal'an and ogom": ("Jammal'an the Prophet", "Ogom the Wretched"),
    "dreamscythe and weaver": ("Dreamscythe", "Weaver"),
    "morphaz and hazzas": ("Morphaz", "Hazzas"),
    "high inquisitor whitemane": ("High Inquisitor Whitemane", "Scarlet Commander Mograine"),
    "ring of law": (
        "Gorosh the Dervish", "Grizzle", "Eviscerator",
        "Ok'thor the Breaker", "Anub'shiah", "Hedrum the Creeper",
    ),
    "the vault": ("Dark Coffer", "Watchman Doomgrip"),
    "the seven": ("Chest of The Seven",),
    "warder stilgiss": ("Warder Stilgiss", "Verek"),
    "edge of madness": ("Gri'lek", "Hazza'rah", "Renataki", "Wushoolay"),
    "silithid royalty": ("Bug Trio",),
    "c'thun": ("C'Thun",),
    "ras frostwhisperer": ("Ras Frostwhisper",),
    "kirtonos": ("Kirtonos the Herald",),
}

# Boss name -> QuestieDB NPC / Object names for fallback & Forever custom bosses
QDB_ALIASES: dict[str, tuple[str, tuple[str, ...]]] = {
    "ras frostwhisperer": ("npc", ("ras frostwhisper",)),
    "kirtonos": ("npc", ("kirtonos the herald",)),
    "the lost dwarves": ("npc", ("baelog", 'eric "the swift"', "olaf")),
    "ring of law": ("npc", (
        "gorosh the dervish", "grizzle", "eviscerator",
        "ok'thor the breaker", "anub'shiah", "hedrum the creeper",
    )),
    "the seven": ("obj", ("chest of the seven",)),
    "the vault": ("both", ("watchman doomgrip", "dark coffer")),
    "atal'ai defenders": ("npc", ("zolo", "gasher", "loro", "hukku", "zul'lor", "mijan")),
    "edge of madness": ("npc", ("gri'lek", "hazza'rah", "renataki", "wushoolay")),
    "silithid royalty": ("npc", ("lord kri", "princess yauj", "vem")),
    "twin emperors": ("npc", ("emperor vek'nilash", "emperor vek'lor")),
    "majordomo executus": ("obj", ("cache of the firelord",)),
    "high inquisitor whitemane": ("npc", ("high inquisitor whitemane", "scarlet commander mograine")),
    "ezra grimm": ("npc", ("fras siabi", "ezra grimm")),
    "infurnus": ("npc", ("magmatus", "infurnus")),
    "ravasaur hunters": ("npc", ("ravasaur hunter",)),
    "deathless guardians": ("npc", ("deathless guardian", "deathless marrow")),
    "handler ashka": ("npc", ("war handler ashka", "handler ashka")),
    "overseer mugg": ("npc", ("overlord mugg", "overseer mugg")),
    "the butcher": ("npc", ("the baron", "the butcher")),
    "mechanical menagerie": ("npc", ("stx-04/bd", "stx-13/ll", "stx-25/nb", "stx-37/cn")),
}

# Explicit creature ID lists for chest/event/multi-boss encounters where loot comes from a chest
# or where multiple iconic bosses share one encounter row (shown with switcher pills in 3D viewer).
MODEL_NPC_OVERRIDES: dict[str, tuple[int, ...]] = {
    "sneed": (643, 642),                                          # Sneed, Sneed's Shredder
    "mechanical menagerie": (218242, 218243, 218244, 218245),     # STX-04/BD, STX-13/LL, STX-25/NB, STX-37/CN
    "the lost dwarves": (6906, 6907, 6908),                       # Baelog, Eric "The Swift", Olaf
    "high inquisitor whitemane": (3977, 3976),                    # High Inquisitor Whitemane, Scarlet Commander Mograine
    "jammal'an and ogom": (5710, 5711),                           # Jammal'an the Prophet, Ogom the Wretched
    "dreamscythe and weaver": (5721, 5720),                       # Dreamscythe, Weaver
    "morphaz and hazzas": (5719, 5722),                           # Morphaz, Hazzas
    "atal'ai defenders": (5712, 5713, 5714, 5715, 5716, 5717),    # Zolo, Gasher, Loro, Hukku, Zul'Lor, Mijan
    "the vault": (9476,),                                         # Watchman Doomgrip
    "the seven": (9039, 9034, 9035, 9036, 9037, 9038, 9040),      # Doom'rel + The Seven
    "warder stilgiss": (9041, 9042),                              # Warder Stilgiss, Verek
    "ring of law": (9027, 9028, 9029, 9030, 9031, 9032),          # Gorosh, Grizzle, Eviscerator, Ok'thor, Anub'shiah, Hedrum
    "majordomo executus": (12018,),                               # Majordomo Executus (loot is Cache of the Firelord)
    "edge of madness": (15082, 15083, 15084, 15085),              # Gri'lek, Hazza'rah, Renataki, Wushoolay
    "silithid royalty": (15511, 15543, 15544),                    # Lord Kri, Princess Yauj, Vem
    "twin emperors": (15276, 15275),                              # Emperor Vek'lor, Emperor Vek'nilash
    "c'thun": (15727, 15589),                                     # C'Thun, Eye of C'Thun
    "the four horsemen": (16064, 16065, 16063, 16062),            # Thane Korth'azz, Lady Blaumeux, Sir Zeliek, Highlord Mograine
}

SKIP_ATLAS_SECTIONS = {
    "trash mobs", "trash", "shared boss loot", "quests", "books", "class books",
    "tribute", "dungeon set 1", "dungeon set 2", "tier 1", "tier 2", "tier 2.5",
    "tier 3", "enchants", "patterns", "plans", "all bosses", "high priest shared loot",
    "atiesh", "coren direbrew", "theldren", "balzaphon", "sothos and jarien's heirlooms",
}


def fetch_atlasloot(dest_root: str, check_url_fn, ua: str, max_bytes: int) -> None:
    ctx = ssl.create_default_context()
    headers = {"User-Agent": ua}

    def dl(pair: tuple[str, str]) -> int:
        url, rel_dest = pair
        check_url_fn(url)
        req = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(req, timeout=30, context=ctx) as resp:
            check_url_fn(resp.geturl())
            data = resp.read(max_bytes + 1)
            if len(data) > max_bytes:
                raise RuntimeError(f"Download exceeded {max_bytes} bytes: {rel_dest}")
        out_path = os.path.join(dest_root, *rel_dest.split("/"))
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "wb") as handle:
            handle.write(data)
        return len(data)

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        total = sum(pool.map(dl, ATLASLOOT_FILES))
    print(f"Fetched {len(ATLASLOOT_FILES)} AtlasLootClassic files ({total / 1024:.1f} KB)", flush=True)


def _norm(s: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", s.lower())


def _extract_brace_block(s: str, start_idx: int) -> tuple[str, int]:
    depth = 0
    in_str = None
    i = start_idx
    n = len(s)
    while i < n:
        ch = s[i]
        if in_str:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == in_str:
                in_str = None
        else:
            if ch in ('"', "'"):
                in_str = ch
            elif ch == "-" and i + 1 < n and s[i + 1] == "-":
                nl = s.find("\n", i)
                i = n if nl < 0 else nl + 1
                continue
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    return s[start_idx:i + 1], i + 1
        i += 1
    return s[start_idx:], n


def _parse_atlas_droprates(txt: str) -> dict[int, dict[int, float]]:
    out: dict[int, dict[int, float]] = {}
    cur_npc = None
    for line in txt.splitlines():
        m = re.match(r"\s*\[(\d+)\]\s*=\s*\{", line)
        if m:
            cur_npc = int(m.group(1))
            out.setdefault(cur_npc, {})
            for im in re.finditer(r"\[(\d+)\]\s*=\s*([\d.]+)", line[m.end():]):
                out[cur_npc][int(im.group(1))] = float(im.group(2))
        elif cur_npc is not None:
            if "}" in line and not re.search(r"\[(\d+)\]\s*=", line):
                cur_npc = None
                continue
            for im in re.finditer(r"\[(\d+)\]\s*=\s*([\d.]+)", line):
                out[cur_npc][int(im.group(1))] = float(im.group(2))
            if line.strip().endswith("},") or line.strip() == "}":
                cur_npc = None
    return out


def _parse_atlas_data(al_dir: str, item_drops: dict) -> tuple[dict[int, list], dict[int, str]]:
    data_path = os.path.join(al_dir, "data.lua")
    if not os.path.isfile(data_path):
        return {}, {}
    atlas_rates: dict[int, dict[int, float]] = {}
    for fn in ("droprate.lua", "droprate_override.lua"):
        p = os.path.join(al_dir, fn)
        if os.path.isfile(p):
            parsed = _parse_atlas_droprates(open(p, encoding="utf-8", errors="ignore").read())
            for nid, tbl in parsed.items():
                atlas_rates.setdefault(nid, {}).update(tbl)

    al_txt = open(data_path, encoding="utf-8", errors="ignore").read()
    by_inst: dict[int, list[tuple[str, list[int], list[tuple[int, float]]]]] = {}
    item_names: dict[int, str] = {}

    for m in re.finditer(r'data\["([^"]+)"\]\s*=\s*\{', al_txt):
        if m.group(1) == "WorldBosses":
            continue
        block, _ = _extract_brace_block(al_txt, m.end() - 1)
        im = re.search(r"\bInstanceID\s*=\s*(\d+)", block)
        if not im:
            continue
        inst_id = int(im.group(1))
        it_m = re.search(r"\bitems\s*=\s*\{", block)
        if not it_m:
            continue
        items_block, _ = _extract_brace_block(block, it_m.end() - 1)
        pos, n = 1, len(items_block) - 1
        while pos < n:
            ch = items_block[pos]
            if ch == "-" and pos + 1 < n and items_block[pos + 1] == "-":
                nl = items_block.find("\n", pos)
                pos = n if nl < 0 else nl + 1
                continue
            if ch == "{":
                b_blk, pos = _extract_brace_block(items_block, pos)
                nm_m = re.search(
                    r'\bname\s*=\s*(?:AL(?:IL)?\["([^"]+)"\]|"([^"]+)"|format\([^,]+,\s*AL\["([^"]+)"\])',
                    b_blk,
                )
                bname = (nm_m.group(1) or nm_m.group(2) or nm_m.group(3)).strip() if nm_m else ""
                if not bname or bname.lower() in SKIP_ATLAS_SECTIONS:
                    continue
                nid_m = re.search(r"\bnpcID\s*=\s*(\{[^}]+\}|\d+)", b_blk)
                nids = [int(x) for x in re.findall(r"\d+", nid_m.group(1))] if nid_m else []
                boss_items: list[tuple[int, float]] = []
                seen_iids: set[int] = set()
                for diff_m in re.finditer(
                    r"\[(NORMAL_DIFF|RAID20_DIFF|RAID40_DIFF|ALLIANCE_DIFF|HORDE_DIFF)\]\s*=\s*\{",
                    b_blk,
                ):
                    d_blk, _ = _extract_brace_block(b_blk, diff_m.end() - 1)
                    for line in d_blk.splitlines():
                        rm = re.match(r"\s*\{\s*\d+\s*,\s*(\d+)\b", line)
                        if not rm:
                            continue
                        iid = int(rm.group(1))
                        if iid in seen_iids or iid < 100:
                            continue
                        seen_iids.add(iid)
                        cm = re.search(r"--\s*(.+)$", line)
                        if cm:
                            cname = cm.group(1).strip()
                            if cname and iid not in item_names:
                                item_names[iid] = cname
                        pct = 0.0
                        for nid in nids:
                            if nid in atlas_rates and iid in atlas_rates[nid]:
                                pct = max(pct, atlas_rates[nid][iid])
                        if pct == 0.0:
                            dr_tbl = item_drops.get(iid)
                            if isinstance(dr_tbl, dict):
                                for nid in nids:
                                    v = dr_tbl.get(nid)
                                    if isinstance(v, (int, float)):
                                        pct = max(pct, float(v))
                        boss_items.append((iid, pct))
                if boss_items:
                    by_inst.setdefault(inst_id, []).append((bname, nids, boss_items))
            else:
                pos += 1
    return by_inst, item_names


def _read_canonical_bosses(wowaddons_dir: str) -> dict[int, list[str]]:
    by_inst: dict[int, list[str]] = {}
    places_path = os.path.join(wowaddons_dir, "daves_map_textures", "Data", "Places.lua")
    if os.path.isfile(places_path):
        txt = open(places_path, encoding="utf-8").read()
        m = re.search(r"bosses\s*=\s*\{([\s\S]*?)\n\t\},", txt)
        if m:
            for line in m.group(1).splitlines():
                im = re.match(r"\s*\[(\d+)\]\s*=\s*\{(.*)\}", line)
                if im:
                    by_inst[int(im.group(1))] = re.findall(r'"([^"]+)"', im.group(2))
    dboss_path = os.path.join(wowaddons_dir, "daves_map_textures", "Data", "DungeonBosses.lua")
    if os.path.isfile(dboss_path):
        txt = open(dboss_path, encoding="utf-8").read()
        cur = None
        for line in txt.splitlines():
            im = re.match(r"\s*\[(\d+)\]\s*=", line)
            if im:
                cur = int(im.group(1))
                by_inst.setdefault(cur, [])
            elif cur is not None:
                bm = re.match(r'\s*\["([^"]+)"\]\s*=', line)
                if bm and bm.group(1) not in by_inst[cur]:
                    by_inst[cur].append(bm.group(1))
    return by_inst


def build_boss_drops(
    qdb_root: str,
    wowaddons_dir: str,
    npcs: dict,
    objs: dict,
    items: dict,
    item_drops: dict,
    dict_to_list,
    bad_name_rx,
) -> tuple[dict[int, dict[str, list[int]]], dict[int, str], dict[int, dict[str, list[int]]], dict[int, str], dict[str, int]]:
    bosses_by_inst = _read_canonical_bosses(wowaddons_dir)
    atlas_by_inst, atlas_names = _parse_atlas_data(os.path.join(qdb_root, "atlasloot"), item_drops)

    # Index QuestieDB NPCs, Objects, and item drops
    npc_by_name: dict[str, list[int]] = {}
    npc_by_norm: dict[str, list[int]] = {}
    for nid, row in npcs.items():
        nm = row.get(1)
        if isinstance(nm, str) and nm.strip():
            low_nm = nm.strip().lower()
            npc_by_name.setdefault(low_nm, []).append(nid)
            nn = _norm(nm)
            if nn:
                npc_by_norm.setdefault(nn, []).append(nid)

    obj_by_name: dict[str, list[int]] = {}
    for oid, row in objs.items():
        nm = row.get(1)
        if isinstance(nm, str) and nm.strip():
            obj_by_name.setdefault(nm.strip().lower(), []).append(oid)

    npc_items: dict[int, list[int]] = {}
    obj_items: dict[int, list[int]] = {}
    item_dcnt: dict[int, int] = {}
    for iid, row in items.items():
        ndrops = [n for n in dict_to_list(row.get(2, {})) if isinstance(n, int)]
        odrops = [o for o in dict_to_list(row.get(3, {})) if isinstance(o, int)]
        dr_tbl = item_drops.get(iid)
        all_n = set(ndrops) | ({k for k in dr_tbl.keys() if isinstance(k, int)} if isinstance(dr_tbl, dict) else set())
        item_dcnt[iid] = len(all_n) + len(odrops)
        for nid in all_n:
            npc_items.setdefault(nid, []).append(iid)
        for oid in odrops:
            obj_items.setdefault(oid, []).append(iid)

    def qdb_drops_for(boss_name: str, extra_nids: list[int], forever_only: bool, max_dcnt: int) -> list[tuple[int, float]]:
        low = boss_name.lower()
        nids = list(extra_nids)
        oids: list[int] = []
        if low in QDB_ALIASES:
            kind, names_lst = QDB_ALIASES[low]
            for nm in names_lst:
                if kind in ("npc", "both"):
                    nids.extend(npc_by_name.get(nm, []))
                if kind in ("obj", "both"):
                    oids.extend(obj_by_name.get(nm, []))
        else:
            nids.extend(npc_by_name.get(low, []))
        nids = list(dict.fromkeys(nids))
        cands: set[int] = set()
        for nid in nids:
            cands.update(npc_items.get(nid, []))
        for oid in oids:
            cands.update(obj_items.get(oid, []))
        scored = []
        for iid in cands:
            if forever_only and iid < 200000:
                continue
            row = items.get(iid)
            if not row:
                continue
            iname = row.get(1)
            if not isinstance(iname, str) or not iname.strip() or bad_name_rx.search(iname):
                continue
            icls = row.get(12) if isinstance(row.get(12), int) else -1
            ilvl = row.get(9) if isinstance(row.get(9), int) else 0
            start_q = row.get(5) if isinstance(row.get(5), int) else 0
            teaches = row.get(16) if isinstance(row.get(16), int) else 0
            dcnt = item_dcnt.get(iid, 999)
            if forever_only:
                # Only append Forever-exclusive gear/weapons/bags/unique boss items (skip shared recipes)
                if not ((icls in (1, 2, 4) and dcnt <= 4) or (icls == 15 and dcnt <= 2)):
                    continue
            else:
                if not (
                    (icls in (1, 2, 4) and dcnt <= max_dcnt)
                    or ((icls == 9 or start_q > 0 or teaches > 0) and dcnt <= min(max_dcnt, 10))
                    or (icls == 15 and dcnt <= 4)
                ):
                    continue
            pct = 0.0
            dr_tbl = item_drops.get(iid)
            if isinstance(dr_tbl, dict):
                for nid in nids:
                    v = dr_tbl.get(nid)
                    if isinstance(v, (int, float)):
                        pct = max(pct, float(v))
            scored.append((0 if icls in (2, 4) else (1 if icls == 1 else 2), -ilvl, iname.strip(), iid, pct))
        scored.sort()
        out: list[tuple[int, float]] = []
        seen_names: set[str] = set()
        for _, _, nm, iid, pct in scored:
            nk = nm.lower()
            if nk in seen_names:
                continue
            seen_names.add(nk)
            out.append((iid, pct))
        return out

    def _rank_npc_candidates(cands: list[int], is_forever: bool) -> list[int]:
        """Rank duplicate-name QuestieDB NPCs so the true boss creature comes first."""
        def key(nid: int):
            row = npcs.get(nid)
            if not isinstance(row, dict):
                return (3, 1, 1, 0, nid)
            rank = row.get(6) if isinstance(row.get(6), int) else 0
            lvl = row.get(4) if isinstance(row.get(4), int) else 0
            has_drops = 0 if nid in npc_items else 1
            # Rank: 3=Boss, 2=RareElite, 1=Elite, 4=Rare, 0=Normal
            rank_pri = 0 if rank == 3 else (1 if rank in (1, 2, 4) else 2)
            lvl_bad = 0 if lvl >= 10 else 1
            id_ord = -nid if is_forever else nid
            return (lvl_bad, rank_pri, has_drops, -lvl, id_ord)
        return sorted(dict.fromkeys(cands), key=key)

    def resolve_boss_npcs(inst_id: int, boss_name: str, atlas_nids: list[int]) -> list[int]:
        low = boss_name.lower()
        is_forever = inst_id >= 2000
        if low in MODEL_NPC_OVERRIDES:
            return list(MODEL_NPC_OVERRIDES[low])
        out: list[int] = []
        # 1. Explicit QDB_ALIASES NPC names (preserves multi-boss encounters cleanly)
        if low in QDB_ALIASES:
            kind, names_lst = QDB_ALIASES[low]
            if kind in ("npc", "both"):
                for nm in names_lst:
                    cands = npc_by_name.get(nm) or npc_by_norm.get(_norm(nm)) or []
                    ranked = _rank_npc_candidates(cands, is_forever)
                    if ranked:
                        out.append(ranked[0])
        # 2. AtlasLootClassic verified creature IDs (filter out non-NPC / object IDs)
        if not out and atlas_nids and not is_forever:
            for nid in atlas_nids:
                if nid in npcs and nid not in out:
                    out.append(nid)
            if not out:
                # Keep positive AtlasLoot IDs if QuestieDB omitted a classic boss ID
                for nid in atlas_nids:
                    if nid > 0 and nid not in out:
                        out.append(nid)
        # 3. Direct QuestieDB NPC name lookup (exact, then normalized)
        if not out:
            cands = npc_by_name.get(low) or npc_by_norm.get(_norm(boss_name)) or []
            ranked = _rank_npc_candidates(cands, is_forever)
            if ranked:
                out.append(ranked[0])
        return out[:7]

    boss_drops: dict[int, dict[str, list[int]]] = {}
    boss_item_names: dict[int, str] = {}
    boss_npcs: dict[int, dict[str, list[int]]] = {}
    boss_npc_names: dict[int, str] = {}
    unmatched_npc_bosses: list[tuple[int, str]] = []
    total_bosses = 0
    matched_bosses = 0
    matched_npcs = 0
    total_items = 0

    for inst_id, names in sorted(bosses_by_inst.items()):
        al_list = atlas_by_inst.get(inst_id, [])
        al_by_norm = {_norm(b): (b, nids, its) for b, nids, its in al_list}
        inst_out: dict[str, list[int]] = {}
        inst_npc_out: dict[str, list[int]] = {}
        for boss_name in names:
            total_bosses += 1
            low = boss_name.lower()
            merged: list[tuple[int, float]] = []
            seen_iids: set[int] = set()
            matched_nids: list[int] = []

            if inst_id < 2000 and al_list:
                targets = ATLAS_ALIASES.get(low)
                if targets:
                    for tname in targets:
                        hit = al_by_norm.get(_norm(tname))
                        if hit:
                            matched_nids.extend(hit[1])
                            for iid, pct in hit[2]:
                                if iid not in seen_iids:
                                    seen_iids.add(iid)
                                    merged.append((iid, pct))
                else:
                    nk = _norm(boss_name)
                    hit = al_by_norm.get(nk)
                    if not hit:
                        for b, nids, its in al_list:
                            nb = _norm(b)
                            if nk and nb and (nk == nb or nk in nb or nb in nk):
                                hit = (b, nids, its)
                                break
                    if hit:
                        matched_nids.extend(hit[1])
                        for iid, pct in hit[2]:
                            if iid not in seen_iids:
                                seen_iids.add(iid)
                                merged.append((iid, pct))

                if merged:
                    # Append any Forever-exclusive custom gear added to this Classic boss
                    for iid, pct in qdb_drops_for(boss_name, matched_nids, forever_only=True, max_dcnt=4):
                        if iid not in seen_iids:
                            seen_iids.add(iid)
                            merged.append((iid, pct))
                else:
                    # Fallback to QuestieDB Forever (e.g., Stockade/RFC/BRD Guzzler/Roogug/Lorgus Jett)
                    for iid, pct in qdb_drops_for(boss_name, [], forever_only=False, max_dcnt=12):
                        if iid not in seen_iids:
                            seen_iids.add(iid)
                            merged.append((iid, pct))
            else:
                # WoW: Forever custom dungeons
                for iid, pct in qdb_drops_for(boss_name, [], forever_only=False, max_dcnt=18):
                    if iid not in seen_iids:
                        seen_iids.add(iid)
                        merged.append((iid, pct))

            npc_ids = resolve_boss_npcs(inst_id, boss_name, matched_nids)
            if npc_ids:
                inst_npc_out[boss_name] = npc_ids
                matched_npcs += 1
                for nid in npc_ids:
                    if nid not in boss_npc_names:
                        nrow = npcs.get(nid)
                        nname = nrow.get(1) if isinstance(nrow, dict) else None
                        if isinstance(nname, str) and nname.strip():
                            boss_npc_names[nid] = nname.strip()
                        else:
                            boss_npc_names[nid] = boss_name
            else:
                unmatched_npc_bosses.append((inst_id, boss_name))

            if merged:
                flat: list[int] = []
                for iid, pct in merged[:28]:
                    flat.append(iid)
                    flat.append(int(round(pct * 10)) if pct > 0 else 0)
                    if iid not in boss_item_names:
                        qrow = items.get(iid)
                        qname = qrow.get(1) if isinstance(qrow, dict) else None
                        if isinstance(qname, str) and qname.strip():
                            boss_item_names[iid] = qname.strip()
                        elif iid in atlas_names:
                            boss_item_names[iid] = atlas_names[iid]
                inst_out[boss_name] = flat
                matched_bosses += 1
                total_items += len(flat) // 2

        if inst_out:
            boss_drops[inst_id] = inst_out
        if inst_npc_out:
            boss_npcs[inst_id] = inst_npc_out

    if unmatched_npc_bosses:
        print(
            f"Unmatched boss NPC IDs ({len(unmatched_npc_bosses)}): "
            + ", ".join(f"[{iid}] {nm}" for iid, nm in unmatched_npc_bosses[:25]),
            flush=True,
        )

    stats = {
        "boss_loot_insts": len(boss_drops),
        "boss_loot_bosses": matched_bosses,
        "boss_loot_total": total_bosses,
        "boss_loot_items": total_items,
        "boss_npc_insts": len(boss_npcs),
        "boss_npc_bosses": matched_npcs,
    }
    return boss_drops, boss_item_names, boss_npcs, boss_npc_names, stats


# ---------------------------------------------------------------------------
# Known Outdoor World Drops (World Bosses, World Epics, Events, Pets, Recipes, Farming Drops)
# ---------------------------------------------------------------------------
WORLD_BOSS_ZONES: dict[str, tuple[int, ...]] = {
    "azuregos": (1447,),                        # Azshara
    "lord kazzak": (1419,),                     # Blasted Lands
    "lethon": (1440, 1431, 1444, 1425),         # Emerald Dragons: Ashenvale, Duskwood, Feralas, The Hinterlands
    "emeriss": (1440, 1431, 1444, 1425),
    "taerar": (1440, 1431, 1444, 1425),
    "ysondre": (1440, 1431, 1444, 1425),
}

INVASION_BOSS_ZONES: dict[str, tuple[int, ...]] = {
    "baron charr": (1449,),                     # Un'Goro Crater
    "princess tempestria": (1452,),             # Winterspring
    "avalanchion": (1447,),                     # Azshara
    "the windreaver": (1451,),                  # Silithus
}

WORLD_SKIP_MAPS = {947, 1414, 1415, 1453, 1454, 1455, 1456, 1457, 1458, 1459, 1460, 1461}  # World, Continents, Cities, BGs
WORLD_PEACEFUL_MAPS = {1450}  # Moonglade (non-hostile for world epic mob drop brackets)

# Items skipped from outdoor world drops (raid-only materials, generic boss sacks, or raw gathering already in D.gather)
WORLD_DROP_SKIP_IDS = {
    11938, 17962, 17963, 17964, 17965, 17969,  # Generic Sack of Gems
    17010, 17011, 17203,                        # Molten Core raid cores
    4471, 5140,                                 # Vendor reagents (Flint and Tinder, Flash Powder)
}

GATHER_OVERLAP_NAMES = {
    "copper ore", "tin ore", "silver ore", "iron ore", "gold ore", "mithril ore",
    "truesilver ore", "dark iron ore", "thorium ore", "rough stone", "coarse stone",
    "heavy stone", "solid stone", "dense stone",
    "ruined leather scraps", "light leather", "medium leather", "heavy leather",
    "thick leather", "rugged leather", "light hide", "medium hide", "heavy hide",
    "thick hide", "rugged hide", "black dragonscale", "green dragonscale",
    "blue dragonscale", "chimera leather", "devilsaur leather", "frostsaber leather",
}


def _extract_named_data_block(txt: str, key: str) -> str:
    m = re.search(rf'data\["{re.escape(key)}"\]\s*=\s*\{{', txt)
    if not m:
        return ""
    blk, _ = _extract_brace_block(txt, m.end() - 1)
    return blk


def build_world_drops(
    qdb_root: str,
    npcs: dict,
    items: dict,
    item_drops: dict,
    area_to_uimap: dict,
    zone_levels: dict[int, tuple[int, int]],
    dict_to_list,
    bad_name_rx,
) -> tuple[list[tuple[int, str, list[int], str, int]], dict[int, str], dict[str, int]]:
    """Build curated + QuestieDB Forever known outdoor world drops for Dave's Map."""
    al_dir = os.path.join(qdb_root, "atlasloot")
    atlas_rates: dict[int, dict[int, float]] = {}
    for fn in ("droprate.lua", "droprate_override.lua"):
        p = os.path.join(al_dir, fn)
        if os.path.isfile(p):
            parsed = _parse_atlas_droprates(open(p, encoding="utf-8", errors="ignore").read())
            for nid, tbl in parsed.items():
                atlas_rates.setdefault(nid, {}).update(tbl)

    # Pre-index outdoor NPC spawns -> set of outdoor uiMapIDs, and real hostile mob level range per zone
    npc_zones: dict[int, set[int]] = {}
    zone_mob_lvls: dict[int, list[int]] = {}
    for nid, row in npcs.items():
        if not isinstance(nid, int) or not isinstance(row, dict):
            continue
        sp = row.get(7)
        if not isinstance(sp, dict):
            continue
        zs: set[int] = set()
        for aid in sp.keys():
            if isinstance(aid, int):
                um = area_to_uimap.get(aid, 0)
                if um and um > 0 and um not in WORLD_SKIP_MAPS:
                    zs.add(um)
        if zs:
            npc_zones[nid] = zs
            if row.get(13) not in ("A", "H", "AH"):
                lo_l = row.get(4)
                hi_l = row.get(5)
                if isinstance(lo_l, int) and 1 <= lo_l <= 63:
                    for um in zs:
                        zone_mob_lvls.setdefault(um, []).append(lo_l)
                        if isinstance(hi_l, int) and lo_l < hi_l <= 63:
                            zone_mob_lvls[um].append(hi_l)

    zone_mob_bracket: dict[int, tuple[int, int]] = {}
    for um, lvls in zone_mob_lvls.items():
        if um in WORLD_PEACEFUL_MAPS or len(lvls) < 5:
            continue
        lvls.sort()
        lo_m = lvls[max(0, int(len(lvls) * 0.15))]
        hi_m = lvls[min(len(lvls) - 1, int(len(lvls) * 0.85))]
        zone_mob_bracket[um] = (lo_m, max(lo_m, hi_m))
    if 1430 not in zone_mob_bracket:  # Deadwind Pass
        zone_mob_bracket[1430] = (55, 60)

    def sort_zones(zset: set[int] | list[int] | tuple[int, ...]) -> list[int]:
        uniq = {int(z) for z in zset if isinstance(z, int) and z > 0 and z not in WORLD_SKIP_MAPS}
        return sorted(
            uniq,
            key=lambda z: (
                zone_mob_bracket.get(z, zone_levels.get(z, (99, 99)))[0],
                zone_mob_bracket.get(z, zone_levels.get(z, (99, 99)))[1],
                z,
            ),
        )

    def item_name(iid: int, fallback: str = "") -> str:
        row = items.get(iid)
        nm = row.get(1) if isinstance(row, dict) else None
        if isinstance(nm, str) and nm.strip() and not bad_name_rx.search(nm):
            return nm.strip()
        if fallback and not bad_name_rx.search(fallback):
            return fallback.strip()
        return ""

    def outdoor_drop_info(iid: int) -> tuple[set[int], list[str], int]:
        row = items.get(iid)
        if not isinstance(row, dict):
            return set(), [], 0
        dnpcs = [n for n in dict_to_list(row.get(2, {})) if isinstance(n, int)]
        dtbl = item_drops.get(iid) if isinstance(item_drops.get(iid), dict) else {}
        all_nids = sorted(set(dnpcs) | {k for k in dtbl.keys() if isinstance(k, int)})
        zones: set[int] = set()
        mob_names: list[str] = []
        seen_mobs: set[str] = set()
        best_pct = 0.0
        for nid in all_nids:
            nz = npc_zones.get(nid)
            if not nz:
                continue
            zones |= nz
            rate = dtbl.get(nid)
            if isinstance(rate, (int, float)) and rate > best_pct:
                best_pct = float(rate)
            nrow = npcs.get(nid)
            nnm = nrow.get(1) if isinstance(nrow, dict) else None
            if isinstance(nnm, str) and nnm.strip() and nnm.strip() not in seen_mobs:
                seen_mobs.add(nnm.strip())
                mob_names.append(nnm.strip())
        rate10 = max(0, min(1000, int(round(best_pct * 10.0)))) if best_pct > 0 else 0
        return zones, mob_names, rate10

    # Keyed by itemID -> dict(cat, zones:set, sources:list, rate10:int, name:str)
    CAT_PRIO = {"wb": 1, "ev": 2, "we": 3, "pet": 4, "rare": 5, "rec": 6, "mat": 7}
    entries: dict[int, dict] = {}
    wd_names: dict[int, str] = {}

    def add_entry(iid: int, cat: str, zlist, source: str = "", rate10: int = 0, fallback_name: str = "") -> None:
        if iid < 100 or iid in WORLD_DROP_SKIP_IDS:
            return
        if iid not in items:
            return
        nm = item_name(iid, fallback_name)
        if not nm:
            return
        zs = {int(z) for z in zlist if isinstance(z, int) and z > 0 and z not in WORLD_SKIP_MAPS}
        if not zs:
            return
        wd_names[iid] = nm
        cur = entries.get(iid)
        if not cur:
            entries[iid] = {
                "cat": cat,
                "zones": set(zs),
                "sources": [source] if source else [],
                "rate10": rate10,
                "name": nm,
            }
            return
        cur["zones"] |= zs
        if source and source not in cur["sources"]:
            cur["sources"].append(source)
        if rate10 > cur["rate10"]:
            cur["rate10"] = rate10
        if CAT_PRIO.get(cat, 99) < CAT_PRIO.get(cur["cat"], 99):
            cur["cat"] = cat

    # 1. AtlasLootClassic World Bosses (Azuregos, Lord Kazzak, Four Emerald Dragons)
    dung_path = os.path.join(al_dir, "data.lua")
    if os.path.isfile(dung_path):
        al_txt = open(dung_path, encoding="utf-8", errors="ignore").read()
        wb_blk = _extract_named_data_block(al_txt, "WorldBosses")
        it_m = re.search(r"\bitems\s*=\s*\{", wb_blk)
        if it_m:
            items_blk, _ = _extract_brace_block(wb_blk, it_m.end() - 1)
            pos, n = 1, len(items_blk) - 1
            while pos < n:
                ch = items_blk[pos]
                if ch == "-" and pos + 1 < n and items_blk[pos + 1] == "-":
                    nl = items_blk.find("\n", pos)
                    pos = n if nl < 0 else nl + 1
                    continue
                if ch == "{":
                    b_blk, pos = _extract_brace_block(items_blk, pos)
                    nm_m = re.search(r'\bname\s*=\s*(?:AL\["([^"]+)"\]|"([^"]+)")', b_blk)
                    bname = (nm_m.group(1) or nm_m.group(2)).strip() if nm_m else ""
                    bz = WORLD_BOSS_ZONES.get(bname.lower())
                    if not bz:
                        continue
                    nid_m = re.search(r"\bnpcID\s*=\s*(\{[^}]+\}|\d+)", b_blk)
                    nids = [int(x) for x in re.findall(r"\d+", nid_m.group(1))] if nid_m else []
                    dm = re.search(r"\[NORMAL_DIFF\]\s*=\s*\{", b_blk)
                    if not dm:
                        continue
                    d_blk, _ = _extract_brace_block(b_blk, dm.end() - 1)
                    for line in d_blk.splitlines():
                        rm = re.match(r"\s*\{\s*(\d+)\s*,\s*(\d+)\b", line)
                        if not rm:
                            continue
                        slot_num, iid = int(rm.group(1)), int(rm.group(2))
                        if slot_num == 0:
                            continue
                        cm = re.search(r"--\s*(.+)$", line)
                        cname = cm.group(1).strip() if cm else ""
                        pct = 0.0
                        for nid in nids:
                            if nid in atlas_rates and iid in atlas_rates[nid]:
                                pct = max(pct, atlas_rates[nid][iid])
                        if pct == 0.0 and isinstance(item_drops.get(iid), dict):
                            for nid in nids:
                                v = item_drops[iid].get(nid)
                                if isinstance(v, (int, float)):
                                    pct = max(pct, float(v))
                        rate10 = max(0, min(1000, int(round(pct * 10.0)))) if pct > 0 else 0
                        add_entry(iid, "wb", bz, bname, rate10, cname)
                else:
                    pos += 1

    # 2. AtlasLootClassic Collections: WorldEpics, ElementalInvasions, SilithusAbyssal, Companions
    coll_path = os.path.join(al_dir, "collections_data.lua")
    if os.path.isfile(coll_path):
        c_txt = open(coll_path, encoding="utf-8", errors="ignore").read()

        # 2a. Elemental Invasions
        ev_blk = _extract_named_data_block(c_txt, "ElementalInvasions")
        cur_boss = ""
        for line in ev_blk.splitlines():
            hm = re.search(r'AL\["([^"]+)"\]\s*\}', line)
            if hm and hm.group(1).lower() in INVASION_BOSS_ZONES:
                cur_boss = hm.group(1).strip()
                continue
            rm = re.match(r"\s*\{\s*(\d+)\s*,\s*(\d+)\b", line)
            if rm and cur_boss:
                slot_num, iid = int(rm.group(1)), int(rm.group(2))
                if slot_num == 0:
                    continue
                cm = re.search(r"--\s*(.+)$", line)
                add_entry(iid, "ev", INVASION_BOSS_ZONES[cur_boss.lower()], cur_boss, 0, cm.group(1).strip() if cm else "")

        # 2b. Silithus Abyssal Council (Templars, Dukes, Lords)
        ab_blk = _extract_named_data_block(c_txt, "SilithusAbyssal")
        cur_src = "Abyssal Council"
        for line in ab_blk.splitlines():
            hm = re.search(r'"INV_Box_01"\s*,\s*nil\s*,\s*(?:AL\["([^"]+)"\]|"([^"]+)")', line)
            if hm:
                cur_src = (hm.group(1) or hm.group(2)).strip()
                continue
            rm = re.match(r"\s*\{\s*(\d+)\s*,\s*(\d+)\b", line)
            if rm:
                slot_num, iid = int(rm.group(1)), int(rm.group(2))
                if slot_num == 0:
                    continue
                cm = re.search(r"--\s*(.+)$", line)
                add_entry(iid, "ev", (1451,), cur_src, 0, cm.group(1).strip() if cm else "")

        # 2c. World Epics (+ iconic Orb of Deception 1973)
        we_blk = _extract_named_data_block(c_txt, "WorldEpics")
        we_ids: list[tuple[int, str]] = []
        seen_we: set[int] = set()
        for line in we_blk.splitlines():
            rm = re.match(r"\s*\{\s*(\d+)\s*,\s*(\d+)\b", line)
            if not rm:
                continue
            slot_num, iid = int(rm.group(1)), int(rm.group(2))
            if slot_num == 0 or iid in seen_we:
                continue
            seen_we.add(iid)
            cm = re.search(r"--\s*(.+)$", line)
            we_ids.append((iid, cm.group(1).strip() if cm else ""))
        if 1973 not in seen_we:
            we_ids.append((1973, "Orb of Deception"))

        for iid, cname in we_ids:
            row = items.get(iid)
            if not isinstance(row, dict):
                continue
            ilvl = row.get(9) if isinstance(row.get(9), int) and row.get(9) > 0 else 0
            rlvl = row.get(10) if isinstance(row.get(10), int) and row.get(10) > 0 else 0
            ref_lvl = ilvl if ilvl > 0 else (rlvl + 5 if rlvl > 0 else 50)
            drop_lo = max(1, ref_lvl - 5)
            drop_hi = min(60, ref_lvl + 2)
            matched_z = [
                um for um, (zlo, zhi) in zone_mob_bracket.items()
                if um not in WORLD_SKIP_MAPS and um not in WORLD_PEACEFUL_MAPS
                and zhi >= drop_lo and zlo <= drop_hi
            ]
            if matched_z:
                add_entry(iid, "we", matched_z, f"Lv {drop_lo}-{drop_hi} World Drop", 0, cname)

        # 2d. Companion Pets with real outdoor hostile mob drops in QuestieDB
        pet_blk = _extract_named_data_block(c_txt, "Companions")
        for line in pet_blk.splitlines():
            rm = re.match(r"\s*\{\s*(\d+)\s*,\s*(\d+)\b", line)
            if not rm or int(rm.group(1)) == 0:
                continue
            iid = int(rm.group(2))
            row = items.get(iid)
            if not isinstance(row, dict) or dict_to_list(row.get(14, {})):
                continue
            oz, mobs, rate10 = outdoor_drop_info(iid)
            if oz:
                src = ", ".join(mobs[:2]) if 1 <= len(mobs) <= 3 else "World Drop"
                cm = re.search(r"--\s*(.+)$", line)
                add_entry(iid, "pet", oz, src, rate10, cm.group(1).strip() if cm else "")

    # Iconic rare drop: Tidal Charm (Prince Nazjak in Arathi Highlands) if missing from classicItemDrops
    if 1404 in items:
        add_entry(1404, "rare", (1417,), "Prince Nazjak", 0, "Tidal Charm")

    # 3. QuestieDB Forever Outdoor Recipes/Plans/Patterns/Formulas/Schematics (class 9, non-vendor)
    #    and Notable Farming / Trade Goods & Outdoor Bags (class 5, 7, 1, non-vendor)
    for iid, row in items.items():
        if not isinstance(iid, int) or not isinstance(row, dict):
            continue
        if iid in entries or iid in WORLD_DROP_SKIP_IDS:
            continue
        icls = row.get(12)
        if icls not in (1, 5, 7, 9):
            continue
        nm = item_name(iid)
        if not nm:
            continue
        # Skip items easily purchased from vendors
        if dict_to_list(row.get(14, {})):
            continue
        if icls == 7:
            # Skip raw herbs (subClass 9) & raw ores/stones/leathers already covered by D.gather
            if row.get(13) == 9 or nm.lower() in GATHER_OVERLAP_NAMES:
                continue
        oz, mobs, rate10 = outdoor_drop_info(iid)
        if not oz:
            continue
        cat = "rec" if icls == 9 else "mat"
        src = ", ".join(mobs[:2]) if 1 <= len(mobs) <= 3 else ""
        add_entry(iid, cat, oz, src, rate10, nm)

    out_rows: list[tuple[int, str, list[int], str, int]] = []
    cat_counts: dict[str, int] = {}
    for iid, rec in entries.items():
        zsorted = sort_zones(rec["zones"])
        if not zsorted:
            continue
        srcs = rec["sources"]
        if len(srcs) > 3:
            src_str = "Elemental Invasion" if rec["cat"] == "ev" else (f"{srcs[0]} (+{len(srcs) - 1})")
        else:
            src_str = ", ".join(srcs)
        out_rows.append((iid, rec["cat"], zsorted, src_str, rec["rate10"]))
        cat_counts[rec["cat"]] = cat_counts.get(rec["cat"], 0) + 1

    out_rows.sort(key=lambda r: (CAT_PRIO.get(r[1], 99), entries[r[0]]["name"].lower(), r[0]))
    wd_stats = {"world_drops_total": len(out_rows)}
    for k, v in cat_counts.items():
        wd_stats[f"wd_{k}"] = v
    return out_rows, wd_names, wd_stats
