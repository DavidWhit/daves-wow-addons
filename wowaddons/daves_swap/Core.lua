-- daves_swap / Core.lua
-- Forever-only (16001) clean-room layer & shard swapper.
-- Owns SavedVariables defaults, event routing, shared secret-safe utilities,
-- HUD brass/gold UI widget factories, slash commands, and keybinding hooks.

local ADDON, ns = ...

ns.ADDON = ADDON
ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

-- Forever private-shard build threshold (1.60.1.71037+).
local PRIVATE_SHARD_BUILD = 71037

local DEFAULTS = {
	schemaVersion = 2,
	hosting = true,
	hostOnLogin = true,
	combatPauseMode = "elites", -- "off" | "elites" | "all"
	skipNear = false,
	skipNearYards = 150,
	autoLeave = true,
	autoLeaveDelay = 0.5,
	guildLast = true,
	layerSwapInterop = true,
	hideSwapChat = true,
	greetEnabled = false,
	greetText = "Thanks for the layer!",
	showMiniBar = true,
	miniOneLine = false,
	miniShowSwap = true,
	miniOpacity = 78,
	scale = 1.0,
	panelOpacity = 90,
	pos = nil,
	panelPos = nil,
	helped = nil,
	hostBook = nil,
	zoneCaps = nil,
	layers = nil,
	reloadLayer = nil,
}

local state = {
	charKey = nil,
	playerName = nil,
	isPrivateShard = nil,
	ring = {},
	ringHead = 0,
	ringCount = 0,
	ringMax = 60,
	refreshPending = false,
}

---------------------------------------------------------------------------
-- Print, Ring Log & Basic Helpers
---------------------------------------------------------------------------
function ns.Print(...)
	print("|cffffd200Dave's Swap|r:", ...)
end

function ns.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function ns.FormatClock(secs)
	local s = math.max(0, math.floor((secs or 0) + 0.5))
	return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

function ns.FormatAgo(secs)
	if secs < 60 then return "just now" end
	return ("%d min ago"):format(math.floor(secs / 60))
end

