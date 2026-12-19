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

    boss_drops: dict[int, dict[str, list[int]]] = {}
    boss_item_names: dict[int, str] = {}
    total_bosses = 0
    matched_bosses = 0
    total_items = 0

    for inst_id, names in sorted(bosses_by_inst.items()):
        al_list = atlas_by_inst.get(inst_id, [])
        al_by_norm = {_norm(b): (b, nids, its) for b, nids, its in al_list}
        inst_out: dict[str, list[int]] = {}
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

    stats = {
        "boss_loot_insts": len(boss_drops),
        "boss_loot_bosses": matched_bosses,
        "boss_loot_total": total_bosses,
        "boss_loot_items": total_items,
    }
    return boss_drops, boss_item_names, stats


# ---------------------------------------------------------------------------
# Dungeon BoE / Trash Drops & Compact Item Metadata (`D.dungeonBoe`, `D.imeta`)
# ---------------------------------------------------------------------------
RANDOM_SUFFIX_RX = re.compile(
    r"\bof\s+(?:the\s+(?:Monkey|Bear|Tiger|Wolf|Eagle|Owl|Whale|Gorilla|Boar|Falcon|"
    r"Bandit|Knight|Sorcerer|Elder|Channeler|Sun|Moon|Invoker|Seer|Champion|Soldier|"
    r"Crusader|Marksman|Beast|Vision|Scribe|Shadow|Fiery|Frozen|Nature|Arcane|Holy|"
    r"Elusive|Stamina|Strength|Agility|Intellect|Spirit|Defense|Healing|Power)|"
    r"Stamina|Strength|Agility|Intellect|Spirit|Defense|Healing|Arcane Wrath|Fire Wrath|"
    r"Frost Wrath|Nature's Wrath|Shadow Wrath|Holy Wrath|Striking|Power|Blocking|Eluding|"
    r"Regeneration|Concentration|Restoration|(?:Fire|Frost|Nature|Shadow|Arcane)\s+Resistance)$",
    re.I,
)

# Exact Classic class-restricted dungeon/raid gear itemIDs -> daves_map 9-class bitmask
# (1=WARRIOR, 2=PALADIN, 4=HUNTER, 8=ROGUE, 16=PRIEST, 32=SHAMAN, 64=MAGE, 128=WARLOCK, 256=DRUID)
EXACT_CLASS_ITEM_MASK: dict[int, int] = {}


def _add_cls_range(lo: int, hi: int, bit: int, skip: tuple[int, ...] = ()) -> None:
    for _iid in range(lo, hi + 1):
        if _iid not in skip:
            EXACT_CLASS_ITEM_MASK[_iid] = bit


# Dungeon Set 1 (16666..16737)
_add_cls_range(16666, 16673, 32)   # Shaman (Elements)
_add_cls_range(16674, 16681, 4)    # Hunter (Beaststalker)
_add_cls_range(16682, 16689, 64)   # Mage (Magister)
_add_cls_range(16690, 16697, 16)   # Priest (Devout)
_add_cls_range(16698, 16705, 128)  # Warlock (Dreadmist)
_add_cls_range(16706, 16706, 256)  # Druid (Wildheart Vest)
_add_cls_range(16714, 16720, 256)  # Druid (Wildheart)
_add_cls_range(16707, 16713, 8)    # Rogue (Shadowcraft)
_add_cls_range(16721, 16721, 8)    # Rogue (Shadowcraft Tunic)
_add_cls_range(16722, 16729, 2)    # Paladin (Lightforge)
_add_cls_range(16730, 16737, 1)    # Warrior (Valor)
# Tier 1 (16795..16868)
_add_cls_range(16795, 16802, 64)   # Mage (Arcanist)
_add_cls_range(16803, 16810, 128)  # Warlock (Felheart)
_add_cls_range(16811, 16819, 16, skip=(16818,))  # Priest (Prophecy)
EXACT_CLASS_ITEM_MASK[16818] = 64  # Mage (Netherwind Belt)
_add_cls_range(16820, 16827, 8)    # Rogue (Nightslayer)
_add_cls_range(16828, 16836, 256, skip=(16832,)) # Druid (Cenarion)
EXACT_CLASS_ITEM_MASK[16832] = 8   # Rogue (Bloodfang Spaulders)
_add_cls_range(16837, 16844, 32)   # Shaman (Earthfury)
_add_cls_range(16845, 16852, 4)    # Hunter (Giantstalker)
_add_cls_range(16853, 16860, 2)    # Paladin (Lawbringer)
_add_cls_range(16861, 16868, 1)    # Warrior (Might)
# Tier 2 (16897..16966)
_add_cls_range(16897, 16904, 256)  # Druid (Stormrage)
_add_cls_range(16905, 16911, 8)    # Rogue (Bloodfang)
_add_cls_range(16912, 16918, 64)   # Mage (Netherwind)
_add_cls_range(16919, 16926, 16)   # Priest (Transcendence)
_add_cls_range(16927, 16934, 128)  # Warlock (Nemesis)
_add_cls_range(16935, 16942, 4)    # Hunter (Dragonstalker)
_add_cls_range(16943, 16950, 32)   # Shaman (Ten Storms)
_add_cls_range(16951, 16958, 2)    # Paladin (Judgement)
_add_cls_range(16959, 16966, 1)    # Warrior (Wrath)
# BWL class trinkets & class-specific BoE drops
EXACT_CLASS_ITEM_MASK.update({
    19336: 4,    # Arcane Infused Gem (Hunter)
    19337: 128,  # The Black Book (Warlock)
    19339: 64,   # Mind Quickening Gem (Mage)
    19340: 256,  # Rune of Metamorphosis (Druid)
    19341: 1,    # Lifegiving Gem (Warrior)
    19342: 8,    # Venomous Totem (Rogue)
    19343: 2,    # Scrolls of Blinding Light (Paladin)
    19344: 32,   # Natural Alignment Crystal (Shaman)
    19345: 16,   # Aegis of Preservation (Priest)
    19438: 64,   # Ringo's Blizzard Boots (Mage)
})

