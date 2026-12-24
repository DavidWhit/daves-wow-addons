-- daves_plater / Core.lua
-- Namespace, full Plater-parity SavedVariables defaults, named Profiles & Presets,
-- plain-text Export/Import, helpers, PLAYER_LOGIN announcement, and /dplater slash commands.

local ADDON, ns = ...

ns.ADDON = ADDON
ns.TITLE = "Dave's Plater"
ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "0.2.9"

ns.DEFAULTS = {
	enabled = true,
	combatOnlyEnemies = false,

	-- Global bar & appearance
	barTexture = "bar_brass",
	castBarTexture = "bar_gloss",
	borderStyle = "1px", -- "1px", "2px", "brass"
	barBgAlpha = 0.88,
	smoothBars = true,
	cutawayEnabled = true,
	showHealAbsorb = true,

	-- Enemy NPC settings
	enemyNpc = {
		width = 148,
		height = 14,
		minionScale = 0.78,
		nameSize = 11,
		namePos = "top", -- "top", "inside_left", "inside_center", "bottom"
		healthTextMode = "percent", -- "off", "percent", "short", "both", "missing"
		healthTextPos = "right", -- "right", "center", "left"
		healthTextSize = 10,
		showLevel = true,
		hideMaxLevel = false,
		levelSize = 10,
		showClassification = true,
		showQuestIcon = true,
		showRaidIcon = true,
		raidIconPos = "top", -- "top", "left", "right"
		raidIconSize = 20,
	},

	-- Enemy Player settings
	enemyPlayer = {
		width = 152,
		height = 15,
		classColorBar = true,
		classColorName = false,
		showGuild = false,
		hideRealm = true,
		nameSize = 11,
		healthTextMode = "percent",
		healthTextSize = 10,
	},

	-- Friendly NPC & Player settings
	friendlyNpc = {
		mode = "nameonly", -- "nameonly", "bar", "hide"
		width = 132,
		height = 10,
		nameSize = 11,
		showQuestIcon = true,
	},
	friendlyPlayer = {
		mode = "nameonly", -- "nameonly", "bar", "hide"
		width = 136,
		height = 11,
		classColorName = true,
		classColorBar = true,
		highlightParty = true,
		showGuild = false,
		hideRealm = true,
		nameSize = 11,
	},

	-- Target, Focus & Mouseover
	targetScale = 1.12,
	targetHeightBoost = 2,
	targetIndicator = "both", -- "both", "arrows", "border", "glow", "none"
	nonTargetAlpha = 0.74,
	focusHighlight = true,
	mouseoverHighlight = true,
	mouseoverAlpha = 0.24,

	-- Typography
	font = "barlow_bold",
	fontOutline = "OUTLINE",
	fontShadow = true,

	-- Threat & Execute
	threatEnabled = true,
	threatRole = "auto", -- "auto", "tank", "dps"
	threatMode = "bar", -- "bar", "border"
	neutralCombatThreat = true,
	executeEnabled = true,
	executePercent = 20,
	executeTick = true,

	-- Cast Bar
	castEnabled = true,
	castHeight = 11,
	castWidthDelta = 0,
	castOffsetY = -2,
	castIconSide = "left", -- "left", "right", "none"
	castFontSize = 9,
	castTimerMode = "remaining", -- "remaining", "both", "elapsed", "off"
	castShowSpark = true,
	castShowTarget = true,
	castTargetOnly = false,
	castHideFriendly = true,
	castImportantGlow = true,

	-- Dual-Row Buffs & Debuffs (Auras)
	aurasEnabled = true,
	auraWidth = 22,
	auraHeight = 18,
	auraSpacing = 3,
	auraAnchor = "top_center", -- "top_left", "top_center", "top_right", "bottom"
	auraGrowth = "center", -- "left", "right", "center"
	auraMaxDebuffs = 6,
	auraMaxBuffs = 4,
	auraShowPlayerDebuffs = true,
	auraShowCC = true,
	auraCCScale = 1.20,
	auraShowStealable = true,
	auraShowImportantBuffs = true,
	auraShowFriendlyDebuffs = false,
	auraShowTimers = true,
	auraTimerSize = 10,
	auraStackSize = 9,
	auraDispelBorder = true,
	auraBlacklist = {}, -- [lowerNameOrId] = true
	auraWhitelist = {}, -- [lowerNameOrId] = true

	-- Custom per-NPC & per-Cast Color Overrides (Plater signature feature)
	customNpcColors = {},  -- [npcIdOrLowerName] = { r, g, b, label }
	customCastColors = {}, -- [spellIdOrLowerName] = { r, g, b, label }

	-- WoW: Forever Nameplate CVars
	cvarsApply = true,
	cvarStacking = true,
	cvarOverlapH = 0.80,
	cvarOverlapV = 1.10,
	cvarMaxDistance = 41,
	cvarTopInset = 0.08,
	cvarBottomInset = 0.10,
	cvarShowAll = true,
	cvarShowEnemies = true,
	cvarShowEnemyMinions = true,
	cvarShowEnemyMinus = true,
	cvarShowFriendlyPlayers = false,
	cvarShowFriendlyNpcs = false,
	cvarShowFriendlyMinions = false,
	cvarShowSelf = false,
	cvarShowOffscreen = false,

	-- Options Window Chrome (matches daves_sack Look & Scale)
	windowScale = 1.0,
	backgroundStyle = "dark",
	backgroundAlpha = 0.80,

	-- Color Palette
	colors = {
		tankAggro = { 0.20, 0.78, 0.36 },
		tankOffTank = { 0.36, 0.64, 0.94 },
		tankTransition = { 0.96, 0.74, 0.16 },
		tankNoAggro = { 0.94, 0.20, 0.20 },
		dpsAggro = { 0.94, 0.20, 0.20 },
		dpsTransition = { 0.96, 0.62, 0.14 },
		hostile = { 0.86, 0.20, 0.20 },
		neutral = { 0.92, 0.78, 0.20 },
		friendly = { 0.24, 0.78, 0.34 },
		partyMember = { 0.32, 0.78, 0.98 },
		tapped = { 0.48, 0.48, 0.50 },
		barBg = { 0.06, 0.06, 0.08 },
		barBorder = { 0.03, 0.03, 0.04 },
		nameText = { 0.98, 0.96, 0.90 },
		hpText = { 1.00, 1.00, 1.00 },
		guildText = { 0.76, 0.78, 0.84 },
		healPred = { 0.18, 0.82, 0.56 },
		absorbShield = { 0.75, 0.88, 1.00 },
		castInterruptible = { 0.94, 0.68, 0.16 },
		castUninterruptible = { 0.60, 0.62, 0.66 },
		castChannel = { 0.28, 0.72, 0.94 },
		castImportant = { 1.00, 0.88, 0.26 },
		castText = { 1.00, 1.00, 1.00 },
		castBg = { 0.08, 0.08, 0.10 },
		auraCC = { 0.96, 0.78, 0.24 },
		auraBuff = { 0.36, 0.78, 1.00 },
		auraDebuff = { 0.05, 0.05, 0.06 },
		executeGlow = { 1.00, 0.34, 0.08 },
		targetBorder = { 0.95, 0.80, 0.36 },
		focusBorder = { 0.68, 0.42, 0.98 },
		cutaway = { 0.96, 0.92, 0.84 },
	},
}