function ns.FormatNumber(n)
	local s = ("%d"):format(math.floor(n or 0))
	local sign, digits = s:match("^(%-?)(%d+)$")
	if not digits then return s end
	local cut = (#digits - 1) % 3 + 1
	local tail = digits:sub(cut + 1):gsub("(%d%d%d)", ",%1")
	return sign .. digits:sub(1, cut) .. tail
end

-- In-memory ring buffer (zero SavedVariables bloat).
function ns.Log(tag, detail)
	local idx = (state.ringHead % state.ringMax) + 1
	state.ringHead = idx
	if state.ringCount < state.ringMax then
		state.ringCount = state.ringCount + 1
	end
	state.ring[idx] = {
		t = date("%H:%M:%S"),
		tag = tostring(tag or "info"),
		detail = tostring(detail or ""),
	}
end

function ns.GetRecentLogs(limit)
	local out = {}
	local take = math.min(limit or 10, state.ringCount)
	for i = 0, take - 1 do
		local idx = ((state.ringHead - 1 - i) % state.ringMax) + 1
		out[#out + 1] = state.ring[idx]
	end
	return out
end

function ns.IsPrivateShardBuild()
	if state.isPrivateShard == nil then
		local _, build = GetBuildInfo()
		state.isPrivateShard = (tonumber(build) or 0) >= PRIVATE_SHARD_BUILD
	end
	return state.isPrivateShard
end

---------------------------------------------------------------------------
-- Secret-Safe Name & Per-Character Key Helpers (Forever-native)
---------------------------------------------------------------------------
function ns.IsReadable(v)
	return v ~= nil and not issecretvalue(v)
end

function ns.BaseName(name)
	if name == nil or issecretvalue(name) or type(name) ~= "string" then return nil end
	local base = name:match("^([^%-]+)") or name
	if base == "" then return nil end
	return base
end

function ns.PlayerFullName()
	if state.playerName then return state.playerName end
	local first, surname = UnitName("player")
	if first == nil or issecretvalue(first) or type(first) ~= "string" or first == "" then return nil end
	if first == "Unknown" or (UNKNOWNOBJECT and first == UNKNOWNOBJECT) then return nil end
	local full = first
	if surname ~= nil and not issecretvalue(surname) and type(surname) == "string" and surname ~= "" then
		local sep = " "
		if Constants and Constants.CharacterNameSeparatorConsts
			and type(Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) == "string"
			and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR ~= "" then
			sep = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
		end
		full = first .. sep .. surname
	end
	return full
end

-- Forever shard-safe per-character key (never fails when GetRealmName() returns "").
function ns.GetCharKey()
	if state.charKey then return state.charKey end
	local name = ns.PlayerFullName()
	if not name then return nil end
	local realm = GetRealmName()
	if realm ~= nil and not issecretvalue(realm) and type(realm) == "string" and realm ~= "" then
		return name .. "-" .. realm
	end
	local guid = UnitGUID("player")
	if guid ~= nil and not issecretvalue(guid) and type(guid) == "string" and guid ~= "" then
		return name .. ":" .. guid
	end
	return name
end

function ns.SafeUnitName(unit)
	local first, surname = UnitName(unit)
	if first == nil or issecretvalue(first) or type(first) ~= "string" or first == "" then return nil end
	if UNKNOWNOBJECT and first == UNKNOWNOBJECT then return nil end
	if surname ~= nil and not issecretvalue(surname) and type(surname) == "string" and surname ~= "" then
		local sep = " "
		if Constants and Constants.CharacterNameSeparatorConsts
			and type(Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) == "string"
			and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR ~= "" then
			sep = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
		end
		return first .. sep .. surname
	end
	return first
end

function ns.IsUnitGroupLeader(unit)
	local v = UnitIsGroupLeader(unit)
	if v == nil or issecretvalue(v) then return false end
	return v == true
end

---------------------------------------------------------------------------
-- Dave's Unified Brass/Gold HUD Chrome & Pill Button Factories
---------------------------------------------------------------------------
function ns.ApplyDialogChrome(bg, scrim, opacityPct)
	local a = ns.Clamp((opacityPct or 90) / 100, 0.20, 1.0)
	if bg then
		bg:SetColorTexture(0.05, 0.05, 0.06, a)
		bg:SetVertexColor(1, 1, 1, 1)
	end
	if scrim then
		scrim:SetColorTexture(0, 0, 0, 0.14)
		scrim:SetVertexColor(1, 1, 1, 1)
	end
end

-- 3-sliced uniform brass pill button (never stretches rounded corners or borders).
function ns.CreatePillButton(parent, width, height, text)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width, height)

	local cap = math.floor(height * 0.5)
	local pillTex = ns.MEDIA .. "pill"

	local function makeSlice(layer, blend, alpha)
		local l = btn:CreateTexture(nil, layer)
		l:SetTexture(pillTex)
		l:SetTexCoord(0, 0.25, 0, 1)
		l:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
		l:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
		l:SetWidth(cap)

		local r = btn:CreateTexture(nil, layer)
		r:SetTexture(pillTex)
		r:SetTexCoord(0.75, 1, 0, 1)
		r:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
		r:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
		r:SetWidth(cap)

		local m = btn:CreateTexture(nil, layer)
		m:SetTexture(pillTex)
		m:SetTexCoord(0.25, 0.75, 0, 1)
		m:SetPoint("TOPLEFT", l, "TOPRIGHT", 0, 0)
		m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", 0, 0)

		if blend then
			l:SetBlendMode(blend)
			m:SetBlendMode(blend)
			r:SetBlendMode(blend)
		end
		if alpha then
			l:SetAlpha(alpha)
			m:SetAlpha(alpha)
			r:SetAlpha(alpha)
		end
		return { l, m, r }
	end

	btn.bgSlices = makeSlice("BACKGROUND", nil, 1)
	btn.hlSlices = makeSlice("HIGHLIGHT", "ADD", 0.35)

	local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("LEFT", btn, "LEFT", 8, 0)
	label:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
	label:SetJustifyH("CENTER")
	label:SetWordWrap(false)
	btn.label = label

	function btn:SetPillText(str)
		self.label:SetText(str or "")
	end

	function btn:SetPillStyle(kind)
		-- kind: "normal" | "active" | "warn" | "disabled"
		local r, g, b, a = 1, 1, 1, 1
		local tr, tg, tb = 0.91, 0.85, 0.66
		if kind == "active" then
			r, g, b = 1.0, 0.96, 0.78
			tr, tg, tb = 1.0, 0.82, 0.0
		elseif kind == "warn" then
			r, g, b = 1.0, 0.78, 0.45
			tr, tg, tb = 1.0, 0.74, 0.25
		elseif kind == "disabled" then
			r, g, b, a = 0.55, 0.55, 0.55, 0.75
			tr, tg, tb = 0.55, 0.55, 0.55
		end
		for i = 1, 3 do
			self.bgSlices[i]:SetVertexColor(r, g, b, a)
			self.bgSlices[i]:SetDesaturated(kind == "disabled")
		end
		self.label:SetTextColor(tr, tg, tb)
	end

	btn:SetPillText(text)
	btn:SetPillStyle("normal")
	return btn
end

function ns.CreateIconButton(parent, texturePath, size, iconSize)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size or 22, size or 22)
	local tex = btn:CreateTexture(nil, "ARTWORK")
	tex:SetSize(iconSize or 18, iconSize or 18)
	tex:SetPoint("CENTER")
	tex:SetTexture(texturePath)
	tex:SetAlpha(0.80)
	btn.icon = tex

	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetSize(iconSize or 18, iconSize or 18)
	hl:SetPoint("CENTER")
	hl:SetTexture(texturePath)
	hl:SetBlendMode("ADD")
	hl:SetAlpha(0.45)
	return btn
