-- daves_map / GatherDrops.lua
-- Single state owner & pure catalog/search/tooltip builder for the `Gathering` (`gather`)
-- sidebar tab: skill pills (`Mining`, `Herbalism`, `Skinning`, `Fishing`) + material selector
-- dropdown (`All <Skill>` or any individual material) with the zones that have each material
-- shown directly underneath as a collapsible sub-category, plus live top-bar search across
-- materials and zones.

local _, ns = ...

local ui = ns.PanelUI

local GATHER_SPECS = {
	m = { spell = 2575, fallback = 136248, label = "Ore",   skill = "Mining",    allLabel = "All Mining Ores",         menuTitle = "Mining (Ore)",               color = "ffe6b36a", order = 1, w = 56, tags = "mining ore vein deposit mineral" },
	h = { spell = 2366, fallback = 136246, label = "Herbs", skill = "Herbalism", allLabel = "All Herbalism Herbs",     menuTitle = "Herbalism (Herbs)",          color = "ff78d97c", order = 2, w = 72, tags = "herbalism herb herbs flower plant" },
	s = { spell = 8613, fallback = 134366, label = "Skin",  skill = "Skinning",  allLabel = "All Skinning Materials",  menuTitle = "Skinning (Leather & Scales)", color = "ffd99b66", order = 3, w = 62, tags = "skinning skin leather scale hide" },
	f = { spell = 7620, fallback = 136245, label = "Fish",  skill = "Fishing",   allLabel = "All Fishing Catches",     menuTitle = "Fishing (Fish)",             color = "ff70c4f0", order = 4, w = 58, tags = "fishing fish pool catch" },
}
local GATHER_KEYS = { "m", "h", "s", "f" }

ns.GATHER_SKILL_DEFS = {
	{ key = "m", label = "Mining",    w = 56, tip = "Browse Mining ores and veins, pick a type, and list its zones." },
	{ key = "h", label = "Herbalism", w = 72, tip = "Browse Herbalism herbs, pick a type, and list its zones." },
	{ key = "s", label = "Skinning",  w = 62, tip = "Browse Skinning leathers and scales, pick a type, and list its zones." },
	{ key = "f", label = "Fishing",   w = 58, tip = "Browse Fishing catches and pools, pick a type, and list its zones." },
}

local LEATHER_TIERS = {
	Ruined = true,
	Light = true,
	Medium = true,
	Heavy = true,
	Thick = true,
	Rugged = true,
}

local MATERIAL_TIER_ORDER = {
	-- Mining
	["Copper"] = 1, ["Tin"] = 2, ["Silver"] = 3, ["Iron"] = 4, ["Gold"] = 5,
	["Mithril"] = 6, ["Truesilver"] = 7, ["Dark Iron"] = 8, ["Small Thorium"] = 9,
	["Rich Thorium"] = 10, ["Heavy Thorium"] = 11,
	-- Herbalism
	["Peacebloom"] = 1, ["Silverleaf"] = 2, ["Earthroot"] = 3, ["Mageroyal"] = 4,
	["Briarthorn"] = 5, ["Stranglekelp"] = 6, ["Bruiseweed"] = 7, ["Wild Steelbloom"] = 8,
	["Grave Moss"] = 9, ["Kingsblood"] = 10, ["Liferoot"] = 11, ["Fadeleaf"] = 12,
	["Goldthorn"] = 13, ["Khadgar's Whisker"] = 14, ["Wintersbite"] = 15, ["Firebloom"] = 16,
	["Purple Lotus"] = 17, ["Arthas' Tears"] = 18, ["Sungrass"] = 19, ["Blindweed"] = 20,
	["Ghost Mushroom"] = 21, ["Gromsblood"] = 22, ["Golden Sansam"] = 23, ["Dreamfoil"] = 24,
	["Mountain Silversage"] = 25, ["Plaguebloom"] = 26, ["Icecap"] = 27, ["Black Lotus"] = 28,
	["Demonsage"] = 29, ["Marefoil"] = 30,
	-- Skinning
	["Ruined Leather"] = 1, ["Light Leather"] = 2, ["Medium Leather"] = 3,
	["Heavy Leather"] = 4, ["Thick Leather"] = 5, ["Rugged Leather"] = 6,
	["Green Dragonscale"] = 7, ["Chimera Leather"] = 8, ["Black Dragonscale"] = 9,
	["Blue Dragonscale"] = 10, ["Devilsaur Leather"] = 11, ["Frostsaber Leather"] = 12,
	-- Fishing
	["Brilliant Smallfish"] = 1, ["Slitherskin Mackerel"] = 2, ["Longjaw Mud Snapper"] = 3,
	["Deviate Fish"] = 4, ["Loch Frenzy"] = 5, ["Rainbow Fin Albacore"] = 6,
	["Oily Blackmouth"] = 7, ["Sagefish"] = 8, ["Bristle Whisker Catfish"] = 9,
	["Firefin Snapper"] = 10, ["Mithril Head Trout"] = 11, ["Greater Sagefish"] = 12,
	["Spotted Yellowtail"] = 13, ["Stonescale Eel"] = 14, ["Nightfin Snapper"] = 15,
	["Sunscale Salmon"] = 16, ["Whitescale Salmon"] = 17, ["Glossy Mightfish"] = 18,
	["Winter Squid"] = 19, ["Elemental Water"] = 20,
}

