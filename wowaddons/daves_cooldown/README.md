# Dave's Cooldown (`daves_cooldown`)

Directional cooldown timeline for **WoW: Forever** (`Interface 16001`) showing standard World of Warcraft skill icons gliding smoothly toward `0`, fading in from the far end, shrinking and stacking cleanly when cooldowns collide or share a timer, fading off smoothly when ready, and optionally displaying user-selected **Ready Skills** icons docked on any side (`Left`, `Top`, `Right`, `Bottom`) of the cooldown bar.

All placement, resizing, and settings live exclusively in **Blizzard's Edit Mode** (no `Esc > Options > AddOns` page), and the cooldown meter automatically fades out and hides completely whenever no cooldowns are active.

## Features

- **Directional timeline (`Right to Left` default):** Icons fade in smoothly from the entry end, glide toward `0` with frame-rate-independent sub-pixel damping, and fade off cleanly (`0.35s`) as they become ready. Supports all 4 directions (`Right to Left`, `Left to Right`, `Bottom to Top`, `Top to Bottom`).
- **Separate track bar & time scale toggles:** Independently toggle **`Show track bar`** (the translucent track strip and `0` line) and **`Show time scale`** (the `0 / 5s / 15s / 30s / 60s` tick marks and labels) right in Edit Mode.
- **Auto-hidden meter when idle:** Outside Edit Mode (and `/cooldown test`), the cooldown meter fades in smoothly only when at least one cooldown is visible and fades out completely (pausing `OnUpdate` for zero idle CPU) whenever no cooldowns are running.
- **Shared / overlapping cooldown shrink-and-stack:** When two or more skills share a cooldown or converge on the timeline, their icons smoothly shrink (with proportionally scaled timer text) and stack neatly across the track so every skill remains readable simultaneously, then expand back smoothly once clear.
- **Docked Ready Skills tray (`Left`, `Top`, `Right`, `Bottom`):**
  - Pick any spells, items, or equipped trinkets to watch per character via **`Manage ready skills...`** in Edit Mode (or `/cooldown ready`), using one-click toggling from a searchable scrollable grid of your Action Bars / Spellbook / Trinkets or drag-and-drop.
  - Watched skills stay locked in your exact configured order (`1, 2, 3...` left-to-right on horizontal bars, top-to-bottom on vertical bars): full color when ready (ignoring 1.5s GCD and resource cost like rage/mana, and staying ready while a multi-charge spell still has >= 1 charge) and desaturated/greyed out in place while on cooldown (or when a watched consumable reaches `0`).
  - Automatically clears horizontal bottom or vertical right time-scale labels when docked on those sides.
- **Standard WoW skill icons:** Renders each ability/trinket's native Blizzard icon inside a crisp beveled frame (`Media/IconFrame.tga`).
- **Combat & secret-safe on WoW: Forever:** Uses `NeverSecret` `isActive`/`isOnGCD` flags alongside `LuaDurationObject` + `C_CurveUtil.CreateCurve()` feeding `StatusBar:SetValue`, `Region:SetAlpha`, and `C_DurationUtil.CreateDurationTextBinding()`, so icons, timers, ready fade-offs, and Ready Skills continue working inside restricted combat/instance contexts without Lua errors.

## Edit Mode Settings

Open **Esc > Edit Mode** and click **Dave's Cooldown**:

- **Direction:** `Right to Left`, `Left to Right`, `Bottom to Top`, `Top to Bottom`
- **Track length:** `160`–`700` px (or drag the bottom-right resize corner)
- **Icon size:** `24`–`64` px
- **Scale:** `0.50`–`2.00` (preserves screen center)
- **Max time (s):** `10`–`180` seconds visible across the bar
- **Show track bar:** Toggle the translucent track strip and `0` ready line
- **Show time scale:** Toggle the time tick marks and second/minute labels
- **Show timer text:** Remaining time label on each cooldown icon
- **Tracked skills:** `Action Bars` (default), `Spellbook`, or `Both`
- **Track equipped trinkets:** Toggle inventory slots 13 & 14 (default on)
- **Show ready skills:** Show watched skill icons in a fixed order beside the cooldown bar, greying them out while on cooldown
- **Ready position:** `Left`, `Top`, `Right`, `Bottom`
- **Ready icon size:** `20`–`64` px
- **Manage ready skills...:** Opens the per-character Ready Skills picker (click icons to toggle, drag-and-drop spells/items/macros, drag watched icons directly to any slot or select one and click `<` / `>` to reorder, right-click to remove)
- **Reset position and size:** Restores defaults (right-clicking the frame in Edit Mode does the same)

## Slash Commands

All layout and bar settings live in Edit Mode; `/cooldown` (alias `/davescooldown`) provides quick helpers:

```text
/cooldown          print Edit Mode instructions and available commands
/cooldown ready    open the per-character Ready Skills picker (also lets you drag from Spellbook/Bags)
/cooldown test     run a 15-second live preview outside Edit Mode (run again to stop)
/cooldown status   print the live ready/cooldown status of every watched skill
/cooldown reset    reset frame position, size, and scale to defaults
/cooldown version  print the loaded addon version
```

## File Layout

| File | Responsibility |
| --- | --- |
| `daves_cooldown.toc` | Interface `16001`, SavedVariables `daves_cooldownDB`, bottom-up module load order |
| `Core.lua` | Namespace constants, direction & ready-position specs, SavedVariables defaults & `trackStyle` migration, `GetCharKey()`, event hub, `PLAYER_LOGIN` version print, `/cooldown` helper |
| `EditModeDialog.lua` | Unmodified kit shared Edit Mode dialog, selection chrome, and magnetic snapping |
| `Tracker.lua` | Single owner of action bar / spellbook / trinket sources, spell-rank & cross-source cooldown deduplication, per-character watched Ready Skills list, candidate catalog, readable + secret cooldown state, and secret expiry polling |
| `ReadyTray.lua` | Docked Ready Skills icon bar (`Left` / `Top` / `Right` / `Bottom` of the cooldown bar) with time-scale label clearance and Edit Mode preview |
| `ReadyPicker.lua` | Translucent HUD Edit Mode styled per-character Ready Skills picker (drag-and-drop drop zone, watched strip, filter box, scrollable 8x4 skill grid with `MinimalScrollBar`) |
| `Timeline.lua` | Main frame, smooth auto-hiding track/scale, direct sub-pixel damped positioning + secret-safe `StatusBar`/`Curve` fallback, overlap shrink-and-stack solver, icon pool, and Edit Mode live preview |
| `EditMode.lua` | Exclusively Edit Mode drag, corner resize grip, and settings dialog wiring |
| `tools/Make-CooldownMedia.py` | Procedural stdlib-only Python generator for `Media/IconFrame.tga` |
