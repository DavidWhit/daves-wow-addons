---
name: wow-forever-pitfalls
description: Hard-won WoW Forever UI, font, taint, scrollbar, dialog-styling, map-layer, and Objective Tracker / zone quest tracking lessons to prevent one-off bugs from recurring across daves_* addons. Read whenever building or modifying WoW Forever addon UI strings, translucent dialogs, scrollbars, Blizzard Settings sync, virtualized lists, World Map / Quest Map integrations, or Objective Tracker / quest watch logic (Tracker.lua, Focus.lua, AddQuestWatch, RemoveQuestWatch, QUEST_POI_UPDATE).
---

# WoW: Forever Addon Pitfalls & Anti-Regression Playbook

Concrete, source-verified lessons captured from real bugs in `daves_*` addons on **WoW: Forever** (`camelot`, Interface `16001`). Check these before editing UI code so none of these one-off bugs ever reappear.

---

## 1. Fonts & Missing-Glyph `[]` Tofu Boxes (`FRIZQT__.TTF`)

- **Rule: Always pass a default font template to `CreateFontString` AND wrap custom `SetFont()` calls in `pcall`.**
  - Creating `frame:CreateFontString(nil, "OVERLAY")` with no 3rd argument (`"GameFontHighlightSmall"`, `"GameFontNormal"`, etc.) leaves the FontString with **no font**; calling `:SetText(...)` before `SetFont` immediately throws `FontString:SetText(): Font not set`.
  - **Critical Forever behavior:** On WoW: Forever (`16001` / 12.x), calling `fs:SetFont(path, sz, flags)` with a `.ttf` path that was added/removed after client startup (so it isn't in WoW's startup asset index yet, even after `/reload`) or a stale `LibSharedMedia-3.0` path does **NOT** return `false` — it **throws a hard Lua error** (`FontString:SetFont(): Invalid font asset (<path>): file not found`), which aborts options-window creation or combat-text rendering.
  - **Use instead:** Always pass a built-in template (`"GameFontHighlightSmall"` or `"GameFontNormal"`) to every `CreateFontString`, wrap `fs:SetFont` in `pcall(fs.SetFont, fs, path, sz, flags)`, memoize failed custom paths in a `failedFontPaths` set (so hot paths stay O(1) without repeated `pcall` overhead), and fall back cleanly (`path` with flags -> `path` with `""` -> `STANDARD_TEXT_FONT` with flags -> `STANDARD_TEXT_FONT` with `""` -> `fs:SetFontObject("GameFontNormal")`). Also note: while WoW is still running (before `/reload` or logout flushes `SavedVariables\!WowKitErrors.lua`), live `[E][Lua]` errors are streamed immediately to `<WoW>\_forever_\Logs\General.log`.
- **Rule: Pure 7-bit ASCII only in `GameFont*` / `FRIZQT__.TTF` strings.**
  - Never put `●` (`U+25CF`), `▸` (`U+25B8`), `▾` (`U+25BE`), `•` (`U+2022`), `—` (`U+2014`), `–` (`U+2013`), `…` (`U+2026`), `×` (`U+00D7`), `→`/`←`, or `✓`/`✕` inside `GameFont*` strings (`GameFontHighlightSmall`, `GameFontDisableSmall`, `GameFontNormal`, `GameTooltip` lines). Blizzard's own UI avoids `•` in `FRIZQT__.TTF` (switching to `ARIALN.TTF` for bullet widgets).
  - **Use instead:** Pure ASCII separators (`"-"`, `" - "`, `"/"`, `"[+]"`, `"[-]"`, `"x"`, `"..."`), real `.tga` textures (`Media/dot.tga` for active-layer indicator dots), or verified Forever atlases (`common-button-list-plus`, `common-button-list-minus`, `common-icon-backarrow`).
