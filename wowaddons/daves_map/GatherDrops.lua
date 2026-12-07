-- daves_map / GatherDrops.lua
-- Single state owner & pure catalog/search/tooltip builder for the `Gathering` (`gather`)
-- and `World Drops` (`drops`) sidebar tabs:
--   * `Gathering`: material selector dropdown (`All Materials` or any Mining/Herbalism/Skinning/Fishing
--     material) with the zones that have each material shown directly underneath as a sub-category,
--     plus live top-bar search across materials and zones.
--   * `World Drops`: full searchable catalog of all known outdoor Rare Spawn drops (`D.drops`) and
--     World Boss, BoE World Epic, World Event/Silithus, Companion Pet, outdoor Recipe, and Farming/Trade
--     drops (`D.worldDrops`) labeled by zone with category filter pills and inline zone expansion.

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
	["Black Dragonscale"] = 7, ["Green Dragonscale"] = 8, ["Blue Dragonscale"] = 9,
	["Chimera Leather"] = 10, ["Devilsaur Leather"] = 11, ["Frostsaber Leather"] = 12,
	-- Fishing
	["Brilliant Smallfish"] = 1, ["Slitherskin Mackerel"] = 2, ["Longjaw Mud Snapper"] = 3,
	["Deviate Fish"] = 4, ["Loch Frenzy"] = 5, ["Rainbow Fin Albacore"] = 6,
	["Oily Blackmouth"] = 7, ["Sagefish"] = 8, ["Bristle Whisker Catfish"] = 9,
	["Firefin Snapper"] = 10, ["Mithril Head Trout"] = 11, ["Greater Sagefish"] = 12,
	["Spotted Yellowtail"] = 13, ["Stonescale Eel"] = 14, ["Nightfin Snapper"] = 15,
	["Sunscale Salmon"] = 16, ["Whitescale Salmon"] = 17, ["Glossy Mightfish"] = 18,
	["Elemental Water"] = 19, ["Winter Squid"] = 20,
}

local DROP_META = {
	wb   = { label = "World Boss",  plural = "World Bosses", color = "ffa335ee", prio = 1, tags = "world boss raid epic outdoor" },
	we   = { label = "World Epic",  color = "ffa335ee", prio = 2, tags = "world epic boe drop outdoor" },
	ev   = { label = "World Event", color = "ff66c2ff", prio = 3, tags = "world event invasion silithus abyssal" },
	pet  = { label = "Pet Drop",    color = "ff59ff73", prio = 4, tags = "companion pet whelpling parrot egg" },
	rare = { label = "Rare Drop",   color = "ff59d8ff", prio = 5, tags = "rare mob spawn drop" },
	rec  = { label = "Recipe",      color = "ffe6c873", prio = 6, tags = "recipe pattern plans formula schematic craft" },
	mat  = { label = "World Drop",  color = "ffd8dde6", prio = 7, tags = "world drop trade reagent farming cloth essence elemental bag" },
}

ns.DROPS_FILTER_DEFS = {
	{ key = "all",  label = "All",    w = 32, tip = "Show all known rare and world drops." },
	{ key = "wb",   label = "Boss",   w = 42, tip = "Show outdoor World Boss drops (Azuregos, Lord Kazzak, Emerald Dragons)." },
	{ key = "we",   label = "Epic",   w = 40, tip = "Show classic BoE World Epic drops labeled by drop-level zones." },
	{ key = "ev",   label = "Event",  w = 46, tip = "Show Elemental Invasion and Silithus Abyssal drops." },
	{ key = "pet",  label = "Pet",    w = 34, tip = "Show outdoor Companion Pet drops (Whelplings, Hyacinth Macaw, Black Tabby)." },
	{ key = "rare", label = "Rare",   w = 42, tip = "Show outdoor Rare Spawn monster drops labeled by zone and rare mob." },
	{ key = "rec",  label = "Recipe", w = 52, tip = "Show outdoor-dropped Recipes, Patterns, Plans, Formulas, and Schematics." },
	{ key = "mat",  label = "Trade",  w = 46, tip = "Show outdoor Farming, Reagent, Essence, Cloth, and Bag drops." },
}

local PREVIEW_ZONE_LIMIT = 5
local EXPANDED_ZONES_MAX_COLS = 3
local EXPANDED_ROW_CHAR_BUDGET = 60