-- Classic / WoW: Forever harvest skill requirements:
--   Mining / Herbalism = exact node skill required;
--   Skinning = minimum skill for lowest-level mobs yielding that tier;
--   Fishing = primary zone bracket effective skill required.
local MATERIAL_REQ_SKILL = {
	-- Mining
	["Copper"] = 1, ["Tin"] = 65, ["Silver"] = 75, ["Iron"] = 125, ["Gold"] = 155,
	["Mithril"] = 175, ["Truesilver"] = 230, ["Dark Iron"] = 230,
	["Small Thorium"] = 245, ["Rich Thorium"] = 275, ["Heavy Thorium"] = 300,
	-- Herbalism
	["Peacebloom"] = 1, ["Silverleaf"] = 1, ["Earthroot"] = 15, ["Mageroyal"] = 50,
	["Briarthorn"] = 70, ["Stranglekelp"] = 85, ["Bruiseweed"] = 100,
	["Wild Steelbloom"] = 115, ["Grave Moss"] = 120, ["Kingsblood"] = 125,
	["Liferoot"] = 150, ["Fadeleaf"] = 160, ["Goldthorn"] = 170,
	["Khadgar's Whisker"] = 185, ["Wintersbite"] = 195, ["Firebloom"] = 205,
	["Purple Lotus"] = 210, ["Arthas' Tears"] = 220, ["Sungrass"] = 230,
	["Blindweed"] = 235, ["Ghost Mushroom"] = 245, ["Gromsblood"] = 250,
	["Golden Sansam"] = 260, ["Dreamfoil"] = 270, ["Mountain Silversage"] = 280,
	["Plaguebloom"] = 285, ["Icecap"] = 290, ["Black Lotus"] = 300,
	["Demonsage"] = 300, ["Marefoil"] = 300,
	-- Skinning
	["Ruined Leather"] = 1, ["Light Leather"] = 1, ["Medium Leather"] = 50,
	["Heavy Leather"] = 125, ["Thick Leather"] = 175, ["Rugged Leather"] = 225,
	["Green Dragonscale"] = 205, ["Chimera Leather"] = 245, ["Black Dragonscale"] = 250,
	["Blue Dragonscale"] = 250, ["Devilsaur Leather"] = 270, ["Frostsaber Leather"] = 275,
	-- Fishing
	["Brilliant Smallfish"] = 1, ["Slitherskin Mackerel"] = 1, ["Longjaw Mud Snapper"] = 1,
	["Deviate Fish"] = 1, ["Loch Frenzy"] = 1, ["Rainbow Fin Albacore"] = 1,
	["Oily Blackmouth"] = 55, ["Sagefish"] = 55, ["Bristle Whisker Catfish"] = 55,
	["Firefin Snapper"] = 55, ["Mithril Head Trout"] = 130, ["Greater Sagefish"] = 130,
	["Spotted Yellowtail"] = 130, ["Stonescale Eel"] = 205, ["Nightfin Snapper"] = 205,
	["Sunscale Salmon"] = 205, ["Whitescale Salmon"] = 205, ["Glossy Mightfish"] = 205,
	["Winter Squid"] = 205, ["Elemental Water"] = 330,
}