# Canonical normalized dungeon name -> instanceID for QuestieDB pure-dungeon BoE discovery
NORM_DNAME_TO_INST: dict[str, int] = {
    "shadowfangkeep": 33,
    "stormwindstockade": 34,
    "thestockade": 34,
    "stockade": 34,
    "deadmines": 36,
    "thedeadmines": 36,
    "wailingcaverns": 43,
    "razorfenkraul": 47,
    "blackfathomdeeps": 48,
    "uldaman": 70,
    "gnomeregan": 90,
    "sunkentemple": 109,
    "thetempleofatalhakkar": 109,
    "templeofatalhakkar": 109,
    "razorfendowns": 129,
    "scarletmonastery": 189,
    "zulfarrak": 209,
    "blackrockspire": 229,
    "blackrockdepths": 230,
    "onyxiaslair": 249,
    "scholomance": 289,
    "zulgurub": 309,
    "stratholme": 329,
    "maraudon": 349,
    "ragefirechasm": 389,
    "moltencore": 409,
    "diremaul": 429,
    "blackwinglair": 469,
    "ruinsofahnqiraj": 509,
    "templeofahnqiraj": 531,
    "ahnqirajtemple": 531,
    "cityofdalaran": 2959,
    "thedrownedcity": 2970,
    "drownedcity": 2970,
    "blackmawhold": 2974,
    "alcazprison": 2994,
    "excavationsitewetlands": 2998,
    "ruinsoflordaeron": 2999,
    "shapersterrace": 3001,
    "kroldokstronghold": 3039,
    "thehallofthanes": 3065,
    "hallofthanes": 3065,
}


