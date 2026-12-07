-- daves_stancebars / Catalog.lua
-- Pure domain metadata and side-effect-free live WoW queries for Blizzard Action Bars 2-8,
-- server action pages, character stances/forms, Dual Spec groups, and action slot inspection.

local _, ns = ...

local DEFAULT_STANCE_ICON = "Interface\\Icons\\Ability_DualWield"
local PAGE_SLOT_COUNT = 12

-- Blizzard Action Bars 2 through 8 (Action Bar 1 already swaps natively via Blizzard bonus bars).
ns.BARS = {
	{
		index = 2,
		key = "bar2",
		name = "Action Bar 2",
		shortName = "Bar 2",
		desc = "Bottom Left",
		frameName = "MultiBarBottomLeft",
		buttonPrefix = "MultiBarBottomLeftButton",
		defaultPage = 6,
		proxyVar = "PROXY_SHOW_ACTIONBAR_2",
	},
	{
		index = 3,
		key = "bar3",
		name = "Action Bar 3",
		shortName = "Bar 3",
		desc = "Bottom Right",
		frameName = "MultiBarBottomRight",
		buttonPrefix = "MultiBarBottomRightButton",
		defaultPage = 5,
		proxyVar = "PROXY_SHOW_ACTIONBAR_3",
	},
	{
		index = 4,
		key = "bar4",
		name = "Action Bar 4",
		shortName = "Bar 4",
		desc = "Right Bar 1",
		frameName = "MultiBarRight",
		buttonPrefix = "MultiBarRightButton",
		defaultPage = 3,
		proxyVar = "PROXY_SHOW_ACTIONBAR_4",
	},
	{
		index = 5,
		key = "bar5",
		name = "Action Bar 5",
		shortName = "Bar 5",
		desc = "Right Bar 2",
		frameName = "MultiBarLeft",
		buttonPrefix = "MultiBarLeftButton",
		defaultPage = 4,
		proxyVar = "PROXY_SHOW_ACTIONBAR_5",
	},
	{
		index = 6,
		key = "bar6",
		name = "Action Bar 6",
		shortName = "Bar 6",
		desc = "Extra Bar 1",
		frameName = "MultiBar5",
		buttonPrefix = "MultiBar5Button",
		defaultPage = 13,
		proxyVar = "PROXY_SHOW_ACTIONBAR_6",
	},
	{
		index = 7,
		key = "bar7",
		name = "Action Bar 7",
		shortName = "Bar 7",
		desc = "Extra Bar 2",
		frameName = "MultiBar6",
		buttonPrefix = "MultiBar6Button",
		defaultPage = 14,
		proxyVar = "PROXY_SHOW_ACTIONBAR_7",
	},
	{
		index = 8,
		key = "bar8",
		name = "Action Bar 8",
		shortName = "Bar 8",
		desc = "Extra Bar 3",
		frameName = "MultiBar7",
		buttonPrefix = "MultiBar7Button",
		defaultPage = 15,
		proxyVar = "PROXY_SHOW_ACTIONBAR_8",
	},
}

-- Persistent server-backed action pages usable as instant mid-combat backing storage.
ns.PAGES = {
	{ page = 6, label = "Bar 2 Slots (Page 6)", shortLabel = "Bar 2 (P6)", barIndex = 2 },
	{ page = 5, label = "Bar 3 Slots (Page 5)", shortLabel = "Bar 3 (P5)", barIndex = 3 },
	{ page = 3, label = "Bar 4 Slots (Page 3)", shortLabel = "Bar 4 (P3)", barIndex = 4 },
	{ page = 4, label = "Bar 5 Slots (Page 4)", shortLabel = "Bar 5 (P4)", barIndex = 5 },
	{ page = 13, label = "Bar 6 Slots (Page 13)", shortLabel = "Bar 6 (P13)", barIndex = 6 },
	{ page = 14, label = "Bar 7 Slots (Page 14)", shortLabel = "Bar 7 (P14)", barIndex = 7 },
	{ page = 15, label = "Bar 8 Slots (Page 15)", shortLabel = "Bar 8 (P15)", barIndex = 8 },
	{ page = 2, label = "Extra Page 2 (Hidden Bar 1 P2)", shortLabel = "Extra P2", barIndex = nil },
}

local BARS_BY_INDEX = {}
local BARS_BY_KEY = {}
local PAGES_BY_NUM = {}

for _, b in ipairs(ns.BARS) do
	BARS_BY_INDEX[b.index] = b
	BARS_BY_KEY[b.key] = b
end
for _, p in ipairs(ns.PAGES) do
	PAGES_BY_NUM[p.page] = p
