-- daves_stancebars / LayoutStore.lua
-- Single owner of per-character/per-spec bar mappings and saved 12-slot skill layouts,
-- plus zero-allocation slot diffing and out-of-combat snapshot, restore, copy, and editing.

local _, ns = ...

local PAGE_SLOT_COUNT = ns.PAGE_SLOT_COUNT or 12
local RANDOM_MOUNT_ID = ns.RANDOM_MOUNT_ID or 268435455

---------------------------------------------------------------------------
-- Profile ownership (stored strictly inside per-character daves_stancebarsCharDB)
---------------------------------------------------------------------------
function ns.GetSpecProfile(specIdx)
	local idx = (specIdx == 2) and 2 or 1
	if not ns.db then return { bars = {} } end
	local profile = ns.db.specs[idx]
	if type(profile) ~= "table" then
		profile = { bars = {} }
		ns.db.specs[idx] = profile
	end
	if type(profile.bars) ~= "table" then
		profile.bars = {}
	end
	-- Action Bar 1 backup defaults ON (non-destructive: restores only stances you explicitly save).
	if profile.bars[1] == nil then
		profile.bars[1] = {
			enabled = true,
			pages = {},
			layouts = {},
		}
	end
	return profile
end

function ns.EnsureBarConfig(specIdx, barIndex)
	local profile = ns.GetSpecProfile(specIdx)
	local cfg = profile.bars[barIndex]
	if type(cfg) ~= "table" then
		local bar = ns.GetBarByIndex(barIndex)
		cfg = {
			enabled = (bar and bar.isNativeMainBar) and true or false,
			pages = {},
			layouts = {},
		}
		profile.bars[barIndex] = cfg
	end
	if type(cfg.pages) ~= "table" then cfg.pages = {} end
	if type(cfg.layouts) ~= "table" then cfg.layouts = {} end
	return cfg
end

-- Persist Blizzard's live native Action Bar 1 page for the current stance into per-character DB.
-- Returns true only when the stored mapping changed.
function ns.RecordCurrentBar1NativePage()
	if not ns.db then return false end
	local formId = ns.GetActiveStance()
	if not formId or formId == 0 then return false end
	local spellID = ns.GetStanceSpellID(formId)
	if not spellID then return false end
	local page = ns.GetCurrentBar1NativePage()
	if not page then return false end
	local key = "spell:" .. tostring(spellID)
	if type(ns.db.bar1Pages) ~= "table" then
		ns.db.bar1Pages = {}
	end
	if ns.db.bar1Pages[key] == page then return false end
	ns.db.bar1Pages[key] = page
	return true
end

function ns.GetAssignedPage(specIdx, barIndex, stanceId)
	local bar = ns.GetBarByIndex(barIndex)
	if not bar then return nil end
	if bar.isNativeMainBar then
		return ns.GetBar1NativePage(stanceId)
	end
	local profile = ns.GetSpecProfile(specIdx)
	local cfg = profile.bars[barIndex]
	if cfg and cfg.pages and cfg.pages[stanceId] ~= nil then
		return cfg.pages[stanceId]
	end
	return bar.defaultPage
end

-- Returns numeric page that currently holds the skills for (barIndex, stanceId).
-- In "ooc" (Saved Layout Only) mode, the bar stays on its own default page.
function ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	local bar = ns.GetBarByIndex(barIndex)
	if not bar then return nil end
	if bar.isNativeMainBar then
		return ns.GetBar1NativePage(stanceId)
	end
	local assigned = ns.GetAssignedPage(specIdx, barIndex, stanceId)
	if type(assigned) == "number" then
		return assigned
	end
	return bar.defaultPage
end

