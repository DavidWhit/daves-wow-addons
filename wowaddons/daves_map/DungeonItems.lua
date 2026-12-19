-- daves_map / DungeonItems.lua
-- Single state owner & pure catalog/class/slot/sort/search/tooltip builder for the `Dungeon Items` (`items`) tab:
--   * Class selector buttons at the top (`All` + the 9 WoW: Forever classes, defaulting to player's class).
--   * Dungeon / Raid filter dropdown (`All Dungeons & Raids` or any specific dungeon/raid) + quick `Lvl ^/v` sort button.
--   * Categorizes all dungeon & raid boss drops (`D.bossDrops`) and BoE/trash drops (`D.dungeonBoe`)
--     into collapsible equipment & weapon slot sections (`Head`, `Neck`, `Shoulder`, `Back`, `Chest`,
--     `Wrist`, `Hands`, `Waist`, `Legs`, `Feet`, `Finger`, `Trinket`, `Relic`, `One-Hand Weapons`,
--     `Two-Hand Weapons`, `Ranged`, `Shield`, `Off-Hand`).
--   * Labels every item clearly with its Boss name or `BoE` tag + Dungeon name, supports level/name/source/drop
--     sorting, live top-bar search, full Blizzard item & Shift-compare tooltips, Shift-click chat linking,
--     and click-to-open dungeon map / highlight boss.

local _, ns = ...

local ui = ns.PanelUI

ns.ITEM_CLASS_DEFS = {
	{ key = "ALL",     label = "All",     bit = 0,   hex = "ffffd200", r = 1.00, g = 0.82, b = 0.20, tip = "Show dungeon & raid items for all classes." },
	{ key = "WARRIOR", label = "Warrior", bit = 1,   hex = "ffc79c6e", r = 0.78, g = 0.61, b = 0.43, tip = "Show Plate, Mail, Shields, and Warrior weapons (excludes other classes' tier sets)." },
	{ key = "PALADIN", label = "Paladin", bit = 2,   hex = "fff58cba", r = 0.96, g = 0.55, b = 0.73, tip = "Show Plate, Mail, Shields, Off-Hands, Librams, and Paladin weapons." },
	{ key = "HUNTER",  label = "Hunter",  bit = 4,   hex = "ffabd473", r = 0.67, g = 0.83, b = 0.45, tip = "Show Mail, Leather, Ranged weapons, and Hunter melee weapons." },
	{ key = "ROGUE",   label = "Rogue",   bit = 8,   hex = "fffff569", r = 1.00, g = 0.96, b = 0.41, tip = "Show Leather, Daggers, 1H Swords/Maces, Fist Weapons, and Rogue ranged weapons." },
	{ key = "PRIEST",  label = "Priest",  bit = 16,  hex = "ffffffff", r = 0.96, g = 0.96, b = 0.98, tip = "Show Cloth, Off-Hands, Daggers, 1H Maces, Staves, and Wands." },
	{ key = "SHAMAN",  label = "Shaman",  bit = 32,  hex = "ff0070de", r = 0.25, g = 0.62, b = 1.00, tip = "Show Mail, Leather, Shields, Off-Hands, Totems, and Shaman weapons." },
	{ key = "MAGE",    label = "Mage",    bit = 64,  hex = "ff3fc7eb", r = 0.25, g = 0.78, b = 0.92, tip = "Show Cloth, Off-Hands, Daggers, 1H Swords, Staves, and Wands." },
	{ key = "WARLOCK", label = "Warlock", bit = 128, hex = "ff8788ee", r = 0.58, g = 0.54, b = 0.96, tip = "Show Cloth, Off-Hands, Daggers, 1H Swords, Staves, and Wands." },
	{ key = "DRUID",   label = "Druid",   bit = 256, hex = "ffff7d0a", r = 1.00, g = 0.49, b = 0.04, tip = "Show Leather, Off-Hands, Idols, Daggers, Fist Weapons, Staves, and Maces." },
}

local CLASS_BY_KEY = {}
for _, cd in ipairs(ns.ITEM_CLASS_DEFS) do
	CLASS_BY_KEY[cd.key] = cd
end

-- Classic / WoW: Forever armor subclass & weapon subclass proficiencies by class key
local CLASS_ARMOR_SUB = {
	WARRIOR = { [3] = true, [4] = true, [6] = true },                         -- Mail, Plate, Shield
	PALADIN = { [3] = true, [4] = true, [6] = true, [7] = true },             -- Mail, Plate, Shield, Libram
	HUNTER  = { [2] = true, [3] = true },                                     -- Leather, Mail
	ROGUE   = { [2] = true },                                                 -- Leather
	PRIEST  = { [1] = true },                                                 -- Cloth
	SHAMAN  = { [2] = true, [3] = true, [6] = true, [9] = true },             -- Leather, Mail, Shield, Totem
	MAGE    = { [1] = true },                                                 -- Cloth
	WARLOCK = { [1] = true },                                                 -- Cloth
	DRUID   = { [2] = true, [8] = true },                                     -- Leather, Idol
}

local CLASS_HOLDABLE = {
	PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, PALADIN = true, SHAMAN = true,
}

local CLASS_WEAPON_SUB = {
	-- 0=Axe1H, 1=Axe2H, 2=Bow, 3=Gun, 4=Mace1H, 5=Mace2H, 6=Polearm, 7=Sword1H, 8=Sword2H,
	-- 10=Staff, 13=Fist/Unarmed, 15=Dagger, 16=Thrown, 18=Crossbow, 19=Wand
	WARRIOR = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [10] = true, [13] = true, [15] = true, [16] = true, [18] = true },
	PALADIN = { [0] = true, [1] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true },
	HUNTER  = { [0] = true, [1] = true, [2] = true, [3] = true, [6] = true, [7] = true, [8] = true, [10] = true, [13] = true, [15] = true, [18] = true },
	ROGUE   = { [2] = true, [3] = true, [4] = true, [7] = true, [13] = true, [15] = true, [16] = true, [18] = true },
	PRIEST  = { [4] = true, [10] = true, [15] = true, [19] = true },
	SHAMAN  = { [0] = true, [1] = true, [4] = true, [5] = true, [10] = true, [13] = true, [15] = true },
	MAGE    = { [7] = true, [10] = true, [15] = true, [19] = true },
	WARLOCK = { [7] = true, [10] = true, [15] = true, [19] = true },
	DRUID   = { [4] = true, [5] = true, [10] = true, [13] = true, [15] = true },
}

