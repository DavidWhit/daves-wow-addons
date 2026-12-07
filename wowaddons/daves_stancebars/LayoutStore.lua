-- daves_stancebars / LayoutStore.lua
-- Single owner of per-character/per-spec bar mappings and saved 12-slot skill layouts,
-- plus out-of-combat snapshot, restore, copy, and direct slot editing.

local _, ns = ...

local PAGE_SLOT_COUNT = 12
local RANDOM_MOUNT_ID = 268435455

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
	return profile
end

function ns.EnsureBarConfig(specIdx, barIndex)
	local profile = ns.GetSpecProfile(specIdx)
	local cfg = profile.bars[barIndex]
	if type(cfg) ~= "table" then
		cfg = {
			enabled = false,
			pages = {},
			layouts = {},
		}
		profile.bars[barIndex] = cfg
	end
	if type(cfg.pages) ~= "table" then cfg.pages = {} end
	if type(cfg.layouts) ~= "table" then cfg.layouts = {} end
	return cfg
end

function ns.GetAssignedPage(specIdx, barIndex, stanceId)
	local bar = ns.GetBarByIndex(barIndex)
	if not bar then return nil end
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
	local assigned = ns.GetAssignedPage(specIdx, barIndex, stanceId)
	if type(assigned) == "number" then
		return assigned
	end
	return bar.defaultPage
end

---------------------------------------------------------------------------
-- One-click Auto-Assign Free Bars (prefers hidden Blizzard bars + Extra Page 2)
---------------------------------------------------------------------------
local AUTO_CANDIDATE_ORDER = { 13, 14, 15, 2, 4, 3, 5, 6 }

function ns.AutoAssignBarPages(specIdx, barIndex)
	local bar = ns.GetBarByIndex(barIndex)
	if not bar then return 0, 0 end
	local stances = ns.GetCharacterStances()
	local profile = ns.GetSpecProfile(specIdx)
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)

	-- Collect pages already claimed by OTHER enabled bars in this spec, or visible Blizzard bars.
	local reserved = {}
	for _, otherBar in ipairs(ns.BARS) do
		if otherBar.index ~= barIndex then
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

	-- First stance keeps this bar's own native page.
	local assignedCombat = 0
	local assignedOoc = 0
	local usedHere = {}

	for idx, st in ipairs(stances) do
		if idx == 1 then
			cfg.pages[st.id] = bar.defaultPage
			usedHere[bar.defaultPage] = true
			assignedCombat = assignedCombat + 1
		else
			local picked = nil
			-- Prefer keeping an existing non-conflicting assignment if valid.
			local existing = cfg.pages[st.id]
			if type(existing) == "number" and not reserved[existing] and not usedHere[existing] then
				picked = existing
			else
				for _, pageNum in ipairs(AUTO_CANDIDATE_ORDER) do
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
				-- All free server pages are taken; fall back cleanly to Saved Layout (OOC) mode.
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
	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled then
			barCount = barCount + 1
			local c, o = ns.AutoAssignBarPages(specIdx, bar.index)
			totalCombat = totalCombat + c
			totalOoc = totalOoc + o
		end
	end
	return barCount, totalCombat, totalOoc
end

---------------------------------------------------------------------------
-- Snapshot & comparison helpers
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

local function EntriesEqual(a, b)
	if a == nil and b == nil then return true end
	if a == nil or b == nil then return false end
	if a.kind ~= b.kind then return false end
	if a.kind == "macro" or a.kind == "equipmentset" then
		return (a.name or "") == (b.name or "")
	end
	return a.id == b.id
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
		local live = ns.InspectActionSlot(startSlot + i - 1)
		if not EntriesEqual(live, layout[i]) then
			return false
		end
	end
	return true
end

---------------------------------------------------------------------------
-- Out-of-combat action pickup & slot placement
---------------------------------------------------------------------------
local function FindMacroIndexByName(macroName)
	if not macroName or macroName == "" then return nil end
	local numGlobal, numChar = GetNumMacros()
	local totalGlobal = numGlobal or 0
	local totalChar = numChar or 0
	for i = 1, totalGlobal do
		local name = GetMacroInfo(i)
		if name == macroName then return i end
	end
	for i = 121, 120 + totalChar do
		local name = GetMacroInfo(i)
		if name == macroName then return i end
	end
	return nil
