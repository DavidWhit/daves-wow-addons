# Dave's Stance Bars — Architecture & Maintenance Notes

## Architecture & Module Ownership

- **Strict per-character persistence (`daves_stancebarsCharDB`)**: Everything (bar enable flags, stance-to-page mappings, saved 12-slot Dual Spec snapshots, window position) is stored strictly per character.
- **Single owner per state**:
  - `Catalog.lua` is 100% pure read-only metadata and WoW API queries (zero widget creation, zero state mutation).
  - `LayoutStore.lua` owns all reads/writes to `ns.db.specs[specIdx]` and all out-of-combat `Pickup*`/`PlaceAction` slot manipulation.
  - `SwapEngine.lua` owns `DavesStanceBarsDriver` (`SecureHandlerStateTemplate`), combat-lockdown deferral (`pendingRebuild`, `pendingOocForm`, `pendingSpecLoad`), and event lifecycle.
  - `ConfigCards.lua` owns shared UI primitives, interactive 12-slot buttons, and pooled stance cards.
  - `ConfigUI.lua` owns the deferred `/stancebars` window (`DavesStanceBarsFrame`), spec/bar selectors, and live refresh.
  - `Options.lua` owns Blizzard Settings registration and two-way `syncingSettings`-guarded updates.

## Critical WoW: Forever (`16001`) Taint & Combat Rules

- **Never touch `MainActionBar` (Bar 1)**: Blizzard's `ActionBarController` natively pages Bar 1 for stances, forms, stealth, vehicles, and overrides. `daves_stancebars` only manages Blizzard MultiBars 2-8 (`MultiBarBottomLeft`..`MultiBar7`).
- **All `actionpage` attribute writes on Blizzard action buttons run strictly inside `SecureHandlerStateTemplate` restricted snippets**:
  - `DavesStanceBarsDriver` binds frame refs (`SetFrameRef("b<bar>_<slot>", btn)`) out of combat and writes `btn:SetAttribute("actionpage", page)` (or `nil` on bar disable via `_clear_bar`) exclusively inside static restricted snippets (`SNIPPET_APPLY_STANCE` / `SNIPPET_CLEAR_BAR`, compiled by Blizzard via `loadstring_untainted` with zero `function` keywords and zero `{}` braces).
  - Setting `actionpage` on each button (not just the parent bar) triggers Blizzard's untainted `ActionBarActionButtonDerivedMixin_OnAttributeChanged` -> `UpdateAction()` -> `C_ActionBar.RegisterActionUIButton` & `bar:UpdateShownButtons()`, keeping icons, cooldowns, charges, range checks, proc glows, and keybinds working mid-combat with zero taint.
- **Never call `Show()`/`Hide()` or `Settings.SetValue("PROXY_SHOW_ACTIONBAR_*")` on Blizzard's `EditModeActionBarTemplate` frames**: Auto-Assign prefers already-hidden Blizzard bars + Extra Page 2 instead of mutating Blizzard bar visibility settings.
- **Out-of-combat snapshot restore (`LayoutStore.lua`)**: All `Pickup*` / `PlaceAction` / `ClearCursor` operations are strictly guarded by `InCombatLockdown()` and `GetCursorInfo()`, and only touch slots whose inspected action differs from the saved entry. Macros are stored by name (resolved via `GetNumMacros()` + `GetMacroInfo(i)`) rather than fragile index.
- **`Esc > Options > AddOns` search-tag taint safety (`Options.lua`)**: Always pass `addSearchTags = false` to `CreateSettingsButtonInitializer` and register via `Settings.RegisterInitializer(category, ...)` (never `addSearchTags = true`, `layout:AddInitializer`, or `:AddSearchTags`), so `initializer.searchTags` is never written outside `SettingsInbound`'s secure `AttributeDelegate` and `Esc > Options` searches stay 100% untainted (preserving Action Bars & Edit Mode layout switching).

## Review Record

- Initial build (`v0.1.0`) full review (`API 15666a6e67`): applied all 11 Confirmed fixes (12.x macro `C_ActionBar.GetActionText` first + `subType` guard; `C_Flyout.GetFlyoutInfo` table `.name` + `not id` guards; OOC overflow `oocOccupied` auto-snapshot/restore & two-pass `ApplyAllSpecLayouts`; read-only inactive Dual Spec preview + button guards; `UIPanelCloseButtonNoScripts` combat-safe close; `IsForbidden()` tooltip guard + hovered slot refresh; clear `pendingOocForm` when disabled; preserve swap cursor in `PlaceCursorInBarSlot`; `cursor_busy` check + `AutoAssignBarPages` enabled-bar reservation; `WowStyle1DropdownTemplate` overhang spacing & dynamic `isSelected` + `[ACTIVE]` truncation; `ScrollFrameTemplate` modern `MinimalScrollBar` + `StaticPopup_Show` 4th `data` parameter).
- Optimization & architecture pass (`v0.1.1`) diff review (`API 15666a6e67`): cached stances/O(1) `GetStanceName`, zero-allocation `SlotMatchesEntry` diffing + per-apply lazy macro/flyout/mount lookup caches, single-bind `WowStyle1DropdownTemplate` menus with `dd:Update()` fast path, show/hide-gated `ACTIONBAR_SLOT_CHANGED` watching (`0.00ms` idle CPU), selective `_clear_bar` tracking (`state.enabledBars`), `specTimerSeq` coalescing & unified post-combat `ApplySpecLayoutsWithReport`, unified `GetStanceEditBlockReason()` (fixing OOC-inactive `Save`/`Load` & combat-deferred `ooc_occupied` protection), safe `SetStancePageAssignment()` defaultPage restoration, shared `AttachPixelBorder()`, dot-syntax `ns.InitOptions`/`ns.OpenOptions`, and two-way `ns.SyncViewedSpec()`. All 5 Confirmed diff-review fixes applied (`0` errors, `0` warnings).
- Settings search taint fix (`v0.1.2`) diff review (`API 15666a6e67`): switched `Options.lua`'s `Open /stancebars` button to `CreateSettingsButtonInitializer(..., false)` + `Settings.RegisterInitializer(category, ...)` so `Esc > Options` search never reads addon-tainted `initializer.searchTags` (`0` errors, `0` warnings, `0` review findings).
