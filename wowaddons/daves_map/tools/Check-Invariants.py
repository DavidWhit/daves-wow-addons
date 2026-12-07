"""Static anti-regression checks for daves_map Objective Tracker & zone tracking.

Automatically invoked by Test-WowAddon.py (and Prepare-WowReview.py) via
check_invariants(addon_dir, add). Fails with an 'addon-invariant' error if a
change regresses any of the settled Objective Tracker contracts documented in
NOTES.md and .claude/skills/wow-forever-pitfalls/SKILL.md (Section 7).
"""

from __future__ import annotations

import os
import re


def _strip_lua_comments(text: str) -> str:
    """Strip Lua line comments while preserving line count and string literals."""
    out = []
    for line in text.splitlines():
        in_quote = None
        escaped = False
        cut = len(line)
        i = 0
        while i < len(line):
            ch = line[i]
            if in_quote:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == in_quote:
                    in_quote = None
            else:
                if ch in ("'", '"'):
                    in_quote = ch
                elif ch == "-" and i + 1 < len(line) and line[i + 1] == "-":
                    cut = i
                    break
            i += 1
        out.append(line[:cut])
    return "\n".join(out)


def _line_of(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1


def _extract_top_func(code: str, header_rx: str) -> tuple[str | None, int]:
    """Return (body_text, start_line) for a top-level Lua function matching header_rx."""
    m = re.search(header_rx, code, re.M)
    if not m:
        return None, 0
    start = m.start()
    start_line = _line_of(code, start)
    lines = code[start:].splitlines()
    # Top-level functions in Tracker.lua close with an unindented 'end' on column 0.
    for idx in range(1, len(lines)):
        if re.match(r"^end\b", lines[idx]):
            return "\n".join(lines[: idx + 1]), start_line
    return "\n".join(lines), start_line


def check_invariants(addon_dir: str, add) -> None:
    tracker_path = os.path.join(addon_dir, "Tracker.lua")
    focus_path = os.path.join(addon_dir, "Focus.lua")
    if not os.path.isfile(tracker_path):
        return

    raw_tracker = open(tracker_path, "r", encoding="utf-8-sig", errors="replace").read()
    code = _strip_lua_comments(raw_tracker)
    checked = 0

    # 1. QuestInZone must pass ignoreWaypoints = true and stay strictly Blizzard-only (no QuestieDB dependencies).
    checked += 1
    qiz_body, qiz_line = _extract_top_func(code, r"^local\s+function\s+QuestInZone\s*\(")
    if not qiz_body:
        add("error", "addon-invariant", "Tracker.lua", 1, "Missing QuestInZone(); cannot verify zone-tracking invariants.")
    else:
        if not re.search(r"\b(?:QuestUiMapID|GetQuestUiMapID)\s*\([^,)]+,\s*true\s*\)", qiz_body):
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                qiz_line,
                "QuestInZone() must call QuestUiMapID(q, true) / GetQuestUiMapID(q, true) so cross-zone travel waypoints never falsely match the current zone.",
            )
        checked += 1
        qdb_hit = re.search(r"\b(ns\.DATA|D\.obj|D\.map|D\.endp|PinsOfQuest|QuestPin)\b", qiz_body)
        if qdb_hit:
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                qiz_line,
                f"QuestInZone() must use Blizzard live Quest Log / World Map APIs only (found forbidden QuestieDB reference '{qdb_hit.group(1)}').",
            )

    # 2. Live multi-zone POI lookup (C_QuestLog.GetQuestsOnMap) excluding starts and map indicators.
    checked += 1
    poi_fn, poi_line = _extract_top_func(code, r"^local\s+function\s+BuildBlizzQuestsOnMap\s*\(")
    if not poi_fn or "C_QuestLog.GetQuestsOnMap" not in poi_fn:
        add(
            "error",
            "addon-invariant",
            "Tracker.lua",
            poi_line or 1,
            "Tracker.lua must query C_QuestLog.GetQuestsOnMap across current-zone maps (BuildBlizzQuestsOnMap) so multi-zone quests with objectives in the current zone stay tracked.",
        )
    else:
        if "isQuestStart" not in poi_fn or "isMapIndicatorQuest" not in poi_fn:
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                poi_line,
                "BuildBlizzQuestsOnMap() must filter out isQuestStart and isMapIndicatorQuest entries.",
            )

    # 3. Normalized zone-header fallback (strips optional leading 'the ') used in QuestInZone.
    checked += 1
    norm_fn, norm_line = _extract_top_func(code, r"^local\s+function\s+NormZoneName\s*\(")
    if not norm_fn or not re.search(r'\^the%s\+', norm_fn):
        add(
            "error",
            "addon-invariant",
            "Tracker.lua",
            norm_line or 1,
            "NormZoneName() must strip optional leading 'the ' (^the%s+) so headers like 'The Hinterlands' match 'Hinterlands'.",
        )
    if qiz_body and not re.search(r"not\s+readyNow\s+and\s+HeaderMatchesZone\s*\(", qiz_body):
        add(
            "error",
            "addon-invariant",
            "Tracker.lua",
            qiz_line,
            "QuestInZone() must keep the non-ready HeaderMatchesZone() fallback so unindexed/objective-less quests in the current zone stay tracked.",
        )

    # 4. LogQuests must also scan C_QuestLog.GetNumQuestWatches() for collapsed Quest Log headers.
    checked += 1
    lq_fn, lq_line = _extract_top_func(code, r"^local\s+function\s+LogQuests\s*\(")
    if not lq_fn or "GetNumQuestWatches" not in lq_fn:
        add(
            "error",
            "addon-invariant",
            "Tracker.lua",
            lq_line or 1,
            "LogQuests() must scan C_QuestLog.GetNumQuestWatches() in addition to GetNumQuestLogEntries() so watched quests under collapsed Quest Log headers are never missed.",
        )

    # 5. TrackZoneQuests must run two-pass: RemoveQuestWatch strictly before AddQuestWatch.
    checked += 1
    tz_fn, tz_line = _extract_top_func(code, r"^local\s+function\s+TrackZoneQuests\s*\(")
    if not tz_fn:
        add("error", "addon-invariant", "Tracker.lua", 1, "Missing TrackZoneQuests(); cannot verify two-pass zone tracking.")
    else:
        rem_m = re.search(r"\bRemoveQuestWatch\s*\(", tz_fn)
        add_m = re.search(r"\bAddQuestWatch\s*\(", tz_fn)
        if not rem_m or not add_m or rem_m.start() > add_m.start():
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                tz_line,
                "TrackZoneQuests() must remove out-of-zone quests (Pass 1: RemoveQuestWatch) BEFORE adding current-zone quests (Pass 2: AddQuestWatch) so MAX_QUEST_WATCHES is never starved.",
            )
        else:
            between = tz_fn[rem_m.end() : add_m.start()]
            if not re.search(r"\bfor\b", between):
                add(
                    "error",
                    "addon-invariant",
                    "Tracker.lua",
                    tz_line,
                    "TrackZoneQuests() must separate RemoveQuestWatch and AddQuestWatch into two distinct loops (remove pass first, add pass second).",
                )
        if "manualUnwatched" not in tz_fn:
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                tz_line,
                "TrackZoneQuests() must respect per-quest syncState.manualUnwatched when adding quests in Pass 2.",
            )
        if add_m:
            pass2_head = tz_fn[max(0, add_m.start() - 260) : add_m.start()]
            if re.search(r"\bnot\s+(?:db\.)?pinned\s*\[", pass2_head):
                add(
                    "error",
                    "addon-invariant",
                    "Tracker.lua",
                    tz_line,
                    "TrackZoneQuests() Pass 2 must NOT gate AddQuestWatch behind 'not pinned[q]' (stale pins would permanently block tracking an in-zone quest).",
                )
    checked += 1
    if re.search(r"\b(?:ns\.)?db\.pinned\b", code):
        add(
            "error",
            "addon-invariant",
            "Tracker.lua",
            1,
            "Tracker.lua must store pinned quests per-character (daves_mapCharDB.pinned / ns.pinned), never account-wide ns.db.pinned.",
        )

    # 6. QUEST_WATCH_LIST_CHANGED must record per-quest manualUnwatched and NEVER cancel queuedZone.
    checked += 1
    qw_fn, qw_line = _extract_top_func(code, r"^events\.QUEST_WATCH_LIST_CHANGED\s*=\s*function\s*\(")
    if not qw_fn:
        add("error", "addon-invariant", "Tracker.lua", 1, "Missing events.QUEST_WATCH_LIST_CHANGED handler.")
    else:
        if not re.search(r"manualUnwatched\s*\[[^\]]+\]\s*=\s*true", qw_fn):
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                qw_line,
                "QUEST_WATCH_LIST_CHANGED must record manual untracks per-quest in syncState.manualUnwatched[q] = true.",
            )
        if re.search(r"\bqueuedZone\s*=\s*(?:false|nil)\b", qw_fn):
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                qw_line,
                "QUEST_WATCH_LIST_CHANGED must NEVER cancel queuedZone (that drops zone tracking for every other quest in the zone).",
            )

    # 7. Trailing-edge QUEST_POI_UPDATE + QUEST_LOG_UPDATE + ADDON_LOADED event coverage.
    checked += 1
    poi_ev, poi_ev_line = _extract_top_func(code, r"^events\.QUEST_POI_UPDATE\s*=\s*function\s*\(")
    if not poi_ev or not re.search(r"\bQueue\s*\(\s*true\b", poi_ev):
        add(
            "error",
            "addon-invariant",
            "Tracker.lua",
            poi_ev_line or 1,
            "events.QUEST_POI_UPDATE must queue a zone sync via Queue(true, ...) for trailing-edge POI catch-up.",
        )
    for ev_name in ("QUEST_POI_UPDATE", "QUEST_LOG_UPDATE", "ADDON_LOADED"):
        if f'"{ev_name}"' not in code and f"'{ev_name}'" not in code:
            add(
                "error",
                "addon-invariant",
                "Tracker.lua",
                1,
                f"Tracker.lua must register {ev_name} so late server hydration / Objective Tracker startup cannot drop zone tracking.",
            )

    # 8. Focus.lua Dungeon Quests bucket parity with Tracker.lua.
    checked += 1
    if os.path.isfile(focus_path):
        focus_code = _strip_lua_comments(open(focus_path, "r", encoding="utf-8-sig", errors="replace").read())
        if "buckets.dungeon" not in focus_code or "DungeonInfoForQuestID" not in focus_code:
            add(
                "error",
                "addon-invariant",
                "Focus.lua",
                1,
                "Focus.lua CollectTrackerQuests() must keep unwatched in-progress dungeon quests in buckets.dungeon via DungeonInfoForQuestID to stay aligned with Tracker.lua.",
            )

    add("info", "addon-invariant", "Tracker.lua", 0, f"Verified {checked} Objective Tracker & zone-tracking invariants.")