end

---------------------------------------------------------------------------
-- Coalesced UI Refresh Bus
---------------------------------------------------------------------------
function ns.NotifyUI()
	if state.refreshPending then return end
	state.refreshPending = true
	C_Timer.After(0, function()
		state.refreshPending = false
		if ns.RefreshMiniBar then ns.RefreshMiniBar() end
		if ns.RefreshPanel then ns.RefreshPanel() end
		if ns.SyncOptionsUI then ns.SyncOptionsUI() end
	end)
end

---------------------------------------------------------------------------
-- Central Event Frame: ns:EVENT_NAME(...)
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
	local handler = ns[event]
	if handler then
		handler(ns, ...)
	end
end)
ns.events = events

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")

local function InitSavedVariables()
	daves_swapDB = daves_swapDB or {}
	local prevSchema = tonumber(daves_swapDB.schemaVersion) or 0
	for k, v in pairs(DEFAULTS) do
		if daves_swapDB[k] == nil then
			daves_swapDB[k] = v
		end
	end
	if prevSchema < 2 then
		if daves_swapDB.autoLeaveDelay == 3.5 then
			daves_swapDB.autoLeaveDelay = DEFAULTS.autoLeaveDelay
		end
		daves_swapDB.schemaVersion = DEFAULTS.schemaVersion
	end
	if type(daves_swapDB.helped) ~= "table" then daves_swapDB.helped = { day = "", today = 0, total = 0 } end
	if type(daves_swapDB.hostBook) ~= "table" then daves_swapDB.hostBook = {} end
	if type(daves_swapDB.zoneCaps) ~= "table" then daves_swapDB.zoneCaps = {} end
	if type(daves_swapDB.layers) ~= "table" then daves_swapDB.layers = {} end
	ns.db = daves_swapDB
end

function ns:ADDON_LOADED(name)
	if name ~= ADDON then return end
	events:UnregisterEvent("ADDON_LOADED")

	InitSavedVariables()

	if ns.InitDetector then ns.InitDetector() end
	if ns.InitRules then ns.InitRules() end
	if ns.InitComms then ns.InitComms() end
	if ns.InitHostEngine then ns.InitHostEngine() end
	if ns.InitSwapEngine then ns.InitSwapEngine() end
	if ns.InitMiniBar then ns.InitMiniBar() end
	if ns.InitPanel then ns.InitPanel() end
	if ns.InitOptions then ns.InitOptions() end
end

function ns:PLAYER_LOGIN()
	state.playerName = ns.PlayerFullName()
	state.charKey = ns.GetCharKey()

	if ns.OnDetectorLogin then ns.OnDetectorLogin() end
	if ns.OnRulesLogin then ns.OnRulesLogin() end
	if ns.OnCommsLogin then ns.OnCommsLogin() end
	if ns.OnHostLogin then ns.OnHostLogin() end
	if ns.OnSwapLogin then ns.OnSwapLogin() end
	if ns.OnMiniBarLogin then ns.OnMiniBarLogin() end

	ns.Print(("v%s loaded (Forever). Type /swap to open the panel."):format(ns.VERSION))
	ns.NotifyUI()
end

function ns:PLAYER_LOGOUT()
	if ns.OnCommsLogout then ns.OnCommsLogout() end
	if ns.OnDetectorLogout then ns.OnDetectorLogout() end
	if ns.OnHostLogout then ns.OnHostLogout() end
end

---------------------------------------------------------------------------
-- Slash Commands, Keybinds & Addon Compartment
---------------------------------------------------------------------------
BINDING_NAME_DAVESSWAP_SWAP = "Swap Layer"
BINDING_NAME_DAVESSWAP_PANEL = "Toggle Dave's Swap Panel"

function daves_swap_SwapKey()
	if ns.TriggerSmartSwapAction then
		ns.TriggerSmartSwapAction("keybind")
	end
end