- **Rule: Never include serif fonts in addon font catalogs or `Fetch-Fonts.py`.**
  - Keep only crisp non-serif (sans-serif, condensed, geometric, futuristic, bubble, comic/brush display, retro pixel, monospace) static `.ttf` builds (reject variable-font `fvar` tables, which WoW's FreeType renderer does not expose named weights for) plus the 3 kept WoW client fonts (`Fonts\FRIZQT__.TTF`, `Fonts\ARIALN.TTF`, `Fonts\2002.TTF`).
  - Whenever font keys are retired, map them through `RETIRED_FONT_MAP` in `ns.NormalizeFontKey` on `ADDON_LOADED`, profile switches, and profile imports so existing SavedVariables migrate cleanly.
- **Rule: Truncation helpers (`Shorten`) must be UTF-8 and color-code safe.**
  - Raw `s:sub(1, lim - 3)` can split a multi-byte UTF-8 character (from user input or localized text), producing invalid UTF-8 bytes that WoW renders as `[]`, or split a `|cAARRGGBB` color tag mid-escape.
  - Always walk back past UTF-8 continuation bytes (`0x80..0xBF`), drop incomplete lead bytes (`>= 0xC0`), strip trailing incomplete `|c...` / `|`, and append `|r` if open `|c` tags outnumber `|r`.

---

## 2. HUD Edit Mode Dialog Chrome & Background Styles (`DialogBorderTranslucentTemplate`)

- **Rule: NEVER inherit `DialogBorderTranslucentTemplate` directly on a top-level `UIParent`-child dialog — mount it as a child frame.**
  - `DialogBorderTranslucentTemplate` inherits `DialogBorderNoCenterTemplate` -> `NineSlicePanelTemplate` (`Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:381`), which declares **`setAllPoints="true"`**. Inheriting it directly on `CreateFrame("Frame", "MyDialog", UIParent, "DialogBorderTranslucentTemplate")` anchors `TOPLEFT` and `BOTTOMRIGHT` to `UIParent`, causing `SetSize` + `SetPoint("CENTER", ...)` to silently lose to the inherited all-points anchors and **full-screen the window across the entire monitor**.
  - **Use instead (exact `daves_sack` / `daves_map` pattern):** Create a plain top-level `local f = CreateFrame("Frame", "MyDialog", UIParent)` with `SetSize(w, h)` + `SetPoint("CENTER", ...)`, then attach `local border = CreateFrame("Frame", nil, f, "DialogBorderTranslucentTemplate"); border:SetAllPoints()` and style `border.Bg` + a `BACKGROUND -4` readability scrim on `border`.
- **Rule: Account for `WowStyle1DropdownTemplate`'s `8px` art overhang and never call `GenerateMenu()` mid-click.**
  - `WowStyle1DropdownTemplate`'s `Background` texture (`common-dropdown-textholder`) overhangs `(-8, +7)` to `(+8, -9)` outside its `w x 25` frame rect (`16px` total horizontal/vertical overhang). Inset dropdowns by `+2px` (width `w - 4`) inside clipped `ScrollFrame`s, keep `>= 50-54px` vertical row stride (`dd` at `y - 16..-18`) and `>= 20px` horizontal gaps between side-by-side dropdowns, and `HookScript("OnVerticalScroll", CloseOpenDropdowns)` on `ScrollFrameTemplate` parents (Blizzard's menu scroll-lock only tracks `ScrollBox`, not legacy `ScrollFrame`).
  - Inside `root:CreateRadio` click callbacks, never play a duplicate click sound (Blizzard's menu button already plays `description:GetSoundKit()`) and never call `dd:GenerateMenu()` while `dd:IsMenuOpen()` (tears down the active menu mid-`Pick()`); refresh button text with `dd:Update()` when `dd:GetMenuDescription()` already exists.
- **Rule: Do not call `EnableMouseWheel(true)` on `UISliderTemplate` inside a scrollable `ScrollFrameTemplate` — and tighten hit insets.**
  - `UISliderTemplate` sets `<HitRectInsets top="-10" bottom="-10"/>` (`SharedUIPanelTemplates.xml:331`). Calling `s:EnableMouseWheel(true)` inside a scrollable tab hijacks wheel scrolling and silently mutates slider values while scrolling; use `s:SetHitRectInsets(0, 0, -2, -2)` and omit `EnableMouseWheel` inside `ScrollFrame` tabs.
- **Rule: Anchor inline section-header dividers to a container frame, not `fs:GetStringWidth()` during hidden creation.**
  - Calling `fs:GetStringWidth()` while the parent dialog/tab is still hidden can return `0`, making a fixed-width divider overshoot `x + width`. Wrap the header in a `width x 16` `Frame` (`fs` at `LEFT`, `line` anchored from `fs RIGHT + 8` to `hdr RIGHT`).
- **Rule: Reset `SetVertexColor(1, 1, 1, 1)` when switching back to `SetColorTexture`.**
  - Textured styles (`Light paper`, `Dark paper`, `Marble`, `Rock`) call `bg:SetVertexColor(1, 1, 1, a)`. If switching back to `"dark"` calls `bg:SetColorTexture(0, 0, 0, a)` **without** `bg:SetVertexColor(1, 1, 1, 1)`, WoW multiplies color-texture alpha `a` by vertex alpha `a` (`a * a`, so `50%` renders at `25%`).
- **Rule: Keep inner scrims style-aware.**
  - Stacking an unconditional `0.35–0.60` black box over `leftRail` or `listBg` hides `Dark paper` / `Rock` textures and breaks `20%` low-opacity translucency, while still leaving grey `GameFontDisableSmall` text illegible on bright `Marble`.
  - Use light scrims (`0.08–0.10`) on `dark` / `darkdialog` / `rock`, modest (`0.18–0.24`) on `dialog` (Light paper), and a darker readability scrim (`0.48–0.50`) on `marble`.
- **Rule: Never put a window containing color swatches on `DIALOG` strata — `ColorPickerFrame` opens behind it.**
  - On Forever (`Blizzard_ColorPickerFrame/Mainline/ColorPickerFrame.xml:75` & `ColorPickerFrame.lua:166-182`), `ColorPickerFrame` is on `frameStrata="DIALOG"`, `toplevel="true"`, and `SetupColorPickerAndShow` calls `self:Show()` **without `self:Raise()`**. Clicking a swatch inside a `DIALOG` frame raises the options frame on mouse-down, burying `ColorPickerFrame` behind it (and the user's next click triggers `ColorPickerFrame`'s `GLOBAL_MOUSE_DOWN` auto-cancel).
  - Additionally, `SetupColorPickerAndShow` calls `SetColorRGB(r, g, b)` synchronously during setup, which immediately fires `swatchFunc()` before any user drag.
  - **Use instead:** Place options/config windows on **`frameStrata="HIGH"`** (matching `daves_sack/Market.lua`), call `if ColorPickerFrame.Raise then ColorPickerFrame:Raise() end` after `SetupColorPickerAndShow`, guard `swatchFunc` with an `initializing` flag around setup (plus a small RGB delta threshold), resolve saved color tables dynamically inside callbacks (never capturing a table reference that resets/profile switches can replace), and hide `ColorPickerFrame` if owned when resetting defaults.
- **Rule: Never call `self:SetScale()` live during drag on a slider inside the same window — and always preserve screen-space center when rescaling a movable frame.**
  - Calling `frame:SetScale(v)` inside `OnValueChanged` of a slider hosted inside `frame` shifts the slider track sideways under the held cursor on every step, causing drag jitter/oscillation. Worse, once `StartMoving()` / `StopMovingOrSizing()` rewrites a frame's anchor in frame-local scaled coordinates, bare `SetScale(newScale)` teleports the frame across the screen.
  - **Use instead:** Update the saved scale and `%d%%` readout live during drag, commit `SetScale` on `OnMouseUp` (and immediately on `OnMouseWheel` / refresh), and preserve screen-space center: `local old = f:GetScale() or 1; local cx, cy = f:GetCenter(); f:SetScale(s); if cx and cy then local r = old / s; f:ClearAllPoints(); f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * r, cy * r) end`.
- **Rule: Never anchor a Settings/Style dialog to the frame it scales or resizes.**
  - If a Settings window is anchored `TOPLEFT -> TOPRIGHT` of the frame it controls, dragging the **Scale** slider shifts the parent frame's edge and moves the dialog out from under the cursor. Compute screen coordinates once on open and anchor the dialog to `UIParent` instead.
- **Rule: Two-way sync with `Esc > Options > AddOns` needs a re-entrancy guard.**
  - In windowed UIs, players can have `Esc > Options > AddOns` open beside the addon. Call `Settings.NotifyUpdate(ADDON .. "_" .. key)` when `SettingsPanel and SettingsPanel:IsShown()`, wrapped in a `syncingSettings` boolean checked at the top of every `SetValueChangedCallback` — because `SettingMixin:NotifyUpdate()` synchronously re-fires `SetValueChangedCallback`.
- **Rule: NEVER pass truthy `addSearchTags` to `CreateSettingsButtonInitializer` — and never mutate Blizzard Settings initializers outside `SettingsInbound`'s secure `AttributeDelegate` (`taint-settings-search`).**
  - On Forever (`Blizzard_Settings_Shared/Blizzard_SettingControls.lua:1014-1026`), `CreateSettingsButtonInitializer(name, text, click, tooltip, true)` calls `initializer:AddSearchTags(...)` directly in tainted addon execution context (likewise `CreateSettingsCheckboxWithButtonInitializer` and `CreateSettingsCheckboxSliderInitializer` call `:AddSearchTags()` unconditionally, and calling `:AddSearchTags`, `:AddShownPredicate`, `:SetSearchIgnoredInLayout`, `:AddMirroredInitializer`, or `:SetParentInitializer` directly writes fields onto the initializer outside `AttributeDelegate`).
  - Whenever a player later types into the **`Esc > Options` search box** (e.g., searching `"action"` on a new character to enable Action Bars 2–5, or `"status"` for Status Text), `SettingsPanel:FindInitializersMatchingSearchText` (`Blizzard_SettingsPanel.lua:627-628, 712`) reads `IsSearchIgnoredInLayout` / `ShouldShow` / `MatchesSearchTags` / `parentInitializer` **without `securecallfunction`**. Reading the addon-tainted field taints `OnSearchTextChanged` -> `DisplayLayout` -> every Blizzard checkbox in the search results (`PROXY_SHOW_ACTIONBAR_2..8`, `PROXY_STATUS_TEXT`). Clicking an Action Bar checkbox in those search results then taints `ActionBarController` / `EditModeManager`, so opening **Esc > Edit Mode** and switching layouts blocks `TargetUnit()`/`FocusUnit()`/`ClearTarget()`/`ClearFocus()`, fires 1,000+ `CompactUnitFrame.lua` secret-value errors, and triggers Blizzard's **Disable AddOn** popup.
  - **Use instead:** Always pass **`false`** for `addSearchTags` on `CreateSettingsButtonInitializer` and register it with **`Settings.RegisterInitializer(category, init)`** (never `layout:AddInitializer(init)` — `Settings.RegisterInitializer` routes through `SettingsInbound`'s secure `AttributeDelegate`). Let regular `Settings.CreateCheckbox` / `CreateSlider` / `CreateDropdown` controls provide safe search tags (their `:AddSearchTags` runs securely inside `SettingsInbound.CreateSettingInitializer`). Enforced statically by `taint-settings-search` in `Test-WowAddon.py`.

---

## 3. Scrollbars, Virtualized Lists & Row Geometry

- **Rule: Use Blizzard's native `MinimalScrollBar` (or `ScrollFrameTemplate`) with a `syncingScroll` guard.**
  - Reserve a `16px` right gutter (`SCROLL_GUTTER = 16`), call `sb:SetHideIfUnscrollable(true)`, and anchor `sb` at `+4px` right of the clipped list (note `MinimalScrollBar`'s thumb has `4px` `HitRectInsets` on each side).
  - Always guard `OnScroll` callbacks with `if ui.syncingScroll then return end` when calling `SetScrollPercentage(pct, true)`, because `ScrollBarMixin:SetScrollPercentageInternal` synchronously triggers `Event.OnScroll` (otherwise causing `C stack overflow`).
- **Rule: Full widget reset + tooltip cleanup on virtualized row reuse.**
  - `ResetRow(row)` must reset every mutable anchor, width, justification (`SetJustifyH`), color, alpha, desaturation, and child frame visibility (`header`, `header.tick`, `qcols`, `minusBtn`, `colLvl`/`colChain`/`colXP`).
  - Whenever `Render()` hides or rebinds rows, check `GameTooltip:GetOwner()` (including child buttons like `row.header` or `row.qcols` column buttons) and hide stale tooltips cleanly.
- **Rule: Pass `useAtlasSize = true` for non-square Blizzard atlases like `common-button-list-minus`.**
  - `common-button-list-plus` is square (`~14x14`), whereas `common-button-list-minus` is a wide horizontal bar (`~14x4`). Calling `tex:SetAtlas("common-button-list-minus", false)` on a square `12x12` texture stretches the minus bar vertically into a solid yellow square block. Always pass `true` (`tex:SetAtlas(atlas, true)`) so Blizzard preserves the atlas's native aspect ratio.
- **Rule: Check selection-bar and NineSlice rim geometry in pixels.**
  - Keep `row.selBar` (`width = 3`, `x = [0, 3]`) clear of `row.icon` (`x >= 5`) and tinted row backgrounds (`x >= 4`) so the selection bar never paints over the left pixel of icons.
  - On Forever (`Camelot`), `WorldMapFrame.BorderFrame` NineSlice protrudes `+2px` past `GetRight()` and `-13px` past `GetLeft()`, while `DialogBorderTranslucentTemplate`'s `Bg` is inset `7px`. Dock flush at `-4` on the right and `-10` on the left so metallic rims kiss without overlapping the left border.

---

## 4. World Map Taint, Windowed Mode & Reference Layers

- **Rule: Never call `WorldMapFrame.BorderFrame.MaximizeMinimizeFrame:Minimize()` (or `WorldMapFrame:Minimize()`) from addon code.**
  - Calling it writes `WorldMapFrame.isMaximized = false` in tainted execution context and invokes `ShowUIPanel`/`UpdateUIPanelPositions`. Pressing `M` or `Esc` during combat later reads tainted `isMaximized` inside `HandleUserActionToggleSelf()` and blocks closing the map (`CheckProtectedFunctionsAllowed`).
  - **Use instead:** Call `C_CVar.SetCVar("miniWorldMap", "1")` and `C_CVar.SetCVar("mapFade", "0")` during `ADDON_LOADED` and `PLAYER_LOGIN` (combat-guarded, before `WorldMapFrame` opens) and hide `MaximizeMinimizeFrame`. Blizzard's own `WorldMapMixin:OnShow` then opens windowed completely taint-free.
- **Rule: Selection changes must ALWAYS trigger a canvas rebuild, even when reference layers are hidden.**
  - Never gate `ns.Refresh()` behind `if state.refMode ~= nil` in `SetFocusedPin` — otherwise clicking a quest while the layer is hidden does nothing on the map until the user pans or zooms.
- **Rule: `Hide Layer` and `Show Layer` must be atomic and immediate.**
  - `Hide Layer` (`SetRefLayer(nil)`) must clear `refMode`, `refSet`, `lockedPin`, pinned dungeon context, and immediately sync HUD pills (bypassing any `0.05s` `OnUpdate` banner throttle) so no orphan pins or stale pills remain.
  - `Show Layer` must close an open dungeon floor map first (otherwise `OnUpdate` returns early while `DungeonViewShown()` is true) and pre-populate `RefreshRefLayerSet(zMap)` so counts never flash `(0)`.
- **Rule: Respect pinned context when navigating to out-of-zone quest starters.**
  - When viewing a dungeon's quest starters (e.g., Stormwind Stockade starters in Redridge/Duskwood/Westfall), pin the dungeon zone (`refPinnedMap` / `dungeonZoneLock`) so flying the camera to an out-of-zone pickup NPC never wipes out the dungeon list or starter pins. Preserve that lock across `Show Layer` and `< Back` history.

---

## 5. Quest Completion, Async Data & Zero-Restart Assets

- **Rule: Never treat an empty `GetRealmName()` as "character not ready" on WoW: Forever.**
  - On WoW: Forever (`camelot`) shards, `GetRealmName()` can return `""` or `nil` permanently — even well after `PLAYER_LOGIN` and throughout gameplay (observed on shard `91`). Any per-character key helper that returns `nil` when `realm == ""` will silently fail every write to `SavedVariables`.
  - **Use instead:** Validate `UnitName("player")` (`not name or issecretvalue(name) or name == "" or name == "Unknown" or (UNKNOWNOBJECT and name == UNKNOWNOBJECT)`), append `"-realm"` only when `GetRealmName()` is non-empty, and otherwise fall back to `name .. ":" .. UnitGUID("player")` (when `guid` is non-secret and non-empty) or `name`. Cache the resolved key once `PLAYER_LOGIN` has fired so hot paths don't re-allocate and restricted contexts can't cause `UnitName`/`UnitGUID` secret drift.
- **Rule: Never gate user-selected Classic/Forever action-bar spells on `C_SpellBook.IsSpellKnown*`.**
  - On WoW: Forever (`camelot`), `C_SpellBook.IsSpellKnownOrInSpellBook` and `C_SpellBook.IsSpellKnown` can return `false` for Classic ranked spells, engraved/rune custom spells (e.g. `402xxx`), and spells from another Warrior stance — even when the spell is actively on the player's action bar and returns valid icon/cooldown data via `C_Spell.GetSpellTexture` / `C_Spell.GetSpellCooldown`.
  - **Use instead:** Display every user-watched spell unconditionally whenever `C_Spell.GetSpellTexture(resolved) or C_Spell.GetSpellTexture(id)` resolves an icon, and query cooldowns directly rather than hiding or force-disabling via `IsSpellKnown*`.
- **Rule: Per-character quest completion on Forever.**
  - Always exclude quests currently in this character's log (`C_QuestLog.IsOnQuest`), require `C_QuestLog.IsQuestFlaggedCompleted(q) == true`, and gate account-wide quests (`C_QuestLog.IsAccountQuest(q)`) by a per-character `CharDB.doneQuests` table so alts don't show Warband completions as done.
- **Rule: Prefer verified Blizzard atlases for new UI icons & slider thumbs.**
  - Adding new `.tga` files or `.toc` entries requires a full client restart, whereas verified Forever atlases (`OptionsIcon-Brown`, `Minimal_SliderBar_Button`, `common-button-list-plus`, `common-icon-backarrow`, `Waypoint-MapPin-Tracked`) work immediately on `/reload`.
- **Rule: Never query unit auras via `C_UnitAuras.GetUnitAuraInstanceIDs` / `GetUnitAuras` in combat — use `CustomAuraContainerTemplate`.**
  - On WoW: Forever (12.x Midnight), `C_UnitAuras.GetUnitAuraInstanceIDs`, `GetUnitAuras`, `GetAuraDataByAuraInstanceID`, `GetAuraDuration`, and `GetAuraApplicationDisplayCount` enforce `RequiresUnitAuraAccess` (`FailureMode = "Error"`). Calling them from tainted addon code while `C_Secrets.ShouldAurasBeSecret()` is true (combat, encounters, dungeons/M+, PvP) throws a hard Lua error (`Auras cannot be accessed when secret while tainted`).
  - **Use instead:** Instantiate Blizzard's native secure `<AuraContainer>` (`CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")` from `Blizzard_AuraContainer/`), configure groups with `AddAuraGroup` (including `|INCLUDE_NAME_PLATE_ONLY` on nameplate filters so nameplate-only auras aren't dropped!), bind `SetIcon`/`SetDurationCooldown`/`SetDurationText`/`SetApplicationCount`/`AddDispelTypeTexture` inside `initializeFrame(btn)` (before `DenyTaintedAccessWhenAurasAreSecret` is applied), and guard any later restyling of `GetAuraGroupFrame` buttons with `not C_Secrets.ShouldAurasBeSecret()` and `btn:CanBeAccessedInContext()`, deferring to `PLAYER_REGEN_ENABLED` and `PLAYER_ENTERING_WORLD`.
- **Rule: Never trigger async C++ preloads inside bulk list builders.**
  - Call `C_Item.RequestLoadItemDataByID` / `C_QuestLog.RequestLoadQuestByID` only on visible/hovered items, and refresh active hover tooltips on `ITEM_DATA_LOAD_RESULT` / `QUEST_DATA_LOAD_RESULT` (using in-place `RenderPanelRows()` on `ITEM_DATA_LOAD_RESULT` instead of full list rebuilds).

---

## 6. Consistent `daves_*` Gold/Brass Icons & Uniform Brass Pill Buttons

When creating custom toolbar icons or small pill buttons across any `daves_*` addon, follow the established **`daves_sack` / `daves_map` handcrafted gold/brass style** (reference generators: `wowaddons/daves_sack/tools/Make-SackMedia.py`, `wowaddons/daves_map/tools/Make-Media.py`):

- **TGA Binary Format:** Uncompressed 32-bit BGRA TGA, top-left origin (`struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x28)`), power-of-two dimensions (`64x64` for icons, `128x64` for `2:1` pill frames). New `.tga` files require a **full WoW client restart**.
- **Gold/Brass Palette & SDF Shading:**
  - Dark outline: `RGB(20, 12, 2)`, outer anti-aliased edge `1 - smoothstep(-0.6, 0.7, d)`, interior metal boundary `d_metal = d + 1.85..2.0`.
  - Gold metal gradient: shadow `RGB(118, 86, 22)` -> highlight `RGB(242, 200, 91)` (`diag = (1 - (px - 8) / 48) * 0.55 + (1 - (py - 6) / 52) * 0.45`, cylindrical cosine sheen `0.20 * cyl`, upper-left bevel specular boost `+0.18` where `-4.2 < d_metal < -1.1`).
  - Paint paired glyphs like `plus.tga` and `minus.tga` on identical `64x64` square canvases with identical bar half-thickness (`hy = 6.8`) so `-` never stretches.
- **Borderless Toolbar Icon Buttons (No `BackdropTemplate` Box):**
  - Use a plain `CreateFrame("Button", nil, parent)` (`22x22`) with a centered `18x18` `ARTWORK` texture (`alpha = 0.78` resting; `1.0` + `OVERLAY` `ADD` glow at `0.35` alpha when active) and a centered `18x18` `HIGHLIGHT` texture (`SetBlendMode("ADD")`, `alpha = 0.45`).
- **Uniform Brass Pill Buttons (Never Use `BackdropTemplate` `edgeSize = 1`):**
  - `BackdropTemplate` with `edgeSize = 1` suffers from sub-pixel rounding at non-`1.0` UI scales (making one edge, often the bottom, render `2px` thick while the other three stay `1px`).
  - Instead, paint a symmetric anti-aliased beveled brass **`Media/pill.tga`** (`128x64`, `corner_r = 12`, uniform `border_w = 5.4`, recessed dark fill `RGB(15, 14, 12)` @ `0.90` alpha) on a plain `Button` with `pill.tga` `ADD` highlight (`0.35` alpha), warm cream/gold text (`|cffe8d8a8...|r` resting, `|cffffd200...|r` active), and comfortable outer padding (`>= 6px` inset inside `30px` bars for `21px` buttons). For buttons wider than `2:1` (e.g., `Clear`, `Show All`, `< Back`), 3-slice `pill.tga` horizontally (`0..0.25` left cap `width = height / 2`, `0.25..0.75` center strip, `0.75..1.0` right cap `width = height / 2`) so rounded corners and vertical borders never stretch horizontally.

---

## 7. Objective Tracker & Zone Quest Tracking (Anti-Regression Rules)

Objective Tracker auto-tracking (`daves_map/Tracker.lua` + `Focus.lua`) regresses easily because Blizzard's Quest Log, POI server bursts, and `QUEST_WATCH_LIST_CHANGED` interact subtly across zones, flight paths, and loading screens. Check every rule below before modifying `Tracker.lua`, `Focus.lua`, or any `C_QuestLog.*Watch` / `GetQuestUiMapID` / `GetQuestsOnMap` code (and run `Test-WowAddon.py`, which enforces `wowaddons/daves_map/tools/Check-Invariants.py`):

- **Rule: Use Blizzard's live Quest Log & World Map APIs ONLY for zone matching (`GetQuestUiMapID(q, true)` + `C_QuestLog.GetQuestsOnMap` + normalized Quest Log headers) — NEVER depend on QuestieDB.**
  - Always pass `ignoreWaypoints = true` to `C_QuestLog.GetQuestUiMapID(q, true)` (`ns.QuestUiMapID(q, true)`) when checking whether a quest belongs to the current zone; omitting `, true` returns cross-zone boat/flight/portal waypoints and pulls unrelated quests into the current zone.
  - Because `GetQuestUiMapID` returns only **one** map ID per quest, multi-zone quests whose primary map points elsewhere will vanish unless you also query `C_QuestLog.GetQuestsOnMap(mapID)` across every map ID in the current zone (excluding `info.isQuestStart == true`, `info.isMapIndicatorQuest == true`, and pins whose `info.mapID` lies outside the zone).
  - Never query QuestieDB (`ns.DATA`, `D.obj`, `D.map`, `D.endp`, `PinsOfQuest`, `QuestPin`) inside `QuestInZone()` — incomplete or stale QuestieDB spawns can conflict with Blizzard's live map POIs or override the player's actual Quest Log headers.
  - For in-progress (`not readyNow`) quests, always trust **`HeaderMatchesZone(header, names, normNames)`** (case-insensitive and stripping optional leading `"the "` via `^the%s+`, so `"The Hinterlands"` matches `"Hinterlands"` and vice versa) — even if `GetQuestUiMapID` fell back to a turn-in city.
- **Rule: Per-character pins (`daves_mapCharDB.pinned`) + two-pass `TrackZoneQuests` (remove out-of-zone BEFORE adding in-zone) + scan `C_QuestLog.GetNumQuestWatches()`.**
  - Store pinned quests per-character in `daves_mapCharDB.pinned` (`ns.pinned`), never account-wide `daves_mapDB.pinned` — an alt pinning a quest must never carry a stale unwatched pin onto another character.
  - Adding current-zone quests in the same pass as removing out-of-zone quests hits `MAX_QUEST_WATCHES` and silently drops valid current-zone quests. Always run Pass 1 (`RemoveQuestWatch` for out-of-zone quests) completely before Pass 2 (`AddQuestWatch` for current-zone quests), and **never gate Pass 2 behind `not pinned[q]`** (a stale or pre-existing pin on an unwatched quest would otherwise block tracking that quest forever, even in its own zone and after `/dmap zone sync`).
  - Never rely solely on `C_QuestLog.GetNumQuestLogEntries()` to find watched quests: collapsed Quest Log headers hide their child entries from the log scan. Always also iterate `C_QuestLog.GetNumQuestWatches()` so watched quests under collapsed headers cannot stay stuck out of zone.
  - Use monotonic sequence tokens on temporary flags (`ourRemove`/`ourAdd`/`accepted`/`keepFocus`) so a 2s cleanup timer from an earlier call can never clobber a newer mark and misclassify our own `RemoveQuestWatch` as a manual untrack (`syncState.manualUnwatched`).
- **Rule: Per-quest `manualUnwatched` — NEVER cancel `queuedZone` on `QUEST_WATCH_LIST_CHANGED`.**
  - When a player manually untracks one quest, `QUEST_WATCH_LIST_CHANGED(q, false)` fires. Cancelling a pending `queuedZone` sync drops zone tracking for **every other quest** in the zone (e.g., right after login or zoning). Record only that quest in `syncState.manualUnwatched[q] = true`, and clear `manualUnwatched` on `PLAYER_ENTERING_WORLD`, real `ZoneAreaKey()` change, manual re-track, quest accept/progress/removal, or forced `TrackZoneQuests(true)` (`/dmap zone sync`).
- **Rule: Trailing-edge `QUEST_POI_UPDATE` + self-healing `QUEST_LOG_UPDATE` + nested zone/micro-map resolution + taxi-landing detection.**
  - Blizzard's server streams quest POIs and Quest Log data asynchronously after login/zoning/quest accept. Handle `QUEST_POI_UPDATE` with trailing-edge coalescing (`Queue(true, wait)`), schedule a `1.5s` late-POI catch-up on `QUEST_ACCEPTED` when an accepted quest is still unwatched, self-heal in `QUEST_LOG_UPDATE` when previously unseen quests hydrate, a quest's Quest Log header hydrates/changes, or a quest drops from `Ready -> Not Ready`, retry transient `AddQuestWatch` failures below `MAX_QUEST_WATCHES`, walk nested `Zone`-in-`Zone` ancestors + child `Micro` maps (`C_Map.GetMapChildrenInfo`) + `GetSubZoneText()` + `C_QuestLog.GetQuestAdditionalHighlights`, hook `ADDON_LOADED("Blizzard_ObjectiveTracker")` -> `Queue(true, 0.3)`, and detect flight-path landings via `UNIT_EXITED_VEHICLE`, `UPDATE_BONUS_ACTIONBAR`, and `PLAYER_CONTROL_GAINED` (gated on `wasOnTaxi` or `ZoneKey()` change so combat stuns don't churn).
  - Never auto-pin an already-tracked in-zone quest inside `OnQuestAdvance` — only auto-pin an *untracked* outdoor quest that advances.
  - Keep unwatched in-progress dungeon quests out of outdoor zone tracking and synchronized between `Tracker.lua`'s **`Dungeon Quests`** section and `Focus.lua` / `PanelData.lua`'s `buckets.dungeon` (`Dungeon Quests` bucket).
- **Rule: Verify with `/dmap zone` and `/dmap zone sync`.**
  - Keep `/dmap zone` reporting both watched and unwatched non-ready quests with their per-quest match reason, Quest Log header, dungeon flag, and `manualUnwatched` flag so any in-game mismatch is immediately diagnosable without guessing.