-- Returns nil when live slot operations are safe for (specIdx, barIndex, stanceId),
-- or a reason string ("inactive_spec" | "bar1_unknown_page" | "ooc_occupied" | "ooc_inactive") when read-only.
function ns.GetStanceEditBlockReason(specIdx, barIndex, stanceId)
	local isActiveSpec = (specIdx == ns.GetEffectiveSpecIndex())
	if not isActiveSpec then
		return "inactive_spec"
	end
	local bar = ns.GetBarByIndex(barIndex)
	if not bar then return "no_bar" end

	if bar.isNativeMainBar then
		if ns.GetBar1NativePage(stanceId) == nil then
			return "bar1_unknown_page"
		end
		return nil
	end

	local assigned = ns.GetAssignedPage(specIdx, barIndex, stanceId)
	local activeForm = ns.GetActiveStance()
	local isCurrentStance = (stanceId == activeForm)
	local oocBusy = ns.IsBarOocOccupied and ns.IsBarOocOccupied(barIndex) or false

	if oocBusy and (assigned == bar.defaultPage) then
		return "ooc_occupied"
	end
	if assigned == "ooc" and not isCurrentStance then
		return "ooc_inactive"
	end
	return nil
end

function ns.SetBarSwapEnabled(specIdx, barIndex, enabled)
	local bar = ns.GetBarByIndex(barIndex)
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	cfg.enabled = enabled and true or false
	if bar and bar.isNativeMainBar then
		return
	end
	if cfg.enabled and not next(cfg.pages) then
		ns.AutoAssignBarPages(specIdx, barIndex)
	end
	if not cfg.enabled and specIdx == ns.GetEffectiveSpecIndex() and ns.SetBarOocOccupied then
		ns.SetBarOocOccupied(barIndex, nil)
	end
	if specIdx == ns.GetEffectiveSpecIndex() and ns.RebuildDriver then
		ns.RebuildDriver()
	end
end

function ns.SetStancePageAssignment(specIdx, barIndex, stanceId, pageValue)
	local bar = ns.GetBarByIndex(barIndex)
	if bar and bar.isNativeMainBar then return end
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	local prev = cfg.pages[stanceId]
	cfg.pages[stanceId] = pageValue
	if prev == "ooc" and pageValue ~= "ooc" and specIdx == ns.GetEffectiveSpecIndex() and ns.SetBarOocOccupied then
		if ns.GetBarOocOccupiedForm and ns.GetBarOocOccupiedForm(barIndex) == stanceId then
			if bar and pageValue == bar.defaultPage then
				ns.SetBarOocOccupied(barIndex, nil)
			elseif bar then
				-- Restore a defaultPage stance's saved layout before releasing oocOccupied so defaultPage isn't left clobbered.
				local restoreLayout = nil
				local stances = ns.GetCharacterStances()
				for i = 1, #stances do
					local stId = stances[i].id
					if stId ~= stanceId and ns.GetAssignedPage(specIdx, barIndex, stId) == bar.defaultPage and cfg.layouts[stId] then
						restoreLayout = cfg.layouts[stId]
						break
					end
				end
				if not restoreLayout then
					ns.SetBarOocOccupied(barIndex, nil)
				elseif ns.ApplyLayoutToPage(bar.defaultPage, restoreLayout) then
					ns.SetBarOocOccupied(barIndex, nil)
				end
			end
		end
	end
	if specIdx == ns.GetEffectiveSpecIndex() and ns.RebuildDriver then
		ns.RebuildDriver()
	end
end

---------------------------------------------------------------------------
-- One-click Auto-Assign Free Bars (prefers hidden Blizzard bars + Extra Page 2)
---------------------------------------------------------------------------
local AUTO_CANDIDATE_ORDER = { 13, 14, 15, 2, 4, 3, 5, 6 }

