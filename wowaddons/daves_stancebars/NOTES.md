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

## Review Record

- Initial build (`v0.1.0`) full review (`API 15666a6e67`): applied all 11 Confirmed fixes (12.x macro `C_ActionBar.GetActionText` first + `subType` guard; `C_Flyout.GetFlyoutInfo` table `.name` + `not id` guards; OOC overflow `oocOccupied` auto-snapshot/restore & two-pass `ApplyAllSpecLayouts`; read-only inactive Dual Spec preview + button guards; `UIPanelCloseButtonNoScripts` combat-safe close; `IsForbidden()` tooltip guard + hovered slot refresh; clear `pendingOocForm` when disabled; preserve swap cursor in `PlaceCursorInBarSlot`; `cursor_busy` check + `AutoAssignBarPages` enabled-bar reservation; `WowStyle1DropdownTemplate` overhang spacing & dynamic `isSelected` + `[ACTIVE]` truncation; `ScrollFrameTemplate` modern `MinimalScrollBar` + `StaticPopup_Show` 4th `data` parameter).
