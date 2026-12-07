# Dave's Stance Bars (`daves_stancebars`)

Per-character stance and Dual Spec action bar swapper for **WoW: Forever** (`Interface: 16001`).

By default, WoW only swaps **Action Bar 1** when you change Warrior stance, Druid form, Rogue stealth, Priest shadowform, or Paladin aura. `daves_stancebars` lets you swap **Action Bars 2 through 8** right alongside Bar 1 — **instantly, even mid-combat** — while keeping your existing Blizzard Edit Mode positions, scales, and keybinds, and lets you save/restore per-stance skill layouts separately for **Primary** and **Secondary Dual Spec**.

## Features

- **Per-Character & Dual Spec Profiles (`daves_stancebarsCharDB`)**: Every character stores its own bar mappings and saved 12-slot skill snapshots, split cleanly between Primary Spec and Secondary Spec (`C_SpecializationInfo.GetActiveSpecGroup()` / `ACTIVE_TALENT_GROUP_CHANGED`).
- **Instant Mid-Combat Swapping (Blizzard Bars 2-8)**: Uses a taint-free `SecureHandlerStateTemplate` + `RegisterStateDriver` (`[form:1]..[form:N]`) that switches `actionpage` on each enabled Blizzard bar's buttons securely inside WoW's restricted environment. Icons, cooldowns, charges, proc glows, range indicators, drag-and-drop, and keybinds all work natively mid-combat.
- **1-Click Auto-Assign Free Bars**: Automatically assigns unused/hidden Blizzard bars (Bars 6-8) and hidden Extra Page 2 (slots 13-24) to each stance without colliding with your visible bars.
- **Saved Skill Layouts & Visual 12-Slot Editor**:
  - Save and restore full 12-slot layouts (spells, macros by name, items, mounts, equipment sets, flyouts) per bar, per stance, and per Dual Spec.
  - Drag spells, macros, or items directly onto the 12-slot strips inside `/stancebars` (out of combat), left-click to pick up, or right-click to clear — or simply change stance in-game and drag straight onto your normal Blizzard action bar.
  - Copy a bar's skills from one stance to another in one click.
  - Optional **Saved Layout Only (Out of Combat)** overflow mode if you configure more bar-stance combinations than WoW's 8 free server pages.
  - Optional **Auto-Load Spec** automatically restores the active spec's saved stance layouts onto their backing pages when switching Dual Spec out of combat.

## Commands

| Command | Action |
| --- | --- |
| `/stancebars` or `/dsb` | Open or close the Dave's Stance Bars configurator window |
| `/stancebars status` | Print active stance, spec, and number of swapped bars |
| `/stancebars save` | Snapshot all enabled bars for your current stance into the active spec |
| `/stancebars load` | Restore all saved stance layouts for the active spec (out of combat) |
| `/stancebars options` | Open `Esc > Options > AddOns > Dave's Stance Bars` |
| `/stancebars version` | Print addon version |

## Quick Start

1. Open `/stancebars` (or click `Dave's Stance Bars` in the minimap Addon Compartment).
2. Click any Blizzard bar (`Bar 2`..`Bar 8`) and check **Swap Action Bar N on stance change** (or right-click bars in the top strip).
3. Click **Auto-Assign Free Bars** so each stance gets a clean hidden backing page (tip: keep backing bars like Bar 6-8 unchecked in `Esc > Options > Action Bars` so they stay hidden as storage).
4. Arrange your skills for each stance (either directly on your Blizzard bar while in that stance, or by dragging spells/macros/items onto the 12-slot strips in `/stancebars`), then click **Save** on each stance so your Dual Spec snapshots stay backed up.
5. Switch stances mid-combat — all enabled bars swap instantly!

## Files

| File | Responsibility |
| --- | --- |
| `Core.lua` | Per-character `daves_stancebarsCharDB` init, event hub, slash commands, Addon Compartment, dialog chrome helper |
| `Catalog.lua` | Pure read-only metadata for Blizzard Bars 2-8, server action pages, live stance/form & Dual Spec queries, and slot inspection |
| `LayoutStore.lua` | Per-spec profile ownership, Auto-Assign free page allocator, 12-slot snapshot/diff-restore/copy, and direct slot drag/clear |
| `SwapEngine.lua` | Secure `SecureHandlerStateTemplate` stance state driver, combat lockdown queueing, Dual Spec auto-load, and OOC overflow handler |
| `ConfigCards.lua` | Reusable UI primitives, interactive 12-slot action strips, and pooled stance cards |
| `ConfigUI.lua` | Deferred `HIGH`-strata HUD config window with spec switcher, bar toggles, and scrollable stance cards |
| `Options.lua` | Synced `Esc > Options > AddOns > Dave's Stance Bars` settings panel |