function ns.AutoAssignBarPages(specIdx, barIndex)
	local bar = ns.GetBarByIndex(barIndex)
	if not bar or bar.isNativeMainBar then return 0, 0 end
	local stances = ns.GetCharacterStances()
	local profile = ns.GetSpecProfile(specIdx)
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)

	-- Collect pages already claimed by OTHER enabled MultiBars in this spec, or visible Blizzard bars.
	local reserved = {}
	for i = 1, #ns.BARS do
		local otherBar = ns.BARS[i]
		if not otherBar.isNativeMainBar and otherBar.index ~= barIndex then
			local oCfg = profile.bars[otherBar.index]
			if oCfg and oCfg.enabled then
				-- Always protect another enabled bar's native Stance 1 page even before its pages are populated.
				reserved[otherBar.defaultPage] = true
				if oCfg.pages then
					for _, pVal in pairs(oCfg.pages) do
						if type(pVal) == "number" then
							reserved[pVal] = true
						end
					end
				end
			end
			if ns.IsBlizzardBarShown(otherBar.index) then
				reserved[otherBar.defaultPage] = true
			end
		end
	end

	local assignedCombat = 0
	local assignedOoc = 0
	local usedHere = {}

	for idx = 1, #stances do
		local st = stances[idx]
		if idx == 1 then
			cfg.pages[st.id] = bar.defaultPage
			usedHere[bar.defaultPage] = true
			assignedCombat = assignedCombat + 1
		else
			local picked = nil
			local existing = cfg.pages[st.id]
			if type(existing) == "number" and not reserved[existing] and not usedHere[existing] then
				picked = existing
			else
				for j = 1, #AUTO_CANDIDATE_ORDER do
					local pageNum = AUTO_CANDIDATE_ORDER[j]
					if not reserved[pageNum] and not usedHere[pageNum] then
						picked = pageNum
						break
					end
				end
			end
			if picked then
				cfg.pages[st.id] = picked
				usedHere[picked] = true
				assignedCombat = assignedCombat + 1
			else
				cfg.pages[st.id] = "ooc"
				assignedOoc = assignedOoc + 1
			end
		end
	end

	return assignedCombat, assignedOoc
end

function ns.AutoAssignAllEnabledBars(specIdx)
	local profile = ns.GetSpecProfile(specIdx)
	local totalCombat, totalOoc, barCount = 0, 0, 0
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		if not bar.isNativeMainBar then
			local cfg = profile.bars[bar.index]
			if cfg and cfg.enabled then
				barCount = barCount + 1
				local c, o = ns.AutoAssignBarPages(specIdx, bar.index)
				totalCombat = totalCombat + c
				totalOoc = totalOoc + o
			end
		end
	end
	return barCount, totalCombat, totalOoc
end

---------------------------------------------------------------------------
-- Zero-allocation Slot Diffing & Snapshot Helpers
---------------------------------------------------------------------------
function ns.SnapshotPage(pageNum)
	local startSlot = ns.PageSlotRange(pageNum)
	local slots = {}
	for i = 1, PAGE_SLOT_COUNT do
		local entry = ns.InspectActionSlot(startSlot + i - 1)
		if entry then
			slots[i] = entry
		end
	end
	return slots
end

local function SlotMatchesEntry(slot, desired)
	local hasAction = C_ActionBar.HasAction(slot)
	if desired == nil then
		return not hasAction
	end
	if not hasAction then
		return false
	end

	local kind, id, subType = GetActionInfo(slot)
	if not kind or issecretvalue(kind) or kind ~= desired.kind then
		return false
	end

	if kind == "macro" then
		local label = C_ActionBar.GetActionText(slot)
		if issecretvalue(label) then label = nil end
		local safeSubType = (subType and not issecretvalue(subType)) and subType or ""
		local isRawIndex = (safeSubType == "") and id and not issecretvalue(id) and type(id) == "number" and id >= 1 and id <= 150
		local liveName = (label and label ~= "") and label or (isRawIndex and GetMacroInfo(id)) or ""
		local savedName = desired.name or ""
		if savedName ~= "" or liveName ~= "" then
			return liveName == savedName
		end
		return isRawIndex and id == desired.id
	elseif kind == "equipmentset" then
		if not id or issecretvalue(id) then return false end
		return tostring(id) == (desired.name or "")
	else
		if issecretvalue(id) then return false end
		return id == desired.id
	end
