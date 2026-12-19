-- daves_stancebars / Catalog.lua
-- Pure domain metadata and side-effect-free live WoW queries for Blizzard Action Bars 2-8,
-- server action pages, cached character stances/forms, Dual Spec groups, and slot inspection.

local _, ns = ...

local DEFAULT_STANCE_ICON = "Interface\\Icons\\Ability_DualWield"
local PAGE_SLOT_COUNT = 12
local RANDOM_MOUNT_ID = 268435455

ns.PAGE_SLOT_COUNT = PAGE_SLOT_COUNT
ns.RANDOM_MOUNT_ID = RANDOM_MOUNT_ID

-- Blizzard Action Bars 2 through 8 (Action Bar 1 already swaps natively via Blizzard bonus bars).
ns.BARS = {
	{
		index = 2,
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
	{ page = 6, shortLabel = "Bar 2 (P6)", barIndex = 2 },
	{ page = 5, shortLabel = "Bar 3 (P5)", barIndex = 3 },
	{ page = 3, shortLabel = "Bar 4 (P3)", barIndex = 4 },
	{ page = 4, shortLabel = "Bar 5 (P4)", barIndex = 5 },
	{ page = 13, shortLabel = "Bar 6 (P13)", barIndex = 6 },
	{ page = 14, shortLabel = "Bar 7 (P14)", barIndex = 7 },
	{ page = 15, shortLabel = "Bar 8 (P15)", barIndex = 8 },
	{ page = 2, shortLabel = "Extra P2", barIndex = nil },
}

local BARS_BY_INDEX = {}
for i = 1, #ns.BARS do
	local bar = ns.BARS[i]
	BARS_BY_INDEX[bar.index] = bar
end

function ns.GetBarByIndex(index)
	return BARS_BY_INDEX[index]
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
-- Character Stances / Forms discovery with O(1) cached name lookups
---------------------------------------------------------------------------
local DEFAULT_FORM_NAMES = {
	DRUID = "Caster / Humanoid",
	ROGUE = "Normal (Unstealthed)",
	PRIEST = "Normal",
	PALADIN = "No Aura",
	WARRIOR = "No Stance",
}

local cache = {
	classFile = nil,
	stances = nil,
	namesById = {},
	stanceSig = "",
	warriorHadZero = false,
}

local function GetPlayerClassFile()
	if cache.classFile then return cache.classFile end
	local _, classFile = UnitClass("player")
	if classFile and not issecretvalue(classFile) then
		cache.classFile = classFile
		return classFile
	end
	return nil
end

function ns.GetNumStances()
	return GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
end

function ns.GetActiveStance()
	return GetShapeshiftForm and GetShapeshiftForm() or 0
end

function ns.InvalidateStanceCache()
	cache.stances = nil
	cache.stanceSig = ""
	table.wipe(cache.namesById)
end

local function RebuildStanceCache()
	local numForms = ns.GetNumStances()
	local activeForm = ns.GetActiveStance()
	local classFile = GetPlayerClassFile()
	local out = {}
	local namesById = cache.namesById
	table.wipe(namesById)

	local formZeroName = (classFile and DEFAULT_FORM_NAMES[classFile]) or "Default / No Stance"
	local formZero = {
		id = 0,
		name = formZeroName,
		icon = DEFAULT_STANCE_ICON,
		spellID = nil,
	}

	if numForms == 0 then
		formZero.name = "Default (No Stances)"
		out[1] = formZero
		namesById[0] = formZero.name
		cache.stances = out
		cache.stanceSig = "0:" .. formZero.name
		cache.warriorHadZero = (classFile == "WARRIOR")
		return out
	end

	-- Warriors always occupy Battle/Defensive/Berserker once learned; omit Form 0 unless active.
	local includeZeroFirst = (classFile ~= "WARRIOR" and classFile ~= "PALADIN")
	local includeZeroLast = (classFile == "PALADIN") or (classFile == "WARRIOR" and activeForm == 0)
	cache.warriorHadZero = (classFile == "WARRIOR" and activeForm == 0)

	if includeZeroFirst then
		out[#out + 1] = formZero
		namesById[0] = formZero.name
	end

	local sigParts = {}
	for i = 1, numForms do
		local icon, _, _, spellID = GetShapeshiftFormInfo(i)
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
		}
		namesById[i] = spellName
		sigParts[#sigParts + 1] = i .. ":" .. spellName
	end

	if includeZeroLast then
		out[#out + 1] = formZero
		namesById[0] = formZero.name
	end

	cache.stances = out
	cache.stanceSig = tostring(#out) .. "|" .. table.concat(sigParts, "|")
	return out
end

function ns.GetCharacterStances()
	-- Re-evaluate if a Warrior gained/left form 0 (e.g. just learned Battle Stance).
	if cache.stances and cache.classFile == "WARRIOR" then
		local isZeroNow = (ns.GetActiveStance() == 0)
		if isZeroNow ~= cache.warriorHadZero then
			cache.stances = nil
		end
	end
	if not cache.stances then
		RebuildStanceCache()
	end
	return cache.stances, cache.stanceSig
end

function ns.GetStanceName(stanceId)
	if not cache.stances then
		RebuildStanceCache()
	end
	local cached = cache.namesById[stanceId]
	if cached then return cached end
	if stanceId == 0 then
		local classFile = GetPlayerClassFile()
		return (classFile and DEFAULT_FORM_NAMES[classFile]) or "Default / No Stance"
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
		if id == RANDOM_MOUNT_ID then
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
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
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