local state = {
	catalogBuilt = false,
	gatherList = {},
	gatherByKey = {},
	gatherGroups = {},
	gatherGroupByKey = {},
	mapNameCache = {},
	spellIconCache = {},
	gatherSkill = "m",      -- "m" | "h" | "s" | "f"
	selectedMaterial = nil, -- nil = "__all__" | entryKey ("g:m:Mithril", etc.)
	hydratedMaterial = false,
	gatherQuery = "",
	gatherMatchCount = 0,
	expanded = {},
}

---------------------------------------------------------------------------
-- Pure Helpers & Lazy Catalog Builder (Zero C++ Item Preloads)
---------------------------------------------------------------------------
local function MapDisplayName(mapID)
	if type(mapID) ~= "number" or mapID <= 0 then return nil end
	local cached = state.mapNameCache[mapID]
	if cached ~= nil then return cached ~= false and cached or nil end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	local nm = info and info.name
	if type(nm) == "string" and not issecretvalue(nm) and nm ~= "" then
		state.mapNameCache[mapID] = nm
		return nm
	end
	state.mapNameCache[mapID] = false
	return nil
end

local function GatherSpellIcon(key)
	local cached = state.spellIconCache[key]
	if cached then return cached end
	local spec = GATHER_SPECS[key]
	local tex = nil
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, t = pcall(C_Spell.GetSpellTexture, spec.spell)
		if ok and t and not issecretvalue(t) then tex = t end
	end
	tex = tex or spec.fallback
	state.spellIconCache[key] = tex
	return tex
end

local function ZoneBracket(mapID)
	local D = ns.DATA
	local zl = D and D.zones and D.zones[mapID]
	if zl then return zl[1] or 0, zl[2] or zl[1] or 0 end
	return 0, 0
end

local function MakeZoneObjects(mapIDs)
	local seen, out = {}, {}
	for _, mapID in ipairs(mapIDs) do
		if type(mapID) == "number" and mapID > 0 and not seen[mapID] then
			local nm = MapDisplayName(mapID)
			if nm then
				seen[mapID] = true
				local lo, hi = ZoneBracket(mapID)
				out[#out + 1] = {
					mapID = mapID,
					name = nm,
					nameLow = nm:lower(),
					lo = lo,
					hi = hi,
				}
			end
		end
	end
	table.sort(out, function(a, b)
		local la = a.lo > 0 and a.lo or 99
		local lb = b.lo > 0 and b.lo or 99
		if la ~= lb then return la < lb end
		if a.hi ~= b.hi then return a.hi < b.hi end
		return a.name < b.name
	end)
	return out
end