-- Equipment & weapon slot buckets in classic Character Sheet + Weapons order
local SLOT_DEFS = {
	{ key = "head",     title = "Head",             tags = "head helm helmet hat hood crown mask cowl coif" },
	{ key = "neck",     title = "Neck",             tags = "neck necklace amulet pendant choker collar" },
	{ key = "shoulder", title = "Shoulder",         tags = "shoulder shoulders pauldrons spaulders mantle epaulets" },
	{ key = "back",     title = "Back",             tags = "back cloak cape drape shawl shroud" },
	{ key = "chest",    title = "Chest",            tags = "chest robe vest tunic breastplate jerkin hauberk harness" },
	{ key = "wrist",    title = "Wrist",            tags = "wrist wrists bracer bracers bindings cuffs vambraces" },
	{ key = "hands",    title = "Hands",            tags = "hands hand gloves gauntlets grips mitts" },
	{ key = "waist",    title = "Waist",            tags = "waist belt girdle sash cord waistband" },
	{ key = "legs",     title = "Legs",             tags = "legs leggings pants trousers kilt legplates greaves" },
	{ key = "feet",     title = "Feet",             tags = "feet boots sandals sabatons treads slippers" },
	{ key = "finger",   title = "Finger",           tags = "finger ring band seal signet loop" },
	{ key = "trinket",  title = "Trinket",          tags = "trinket charm talisman idol rune" },
	{ key = "relic",    title = "Relic",            tags = "relic libram idol totem" },
	{ key = "onehand",  title = "One-Hand Weapons", tags = "weapon weapons one hand 1h main hand off hand sword axe mace dagger fist" },
	{ key = "twohand",  title = "Two-Hand Weapons", tags = "weapon weapons two hand 2h staff polearm greatsword claymore hammer battleaxe" },
	{ key = "ranged",   title = "Ranged",           tags = "weapon weapons ranged bow gun crossbow wand thrown" },
	{ key = "shield",   title = "Shield",           tags = "shield buckler bulwark aegis off hand" },
	{ key = "offhand",  title = "Off-Hand",         tags = "off hand offhand held frill orb tome lantern" },
}

local EQUIP_TO_SLOT = {
	INVTYPE_HEAD           = "head",
	INVTYPE_NECK           = "neck",
	INVTYPE_SHOULDER       = "shoulder",
	INVTYPE_CLOAK          = "back",
	INVTYPE_CHEST          = "chest",
	INVTYPE_ROBE           = "chest",
	INVTYPE_WRIST          = "wrist",
	INVTYPE_HAND           = "hands",
	INVTYPE_WAIST          = "waist",
	INVTYPE_LEGS           = "legs",
	INVTYPE_FEET           = "feet",
	INVTYPE_FINGER         = "finger",
	INVTYPE_TRINKET        = "trinket",
	INVTYPE_RELIC          = "relic",
	INVTYPE_WEAPON         = "onehand",
	INVTYPE_WEAPONMAINHAND = "onehand",
	INVTYPE_WEAPONOFFHAND  = "onehand",
	INVTYPE_2HWEAPON       = "twohand",
	INVTYPE_RANGED         = "ranged",
	INVTYPE_RANGEDRIGHT    = "ranged",
	INVTYPE_THROWN         = "ranged",
	INVTYPE_SHIELD         = "shield",
	INVTYPE_HOLDABLE       = "offhand",
}

local SLOT_BY_KEY = {}
for idx, sd in ipairs(SLOT_DEFS) do
	sd.order = idx
	SLOT_BY_KEY[sd.key] = sd
end

-- Sub-categories for the 3 weapon slots so weapon types stay compact and fast to browse
local WEAPON_SUB_DEFS = {
	onehand = {
		{ sub = 7,  key = "w_7",  title = "1H Swords",    tags = "sword swords one hand 1h" },
		{ sub = 0,  key = "w_0",  title = "1H Axes",      tags = "axe axes one hand 1h" },
		{ sub = 4,  key = "w_4",  title = "1H Maces",     tags = "mace maces hammer one hand 1h" },
		{ sub = 15, key = "w_15", title = "Daggers",      tags = "dagger daggers" },
		{ sub = 13, key = "w_13", title = "Fist Weapons", tags = "fist fists claw unarmed" },
	},
	twohand = {
		{ sub = 8,  key = "w_8",  title = "2H Swords",    tags = "sword swords greatsword claymore two hand 2h" },
		{ sub = 1,  key = "w_1",  title = "2H Axes",      tags = "axe axes battleaxe two hand 2h" },
		{ sub = 5,  key = "w_5",  title = "2H Maces",     tags = "mace maces hammer maul two hand 2h" },
		{ sub = 10, key = "w_10", title = "Staves",       tags = "staff staves two hand 2h" },
		{ sub = 6,  key = "w_6",  title = "Polearms",     tags = "polearm polearms halberd spear two hand 2h" },
	},
	ranged = {
		{ sub = 2,  key = "w_2",  title = "Bows",         tags = "bow bows ranged" },
		{ sub = 18, key = "w_18", title = "Crossbows",    tags = "crossbow crossbows ranged" },
		{ sub = 3,  key = "w_3",  title = "Guns",         tags = "gun guns rifle ranged" },
		{ sub = 19, key = "w_19", title = "Wands",        tags = "wand wands ranged" },
		{ sub = 16, key = "w_16", title = "Thrown",       tags = "thrown throwing ranged" },
	},
}

