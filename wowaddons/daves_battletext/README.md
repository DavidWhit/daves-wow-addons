# Dave's Battle Text (`daves_battletext`)

Clean-room, ultra-optimized **WoW: Forever** (`Interface 16001`) scrolling battle text addon modeled after BattleText Forever and aligned with Dave's HUD look and feel — 20 curated non-serif built-in fonts (+ LibSharedMedia-3.0), 5 Edit Mode lanes, 6 zero-overlap motion styles (including `Left Arc` and `Right Arc`), configurable `Transition In` / `Transition Out` effects (or `Off`), smart rapid-hit merging, proc/vital alerts, and a `/dbt last` fight breakdown powered by `C_DamageMeter`.

## Features

- **20 Curated Non-Serif Built-in Font Options (+ LibSharedMedia-3.0) — Independent Per Lane**: 17 bundled static non-serif SIL OFL / Apache 2.0 combat fonts (`Bebas Neue`, `Barlow Condensed`, `Fjalla One`, `Rajdhani Bold`, `Kanit Bold`, `Russo One`, `Chakra Petch`, `Orbitron Future`, `Anton Impact`, `Archivo Black`, `Bangers Comic`, `Luckiest Guy`, `DynaPuff Bubble`, `Permanent Marker`, `Fugaz One`, `Silkscreen Pixel`, `JetBrains Mono`) plus 3 WoW Forever client fonts (`Friz Quadrata`, `Arial Narrow`, `2002 Clean`; no serif fonts). Each Edit Mode lane (`Outgoing Hits`, `Incoming Damage`, `Healing`, `Notifications & Procs`, `Critical Strikes`) stores its own independent font — pick per-lane fonts directly from each lane's Edit Mode dialog (`< Prev` / `Next >` / `All Fonts...`), from each row in `/dbt > Lanes`, or using the `All Lanes` / per-lane target strip in the live 2-column typeface browser under `/dbt` (`/dbt fonts`), with Outline (`None`/`Thin`/`Thick`/`Crisp`), Drop Shadow, Global Scale, Crit Boost, and Speed tuning.
- **5 Movable Edit Mode Lanes (`EditModeDialog.lua`)**: `Outgoing Hits`, `Incoming Damage`, `Healing`, `Notifications & Procs` (defaults to slower `0.50x` speed with extra linger on loot pickups, money, skill-ups, and end-of-fight summaries so they stay easy to read), and optional dedicated `Critical Strikes` lane. Move and configure them in Blizzard's `Esc > Edit Mode` OR via `/dbt unlock` with full magnetic grid snapping, per-lane `Lane speed` (`0.25x`–`2.00x`), live per-lane `Test this lane` previews, and shared per-lane settings dialogs.
- **6 Zero-Overlap Animation Styles & Configurable Transitions**: `Scroll`, `Fountain`, `Left Arc` (`(` outward left curve), `Right Arc` (`)` outward right curve), `Pop`, and `Horizontal` — backed by a zero-allocation two-layer anti-overlap solver (spawn stacking + live 2D AABB separation) so combat text never overlaps even during rapid AoE bursts or giant crits. Choose independent **`Transition In`** (`Off`, `Fade`, `Pop`, `Zoom`, `Slide`) and **`Transition Out`** (`Off`, `Fade`, `Shrink`, `Zoom`, `Drop`) from Edit Mode or `/dbt` (defaulting to `Off`), on a pooled 60fps engine with `0.00ms` idle CPU.
- **Scalable Skill Icons & Smart Rapid-Hit Merging**: Toggle skill icons beside combat text (`Left` or `Right` of text, with adjustable **`Icon Scale`** `60%`–`180%` and optional beveled brass border) from `/dbt` (`General`), `Esc > Edit Mode`, or `Esc > Options > AddOns` — icons scale automatically with lane font size, global scale, crit boost, and live transitions across abilities, channeled spells, self-heals, reactive procs, melee attacks, incoming shield blocks (`[Shield] -<taken> - (<mitigated>)`), and restricted combat. Multi-hits of the same spell inside the merge window automatically combine (e.g., `Swipe 555 (x3)`), colored by spell school with optional golden crit bloom. All combat audio cues (`Low Health/Mana`, `Proc`, `Crit`) are opt-in under `/dbt > Alerts` with built-in anti-spam deduplication.
- **100% Forever-Native, Secret-Safe Event Pipeline**: Combines `COMBAT_TEXT_UPDATE`, `UNIT_COMBAT` (+ target-bound player/pet/external cast & channel correlation, active target DoT/HoT aura matching via `C_UnitAuras`, spell-school validation, and honest melee/school fallback icons in `SpellMatch.lua` so targeting another unit already under attack shows icons matching what is actually hitting it rather than your own weapon or previous spell; defaults to **self & pet only** in parties/raids with an opt-in **`Include party / group damage`** toggle in Edit Mode, `/dbt > Filters`, and `Esc > Options > AddOns`), `SPELL_ACTIVATION_OVERLAY_GLOW_SHOW` proc alerts, combo points, low-health/low-mana warnings, stealth, XP/reputation/honor/gold/loot/skill notifications — zero `COMBAT_LOG_EVENT_UNFILTERED`, zero taint, and full compatibility with `daves_chat`. Hides Blizzard's default floating combat text (`floatingCombatText*_v2` and `enableFloatingCombatText`) by default while active, automatically snapshotting and restoring your original CVars if unchecked, disabled, or logged out.
- **Clickable Spell-School & Category Colors + `daves_sack` Window Styling**: Customize all 26 colors (7 spell schools + incoming damage, healing, heal crits, mana/resource gains, mitigations, pet damage, procs, combo points, warnings, XP/rep/honor/loot/gold/skills/summary) via clickable swatches in the **`Colors`** tab (`/dbt colors`) or quick lane swatches in **`Lanes`** with live text previews as you drag Blizzard's Color Picker. Both `/dbt` and `/dbt last` share full `daves_sack` window styling (`Window Scale` `50%`–`150%`, `Background Opacity` `20%`–`100%`, and `Dark` / `Light paper` / `Dark paper` / `Marble` / `Rock` backgrounds).
- **End-of-Fight Summary & `/dbt last` Breakdown Window**: Captures accurate post-combat per-spell Damage Done, Healing Done, and Damage Taken via Forever's `C_DamageMeter` (automatically unlocked out of combat) with live-accumulator fallback, displayed in a translucent brass breakdown window holding your last 8 fights.