end

function ns.CountLayoutActions(layout)
	if type(layout) ~= "table" then return 0 end
	local n = 0
	for i = 1, PAGE_SLOT_COUNT do
		if layout[i] ~= nil then n = n + 1 end
	end
	return n
end

function ns.DoesPageMatchLayout(pageNum, layout)
	if type(layout) ~= "table" then return false end
	local startSlot = ns.PageSlotRange(pageNum)
	for i = 1, PAGE_SLOT_COUNT do
		if not SlotMatchesEntry(startSlot + i - 1, layout[i]) then
			return false
		end
	end
	return true
end

---------------------------------------------------------------------------
-- Out-of-combat action pickup & slot placement (with per-apply lookup cache)
---------------------------------------------------------------------------
local function GetMacroLookup(ctx)
	if ctx.macros then return ctx.macros end
	local map = {}
	local numGlobal, numChar = GetNumMacros()
	local totalGlobal = numGlobal or 0
	local totalChar = numChar or 0
	for i = 1, totalGlobal do
		local name = GetMacroInfo(i)
		if name and not map[name] then map[name] = i end
	end
	for i = 121, 120 + totalChar do
		local name = GetMacroInfo(i)
		if name and not map[name] then map[name] = i end
	end
	ctx.macros = map
	return map
end

local function GetFlyoutLookup(ctx)
	if ctx.flyouts then return ctx.flyouts end
	local map = {}
	if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
		local numLines = C_SpellBook.GetNumSpellBookSkillLines() or 0
		for lineIdx = 1, numLines do
			local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo(lineIdx)
			if lineInfo and lineInfo.itemIndexOffset and lineInfo.numSpellBookItems then
				for slot = lineInfo.itemIndexOffset + 1, lineInfo.itemIndexOffset + lineInfo.numSpellBookItems do
					local itemInfo = C_SpellBook.GetSpellBookItemInfo(slot, Enum.SpellBookSpellBank.Player)
					if itemInfo and itemInfo.itemType == Enum.SpellBookItemType.Flyout and itemInfo.actionID then
						map[itemInfo.actionID] = slot
					end
				end
			end
		end
	end
	ctx.flyouts = map
	return map
end

local function GetMountLookup(ctx)
	if ctx.mounts then return ctx.mounts end
	local map = {}
	if C_MountJournal and C_MountJournal.GetNumDisplayedMounts then
		local num = C_MountJournal.GetNumDisplayedMounts() or 0
		for i = 1, num do
			local mountID = C_MountJournal.GetDisplayedMountID(i)
			if mountID then map[mountID] = i end
		end
	end
	ctx.mounts = map
	return map
end

