-- daves_cooldown / Core.lua
-- Startup, saved settings, direction vectors, event dispatch, and lightweight slash hints.
-- All configuration lives in Blizzard's Edit Mode (no Options panel).

local ADDON, ns = ...

ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "dev"
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

ns.MIN_LENGTH, ns.MAX_LENGTH = 160, 700
ns.MIN_ICON, ns.MAX_ICON = 24, 64
ns.MIN_READY_ICON, ns.MAX_READY_ICON = 20, 64
ns.MIN_TIME, ns.MAX_TIME = 10, 180
ns.TRACK_CROSS_PAD = 12

-- Unit vector from ready (0) toward entry (maxTime), plus perpendicular stacking vector.
local DIR_SPEC = {
	rtl = { dx = 1,  dy = 0,  px = 0, py = 1, vertical = false },
	ltr = { dx = -1, dy = 0,  px = 0, py = 1, vertical = false },
	ttb = { dx = 0,  dy = 1,  px = 1, py = 0, vertical = true },
	btt = { dx = 0,  dy = -1, px = 1, py = 0, vertical = true },
}

ns.DIRECTIONS = {
	{ key = "rtl", text = "Right to Left" },
	{ key = "ltr", text = "Left to Right" },
	{ key = "btt", text = "Bottom to Top" },
	{ key = "ttb", text = "Top to Bottom" },
}

ns.READY_POSITIONS = {
	{ key = "left",   text = "Left" },
	{ key = "top",    text = "Top" },
	{ key = "right",  text = "Right" },
	{ key = "bottom", text = "Bottom" },
}

function ns.GetDirectionSpec(dir)
	return DIR_SPEC[dir] or DIR_SPEC.rtl
end

local DEFAULTS = {
	direction = "rtl",         -- "rtl" (Right to Left, left = 0), "ltr", "btt", "ttb"
	length = 340,              -- track length along travel axis (160..700)
	iconSize = 36,             -- standard WoW skill icon size (24..64)
	scale = 1.0,               -- frame scale (0.5..2.0)
	maxTime = 60,              -- visible time window in seconds (10..180)
	source = "bars",           -- "bars", "spellbook", "both"
	trackTrinkets = true,      -- include equipped trinkets (inventory slots 13 & 14)
	showTimer = true,          -- show remaining time label on cooldown icons
	showTrack = true,          -- show subtle dark track strip and 0 marker
	showScale = true,          -- show time-scale tick marks and labels
	showReady = true,          -- show watched ready-skill icons beside the bar
	readyPos = "left",         -- "left", "top", "right", "bottom"
	readyIconSize = 32,        -- icon size for the ready skills tray (20..64)
	point = "CENTER",
	relPoint = "CENTER",
	x = 0,
	y = -180,
}

ns.DEFAULTS = DEFAULTS

function ns.Print(...)
	print("|cff33ff99" .. ADDON .. "|r:", ...)
end

function ns.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local charKeyCache, playerLoggedIn = nil, false

function ns.GetCharKey()
	if charKeyCache then return charKeyCache end
	local name = UnitName and UnitName("player")
	if not name or issecretvalue(name) or name == "" or name == "Unknown" or (UNKNOWNOBJECT and name == UNKNOWNOBJECT) then
		return nil
	end
	local realm = GetRealmName and GetRealmName()
	if realm and not issecretvalue(realm) and realm ~= "" then
		local key = name .. "-" .. realm
		if playerLoggedIn then charKeyCache = key end
		return key
	end
	-- WoW: Forever shards can return an empty GetRealmName(); fall back to player GUID for uniqueness
	local guid = UnitGUID and UnitGUID("player")
	if guid and not issecretvalue(guid) and guid ~= "" then
		local key = name .. ":" .. guid
		if playerLoggedIn then charKeyCache = key end
		return key
	end
	return name
end

---------------------------------------------------------------------------
-- Events: ns:EVENT_NAME(...) is called for every registered event.
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
	local handler = ns[event]
	if handler then handler(ns, ...) end
end)
ns.events = events

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

function ns:ADDON_LOADED(name)
	if name ~= ADDON then return end
	events:UnregisterEvent("ADDON_LOADED")

	-- SavedVariables are loaded by the time our own ADDON_LOADED fires.
	daves_cooldownDB = daves_cooldownDB or {}

	-- Migrate v0.1-v0.3 combined trackStyle ("none"|"bar"|"ticks") into showTrack + showScale
	if daves_cooldownDB.trackStyle ~= nil then
		if daves_cooldownDB.showTrack == nil then
			daves_cooldownDB.showTrack = (daves_cooldownDB.trackStyle ~= "none")
		end
		if daves_cooldownDB.showScale == nil then
			daves_cooldownDB.showScale = (daves_cooldownDB.trackStyle == "ticks")
		end
		daves_cooldownDB.trackStyle = nil
	end

	for k, v in pairs(DEFAULTS) do
		if daves_cooldownDB[k] == nil then
			daves_cooldownDB[k] = v
		end
	end
	if type(daves_cooldownDB.readyByChar) ~= "table" then
		daves_cooldownDB.readyByChar = {}
	end
	ns.db = daves_cooldownDB

	ns:InitTracker()
	ns:InitTimeline()
	ns:InitReadyTray()
	ns:InitEditMode()
	ns:Apply()
end

function ns:PLAYER_LOGIN()
	playerLoggedIn = true
	ns.Print(("v%s loaded. Open Edit Mode (Esc > Edit Mode) and click Dave's Cooldown to configure."):format(ns.VERSION))
	if ns.ScanTrackedSources then ns:ScanTrackedSources() end
	if ns.RefreshCooldowns then ns:RefreshCooldowns(false) end
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

---------------------------------------------------------------------------
-- Slash command: lightweight helper; frame & settings live only in Edit Mode.
---------------------------------------------------------------------------
SLASH_DAVES_COOLDOWN1 = "/cooldown"
SLASH_DAVES_COOLDOWN2 = "/davescooldown"
SlashCmdList["DAVES_COOLDOWN"] = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if msg == "test" then
		local active = ns:TogglePreview()
		ns.Print(active and "preview started (runs for 15s, or type /cooldown test again to stop)." or "preview stopped.")
	elseif msg == "ready" then
		ns:OpenReadyPicker()
	elseif msg == "status" then
		if ns.PrintReadyStatus then ns.PrintReadyStatus() end
	elseif msg == "reset" then
		ns:ResetLayout()
		ns.Print("position and size reset.")
	elseif msg == "version" then
		ns.Print(ns.VERSION)
	else
		ns.Print("all frame placement and settings live in Edit Mode (Esc > Edit Mode, then click Dave's Cooldown). Commands: /cooldown [ready | test | status | reset | version]")
	end
end