def build_dungeon_boe(
    qdb_root: str,
    wowaddons_dir: str,
    npcs: dict,
    items: dict,
    item_drops: dict,
    dungeons: dict,
    forever_dungeons: tuple,
    boss_drops: dict[int, dict[str, list[int]]],
    dict_to_list,
    bad_name_rx,
) -> tuple[dict[int, list[int]], dict[int, str], dict[str, int]]:
    """Build per-instance dungeon BoE / trash gear drop lists (`D.dungeonBoe`)."""
    bosses_by_inst = _read_canonical_bosses(wowaddons_dir)
    boss_items_by_inst: dict[int, set[int]] = {}
    for inst_id, inst_tbl in boss_drops.items():
        s: set[int] = set()
        for flat in inst_tbl.values():
            for k in range(0, len(flat), 2):
                s.add(flat[k])
        boss_items_by_inst[inst_id] = s

    # Map dungeon areaID -> canonical instID
    area_to_inst: dict[int, int] = {}
    for aid, ent in dungeons.items():
        nm = ent.get(1)
        if not isinstance(nm, str):
            continue
        iid_inst = NORM_DNAME_TO_INST.get(_norm(nm))
        if not iid_inst:
            continue
        area_to_inst[aid] = iid_inst
        for alt in dict_to_list(ent.get(2, {})):
            if isinstance(alt, int):
                area_to_inst[alt] = iid_inst
    for spec_d in forever_dungeons:
        iid_inst = NORM_DNAME_TO_INST.get(_norm(spec_d["name"]))
        if iid_inst:
            for z in spec_d["zos"]:
                area_to_inst.setdefault(z, iid_inst)

    # Map NPC -> set of instIDs where it spawns
    npc_insts: dict[int, set[int]] = {}
    inst_npcs: dict[int, set[int]] = {}
    for nid, row in npcs.items():
        if not isinstance(nid, int) or not isinstance(row, dict):
            continue
        sp = row.get(7)
        if not isinstance(sp, dict):
            continue
        iset = {area_to_inst[aid] for aid in sp.keys() if isinstance(aid, int) and aid in area_to_inst}
        if iset:
            npc_insts[nid] = iset
            for inst_id in iset:
                inst_npcs.setdefault(inst_id, set()).add(nid)

    # 1. AtlasLootClassic curated "Trash" / "Trash Mobs" gear drops per instance
    al_dir = os.path.join(qdb_root, "atlasloot")
    atlas_rates: dict[int, dict[int, float]] = {}
    for fn in ("droprate.lua", "droprate_override.lua"):
        p = os.path.join(al_dir, fn)
        if os.path.isfile(p):
            parsed = _parse_atlas_droprates(open(p, encoding="utf-8", errors="ignore").read())
            for nid, tbl in parsed.items():
                atlas_rates.setdefault(nid, {}).update(tbl)

    al_trash_by_inst: dict[int, dict[int, tuple[float, str]]] = {}
    data_path = os.path.join(al_dir, "data.lua")
    if os.path.isfile(data_path):
        al_txt = open(data_path, encoding="utf-8", errors="ignore").read()
        for m in re.finditer(r'data\["([^"]+)"\]\s*=\s*\{', al_txt):
            if m.group(1) == "WorldBosses":
                continue
            block, _ = _extract_brace_block(al_txt, m.end() - 1)
            im = re.search(r"\bInstanceID\s*=\s*(\d+)", block)
            if not im:
                continue
            inst_id = int(im.group(1))
            if inst_id not in bosses_by_inst:
                continue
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
                    if bname.lower() not in ("trash", "trash mobs"):
                        continue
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
                            if iid < 100 or iid in boss_items_by_inst.get(inst_id, ()):
                                continue
                            qrow = items.get(iid)
                            if not isinstance(qrow, dict) or qrow.get(12) not in (2, 4):
                                continue
                            cm = re.search(r"--\s*(.+)$", line)
                            cname = cm.group(1).strip() if cm else ""
                            pct = 0.0
                            in_nids = inst_npcs.get(inst_id, ())
                            dr_tbl = item_drops.get(iid)
                            for nid in in_nids:
                                if nid in atlas_rates and iid in atlas_rates[nid]:
                                    pct = max(pct, atlas_rates[nid][iid])
                                if isinstance(dr_tbl, dict):
                                    v = dr_tbl.get(nid)
                                    if isinstance(v, (int, float)):
                                        pct = max(pct, float(v))
                            prev = al_trash_by_inst.setdefault(inst_id, {}).get(iid)
                            if not prev or pct > prev[0]:
                                al_trash_by_inst[inst_id][iid] = (pct, cname)
                else:
                    pos += 1

    # 2. QuestieDB Forever pure-dungeon non-boss named gear (for Forever custom dungeons & Classic gaps like Deadmines/Maraudon)
    qdb_trash_by_inst: dict[int, dict[int, float]] = {}
    for iid, row in items.items():
        if not isinstance(iid, int) or not isinstance(row, dict):
            continue
        if row.get(12) not in (2, 4):
            continue
        # Skip vendor-sold items
        if dict_to_list(row.get(14, {})):
            continue
        nm = row.get(1)
        if not isinstance(nm, str) or not nm.strip() or bad_name_rx.search(nm):
            continue
        if RANDOM_SUFFIX_RX.search(nm.strip()):
            continue
        dnpcs = [n for n in dict_to_list(row.get(2, {})) if isinstance(n, int)]
        dr_tbl = item_drops.get(iid)
        all_n = set(dnpcs) | ({k for k in dr_tbl.keys() if isinstance(k, int)} if isinstance(dr_tbl, dict) else set())
        if not all_n or len(all_n) > 40:
            continue
        isets = [npc_insts.get(n) for n in all_n]
        if any(not s for s in isets):
            continue
        common = set.intersection(*isets)
        if len(common) != 1:
            continue
        inst_id = next(iter(common))
        if inst_id not in bosses_by_inst:
            continue
        if iid in boss_items_by_inst.get(inst_id, ()):
            continue
        if iid in al_trash_by_inst.get(inst_id, ()):
            continue
        # For Classic dungeons that already have curated AtlasLootClassic Trash lists (5+ items),
        # only append Forever-exclusive custom gear (iid >= 200000) so event/tribute/one-off drops don't clutter Classic Trash.
        if inst_id < 2000 and len(al_trash_by_inst.get(inst_id, ())) >= 5 and iid < 200000:
            continue
        pct = 0.0
        if isinstance(dr_tbl, dict):
            for nid in all_n:
                v = dr_tbl.get(nid)
                if isinstance(v, (int, float)):
                    pct = max(pct, float(v))
        qdb_trash_by_inst.setdefault(inst_id, {})[iid] = pct

    dungeon_boe: dict[int, list[int]] = {}
    boe_names: dict[int, str] = {}
    total_boe = 0
    for inst_id in sorted(bosses_by_inst.keys()):
        merged: list[tuple[int, str, int, float]] = []
        seen_names: set[str] = set()

        def push_item(iid: int, pct: float, fallback_nm: str = "") -> None:
            qrow = items.get(iid)
            qname = qrow.get(1) if isinstance(qrow, dict) else None
            nm = (qname.strip() if isinstance(qname, str) and qname.strip() else fallback_nm.strip())
            if not nm or bad_name_rx.search(nm):
                return
            nk = nm.lower()
            if nk in seen_names:
                return
            seen_names.add(nk)
            ilvl = qrow.get(9) if isinstance(qrow, dict) and isinstance(qrow.get(9), int) else 0
            merged.append((-ilvl, nm, iid, pct))
            boe_names.setdefault(iid, nm)

        for iid, (pct, cname) in sorted(al_trash_by_inst.get(inst_id, {}).items()):
            push_item(iid, pct, cname)
        for iid, pct in sorted(qdb_trash_by_inst.get(inst_id, {}).items()):
            push_item(iid, pct)

        if merged:
            merged.sort()
            flat: list[int] = []
            for _nilvl, _nm, iid, pct in merged[:40]:
                flat.append(iid)
                flat.append(int(round(pct * 10)) if pct > 0 else 0)
            dungeon_boe[inst_id] = flat
            total_boe += len(flat) // 2

    return dungeon_boe, boe_names, {
        "boe_insts": len(dungeon_boe),
        "boe_items": total_boe,
    }


