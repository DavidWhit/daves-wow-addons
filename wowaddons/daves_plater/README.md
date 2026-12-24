# Dave's Plater (`daves_plater`)

Clean-room, ultra-optimized **WoW: Forever** (`Interface 16001`) nameplate replacement with a full **12-tab Plater-parity configuration suite** aligned with Dave's translucent brass/gold HUD look and feel — zero Ace3/DetailsFramework bloat, zero idle polling, 100% secret-value safe.

## Opening Settings

- Type **`/dplater`** (or **`/daveplater`**) in chat, **left-click** Dave's Plater in the minimap Addon Compartment, OR go to **`Esc > Options > AddOns > Dave's Plater`** and click **`Open /dplater`**.

## Full 12-Tab Configuration Suite

1. **General** — Master toggle, show enemy plates in combat only, smooth health bar animation, Plater-style **Health Cutaway** damage-loss trail flash, incoming heals & absorb shields, **Reset All Colors**, and **Window Styling (Dave's Sack)** (`Window Scale` `50%`–`150%`, `Background Opacity` `20%`–`100%`, and all 5 `daves_sack` background styles: `Dark`, `Light paper`, `Dark paper`, `Marble`, `Rock`).
2. **Enemy NPC** — Width, height, minion/minus-mob scale, name placement (`Above Bar`, `Inside Left`, `Inside Center`, `Below Bar`), health text format (`Percent`, `Short HP`, `HP + %`, `Missing`, `Hidden`) & alignment (`Right`, `Center`, `Left`), font sizes, clickable section colors (`Hostile Bar`, `Neutral Bar`, `Name Text`, `Health Text`), level & hide-max-level, Elite/Rare/Boss crests, quest `!` badge, and raid marker size/position (`Top`, `Left`, `Right`).
3. **Enemy Player** — Independent PvP/world width & height, font sizes, health text format, class-colored bar and/or name, guild subtext, realm-suffix stripping (`-Realm`), and clickable fallback/name/guild/HP colors.
4. **Friendly** — Independent **Friendly Player** and **Friendly NPC** modes (`Name-Only`, `Health Bar`, `Hidden`), dimensions, class colors, party/raid tint, guild subtext, realm stripping, quest badge, and clickable friendly/party/guild colors.
5. **Target & Focus** — Target indicator style (`Arrows + Border`, `Arrows Only`, `Border Only`, `Glow Sheen`, `None`), target scale boost, target extra bar height, non-target opacity, Focus target distinct border color, mouseover sheen highlight & alpha, and cutaway trail color.
6. **Threat & Execute** — 4-state Tank threat (`Secure Aggro`, `Off-Tank Aggro`, `Transition`, `Lost Aggro`) + DPS/Healer threat (`Pulling Aggro`, `High Threat`), `Auto Detect` / `Force Tank` / `Force DPS/Heal` role mode, `Color Health Bar` vs. `Threat Border Only`, neutral-in-combat threat toggle, and secret-safe Execute Range (`Step` curve glow, threshold %, brass tick line) + full reaction/threat color pickers.
7. **Cast Bar** — Height, width offset, vertical gap, spell icon side (`Left`, `Right`, `Hidden`), timer formats (`Remaining`, `Rem / Total`, `Elapsed`, `Hidden`), spark toggle, important-cast gold border glow, target-only cast bar, hide friendly cast bars, spell target name (`UnitSpellTargetName`), draining channel fill, uninterruptible shield, and clickable cast bar/text/background colors.
8. **Buffs & Debuffs** — Dual-row aura layout (**Row 1:** your debuffs & enlarged Crowd Control; **Row 2:** stealable/purgeable & important enemy buffs), rectangular icon width & height, spacing, anchor (`Top Left`, `Top Center`, `Top Right`, `Bottom`), growth direction (`Centered`, `Left -> Right`, `Right -> Left`), max icons per row, CC icon scale, timer & stack font sizes, dispel-type borders, clickable CC/Buff/Debuff border colors, and a paginated **Spell Blacklist & Whitelist** manager.
9. **NPC & Cast Colors** — Paginated **Custom NPC Bar Color Overrides** (with one-click **`Grab Target`** to capture the targeted NPC's ID/name) and **Custom Cast Spell Color Overrides** by spell ID or name, each with inline color pickers.
10. **Fonts & Bars** — Independent Health Bar & Cast Bar texture strips (5 handcrafted 32-bit TGA textures: `Brass`, `Gloss`, `Flat`, `Bevel`, `Grain`), bar border style & color, bar background color & opacity, incoming heal / absorb overlay colors, outline & drop-shadow toggles, and **20+ live-rendered non-serif fonts** (17 bundled static non-serif SIL OFL / Apache 2.0 fonts including `Orbitron Future`, `DynaPuff Bubble`, and `Silkscreen Pixel` + 3 WoW Forever client fonts — `Friz Quadrata`, `Arial Narrow`, `2002 Clean`; no serif fonts — plus automatic `LibSharedMedia-3.0`).

> **Direct Click-to-Configure Preview:** Hover any part of the live nameplate preview at the top of `/dplater` (Health Bar, Name, Health Text, Target Arrows, Cast Bar, or Aura Icons) — **Left-click** jumps straight to that section's controls and **Right-click** opens Blizzard's Color Picker for that element immediately.
11. **Profiles** — One-click style presets (`Default`, `Mythic`, `Raid`, `PvP`, `Compact`), per-character named profile manager (`New Blank`, `Copy Current`, `Activate`, `Delete`), and safe plain-text **`DP2`** Export / Import serializer.
12. **CVars & Reset** — Combat-guarded WoW: Forever nameplate CVars (`nameplateStackingTypes` bitfield, horizontal/vertical overlap spacing, top/bottom screen clamp insets, offscreen target clamping, max view distance, always-show vs. combat-only, enemy/minion/minus/friendly-player/friendly-NPC/friendly-minion/personal-resource visibility toggles) plus `Apply CVars Now` and `Reset Current Profile`.

## Slash Commands

```text
/dplater            open or close the 12-tab Dave's Plater configuration window (/daveplater alias)
/dplater toggle     enable or disable Dave's Plater (restores Blizzard plates cleanly)
/dplater cvars      reapply all nameplate CVars outside combat
/dplater reset      reset active profile to Default preset
/dplater version    print loaded version and active profile name
```

## Module Layout (`daves_plater.toc`)

1. `Core.lua` — Namespace, `daves_platerDB` / `daves_platerCharDB` profiles & presets, percent-encoded `DP2` Export/Import, `/dplater`.
2. `Media.lua` — 20 curated non-serif built-in fonts (+ LSM), retired-font migration & 5 TGA bar registries, 3-sliced brass pill buttons, dialog chrome & readability scrim.
3. `CVars.lua` — Combat-guarded Forever nameplate CVars (`nameplateStackingTypes` bitfield + overlap/clamp/visibility CVars).
4. `Threat.lua` — 4-state Tank/Off-Tank/DPS threat, custom NPC & cast spell color lookups, Execute `Step` curve, guild/quest/classification helpers.
5. `Auras.lua` — Combat-secret-safe dual-row aura engine built on Forever's native `CustomAuraContainerTemplate` + `CustomAuraButtonTemplate`, rectangular aspect-cropped icons, directional growth, blacklist/whitelist spell-ID filtering, and compact `SecondsFormatter` timers.
6. `CastBar.lua` — Attached cast/channel bar, custom cast colors, important-cast glow, draining channel fill, `UnitSpellTargetName`, shared active-cast ticker.
7. `Plates.lua` — Plate lifecycle, taint-free Blizzard `UnitFrame` suppression with pool-safe restore, delayed secret-safe cutaway trail, mouseover watcher, per-unit layouts.
8. `OptionsCore.lua` — Compact `680x560` translucent HUD dialog (plain top-level frame + child `DialogBorderTranslucentTemplate`), 5-tab + sub-tab top navigation bar (`daves_sack/Market.lua` style), clipped live nameplate preview strip, `daves_sack`-style controls (`WowStyle1DropdownTemplate`, inline headers, clickable checkbox labels), and synced `Esc > Options > AddOns` page with `Open /dplater` launch button.
9. `OptionsTabsA.lua` — Clean 2-column panels under **Plates** (`General`, `Enemy NPC`, `Enemy Player`, `Friendly`) and **Combat** (`Target & Focus`, `Threat & Execute`).
10. `OptionsTabsB.lua` — Clean 2-column panels under **Combat** (`Cast Bar`), **Auras & Colors** (`Buffs & Debuffs`, `NPC & Cast Colors`), **Fonts & Bars** (`Textures & Chrome`, `Font Gallery`), and **Profiles & CVars** (`Profiles & Presets`, `CVars & Reset`).

## Install / Link (Development)

```powershell
py -3 wow-addon-kit/plugins/wow-forever-addons/scripts/Link-WowAddons.py -Path wowaddons/daves_plater
```

Fully restart the WoW: Forever client whenever `.toc`, `.tga`, or `.ttf` files change; subsequent Lua-only edits reload with `/reload`.