end

function ns.GetBarByIndex(index)
	return BARS_BY_INDEX[index]
end

function ns.GetBarByKey(key)
	return BARS_BY_KEY[key]
end

function ns.GetPageInfo(pageNum)
	return PAGES_BY_NUM[pageNum]
end

function ns.PageSlotRange(pageNum)
	local startSlot = ((pageNum - 1) * PAGE_SLOT_COUNT) + 1
	return startSlot, startSlot + PAGE_SLOT_COUNT - 1
end

function ns.IsBlizzardBarShown(barIndex)
	local bar = BARS_BY_INDEX[barIndex]
	if not bar then return false end
	if Settings and Settings.GetValue then
		local val = Settings.GetValue(bar.proxyVar)
		if val ~= nil then
			return val == true
		end
	end
	local frame = _G[bar.frameName]
	return frame and frame:IsShown() or false
end

---------------------------------------------------------------------------
-- Dual Spec queries (WoW: Forever Camelot API)
---------------------------------------------------------------------------
function ns.GetActiveSpecGroup()
	if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
		local g = C_SpecializationInfo.GetActiveSpecGroup()
		if g == 1 or g == 2 then return g end
	end
	return 1
end

function ns.GetNumSpecGroups()
	if GetNumSpecGroups then
		local n = GetNumSpecGroups()
		if n and n >= 1 then return n end
	end
	return 1
end

function ns.IsDualSpecUnlocked()
	return ns.GetNumSpecGroups() > 1
end

function ns.GetEffectiveSpecIndex()
	if ns.db and not ns.db.perSpec then
		return 1
	end
	return ns.GetActiveSpecGroup()
end

function ns.GetSpecLabel(specIdx)
	if specIdx == 1 then
		return (DUAL_SPEC_PRIMARY and DUAL_SPEC_PRIMARY ~= "") and DUAL_SPEC_PRIMARY or "Primary Spec"
	elseif specIdx == 2 then
		return (DUAL_SPEC_SECONDARY and DUAL_SPEC_SECONDARY ~= "") and DUAL_SPEC_SECONDARY or "Secondary Spec"
	end
	return "Spec " .. tostring(specIdx or 1)
end

---------------------------------------------------------------------------
-- Character Stances / Forms discovery (works across all classes)
---------------------------------------------------------------------------
local DEFAULT_FORM_NAMES = {
	DRUID = "Caster / Humanoid",
	ROGUE = "Normal (Unstealthed)",
	PRIEST = "Normal",
	PALADIN = "No Aura",
	WARRIOR = "No Stance",
}

local function GetPlayerClassFile()
	local _, classFile = UnitClass("player")
	if classFile and not issecretvalue(classFile) then
		return classFile
	end
	return nil
end