local function PickupSavedEntry(entry, ctx)
	if type(entry) ~= "table" or not entry.kind then return false end
	ClearCursor()

	if entry.kind == "spell" then
		if entry.id then
			C_Spell.PickupSpell(entry.id)
			if GetCursorInfo() then return true end
			if C_SpellBook and C_SpellBook.FindBaseSpellByID then
				local baseID = C_SpellBook.FindBaseSpellByID(entry.id)
				if baseID and baseID ~= entry.id then
					C_Spell.PickupSpell(baseID)
					if GetCursorInfo() then return true end
				end
			end
			if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
				local overID = C_SpellBook.FindSpellOverrideByID(entry.id)
				if overID and overID ~= entry.id then
					C_Spell.PickupSpell(overID)
					if GetCursorInfo() then return true end
				end
			end
		end
		return false
	elseif entry.kind == "macro" then
		local idx = (entry.name and entry.name ~= "" and GetMacroLookup(ctx)[entry.name]) or entry.id
		if idx then
			PickupMacro(idx)
			return GetCursorInfo() ~= nil
		end
		return false
	elseif entry.kind == "item" then
		if entry.id then
			C_Item.PickupItem(entry.id)
			return GetCursorInfo() ~= nil
		end
		return false
	elseif entry.kind == "equipmentset" then
		if entry.name and C_EquipmentSet and C_EquipmentSet.GetEquipmentSetID then
			local setID = C_EquipmentSet.GetEquipmentSetID(entry.name)
			if setID then
				C_EquipmentSet.PickupEquipmentSet(setID)
				return GetCursorInfo() ~= nil
			end
		end
		return false
	elseif entry.kind == "summonmount" then
		if entry.id == RANDOM_MOUNT_ID then
			C_MountJournal.Pickup(0)
			return GetCursorInfo() ~= nil
		end
		if entry.id then
			local dispIdx = GetMountLookup(ctx)[entry.id]
			if dispIdx then
				C_MountJournal.Pickup(dispIdx)
				if GetCursorInfo() then return true end
			end
		end
		if entry.spellID then
			C_Spell.PickupSpell(entry.spellID)
			return GetCursorInfo() ~= nil
		end
		return false
	elseif entry.kind == "flyout" then
		local bookSlot = entry.id and GetFlyoutLookup(ctx)[entry.id]
		if bookSlot then
			C_SpellBook.PickupSpellBookItem(bookSlot, Enum.SpellBookSpellBank.Player)
			return GetCursorInfo() ~= nil
		end
		return false
	elseif entry.kind == "companion" then
		if entry.id and PickupCompanion then
			PickupCompanion(entry.subType or "MOUNT", entry.id)
			return GetCursorInfo() ~= nil
		end
		return false
	end

	return false
end

function ns.ApplyLayoutToPage(pageNum, layout, lookupCtx)
	if InCombatLockdown() then
		return false, "in_combat", 0
	end
	if type(layout) ~= "table" then
		return false, "no_layout", 0
	end
	if GetCursorInfo() then
		return false, "cursor_busy", 0
	end

	local ctx = lookupCtx or {}
	local startSlot = ns.PageSlotRange(pageNum)
	local skipped = 0

	for i = 1, PAGE_SLOT_COUNT do
		local slot = startSlot + i - 1
		local desired = layout[i]
		if not SlotMatchesEntry(slot, desired) then
			if desired == nil then
				if C_ActionBar.HasAction(slot) then
					PickupAction(slot)
					ClearCursor()
				end
			else
				if PickupSavedEntry(desired, ctx) then
					PlaceAction(slot)
					ClearCursor()
				else
					skipped = skipped + 1
				end
			end
		end
	end

	ClearCursor()
	return true, nil, skipped
end

---------------------------------------------------------------------------
-- High-level Save / Load / Copy / Direct Slot Edit actions
---------------------------------------------------------------------------
function ns.SaveBarStanceLayout(specIdx, barIndex, stanceId)
	local blockReason = ns.GetStanceEditBlockReason(specIdx, barIndex, stanceId)
	if blockReason then return nil, blockReason end
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	local pageNum = ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	if not pageNum then return nil, "no_page" end
	local snap = ns.SnapshotPage(pageNum)
	cfg.layouts[stanceId] = snap
	return snap, nil
end

function ns.LoadBarStanceLayout(specIdx, barIndex, stanceId)
	if InCombatLockdown() then
		return false, "in_combat", 0
	end
	local blockReason = ns.GetStanceEditBlockReason(specIdx, barIndex, stanceId)
	if blockReason then
		return false, blockReason, 0
	end
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	local layout = cfg.layouts[stanceId]
	if not layout then
		return false, "no_layout", 0
	end
	local pageNum = ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	if not pageNum then
		return false, "no_page", 0
	end
	return ns.ApplyLayoutToPage(pageNum, layout)
end

