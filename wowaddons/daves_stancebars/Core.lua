-- daves_stancebars / Core.lua
-- Per-character SavedVariables, event dispatch, slash commands, and shared helpers.

local ADDON, ns = ...

ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
ns.ADDON = ADDON

local DEFAULTS = {
	schemaVersion = 1,
	enabled = true,
	perSpec = true,
	autoLoadOnSpecChange = true,
	announceSpecLoad = true,
	windowPos = nil,
	specs = {},
}

function ns.Print(...)
	print("|cffffd200Dave's Stance Bars|r:", ...)
end

function ns.Clamp(val, lo, hi)
	if val < lo then return lo end
	if val > hi then return hi end
	return val
end

function ns.DeepCopy(src)
	if type(src) ~= "table" then return src end
	local out = {}
	for k, v in pairs(src) do
		out[k] = ns.DeepCopy(v)
	end
	return out
end

-- UTF-8 and WoW color-escape safe string truncation (prevents [] tofu glyphs).
function ns.ShortenLabel(str, maxBytes)
	if type(str) ~= "string" then return "" end
	if #str <= maxBytes then return str end
	local cut = maxBytes
	while cut > 0 do
		local b = str:byte(cut)
		if b >= 0x80 and b <= 0xBF then
			cut = cut - 1
		elseif b >= 0xC0 then
			cut = cut - 1
			break
		else
			break
		end
	end
	local out = str:sub(1, cut)
	-- Strip trailing incomplete color/texture escape sequence.
	out = out:gsub("|c%x?%x?%x?%x?%x?%x?%x?$", ""):gsub("|$", "")
	local _, opens = out:gsub("|c%x%x%x%x%x%x%x%x", "")
	local _, closes = out:gsub("|r", "")
	if opens > closes then
		out = out .. "|r"
	end
	return out
end

-- Style a DialogBorderTranslucentTemplate child frame consistently with Dave's HUD chrome.
function ns.ApplyDialogChrome(bg, scrim, alpha)
	local a = ns.Clamp(alpha or 0.90, 0.25, 1.0)
	if bg then
		bg:SetColorTexture(0.05, 0.05, 0.06, a)
		bg:SetVertexColor(1, 1, 1, 1)
	end
	if scrim then
		scrim:SetColorTexture(0, 0, 0, 0.14)
		scrim:SetVertexColor(1, 1, 1, 1)
	end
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

local function InitSavedVariables()
	daves_stancebarsCharDB = daves_stancebarsCharDB or {}
	for k, v in pairs(DEFAULTS) do
		if daves_stancebarsCharDB[k] == nil then
			daves_stancebarsCharDB[k] = ns.DeepCopy(v)
		end
	end
	if type(daves_stancebarsCharDB.specs) ~= "table" then
		daves_stancebarsCharDB.specs = {}
	end
	ns.db = daves_stancebarsCharDB
end

function ns:ADDON_LOADED(name)
	if name ~= ADDON then return end
	events:UnregisterEvent("ADDON_LOADED")

	InitSavedVariables()

	if ns.InitSwapEngine then ns.InitSwapEngine() end
	if ns.InitOptions then ns.InitOptions() end
end

function ns:PLAYER_LOGIN()
	ns.Print(("v%s loaded (per-character). Type /stancebars or /dsb to configure."):format(ns.VERSION))
	if ns.OnPlayerLogin then ns.OnPlayerLogin() end
end

---------------------------------------------------------------------------
-- Slash commands and Addon Compartment (minimap addon menu)
---------------------------------------------------------------------------
local function PrintStatus()
	if not ns.db then return end
	local specIdx = ns.GetActiveSpecGroup and ns.GetActiveSpecGroup() or 1
	local profileSpec = ns.GetEffectiveSpecIndex and ns.GetEffectiveSpecIndex() or 1
	local formId = GetShapeshiftForm() or 0
	local stanceName = ns.GetStanceName and ns.GetStanceName(formId) or ("Stance " .. formId)
	local enabledCount = 0
	local profile = ns.GetSpecProfile and ns.GetSpecProfile(profileSpec)
	if profile and profile.bars then
		for _, cfg in pairs(profile.bars) do
			if cfg and cfg.enabled then enabledCount = enabledCount + 1 end
		end
	end
	local modeStr = ns.db.enabled and "Enabled" or "Disabled"
	ns.Print(("%s | Spec %d (%s) | Active stance: %s | Swapping %d bar(s)"):format(
		modeStr,
		specIdx,
		ns.db.perSpec and "per-spec" or "shared",
		stanceName,
		enabledCount
	))
end

SLASH_DAVES_STANCEBARS1 = "/stancebars"
SLASH_DAVES_STANCEBARS2 = "/dsb"
SlashCmdList["DAVES_STANCEBARS"] = function(msg)
	local raw = (msg or ""):match("^%s*(.-)%s*$")
	local cmd = raw:lower()
	if cmd == "" or cmd == "config" or cmd == "ui" or cmd == "show" then
		if ns.ToggleConfigUI then ns.ToggleConfigUI() end
	elseif cmd == "options" or cmd == "settings" then
		if ns.OpenOptions then ns.OpenOptions() end
	elseif cmd == "status" then
		PrintStatus()
	elseif cmd == "save" then
		if ns.SaveAllCurrentBarsForActive then
			local count = ns.SaveAllCurrentBarsForActive()
			if count > 0 then
				ns.Print(("Saved %d bar layout(s) for your current stance."):format(count))
			else
				ns.Print("No stance-swapped bars enabled yet. Open /stancebars to pick bars.")
			end
		end
	elseif cmd == "load" then
		if InCombatLockdown() then
			ns.Print("Cannot load saved skill layouts while in combat.")
		elseif ns.ApplyActiveSpecLayouts then
			local applied, skipped, err = ns.ApplyActiveSpecLayouts()
			if err == "cursor_busy" then
				ns.Print("Drop the item or spell on your cursor first.")
			elseif applied > 0 then
				ns.Print(("Loaded %d saved bar layout(s)%s."):format(
					applied,
					skipped > 0 and (" (" .. skipped .. " spell(s) unavailable in this spec)") or ""
				))
			else
				ns.Print("No saved layouts found for enabled bars in this spec.")
			end
		end
	elseif cmd == "version" then
		ns.Print("v" .. ns.VERSION)
	else
		ns.Print("Commands: /stancebars (or /dsb) [status | save | load | options | version]")
	end
end

-- Named in the TOC (## AddonCompartmentFunc), so it must be global.
function daves_stancebars_OnAddonCompartmentClick()
	if ns.ToggleConfigUI then
		ns.ToggleConfigUI()
	elseif ns.OpenOptions then
		ns.OpenOptions()
	end
end