local state = {
	catalogBuilt = false,
	gatherList = {},
	gatherByKey = {},
	gatherGroups = {},
	gatherGroupByKey = {},
	dropList = {},
	mapNameCache = {},
	spellIconCache = {},
	gatherSkill = "m",      -- "m" | "h" | "s" | "f"
	selectedMaterial = nil, -- nil = "__all__" | entryKey ("g:m:Mithril", etc.)
	hydratedMaterial = false,
	gatherQuery = "",
	gatherMatchCount = 0,
	dropsFilter = "all",
	dropsQuery = "",
	dropsMatchCount = 0,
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
	wipe(state.dropList)

	-- 1. Invert D.gather[uiMapID] into per-material entries with all zone locations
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
			local zNames = {}
			for _, z in ipairs(zones) do zNames[#zNames + 1] = z.name end
			local hay = (slot.name .. " " .. spec.label .. " " .. spec.skill .. " " .. spec.tags .. " " .. table.concat(zNames, " ")):lower()
			local entry = {
				entryKey = "g:" .. slot.key .. ":" .. slot.name,
				kind = "gather",
				subKind = slot.key,
				name = slot.name,
				nameLow = slot.name:lower(),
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

	-- 2. Merge curated/QuestieDB outdoor world drops (`D.worldDrops`) + rare spawn drops (`D.drops`)
	local dropMap = {}
	local dropOrder = {}

	local function AddDropRecord(iid, cat, maps, src, rate10, rarePin)
		if type(iid) ~= "number" or iid <= 0 then return end
		local nm = (D.iname and D.iname[iid]) or nil
		if type(nm) ~= "string" or nm == "" then return end
		local meta = DROP_META[cat] or DROP_META.mat
		local cur = dropMap[iid]
		if not cur then
			cur = {
				itemID = iid,
				name = nm,
				cat = cat,
				prio = meta.prio,
				maps = {},
				sources = {},
				seenSrc = {},
				rate10 = rate10 or 0,
				pin = rarePin,
			}
			dropMap[iid] = cur
			dropOrder[#dropOrder + 1] = cur
		else
			if meta.prio < cur.prio then
				cur.cat = cat
				cur.prio = meta.prio
			end
			if (rate10 or 0) > (cur.rate10 or 0) then
				cur.rate10 = rate10
			end
			if rarePin and not cur.pin then
				cur.pin = rarePin
			end
		end
		if type(maps) == "table" then
			for _, m in ipairs(maps) do
				cur.maps[#cur.maps + 1] = m
			end
		elseif type(maps) == "number" and maps > 0 then
			cur.maps[#cur.maps + 1] = maps
		end
		if type(src) == "string" and src ~= "" and not cur.seenSrc[src] then
			cur.seenSrc[src] = true
			cur.sources[#cur.sources + 1] = src
		end
	end

	if D.worldDrops then
		for _, rec in ipairs(D.worldDrops) do
			AddDropRecord(rec[1], rec[2], rec[3], rec[4], rec[5], nil)
		end
	end

	if D.drops and D.map and D.title then
		local dropPins = {}
		for pin in pairs(D.drops) do
			if type(pin) == "number" then dropPins[#dropPins + 1] = pin end
		end
		table.sort(dropPins)
		for _, pin in ipairs(dropPins) do
			local flat = D.drops[pin]
			local zMap = D.map[pin]
			if type(zMap) == "number" and zMap > 0 and type(flat) == "table" then
				local rName = D.title[pin] or ""
				local rLvl = D.lvl and D.lvl[pin] or 0
				local srcLabel = (rName ~= "" and rLvl > 0) and ("%s (Lv %d)"):format(rName, rLvl) or rName
				for k = 1, #flat, 2 do
					AddDropRecord(flat[k], "rare", zMap, srcLabel, flat[k + 1] or 0, pin)
				end
			end
		end
	end

	for _, rec in ipairs(dropOrder) do
		local zones = MakeZoneObjects(rec.maps)
		if #zones > 0 then
			local meta = DROP_META[rec.cat] or DROP_META.mat
			local srcText
			if #rec.sources == 0 then
				srcText = ""
			elseif #rec.sources <= 2 then
				srcText = table.concat(rec.sources, ", ")
			else
				srcText = ("%s (+%d)"):format(rec.sources[1], #rec.sources - 1)
			end
			local allSrc = table.concat(rec.sources, " ")
			local zNames = {}
			for _, z in ipairs(zones) do zNames[#zNames + 1] = z.name end
			local hay = (rec.name .. " " .. meta.label .. " " .. meta.tags .. " " .. allSrc .. " " .. table.concat(zNames, " ")):lower()
			state.dropList[#state.dropList + 1] = {
				entryKey = "d:" .. tostring(rec.itemID),
				kind = "drop",
				subKind = rec.cat,
				itemID = rec.itemID,
				name = rec.name,
				nameLow = rec.name:lower(),
				catLabel = meta.label,
				color = meta.color,
				prio = meta.prio,
				source = srcText,
				allSources = rec.sources,
				pin = rec.pin,
				rate10 = rec.rate10 or 0,
				zones = zones,
				haystack = hay,
			}
		end
	end
	table.sort(state.dropList, function(a, b)
		if a.prio ~= b.prio then return a.prio < b.prio end
		if a.nameLow ~= b.nameLow then return a.nameLow < b.nameLow end
		return a.itemID < b.itemID
	end)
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
-- State Accessors & Controllers (Gathering & World Drops)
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
		if ns.OnLayerChanged then ns.OnLayerChanged() end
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

function ns.GatherSelectState()
	HydrateSelectedMaterial()
	local sk = state.gatherSkill or "m"
	local spec = GATHER_SPECS[sk] or GATHER_SPECS.m
	local selKey = state.selectedMaterial
	local entry = selKey and state.gatherByKey[selKey] or nil
	if entry and entry.subKind == sk then
		local nz = #entry.zones
		local lbl = ("%s (%d %s)"):format(
			entry.name or "",
			nz,
			nz == 1 and "zone" or "zones"
		)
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
		if ns.OnLayerChanged then ns.OnLayerChanged() end
	end
	return true
end

function ns.GatherSearchText()
	return state.gatherQuery or ""
end

function ns.SetGatherSearch(text)
	local clean = type(text) == "string" and text:lower():match("^%s*(.-)%s*$") or ""
	if state.gatherQuery ~= clean then
		state.gatherQuery = clean
		for k, v in pairs(state.expanded) do
			if v == false then state.expanded[k] = nil end
		end
	end
end

function ns.GatherSearchCount()
	return state.gatherMatchCount or 0
end

function ns.DropsFilter()
	return state.dropsFilter or "all"
end

function ns.SetDropsFilter(filterKey, silent, skipRefresh)
	local valid = false
	for _, fd in ipairs(ns.DROPS_FILTER_DEFS) do
		if fd.key == filterKey then valid = true; break end
	end
	if not valid then filterKey = "all" end
	if state.dropsFilter == filterKey then return end
	state.dropsFilter = filterKey
	if not silent and ns.Sound then
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	if not skipRefresh and ns.OnLayerChanged then ns.OnLayerChanged() end
end

function ns.DropsSearchText()
	return state.dropsQuery or ""
end

function ns.SetDropsSearch(text)
	local clean = type(text) == "string" and text:lower():match("^%s*(.-)%s*$") or ""
	state.dropsQuery = clean
end

function ns.DropsSearchCount()
	return state.dropsMatchCount or 0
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

local function ZoneTagPlainLen(z)
	if z.lo > 0 then
		local range = z.lo == z.hi and tostring(z.lo) or (z.lo .. "-" .. z.hi)
		return #z.name + #range + 3
	end
	return #z.name
end

local function ZoneMatchesWords(z, words)
	for i = 1, #words do
		if z.nameLow:find(words[i], 1, true) then return true end
	end
	return false
end

local function BuildZonePreview(entry, words)
	local zones = entry.zones
	local ordered = zones
	local matchedMap = nil
	if #words > 0 then
		local hits, rest = {}, {}
		for _, z in ipairs(zones) do
			if ZoneMatchesWords(z, words) then
				matchedMap = matchedMap or {}
				matchedMap[z.mapID] = true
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

	local shown = math.min(#ordered, PREVIEW_ZONE_LIMIT)
	local parts = {}
	for i = 1, shown do
		local z = ordered[i]
		if matchedMap and matchedMap[z.mapID] then
			parts[#parts + 1] = "|cffffd200" .. z.name .. "|r"
		else
			parts[#parts + 1] = z.name
		end
	end
	local zText = table.concat(parts, ", ")
	local rem = #ordered - shown
	if rem > 0 then
		zText = zText .. (" |cff888888(+%d more)|r"):format(rem)
	end
	local prefix = #ordered == 1 and "|cffb8a06aZone:|r " or "|cffb8a06aZones:|r "
	if entry.source and entry.source ~= "" then
		return prefix .. zText .. "  |cff777777-|r  |cffc8cfd8" .. entry.source .. "|r"
	end
	return prefix .. zText
end

-- Compact multi-zone wrapped detail rows for expanded World Drops entries
local function EmitExpandedDropZoneRows(items, entry, words)
	local zones = entry.zones
	if not (zones and #zones > 1) then return end
	local n = #zones
	local i = 1
	while i <= n do
		local chunk = {}
		local usedChars = 0
		local count = 0
		while i <= n and count < EXPANDED_ZONES_MAX_COLS do
			local z = zones[i]
			local zLen = ZoneTagPlainLen(z)
			local sepLen = count > 0 and 5 or 0
			if count > 0 and (usedChars + sepLen + zLen) > EXPANDED_ROW_CHAR_BUDGET then
				break
			end
			chunk[#chunk + 1] = FormatZoneTag(z, ZoneMatchesWords(z, words))
			usedChars = usedChars + sepLen + zLen
			count = count + 1
			i = i + 1
		end
		items[#items + 1] = {
			kind = "gzones",
			entryKey = entry.entryKey,
			entry = entry,
			text = table.concat(chunk, "  |cff666666-|r  "),
		}
	end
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
-- Tab 6: World Drops Tab Builder (All Rare & World Drops, Searchable)
---------------------------------------------------------------------------
function ns.BuildWorldDropsTabItems()
	BuildCatalog()
	local items = ui.items
	local flt = state.dropsFilter or "all"
	local q = state.dropsQuery or ""
	local words = ParseWords(q)

	local matched = {}
	for _, e in ipairs(state.dropList) do
		if (flt == "all" or e.subKind == flt) and (#words == 0 or MatchesAll(e.haystack, words)) then
			matched[#matched + 1] = e
		end
	end
	if #words > 0 and #matched > 1 then
		table.sort(matched, function(a, b)
			local sa, sb = MatchScore(a, q, words), MatchScore(b, q, words)
			if sa ~= sb then return sa < sb end
			if a.prio ~= b.prio then return a.prio < b.prio end
			if a.nameLow ~= b.nameLow then return a.nameLow < b.nameLow end
			return a.itemID < b.itemID
		end)
	end
	state.dropsMatchCount = #matched

	if #matched == 0 then
		items[#items + 1] = {
			kind = "note",
			title = "No matching rare or world drops",
			sub = "Try another category filter pill or search by item name, boss/rare mob, or zone name.",
		}
		return "drops:" .. flt .. ":" .. q
	end

	local title = "Known World & Rare Drops"
	if flt ~= "all" and DROP_META[flt] then
		title = DROP_META[flt].plural or (DROP_META[flt].label .. "s")
	end
	items[#items + 1] = {
		kind = "head",
		title = title,
		right = tostring(#matched),
	}
	for _, e in ipairs(matched) do
		local exp = state.expanded[e.entryKey] == true and #e.zones > 1
		items[#items + 1] = {
			kind = "gmat",
			entry = e,
			entryKey = e.entryKey,
			isDrop = true,
			itemID = e.itemID,
			sub = BuildZonePreview(e, words),
			expanded = exp,
		}
		if exp then
			EmitExpandedDropZoneRows(items, e, words)
		end
	end

	return "drops:" .. flt .. ":" .. q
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
			GameTooltip:AddLine(("Has %s (%s)"):format(item.entry.name or "", item.entry.skillLabel or "Gathering"), 0.72, 0.90, 0.72)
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
	if e.kind == "drop" and e.itemID then
		local link = ns.ItemDisplay and select(5, ns.ItemDisplay(e.itemID)) or nil
		if link and GameTooltip.SetHyperlink then
			GameTooltip:SetHyperlink(link)
		elseif GameTooltip.SetItemByID then
			GameTooltip:SetItemByID(e.itemID)
		else
			GameTooltip:AddLine(e.name or ("Item #" .. tostring(e.itemID)), 1, 1, 1)
		end
		GameTooltip:AddLine(" ")
		local pctTxt = (e.rate10 and e.rate10 > 0 and ns.FormatDropPct) and ns.FormatDropPct(e.rate10) or nil
		local catLine = ("|c%s%s|r"):format(e.color or "ffd8dde6", e.catLabel or "World Drop")
		if pctTxt then catLine = catLine .. ("  |cffffd200(%s)|r"):format(pctTxt) end
		GameTooltip:AddLine(catLine, 1, 1, 1)
		if e.allSources and #e.allSources > 0 then
			GameTooltip:AddLine("Source: |cffe8e8e8" .. table.concat(e.allSources, ", ") .. "|r", 1, 0.82, 0.2, true)
		end
	else
		GameTooltip:AddLine(("|T%s:14:14:0:0:64:64:5:59:5:59|t |c%s%s|r"):format(
			tostring(e.icon or 134400), e.color or "ffe6b36a", e.name or ""), 1, 1, 1)
		GameTooltip:AddLine(("%s  -  %d %s"):format(
			e.skillLabel or "Gathering", #e.zones, #e.zones == 1 and "zone" or "zones"), 0.72, 0.78, 0.84)
		GameTooltip:AddLine(" ")
	end

	local zTags = {}
	for _, z in ipairs(e.zones) do
		zTags[#zTags + 1] = FormatZoneTag(z, false)
	end
	GameTooltip:AddLine((#e.zones == 1 and "Zone: " or "Zones: ") .. table.concat(zTags, ", "), 0.92, 0.94, 0.96, true)

	local hints = {}
	if e.kind == "gather" then
		if item.isSelectedMaterial then
			hints[#hints + 1] = item.expanded
				and "Click: collapse zones  -  Use dropdown above to pick another material"
				or "Click: expand zones  -  Use dropdown above to pick another material"
		else
			hints[#hints + 1] = item.expanded and "Click: hide zones sub-category" or "Click: show zones sub-category"
		end
	elseif #e.zones > 1 then
		hints[#hints + 1] = (item.expanded or item.kind == "gzones") and "Click: collapse zones" or "Click: expand all zones"
	elseif e.pin then
		hints[#hints + 1] = "Click: show rare on map"
	elseif #e.zones == 1 then
		hints[#hints + 1] = "Click: view zone on map"
	end
	if e.kind == "drop" then
		hints[#hints + 1] = "Shift-click: link item"
	end
	if #hints > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(table.concat(hints, "  -  "), 0.5, 0.8, 1)
	end
	GameTooltip:Show()
	if e.kind == "drop" and IsModifiedClick and IsModifiedClick("COMPAREITEMS") and GameTooltip_ShowCompareItem then
		GameTooltip_ShowCompareItem(GameTooltip)
	end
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
	if e.kind == "drop" and e.itemID and IsModifiedClick and IsModifiedClick("CHATLINK") then
		local link = ns.ItemDisplay and select(5, ns.ItemDisplay(e.itemID)) or nil
		local insertLink = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
		if link and insertLink and insertLink(link) then return end
	end
	if ns.Sound then ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON") end
	if e.kind == "gather" then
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
		return
	end
	if item.kind == "gzones" or #e.zones > 1 then
		ns.ToggleGatherEntryExpanded(e.entryKey, item.expanded or item.kind == "gzones")
		if ns.OnLayerChanged then ns.OnLayerChanged() end
		return
	end
	if ns.Calibrate then ns.Calibrate() end
	if e.pin and ns.ShowPinMap and ns.P and ns.P.zone and ns.P.zone[e.pin] then
		if ns.CloseDungeonView then ns.CloseDungeonView(true) end
		ns.ShowPinMap(e.pin, true, false)
	elseif e.zones and e.zones[1] and e.zones[1].mapID and ns.ShowZoneMap then
		if ns.CloseDungeonView then ns.CloseDungeonView(true) end
		ns.ShowZoneMap(e.zones[1].mapID, true)
	end
end