## Slash Commands

```text
/dbt              open or close Dave's Battle Text options (live font showcase & settings)
/dbt fonts        open directly to the Fonts & Style typeface browser
/dbt colors       open directly to the clickable Colors palette tab
/dbt unlock       unlock all 5 lanes for dragging with magnetic snapping (/dbt lock to lock)
/dbt test         fire a sample combat text burst across lanes
/dbt last         open the translucent brass Fight Summary breakdown window (/dbt summary)
/dbt reset        restore default settings and lane positions
/dbt version      print loaded version
```

## Module Layout (`daves_battletext.toc`)

1. `Core.lua` — Namespace, `daves_battletextDB` defaults, `FormatNumber`, `PLAYER_LOGIN` announcement, `/dbt`.
2. `EditModeDialog.lua` — Unmodified kit shared Edit Mode behavior (outline, magnetic snapping, settings dialog).
3. `Fonts.lua` — 20 curated non-serif built-in fonts + `LibSharedMedia-3.0`, retired-font migration, font label/cycle helpers, spell school bitmask palette, category colors, 3-sliced brass pill buttons & dialog chrome.
4. `Engine.lua` — Zero-allocation pooled entry system, 5 lanes, 6 animation curves (`Scroll`, `Fountain`, `Left Arc`, `Right Arc`, `Pop`, `Horizontal`), independent `Transition In`/`Out` evaluators, two-layer zero-overlap solver, smart merger, `/dbt test` & per-lane preview simulator.
5. `SpellMatch.lua` — Target-bound player/pet/external cast & channel tracker, spell metadata/school classifier, active DoT/HoT aura matcher (`C_UnitAuras`), honest weapon vs school-fallback icon resolver, and secret-safe `SafeGetSpellTexture`.
6. `Events.lua` — Forever-native secret-safe event router (`COMBAT_TEXT_UPDATE`, `UNIT_COMBAT`, unit-scoped health/power frames, `CHAT_MSG_*`, combat-guarded stock FCT toggle).
7. `Summary.lua` — Out-of-combat `C_DamageMeter` snapshot + live fallback + `/dbt last` breakdown window.
8. `EditMode.lua` — Attaches all 5 lanes to `ns.EditMode.Attach` & shared `ns.EditMode.CreateDialog` (with direct font cycling & `All Fonts...` launcher).
9. `Options.lua` — Tabbed configuration window with live 2-column typeface font browser + synced `Esc > Options > AddOns > Dave's Battle Text` page (with `Open /dbt`, `Run Test`, icon/filter/merge controls, and FCT toggles).

## Install / Link (Development)

```powershell
py -3 wow-addon-kit/plugins/wow-forever-addons/scripts/Link-WowAddons.py -Path wowaddons/daves_battletext
```

Fully restart the WoW: Forever client on first install (new `.toc`, `.tga`, and `.ttf` assets); subsequent Lua-only edits take effect on `/reload`.