local WEAPON_SUB_BY_ID = {}
for slotKey, list in pairs(WEAPON_SUB_DEFS) do
	for _, wd in ipairs(list) do
		wd.slot = slotKey
		WEAPON_SUB_BY_ID[wd.sub] = wd
	end
end

local ARMOR_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4
local WEAPON_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
local PREFETCH_DELAY = 0.25
local PREFETCH_STEP = 0.20
local PREFETCH_BATCH = 3

local state = {
	catalogBuilt = false,
	entries = {},
	hydrated = false,
	selectedClass = "ALL",
	selectedDungeon = "__all__",
	sortMode = "lvl",   -- "lvl" | "name" | "source" | "drop"
	sortAsc = true,
	query = "",
	matchCount = 0,
	searchFold = {},
	revealKey = nil,
	prefetchGen = 0,
	prefetchQueue = {},
	prefetchIdx = 1,
}

---------------------------------------------------------------------------
-- Pure Helpers & Lazy Catalog Builder (Zero C++ Item Preloads)
---------------------------------------------------------------------------
local function HasBit(mask, bitVal)
	if not mask or mask <= 0 or not bitVal or bitVal <= 0 then return true end
	return math.floor(mask / bitVal) % 2 == 1
end

local function PlayerClassKey()
	if UnitClass then
		local _, cls = UnitClass("player")
		if type(cls) == "string" and not issecretvalue(cls) and CLASS_BY_KEY[cls] then
			return cls
		end
	end
	return "ALL"
end

local function CleanSubTypeLabel(classID, subClassID, subType, equipLoc)
	if equipLoc == "INVTYPE_CLOAK" then return "Cloak" end
	if equipLoc == "INVTYPE_HOLDABLE" then return "Off-Hand" end
	if equipLoc == "INVTYPE_SHIELD" then return "Shield" end
	if classID == ARMOR_CLASS_ID and (subClassID == 0 or subType == "Miscellaneous") then
		if equipLoc == "INVTYPE_NECK" then return "Neck" end
		if equipLoc == "INVTYPE_FINGER" then return "Finger" end
		if equipLoc == "INVTYPE_TRINKET" then return "Trinket" end
		return ""
	end
	if type(subType) == "string" and not issecretvalue(subType) and subType ~= "" then
		return (subType:gsub("^One%-Handed%s+", "1H "):gsub("^Two%-Handed%s+", "2H "))
	end
	return ""
end

local function ResolveDungeonInfoByInstID()
	local byInst = {}
	local all = ns.AllDungeons and ns.AllDungeons() or {}
	for _, d in ipairs(all) do
		if d.instID and d.instID ~= 0 and not byInst[d.instID] then
			byInst[d.instID] = {
				instID = d.instID,
				key = d.key,
				name = d.name,
				pin = d.dungeon and d.dungeon.pin or 0,
				zoneMap = d.zoneMap,
				lo = d.lo or 0,
				hi = d.hi or d.lo or 0,
				raid = d.raid == true,
			}
		end
	end
	-- Fallback to OpenMap Places.lua for any instID not yet matched in D.dungeons
	local places = ns.OM and ns.OM.MapPlaces
	if places then
		local function ScanPlace(list)
			for _, inst in ipairs(list or {}) do
				local id = inst[1]
				if type(id) == "number" and id ~= 0 and not byInst[id] then
					local nm = inst[2] or ("Instance #" .. tostring(id))
					byInst[id] = {
						instID = id,
						key = (ns.NormDungKey and ns.NormDungKey(nm)) or nm:lower(),
						name = nm,
						pin = 0,
						zoneMap = nil,
						lo = inst[4] or 0,
						hi = inst[5] or inst[4] or 0,
						raid = inst[3] == true,
					}
				end
			end
		end
		for _, g in ipairs(places.instances or {}) do ScanPlace(g[4]) end
		ScanPlace(places.unplaced)
	end
	return byInst
end