---------------------------------------------------------------------------
-- Pure Helpers
---------------------------------------------------------------------------
function ns.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function ns.IsNotSecret(v)
	return v ~= nil and not (issecretvalue and issecretvalue(v))
end

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cffe8c254" .. ns.TITLE .. ":|r " .. tostring(msg))
end

function ns.Sound(key)
	if PlaySound and SOUNDKIT and SOUNDKIT[key] then
		PlaySound(SOUNDKIT[key])
	end
end

local function DeepCopy(val)
	if type(val) ~= "table" then return val end
	local out = {}
	for k, v in pairs(val) do
		out[k] = DeepCopy(v)
	end
	return out
end
ns.DeepCopy = DeepCopy

function ns.CopyDefaults(dst, src)
	if type(dst) ~= "table" then dst = {} end
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then
				dst[k] = DeepCopy(v)
			else
				ns.CopyDefaults(dst[k], v)
			end
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

---------------------------------------------------------------------------
-- Built-in Presets & Profile Management (Default, Mythic, Raid, PvP, Compact)
---------------------------------------------------------------------------
ns.PRESETS = {
	{ key = "Default", label = "Default (Dave Brass)", patch = {} },
	{
		key = "Mythic",
		label = "Dungeon / Mythic",
		patch = {
			enemyNpc = { width = 160, height = 16, healthTextMode = "both" },
			castHeight = 13,
			castImportantGlow = true,
			auraWidth = 24,
			auraHeight = 19,
			auraMaxDebuffs = 8,
			cvarStacking = true,
			cvarOverlapV = 1.20,
			threatEnabled = true,
		},
	},
	{
		key = "Raid",
		label = "Raid (Clean)",
		patch = {
			enemyNpc = { width = 144, height = 13, minionScale = 0.72, healthTextMode = "percent" },
			friendlyPlayer = { mode = "nameonly" },
			friendlyNpc = { mode = "hide" },
			nonTargetAlpha = 0.62,
			castTargetOnly = false,
			auraMaxDebuffs = 5,
			cvarStacking = true,
		},
	},
	{
		key = "PvP",
		label = "PvP / Arena",
		patch = {
			enemyPlayer = { width = 166, height = 17, classColorBar = true, showGuild = false, hideRealm = true },
			friendlyPlayer = { mode = "bar", width = 138, height = 10, classColorBar = true },
			auraShowCC = true,
			auraCCScale = 1.35,
			auraShowStealable = true,
			castHeight = 13,
			targetScale = 1.16,
		},
	},
	{
		key = "Compact",
		label = "Compact Minimal",
		patch = {
			barTexture = "bar_flat",
			enemyNpc = { width = 124, height = 10, nameSize = 10, healthTextSize = 9, showLevel = false },
			castHeight = 9,
			auraWidth = 18,
			auraHeight = 15,
			targetScale = 1.08,
			targetIndicator = "border",
		},
	},
}