function ns.GetCharacterStances()
	local numForms = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
	local activeForm = GetShapeshiftForm and GetShapeshiftForm() or 0
	local classFile = GetPlayerClassFile()
	local out = {}

	local formZeroName = (classFile and DEFAULT_FORM_NAMES[classFile]) or "Default / No Stance"
	local formZero = {
		id = 0,
		name = formZeroName,
		icon = DEFAULT_STANCE_ICON,
		spellID = nil,
		isActive = (activeForm == 0),
	}

	if numForms == 0 then
		formZero.name = "Default (No Stances)"
		formZero.isActive = true
		out[1] = formZero
		return out
	end

	-- Warriors always occupy Battle/Defensive/Berserker once learned; omit Form 0 unless active.
	local includeZeroFirst = (classFile ~= "WARRIOR" and classFile ~= "PALADIN")
	local includeZeroLast = (classFile == "PALADIN") or (classFile == "WARRIOR" and activeForm == 0)

	if includeZeroFirst then
		out[#out + 1] = formZero
	end

	for i = 1, numForms do
		local icon, isActive, _, spellID = GetShapeshiftFormInfo(i)
		local spellName = nil
		if spellID and not issecretvalue(spellID) then
			spellName = C_Spell.GetSpellName(spellID)
		end
		if not spellName or issecretvalue(spellName) or spellName == "" then
			spellName = "Stance " .. i
		end
		out[#out + 1] = {
			id = i,
			name = spellName,
			icon = (icon and not issecretvalue(icon)) and icon or DEFAULT_STANCE_ICON,
			spellID = (spellID and not issecretvalue(spellID)) and spellID or nil,
			isActive = (isActive == true) or (activeForm == i),
		}
	end

	if includeZeroLast then
		out[#out + 1] = formZero
	end

	return out
end

function ns.GetStanceName(stanceId)
	local stances = ns.GetCharacterStances()
	for i = 1, #stances do
		if stances[i].id == stanceId then
			return stances[i].name
		end
	end
	if stanceId == 0 then
		return "Default / No Stance"
	end
	return "Stance " .. tostring(stanceId)
end

---------------------------------------------------------------------------
-- Pure Action Slot Inspection (zero mutations)
---------------------------------------------------------------------------
function ns.InspectActionSlot(slot)
	if not slot or slot < 1 then return nil end
	if not C_ActionBar.HasAction(slot) then return nil end

	local kind, id, subType = GetActionInfo(slot)
	if not kind or issecretvalue(kind) then return nil end

	local tex = C_ActionBar.GetActionTexture(slot)
	if issecretvalue(tex) then tex = nil end

	local entry = {
		kind = kind,
		icon = tex,
	}

	if kind == "spell" then
		if not id or issecretvalue(id) then return nil end
		entry.id = id
		local sName = C_Spell.GetSpellName(id)
		entry.name = (sName and not issecretvalue(sName)) and sName or ("Spell #" .. tostring(id))
	elseif kind == "macro" then
		-- On WoW: Forever (12.x), GetActionInfo returns (macro, spellOrItemID, "spell"|"item")
		-- for macros resolving to a spell/item, NOT a macro index. Read C_ActionBar.GetActionText first.
		local label = C_ActionBar.GetActionText(slot)
		if issecretvalue(label) then label = nil end
		local safeSubType = (subType and not issecretvalue(subType)) and subType or ""
		local isRawMacroIndex = (safeSubType == "") and id and not issecretvalue(id) and type(id) == "number" and id >= 1 and id <= 150
		local mName, mIcon
		if isRawMacroIndex then
			mName, mIcon = GetMacroInfo(id)
		end
		entry.name = (label and label ~= "") and label or mName or ""
		if not entry.icon and mIcon then entry.icon = mIcon end
		if entry.name == "" and isRawMacroIndex then
			entry.id = id
		end
	elseif kind == "item" then
		if not id or issecretvalue(id) then return nil end
		entry.id = id
		local iName = C_Item.GetItemNameByID(id)
		entry.name = (iName and not issecretvalue(iName)) and iName or ("Item #" .. tostring(id))
		if not entry.icon then
			local iIcon = C_Item.GetItemIconByID(id)
			if iIcon and not issecretvalue(iIcon) then entry.icon = iIcon end
		end
	elseif kind == "equipmentset" then
		if not id or issecretvalue(id) then return nil end
		entry.name = tostring(id)
	elseif kind == "summonmount" then
		if not id or issecretvalue(id) then return nil end
		entry.id = id
		if id == 268435455 then
			entry.name = "Random Favorite Mount"
		else
			local mName, spellID, mIcon = C_MountJournal.GetMountInfoByID(id)
			entry.name = (mName and not issecretvalue(mName)) and mName or ("Mount #" .. tostring(id))
			if spellID and not issecretvalue(spellID) then entry.spellID = spellID end
			if not entry.icon and mIcon and not issecretvalue(mIcon) then entry.icon = mIcon end
		end
	elseif kind == "flyout" then
		if not id or issecretvalue(id) then return nil end
		entry.id = id
		local info = C_Flyout.GetFlyoutInfo(id)
		local fName = (type(info) == "table" and not issecretvalue(info.name)) and info.name or nil
		entry.name = (fName and fName ~= "") and fName or ("Flyout #" .. tostring(id))
	elseif kind == "companion" then
		if not id or issecretvalue(id) then return nil end
		entry.id = id
		entry.subType = (subType and not issecretvalue(subType)) and subType or "MOUNT"
		entry.name = "Companion #" .. tostring(id)
	elseif kind == "summonpet" then
		if not id or issecretvalue(id) then return nil end
		entry.id = id
		entry.name = "Battle Pet"
	else
		if id and not issecretvalue(id) then entry.id = id end
		entry.name = tostring(kind)
	end

	return entry
end

-- Helper to detect page collisions across all enabled bars in a spec profile.
function ns.BuildPageUsageMap(profile)
	local usage = {}
	if not (profile and profile.bars) then return usage end
	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled and cfg.pages then
			for stanceId, pageVal in pairs(cfg.pages) do
				if type(pageVal) == "number" then
					local list = usage[pageVal]
					if not list then
						list = {}
						usage[pageVal] = list
					end
					list[#list + 1] = { barIndex = bar.index, stanceId = stanceId }
				end
			end
		end
	end
	return usage
end
