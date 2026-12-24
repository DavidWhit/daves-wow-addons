-- daves_battletext / Core.lua
-- Namespace, SavedVariables defaults, formatting helpers, version print, and /dbt slash commands.

local ADDON, ns = ...

ns.ADDON = ADDON
ns.TITLE = "Dave's Battle Text"
ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "0.2.17"
ns.unlocked = false

ns.LANE_ORDER = { "outgoing", "incoming", "healing", "notifications", "crits" }

ns.LANE_META = {
	outgoing = { label = "Outgoing Hits", defaultX = 240, defaultY = 20, width = 220, height = 220, style = "scroll", dir = "up", fontSize = 18, speed = 1.0, enabled = true },
	incoming = { label = "Incoming Damage", defaultX = -240, defaultY = 20, width = 220, height = 220, style = "scroll", dir = "down", fontSize = 17, speed = 1.0, enabled = true },
	healing = { label = "Healing", defaultX = 0, defaultY = -170, width = 220, height = 160, style = "fountain", dir = "up", fontSize = 17, speed = 1.0, enabled = true },
	notifications = { label = "Notifications & Procs", defaultX = 0, defaultY = 210, width = 320, height = 130, style = "pop", dir = "up", fontSize = 18, speed = 0.50, enabled = true },
	crits = { label = "Critical Strikes", defaultX = 120, defaultY = 120, width = 240, height = 120, style = "pop", dir = "up", fontSize = 26, speed = 1.0, enabled = false },
}

local function BuildLaneDefaults()
	local out = {}
	for i = 1, #ns.LANE_ORDER do
		local k = ns.LANE_ORDER[i]
		local m = ns.LANE_META[k]
		out[k] = {
			enabled = m.enabled,
			font = m.font or "bebas",
			style = m.style,       -- "scroll", "fountain", "arc_left", "arc_right", "pop", "horizontal"
			dir = m.dir,           -- "up", "down"
			fontSize = m.fontSize,
			speed = m.speed or 1.0,
			width = m.width,
			height = m.height,
			pos = { "CENTER", "CENTER", m.defaultX, m.defaultY },
		}
	end
	return out
end