local function ApplyPatch(dst, patch)
	for k, v in pairs(patch) do
		if type(v) == "table" and type(dst[k]) == "table" then
			ApplyPatch(dst[k], v)
		else
			dst[k] = DeepCopy(v)
		end
	end
end

local function MigrateLegacyV1(root)
	-- Seamlessly migrate v0.1.0 flat DB into v0.2.0 profile structure
	if type(root.profiles) == "table" then return end
	local legacy = {}
	for k, v in pairs(root) do
		legacy[k] = v
	end
	wipe(root)
	local def = ns.CopyDefaults(legacy, ns.DEFAULTS)
	if legacy.width then def.enemyNpc.width = legacy.width end
	if legacy.height then def.enemyNpc.height = legacy.height end
	if legacy.healthTextMode then def.enemyNpc.healthTextMode = legacy.healthTextMode end
	if legacy.showFriendlyHealth == true then
		def.friendlyPlayer.mode = "bar"
		def.friendlyNpc.mode = "bar"
	end
	root.profiles = { Default = def }
	root.defaultProfile = "Default"
end

function ns.GetProfileNames()
	local names = {}
	if daves_platerDB and type(daves_platerDB.profiles) == "table" then
		for k in pairs(daves_platerDB.profiles) do
			names[#names + 1] = k
		end
	end
	table.sort(names)
	return names
end

function ns.GetActiveProfileName()
	return (daves_platerCharDB and daves_platerCharDB.profile) or "Default"
end

local function NotifyProfileChanged()
	if ns.CloseOwnedColorPicker then ns.CloseOwnedColorPicker() end
	if ns.RebuildExecuteCurve then ns.RebuildExecuteCurve() end
	if ns.InvalidateAuraConfig then ns.InvalidateAuraConfig() end
	if ns.ApplyNameplateCVars then ns.ApplyNameplateCVars() end
	if ns.RefreshAllPlates then ns.RefreshAllPlates() end
	if ns.SyncAllBlizzardSettings then ns.SyncAllBlizzardSettings() end
	if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
end

function ns.SelectProfile(name)
	if type(name) ~= "string" or name == "" then return false end
	if not (daves_platerDB and daves_platerDB.profiles and daves_platerDB.profiles[name]) then return false end
	daves_platerCharDB.profile = name
	local rawProf = daves_platerDB.profiles[name]
	local hadBarBorder = type(rawProf.colors) == "table" and rawProf.colors.barBorder ~= nil
	ns.db = ns.CopyDefaults(rawProf, ns.DEFAULTS)
	if not hadBarBorder and ns.db.borderStyle == "brass" then
		ns.db.colors.barBorder = { 0.76, 0.58, 0.22 }
	end
	if ns.NormalizeFontKey then ns.db.font = ns.NormalizeFontKey(ns.db.font) end
	daves_platerDB.profiles[name] = ns.db
	NotifyProfileChanged()
	ns.Print("Switched to profile: " .. name)
	return true
end

function ns.CreateProfile(name, copyFromCurrent)
	name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" or #name > 32 then return false, "Enter a profile name (1-32 chars)." end
	if daves_platerDB.profiles[name] then return false, "Profile already exists." end
	local src = copyFromCurrent and ns.db or ns.DEFAULTS
	daves_platerDB.profiles[name] = ns.CopyDefaults(DeepCopy(src), ns.DEFAULTS)
	return ns.SelectProfile(name)
end

function ns.DeleteProfile(name)
	if name == "Default" then return false, "Cannot delete Default profile." end
	if not (daves_platerDB.profiles and daves_platerDB.profiles[name]) then return false, "Profile not found." end
	daves_platerDB.profiles[name] = nil
	if ns.GetActiveProfileName() == name then
		ns.SelectProfile("Default")
	else
		if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
	end
	ns.Print("Deleted profile: " .. name)
	return true
end

function ns.ApplyPreset(presetKey)
	local found = nil
	for i = 1, #ns.PRESETS do
		if ns.PRESETS[i].key == presetKey then
			found = ns.PRESETS[i]
			break
		end
	end
	if not found then return end
	local profName = ns.GetActiveProfileName()
	local fresh = DeepCopy(ns.DEFAULTS)
	ApplyPatch(fresh, found.patch)
	daves_platerDB.profiles[profName] = fresh
	ns.db = fresh
	NotifyProfileChanged()
	ns.Print("Applied preset '" .. found.label .. "' to profile '" .. profName .. "'.")
end

function ns.ResetDefaults()
	ns.ApplyPreset("Default")
end

function ns.ResetPaletteColors()
	if ns.CloseOwnedColorPicker then ns.CloseOwnedColorPicker() end
	if not ns.db then return end
	ns.db.colors = DeepCopy(ns.DEFAULTS.colors)
	if ns.db.borderStyle == "brass" then
		ns.db.colors.barBorder = { 0.76, 0.58, 0.22 }
	end
	if ns.InvalidateAuraConfig then ns.InvalidateAuraConfig() end
	if ns.ApplyAllPlateStyles then ns.ApplyAllPlateStyles() end
	if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
	ns.Print("Palette colors restored to defaults.")
end

---------------------------------------------------------------------------
-- Compact Safe Export / Import Serializer (Plain Key=Value Lines, Zero loadstring!)
---------------------------------------------------------------------------
local USER_MAP_PARENTS = {
	auraBlacklist = "B",
	auraWhitelist = "B",
	customNpcColors = "C",
	customCastColors = "C",
}

local function EncodeKey(s)
	return tostring(s):gsub("([%%%.%;%=,\r\n])", function(ch)
		return string.format("%%%02X", string.byte(ch))
	end)
end

local function DecodeKey(s)
	return (tostring(s):gsub("%%(%x%x)", function(hex)
		return string.char(tonumber(hex, 16))
	end))
end

local function FlattenProfile(tbl, prefix, out, isUserMap)
	for k, v in pairs(tbl) do
		local ks = isUserMap and EncodeKey(k) or tostring(k)
		if isUserMap or ks:match("^[%w_%-]+$") then
			local path = (prefix ~= "") and (prefix .. "." .. ks) or ks
			local tv = type(v)
			if tv == "boolean" then
				out[#out + 1] = path .. "=" .. (v and "B1" or "B0")
			elseif tv == "number" then
				out[#out + 1] = path .. "=N" .. string.format("%.4g", v)
			elseif tv == "string" then
				local safe = v:gsub("[\r\n;=]", "")
				out[#out + 1] = path .. "=S" .. safe
			elseif tv == "table" then
				if type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number" then
					local lbl = type(v[4]) == "string" and ("," .. v[4]:gsub("[\r\n;=,]", "")) or ""
					out[#out + 1] = string.format("%s=C%.3f,%.3f,%.3f%s", path, v[1], v[2], v[3], lbl)
				else
					FlattenProfile(v, path, out, USER_MAP_PARENTS[k] ~= nil)
				end
			end
		end
	end
end

function ns.ExportProfileString()
	local lines = { "DP2" }
	FlattenProfile(ns.db, "", lines, false)
	table.sort(lines, function(a, b)
		if a == "DP2" then return true end
		if b == "DP2" then return false end
		return a < b
	end)
	return table.concat(lines, ";")
end

local function IsColorTable(v)
	return type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number"
end

function ns.ImportProfileString(raw)
	if type(raw) ~= "string" then return false, "Empty import string." end
	local clean = raw:gsub("^%s+", ""):gsub("%s+$", "")
	if clean:sub(1, 4) ~= "DP2;" then
		return false, "Invalid Dave's Plater profile string (must start with DP2;)."
	end
	local fresh = DeepCopy(ns.DEFAULTS)
	local applied = 0
	local sawBarBorder = false
	for token in clean:sub(5):gmatch("[^;]+") do
		local path, val = token:match("^([^=]+)=(.+)$")
		if path and val then
			local segs = {}
			for s in path:gmatch("[^%.]+") do segs[#segs + 1] = s end
			local tag = val:sub(1, 1)
			local body = val:sub(2)

			if #segs == 2 and USER_MAP_PARENTS[segs[1]] then
				local mapName = segs[1]
				local expectedTag = USER_MAP_PARENTS[mapName]
				local decodedLeaf = DecodeKey(segs[2])
				if decodedLeaf ~= "" and tag == expectedTag then
					if expectedTag == "B" then
						fresh[mapName][decodedLeaf] = (body == "1")
						applied = applied + 1
					elseif expectedTag == "C" then
						local r, g, b, lbl = body:match("^([%d%.%-]+),([%d%.%-]+),([%d%.%-]+),?(.*)$")
						r, g, b = tonumber(r), tonumber(g), tonumber(b)
						if r and g and b then
							r, g, b = ns.Clamp(r, 0, 1), ns.Clamp(g, 0, 1), ns.Clamp(b, 0, 1)
							fresh[mapName][decodedLeaf] = (lbl and lbl ~= "") and { r, g, b, lbl } or { r, g, b }
							applied = applied + 1
						end
					end
				end
			elseif #segs >= 1 and #segs <= 2 then
				local target = fresh
				local defTarget = ns.DEFAULTS
				local valid = true
				for i = 1, #segs - 1 do
					local seg = segs[i]
					if type(defTarget[seg]) ~= "table" or USER_MAP_PARENTS[seg] or IsColorTable(defTarget[seg]) then
						valid = false
						break
					end
					target = target[seg]
					defTarget = defTarget[seg]
				end
				if valid then
					local leaf = segs[#segs]
					local defVal = defTarget[leaf]
					if defVal ~= nil then
						if tag == "B" and type(defVal) == "boolean" then
							target[leaf] = (body == "1")
							applied = applied + 1
						elseif tag == "N" and type(defVal) == "number" then
							local num = tonumber(body)
							if num then target[leaf] = num; applied = applied + 1 end
						elseif tag == "S" and type(defVal) == "string" then
							target[leaf] = body
							applied = applied + 1
						elseif tag == "C" and IsColorTable(defVal) then
							local r, g, b = body:match("^([%d%.%-]+),([%d%.%-]+),([%d%.%-]+)")
							r, g, b = tonumber(r), tonumber(g), tonumber(b)
							if r and g and b then
								target[leaf] = { ns.Clamp(r, 0, 1), ns.Clamp(g, 0, 1), ns.Clamp(b, 0, 1) }
								if segs[1] == "colors" and leaf == "barBorder" then
									sawBarBorder = true
								end
								applied = applied + 1
							end
						end
					end
				end
			end
		end
	end
	if applied == 0 then return false, "No valid settings found in import string." end
	if not sawBarBorder and fresh.borderStyle == "brass" then
		fresh.colors.barBorder = { 0.76, 0.58, 0.22 }
	end
	if ns.NormalizeFontKey then fresh.font = ns.NormalizeFontKey(fresh.font) end
	local profName = ns.GetActiveProfileName()
	daves_platerDB.profiles[profName] = fresh
	ns.db = fresh
	NotifyProfileChanged()
	return true, "Imported " .. applied .. " settings into profile '" .. profName .. "'."
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
ns.events = events

events:SetScript("OnEvent", function(_, event, ...)
	local fn = ns[event]
	if fn then
		fn(ns, ...)
	end
end)

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

function ns:ADDON_LOADED(name)
	if name ~= ADDON then return end
	if type(daves_platerDB) ~= "table" then daves_platerDB = {} end
	MigrateLegacyV1(daves_platerDB)
	if type(daves_platerCharDB) ~= "table" then daves_platerCharDB = {} end
	local profName = daves_platerCharDB.profile or daves_platerDB.defaultProfile or "Default"
	if type(daves_platerDB.profiles[profName]) ~= "table" then
		profName = "Default"
		daves_platerDB.profiles.Default = DeepCopy(ns.DEFAULTS)
	end
	daves_platerCharDB.profile = profName
	if ns.NormalizeFontKey and type(daves_platerDB.profiles) == "table" then
		for _, prof in pairs(daves_platerDB.profiles) do
			if type(prof) == "table" and prof.font ~= nil then
				prof.font = ns.NormalizeFontKey(prof.font)
			end
		end
	end
	local rawProf = daves_platerDB.profiles[profName]
	local hadBarBorder = type(rawProf.colors) == "table" and rawProf.colors.barBorder ~= nil
	ns.db = ns.CopyDefaults(rawProf, ns.DEFAULTS)
	if not hadBarBorder and ns.db.borderStyle == "brass" then
		ns.db.colors.barBorder = { 0.76, 0.58, 0.22 }
	end
	if ns.NormalizeFontKey then ns.db.font = ns.NormalizeFontKey(ns.db.font) end
	daves_platerDB.profiles[profName] = ns.db

	events:UnregisterEvent("ADDON_LOADED")
	if ns.RebuildExecuteCurve then ns.RebuildExecuteCurve() end
	if ns.InitPlates then ns.InitPlates() end
	if ns.InitOptions then ns.InitOptions() end
end

function ns:PLAYER_LOGIN()
	ns.Print("v" .. ns.VERSION .. " loaded (/dplater)")
	if ns.ApplyNameplateCVars then ns.ApplyNameplateCVars() end
	if ns.RefreshAllPlates then ns.RefreshAllPlates() end
end

---------------------------------------------------------------------------
-- Slash Commands & Addon Compartment
---------------------------------------------------------------------------
SLASH_DAVESPLATER1 = "/dplater"
SLASH_DAVESPLATER2 = "/daveplater"
SlashCmdList["DAVESPLATER"] = function(raw)
	local cmd = (raw or ""):match("^%s*(%S*)"):lower()
	if cmd == "" or cmd == "config" or cmd == "options" or cmd == "opt" then
		if ns.ToggleOptionsWindow then ns.ToggleOptionsWindow() end
	elseif cmd == "toggle" then
		ns.db.enabled = not ns.db.enabled
		if ns.RefreshAllPlates then ns.RefreshAllPlates() end
		if ns.SyncAllBlizzardSettings then ns.SyncAllBlizzardSettings() end
		if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
		ns.Print(ns.db.enabled and "Enabled." or "Disabled (Blizzard nameplates restored).")
	elseif cmd == "cvars" then
		if ns.ApplyNameplateCVars then
			ns.ApplyNameplateCVars(true)
			ns.Print("Applied nameplate CVars.")
		end
	elseif cmd == "reset" then
		ns.ResetDefaults()
	elseif cmd == "version" or cmd == "ver" then
		ns.Print("v" .. ns.VERSION .. " (Profile: " .. ns.GetActiveProfileName() .. ")")
	else
		ns.Print("Commands: /dplater [config | toggle | cvars | reset | version]")
	end
end

function daves_plater_OnCompartmentClick(_, button)
	if button == "RightButton" then
		if ns.OpenBlizzardOptions then ns.OpenBlizzardOptions() end
	else
		if ns.ToggleOptionsWindow then ns.ToggleOptionsWindow() end
	end
end