def build_item_meta(
    items: dict,
    boss_drops: dict[int, dict[str, list[int]]],
    dungeon_boe: dict[int, list[int]],
) -> dict[int, tuple[int, int, int]]:
    """Build compact `[itemID] = (itemLevel, requiredLevel, classMask)` for dungeon items."""
    all_iids: set[int] = set()
    for inst_tbl in boss_drops.values():
        for flat in inst_tbl.values():
            for k in range(0, len(flat), 2):
                all_iids.add(flat[k])
    for flat in dungeon_boe.values():
        for k in range(0, len(flat), 2):
            all_iids.add(flat[k])

    out: dict[int, tuple[int, int, int]] = {}
    for iid in sorted(all_iids):
        row = items.get(iid)
        ilvl = row.get(9) if isinstance(row, dict) and isinstance(row.get(9), int) and row.get(9) > 0 else 0
        rlvl = row.get(10) if isinstance(row, dict) and isinstance(row.get(10), int) and row.get(10) > 0 else 0
        cls_mask = EXACT_CLASS_ITEM_MASK.get(iid, 0)
        if cls_mask == 0 and isinstance(row, dict) and row.get(12) == 4:
            sub = row.get(13)
            if sub == 7:      # Libram -> Paladin
                cls_mask = 2
            elif sub == 8:    # Idol -> Druid
                cls_mask = 256
            elif sub == 9:    # Totem -> Shaman
                cls_mask = 32
        if ilvl > 0 or rlvl > 0 or cls_mask > 0:
            out[iid] = (ilvl, rlvl, cls_mask)
    return out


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