function ns.CopyStanceLayout(specIdx, barIndex, fromStanceId, toStanceId)
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	local isActiveSpec = (specIdx == ns.GetEffectiveSpecIndex())
	local sourceLayout = cfg.layouts[fromStanceId]
	if not sourceLayout and isActiveSpec and not ns.GetStanceEditBlockReason(specIdx, barIndex, fromStanceId) then
		local srcPage = ns.ResolveTargetPage(specIdx, barIndex, fromStanceId)
		if srcPage then
			sourceLayout = ns.SnapshotPage(srcPage)
		end
	end
	if not sourceLayout then
		return false, "no_source", 0
	end

	local copy = ns.DeepCopy(sourceLayout)
	cfg.layouts[toStanceId] = copy

	if isActiveSpec and not InCombatLockdown() and not ns.GetStanceEditBlockReason(specIdx, barIndex, toStanceId) then
		local dstPage = ns.ResolveTargetPage(specIdx, barIndex, toStanceId)
		if dstPage then
			return ns.ApplyLayoutToPage(dstPage, copy)
		end
	end
	return true, nil, 0
end

function ns.SaveAllCurrentBars(specIdx, stanceId)
	if specIdx ~= ns.GetEffectiveSpecIndex() then return 0 end
	local profile = ns.GetSpecProfile(specIdx)
	local count = 0
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled then
			local snap = ns.SaveBarStanceLayout(specIdx, bar.index, stanceId)
			if snap then count = count + 1 end
		end
	end
	return count
end

function ns.SaveAllCurrentBarsForActive()
	return ns.SaveAllCurrentBars(ns.GetEffectiveSpecIndex(), ns.GetActiveStance())
end

-- Snapshot every readable stance across Action Bar 1 (if enabled) and all enabled Bars 2-8.
function ns.SaveAllSpecLayouts(specIdx)
	if specIdx ~= ns.GetEffectiveSpecIndex() then return 0, 0, 0 end
	local profile = ns.GetSpecProfile(specIdx)
	local stances = ns.GetCharacterStances()
	local savedLayouts, barCount, skippedStances = 0, 0, 0
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled then
			local savedForBar = false
			for j = 1, #stances do
				local snap = ns.SaveBarStanceLayout(specIdx, bar.index, stances[j].id)
				if snap then
					savedLayouts = savedLayouts + 1
					savedForBar = true
				else
					skippedStances = skippedStances + 1
				end
			end
			if savedForBar then
				barCount = barCount + 1
			end
		end
	end
	return savedLayouts, barCount, skippedStances
end

function ns.SaveAllActiveSpecLayouts()
	return ns.SaveAllSpecLayouts(ns.GetEffectiveSpecIndex())
end

local function ApplyBarNumericStance(specIdx, barIndex, stanceId, layout, writtenPages, lookupCtx)
	if not layout then return false, 0 end
	local assigned = ns.GetAssignedPage(specIdx, barIndex, stanceId)
	if type(assigned) == "number" and not writtenPages[assigned] then
		local ok, _, skipped = ns.ApplyLayoutToPage(assigned, layout, lookupCtx)
		if ok then
			writtenPages[assigned] = true
			return true, skipped or 0
		end
	end
	return false, 0
end