end

local function FindFlyoutSpellBookSlot(flyoutID)
	if not (flyoutID and C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return nil end
	local numLines = C_SpellBook.GetNumSpellBookSkillLines() or 0
	for lineIdx = 1, numLines do
		local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo(lineIdx)
		if lineInfo and lineInfo.itemIndexOffset and lineInfo.numSpellBookItems then
			for slot = lineInfo.itemIndexOffset + 1, lineInfo.itemIndexOffset + lineInfo.numSpellBookItems do
				local itemInfo = C_SpellBook.GetSpellBookItemInfo(slot, Enum.SpellBookSpellBank.Player)
				if itemInfo and itemInfo.itemType == Enum.SpellBookItemType.Flyout and itemInfo.actionID == flyoutID then
					return slot
				end
			end
		end
	end
	return nil
end

local function PickupSavedEntry(entry)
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
		local idx = FindMacroIndexByName(entry.name) or entry.id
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
		if entry.id and C_MountJournal.GetNumDisplayedMounts then
			local num = C_MountJournal.GetNumDisplayedMounts() or 0
			for i = 1, num do
				if C_MountJournal.GetDisplayedMountID(i) == entry.id then
					C_MountJournal.Pickup(i)
					if GetCursorInfo() then return true end
					break
				end
			end
		end
		if entry.spellID then
			C_Spell.PickupSpell(entry.spellID)
			return GetCursorInfo() ~= nil
		end
		return false
	elseif entry.kind == "flyout" then
		local bookSlot = FindFlyoutSpellBookSlot(entry.id)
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

function ns.ApplyLayoutToPage(pageNum, layout)
	if InCombatLockdown() then
		return false, "in_combat", 0
	end
	if type(layout) ~= "table" then
		return false, "no_layout", 0
	end
	if GetCursorInfo() then
		return false, "cursor_busy", 0
	end

	local startSlot = ns.PageSlotRange(pageNum)
	local skipped = 0

	for i = 1, PAGE_SLOT_COUNT do
		local slot = startSlot + i - 1
		local desired = layout[i]
		local current = ns.InspectActionSlot(slot)
		if not EntriesEqual(current, desired) then
			if desired == nil then
				if C_ActionBar.HasAction(slot) then
					PickupAction(slot)
					ClearCursor()
				end
			else
				if PickupSavedEntry(desired) then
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
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	local pageNum = ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	if not pageNum then return nil end
	local snap = ns.SnapshotPage(pageNum)
	cfg.layouts[stanceId] = snap
	return snap
end

function ns.LoadBarStanceLayout(specIdx, barIndex, stanceId)
	if InCombatLockdown() then
		return false, "in_combat", 0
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
	if not sourceLayout and isActiveSpec then
		local srcPage = ns.ResolveTargetPage(specIdx, barIndex, fromStanceId)
		local srcAssigned = ns.GetAssignedPage(specIdx, barIndex, fromStanceId)
		local bar = ns.GetBarByIndex(barIndex)
		local oocBusy = bar and ns.IsBarOocOccupied and ns.IsBarOocOccupied(barIndex)
		local activeForm = GetShapeshiftForm and GetShapeshiftForm() or 0
		if srcPage and (type(srcAssigned) == "number" or fromStanceId == activeForm) and not (oocBusy and srcPage == bar.defaultPage and fromStanceId ~= activeForm) then
			sourceLayout = ns.SnapshotPage(srcPage)
		end
	end
	if not sourceLayout then
		return false, "no_source", 0
	end

	local copy = ns.DeepCopy(sourceLayout)
	cfg.layouts[toStanceId] = copy

	if isActiveSpec and not InCombatLockdown() then
		local dstAssigned = ns.GetAssignedPage(specIdx, barIndex, toStanceId)
		local activeForm = GetShapeshiftForm and GetShapeshiftForm() or 0
		local bar = ns.GetBarByIndex(barIndex)
		local oocBusy = bar and ns.IsBarOocOccupied and ns.IsBarOocOccupied(barIndex)
		if type(dstAssigned) == "number" and not (oocBusy and dstAssigned == bar.defaultPage) then
			return ns.ApplyLayoutToPage(dstAssigned, copy)
		elseif dstAssigned == "ooc" and activeForm == toStanceId and bar then
			return ns.ApplyLayoutToPage(bar.defaultPage, copy)
		end
	end
	return true, nil, 0
end

function ns.SaveAllCurrentBars(specIdx, stanceId)
	local profile = ns.GetSpecProfile(specIdx)
	local count = 0
	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled then
			ns.SaveBarStanceLayout(specIdx, bar.index, stanceId)
			count = count + 1
		end
	end
	return count
end

function ns.SaveAllCurrentBarsForActive()
	local specIdx = ns.GetEffectiveSpecIndex()
	local formId = GetShapeshiftForm and GetShapeshiftForm() or 0
	return ns.SaveAllCurrentBars(specIdx, formId)
end

function ns.ApplyAllSpecLayouts(specIdx)
	if InCombatLockdown() then return 0, 0, "in_combat" end
	if GetCursorInfo() then return 0, 0, "cursor_busy" end
	local profile = ns.GetSpecProfile(specIdx)
	local activeForm = GetShapeshiftForm and GetShapeshiftForm() or 0
	local applied, totalSkipped = 0, 0
	local writtenPages = {}

	-- Pass 1: Restore all combat-backed numeric pages deterministically first.
	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled and cfg.layouts then
			for stanceId, layout in pairs(cfg.layouts) do
				local assigned = ns.GetAssignedPage(specIdx, bar.index, stanceId)
				if type(assigned) == "number" and not writtenPages[assigned] then
					local ok, _, skipped = ns.ApplyLayoutToPage(assigned, layout)
					if ok then
						writtenPages[assigned] = true
						applied = applied + 1
						totalSkipped = totalSkipped + (skipped or 0)
					end
				end
			end
		end
	end

	-- Pass 2: Active "ooc" overflow stance supersedes bar.defaultPage deterministically.
	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled and cfg.layouts then
			local assigned = ns.GetAssignedPage(specIdx, bar.index, activeForm)
			local layout = cfg.layouts[activeForm]
			if assigned == "ooc" and layout then
				local ok, _, skipped = ns.ApplyLayoutToPage(bar.defaultPage, layout)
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

	return applied, totalSkipped, nil
end

function ns.ApplyActiveSpecLayouts()
	return ns.ApplyAllSpecLayouts(ns.GetEffectiveSpecIndex())
end

-- Direct slot editing from the visual 12-slot preview strip (out of combat only).
function ns.PlaceCursorInBarSlot(specIdx, barIndex, stanceId, slotOffset)
	if InCombatLockdown() then return false, "in_combat" end
	if not GetCursorInfo() then return false, "no_cursor" end
	local pageNum = ns.ResolveTargetPage(specIdx, barIndex, stanceId)
	if not pageNum then return false, "no_page" end

	local startSlot = ns.PageSlotRange(pageNum)
	local slot = startSlot + slotOffset - 1
	-- Do NOT call ClearCursor() here: dropping onto an occupied slot moves the displaced action
	-- onto the cursor so the player can swap/rearrange skills cleanly (matches ActionButton.lua).
	PlaceAction(slot)

	-- Also keep the saved snapshot in sync if one already exists for this bar+stance.
	local cfg = ns.EnsureBarConfig(specIdx, barIndex)
	if cfg.layouts[stanceId] then
		cfg.layouts[stanceId][slotOffset] = ns.InspectActionSlot(slot)
	end
	return true
end

function ns.ClearBarSlot(specIdx, barIndex, stanceId, slotOffset)
	if InCombatLockdown() then return false, "in_combat" end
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
end
