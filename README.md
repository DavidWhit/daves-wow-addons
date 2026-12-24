# Dave's WoW Addons

World of Warcraft addons for **WoW: Forever** (Interface `16001`), plus the toolkit (`wow-addon-kit`) used to scaffold, validate, review, debug, and link them.

## Contents

| Folder | What it is |
| --- | --- |
| [`wowaddons/daves_balls`](wowaddons/daves_balls) | **Dave's Balls**: Diablo-style health and power orbs with sloshing liquid, cursor glare, optional animated bottom holders, orb bobbing, light-driven cast shadows, and 3D swirling dust motes with selectable orbit patterns (`Auto`, `Halo Ring`, `Twin Helix`, `Figure-8`, `Vortex`, `Atom Shells`, `Chaos`), rotation, spread, true sphere-rim occlusion, curved comet tails, and independent shimmering dust trails (`v0.2.7`) |
| [`wowaddons/daves_battletext`](wowaddons/daves_battletext) | **Dave's Battle Text**: optimized WoW: Forever scrolling battle text with 20 curated non-serif built-in fonts (17 bundled static non-serif SIL OFL / Apache 2.0 combat fonts — including `Orbitron Future`, `DynaPuff Bubble`, and `Silkscreen Pixel` — + 3 WoW client fonts + LibSharedMedia-3.0, selectable independently per lane in `/dbt`, Edit Mode, and `Esc > Options > AddOns`), 5 movable Edit Mode lanes, 6 box-fitted zero-overlap animation styles (`Scroll`, `Fountain`, `Left Arc`, `Right Arc`, `Pop`, `Horizontal`) with box-size-adaptive timing, independent smooth `Transition In` / `Transition Out` effects (or `Off`), target-accurate skill icons (`SpellMatch.lua`: target-bound player/pet/external cast & channel tracking, active DoT/HoT aura matching, equipped shield icon with `-<taken> - (<mitigated>)` incoming blocks, and honest melee/school fallback icons), 26 clickable spell-school & category colors (`/dbt colors`), full `daves_sack` window styling (`Dark`, `Light paper`, `Dark paper`, `Marble`, `Rock`, scale & opacity), automatic Blizzard default FCT hiding with CVar snapshot/restore, smart rapid-hit merging, proc/vital/loot alerts, and a translucent brass `/dbt last` fight breakdown via `C_DamageMeter` (`v0.2.17`) |
| [`wowaddons/daves_castbar`](wowaddons/daves_castbar) | **Dave's Cast Bar**: animated player cast bar with 21 looks — 7 elements, 4 gathering & 7 crafting professions, Disenchant, First Aid, and Plain (`v0.6.2`) |
| [`wowaddons/daves_chat`](wowaddons/daves_chat) | **Dave's Chat**: movable wide-screen chat dock (`Chat`, `Combat Log`, `General`) with an auto-closing collapsible left tab list, bordered inner chat pane, `Text direction`, and frosted-glass `Faint` mode (`v0.3.11`) |
| [`wowaddons/daves_cooldown`](wowaddons/daves_cooldown) | **Dave's Cooldown**: Edit Mode-only directional cooldown timeline (`Right to Left` default, plus `Left to Right`, `Bottom to Top`, `Top to Bottom`) with independent `Show track bar` / `Show time scale` toggles, auto-hidden idle meter, shared/overlapping shrink-and-stack, and an optional fixed-order per-character **Ready Skills** icon tray docked on the `Left`, `Top`, `Right`, or `Bottom` that greys skills out while on cooldown (`v0.5.2`) |
| [`wowaddons/daves_map`](wowaddons/daves_map) | **Dave's Map**: single unified movable HUD Edit Mode windowed, opaque map & merged Quest Log / Quest Text window (`[ Map Column (dropdown nav + full-height edge-to-edge OpenMap and cover-fitted non-stitched maps with no inner map border) \| Vertical Splitter \| Middle 46px Tab Rail (Base / Tracker & Log / Zone / Dungeon / Gathering / Dungeon Items) \| Right Content Pane ]`, 2D ghost-outline resize with overflow panel growth, unified scale, moved Blizzard map tracking filters, native `MinimalScrollBar`, gold on-quest / green selected highlights, drill-in Quest Text with Objective Tracker link-in, strict per-character completion with `/dmap check`, sortable 4-column `Quest \| Starter \| Lvl \| XP` grids, independent symmetric Selected-vs-Auto Zone & Dungeon/Raid dropdown selectors (live inside-dungeon detection, strictly single-dungeon `Dungeon: <Name>` tab & `1..lastDungIdx` chain capping, plain map reopen defaulting to character `Tracker & Log`, tab-relative map syncing, and `"Load the zone in view"` governing Auto mode only), always-on Base POI layers across all tabs, bottom-center minimizable Zone & Coordinates banner with a structured multi-column per-zone **gathering materials table** (`Ore \| Herbs \| Skin \| Fish` columns across 49 Forever zones with tinted header strip, vertical dividers, and balanced responsive widths, collapsible to a compact `+ Map Info` brass pill, with an optional filter to only your character's learned gathering professions), dedicated **`Gathering`** tab (`Mining`/`Herbalism`/`Skinning`/`Fishing` skill pills + `Clusters: ON/OFF` toggle + per-skill material type dropdown + clean 1-line material rows showing harvest skill requirements like `Rich Thorium (275)` colored live against your learned skill and each type's zones as a collapsible sub-category with clickable zone rows & live search, paired with toggleable soft watercolor **painted farming node clusters** for high-density Mining, Herbalism, and Fishing hotspots directly on the world map with hover material tooltips and Shift/Ctrl-click waypoints), and **`Dungeon Items`** tab (dungeon gate icon, top class selector pills for `All` + 9 classes, dungeon/raid filter dropdown, quick `Lvl ^/v` sort pill, 18 collapsible equipment & weapon slot sections with weapon slots sub-categorized by weapon type, Boss & BoE drop labels, live search, paced item caching with instant no-`"Retrieving item information"` tooltips, Shift-click linking, and click-to-open dungeon map / highlight boss), dungeon quest header status markers (`Ready` / `In Log` / `On Chain` / `In Chain`) with a dedicated auto-expanded **`On Chain Quests`** section (track checkboxes, live objective tooltips & in-place Quest Text in both Full and Minimal modes), dungeon-only quest map filtering with locked cross-zone starter browsing, bottom-of-list bosses grouped by boss name with aligned 4-column `Item \| Type \| Lvl \| Drop` Classic/Forever drop tables, on-map `DungeonSkull` boss & `VignetteKillElite` rare spawn markers with non-overlapping labels, live Dungeon Journal floor maps & boss pin positions prioritized inside the dungeon view (with OpenMap fallback), Dungeon-tab auto-swap & **`Dungeon Map` / `World Map`** toggle pill, smooth dark-shadow unexplored area shading (configurable via `Unexplored areas` in Map Settings / Base / Esc Options), direct top-bar `Tracked`/`All` (on `Tracker & Log`, with collapsible per-zone sub-categories under `Quest Log` in `All` mode) & `Minimal`/`Full` toggles right of Search, collapsible **`Dungeon Quests`** & **`Ready to Turn In`** Objective Tracker categories + multi-zone objective-aware zone quest tracker, interactive **Ports & Zeppelins** (boats, zeppelins & Zephras Isle airships under `Base > Locations & Travel` with cyan hover route lines & click-to-jump), optional soft-interact harvest node shimmer, and OpenMap `v0.8.18` seamless world & dungeon maps with pre-baked Continent-to-Zone `MapZones\` transitions & hand-painted `MapGapFill\` terrain (`v0.9.75`; companion addons `daves_map_data` & `daves_map_textures`)) |
| [`wowaddons/daves_map_data`](wowaddons/daves_map_data) | **Dave's Map (data)**: QuestieDB Forever pins, objectives, turn-ins, quest item rewards, per-zone gathering materials (`D.gather`), painted high-density gathering node farming clusters (`D.gatherClusters`), dungeons, quest chains, Classic/Forever dungeon boss loot tables (`D.bossDrops`), dungeon BoE/trash drops (`D.dungeonBoe`), and pre-baked item-level/req-level/class-mask metadata (`D.imeta`) for `daves_map` (`Update-MapData.py` + `boss_loot.py` + `gather_clusters.py`) |
| [`wowaddons/daves_map_textures`](wowaddons/daves_map_textures) | **Dave's Map (textures)**: OpenMap `v0.8.18` seamless world & dungeon map art and data tables for `daves_map` (`Update-MapTextures.py`) |
| [`wowaddons/daves_outofmyway`](wowaddons/daves_outofmyway) | **Dave's Out Of My Way**: Edit Mode Need/Greed loot-roll mover and never-collapsed buff frame (`v0.1.5`) |
| [`wowaddons/daves_plater`](wowaddons/daves_plater) | **Dave's Plater**: optimized WoW: Forever nameplate replacement with a compact `680x560` top-tabbed Plater-parity configuration suite matching `daves_sack` UI styling (`Dark`/`Light paper`/`Dark paper`/`Marble`/`Rock`, `50%`–`150%` scale, `20%`–`100%` opacity), click-to-configure live preview (`Left-click` edit section / `Right-click` pick color), 31 clickable per-section colors, per-unit Enemy/Friendly layouts, 5 TGA bar styles, 20 curated non-serif fonts (+ LSM), Health Cutaway trail, Target/Focus/Mouseover emphasis, 4-state Tank/Off-Tank/DPS threat, Execute glow, secret-safe raid target markers, draining cast/channel bars, combat-secret-safe `CustomAuraContainerTemplate` dual-row auras with blacklist/whitelist, Custom NPC & Cast Colors, Profiles/Presets/Export-Import, and full Forever CVars (`v0.2.9`) |
| [`wowaddons/daves_sack`](wowaddons/daves_sack) | **Dave's Sack**: all-in-one HUD Edit Mode bag replacement with collapsible categories or an optional "One big bag" slot grid, reagent-bag & ammo-bag routing + post-Sort sweep, matching gold toolbar icons (sort, settings gear, trash/delete, and auction gavel), local Auction House price cache & companion **Market Analysis & Insights** window (global search bar + **Margin**, **Scarce**, **Professions**, **Bag Advisor**, and **Bait & Snipe** with **Counter-Snipe Top 50** radar), and taint-safe secure controls (`v1.7.46`) |
| [`wowaddons/daves_stancebars`](wowaddons/daves_stancebars) | **Dave's Stance Bars**: per-character Dual Spec & stance action bar swapper for Blizzard Action Bars 2–8 with instant mid-combat secure page swapping, per-stance Action Bar 1 save/load backup, one-click Save All / Load All Saved, 1-click Auto-Assign Free Bars, Dual Spec auto-load, and interactive 12-slot drag/drop strips in `/stancebars` (`v0.1.3`) |
| [`wowaddons/daves_swap`](wowaddons/daves_swap) | **Dave's Swap**: clean-room WoW: Forever-only (`16001`) layer & shard swapper and host with passive GUID shard detection, 10-swaps/hour per-zone pip tracker, Forever combat/death/flight/camp/queue & proximity rules, native `"DavesSwap"` protocol + optional rule-compliant `"LayerSwap"` peer compatibility, zone `/who` host discovery, immediate decline/cancel spinner stop, fast reliable auto-leave (`0.5s` default / `0.0s` Instant), hosted-guest status & 1-click Kick Guest, Edit Mode compact Mini Bar, translucent brass/gold `/swap` panel, and zero global taint (`v0.1.3`) |
| [`wowaddons/daves_frames/tools`](wowaddons/daves_frames/tools) | Standalone `16:9` UV stencil & layered AI target-frame painting/packing toolkit (`Build-FrameTemplate.py`, `Pack-FrameTemplate.py`, `template/PAINT-LAYERS.md`) |
| [`wow-addon-kit`](wow-addon-kit) | Plugin (`wow-forever-addons`) and Python CLI toolkit for scaffolding, static API/secret/taint validation, review packets, in-game error/taint inspection, and linking |

## The addons

### Dave's Cast Bar (`daves_castbar`)

An animated cast bar that replaces Blizzard's. Each spell gets one of 21 looks, and every cast is different: seven elements (`frost`, `fire`, `shadow`, `nature`, `lightning`, `arcane`, `holy`), four gathering professions (`fishing`, `herbalism`, `mining`, `skinning`), seven crafting professions (`smelting`, `blacksmithing`, `alchemy`, `tailoring`, `leatherworking`, `engineering`, `enchanting`), `disenchant`, `firstaid`, and Blizzard's `plain` bar — picked automatically from the spell or its recipe. Framed or borderless, square, soft or rounded corners, flat or bevelled.

![Dave's Cast Bar: every look](docs/images/daves_castbar.png)

```text
/castbar                 options
/castbar test fishing    play a pretend cast of one look (frost, fire, shadow, nature, lightning, arcane, holy, fishing, herbalism, mining, skinning, smelting, blacksmithing, alchemy, tailoring, leatherworking, engineering, enchanting, disenchant, firstaid, plain)
/castbar set frost       right after casting a spell: always give that spell this look (/castbar set auto undoes it)
/castbar unlock          move and resize the bar outside Edit Mode (/castbar lock, /castbar reset)
```

In Edit Mode, drag the bar to move it (snaps like Blizzard's frames), drag its corner to resize it, and click it for settings. More in [its README](wowaddons/daves_castbar/README.md).

### Dave's Balls (`daves_balls`)

Diablo-style health and power orbs, with swirling liquid that sloshes while you move and glass that catches the light from your cursor.

![Dave's Balls: a health orb and a power orb](docs/images/daves_balls.png)

```text
/balls                   options (/davesballs alias)
/balls holder <variant>  set bottom holder for both orbs (none, chalice, arcane, sanctum)
/balls unlock            drag the orbs anywhere; left- or right-click one for settings (/balls lock when done)
/balls reset             put both orbs back
```

In Edit Mode, left- or right-click an orb for its own settings: liquid and accent colours, compact **Orb text** (`Off`, `Numbers`, `Percent`, `Both`), the accent pattern, optional per-orb bottom holder (**Gilded Chalice**, **Arcane Cradle**, or **Sanctum Lotus**), **Bob intensity** (`Off` / `5%`–`100%`), **Cast shadow** (driven by the cursor light hitting the orb), and 3D **Swirling dust** with true sphere-rim occlusion (**Orbit pattern**: `Auto`, `Halo Ring`, `Twin Helix`, `Figure-8`, `Vortex`, `Atom Shells`, `Chaos`; **Particle count** `Off` / `2`–`40`, **Dust speed**, **Pattern rotation** `-180` to `+180 deg`, **Particle spread** `0%`–`100%`, **Trail style** `Off` / `Tails` / `Dust` / `Both` for independent curved comet tails and shimmering **Dust trails**, and **Tail length**). The orbs can also hide Blizzard's player frame and work like it: left-click targets you, right-click opens your menu. More in [its README](wowaddons/daves_balls/README.md).

### Dave's Chat (`daves_chat`)

Movable, resizable wide-screen chat dock (`Chat`, `Combat Log`, `General`) with a header eye button to show or hide an auto-fitted scrollable left-side tab list (which also closes automatically back to full-width chat when your mouse leaves the window), a bordered inner chat frame with a pixel-aligned input box, selectable `Text direction` (`Bottom` stock default or `Top` newest-first), `Faint` mode (chrome fades down to a translucent frosted-glass backing on the chat section only, with `Faint glass` strength slider, `Faint glass color` picker, and auto-fade to `0` when old messages fade out until a new message arrives), Default Window tab selection, and collapse-to-bubble icon.

```text
/daveschat               open Window Settings
/daveschat chat          open Blizzard's Chat Settings
/daveschat tabs          reapply the default Chat / Combat Log / General tab layout
/daveschat reset         reset window position
```

More in [its README](wowaddons/daves_chat/README.md) and [NOTES.md](wowaddons/daves_chat/NOTES.md).

### Dave's Cooldown (`daves_cooldown`)

Directional cooldown timeline configured exclusively in Blizzard's Edit Mode. Automatically fades out and hides the meter when no cooldowns are active, displays standard WoW skill icons (from your action bars, spellbook, and equipped trinkets, skipping GCD) gliding smoothly via sub-pixel damping along a chosen direction (`Right to Left` by default where left is `0`, plus `Left to Right`, `Bottom to Top`, and `Top to Bottom`), offers independent `Show track bar` and `Show time scale` toggles, smoothly shrinks and stacks overlapping or shared-cooldown skills so every icon stays visible, fades in from the far end, and fades off cleanly when ready at `0`. Includes an optional per-character **Ready Skills** icon tray (configured via `Manage ready skills...` in Edit Mode or `/cooldown ready`) docked on the `Left`, `Top`, `Right`, or `Bottom` of the cooldown bar that keeps watched skills locked in your chosen order, showing them in full color when ready and greyed out in place while on cooldown.

```text
/cooldown          show Edit Mode instructions (/davescooldown alias)
/cooldown ready    open the per-character Ready Skills picker
/cooldown test     run a 15-second live preview outside Edit Mode
/cooldown reset    reset frame position, size, and scale
/cooldown version  print the loaded version
```

More in [its README](wowaddons/daves_cooldown/README.md) and [NOTES.md](wowaddons/daves_cooldown/NOTES.md).

### Dave's Map (`daves_map`)

Replaces Blizzard's World Map border, brown breadcrumb `NavBar`, and default `QuestMapFrame` side panel with a single unified HUD Edit Mode window (`[ Map Column (dropdown navigation + full-height map stage over a seamless subtly zone-tinted backdrop with no inner map border) | Vertical Splitter | Middle 46px Tab Rail | Right Content Pane ]`). Keeps your checked **`Base`** POI layers (Flight Masters, Ports & Zeppelins, Dungeons & Raids, Townsfolk, Rares, Treasures) visible across every tab while showing tracked/focused quest objectives and ready turn-ins on **`Tracker & Log`** (your default view when reopening the map, with merged Quest Log & drill-in **Quest Text** linked directly from Blizzard's Objective Tracker), independent Selected-vs-Auto **`Zone`** & strictly single-dungeon **`Dungeon`** dropdown selectors with tab-relative map syncing, 2D corner resizing (`460..900` map width and full `322..900` window height with overflow width growth into the right pane), collapsible **`Dungeon Quests`** & **`Ready to Turn In`** Objective Tracker categories + zone quest tracker, and OpenMap `v0.8.18`'s seamless stitched world map and multi-floor dungeon/raid maps with on-map boss & rare spawn markers (`Stitch/` + companion addon `daves_map_textures`).

```text
/dmap                    toggle the map pin layer (/davesmap alias)
/dmap clusters           toggle painted farming node clusters on or off (/dmap farm)
/dmap reset              restore default window position & map/panel sizes (/dmap dock)
/dmap style              open Map Settings (scale, sliders, background styles & Blizzard map tracking filters)
/dmap options            open Base & Map Settings
/dmap check [questID]    verify strict per-character quest completion flags
/dmap zone [sync]        inspect (or force-resync) zone quest tracking state (/dmap group, /dmap pos, /dmap seamless, /dmap calib)
```

More in [its README](wowaddons/daves_map/README.md).

### Dave's Out Of My Way (`daves_outofmyway`)

Moves Blizzard's Need/Greed loot-roll frames in Edit Mode via a taint-free `GroupLootContainer_Update` post-hook, and keeps Forever's buff frame permanently expanded by toggling `consolidateBuffs` and `collapseExpandBuffs` cleanly at `PLAYER_LOGOUT`.

```text
/oomw                    options (/davesoutofmyway alias)
/oomw reset              return loot rolls to Blizzard's default spot
/oomw buffs              inspect buff-frame CVar state
```

More in [its README](wowaddons/daves_outofmyway/README.md).

### Dave's Plater (`daves_plater`)

Clean-room, ultra-optimized WoW: Forever nameplate replacement with a full **12-tab Plater-parity configuration suite** in Dave's translucent brass/gold HUD style. Includes independent **Enemy NPC**, **Enemy Player**, **Friendly NPC**, and **Friendly Player** layouts (`Name-Only` / `Health Bar` / `Hidden`), 5 handcrafted TGA bar textures (independent Health & Cast Bar styles), 20 curated non-serif built-in fonts (+ `LibSharedMedia-3.0`), Health Cutaway damage-loss trail, Target/Focus/Mouseover emphasis, 4-state Tank/Off-Tank/DPS threat coloring, secret-safe Execute glow & heal/absorb bars, draining cast/channel bars with `UnitSpellTargetName` and custom spell cast colors, combat-secret-safe dual-row CC/buff/debuff auras (`CustomAuraContainerTemplate`) with blacklist/whitelist & compact countdown timers, custom per-NPC color overrides (`Grab Target`), named per-character Profiles/Presets/`DP2` Export-Import, and full Forever CVar management — all previewed live inside `/dplater` (also launchable from `Esc > Options > AddOns > Dave's Plater`).

```text
/dplater                 open or close the 12-tab Dave's Plater configuration window (/daveplater alias)
/dplater toggle          toggle Dave's Plater on or off
/dplater cvars           reapply nameplate stacking, overlap & distance CVars outside combat
/dplater reset           reset active profile to Default preset
```

More in [its README](wowaddons/daves_plater/README.md) and [NOTES.md](wowaddons/daves_plater/NOTES.md).

### Dave's Battle Text (`daves_battletext`)

Clean-room, ultra-optimized WoW: Forever scrolling combat text addon aligned with Dave's HUD look and feel. Includes 20 curated non-serif built-in fonts (17 bundled static non-serif SIL OFL / Apache 2.0 combat fonts + 3 WoW client fonts + `LibSharedMedia-3.0`) selectable via `/dbt`'s live typeface browser, inside each Edit Mode lane dialog, or in `Esc > Options > AddOns`, 5 movable Edit Mode lanes (`Outgoing Hits`, `Incoming Damage`, `Healing`, `Notifications & Procs`, `Critical Strikes`), 6 zero-overlap motion styles (`Scroll`, `Fountain`, `Left Arc`, `Right Arc`, `Pop`, `Horizontal`) plus independent `Transition In` / `Transition Out` selectors (or `Off`) with `0.00ms` idle CPU, default-on Blizzard FCT hiding with automatic CVar restore, smart rapid-hit merging (`(x3)`), brass-framed spell icons, proc/combo/low-vital/XP/loot/rep alerts, and an end-of-fight `/dbt last` breakdown window powered by `C_DamageMeter`.

```text
/dbt                     open or close Dave's Battle Text options (live font picker)
/dbt fonts               open directly to the Fonts & Style typeface browser
/dbt colors              open directly to the clickable Colors palette tab
/dbt unlock              unlock all 5 lanes for dragging with magnetic snapping (/dbt lock)
/dbt test                preview sample scrolling hits, crits, heals, and procs
/dbt last                open the translucent brass Fight Summary breakdown window
/dbt reset               restore defaults and lane positions
```

More in [its README](wowaddons/daves_battletext/README.md) and [NOTES.md](wowaddons/daves_battletext/NOTES.md).

### Dave's Sack (`daves_sack`)

One bag window for all your bags, styled like Blizzard's HUD Edit Mode window. Items are sorted into collapsible categories (including Ammo, Forever Camping & Keys, Equipment split into **Item Sets** — with one-click `[Locked]` / `[Unlocked]` protection and drag-and-drop custom set gear — and Other Equipment, Consumables split into Alchemy / Food & Drink / First Aid, and Reagents split by profession) or shown in one continuous **"One big bag"** slot grid, with search, sort, quality-coloured slots, reagent-bag & ammo-bag (quiver / ammo pouch) Free Space, footer capacity & priority routing, an item destroy/trash button to the left of the search bar (with `"Confirm delete (trash)"`), local Auction House price & market caching (unit & stack prices on item tooltips, tradeable bag AH value and cache age in the footer, and a gavel button beside Settings that opens a companion **Market Analysis & Insights** window with **Margin**, **Scarce**, **Professions** — showing per-profession **Cost to Make vs. Sell** and **Top Trades** — and **Bag Advisor** tabs), backpack currencies, and corner resizing.

```text
/sack                    open or close the bags (/davessack alias)
/sack market             open the companion Market Analysis & Insights window (also the gavel button)
/sack bait               open Market Analysis on Bait & Snipe (/sack bait test previews alert; /sack counter toggles Top 50 radar)
/sack scan               force an Auction House deep scan while the AH window is open
/sack lock | unlock      lock or unlock all items in the Equipment -> Item Sets sub-category
/sack options            settings (also the gear button in the window, plus Esc > Options > AddOns > Dave's Sack)
```

More in [its notes](wowaddons/daves_sack/NOTES.md).

### Dave's Stance Bars (`daves_stancebars`)

Per-character stance and Dual Spec action bar swapper that lets Blizzard Action Bars **2 through 8** swap right alongside Action Bar 1 whenever you change Warrior stance, Druid form, Rogue stealth, Priest shadowform, or Paladin aura — **instantly, even mid-combat** — while keeping your existing Blizzard Edit Mode positions, scale, and keybinds, plus per-stance **Action Bar 1** save/restore backup (without touching Blizzard's native Bar 1 paging). Includes one-click **Save All (Spec)** and **Load All Saved**, 1-click **Auto-Assign Free Bars** (uses hidden Bars 6–8 and Extra Page 2), separate **Primary / Secondary Dual Spec** profiles with optional automatic layout restore when swapping spec, interactive 12-slot skill strips for dragging/clearing spells, macros, items, mounts, and equipment sets right inside `/stancebars`, and an out-of-combat overflow mode for unlimited bar-stance layouts.

```text
/stancebars              open or close Dave's Stance Bars configurator (/dsb alias)
/stancebars status       print active stance, Dual Spec, Bar 1 backup, and swapped bars
/stancebars save         snapshot Action Bar 1 (if enabled) & enabled Bars 2-8 for current stance
/stancebars saveall      snapshot every readable stance across Action Bar 1 & enabled Bars 2-8
/stancebars load         restore all saved stance layouts (including Bar 1) for active spec (OOC)
/stancebars options      open Esc > Options > AddOns > Dave's Stance Bars
```

More in [its README](wowaddons/daves_stancebars/README.md) and [NOTES.md](wowaddons/daves_stancebars/NOTES.md).

### Dave's Swap (`daves_swap`)

Clean-room, **WoW: Forever-only** (`16001`) layer and shard swapper and host styled in Dave's translucent brass/gold HUD chrome with Edit Mode integration. Detects your current shard passively from creature/vehicle GUIDs with stale-GUID exclusion on shard transfers and zone crossings, displays world-refresh countdowns and Forever's 10-swaps/hour per-zone cap with a 10-pip brass bar, searches your zone via taint-safe `/who` slicing and burst addon whispers (`"DavesSwap"` native protocol + optional rule-compliant Forever `"LayerSwap"` peer compatibility), supports one-click **Ask Guild** / **Ask General** chat-box prefill, auto-leaves after transfer, and hosts swaps automatically while pausing cleanly for combat, queues, instances, camps/sleeping bags, and nearby askers — with zero global monkey-patching, zero CVar flashing, zero sound muting, and zero loot-method hijacking.

```text
/swap                    open or close the Dave's Swap panel (/davesswap alias)
/swap go                 request a swap to another layer in your zone
/swap guild | general    ask Guild or General (chat-box prefill when restricted)
/swap stop               cancel an active search or pending request
/swap host | on | off    toggle Host mode (/swap kick removes hosted guests)
/swap mini               show or hide the Edit Mode Mini Bar
/swap status | log       inspect current layer, hourly zone cap, and recent events
/swap options            open Esc > Options > AddOns > Dave's Swap
```

More in [its README](wowaddons/daves_swap/README.md) and [NOTES.md](wowaddons/daves_swap/NOTES.md).

The cast bar and orb pictures are rendered from the addons' own art (`tools/Show-Preview.ps1`, `tools/Preview-Orb.py`), not taken in the game.

## After cloning (or pulling)

Link every addon in `wowaddons/` into the game, so it loads straight from the repo. Run from the repo root; re-run after a pull that adds an addon (existing links are left alone).

Windows (`py -3`, no admin needed; makes junctions):

```powershell
py -3 .\wow-addon-kit\plugins\wow-forever-addons\scripts\Link-WowAddons.py
```

Mac (makes symlinks; looks for the game in `/Applications/World of Warcraft`, override with `-Root` or `--wow-root`):

```sh
python3 wow-addon-kit/plugins/wow-forever-addons/scripts/Link-WowAddons.py
# or pure-bash fallback:
bash wow-addon-kit/plugins/wow-forever-addons/scripts/link-wow-addons.sh
```

Add `-WhatIf` (`--dry-run` for bash) to preview, and `-Remove` (`--remove`) to unlink. An existing real folder with the same name is moved to `Interface/AddOns.backup/` first. Then fully restart the game once and enable the addons.

## Installing an addon without the repo

Ready-to-extract `<addon>.zip` packages for all 13 tracked addons (including `daves_map_data.zip` and `daves_map_textures.zip`) live on the [`releases` branch](https://github.com/DavidWhit/daves-wow-addons/tree/releases) (updated automatically via `Publish-WowReleases.py -Push`). Download any `<addon>.zip` and extract it into your game's `AddOns` folder, or copy an addon folder from `wowaddons/` into:

```
<WoW install>\_forever_\Interface\AddOns\daves_sack
```

## Using the addon kit

```powershell
claude plugin marketplace add ".\wow-addon-kit"
claude plugin install wow-forever-addons@wow-addon-kit
```

See [`wow-addon-kit/README.md`](wow-addon-kit/README.md) for the full list of skills and scripts.