ns.DEFAULTS = {
	enabled = true,

	-- Typography & display
	font = "bebas",
	fontOutline = "OUTLINE",
	fontShadow = true,
	globalScale = 1.0,
	critScale = 1.42,
	animSpeed = 1.0,
	transitionIn = "none",  -- "none", "fade", "pop", "grow", "slide"
	transitionOut = "none", -- "none", "fade", "shrink", "zoom", "drop"
	laneAlpha = 1.0,
	shortNumbers = true,
	showIcons = true,
	iconSide = "left",  -- "left", "right"
	iconScale = 1.0,    -- 0.60 .. 1.80 relative to rendered text size
	iconBorder = true,
	critGlow = true,
	lineFormat = "icon_amt_spell", -- "icon_amt_spell" (Amt + Spell), "icon_amt" (Amt Only), "spell_amt" (Spell + Amt)

	-- Merging & thresholds
	mergeEnabled = true,
	mergeWindow = 0.35,
	minDamage = 0,
	minHeal = 0,

	-- Event filters
	showOutgoing = true,
	showIncoming = true,
	showHealing = true,
	showPet = true,
	showPartyDamage = false, -- off = self & pet only in groups; on = include party/raid hits on target/focus/nameplates
	showMitigations = true,
	showEnergize = true,
	showProcs = true,
	showComboPoints = true,
	showCombatState = true,
	showXP = true,
	showRep = true,
	showHonor = true,
	showLoot = true,
	showMoney = true,
	showSkill = true,
	showStealth = true,

	-- Alerts & Sound (all audio cues opt-in by default to avoid combat chime/alarm spam)
	lowHealthEnabled = true,
	lowHealthPct = 25,
	lowManaEnabled = true,
	lowManaPct = 20,
	playCritSound = false,
	playProcSound = false,
	playLowVitalSound = false,
	showFightSummary = true,

	-- Blizzard stock combat text CVar toggle (default: hide stock Blizzard text)
	hideBlizzFCT = true,
	schemaVersion = 4,

	-- Window chrome (Options & Summary, matches daves_sack Look & Scale)
	windowScale = 1.0,
	backgroundStyle = "dark",
	backgroundAlpha = 0.80,

	-- User-configurable combat text & spell school colors
	colors = {
		physical = { 1.00, 0.92, 0.70 },
		holy = { 1.00, 0.90, 0.50 },
		fire = { 1.00, 0.48, 0.16 },
		nature = { 0.36, 0.94, 0.42 },
		frost = { 0.42, 0.84, 1.00 },
		shadow = { 0.72, 0.44, 0.98 },
		arcane = { 0.96, 0.58, 0.98 },
		incomingPhysical = { 0.96, 0.28, 0.24 },
		incomingSpell = { 0.88, 0.40, 0.94 },
		heal = { 0.26, 0.94, 0.42 },
		healCrit = { 0.48, 1.00, 0.58 },
		energize = { 0.34, 0.68, 1.00 },
		mitigation = { 0.78, 0.82, 0.88 },
		pet = { 0.86, 0.76, 0.56 },
		proc = { 1.00, 0.84, 0.24 },
		combo = { 1.00, 0.72, 0.18 },
		warning = { 1.00, 0.22, 0.18 },
		combat = { 0.98, 0.36, 0.26 },
		stealth = { 0.64, 0.74, 0.96 },
		xp = { 0.72, 0.48, 1.00 },
		rep = { 0.45, 0.72, 1.00 },
		honor = { 1.00, 0.78, 0.22 },
		loot = { 0.94, 0.88, 0.64 },
		money = { 1.00, 0.86, 0.26 },
		skill = { 0.46, 0.84, 1.00 },
		summary = { 0.96, 0.82, 0.36 },
	},

	-- 5 Movable Lanes
	lanes = BuildLaneDefaults(),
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

function ns.IsSecret(v)
	return v ~= nil and issecretvalue ~= nil and issecretvalue(v) == true
end

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cffe8c254" .. ns.TITLE .. ":|r " .. tostring(msg))
end

function ns.Sound(key)
	if PlaySound and SOUNDKIT and SOUNDKIT[key] then
		PlaySound(SOUNDKIT[key])
	end
end

function ns.FormatNumber(n)
	if not ns.IsNotSecret(n) then return "" end
	local num = tonumber(n)
	if not num then return tostring(n) end
	local absN = math.abs(num)
	if ns.db and ns.db.shortNumbers then
		if absN >= 1000000 then
			return string.format("%.2fM", num / 1000000)
		elseif absN >= 10000 then
			return string.format("%.1fk", num / 1000)
		elseif absN >= 1000 then
			return string.format("%.2fk", num / 1000)
		end
	end
	if BreakUpLargeNumbers then
		return BreakUpLargeNumbers(math.floor(num + 0.5))
	end
	return tostring(math.floor(num + 0.5))
end

local function CopyValue(val)
	if type(val) ~= "table" then return val end
	local out = {}
	for k, v in pairs(val) do
		out[k] = CopyValue(v)
	end
	return out
end

function ns.CopyDefaults(dst, src)
	if type(dst) ~= "table" then dst = {} end
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then
				dst[k] = CopyValue(v)
			else
				ns.CopyDefaults(dst[k], v)
			end
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

function ns.ResetDefaults()
	if ns.CloseOwnedColorPicker then ns.CloseOwnedColorPicker() end
	if not daves_battletextDB then daves_battletextDB = {} end
	local savedCVars = daves_battletextDB.savedBlizzCVars
	wipe(daves_battletextDB)
	ns.CopyDefaults(daves_battletextDB, ns.DEFAULTS)
	if type(savedCVars) == "table" then
		daves_battletextDB.savedBlizzCVars = savedCVars
	end
	ns.db = daves_battletextDB
	if ns.ApplyAllLaneLayouts then ns.ApplyAllLaneLayouts() end
	if ns.UpdateLaneUnlockVisuals then ns.UpdateLaneUnlockVisuals() end
	if ns.SyncBlizzFCT then ns.SyncBlizzFCT(true) end
	if ns.RefreshEditDialog then ns.RefreshEditDialog() end
	if ns.RefreshSummaryWindow then ns.RefreshSummaryWindow() end
	if ns.NotifyAllSettings then ns.NotifyAllSettings() end
	if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
	ns.Print("Settings restored to defaults.")
end

function ns.ResetBattleTextColors()
	if ns.CloseOwnedColorPicker then ns.CloseOwnedColorPicker() end
	if not ns.db then return end
	ns.db.colors = CopyValue(ns.DEFAULTS.colors)
	if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
	ns.Print("Battle text colors restored to defaults.")
end

function ns.SetUnlocked(flag)
	ns.unlocked = flag == true
	if ns.UpdateLaneUnlockVisuals then ns.UpdateLaneUnlockVisuals() end
	if ns.RefreshEditHandles then ns.RefreshEditHandles() end
	if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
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
	local hadSavedDB = type(daves_battletextDB) == "table" and next(daves_battletextDB) ~= nil
	local prevSchema = hadSavedDB and (daves_battletextDB.schemaVersion or 0) or 4
	local prevHideBlizz = hadSavedDB and daves_battletextDB.hideBlizzFCT == true
	daves_battletextDB = ns.CopyDefaults(daves_battletextDB, ns.DEFAULTS)
	ns.db = daves_battletextDB
	if prevSchema < 2 then
		if prevHideBlizz and type(ns.db.savedBlizzCVars) ~= "table" then
			ns.db.savedBlizzCVars = {
				floatingCombatTextCombatDamage_v2 = "1",
				floatingCombatTextCombatHealing_v2 = "1",
			}
		end
		ns.db.hideBlizzFCT = true
	end
	if prevSchema < 3 then
		-- Silence previously default-on proc/low-vital sounds (still opt-in under /dbt > Alerts)
		ns.db.playProcSound = false
		ns.db.playLowVitalSound = false
		if ns.db.lineFormat == "amt_spell" then
			ns.db.lineFormat = "icon_amt_spell"
		end
	end
	if prevSchema < 4 then
		-- Preserve each user's prior global font choice across all lanes on upgrade
		local inheritedFont = ns.NormalizeFontKey and ns.NormalizeFontKey(ns.db.font) or ns.db.font
		if type(ns.db.lanes) == "table" then
			for i = 1, #ns.LANE_ORDER do
				local lcfg = ns.db.lanes[ns.LANE_ORDER[i]]
				if type(lcfg) == "table" then
					lcfg.font = inheritedFont
				end
			end
		end
		ns.db.schemaVersion = 4
	end
	if ns.NormalizeFontKey then
		ns.db.font = ns.NormalizeFontKey(ns.db.font)
		if type(ns.db.lanes) == "table" then
			for i = 1, #ns.LANE_ORDER do
				local lcfg = ns.db.lanes[ns.LANE_ORDER[i]]
				if type(lcfg) == "table" then
					lcfg.font = ns.NormalizeFontKey(lcfg.font or ns.db.font)
				end
			end
		end
	end
	events:UnregisterEvent("ADDON_LOADED")
	if ns.InitEngine then ns.InitEngine() end
	if ns.InitEvents then ns.InitEvents() end
	if ns.InitSummary then ns.InitSummary() end
	if ns.InitEditMode then ns.InitEditMode() end
	if ns.InitOptions then ns.InitOptions() end
end

function ns:PLAYER_LOGIN()
	ns.Print("v" .. ns.VERSION .. " loaded (/dbt)")
	if C_CombatText and C_CombatText.GetActiveUnit and C_CombatText.SetActiveUnit then
		if not C_CombatText.GetActiveUnit() then
			pcall(C_CombatText.SetActiveUnit, "player")
		end
	end
	if ns.SyncInitialStealth then ns.SyncInitialStealth() end
	if ns.ApplyAllLaneLayouts then ns.ApplyAllLaneLayouts() end
	if ns.SyncBlizzFCT then ns.SyncBlizzFCT(false) end
end

---------------------------------------------------------------------------
-- Slash Command & Addon Compartment
---------------------------------------------------------------------------
SLASH_DAVESBATTLETEXT1 = "/dbt"
SlashCmdList["DAVESBATTLETEXT"] = function(raw)
	local cmd = (raw or ""):match("^%s*(%S*)"):lower()
	if cmd == "" or cmd == "config" or cmd == "options" or cmd == "opt" then
		if ns.ToggleOptionsWindow then ns.ToggleOptionsWindow() end
	elseif cmd == "font" or cmd == "fonts" then
		if ns.OpenOptionsTab then ns.OpenOptionsTab("fonts") end
	elseif cmd == "color" or cmd == "colors" then
		if ns.OpenOptionsTab then ns.OpenOptionsTab("colors") end
	elseif cmd == "unlock" then
		ns.SetUnlocked(not ns.unlocked)
		ns.Print(ns.unlocked and "Lanes unlocked (drag to reposition, right-click to reset, click for lane settings, or /dbt lock)." or "Lanes locked.")
	elseif cmd == "lock" then
		ns.SetUnlocked(false)
		ns.Print("Lanes locked.")
	elseif cmd == "test" then
		if ns.RunTestBurst then ns.RunTestBurst() end
	elseif cmd == "last" or cmd == "summary" then
		if ns.ToggleSummaryWindow then ns.ToggleSummaryWindow() end
	elseif cmd == "reset" then
		ns.ResetDefaults()
	elseif cmd == "version" or cmd == "ver" then
		ns.Print("v" .. ns.VERSION)
	else
		ns.Print("Commands: /dbt [config | fonts | colors | unlock | lock | test | last | reset | version]")
	end
end

function daves_battletext_OnCompartmentClick(_, button)
	if button == "RightButton" then
		if ns.ToggleSummaryWindow then ns.ToggleSummaryWindow() end
	else
		if ns.ToggleOptionsWindow then ns.ToggleOptionsWindow() end
	end
end