local function SplitGatherMaterials(key, raw)
	local out = {}
	if type(raw) ~= "string" or raw == "" then return out end
	for tok in raw:gmatch("[^,]+") do
		local nm = tok:match("^%s*(.-)%s*$")
		if nm and nm ~= "" then
			if key == "s" and LEATHER_TIERS[nm] then
				nm = nm .. " Leather"
			end
			out[#out + 1] = nm
		end
	end
	return out
end

local function BuildCatalog()
	if state.catalogBuilt then return end
	local D = ns.DATA
	if not D then return end
	state.catalogBuilt = true
	wipe(state.gatherList)
	wipe(state.gatherByKey)
	wipe(state.gatherGroups)
	wipe(state.gatherGroupByKey)

	-- Invert D.gather[uiMapID] into per-material entries with all zone locations
	local byMat = {}
	local matOrder = {}
	if D.gather then
		for mapID, rec in pairs(D.gather) do
			if type(mapID) == "number" and type(rec) == "table" then
				for _, gk in ipairs(GATHER_KEYS) do
					local raw = rec[gk]
					if type(raw) == "string" and raw ~= "" then
						for _, matName in ipairs(SplitGatherMaterials(gk, raw)) do
							local mk = gk .. ":" .. matName
							local slot = byMat[mk]
							if not slot then
								slot = { key = gk, name = matName, maps = {} }
								byMat[mk] = slot
								matOrder[#matOrder + 1] = slot
							end
							slot.maps[#slot.maps + 1] = mapID
						end
					end
				end
			end
		end
	end

	for _, slot in ipairs(matOrder) do
		local spec = GATHER_SPECS[slot.key]
		local zones = MakeZoneObjects(slot.maps)
		if #zones > 0 then
			local reqSkill = MATERIAL_REQ_SKILL[slot.name]
			local reqStr = reqSkill and tostring(reqSkill) or ""
			local zNames = {}
			for _, z in ipairs(zones) do zNames[#zNames + 1] = z.name end
			local hay = (slot.name .. " " .. reqStr .. " " .. spec.label .. " " .. spec.skill .. " " .. spec.tags .. " " .. table.concat(zNames, " ")):lower()
			local entry = {
				entryKey = "g:" .. slot.key .. ":" .. slot.name,
				kind = "gather",
				subKind = slot.key,
				name = slot.name,
				nameLow = slot.name:lower(),
				reqSkill = reqSkill,
				catLabel = spec.label,
				skillLabel = spec.skill,
				color = spec.color,
				icon = GatherSpellIcon(slot.key),
				skillOrder = spec.order,
				tier = MATERIAL_TIER_ORDER[slot.name] or 99,
				zones = zones,
				haystack = hay,
			}
			state.gatherList[#state.gatherList + 1] = entry
			state.gatherByKey[entry.entryKey] = entry
		end
	end
	table.sort(state.gatherList, function(a, b)
		if a.skillOrder ~= b.skillOrder then return a.skillOrder < b.skillOrder end
		if a.tier ~= b.tier then return a.tier < b.tier end
		return a.name < b.name
	end)

	local grpByKey = {}
	for _, gk in ipairs(GATHER_KEYS) do
		local spec = GATHER_SPECS[gk]
		local g = {
			key = gk,
			title = spec.menuTitle,
			skill = spec.skill,
			color = spec.color,
			items = {},
		}
		grpByKey[gk] = g
		state.gatherGroupByKey[gk] = g
		state.gatherGroups[#state.gatherGroups + 1] = g
	end
	for _, entry in ipairs(state.gatherList) do
		local g = grpByKey[entry.subKind]
		if g then g.items[#g.items + 1] = entry end
	end
end

local function HydrateSelectedMaterial()
	BuildCatalog()
	if state.hydratedMaterial or not state.catalogBuilt or not ns.db then return end
	state.hydratedMaterial = true
	local savedSkill = ns.db and ns.db.gatherSkill
	if type(savedSkill) == "string" and GATHER_SPECS[savedSkill] then
		state.gatherSkill = savedSkill
	else
		state.gatherSkill = "m"
	end
	local saved = ns.db and ns.db.selectedMaterial
	if type(saved) == "string" and state.gatherByKey[saved] then
		state.selectedMaterial = saved
		state.gatherSkill = state.gatherByKey[saved].subKind or state.gatherSkill
	else
		state.selectedMaterial = nil
	end
end

---------------------------------------------------------------------------
-- State Accessors & Controllers (Gathering)
---------------------------------------------------------------------------
function ns.GatherSkill()
	HydrateSelectedMaterial()
	return state.gatherSkill or "m"
end

function ns.SetGatherSkill(skillKey, silent, skipRefresh, forceReset)
	HydrateSelectedMaterial()
	if not GATHER_SPECS[skillKey] then skillKey = "m" end
	local changed = state.gatherSkill ~= skillKey
	local hadMat = state.selectedMaterial ~= nil
	if not changed and not hadMat and not forceReset then return false end
	state.gatherSkill = skillKey
	state.selectedMaterial = nil
	if ns.db then
		ns.db.gatherSkill = skillKey
		ns.db.selectedMaterial = nil
	end
	if not silent and ns.Sound then
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	if not skipRefresh then
		ui.scrollPx = 0
		if ui.scrollByKey then
			ui.scrollByKey["gather:skill:" .. skillKey] = 0
		end
		if ns.db and ns.db.farmClusters and ns.Refresh then
			ns.Refresh()
		elseif ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
	end
	return true
end

function ns.GatherMaterialGroups()
	BuildCatalog()
	return state.gatherGroups
end

function ns.GatherSkillMaterials(skillKey)
	HydrateSelectedMaterial()
	local sk = (skillKey and GATHER_SPECS[skillKey]) and skillKey or (state.gatherSkill or "m")
	local grp = state.gatherGroupByKey[sk]
	return grp and grp.items or {}, GATHER_SPECS[sk]
end

function ns.GatherSkillTag(entry)
	if not (entry and entry.reqSkill) then return nil end
	local req = entry.reqSkill
	local ranks = ns.PlayerGatherSkillRanks and ns.PlayerGatherSkillRanks() or nil
	local myRank = ranks and ranks[entry.subKind] or nil
	local hex
	if type(myRank) == "number" then
		hex = (myRank >= req) and "ff6ee676" or "ffff6666"
	else
		hex = "ffb8bec8"
	end
	return ("|c%s(%d)|r"):format(hex, req), myRank
end

function ns.FormatGatherMaterialLabel(entry, colored)
	if not entry then return "" end
	local nm = entry.name or ""
	if not colored then
		if entry.reqSkill then
			return ("%s (%d)"):format(nm, entry.reqSkill)
		end
		return nm
	end
	local namePart = ("|c%s%s|r"):format(entry.color or "ffe6b36a", nm)
	local tag = ns.GatherSkillTag(entry)
	if tag then
		return namePart .. " " .. tag
	end
	return namePart
end

function ns.GatherSelectState()
	HydrateSelectedMaterial()
	local sk = state.gatherSkill or "m"
	local spec = GATHER_SPECS[sk] or GATHER_SPECS.m
	local selKey = state.selectedMaterial
	local entry = selKey and state.gatherByKey[selKey] or nil
	if entry and entry.subKind == sk then
		local nz = #entry.zones
		local lbl
		if entry.reqSkill then
			lbl = ("%s (%d) - %d %s"):format(
				entry.name or "",
				entry.reqSkill,
				nz,
				nz == 1 and "zone" or "zones"
			)
		else
			lbl = ("%s (%d %s)"):format(
				entry.name or "",
				nz,
				nz == 1 and "zone" or "zones"
			)
		end
		return selKey, lbl, entry, spec
	end
	return "__all__", spec.allLabel or "All Materials", nil, spec
end

function ns.SelectedGatherMaterial()
	HydrateSelectedMaterial()
	return state.selectedMaterial
end

function ns.SelectGatherMaterial(val, silent, skipRefresh, forceReset)
	HydrateSelectedMaterial()
	local target = (val and val ~= "__all__" and state.gatherByKey[val]) and val or nil
	if state.selectedMaterial == target and not forceReset then return false end
	state.selectedMaterial = target
	if target then
		local entry = state.gatherByKey[target]
		if entry and entry.subKind and GATHER_SPECS[entry.subKind] then
			state.gatherSkill = entry.subKind
		end
	end
	if ns.db then
		ns.db.selectedMaterial = target
		ns.db.gatherSkill = state.gatherSkill
	end
	if target and not skipRefresh and ns.db and ns.db.zoneFold then
		ns.db.zoneFold["gmat:zones:" .. target] = false
	end
	if not silent and ns.Sound then
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	if not skipRefresh then
		ui.scrollPx = 0
		if ui.scrollByKey then
			local sk = state.gatherSkill or "m"
			ui.scrollByKey[target and ("gather:sel:" .. target) or ("gather:skill:" .. sk)] = 0
		end
		if ns.db and ns.db.farmClusters and ns.Refresh then
			ns.Refresh()
		elseif ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
	end
	return true
end

function ns.GatherSearchText()
	return state.gatherQuery or ""
end

function ns.SetGatherSearch(text)
	local clean = type(text) == "string" and text:lower():match("^%s*(.-)%s*$") or ""
	if state.gatherQuery ~= clean then
		local hadQuery = (state.gatherQuery or "") ~= ""
		local hasQuery = clean ~= ""
		state.gatherQuery = clean
		for k, v in pairs(state.expanded) do
			if v == false then state.expanded[k] = nil end
		end
		if hadQuery ~= hasQuery and ns.db and ns.db.farmClusters and ns.Refresh then
			ns.Refresh()
		end
	end
end

function ns.GatherSearchCount()
	return state.gatherMatchCount or 0
end

function ns.ToggleGatherEntryExpanded(entryKey, currentlyOpen)
	if not entryKey then return false end
	local isOpen
	if currentlyOpen ~= nil then
		isOpen = currentlyOpen == true
	else
		isOpen = state.expanded[entryKey] == true
	end
	local nextOn = not isOpen
	if currentlyOpen ~= nil then
		state.expanded[entryKey] = nextOn
	else
		state.expanded[entryKey] = nextOn or nil
	end
	return nextOn
end

---------------------------------------------------------------------------
-- Matching, Zone Formatting & Row Emitters
---------------------------------------------------------------------------
local function ParseWords(q)
	local words = {}
	if type(q) ~= "string" or q == "" then return words end
	for w in q:gmatch("%S+") do words[#words + 1] = w end
	return words
end

local function MatchesAll(hay, words)
	for i = 1, #words do
		if not hay:find(words[i], 1, true) then return false end
	end
	return true
end

local function MatchScore(entry, q, words)
	if q == "" then return 4 end
	if entry.nameLow == q then return 1 end
	if entry.nameLow:sub(1, #q) == q then return 2 end
	if MatchesAll(entry.nameLow, words) then return 3 end
	return 4
end

local function ZoneRangeFormatted(z)
	if z.lo <= 0 then return nil end
	local range = z.lo == z.hi and tostring(z.lo) or (z.lo .. "-" .. z.hi)
	local mid = math.floor((z.lo + z.hi) / 2)
	local hex = ns.DiffHex and ns.DiffHex(mid) or "ffd2b48c"
	return ("|c%s(%s)|r"):format(hex, range), range
end

local function FormatZoneTag(z, highlight)
	local namePart = highlight and ("|cffffd200" .. z.name .. "|r") or z.name
	local rTag = ZoneRangeFormatted(z)
	if rTag then return namePart .. " " .. rTag end
	return namePart
end

local function ZoneMatchesWords(z, words)
	for i = 1, #words do
		if z.nameLow:find(words[i], 1, true) then return true end
	end
	return false
end

-- Zone sub-category rows directly under a Gathering material (`Zones (N)` sub-header + clickable zone rows)
local function EmitMaterialZoneSubCategory(items, entry, words, allowFold, playerZoneMap)
	local zones = entry.zones
	if not (zones and #zones > 0) then return end
	local fold = (ns.db and ns.db.zoneFold) or {}
	local subKey = "gmat:zones:" .. entry.entryKey
	local closed = allowFold and (fold[subKey] == true) or false
	if allowFold then
		items[#items + 1] = {
			kind = "zsub",
			key = subKey,
			title = "Zones",
			n = #zones,
			closed = closed,
		}
	end
	if closed then return end

	local ordered = zones
	if #words > 0 then
		local hits, rest = {}, {}
		for _, z in ipairs(zones) do
			if ZoneMatchesWords(z, words) then
				hits[#hits + 1] = z
			else
				rest[#rest + 1] = z
			end
		end
		if #hits > 0 then
			ordered = {}
			for _, z in ipairs(hits) do ordered[#ordered + 1] = z end
			for _, z in ipairs(rest) do ordered[#ordered + 1] = z end
		end
	end

	for _, z in ipairs(ordered) do
		local hl = #words > 0 and ZoneMatchesWords(z, words)
		local isHere = playerZoneMap ~= nil and z.mapID == playerZoneMap
		local rTag = ZoneRangeFormatted(z)
		items[#items + 1] = {
			kind = "gzone_item",
			entry = entry,
			entryKey = entry.entryKey,
			mapID = z.mapID,
			zone = z,
			highlight = hl,
			isHere = isHere,
			rangeTag = rTag or "",
		}
	end
end

---------------------------------------------------------------------------
-- Tab 5: Gathering Tab Builder (Skill Pills + Material Dropdown + Zone List)
---------------------------------------------------------------------------
function ns.BuildGatherTabItems()
	HydrateSelectedMaterial()
	local items = ui.items
	local fold = (ns.db and ns.db.zoneFold) or {}
	local q = state.gatherQuery or ""
	local words = ParseWords(q)
	local sk = state.gatherSkill or "m"
	local spec = GATHER_SPECS[sk] or GATHER_SPECS.m
	local selKey = state.selectedMaterial
	local selEntry = selKey and state.gatherByKey[selKey] or nil
	if selEntry and selEntry.subKind ~= sk then selEntry = nil end
	local playerZoneMap = (C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")) or nil
	if issecretvalue(playerZoneMap) then playerZoneMap = nil end

	-- Focused single-material view when picked from the top dropdown (and not searching)
	if selEntry and #words == 0 then
		state.gatherMatchCount = 1
		local zonesOpen = fold["gmat:zones:" .. selEntry.entryKey] ~= true
		items[#items + 1] = {
			kind = "gmat_compact",
			entry = selEntry,
			entryKey = selEntry.entryKey,
			expanded = zonesOpen,
			isSelectedMaterial = true,
		}
		EmitMaterialZoneSubCategory(items, selEntry, words, true, playerZoneMap)
		return "gather:sel:" .. selEntry.entryKey
	end

	-- Live search across all gathering skills and zones (clean 1-line material rows + expandable zone lists)
	if #words > 0 then
		local matched = {}
		for _, e in ipairs(state.gatherList) do
			if MatchesAll(e.haystack, words) then
				matched[#matched + 1] = e
			end
		end
		if #matched > 1 then
			table.sort(matched, function(a, b)
				local sa, sb = MatchScore(a, q, words), MatchScore(b, q, words)
				if sa ~= sb then return sa < sb end
				if a.skillOrder ~= b.skillOrder then return a.skillOrder < b.skillOrder end
				if a.tier ~= b.tier then return a.tier < b.tier end
				return a.name < b.name
			end)
		end
		state.gatherMatchCount = #matched
		if #matched == 0 then
			items[#items + 1] = {
				kind = "note",
				title = "No matching gathering materials",
				sub = "Try searching an ore, herb, leather, fish, skill name, or zone name.",
			}
			return "gather:q:" .. q
		end
		items[#items + 1] = {
			kind = "head",
			title = "Gathering Materials",
			right = tostring(#matched),
		}
		local autoExpand = #matched <= 3
		for _, e in ipairs(matched) do
			local ov = state.expanded[e.entryKey]
			local exp
			if ov ~= nil then
				exp = ov == true
			else
				exp = autoExpand
			end
			items[#items + 1] = {
				kind = "gmat_compact",
				entry = e,
				entryKey = e.entryKey,
				showSkill = true,
				expanded = exp,
			}
			if exp then
				EmitMaterialZoneSubCategory(items, e, words, false, playerZoneMap)
			end
		end
		return "gather:q:" .. q
	end

	-- Active gathering skill's clean 1-line material list (click any type to expand its Zones sub-category)
	local grp = state.gatherGroupByKey[sk]
	local list = grp and grp.items or {}
	state.gatherMatchCount = #list
	items[#items + 1] = {
		kind = "head",
		title = spec.menuTitle or spec.skill,
		right = ("%d types"):format(#list),
	}
	for _, e in ipairs(list) do
		local exp = state.expanded[e.entryKey] == true
		items[#items + 1] = {
			kind = "gmat_compact",
			entry = e,
			entryKey = e.entryKey,
			expanded = exp,
		}
		if exp then
			EmitMaterialZoneSubCategory(items, e, words, true, playerZoneMap)
		end
	end

	return "gather:skill:" .. sk
end

---------------------------------------------------------------------------
-- Row Tooltips & Click Actions
---------------------------------------------------------------------------
function ns.ShowGatherDropTooltip(owner, item)
	if not (owner and item) then return end
	if item.kind == "gzone_item" and item.zone then
		local z = item.zone
		local D = ns.DATA
		GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
		GameTooltip:AddLine(FormatZoneTag(z, true), 1, 1, 1)
		if item.entry then
			local matLbl = ns.FormatGatherMaterialLabel(item.entry, false)
			GameTooltip:AddLine(("Has %s - %s"):format(matLbl, item.entry.skillLabel or "Gathering"), 0.72, 0.90, 0.72)
		end
		local gRec = D and D.gather and D.gather[z.mapID]
		if gRec then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Zone Gathering Materials:", 1, 0.82, 0.2)
			for _, gk in ipairs(GATHER_KEYS) do
				local raw = gRec[gk]
				if type(raw) == "string" and raw ~= "" then
					local spec = GATHER_SPECS[gk]
					GameTooltip:AddLine(("|c%s%s:|r |cffd8dde6%s|r"):format(spec.color, spec.label, raw), 1, 1, 1, true)
				end
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Click: view zone on map", 0.5, 0.8, 1)
		GameTooltip:Show()
		return
	end

	local e = item.entry
	if not e then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(("|T%s:14:14:0:0:64:64:5:59:5:59|t %s"):format(
		tostring(e.icon or 134400), ns.FormatGatherMaterialLabel(e, true)), 1, 1, 1)
	local reqPart = ""
	if e.reqSkill then
		local ranks = ns.PlayerGatherSkillRanks and ns.PlayerGatherSkillRanks() or nil
		local myRank = ranks and ranks[e.subKind] or nil
		local verb = (e.subKind == "m" or e.subKind == "h") and "Requires" or "Min skill"
		if type(myRank) == "number" then
			local hex = (myRank >= e.reqSkill) and "ff6ee676" or "ffff6666"
			reqPart = ("  -  %s %d |c%s(Yours: %d)|r"):format(verb, e.reqSkill, hex, myRank)
		else
			reqPart = ("  -  %s %d"):format(verb, e.reqSkill)
		end
	end
	GameTooltip:AddLine(("%s%s  -  %d %s"):format(
		e.skillLabel or "Gathering", reqPart, #e.zones, #e.zones == 1 and "zone" or "zones"), 0.72, 0.78, 0.84)
	GameTooltip:AddLine(" ")

	local zTags = {}
	for _, z in ipairs(e.zones) do
		zTags[#zTags + 1] = FormatZoneTag(z, false)
	end
	GameTooltip:AddLine((#e.zones == 1 and "Zone: " or "Zones: ") .. table.concat(zTags, ", "), 0.92, 0.94, 0.96, true)

	local hint = item.isSelectedMaterial
		and (item.expanded
			and "Click: collapse zones  -  Use dropdown above to pick another material"
			or "Click: expand zones  -  Use dropdown above to pick another material")
		or (item.expanded and "Click: hide zones sub-category" or "Click: show zones sub-category")
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(hint, 0.5, 0.8, 1)
	GameTooltip:Show()
end

function ns.ClickGatherDropRow(item)
	if not item then return end
	if item.kind == "gzone_item" and item.mapID then
		if ns.Sound then ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON") end
		if ns.CloseDungeonView then ns.CloseDungeonView(true) end
		if ns.ShowZoneMap then ns.ShowZoneMap(item.mapID, true) end
		return
	end
	local e = item.entry
	if not e then return end
	if ns.Sound then ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON") end
	if item.isSelectedMaterial then
		if ns.db and ns.db.zoneFold then
			local subKey = "gmat:zones:" .. e.entryKey
			ns.db.zoneFold[subKey] = ns.db.zoneFold[subKey] ~= true
			if ns.OnLayerChanged then ns.OnLayerChanged() end
		end
		return
	end
	local nowOpen = ns.ToggleGatherEntryExpanded(e.entryKey, item.expanded)
	if nowOpen and ns.db and ns.db.zoneFold then
		ns.db.zoneFold["gmat:zones:" .. e.entryKey] = false
	end
	if ns.OnLayerChanged then ns.OnLayerChanged() end
end