function daves_swap_TogglePanel()
	if ns.TogglePanel then
		ns.TogglePanel()
	end
end

function daves_swap_OnAddonCompartmentClick(_, buttonName)
	if buttonName == "RightButton" then
		if ns.OpenOptions then ns:OpenOptions() end
	else
		if ns.TogglePanel then ns.TogglePanel() end
	end
end

local function PrintStatus()
	local layer = ns.GetCurrentLayer and ns.GetCurrentLayer() or nil
	local zone = ns.GetZoneName and ns.GetZoneName() or "?"
	local hosting = ns.IsHosting and ns.IsHosting() or false
	local hostPause = ns.GetHostPauseReason and ns.GetHostPauseReason() or nil
	local used, cap, resetSecs = 0, 10, 0
	if ns.GetZoneCapSummary then
		used, cap, resetSecs = ns.GetZoneCapSummary()
	end
	local stats = ns.GetHostStats and ns.GetHostStats() or { requests = 0, invites = 0, joined = 0 }
	local interop = ns.IsLayerSwapInteropActive and ns.IsLayerSwapInteropActive() or false

	ns.Print(("Layer: %s | Zone: %s | Swaps this hour: %d/%d%s"):format(
		layer or "Detecting",
		zone,
		used,
		cap,
		resetSecs > 0 and (" (resets in " .. ns.FormatClock(resetSecs) .. ")") or ""
	))
	ns.Print(("Host: %s%s | Seen %d, Invited %d, Joined %d"):format(
		hosting and "ON" or "OFF",
		(hosting and hostPause) and (" (paused: " .. hostPause .. ")") or "",
		stats.requests,
		stats.invites,
		stats.joined
	))
	ns.Print(("Network: DavesSwap native%s | Addon chat restricted: %s"):format(
		interop and " + LayerSwap peer interop" or "",
		(ns.IsAddonChatRestricted and ns.IsAddonChatRestricted()) and "yes (Who whisper + chat box)" or "no"
	))
end

SLASH_DAVES_SWAP1 = "/swap"
SLASH_DAVES_SWAP2 = "/davesswap"
SlashCmdList["DAVES_SWAP"] = function(msg)
	local cmd = (msg or ""):lower():match("^%s*(.-)%s*$")
	if cmd == "" then
		if ns.TogglePanel then ns.TogglePanel() end
	elseif cmd == "go" or cmd == "now" or cmd == "swap" then
		if ns.RequestSwap then ns.RequestSwap(nil, "slash") end
	elseif cmd == "guild" or cmd == "g" then
		if ns.RequestGuildSwap then ns.RequestGuildSwap("slash") end
	elseif cmd == "general" or cmd == "gen" then
		if ns.RequestGeneralSwap then ns.RequestGeneralSwap("slash") end
	elseif cmd == "stop" or cmd == "cancel" then
		if ns.StopSwapRequest then
			if not ns.StopSwapRequest("slash") then
				ns.Print("No swap request is currently active.")
			end
		end
	elseif cmd == "host" then
		if ns.SetHosting and ns.IsHosting then
			ns.SetHosting(not ns.IsHosting(), "slash")
		end
	elseif cmd == "on" then
		if ns.SetHosting then ns.SetHosting(true, "slash") end
	elseif cmd == "off" then
		if ns.SetHosting then ns.SetHosting(false, "slash") end
	elseif cmd == "kick" then
		if ns.KickHostedGuests then
			local n = ns.KickHostedGuests("slash")
			ns.Print(n == 0 and "No hosted guests to remove." or ("Removed " .. n .. " hosted guest(s)."))
		end
	elseif cmd == "mini" then
		ns.db.showMiniBar = not ns.db.showMiniBar
		if ns.ApplyMiniBarVisibility then ns.ApplyMiniBarVisibility() end
		ns.NotifyUI()
	elseif cmd == "options" or cmd == "config" or cmd == "opt" then
		if ns.OpenOptions then ns:OpenOptions() end
	elseif cmd == "status" then
		PrintStatus()
	elseif cmd == "log" then
		local logs = ns.GetRecentLogs(12)
		if #logs == 0 then
			ns.Print("No recent events logged.")
		else
			ns.Print("Recent events (newest first):")
			for i = 1, #logs do
				local e = logs[i]
				print(("  [%s] %s: %s"):format(e.t, e.tag, e.detail))
			end
		end
	elseif cmd == "version" then
		ns.Print("v" .. ns.VERSION)
	else
		ns.Print("Commands: /swap (panel) | go | guild | general | stop | host | on | off | kick | mini | status | log | options")
	end
end