local function BuildCatalog()
	if state.catalogBuilt then return end
	local D = ns.DATA
	if not (D and C_Item and C_Item.GetItemInfoInstant) then return end
	state.catalogBuilt = true
	wipe(state.entries)

	local dungByInst = ResolveDungeonInfoByInstID()
	local imeta = D.imeta or {}
	local iname = D.iname or {}
	local perInstItem = {}
	local rawOrder = {}

	local function AddRecord(instID, itemID, rate10, bossName, isBoe)
		if type(itemID) ~= "number" or itemID <= 0 then return end
		local dinfo = dungByInst[instID]
		if not dinfo then return end
		local key = tostring(instID) .. ":" .. tostring(itemID)
		local rec = perInstItem[key]
		if not rec then
			local _, itemType, itemSubType, equipLoc, icon, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
			if type(equipLoc) ~= "string" or issecretvalue(equipLoc) then return end
			local slotKey = EQUIP_TO_SLOT[equipLoc]
			if not slotKey then return end
			if classID ~= ARMOR_CLASS_ID and classID ~= WEAPON_CLASS_ID then return end
			local name = iname[itemID]
			if type(name) ~= "string" or name == "" then
				name = "Item #" .. tostring(itemID)
			end
			local m = imeta[itemID]
			local iLvl = (m and type(m[1]) == "number" and m[1] > 0) and m[1] or 0
			local reqLvl = (m and type(m[2]) == "number" and m[2] > 0) and m[2] or 0
			local clsMask = (m and type(m[3]) == "number" and m[3] > 0) and m[3] or 0
			if clsMask == 0 and classID == ARMOR_CLASS_ID then
				if subClassID == 7 then clsMask = 2
				elseif subClassID == 8 then clsMask = 256
				elseif subClassID == 9 then clsMask = 32 end
			end
			local subClean = CleanSubTypeLabel(classID, subClassID, itemSubType, equipLoc)
			local effLvl
			if reqLvl > 0 then
				effLvl = reqLvl
			elseif iLvl > 0 then
				effLvl = math.max(1, iLvl - 5)
			else
				effLvl = dinfo.lo or 0
			end
			rec = {
				itemID = itemID,
				name = name,
				nameLow = name:lower(),
				icon = (icon and not issecretvalue(icon)) and icon or 134400,
				equipLoc = equipLoc,
				slotKey = slotKey,
				classID = classID,
				subClassID = subClassID or 0,
				itemType = (type(itemType) == "string" and not issecretvalue(itemType)) and itemType or "",
				subLabel = subClean,
				iLvl = iLvl,
				reqLvl = reqLvl,
				effLvl = effLvl,
				clsMask = clsMask,
				instID = instID,
				dungKey = dinfo.key,
				dungName = dinfo.name,
				dungPin = dinfo.pin or 0,
				dungZoneMap = dinfo.zoneMap,
				dungLo = dinfo.lo or 0,
				dungRaid = dinfo.raid == true,
				isBoe = isBoe == true,
				bosses = {},
				seenBoss = {},
				rate10 = rate10 or 0,
			}
			perInstItem[key] = rec
			rawOrder[#rawOrder + 1] = rec
		else
			if (rate10 or 0) > (rec.rate10 or 0) then
				rec.rate10 = rate10
			end
			if isBoe then
				rec.isBoe = true
			end
		end
		if type(bossName) == "string" and bossName ~= "" and not rec.seenBoss[bossName] then
			rec.seenBoss[bossName] = true
			rec.bosses[#rec.bosses + 1] = bossName
		end
	end

	-- 1. Boss drops (`D.bossDrops[instID][bossName]`)
	if D.bossDrops then
		local instIDs = {}
		for instID in pairs(D.bossDrops) do
			if type(instID) == "number" then instIDs[#instIDs + 1] = instID end
		end
		table.sort(instIDs)
		for _, instID in ipairs(instIDs) do
			local instTbl = D.bossDrops[instID]
			local bNames = {}
			for bName in pairs(instTbl) do
				if type(bName) == "string" then bNames[#bNames + 1] = bName end
			end
			table.sort(bNames)
			for _, bName in ipairs(bNames) do
				local flat = instTbl[bName]
				if type(flat) == "table" then
					for k = 1, #flat, 2 do
						AddRecord(instID, flat[k], flat[k + 1] or 0, bName, false)
					end
				end
			end
		end
	end

	-- 2. Dungeon BoE / Trash drops (`D.dungeonBoe[instID]`)
	if D.dungeonBoe then
		local instIDs = {}
		for instID in pairs(D.dungeonBoe) do
			if type(instID) == "number" then instIDs[#instIDs + 1] = instID end
		end
		table.sort(instIDs)
		for _, instID in ipairs(instIDs) do
			local flat = D.dungeonBoe[instID]
			if type(flat) == "table" then
				for k = 1, #flat, 2 do
					AddRecord(instID, flat[k], flat[k + 1] or 0, nil, true)
				end
			end
		end
	end

	for _, rec in ipairs(rawOrder) do
		local slotSpec = SLOT_BY_KEY[rec.slotKey]
		local nb = #rec.bosses
		local sourceLabel, primaryBoss
		if nb == 0 then
			sourceLabel = "BoE"
			primaryBoss = nil
		elseif nb == 1 then
			sourceLabel = rec.bosses[1]
			primaryBoss = rec.bosses[1]
		elseif nb == 2 then
			sourceLabel = rec.bosses[1] .. ", " .. rec.bosses[2]
			primaryBoss = rec.bosses[1]
		else
			sourceLabel = ("Shared Bosses (%d)"):format(nb)
			primaryBoss = rec.bosses[1]
		end
		local allBossTxt = nb > 0 and table.concat(rec.bosses, " ") or "boe trash zone drop"
		local boeTags = (nb == 0 or rec.isBoe) and " boe bind on equip trash" or " boss"
		local wSpec = (rec.classID == WEAPON_CLASS_ID) and WEAPON_SUB_BY_ID[rec.subClassID] or nil
		local hay = (
			rec.name .. " " .. rec.dungName .. " " .. allBossTxt .. boeTags .. " "
			.. (slotSpec and (slotSpec.title .. " " .. slotSpec.tags) or "") .. " "
			.. (wSpec and (wSpec.title .. " " .. wSpec.tags .. " ") or "")
			.. rec.subLabel .. " " .. rec.itemType
		):lower()

		rec.sourceLabel = sourceLabel
		rec.sourceLow = (sourceLabel .. " " .. rec.dungName):lower()
		rec.primaryBoss = primaryBoss
		rec.isBoeOnly = nb == 0
		rec.haystack = hay
		rec.seenBoss = nil
		state.entries[#state.entries + 1] = rec
	end
end

local function ItemMatchesClass(entry, classKey)
	if not classKey or classKey == "ALL" then return true end
	local cd = CLASS_BY_KEY[classKey]
	if not cd then return true end
	if entry.clsMask and entry.clsMask > 0 and not HasBit(entry.clsMask, cd.bit) then
		return false
	end
	if entry.classID == ARMOR_CLASS_ID then
		if entry.equipLoc == "INVTYPE_CLOAK" then
			return true
		end
		if entry.subClassID == 0 then
			if entry.equipLoc == "INVTYPE_HOLDABLE" then
				return CLASS_HOLDABLE[classKey] == true
			end
			return true
		end
		local allowed = CLASS_ARMOR_SUB[classKey]
		return (allowed and allowed[entry.subClassID] == true) == true
	elseif entry.classID == WEAPON_CLASS_ID then
		local allowed = CLASS_WEAPON_SUB[classKey]
		return (allowed and allowed[entry.subClassID] == true) == true
	end
	return false
end

local function HydrateState()
	if state.hydrated or not ns.db then return end
	state.hydrated = true
	local savedCls = ns.db.itemsClass
	if type(savedCls) == "string" and CLASS_BY_KEY[savedCls] then
		state.selectedClass = savedCls
	else
		state.selectedClass = PlayerClassKey()
	end
	local savedDung = ns.db.itemsDungeon
	if type(savedDung) == "string" and savedDung ~= "" then
		state.selectedDungeon = savedDung
	else
		state.selectedDungeon = "__all__"
	end
	local savedSort = ns.db.itemsSort
	if savedSort == "lvl" or savedSort == "name" or savedSort == "source" or savedSort == "drop" then
		state.sortMode = savedSort
	else
		state.sortMode = "lvl"
	end
	if ns.db.itemsSortAsc ~= nil then
		state.sortAsc = ns.db.itemsSortAsc == true
	else
		state.sortAsc = true
	end
end

---------------------------------------------------------------------------
-- State Accessors & Controllers (`Items` Tab)
---------------------------------------------------------------------------
function ns.DungeonItemsClass()
	HydrateState()
	return state.selectedClass or "ALL"
end

function ns.SetDungeonItemsClass(classKey, silent, skipRefresh)
	HydrateState()
	if not CLASS_BY_KEY[classKey] then classKey = "ALL" end
	if state.selectedClass == classKey then return false end
	state.selectedClass = classKey
	if ns.db then ns.db.itemsClass = classKey end
	if not silent and ns.Sound then
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	if not skipRefresh then
		ui.scrollPx = 0
		if ns.OnLayerChanged then ns.OnLayerChanged() end
	end
	return true
end

function ns.DungeonItemsDungeon()
	HydrateState()
	return state.selectedDungeon or "__all__"
end

function ns.DungeonItemsDungeonState()
	HydrateState()
	local dk = state.selectedDungeon or "__all__"
	if dk == "__all__" then
		return "__all__", "All Dungeons & Raids"
	end
	local all = ns.AllDungeons and ns.AllDungeons() or {}
	for _, d in ipairs(all) do
		if d.key == dk then
			local hi = (d.hi and d.hi > 0) and d.hi or d.lo
			local range = (d.lo and d.lo > 0) and ((d.lo == hi) and tostring(d.lo) or (d.lo .. "-" .. hi)) or nil
			local prefix = d.raid and "Raid: " or "Dungeon: "
			return dk, prefix .. (d.name or "Dungeon") .. (range and (" (" .. range .. ")") or "")
		end
	end
	if #all > 0 then
		state.selectedDungeon = "__all__"
		if ns.db then ns.db.itemsDungeon = nil end
	end
	return "__all__", "All Dungeons & Raids"
end

function ns.SelectDungeonItemsDungeon(dungKey, silent, skipRefresh)
	HydrateState()
	local target = (type(dungKey) == "string" and dungKey ~= "" and dungKey ~= "__all__") and dungKey or "__all__"
	if state.selectedDungeon == target then return false end
	state.selectedDungeon = target
	if ns.db then ns.db.itemsDungeon = target ~= "__all__" and target or nil end
	if not silent and ns.Sound then
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	if not skipRefresh then
		ui.scrollPx = 0
		if ns.OnLayerChanged then ns.OnLayerChanged() end
	end
	return true
end

function ns.DungeonItemsSort()
	HydrateState()
	return state.sortMode or "lvl", state.sortAsc ~= false
end

function ns.ToggleDungeonItemsSort(mode)
	HydrateState()
	if mode ~= "lvl" and mode ~= "name" and mode ~= "source" and mode ~= "drop" then
		mode = "lvl"
	end
	if state.sortMode == mode then
		state.sortAsc = not state.sortAsc
	else
		state.sortMode = mode
		state.sortAsc = (mode ~= "drop")
	end
	if ns.db then
		ns.db.itemsSort = state.sortMode
		ns.db.itemsSortAsc = state.sortAsc
	end
	if ns.Sound then ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON") end
	if ns.OnLayerChanged then ns.OnLayerChanged() end
end

function ns.ItemsSearchText()
	return state.query or ""
end

function ns.SetItemsSearch(text)
	local clean = type(text) == "string" and text:lower():match("^%s*(.-)%s*$") or ""
	if clean ~= state.query then
		wipe(state.searchFold)
		state.revealKey = nil
	end
	state.query = clean
end

function ns.ToggleDungeonItemsSection(foldKind, slotKey, subKey, wasClosed, isSearching)
	if type(slotKey) ~= "string" or slotKey == "" then return end
	local store
	if isSearching then
		store = state.searchFold
	else
		if not ns.db then return end
		if type(ns.db.zoneFold) ~= "table" then ns.db.zoneFold = {} end
		store = ns.db.zoneFold
	end
	local opening = wasClosed == true
	if foldKind == "slot" then
		local pfx = isSearching and "" or "ditem:slot:"
		if opening then
			for _, sd in ipairs(SLOT_DEFS) do store[pfx .. sd.key] = true end
			store[pfx .. slotKey] = false
			state.revealKey = "ditem:slot:" .. slotKey
		else
			store[pfx .. slotKey] = true
		end
	elseif foldKind == "wsub" and type(subKey) == "string" and subKey ~= "" then
		local pfx = (isSearching and "sub:" or "ditem:wsub:") .. slotKey .. ":"
		if opening then
			local wDefs = WEAPON_SUB_DEFS[slotKey]
			if wDefs then
				for _, wd in ipairs(wDefs) do store[pfx .. wd.key] = true end
			end
			store[pfx .. "other"] = true
			store[pfx .. subKey] = false
			state.revealKey = "ditem:wsub:" .. slotKey .. ":" .. subKey
		else
			store[pfx .. subKey] = true
		end
	end
end

function ns.ItemsSearchCount()
	return state.matchCount or 0
end

local function RunPrefetchStep(gen)
	if gen ~= state.prefetchGen then return end
	if not (ui.panel and ui.panel:IsVisible() and ns.db and ns.db.panelTab == "items") then
		wipe(state.prefetchQueue)
		state.prefetchIdx = 1
		return
	end
	local sent = 0
	while state.prefetchIdx <= #state.prefetchQueue and sent < PREFETCH_BATCH do
		local iid = state.prefetchQueue[state.prefetchIdx]
		state.prefetchIdx = state.prefetchIdx + 1
		if ns.RequestItemData and ns.RequestItemData(iid) then
			sent = sent + 1
		end
	end
	if state.prefetchIdx <= #state.prefetchQueue then
		C_Timer.After(PREFETCH_STEP, function()
			RunPrefetchStep(gen)
		end)
	end
end

function ns.QueueVisibleDungeonItems(ids)
	if type(ids) ~= "table" or #ids == 0 then
		if #state.prefetchQueue > 0 then
			state.prefetchGen = state.prefetchGen + 1
			wipe(state.prefetchQueue)
			state.prefetchIdx = 1
		end
		return
	end
	local same = (#ids == #state.prefetchQueue)
	if same then
		for i = 1, #ids do
			if ids[i] ~= state.prefetchQueue[i] then
				same = false
				break
			end
		end
	end
	if same then return end
	state.prefetchGen = state.prefetchGen + 1
	local gen = state.prefetchGen
	wipe(state.prefetchQueue)
	for i = 1, #ids do
		state.prefetchQueue[i] = ids[i]
	end
	state.prefetchIdx = 1
	C_Timer.After(PREFETCH_DELAY, function()
		RunPrefetchStep(gen)
	end)
end

---------------------------------------------------------------------------
-- Matching, Sorting & Slot-Categorized View-Model Builder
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

local function CompareDirected(a, b, asc)
	if a == b then return nil end
	if asc then return a < b else return a > b end
end

local function SortSlotEntries(list, mode, asc)
	if #list < 2 then return end
	table.sort(list, function(a, b)
		if a == b then return false end
		if mode == "name" then
			local nc = CompareDirected(a.nameLow, b.nameLow, asc)
			if nc ~= nil then return nc end
		elseif mode == "source" then
			local ba, bb = a.isBoeOnly, b.isBoeOnly
			if ba ~= bb then
				if asc then return not ba else return ba end
			end
			local sc = CompareDirected(a.sourceLow, b.sourceLow, asc)
			if sc ~= nil then return sc end
		elseif mode == "drop" then
			local da = a.rate10 or 0
			local db = b.rate10 or 0
			local za, zb = da <= 0, db <= 0
			if za ~= zb then return not za end
			local dc = CompareDirected(da, db, asc)
			if dc ~= nil then return dc end
		else
			-- Level sort: effective equip/item level primary, itemLevel secondary (separates Lv 60 MC/BWL/AQ40 cleanly)
			local la = a.effLvl or 0
			local lb = b.effLvl or 0
			local za, zb = la <= 0, lb <= 0
			if za ~= zb then return not za end
			local lc = CompareDirected(la, lb, asc)
			if lc ~= nil then return lc end
			local ia = a.iLvl or 0
			local ib = b.iLvl or 0
			local ic = CompareDirected(ia, ib, asc)
			if ic ~= nil then return ic end
		end
		if a.nameLow ~= b.nameLow then return a.nameLow < b.nameLow end
		if a.dungName ~= b.dungName then return a.dungName < b.dungName end
		if a.itemID ~= b.itemID then return a.itemID < b.itemID end
		return (a.instID or 0) < (b.instID or 0)
	end)
end

function ns.BuildDungeonItemsTabItems()
	HydrateState()
	BuildCatalog()
	local items = ui.items
	local clsKey = state.selectedClass or "ALL"
	local dungKey = select(1, ns.DungeonItemsDungeonState()) or "__all__"
	local mode = state.sortMode or "lvl"
	local asc = state.sortAsc ~= false
	local q = state.query or ""
	local words = ParseWords(q)
	local searching = #words > 0
	local singleDung = dungKey ~= "__all__"

	local bySlot = {}
	local totalMatched = 0
	for _, e in ipairs(state.entries) do
		if (not singleDung or e.dungKey == dungKey)
			and ItemMatchesClass(e, clsKey)
			and (not searching or MatchesAll(e.haystack, words)) then
			local bucket = bySlot[e.slotKey]
			if not bucket then
				bucket = {}
				bySlot[e.slotKey] = bucket
			end
			bucket[#bucket + 1] = e
			totalMatched = totalMatched + 1
		end
	end
	state.matchCount = totalMatched

	if totalMatched == 0 then
		local cd = CLASS_BY_KEY[clsKey]
		local clsName = (cd and cd.key ~= "ALL") and cd.label or "All Classes"
		items[#items + 1] = {
			kind = "note",
			title = "No matching dungeon items",
			sub = searching
				and ("No %s items matched \"%s\". Try another class, dungeon, or search term."):format(clsName, q)
				or ("No %s items found in this dungeon filter. Pick All Dungeons & Raids or another class above."):format(clsName),
		}
		return "items:" .. clsKey .. ":" .. dungKey .. ":" .. q
	end

	local fold = (ns.db and ns.db.zoneFold) or {}
	local defaultClosed = not searching
	local openSlotSeen = false
	local wantReveal = state.revealKey
	state.revealKey = nil
	for _, sd in ipairs(SLOT_DEFS) do
		local bucket = bySlot[sd.key]
		if bucket and #bucket > 0 then
			local fkey = "ditem:slot:" .. sd.key
			local closed
			if searching then
				closed = state.searchFold[sd.key] == true
			elseif fold[fkey] ~= nil then
				closed = fold[fkey] == true
			else
				closed = defaultClosed
			end
			if not searching and not closed then
				if openSlotSeen then
					closed = true
				else
					openSlotSeen = true
				end
			end
			local secIdx = #items + 1
			items[secIdx] = {
				kind = "zsec",
				key = fkey,
				ditemFold = "slot",
				ditemSlot = sd.key,
				ditemSearching = searching,
				pinTop = wantReveal == fkey,
				title = sd.title,
				n = tostring(#bucket),
				closed = closed,
			}
			if wantReveal == fkey then
				ui.revealItemIdx = secIdx
			end
			if not closed then
				local wDefs = WEAPON_SUB_DEFS[sd.key]
				if wDefs then
					local subMap = {}
					local otherList = nil
					for _, e in ipairs(bucket) do
						local wd = WEAPON_SUB_BY_ID[e.subClassID]
						if wd and wd.slot == sd.key then
							local lst = subMap[e.subClassID]
							if not lst then
								lst = {}
								subMap[e.subClassID] = lst
							end
							lst[#lst + 1] = e
						else
							otherList = otherList or {}
							otherList[#otherList + 1] = e
						end
					end
					local activeSubs = {}
					for _, wd in ipairs(wDefs) do
						local lst = subMap[wd.sub]
						if lst and #lst > 0 then
							activeSubs[#activeSubs + 1] = { key = wd.key, title = wd.title, list = lst }
						end
					end
					if otherList and #otherList > 0 then
						activeSubs[#activeSubs + 1] = { key = "other", title = "Other Weapons", list = otherList }
					end
					local subDefaultClosed = (not searching) and (#activeSubs > 1)
					local openSubSeen = false
					for _, sub in ipairs(activeSubs) do
						local subFoldKey = "ditem:wsub:" .. sd.key .. ":" .. sub.key
						local subSearchKey = "sub:" .. sd.key .. ":" .. sub.key
						local subClosed
						if searching then
							subClosed = state.searchFold[subSearchKey] == true
						elseif fold[subFoldKey] ~= nil then
							subClosed = fold[subFoldKey] == true
						else
							subClosed = subDefaultClosed
						end
						if not searching and not subClosed then
							if openSubSeen then
								subClosed = true
							else
								openSubSeen = true
							end
						end
						local subIdx = #items + 1
						items[subIdx] = {
							kind = "zsub",
							key = subFoldKey,
							ditemFold = "wsub",
							ditemSlot = sd.key,
							ditemSub = sub.key,
							ditemSearching = searching,
							pinTop = wantReveal == subFoldKey,
							title = sub.title,
							n = #sub.list,
							closed = subClosed,
						}
						if wantReveal == subFoldKey then
							ui.revealItemIdx = subIdx
						end
						if not subClosed then
							SortSlotEntries(sub.list, mode, asc)
							items[#items + 1] = {
								kind = "icols",
								slotKey = sd.key .. ":" .. sub.key,
							}
							for idx, e in ipairs(sub.list) do
								items[#items + 1] = {
									kind = "ditem",
									itemID = e.itemID,
									entry = e,
									rowIdx = idx,
									singleDung = singleDung,
								}
							end
						end
					end
				else
					SortSlotEntries(bucket, mode, asc)
					items[#items + 1] = {
						kind = "icols",
						slotKey = sd.key,
					}
					for idx, e in ipairs(bucket) do
						items[#items + 1] = {
							kind = "ditem",
							itemID = e.itemID,
							entry = e,
							rowIdx = idx,
							singleDung = singleDung,
						}
					end
				end
			end
		end
	end

	return "items:" .. clsKey .. ":" .. dungKey .. ":" .. q
end

---------------------------------------------------------------------------
-- Tooltips & Click Actions (Map Jump, Boss Highlight, Chat Link)
---------------------------------------------------------------------------
function ns.ShowDungeonItemTooltip(owner, item)
	local e = item and item.entry
	if not (owner and e) then return end
	local name, hex, _, _, link, typeLabel, liveILvl, liveReq, liveBind = ns.ItemDisplay(e.itemID, false)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if link and GameTooltip.SetHyperlink then
		GameTooltip:SetHyperlink(link)
	else
		local dispName = (type(name) == "string" and name ~= "") and name or e.name or ("Item #" .. tostring(e.itemID))
		GameTooltip:AddLine(("|c%s%s|r"):format(hex or "ffe8d8a8", dispName), 1, 1, 1, true)
		local slotSpec = SLOT_BY_KEY[e.slotKey]
		local subLine = (type(typeLabel) == "string" and typeLabel ~= "") and typeLabel
			or ((slotSpec and slotSpec.title or "") .. (e.subLabel ~= "" and (" - " .. e.subLabel) or ""))
		if subLine ~= "" then
			GameTooltip:AddLine(subLine, 0.85, 0.85, 0.88)
		end
		if ns.ItemLoadFailed and ns.ItemLoadFailed(e.itemID) then
			GameTooltip:AddLine("Full item stats not yet available on server.", 0.65, 0.65, 0.70)
		else
			GameTooltip:AddLine("Loading full item stats...", 0.68, 0.78, 0.90)
		end
	end
	GameTooltip:AddLine(" ")
	local pctTxt = (e.rate10 and e.rate10 > 0 and ns.FormatDropPct) and ns.FormatDropPct(e.rate10) or nil
	local isLiveBoe = liveBind == 2
	if e.isBoeOnly then
		local src = "|cff59ff73BoE Drop|r - |cffd2a6ff" .. (e.dungName or "Dungeon") .. "|r"
		if pctTxt then src = src .. (" |cffffd200(%s)|r"):format(pctTxt) end
		GameTooltip:AddLine(src, 1, 1, 1, true)
		GameTooltip:AddLine("Trash / Zone BoE drop inside this dungeon.", 0.78, 0.86, 0.80, true)
	else
		local bossList = table.concat(e.bosses, ", ")
		local boeSuffix = (e.isBoe or isLiveBoe) and " |cff59ff73[BoE]|r" or ""
		local src = "|cffffd200Boss:|r |cffe8ecf2" .. bossList .. "|r" .. boeSuffix
		if pctTxt then src = src .. (" |cffffd200(%s)|r"):format(pctTxt) end
		GameTooltip:AddLine(src, 1, 1, 1, true)
		GameTooltip:AddLine("Dungeon: |cffd2a6ff" .. (e.dungName or "") .. "|r", 0.90, 0.90, 0.94, true)
	end
	local showReq = liveReq or (e.reqLvl and e.reqLvl > 0 and e.reqLvl) or nil
	local showILvl = liveILvl or (e.iLvl and e.iLvl > 0 and e.iLvl) or nil
	if showReq or showILvl then
		local parts = {}
		if showReq then parts[#parts + 1] = "Req Lvl " .. tostring(showReq) end
		if showILvl then parts[#parts + 1] = "Item Lvl " .. tostring(showILvl) end
		GameTooltip:AddLine(table.concat(parts, "  -  "), 0.75, 0.80, 0.86)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(
		e.primaryBoss and "Click: open dungeon map & boss  -  Shift-click: link item"
			or "Click: open dungeon map  -  Shift-click: link item",
		0.5, 0.8, 1
	)
	GameTooltip:Show()
	if IsModifiedClick and IsModifiedClick("COMPAREITEMS") and GameTooltip_ShowCompareItem then
		GameTooltip_ShowCompareItem(GameTooltip)
	end
end

function ns.ClickDungeonItemRow(item)
	local e = item and item.entry
	if not e then return end
	if IsModifiedClick and IsModifiedClick("CHATLINK") then
		local _, _, _, _, link = ns.ItemDisplay(e.itemID)
		local insertLink = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
		if link and insertLink and insertLink(link) then return end
	end
	if ns.Sound then ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON") end
	local dungShown = ns.IsDungeonViewShown and ns.IsDungeonViewShown() == true
	if dungShown and ui.dungeonOpenName then
		local openKey = ns.NormDungKey and ns.NormDungKey(ui.dungeonOpenName) or ui.dungeonOpenName:lower()
		if openKey == e.dungKey or ui.dungeonOpenName == e.dungName then
			if e.primaryBoss and ns.FocusDungeonBoss then
				ns.FocusDungeonBoss(e.primaryBoss)
			end
			return
		end
	end
	local opened = false
	local hasMap = (not ns.HasDungeonMap) or (ns.HasDungeonMap(e.instID, e.dungName) == true)
	if hasMap then
		if e.primaryBoss and ns.OpenDungeonBoss then
			if ns.BeforeOpenDungeonMap then
				ns.BeforeOpenDungeonMap(e.dungPin ~= 0 and e.dungPin or nil, e.dungName)
			end
			opened = ns.OpenDungeonBoss(e.instID, e.dungName, e.primaryBoss) == true
			if not opened and ns.CancelOpenDungeonMap then
				ns.CancelOpenDungeonMap()
			end
		elseif ns.OpenDungeonView then
			if ns.BeforeOpenDungeonMap then
				ns.BeforeOpenDungeonMap(e.dungPin ~= 0 and e.dungPin or nil, e.dungName)
			end
			opened = ns.OpenDungeonView(e.instID, e.dungName, true) == true
			if not opened and ns.CancelOpenDungeonMap then
				ns.CancelOpenDungeonMap()
			end
		end
	end
	if not opened then
		if ns.CloseDungeonView then ns.CloseDungeonView(true) end
		if ns.Calibrate then ns.Calibrate() end
		if e.dungPin and e.dungPin ~= 0 and ns.ShowPinMap then
			ns.ShowPinMap(e.dungPin, true, false)
		elseif e.dungZoneMap and ns.ShowZoneMap then
			ns.ShowZoneMap(e.dungZoneMap, true)
		end
	elseif ns.RefreshControls then
		ns.RefreshControls()
	end
end