function ns.ApplyAllSpecLayouts(specIdx)
	if InCombatLockdown() then return 0, 0, "in_combat" end
	if GetCursorInfo() then return 0, 0, "cursor_busy" end
	local profile = ns.GetSpecProfile(specIdx)
	local stances = ns.GetCharacterStances()
	local activeForm = ns.GetActiveStance()
	local applied, totalSkipped = 0, 0
	local writtenPages = {}
	local lookupCtx = {}

	-- Pass 1: Restore Action Bar 1 (native pages) and all combat-backed MultiBar pages deterministically.
	-- Prioritize activeForm first so if multiple stances share one native page (e.g. Page 1), activeForm wins.
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled and cfg.layouts then
			local seen = {}
			if cfg.layouts[activeForm] then
				seen[activeForm] = true
				local ok, skipped = ApplyBarNumericStance(specIdx, bar.index, activeForm, cfg.layouts[activeForm], writtenPages, lookupCtx)
				if ok then
					applied = applied + 1
					totalSkipped = totalSkipped + skipped
				end
			end
			for j = 1, #stances do
				local stId = stances[j].id
				if not seen[stId] and cfg.layouts[stId] then
					seen[stId] = true
					local ok, skipped = ApplyBarNumericStance(specIdx, bar.index, stId, cfg.layouts[stId], writtenPages, lookupCtx)
					if ok then
						applied = applied + 1
						totalSkipped = totalSkipped + skipped
					end
				end
			end
			for stId, layout in pairs(cfg.layouts) do
				if not seen[stId] then
					local ok, skipped = ApplyBarNumericStance(specIdx, bar.index, stId, layout, writtenPages, lookupCtx)
					if ok then
						applied = applied + 1
						totalSkipped = totalSkipped + skipped
					end
				end
			end
		end
	end

	-- Pass 2: Active "ooc" overflow stance supersedes bar.defaultPage deterministically (MultiBars 2-8 only).
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		if not bar.isNativeMainBar then
			local cfg = profile.bars[bar.index]
			if cfg and cfg.enabled and cfg.layouts then
				local assigned = ns.GetAssignedPage(specIdx, bar.index, activeForm)
				local layout = cfg.layouts[activeForm]
				if assigned == "ooc" and layout then
					local ok, _, skipped = ns.ApplyLayoutToPage(bar.defaultPage, layout, lookupCtx)
					if ok then
						if ns.SetBarOocOccupied then ns.SetBarOocOccupied(bar.index, activeForm) end
						applied = applied + 1
						totalSkipped = totalSkipped + (skipped or 0)
					end
				elseif ns.SetBarOocOccupied then
					ns.SetBarOocOccupied(bar.index, nil)
				end
			end
		end
	end

	return applied, totalSkipped, nil
end

function ns.ApplyActiveSpecLayouts()
	return ns.ApplyAllSpecLayouts(ns.GetEffectiveSpecIndex())
end

-- Direct slot editing from the visual 12-slot preview strip (out of combat only).
function ns.PlaceCursorInBarSlot(specIdx, barIndex, stanceId, slotOffset)
	if InCombatLockdown() then return false, "in_combat" end
	local blockReason = ns.GetStanceEditBlockReason(specIdx, barIndex, stanceId)
	if blockReason then return false, blockReason end
	if not GetCursorInfo() then return false, "no_cursor" end
	local pageNum = ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	if not pageNum then return false, "no_page" end

	local startSlot = ns.PageSlotRange(pageNum)
	local slot = startSlot + slotOffset - 1
	-- Do NOT call ClearCursor() here: dropping onto an occupied slot moves the displaced action
	-- onto the cursor so the player can swap/rearrange skills cleanly (matches ActionButton.lua).
	PlaceAction(slot)

	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	if cfg.layouts[stanceId] then
		cfg.layouts[stanceId][slotOffset] = ns.InspectActionSlot(slot)
	end
	return true
end

function ns.ClearBarSlot(specIdx, barIndex, stanceId, slotOffset)
	if InCombatLockdown() then return false, "in_combat" end
	local blockReason = ns.GetStanceEditBlockReason(specIdx, barIndex, stanceId)
	if blockReason then return false, blockReason end
	local pageNum = ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	if not pageNum then return false, "no_page" end

	local startSlot = ns.PageSlotRange(pageNum)
	local slot = startSlot + slotOffset - 1
	if C_ActionBar.HasAction(slot) then
		PickupAction(slot)
		ClearCursor()
	end

	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	if cfg.layouts[stanceId] then
		cfg.layouts[stanceId][slotOffset] = nil
	end
	return true
end

function ns.ResetSpecProfile(specIdx)
	local idx = (specIdx == 2) and 2 or 1
	if ns.db then
		ns.db.specs[idx] = { bars = {} }
	end
	if idx == ns.GetEffectiveSpecIndex() and ns.ClearAllOocOccupied then
		ns.ClearAllOocOccupied()
	end
end
