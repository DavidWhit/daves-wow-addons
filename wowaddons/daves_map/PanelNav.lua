-- daves_map / PanelNav.lua
-- Sidebar state owner, left-rail tab controller (`Layers`, `Zone`, `Dungeon`), inline chain-expansion state,
-- `< Back` navigation history, Dungeon View sync, and full-text search controller.

local _, ns = ...

local Sound = ns.Sound

ns.PANEL_CONST = {
	WIDTH = 588,
	MIN_H = 380,
	RAIL_W = 46,
	PAD = 12,
	LIST_PAD = 4,
	ROW_PAD = 4,
	SCROLL_GUTTER = 16,
	ROW_H = 34,
	MAX_RESULTS = 500,
	MAX_HISTORY = 24,
}

local MAX_HISTORY = ns.PANEL_CONST.MAX_HISTORY

local ui = {
	rows = {},
	items = {},
	counts = {},
	metaCache = {},
	tabs = {},
	history = {},
	scrollByKey = {},
	expandedChains = {},   -- [starterPin] = true | false (nil = auto-expand when player is currently on a step)
	expandedBossLoot = {}, -- ["instID:bossName"] = true | false (nil = expanded by default)
	scrollPx = 0,
	totalH = 0,
	lastKey = nil,
	restoring = false,
	quietSearch = false,
	dungeonOpenPin = nil,
	dungeonOpenName = nil,
	dungeonBrowseOther = nil,
	dungeonMapPref = "dungeon",    -- "dungeon" | "world" (user toggle preference inside the Dungeon tab)
	suppressDungPrefSync = false,
	inDungeonInfo = nil,
	zoneContextLock = nil,
	zoneSelectLock = nil,
	dungeonZoneLock = nil,
	dungeonActiveLock = nil,
	haystack = nil,
	trackerPinCache = {},
	found = nil,
	lastSearchText = "",
	searchOriginMap = nil,
	trackerFocusQ = nil,
	detailQuestID = nil,
	detailPin = nil,
	revealPin = nil,
	revealBoss = nil,
	revealItemIdx = nil,
	syncingScroll = false,
	ready = false,
	dirtyHidden = false,
	dragging = false,
}
ns.PanelUI = ui

---------------------------------------------------------------------------
-- Shared Text Sanitizers
---------------------------------------------------------------------------
local function Shorten(s, maxLen)
	if not s or s == "" then return "" end
	s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	local lim = maxLen or 200
	if #s <= lim then return s end
	-- Cut safely on UTF-8 boundaries and never leave an incomplete WoW |c color code or unclosed color escape.
	local cut = math.max(1, lim - 3)
	while cut > 1 do
		local b = s:byte(cut)
		if b and b >= 128 and b < 192 then
			cut = cut - 1
		else
			break
		end
	end
	if cut > 1 then
		local b = s:byte(cut)
		if b and b >= 192 then
			local seqLen = b >= 240 and 4 or (b >= 224 and 3 or 2)
			if cut + seqLen - 1 > lim - 3 then cut = cut - 1 end
		end
	end
	local out = s:sub(1, cut)
	out = out:gsub("|c%x?%x?%x?%x?%x?%x?%x?$", ""):gsub("|$", ""):gsub("%s+$", "")
	local _, nOpen = out:gsub("|c%x%x%x%x%x%x%x%x", "")
	local _, nClose = out:gsub("|r", "")
	if nOpen > nClose then out = out .. "|r" end
	return out .. "..."
end
ns.Shorten = Shorten

local function StripCodes(s)
	if not s or s == "" then return "" end
	return s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end
ns.StripCodes = StripCodes

-- 3-slice beveled brass pill backdrop (`Media/pill.tga`, 128x64): preserves exact 1:1 rounded caps and
-- identical border thickness on all 4 sides at any button width (no horizontal edge stretching).
function ns.AddBrassPillSlices(parent, layer, capW, blend, alpha, r, g, b)
	local tex = ns.MEDIA .. "pill"
	local left = parent:CreateTexture(nil, layer)
	left:SetTexture(tex)
	left:SetTexCoord(0, 0.25, 0, 1)
	left:SetWidth(capW)
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMLEFT")

	local right = parent:CreateTexture(nil, layer)
	right:SetTexture(tex)
	right:SetTexCoord(0.75, 1, 0, 1)
	right:SetWidth(capW)
	right:SetPoint("TOPRIGHT")
	right:SetPoint("BOTTOMRIGHT")

	local mid = parent:CreateTexture(nil, layer)
	mid:SetTexture(tex)
	mid:SetTexCoord(0.25, 0.75, 0, 1)
	mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
	mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")

	local parts = { left, mid, right }
	for _, t in ipairs(parts) do
		if blend then t:SetBlendMode(blend) end
		if r then t:SetVertexColor(r, g, b, alpha or 1) elseif alpha then t:SetAlpha(alpha) end
	end
	return {
		SetShown = function(_, on) for _, t in ipairs(parts) do t:SetShown(on) end end,
		Show = function() for _, t in ipairs(parts) do t:Show() end end,
		Hide = function() for _, t in ipairs(parts) do t:Hide() end end,
		SetAlpha = function(_, a) for _, t in ipairs(parts) do t:SetAlpha(a) end end,
		SetVertexColor = function(_, vr, vg, vb, va)
			for _, t in ipairs(parts) do t:SetVertexColor(vr, vg, vb, va) end
		end,
	}
end

-- Compact beveled brass number pill matching the chain step pill (`Media/pill.tga`),
-- used in both Dave's Map quest rows and the on-screen Objective Tracker to show how many
-- group members currently have a quest, with a hover tooltip listing those group members.
local function ResolveTooltipAnchor(owner, anchorSide)
	if anchorSide ~= "AUTO" then return anchorSide or "ANCHOR_RIGHT" end
	local cx = owner and owner.GetCenter and owner:GetCenter()
	local os = owner and owner.GetEffectiveScale and owner:GetEffectiveScale()
	local uw = UIParent and UIParent.GetWidth and UIParent:GetWidth()
	local us = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
	if type(cx) == "number" and not issecretvalue(cx)
		and type(os) == "number" and not issecretvalue(os)
		and type(uw) == "number" and not issecretvalue(uw) and uw > 0
		and type(us) == "number" and not issecretvalue(us) and us > 0 then
		return (cx * os) >= (uw * us * 0.5) and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
	end
	return "ANCHOR_LEFT"
end

function ns.ShowGroupQuestTooltip(owner, questID, anchorSide)
	if not (owner and not issecretvalue(questID) and type(questID) == "number" and questID ~= 0) then
		if owner and GameTooltip:GetOwner() == owner then GameTooltip:Hide() end
		return
	end
	local units = ns.GroupQuestMembers and ns.GroupQuestMembers(questID) or nil
	if not (units and #units > 0) then
		if GameTooltip:GetOwner() == owner then GameTooltip:Hide() end
		return
	end
	GameTooltip:SetOwner(owner, ResolveTooltipAnchor(owner, anchorSide))
	local qTitle = ns.QuestTitle and ns.QuestTitle(questID)
	if (type(qTitle) ~= "string" or issecretvalue(qTitle) or qTitle == "") and ns.DATA and ns.QuestPin then
		local pin = ns.QuestPin(questID)
		qTitle = pin and ns.DATA.title and ns.DATA.title[pin] or nil
	end
	if type(qTitle) == "string" and not issecretvalue(qTitle) and qTitle ~= "" then
		GameTooltip:AddLine(qTitle, 1, 0.82, 0.2, true)
	end
	GameTooltip:AddLine(("Group members on quest (%d):"):format(#units), 0.5, 0.83, 1)
	for _, unit in ipairs(units) do
		local name = UnitName and UnitName(unit)
		local classFile
		if UnitClass then
			_, classFile = UnitClass(unit)
		end
		local r, g, b = 1, 1, 1
		if type(classFile) == "string" and not issecretvalue(classFile) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile] then
			local cc = RAID_CLASS_COLORS[classFile]
			r, g, b = cc.r, cc.g, cc.b
		end
		if not issecretvalue(name) then
			if type(name) == "string" and name ~= "" then
				GameTooltip:AddLine(unit == "player" and (name .. " (You)") or name, r, g, b)
			else
				GameTooltip:AddLine(unit == "player" and "You" or "Group member", r, g, b)
			end
		else
			if not pcall(GameTooltip.AddLine, GameTooltip, name, r, g, b) then
				GameTooltip:AddLine("Group member", r, g, b)
			end
		end
	end
	GameTooltip:Show()
end

function ns.CreateGroupCountPill(parent, height, capW, fontObj, anchorSide, clickable)
	local h = height or 21
	local c = capW or 10
	local f = CreateFrame(clickable and "Button" or "Frame", nil, parent)
	f:SetSize(h + 4, h)
	f:EnableMouse(true)
	if clickable then
		f:RegisterForClicks("LeftButtonUp", "Button4Up")
	end
	f.baseH = h
	f.anchorSide = anchorSide or "ANCHOR_RIGHT"
	f.frame = ns.AddBrassPillSlices(f, "BACKGROUND", c)
	f.hl = ns.AddBrassPillSlices(f, "ARTWORK", c, "ADD", 0.28)
	f.hl:Hide()
	f.lbl = f:CreateFontString(nil, "OVERLAY")
	if type(fontObj) == "table" then
		f.lbl:SetFontObject(fontObj)
	else
		f.lbl:SetFontObject(fontObj or "GameFontHighlightSmall")
	end
	f.lbl:SetPoint("CENTER", 0, 0)
	f.lbl:SetJustifyH("CENTER")
	f.lbl:SetJustifyV("MIDDLE")
	f.lbl:SetWordWrap(false)
	f:SetScript("OnEnter", function(self)
		if self.hl then self.hl:Show() end
		if self.questID and ns.ShowGroupQuestTooltip then
			ns.ShowGroupQuestTooltip(self, self.questID, self.anchorSide)
		end
	end)
	f:SetScript("OnLeave", function(self)
		if self.hl then self.hl:Hide() end
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	f:SetScript("OnHide", function(self)
		if self.hl then self.hl:Hide() end
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	f:Hide()
	return f
end

function ns.StyleGroupCountPill(badge, count)
	if not badge then return 0 end
	local n = tonumber(count) or 0
	local txt = tostring(n)
	local w = (badge.baseH or 21) + (#txt >= 2 and 10 or 4)
	badge:SetWidth(w)
	if n >= 2 then
		badge.frame:SetVertexColor(0.90, 0.86, 0.72, 0.96)
		badge.lbl:SetText("|cff7fd4ff" .. txt .. "|r")
	else
		badge.frame:SetVertexColor(0.74, 0.70, 0.60, 0.80)
		badge.lbl:SetText("|cff9ea4b0" .. txt .. "|r")
	end
	return w
end

function ns.RefreshIfMapHidden()
	if WorldMapFrame and not WorldMapFrame:IsVisible() and ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
end

---------------------------------------------------------------------------
-- Inline Chain Expansion State (`Zone` & `Dungeon` Reference Lists)
---------------------------------------------------------------------------
function ns.IsChainExpanded(starterPin, hasInLogStep)
	local explicit = ui.expandedChains[starterPin]
	if explicit ~= nil then return explicit end
	return hasInLogStep == true
end

function ns.ToggleChainExpanded(starterPin, currentlyExpanded)
	if not starterPin then return false end
	local nextVal = not currentlyExpanded
	ui.expandedChains[starterPin] = nextVal
	return nextVal
end

function ns.IsBossLootExpanded(bossKey)
	if not bossKey then return false end
	local explicit = ui.expandedBossLoot[bossKey]
	if explicit ~= nil then return explicit end
	return true
end

function ns.ToggleBossLootExpanded(bossKey, currentlyExpanded)
	if not bossKey then return false end
	local nextVal = not (currentlyExpanded == true)
	ui.expandedBossLoot[bossKey] = nextVal
	return nextVal
end

---------------------------------------------------------------------------
-- Full-Text Search (Titles, Descriptions, Reward Items, Categories & Zones)
---------------------------------------------------------------------------
local function Haystack(i)
	local D = ns.DATA
	if not ui.haystack then ui.haystack = {} end
	local h = ui.haystack[i]
	if not h then
		local text = StripCodes(D.text[i])
		local rewNames = ""
		if D.rew and D.rew[i] and D.iname then
			local rparts = {}
			for _, iid in ipairs(D.rew[i]) do
				if D.iname[iid] then rparts[#rparts + 1] = D.iname[iid] end
			end
			if #rparts > 0 then rewNames = " " .. table.concat(rparts, " ") end
		end
		h = (D.title[i] .. " " .. text .. rewNames .. " " .. D.cats[D.cat[i]].title .. " " .. (ns.ZoneName(i) or "")):lower()
		if ns.IsCalibrated() then ui.haystack[i] = h end
	end
	return h
end

local function NormalizeSearchText(raw)
	return (raw and not issecretvalue(raw) and raw or ""):lower():match("^%s*(.-)%s*$") or ""
end

local function HasSearchText()
	return ui.found ~= nil
		or (ns.GatherSearchText and ns.GatherSearchText() ~= "")
		or (ns.DropsSearchText and ns.DropsSearchText() ~= "")
		or (ns.ItemsSearchText and ns.ItemsSearchText() ~= "")
		or (ui.lastSearchText and ui.lastSearchText ~= "")
end

local function ApplySearchText(raw)
	local D = ns.DATA
	local text = NormalizeSearchText(raw)
	ui.lastSearchText = text
	local curTab = ns.db and ns.db.panelTab
	if curTab == "gather" or curTab == "drops" or curTab == "items" then
		ui.found = nil
		ui.searchOriginMap = nil
		if curTab == "gather" then
			if ns.SetDropsSearch then ns.SetDropsSearch("") end
			if ns.SetItemsSearch then ns.SetItemsSearch("") end
			if ns.SetGatherSearch then ns.SetGatherSearch(text) end
		elseif curTab == "drops" then
			if ns.SetGatherSearch then ns.SetGatherSearch("") end
			if ns.SetItemsSearch then ns.SetItemsSearch("") end
			if ns.SetDropsSearch then ns.SetDropsSearch(text) end
		else
			if ns.SetGatherSearch then ns.SetGatherSearch("") end
			if ns.SetDropsSearch then ns.SetDropsSearch("") end
			if ns.SetItemsSearch then ns.SetItemsSearch(text) end
		end
		if ns.IsSearchActive and ns.IsSearchActive() then
			ns.SetSearch(nil)
		end
		return
	end
	if ns.SetGatherSearch then ns.SetGatherSearch("") end
	if ns.SetDropsSearch then ns.SetDropsSearch("") end
	if ns.SetItemsSearch then ns.SetItemsSearch("") end
	if #text < 2 or not D then
		ui.found = nil
		ui.searchOriginMap = nil
		ns.SetSearch(nil)
	else
		if not ui.searchOriginMap then
			ui.searchOriginMap = (ns.ViewZoneMap and ns.ViewZoneMap()) or (ns.CurrentMap and ns.CurrentMap())
		end
		local words = {}
		for w in text:gmatch("%S+") do words[#words + 1] = w end
		local set = {}
		ui.found = {}
		for i = 1, #D.x do
			local h = Haystack(i)
			local ok = true
			for _, w in ipairs(words) do
				if not h:find(w, 1, true) then ok = false; break end
			end
			if ok then
				set[i] = true
				ui.found[#ui.found + 1] = i
			end
		end
		ns.SetSearch(set)
	end
end

local function SetSearchQuiet(text)
	if not ui.search then return end
	ui.quietSearch = true
	ui.search:SetText(text or "")
	if ui.search.Instructions then
		ui.search.Instructions:SetShown((text or "") == "")
	end
	if ui.search.clearButton then
		ui.search.clearButton:SetShown((text or "") ~= "")
	end
	ApplySearchText(text or "")
	ui.quietSearch = false
end
ns.SetSearchQuiet = SetSearchQuiet

function ns.RunSearch()
	if ui.quietSearch or not ui.search then return end
	local raw = ui.search:GetText()
	local text = NormalizeSearchText(raw)
	-- WoW fires OnTextChanged(self, false) when an EditBox resizes or re-layouts even with unchanged text;
	-- ignore no-op events so resizing/scaling the window never closes Quest Text or rebuilds the list.
	if text == (ui.lastSearchText or "") then return end
	if ui.detailQuestID and (#text >= 2 or ui.found ~= nil) then
		ui.detailQuestID = nil
		ui.detailPin = nil
	end
	local curTab = ns.db and ns.db.panelTab
	if curTab == "gather" or curTab == "drops" or curTab == "items" then
		ApplySearchText(raw)
		if ns.OnLayerChanged then ns.OnLayerChanged() end
		return
	end
	ns.Calibrate()
	ApplySearchText(raw)
	ns.RefreshIfMapHidden()
end

---------------------------------------------------------------------------
-- Objective Tracker Under-the-Hood Quest Lookup & Focused View
---------------------------------------------------------------------------
local function MatchWords(text, words)
	for _, w in ipairs(words) do
		if not text:find(w, 1, true) then return false end
	end
	return true
end

function ns.FindQuestPinsForTracker(q)
	local D = ns.DATA
	local title = ns.QuestTitle and ns.QuestTitle(q) or nil
	if not (D and ns.Calibrate()) then return {}, title end

	local clean = type(title) == "string" and title:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ") or ""
	local f = ns.factions
	local facKey = f and ((f[1] and "1" or "0") .. (f[2] and "1" or "0") .. (f[3] and "1" or "0")) or "all"
	local qMap = ns.QuestUiMapID and ns.QuestUiMapID(q) or 0
	if type(qMap) ~= "number" or issecretvalue(qMap) then qMap = 0 end
	local ckey = tostring(q or 0) .. "\1" .. clean .. "\1" .. facKey .. "\1" .. tostring(qMap)
	local cached = ui.trackerPinCache[ckey]
	if cached then return cached, title end

	local out, seen = {}, {}
	local function AddPin(i)
		if i and not seen[i] then
			seen[i] = true
			out[#out + 1] = i
		end
	end

	-- 1. Direct questID / normalized title index lookup (`Quests.lua`)
	local direct = ns.PinsOfQuest and ns.PinsOfQuest(q) or nil
	if direct and #direct > 0 then
		for _, i in ipairs(direct) do
			local ic = D.cats[D.cat[i]] and D.cats[D.cat[i]].icon
			if (ic == "quest" or ic == "repeatable") and ns.PassesPlayerFilter(i) then AddPin(i) end
		end
		if #out == 0 then
			for _, i in ipairs(direct) do AddPin(i) end
		end
	end

	-- 2. Fallback: under-the-hood search by the quest's title (exact title, then title words, then haystack)
	if #out == 0 and #clean >= 2 then
		local words = {}
		for w in clean:gmatch("%S+") do words[#words + 1] = w end
		local exactMatch, titleWords, hayWords = {}, {}, {}
		local exactAny, titleAny, hayAny = {}, {}, {}
		for i = 1, #D.x do
			local ic = D.cats[D.cat[i]] and D.cats[D.cat[i]].icon
			if ic == "quest" or ic == "repeatable" then
				local dt = (D.title[i] or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
				local passFac = ns.PassesPlayerFilter(i)
				if dt == clean then
					exactAny[#exactAny + 1] = i
					if passFac then exactMatch[#exactMatch + 1] = i end
				elseif MatchWords(dt, words) then
					titleAny[#titleAny + 1] = i
					if passFac then titleWords[#titleWords + 1] = i end
				elseif MatchWords(Haystack(i), words) then
					hayAny[#hayAny + 1] = i
					if passFac then hayWords[#hayWords + 1] = i end
				end
			end
		end
		local pick = (#exactMatch > 0 and exactMatch)
			or (#titleWords > 0 and titleWords)
			or (#hayWords > 0 and hayWords)
			or (#exactAny > 0 and exactAny)
			or (#titleAny > 0 and titleAny)
			or hayAny
		for _, i in ipairs(pick) do AddPin(i) end
	end

	-- Prefer pins on the quest's active objective map when multiple candidates match
	if #out > 1 and qMap ~= 0 then
		table.sort(out, function(a, b)
			local ma = (D.map and D.map[a] == qMap)
			local mb = (D.map and D.map[b] == qMap)
			if ma ~= mb then return ma end
			return a < b
		end)
	end

	ui.trackerPinCache[ckey] = out
	return out, title
end

function ns.ClearTrackerFocus()
	ui.trackerFocusQ = nil
end

function ns.TrackerFocusQuestID()
	return ui.trackerFocusQ
end

function ns.OpenQuestDetails(questID, pin, skipPush)
	if type(questID) ~= "number" or questID == 0 or issecretvalue(questID) or not ns.QuestInLog(questID) then
		return false
	end
	if not skipPush and ui.detailQuestID ~= questID and ns.PushNavState then
		ns.PushNavState("details")
	end
	ui.detailQuestID = questID
	local resolvedPin = pin or (ns.QuestPin and ns.QuestPin(questID)) or nil
	if not resolvedPin and ns.FindQuestPinsForTracker then
		local pins = ns.FindQuestPinsForTracker(questID)
		resolvedPin = pins and pins[1] or nil
	end
	ui.detailPin = resolvedPin
	if ns.UpdatePanel then ns.UpdatePanel() end
	if ns.RefreshControls then
		ns.RefreshControls()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
	return true
end

function ns.CloseQuestDetails(silent)
	if not ui.detailQuestID then return false end
	if not ui.restoring then
		local top = ui.history[#ui.history]
		if top and top.reason == "details" then
			table.remove(ui.history)
		end
	end
	ui.detailQuestID = nil
	ui.detailPin = nil
	if not silent then
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	if ns.OnLayerChanged then
		ns.OnLayerChanged()
	elseif ns.RefreshControls then
		ns.RefreshControls()
	end
	return true
end

function ns.PopRecentTrackerPush()
	if ui.restoring then return end
	local top = ui.history[#ui.history]
	if top and (top.reason == "tracker" or top.reason == "details") then
		table.remove(ui.history)
	end
end

local function CloseDungeonViewKeepingPref()
	if not (ns.IsDungeonViewShown and ns.IsDungeonViewShown() and ns.CloseDungeonView) then return false end
	local prev = ui.suppressDungPrefSync
	ui.suppressDungPrefSync = true
	local closed = ns.CloseDungeonView(true)
	ui.suppressDungPrefSync = prev
	return closed
end

function ns.OpenTrackerTab(q, preferredPin, skipPush, openDetails, detailQ)
	local D = ns.DATA
	if not (ns.db and D) then return end
	if not skipPush and ns.PushNavState then ns.PushNavState("tracker") end
	CloseDungeonViewKeepingPref()
	if HasSearchText() then SetSearchQuiet("") end
	if q ~= nil then
		ui.trackerFocusQ = q
	end
	ns.db.panelTab = "tracker"
	if ns.SetRefLayer then ns.SetRefLayer(nil, true, true) end
	if ns.db.zoneFold then
		ns.db.zoneFold["trk:focused"] = false
	end
	local showQ = detailQ or q
	local pin = preferredPin
	if not pin and showQ then
		local pins = ns.FindQuestPinsForTracker(showQ)
		pin = pins and pins[1] or nil
	end
	if openDetails and showQ and ns.QuestInLog(showQ) then
		ui.detailQuestID = showQ
		ui.detailPin = pin
	else
		ui.detailQuestID = nil
		ui.detailPin = nil
	end
	if pin and ns.ChainFor then
		local ch = ns.ChainFor(pin)
		if ch and #ch.steps > 1 then
			ui.expandedChains[ch.steps[1]] = true
		end
	end
	ui.scrollPx = 0
	if ns.UpdateFocus then ns.UpdateFocus(false) end
	if ns.UpdatePanel then ns.UpdatePanel() end
	if ns.Refresh then
		ns.Refresh()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
end

function ns.ResetToTrackerOnOpen()
	if not ns.db then return end
	ui.detailQuestID = nil
	ui.detailPin = nil
	ui.dungeonMapPref = "dungeon"
	-- Preserve explicit Zone/Dungeon dropdown selections while clearing transient non-select locks.
	if not ui.zoneSelectLock then
		ui.zoneContextLock = nil
	end
	if not (ui.dungeonActiveLock and ui.dungeonActiveLock.fromSelect) then
		ui.dungeonBrowseOther = nil
		ui.dungeonActiveLock = nil
		ui.dungeonZoneLock = nil
	end
	ns.db.panelTab = "tracker"
	ui.scrollPx = 0
	if ns.UpdateFocus then ns.UpdateFocus(false) end
	local refreshed = false
	if HasSearchText() then
		local hadMapSearch = ui.found ~= nil or (ns.IsSearchActive and ns.IsSearchActive())
		SetSearchQuiet("")
		if hadMapSearch then refreshed = true end
	end
	if ns.SetRefLayer and ns.SetRefLayer(nil, true, false) then
		refreshed = true
	end
	if ns.UpdatePanel then ns.UpdatePanel() end
	if not refreshed then
		if ns.Refresh then
			ns.Refresh()
		elseif ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
	end
end

---------------------------------------------------------------------------
-- Navigation History (< Back), Tab Selection & Tracker Reveal
---------------------------------------------------------------------------
local TAB_NAMES = {
	layers = "Base",
	tracker = "Tracker",
	zone = "Zone",
	dungeon = "Dungeon",
	gather = "Gathering",
	drops = "World Drops",
	items = "Dungeon Items",
}

local function CaptureNavEntry(reason)
	local rawSearch = ui.search and ui.search:GetText()
	local sTxt = (rawSearch and not issecretvalue(rawSearch)) and rawSearch or ""
	local curTab = ns.db and ns.db.panelTab or "layers"
	local zMap = (curTab == "zone" and ui.zoneContextLock)
		or (ns.ViewZoneMap and ns.ViewZoneMap()) or ns.CurrentMap()
	local zInfo = zMap and C_Map.GetMapInfo(zMap)
	local labelName
	if curTab == "dungeon" then
		labelName = (ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon and ui.dungeonActiveLock.dungeon.name)
			or (ui.inDungeonInfo and ui.inDungeonInfo.name)
			or ui.dungeonOpenName
			or (zInfo and zInfo.name) or nil
	elseif curTab == "gather" then
		local _, _, matEntry, matSpec = nil, nil, nil, nil
		if ns.GatherSelectState then
			_, _, matEntry, matSpec = ns.GatherSelectState()
		end
		labelName = (matEntry and matEntry.name) or (matSpec and matSpec.skill) or "Mining"
	elseif curTab == "drops" then
		local flt = ns.DropsFilter and ns.DropsFilter() or "all"
		if flt ~= "all" and ns.DROPS_FILTER_DEFS then
			for _, fd in ipairs(ns.DROPS_FILTER_DEFS) do
				if fd.key == flt then labelName = fd.label; break end
			end
		end
	elseif curTab == "items" then
		local clsKey = ns.DungeonItemsClass and ns.DungeonItemsClass() or "ALL"
		local clsLbl = nil
		if clsKey ~= "ALL" and ns.ITEM_CLASS_DEFS then
			for _, cd in ipairs(ns.ITEM_CLASS_DEFS) do
				if cd.key == clsKey then clsLbl = cd.label; break end
			end
		end
		local dKey, dLbl = "__all__", nil
		if ns.DungeonItemsDungeonState then
			dKey, dLbl = ns.DungeonItemsDungeonState()
		end
		local shortD = (dKey ~= "__all__" and dLbl) and dLbl:gsub("^Dungeon:%s*", ""):gsub("^Raid:%s*", "") or nil
		if clsLbl and shortD then
			labelName = clsLbl .. " - " .. shortD
		else
			labelName = clsLbl or shortD
		end
	else
		labelName = zInfo and zInfo.name or nil
	end
	return {
		reason = reason,
		tab = curTab,
		refMode = ns.RefLayerMode and ns.RefLayerMode() or nil,
		pin = ns.FocusedPin(),
		search = sTxt,
		key = ui.lastKey,
		scrollPx = ui.scrollPx or 0,
		mapState = ns.CaptureMapState and ns.CaptureMapState() or nil,
		zoneName = labelName,
		dungeonOpen = ns.IsDungeonViewShown and ns.IsDungeonViewShown() or false,
		dungeonPin = ui.dungeonOpenPin,
		dungeonTitle = ui.dungeonOpenName,
		zoneContextLock = ui.zoneContextLock,
		zoneSelectLock = ui.zoneSelectLock,
		selectedZoneMap = ns.db and ns.db.selectedZoneMap or nil,
		dungeonZoneLock = ui.dungeonZoneLock,
		dungeonActiveLock = ui.dungeonActiveLock,
		dungeonBrowseOther = ui.dungeonBrowseOther,
		selectedDungeonKey = ns.db and ns.db.selectedDungeonKey or nil,
		trackerFocusQ = ui.trackerFocusQ,
		detailQuestID = ui.detailQuestID,
		detailPin = ui.detailPin,
		gatherSkill = ns.GatherSkill and ns.GatherSkill() or "m",
		selectedMaterial = ns.SelectedGatherMaterial and ns.SelectedGatherMaterial() or nil,
		dropsFilter = ns.DropsFilter and ns.DropsFilter() or "all",
		itemsClass = ns.DungeonItemsClass and ns.DungeonItemsClass() or "ALL",
		itemsDungeon = ns.DungeonItemsDungeon and ns.DungeonItemsDungeon() or "__all__",
	}
end

local function SameDungeonLock(a, b)
	if a == b then return true end
	if not a or not b then return false end
	return a.dungeon == b.dungeon and a.instName == b.instName
		and (a.fromSelect == true) == (b.fromSelect == true)
		and (a.fromZoomOut == true) == (b.fromZoomOut == true)
end

local function PushNavState(reason)
	if ui.restoring or not ns.db then return end
	if ui.lastKey then ui.scrollByKey[ui.lastKey] = ui.scrollPx end
	local entry = CaptureNavEntry(reason)
	local top = ui.history[#ui.history]
	if top and top.tab == entry.tab and top.refMode == entry.refMode and top.pin == entry.pin
		and top.search == entry.search and top.dungeonOpen == entry.dungeonOpen
		and top.zoneContextLock == entry.zoneContextLock
		and top.zoneSelectLock == entry.zoneSelectLock
		and top.dungeonZoneLock == entry.dungeonZoneLock
		and SameDungeonLock(top.dungeonActiveLock, entry.dungeonActiveLock)
		and top.dungeonBrowseOther == entry.dungeonBrowseOther
		and top.trackerFocusQ == entry.trackerFocusQ
		and top.detailQuestID == entry.detailQuestID
		and (top.gatherSkill or "m") == (entry.gatherSkill or "m")
		and top.selectedMaterial == entry.selectedMaterial
		and (top.dropsFilter or "all") == (entry.dropsFilter or "all")
		and (top.itemsClass or "ALL") == (entry.itemsClass or "ALL")
		and (top.itemsDungeon or "__all__") == (entry.itemsDungeon or "__all__")
		and ((not top.mapState and not entry.mapState) or (top.mapState and entry.mapState and top.mapState.map == entry.mapState.map)) then
		top.scrollPx = entry.scrollPx
		top.mapState = entry.mapState
		return
	end
	ui.history[#ui.history + 1] = entry
	if #ui.history > MAX_HISTORY then table.remove(ui.history, 1) end
end
ns.PushNavState = PushNavState

local function PruneSameHistoryTop()
	local rawSearch = ui.search and ui.search:GetText()
	local sTxt = (rawSearch and not issecretvalue(rawSearch)) and rawSearch or ""
	local curTab = ns.db and ns.db.panelTab or "layers"
	local curRef = ns.RefLayerMode and ns.RefLayerMode() or nil
	local curPin = ns.FocusedPin()
	local dungShown = ns.IsDungeonViewShown and ns.IsDungeonViewShown() or false
	local curGatherSkill = ns.GatherSkill and ns.GatherSkill() or "m"
	local curSelMat = ns.SelectedGatherMaterial and ns.SelectedGatherMaterial() or nil
	local curDropsFilter = ns.DropsFilter and ns.DropsFilter() or "all"
	local curItemsClass = ns.DungeonItemsClass and ns.DungeonItemsClass() or "ALL"
	local curItemsDungeon = ns.DungeonItemsDungeon and ns.DungeonItemsDungeon() or "__all__"
	while #ui.history > 0 do
		local top = ui.history[#ui.history]
		if top.tab == curTab and top.refMode == curRef and top.pin == curPin
			and (top.search or "") == sTxt and top.dungeonOpen == dungShown
			and top.zoneContextLock == ui.zoneContextLock
			and top.zoneSelectLock == ui.zoneSelectLock
			and top.dungeonZoneLock == ui.dungeonZoneLock
			and SameDungeonLock(top.dungeonActiveLock, ui.dungeonActiveLock)
			and top.dungeonBrowseOther == ui.dungeonBrowseOther
			and top.trackerFocusQ == ui.trackerFocusQ
			and top.detailQuestID == ui.detailQuestID
			and (top.gatherSkill or "m") == curGatherSkill
			and top.selectedMaterial == curSelMat
			and (top.dropsFilter or "all") == curDropsFilter
			and (top.itemsClass or "ALL") == curItemsClass
			and (top.itemsDungeon or "__all__") == curItemsDungeon then
			table.remove(ui.history)
		else
			break
		end
	end
end

local function DescribeBackTarget()
	local D = ns.DATA
	local dungShown = ns.IsDungeonViewShown and ns.IsDungeonViewShown() or false
	PruneSameHistoryTop()
	local top = ui.history[#ui.history]
	if ui.detailQuestID then
		local tabLbl = TAB_NAMES[(top and top.tab) or (ns.db and ns.db.panelTab) or "tracker"] or "Tracker"
		return true, "Back to " .. tabLbl, "Close Quest Text and return to the quest list (or press Mouse Back)."
	end
	if dungShown and (not top or not top.dungeonOpen) then
		local dName = ui.dungeonOpenName or "dungeon"
		local where = (top and top.zoneName) or "the world map"
		return true, "Back to World Map", ("Close %s floor map and return to %s (or right-click map / press Esc)."):format(dName, where)
	end
	if not top then
		return false, "Back", "After switching tabs, reading Quest Text, searching, or opening a dungeon floor map, click here (or press Mouse Back) to return right where you were."
	end
	if top.dungeonOpen and top.dungeonTitle and not dungShown then
		return true, "Back to " .. top.dungeonTitle .. " Map", "Re-open the dungeon floor map."
	end
	if top.search and top.search ~= "" then
		return true, ("Back to Search \"%s\""):format(Shorten(top.search, 22)), "Restore your previous search results and scroll position."
	end
	if top.pin and D and D.title[top.pin] and top.pin ~= ns.FocusedPin() then
		return true, "Back to " .. Shorten(D.title[top.pin], 28), "Return to the previously highlighted quest."
	end
	local tabLbl = TAB_NAMES[top.tab] or "Base"
	local zSuffix = top.zoneName and (" (" .. top.zoneName .. ")") or ""
	return true, "Back to " .. tabLbl .. zSuffix, "Restore your previous tab, reference layer, map position, and scroll offset."
end
ns.DescribeBackTarget = DescribeBackTarget

function ns.GoBack()
	local canBack = DescribeBackTarget()
	if not canBack then return false end
	local dungShown = ns.IsDungeonViewShown and ns.IsDungeonViewShown() or false
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	local top = ui.history[#ui.history]
	if ui.detailQuestID and (not top or (top.tab == (ns.db and ns.db.panelTab) and not top.detailQuestID)) then
		if top and top.reason == "details" then
			table.remove(ui.history)
		end
		ui.detailQuestID = nil
		ui.detailPin = nil
		if ns.OnLayerChanged then ns.OnLayerChanged() end
		return true
	end
	if dungShown and (not top or not top.dungeonOpen) then
		if top and top.reason == "dungeon" then
			table.remove(ui.history)
		end
		if ns.CloseDungeonView then ns.CloseDungeonView(true) end
		if ns.RefreshControls then ns.RefreshControls() end
		return true
	end
	if not top then return false end
	local entry = table.remove(ui.history)
	ui.restoring = true
	ns.db.panelTab = entry.tab or "layers"
	local wantRef = (ns.db.panelTab == "zone" or ns.db.panelTab == "dungeon") and ns.db.panelTab or nil
	local wantSkill = entry.gatherSkill or "m"
	local wantMat = entry.selectedMaterial
	local curSkill = ns.GatherSkill and ns.GatherSkill() or "m"
	local curMat = ns.SelectedGatherMaterial and ns.SelectedGatherMaterial() or nil
	if curSkill ~= wantSkill or curMat ~= wantMat then
		if wantMat then
			if ns.SetGatherSkill and curSkill ~= wantSkill then
				ns.SetGatherSkill(wantSkill, true, true)
			end
			if ns.SelectGatherMaterial then
				ns.SelectGatherMaterial(wantMat, true, true)
			end
		elseif ns.SetGatherSkill then
			ns.SetGatherSkill(wantSkill, true, true)
		end
	end
	if ns.SetDropsFilter then ns.SetDropsFilter(entry.dropsFilter or "all", true, true) end
	if entry.itemsClass and ns.SetDungeonItemsClass then
		ns.SetDungeonItemsClass(entry.itemsClass, true, true)
	end
	if ns.SelectDungeonItemsDungeon then
		ns.SelectDungeonItemsDungeon(entry.itemsDungeon or "__all__", true, true)
	end
	SetSearchQuiet(entry.search or "")
	if entry.key then ui.scrollByKey[entry.key] = entry.scrollPx or 0 end
	ui.zoneContextLock = entry.zoneContextLock
	ui.zoneSelectLock = entry.zoneSelectLock
	ui.dungeonZoneLock = entry.dungeonZoneLock
	ui.dungeonActiveLock = entry.dungeonActiveLock
	ui.dungeonBrowseOther = entry.dungeonBrowseOther
	ui.invalidDungKey = nil
	if ns.db then
		ns.db.selectedZoneMap = entry.selectedZoneMap
		ns.db.selectedDungeonKey = entry.selectedDungeonKey
	end
	if wantRef == "zone" and ns.HydrateSelectedZone then ns.HydrateSelectedZone() end
	if wantRef == "dungeon" and ns.HydrateSelectedDungeon then ns.HydrateSelectedDungeon() end
	if ns.SetRefLayer then ns.SetRefLayer(wantRef, true) end
	if wantRef == "zone" and ui.zoneContextLock and ns.PinRefZone then
		ns.PinRefZone(ui.zoneContextLock, true)
	elseif wantRef == "dungeon" and (ui.dungeonZoneLock or ui.dungeonActiveLock) and ns.PinRefZone then
		ns.PinRefZone(ui.dungeonZoneLock or (ui.dungeonActiveLock and ui.dungeonActiveLock.zoneMap), false)
	elseif ns.PinRefZone then
		ns.PinRefZone(nil)
	end
	ns.SetFocusedPin(entry.pin, true)
	ui.trackerFocusQ = entry.trackerFocusQ
	if entry.detailQuestID and ns.QuestInLog(entry.detailQuestID) then
		ui.detailQuestID = entry.detailQuestID
		ui.detailPin = entry.detailPin
	else
		ui.detailQuestID = nil
		ui.detailPin = nil
	end
	if not wantRef and ns.UpdateFocus then ns.UpdateFocus(false) end
	if entry.dungeonOpen and (entry.dungeonPin or entry.dungeonTitle) then
		if not (dungShown and entry.dungeonTitle and entry.dungeonTitle == ui.dungeonOpenName) then
			ui.dungeonOpenPin, ui.dungeonOpenName = entry.dungeonPin, entry.dungeonTitle
			ui.dungeonMapPref = "dungeon"
			local reopened = (ns.OpenDungeonView and ns.OpenDungeonView(nil, entry.dungeonTitle, true))
				or (ns.OpenInstancePin and ns.OpenInstancePin(entry.dungeonPin, ui.panel, entry.dungeonTitle, true))
			if not reopened and ns.RestoreMapState then
				ui.dungeonOpenPin, ui.dungeonOpenName = nil, nil
				ns.RestoreMapState(entry.mapState)
			end
		end
	elseif ns.RestoreMapState then
		ns.RestoreMapState(entry.mapState)
	end
	if ns.Refresh then
		ns.Refresh()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
	if entry.scrollPx then
		ui.scrollPx = entry.scrollPx
		if ns.RenderPanelRows then ns.RenderPanelRows() end
	end
	ui.restoring = false
	return true
end

function ns.IsRestoringNav()
	return ui.restoring == true
end

function ns.HasZoneContextLock()
	return ui.zoneContextLock ~= nil
end

function ns.HasZoneSelectLock()
	return ui.zoneSelectLock == true and ui.zoneContextLock ~= nil
end

function ns.HasDungeonContextLock()
	return ui.dungeonZoneLock ~= nil or ui.dungeonActiveLock ~= nil
end

function ns.HasDungeonSelectLock()
	return ui.dungeonActiveLock ~= nil and ui.dungeonActiveLock.fromSelect == true
end

function ns.HasRefContextLock()
	return ui.zoneContextLock ~= nil or ui.dungeonZoneLock ~= nil or ui.dungeonActiveLock ~= nil
end

function ns.HydrateSelectedZone()
	if not (ns.db and ns.db.selectedZoneMap) then return false end
	if ui.zoneContextLock ~= nil then return false end
	local zMap = ns.db.selectedZoneMap
	if type(zMap) ~= "number" or issecretvalue(zMap) then
		ns.db.selectedZoneMap = nil
		return false
	end
	local D = ns.DATA
	local known = (D and D.zones and D.zones[zMap] ~= nil)
		or (C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(zMap) ~= nil)
	if known then
		ui.zoneContextLock = zMap
		ui.zoneSelectLock = true
		return true
	end
	return false
end

function ns.ActiveZoneContext()
	local pinned = (ns.RefLayerMode and ns.RefLayerMode() == "zone" and ns.PinnedRefZone and ns.PinnedRefZone()) or nil
	if pinned then return pinned end
	if ui.zoneContextLock then return ui.zoneContextLock end
	if ns.db and type(ns.db.selectedZoneMap) == "number" and not issecretvalue(ns.db.selectedZoneMap) then
		return ns.db.selectedZoneMap
	end
	return (ns.AutoZoneMap and ns.AutoZoneMap()) or (ns.ViewZoneMap and ns.ViewZoneMap()) or ns.CurrentMap()
end

function ns.OnInstanceChanged()
	ui.dungeonBrowseOther = nil
	ui.inDungeonInfo = nil
	ui.dirtyHidden = true
	-- When entering an actual dungeon/raid instance, snap the Dungeon tab to `Inside: <Instance>`.
	-- When exiting back outdoors, also clear any live non-`fromView` lock so the tab doesn't stay
	-- stuck on `Inside: <Old Dungeon>`; outdoor loading screens preserve manually selected dungeons.
	local curDung = ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() or nil
	if curDung or (ui.dungeonActiveLock and not ui.dungeonActiveLock.fromView) then
		if ns.ClearDungeonContext then
			ns.ClearDungeonContext()
		else
			ui.dungeonZoneLock = nil
			ui.dungeonActiveLock = nil
		end
	end
	if not curDung and ns.HydrateSelectedDungeon then
		ns.HydrateSelectedDungeon()
	end
end

function ns.ClearDungeonBrowseOther()
	local had = ui.dungeonBrowseOther ~= nil
	if had and ui.dungeonActiveLock and ui.dungeonActiveLock.fromSelect then
		return false
	end
	ui.dungeonBrowseOther = nil
	if had and ns.ClearDungeonContext then ns.ClearDungeonContext() end
	return had
end

local function MakeDungeonContext(drec, zMap, instID, fromSelect)
	if not drec then return nil end
	local bosses, resolvedID = nil, instID
	if ns.DungeonBosses then
		bosses, resolvedID = ns.DungeonBosses(instID, drec.name)
	end
	return {
		dungeon = drec,
		zoneMap = zMap,
		instID = resolvedID or instID,
		instName = drec.name,
		bosses = bosses,
		fromView = true,
		fromSelect = fromSelect == true,
	}
end

local function FindDungeonByKey(wantKey)
	if not (wantKey and ns.AllDungeons) then return nil end
	for _, item in ipairs(ns.AllDungeons()) do
		if item.key == wantKey and item.dungeon then
			return item
		end
	end
	return nil
end

function ns.HydrateSelectedDungeon()
	if not (ns.db and ns.db.selectedDungeonKey) then return false end
	if ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon then return false end
	if ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() and not ui.dungeonBrowseOther then
		return false
	end
	local wantKey = ns.db.selectedDungeonKey
	if ui.invalidDungKey == wantKey then return false end
	local item = FindDungeonByKey(wantKey)
	if item then
		ui.dungeonActiveLock = MakeDungeonContext(item.dungeon, item.zoneMap, item.instID, true)
		ui.dungeonZoneLock = item.zoneMap
		ui.invalidDungKey = nil
		return true
	end
	if ns.DATA and ns.DATA.dungeons then
		ui.invalidDungKey = wantKey
	end
	return false
end

function ns.ActiveDungeonContext()
	local D = ns.DATA
	local curDung = (ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon()) or nil
	local viewZ = (ns.AutoZoneMap and ns.AutoZoneMap()) or (ns.ViewZoneMap and ns.ViewZoneMap()) or ns.CurrentMap()
	if ns.IsDungeonViewShown and ns.IsDungeonViewShown() and ui.dungeonOpenName then
		local drec, zMap, instID
		if ns.MatchDungeon then
			drec, zMap, instID = ns.MatchDungeon(ui.dungeonOpenName)
		end
		if curDung and curDung.dungeon then
			local same = (drec ~= nil and drec == curDung.dungeon)
			if not same and ns.NormDungKey then
				local ok = ns.NormDungKey(ui.dungeonOpenName)
				local ck = ns.NormDungKey(curDung.dungeon.name)
				same = ok ~= "" and ck ~= "" and (ok == ck or ok:find(ck, 1, true) or ck:find(ok, 1, true))
			end
			if same then
				return curDung.zoneMap or viewZ, curDung
			end
		end
		if not drec and ns.FindDungeonPlace then
			local place = ns.FindDungeonPlace(ui.dungeonOpenName, instID)
			if place then
				instID = (place[1] and place[1] ~= 0) and place[1] or instID
				drec = {
					name = place[2] or ui.dungeonOpenName,
					lo = place[4] or 0,
					hi = place[5] or place[4] or 0,
					raid = place[3] == true,
					pin = ui.dungeonOpenPin or 0,
					quests = {},
				}
			end
		end
		if drec then
			local lockedSel = ui.dungeonActiveLock and ui.dungeonActiveLock.fromSelect and ui.dungeonActiveLock.dungeon
			local keepSelect = lockedSel ~= nil and (lockedSel == drec
				or (ns.NormDungKey and ns.NormDungKey(lockedSel.name) == ns.NormDungKey(drec.name)))
			local ctx = MakeDungeonContext(drec, zMap or viewZ, instID, keepSelect)
			ctx.instName = ui.dungeonOpenName
			return zMap or viewZ, ctx
		end
	end
	if ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon then
		return ui.dungeonActiveLock.zoneMap or ui.dungeonZoneLock, ui.dungeonActiveLock
	end
	if curDung and not ui.dungeonBrowseOther then
		return curDung.zoneMap, curDung
	end
	if ns.db and ns.db.selectedDungeonKey and ui.invalidDungKey ~= ns.db.selectedDungeonKey then
		local item = FindDungeonByKey(ns.db.selectedDungeonKey)
		if item then
			return item.zoneMap, MakeDungeonContext(item.dungeon, item.zoneMap, item.instID, true)
		end
	end
	-- When no dungeon is selected yet, resolve a single dungeon from the locked or viewed zone
	-- (never a multi-dungeon zone bucket) so the Dungeon tab always shows `Dungeon: <Name>`.
	local fallbackZ = ui.dungeonZoneLock or viewZ
	if fallbackZ and D and D.dungeons and D.dungeons[fallbackZ] and #D.dungeons[fallbackZ] > 0 then
		local firstD = D.dungeons[fallbackZ][1]
		if firstD then
			return fallbackZ, MakeDungeonContext(firstD, fallbackZ, nil, false)
		end
	end
	return nil, nil
end

function ns.ActiveDungeonZone()
	local zMap = ns.ActiveDungeonContext()
	return zMap
end

function ns.IsDungeonZoomOutLock()
	return ui.dungeonActiveLock ~= nil and ui.dungeonActiveLock.fromZoomOut == true
end

function ns.LockDungeonContext(mapID, fromZoomOut)
	local D = ns.DATA
	if ns.HydrateSelectedDungeon then ns.HydrateSelectedDungeon() end
	local function HasDungeons(m)
		return m and D and D.dungeons and D.dungeons[m] and #D.dungeons[m] > 0
	end
	local ctxMap, activeDung
	if not (ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon)
		and not (ns.IsDungeonViewShown and ns.IsDungeonViewShown() and ui.dungeonOpenName)
		and not (ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() and not ui.dungeonBrowseOther)
		and HasDungeons(mapID) then
		local firstD = D.dungeons[mapID][1]
		if firstD then
			ctxMap, activeDung = mapID, MakeDungeonContext(firstD, mapID, nil, false)
			if fromZoomOut then activeDung.fromZoomOut = true end
		end
	else
		ctxMap, activeDung = ns.ActiveDungeonContext()
		if activeDung then
			if not fromZoomOut then
				activeDung.fromZoomOut = nil
			elseif activeDung.fromView and not activeDung.fromSelect then
				activeDung.fromZoomOut = true
			end
		end
	end
	local zMap
	if activeDung and activeDung.dungeon then
		ui.dungeonActiveLock = activeDung
		if HasDungeons(activeDung.zoneMap) then
			zMap = activeDung.zoneMap
		elseif HasDungeons(ctxMap) then
			zMap = ctxMap
		elseif HasDungeons(mapID) then
			zMap = mapID
		else
			zMap = activeDung.zoneMap or ctxMap or mapID
		end
	else
		if HasDungeons(mapID) then
			zMap = mapID
		elseif HasDungeons(ctxMap) then
			zMap = ctxMap
		elseif HasDungeons(ui.zoneMap) then
			zMap = ui.zoneMap
		else
			local vz = ns.ViewZoneMap and ns.ViewZoneMap() or nil
			if HasDungeons(vz) then
				zMap = vz
			else
				local cm = ns.CurrentMap and ns.CurrentMap() or nil
				if HasDungeons(cm) then zMap = cm end
			end
		end
	end
	if HasDungeons(zMap) then
		ui.dungeonZoneLock = zMap
		if ns.PinRefZone then ns.PinRefZone(zMap, false) end
	elseif ui.dungeonActiveLock and ns.PinRefZone then
		ns.PinRefZone(zMap, false)
	end
end

function ns.LockRefContext(tabKey, mapID, targetPin)
	if tabKey == "dungeon" then
		ns.LockDungeonContext(mapID)
	elseif tabKey == "zone" then
		local zMap = mapID or ui.zoneMap or (ns.ViewZoneMap and ns.ViewZoneMap()) or ns.CurrentMap()
		if zMap then
			ui.zoneContextLock = zMap
			if ns.PinRefZone then ns.PinRefZone(zMap, true) end
		end
	end
	if targetPin and ns.NoteSidebarNavTarget then
		ns.NoteSidebarNavTarget(targetPin)
	end
end

function ns.ClearRefContext()
	ui.zoneContextLock = nil
	ui.zoneSelectLock = nil
	ui.dungeonZoneLock = nil
	ui.dungeonActiveLock = nil
	if ns.PinRefZone then ns.PinRefZone(nil) end
end

function ns.ClearZoneContext()
	ui.zoneContextLock = nil
	ui.zoneSelectLock = nil
	if (not ns.RefLayerMode or ns.RefLayerMode() ~= "dungeon") and ns.PinRefZone then
		ns.PinRefZone(nil)
	end
end

function ns.ClearDungeonContext()
	ui.dungeonZoneLock = nil
	ui.dungeonActiveLock = nil
	if (not ns.RefLayerMode or ns.RefLayerMode() ~= "zone") and ns.PinRefZone then
		ns.PinRefZone(nil)
	end
end

function ns.SwitchZoneContext(mapID)
	if not mapID then return end
	PushNavState("zone_ctx")
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	ui.zoneContextLock = nil
	ui.zoneSelectLock = nil
	if ns.PinRefZone then ns.PinRefZone(nil) end
	if ns.RefLayerMode and ns.RefLayerMode() == "zone" and ns.Refresh then
		ns.Refresh()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
end

function ns.ZoneSelectState()
	local D = ns.DATA
	local selMap = (ui.zoneSelectLock and ui.zoneContextLock)
		or (not ui.zoneContextLock and ns.db and type(ns.db.selectedZoneMap) == "number" and not issecretvalue(ns.db.selectedZoneMap) and ns.db.selectedZoneMap)
		or nil
	if selMap then
		local info = (C_Map and C_Map.GetMapInfo) and C_Map.GetMapInfo(selMap) or nil
		local name = (info and type(info.name) == "string" and not issecretvalue(info.name) and info.name ~= "")
			and info.name or ("Zone " .. tostring(selMap))
		local zl = D and D.zones and D.zones[selMap]
		if zl and zl[1] and zl[1] > 0 then
			local hi = (zl[2] and zl[2] > 0) and zl[2] or zl[1]
			local range = zl[1] == hi and tostring(zl[1]) or (zl[1] .. "-" .. hi)
			name = name .. " (" .. range .. ")"
		end
		return selMap, "Zone: " .. name
	end
	local vz = ui.zoneContextLock or (ns.AutoZoneMap and ns.AutoZoneMap()) or (ns.ViewZoneMap and ns.ViewZoneMap()) or (ns.CurrentMap and ns.CurrentMap())
	local info = (vz and C_Map and C_Map.GetMapInfo) and C_Map.GetMapInfo(vz) or nil
	if info and type(info.name) == "string" and not issecretvalue(info.name) and info.name ~= "" then
		return "__auto__", "Auto: " .. info.name
	end
	return "__auto__", "Auto (Current Zone)"
end

function ns.SelectZone(target)
	if not ns.db then return end
	local D = ns.DATA
	local isAuto = (not target or target == "__auto__")
	if not isAuto then
		if type(target) ~= "number" or issecretvalue(target) then return end
		local known = (D and D.zones and D.zones[target] ~= nil)
			or (C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(target) ~= nil)
		if not known then return end
	end
	PushNavState("zone_select")
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	if HasSearchText() then SetSearchQuiet("") end
	ui.detailQuestID = nil
	ui.detailPin = nil
	CloseDungeonViewKeepingPref()
	ns.db.panelTab = "zone"
	ns.SetFocusedPin(nil, true)

	if isAuto then
		local wasSelected = ui.zoneSelectLock == true or (ns.db.selectedZoneMap ~= nil)
		ui.zoneContextLock = nil
		ui.zoneSelectLock = nil
		ns.db.selectedZoneMap = nil
		if ns.PinRefZone then ns.PinRefZone(nil) end
		if wasSelected and ns.ShowPlayerMap then
			ns.ShowPlayerMap(true, true)
		end
		if ns.SetRefLayer and (not ns.RefLayerMode or ns.RefLayerMode() ~= "zone") then
			ns.SetRefLayer("zone", true, true)
		elseif ns.Refresh then
			ns.Refresh()
		elseif ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
		ui.scrollPx = 0
		if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
		if ns.RenderPanelRows then ns.RenderPanelRows() end
		return
	end

	ui.zoneContextLock = target
	ui.zoneSelectLock = true
	ns.db.selectedZoneMap = target
	if ns.SetRefLayer and (not ns.RefLayerMode or ns.RefLayerMode() ~= "zone") then
		ns.SetRefLayer("zone", true, true)
	end
	if ns.PinRefZone then ns.PinRefZone(target, true) end
	if ns.Calibrate then ns.Calibrate() end
	if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(target, true) end
	if ns.ShowZoneMap then ns.ShowZoneMap(target, true) end
	if ns.Refresh then
		ns.Refresh()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
	ui.scrollPx = 0
	if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
	if ns.RenderPanelRows then ns.RenderPanelRows() end
end

function ns.SwitchDungeonZone(mapID)
	if not mapID then return end
	PushNavState("dung_zone")
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	ui.dungeonZoneLock = nil
	ui.dungeonActiveLock = nil
	if ns.PinRefZone then ns.PinRefZone(nil) end
	if ns.RefLayerMode and ns.RefLayerMode() == "dungeon" and ns.Refresh then
		ns.Refresh()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
end

function ns.DungeonSelectState()
	local _, activeDung = ns.ActiveDungeonContext()
	if activeDung and activeDung.dungeon then
		local d = activeDung.dungeon
		local key = (ns.NormDungKey and ns.NormDungKey(d.name)) or d.name
		local isInside = not activeDung.fromView
		local isSelected = activeDung.fromSelect == true
		local isAuto = not isSelected
		local hi = (d.hi and d.hi > 0) and d.hi or d.lo
		local range = (d.lo and d.lo > 0) and ((d.lo == hi) and tostring(d.lo) or (d.lo .. "-" .. hi)) or nil
		local prefix
		if isInside then
			prefix = "Inside: "
		elseif isSelected then
			prefix = d.raid and "Raid: " or "Dungeon: "
		else
			prefix = "Auto: "
		end
		local lbl = prefix .. (d.name or "Dungeon") .. (range and (" (" .. range .. ")") or "")
		return isAuto and "__auto__" or key, lbl, activeDung, isAuto
	end
	return "__auto__", "Auto (No Dungeon)", nil, true
end

function ns.ActiveDungeonHasMap()
	local activeDung
	if ns.ActiveDungeonContext then
		_, activeDung = ns.ActiveDungeonContext()
	end
	if not (activeDung and activeDung.dungeon) then return false, nil end
	local d = activeDung.dungeon
	local isInside = (not activeDung.fromView) and (not activeDung.fromSelect)
	local hasMap = (isInside and ns.HasCurrentInstanceMap and ns.HasCurrentInstanceMap())
		or (ns.HasDungeonMap and ns.HasDungeonMap(activeDung.instID, d.name))
	return hasMap == true, activeDung
end

function ns.OpenDungeonMapForContext(activeDung, quiet, skipPush)
	if not (activeDung and activeDung.dungeon and WorldMapFrame and WorldMapFrame:IsShown()) then
		return false
	end
	local d = activeDung.dungeon
	local isInside = (not activeDung.fromView) and (not activeDung.fromSelect)
	local pin = (d.pin and d.pin ~= 0) and d.pin or nil
	ui.dungeonMapPref = "dungeon"
	if skipPush then
		ui.dungeonOpenPin, ui.dungeonOpenName = pin, d.name
	elseif ns.BeforeOpenDungeonMap then
		ns.BeforeOpenDungeonMap(pin, d.name)
	end
	if isInside and ns.HasCurrentInstanceMap and ns.HasCurrentInstanceMap() and ns.OpenCurrentInstanceMap then
		if ns.OpenCurrentInstanceMap(quiet) then return true end
	end
	if ns.OpenDungeonView and ns.OpenDungeonView(activeDung.instID, d.name, quiet) then
		return true
	end
	if skipPush then
		ui.dungeonOpenPin, ui.dungeonOpenName = nil, nil
	elseif ns.CancelOpenDungeonMap then
		ns.CancelOpenDungeonMap()
	end
	return false
end

function ns.ToggleActiveDungeonMap()
	local activeDung
	if ns.ActiveDungeonContext then
		_, activeDung = ns.ActiveDungeonContext()
	end
	local shown = (ns.IsDungeonViewShown and ns.IsDungeonViewShown()) == true
	if shown then
		ui.dungeonMapPref = "world"
		if ns.CloseDungeonView then ns.CloseDungeonView() end
		if ns.RefreshControls then ns.RefreshControls() end
		return false
	end
	if not (activeDung and activeDung.dungeon) then return false end
	ui.dungeonMapPref = "dungeon"
	local opened = ns.OpenDungeonMapForContext(activeDung, false, false)
	if not opened then
		local d = activeDung.dungeon
		if d.pin and d.pin ~= 0 and ns.ShowPinMap then
			ns.ShowPinMap(d.pin, true, true)
		elseif activeDung.zoneMap and ns.ShowZoneMap then
			ns.ShowZoneMap(activeDung.zoneMap, true, true)
		end
	end
	if ns.RefreshControls then ns.RefreshControls() end
	return opened
end

function ns.SelectDungeon(key)
	if not ns.db then return end
	local isInsideSnap = (key == "__inside__" or key == "__auto__" or not key)
	local chosen
	if not isInsideSnap then
		local list = ns.AllDungeons and ns.AllDungeons() or nil
		if list then
			for _, item in ipairs(list) do
				if item.key == key then chosen = item; break end
			end
		end
		if not chosen then return end
	end
	PushNavState("dung_select")
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	if HasSearchText() then SetSearchQuiet("") end
	ui.detailQuestID = nil
	ui.detailPin = nil
	CloseDungeonViewKeepingPref()
	ns.db.panelTab = "dungeon"
	ns.SetFocusedPin(nil, true)

	local curDung = ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() or nil
	local sameAsCur = (not isInsideSnap) and curDung and curDung.dungeon and chosen and (curDung.dungeon == chosen.dungeon
		or (ns.NormDungKey and ns.NormDungKey(curDung.dungeon.name) == chosen.key))

	if isInsideSnap or sameAsCur then
		local wasSelected = (ui.dungeonActiveLock and ui.dungeonActiveLock.fromSelect == true)
			or (ns.db.selectedDungeonKey ~= nil)
		ui.dungeonActiveLock = nil
		ui.dungeonZoneLock = nil
		ui.dungeonBrowseOther = nil
		ui.invalidDungKey = nil
		ns.db.selectedDungeonKey = nil
		local instName = (curDung and curDung.dungeon and curDung.dungeon.name) or (chosen and chosen.name) or nil
		if instName and ns.db.zoneFold then
			ns.db.zoneFold["in:dung:" .. instName] = false
			ns.db.zoneFold["dung:" .. instName] = false
		end
		if ns.PinRefZone then ns.PinRefZone(nil) end
		if curDung then
			ui.dungeonMapPref = "dungeon"
			ns.OpenDungeonMapForContext(curDung, true, true)
		elseif wasSelected and ns.ShowPlayerMap then
			ns.ShowPlayerMap(true, true)
		end
		if ns.SetRefLayer and (not ns.RefLayerMode or ns.RefLayerMode() ~= "dungeon") then
			ns.SetRefLayer("dungeon", true, true)
		elseif ns.Refresh then
			ns.Refresh()
		elseif ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
		ui.scrollPx = 0
		if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
		if ns.RenderPanelRows then ns.RenderPanelRows() end
		return
	end

	ui.dungeonBrowseOther = (curDung ~= nil) and true or nil
	ui.dungeonActiveLock = MakeDungeonContext(chosen.dungeon, chosen.zoneMap, chosen.instID, true)
	ui.dungeonMapPref = "dungeon"
	ui.invalidDungKey = nil
	ns.db.selectedDungeonKey = chosen.key
	ui.dungeonZoneLock = chosen.zoneMap
	if ns.db.zoneFold then
		ns.db.zoneFold["in:dung:" .. chosen.name] = false
		ns.db.zoneFold["dung:" .. chosen.name] = false
	end
	if ns.SetRefLayer and (not ns.RefLayerMode or ns.RefLayerMode() ~= "dungeon") then
		ns.SetRefLayer("dungeon", true, true)
	end
	if chosen.zoneMap and ns.PinRefZone then
		ns.PinRefZone(chosen.zoneMap, false)
	end
	-- Position the underlying World Map first so toggling off the dungeon floor map reveals the dungeon's entrance & outdoor quests cleanly.
	if chosen.dungeon and chosen.dungeon.pin and chosen.dungeon.pin ~= 0 then
		if ns.Calibrate then ns.Calibrate() end
		if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(chosen.dungeon.pin) end
		if ns.ShowPinMap then ns.ShowPinMap(chosen.dungeon.pin, false, true, true) end
	elseif chosen.zoneMap and ns.ShowZoneMap then
		if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(chosen.zoneMap, true) end
		ns.ShowZoneMap(chosen.zoneMap, true, true)
	end
	-- Auto-swap the left map pane to this dungeon's live Dungeon Journal / OpenMap floor view.
	ns.OpenDungeonMapForContext(ui.dungeonActiveLock, true, true)
	if ns.Refresh then
		ns.Refresh()
	elseif ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
	ui.scrollPx = 0
	if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
	if ns.RenderPanelRows then ns.RenderPanelRows() end
end

local function SyncMapToTab(tabKey)
	if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
	if tabKey == "zone" then
		if ns.HasZoneSelectLock and ns.HasZoneSelectLock() then
			local zMap = ns.ActiveZoneContext and ns.ActiveZoneContext() or nil
			local curVZ = (ns.ViewZoneMap and ns.ViewZoneMap()) or (ns.CurrentMap and ns.CurrentMap())
			if zMap and (curVZ ~= zMap or (ns.IsRefLayerZoomedOut and ns.IsRefLayerZoomedOut())) then
				if ns.Calibrate then ns.Calibrate() end
				if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(zMap, true) end
				if ns.ShowZoneMap then ns.ShowZoneMap(zMap, true, true) end
			end
		end
	elseif tabKey == "dungeon" then
		local zMap, activeDung
		if ns.ActiveDungeonContext then
			zMap, activeDung = ns.ActiveDungeonContext()
		end
		local d = activeDung and activeDung.dungeon or nil
		local wantDungeonMap = (ui.dungeonMapPref ~= "world")
		if activeDung and not activeDung.fromView then
			if wantDungeonMap and not (ns.IsDungeonViewShown and ns.IsDungeonViewShown()) then
				if not ns.OpenDungeonMapForContext(activeDung, true, true) then
					if d and d.pin and d.pin ~= 0 then
						if ns.Calibrate then ns.Calibrate() end
						if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(d.pin) end
						if ns.ShowPinMap then ns.ShowPinMap(d.pin, false, true, true) end
					elseif zMap and ns.ShowZoneMap then
						if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(zMap, true) end
						ns.ShowZoneMap(zMap, true, true)
					end
				end
			elseif not wantDungeonMap then
				if d and d.pin and d.pin ~= 0 then
					if ns.Calibrate then ns.Calibrate() end
					if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(d.pin) end
					if ns.ShowPinMap then ns.ShowPinMap(d.pin, false, true, true) end
				elseif zMap and ns.ShowZoneMap then
					if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(zMap, true) end
					ns.ShowZoneMap(zMap, true, true)
				end
			end
		elseif d then
			if (ns.HasDungeonSelectLock and ns.HasDungeonSelectLock()) or (ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon) then
				if d.pin and d.pin ~= 0 then
					if ns.Calibrate then ns.Calibrate() end
					if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(d.pin) end
					if ns.ShowPinMap then ns.ShowPinMap(d.pin, false, true, true) end
				elseif zMap and ns.ShowZoneMap then
					if ns.NoteSidebarNavTarget then ns.NoteSidebarNavTarget(zMap, true) end
					ns.ShowZoneMap(zMap, true, true)
				end
			end
			if wantDungeonMap and not (ns.IsDungeonViewShown and ns.IsDungeonViewShown()) then
				ns.OpenDungeonMapForContext(activeDung, true, true)
			end
		end
	elseif tabKey == "tracker" then
		local fq = ns.ActiveFocusQuest and ns.ActiveFocusQuest() or nil
		if not (fq and ns.ShowQuestFocusMap and ns.ShowQuestFocusMap(fq, true)) then
			if ns.ShowPlayerMap then ns.ShowPlayerMap(true) end
		end
	end
end

function ns.SelectSidebarTab(tabKey)
	if not ns.db then return end
	local curTab = ns.db.panelTab or "layers"
	local searching = ui.found ~= nil
	local hasGatherSearch = (curTab == "gather") and (ns.GatherSearchText and ns.GatherSearchText() ~= "")
	local hasDropsSearch = (curTab == "drops") and (ns.DropsSearchText and ns.DropsSearchText() ~= "")
	local hasItemsSearch = (curTab == "items") and (ns.ItemsSearchText and ns.ItemsSearchText() ~= "")
	local dungShown = ns.IsDungeonViewShown and ns.IsDungeonViewShown() or false

	if not searching and curTab == tabKey then
		if tabKey == "gather" then
			Sound("IG_CHARACTER_INFO_TAB")
			if hasGatherSearch then
				SetSearchQuiet("")
				if ns.OnLayerChanged then ns.OnLayerChanged() end
				return
			end
			if ns.SelectedGatherMaterial and ns.SelectedGatherMaterial() ~= nil and ns.SelectGatherMaterial then
				ns.SelectGatherMaterial("__all__", true)
				return
			end
			if ui.scrollPx > 0 then
				ui.scrollPx = 0
				if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
				if ns.RenderPanelRows then ns.RenderPanelRows() end
			end
			return
		end
		if tabKey == "drops" then
			Sound("IG_CHARACTER_INFO_TAB")
			if hasDropsSearch then
				SetSearchQuiet("")
				if ns.OnLayerChanged then ns.OnLayerChanged() end
				return
			end
			if ns.DropsFilter and ns.DropsFilter() ~= "all" and ns.SetDropsFilter then
				ns.SetDropsFilter("all", true)
				return
			end
			if ui.scrollPx > 0 then
				ui.scrollPx = 0
				if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
				if ns.RenderPanelRows then ns.RenderPanelRows() end
			end
			return
		end
		if tabKey == "items" then
			Sound("IG_CHARACTER_INFO_TAB")
			if hasItemsSearch then
				SetSearchQuiet("")
				if ns.OnLayerChanged then ns.OnLayerChanged() end
				return
			end
			if dungShown and ns.CloseDungeonView then
				ns.CloseDungeonView(true)
				if ns.RefreshControls then ns.RefreshControls() end
				return
			end
			if ns.DungeonItemsDungeon and ns.DungeonItemsDungeon() ~= "__all__" and ns.SelectDungeonItemsDungeon then
				ns.SelectDungeonItemsDungeon("__all__", true)
				return
			end
			if ui.scrollPx > 0 then
				ui.scrollPx = 0
				if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
				if ns.RenderPanelRows then ns.RenderPanelRows() end
			end
			return
		end
		if ui.detailQuestID then
			Sound("IG_CHARACTER_INFO_TAB")
			ui.detailQuestID = nil
			ui.detailPin = nil
			if ns.OnLayerChanged then ns.OnLayerChanged() end
			return
		end
		if tabKey == "dungeon" and ui.dungeonBrowseOther then
			Sound("IG_CHARACTER_INFO_TAB")
			ui.dungeonBrowseOther = nil
			ui.dungeonZoneLock = nil
			ui.dungeonActiveLock = nil
			ui.invalidDungKey = nil
			ns.db.selectedDungeonKey = nil
			CloseDungeonViewKeepingPref()
			if ns.PinRefZone then ns.PinRefZone(nil) end
			if ns.HasCurrentInstanceMap and ns.HasCurrentInstanceMap() and ns.OpenCurrentInstanceMap then
				ui.dungeonMapPref = "dungeon"
				ns.OpenCurrentInstanceMap(true)
			end
			if ns.Refresh then ns.Refresh() elseif ns.OnLayerChanged then ns.OnLayerChanged() end
			return
		end
		if dungShown and ns.CloseDungeonView then
			Sound("IG_CHARACTER_INFO_TAB")
			ns.CloseDungeonView(true)
			if ns.RefreshControls then ns.RefreshControls() end
			return
		end
		if tabKey == "dungeon" and ns.HasDungeonContextLock and ns.HasDungeonContextLock()
			and not (ns.HasDungeonSelectLock and ns.HasDungeonSelectLock()) then
			Sound("IG_CHARACTER_INFO_TAB")
			if ns.ClearDungeonContext then ns.ClearDungeonContext() end
			if ns.Refresh then ns.Refresh() elseif ns.OnLayerChanged then ns.OnLayerChanged() end
			return
		end
		if tabKey == "zone" and ns.HasZoneContextLock and ns.HasZoneContextLock()
			and not (ns.HasZoneSelectLock and ns.HasZoneSelectLock()) then
			Sound("IG_CHARACTER_INFO_TAB")
			if ns.ClearZoneContext then ns.ClearZoneContext() end
			if ns.Refresh then ns.Refresh() elseif ns.OnLayerChanged then ns.OnLayerChanged() end
			return
		end
		Sound("IG_CHARACTER_INFO_TAB")
		if ui.scrollPx > 0 then
			ui.scrollPx = 0
			if ui.lastKey then ui.scrollByKey[ui.lastKey] = 0 end
			if ns.RenderPanelRows then ns.RenderPanelRows() end
		end
		SyncMapToTab(tabKey)
		return
	end

	local prevTab = curTab
	local prevZoneSel = ns.HasZoneSelectLock and ns.HasZoneSelectLock()
	PushNavState("tab")
	ui.detailQuestID = nil
	ui.detailPin = nil
	if dungShown and tabKey ~= "dungeon" then CloseDungeonViewKeepingPref() end
	ns.db.panelTab = tabKey
	if HasSearchText() then
		SetSearchQuiet("")
	end
	Sound("IG_CHARACTER_INFO_TAB")
	-- Keep Zone and Dungeon tab selections completely independent across tab switches.
	if tabKey == "dungeon" then
		if not (ui.dungeonActiveLock and ui.dungeonActiveLock.fromSelect) then
			ui.dungeonBrowseOther = nil
		end
		if ns.HydrateSelectedDungeon then ns.HydrateSelectedDungeon() end
		-- Switching from a selected Zone tab into Dungeon Auto snaps back to the player's zone
		-- so Dungeon Auto resolves the player's dungeon instead of the Zone tab's selected zone.
		if not (ns.HasDungeonSelectLock and ns.HasDungeonSelectLock())
			and not (ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon())
			and prevTab == "zone" and prevZoneSel and ns.ShowPlayerMap then
			ns.ShowPlayerMap(true, true)
		end
	elseif tabKey == "zone" then
		if ns.HydrateSelectedZone then ns.HydrateSelectedZone() end
		-- Switching from the Dungeon tab into Zone Auto snaps back to the player's zone so
		-- Zone Auto reflects the player's zone instead of whatever dungeon was being inspected.
		if not (ns.HasZoneSelectLock and ns.HasZoneSelectLock())
			and prevTab == "dungeon" and ns.ShowPlayerMap then
			ns.ShowPlayerMap(true, true)
		end
	end
	if tabKey == "zone" or tabKey == "dungeon" then
		if not ns.SetRefLayer(tabKey, true) and ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
	else
		-- Both `Base` and `Tracker` stay on the Base map layer (with all Tracker tab quests always visible at any zoom).
		if ns.UpdateFocus then ns.UpdateFocus(false) end
		if not ns.SetRefLayer(nil, true) then
			if ns.Refresh then
				ns.Refresh()
			elseif ns.OnLayerChanged then
				ns.OnLayerChanged()
			end
		end
	end
	SyncMapToTab(tabKey)
end

function ns.RevealQuestInPanel(pin, forceTab, _enableRefLayer, exactPin)
	local D = ns.DATA
	if not (ns.db and D and pin) then return end
	PushNavState(exactPin and "map_pin" or "tracker")
	if ns.IsDungeonViewShown and ns.IsDungeonViewShown() and ns.CloseDungeonView then
		ns.CloseDungeonView()
	end
	ui.detailQuestID = nil
	ui.detailPin = nil
	if HasSearchText() then SetSearchQuiet("") end
	local zMap = (ns.P and ns.P.zone[pin]) or (ns.ViewZoneMap and ns.ViewZoneMap()) or ns.CurrentMap()
	local viewZ = (ns.ViewZoneMap and ns.ViewZoneMap()) or ns.CurrentMap()
	local targetTab = forceTab
	if not targetTab then
		targetTab = (ns.IsDungeonQuestPin and ns.IsDungeonQuestPin(pin, zMap)) and "dungeon" or "zone"
	end
	ns.db.panelTab = targetTab
	local dMap, dName
	if targetTab == "dungeon" and ns.DungeonContextForPin then
		local preferMap = ui.dungeonZoneLock or (ui.dungeonActiveLock and ui.dungeonActiveLock.zoneMap) or zMap
		if ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon then
			local lockedD = ui.dungeonActiveLock.dungeon
			local pinCh = ns.ChainFor and ns.ChainFor(pin) or nil
			local pinIdx = pinCh and pinCh.num and pinCh.num[pin] or nil
			for _, qi in ipairs(lockedD.quests or {}) do
				if qi == pin or (pinIdx and pinCh.num[qi] and pinIdx <= pinCh.num[qi]) then
					dMap = ui.dungeonActiveLock.zoneMap or preferMap
					dName = lockedD.name
					break
				end
			end
		end
		if not dName then
			dMap, dName = ns.DungeonContextForPin(pin, preferMap)
		end
		if dName then
			local nk = ns.NormDungKey
			local lockedD = ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon
			local sameLock = lockedD ~= nil and ((nk and nk(dName) == nk(lockedD.name)) or dName == lockedD.name)
			if not sameLock then
				local drec, dm, did = ns.MatchDungeon and ns.MatchDungeon(dName) or nil
				if drec then
					ui.dungeonActiveLock = MakeDungeonContext(drec, dMap or dm, did, false)
					dMap = dMap or dm
				else
					ui.dungeonActiveLock = nil
				end
				ui.invalidDungKey = nil
				ns.db.selectedDungeonKey = nil
			end
		else
			ui.dungeonActiveLock = nil
			ui.invalidDungKey = nil
			ns.db.selectedDungeonKey = nil
		end
		if dMap then
			ui.dungeonZoneLock = dMap
		else
			ui.dungeonZoneLock = nil
		end
		local curDung = ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() or nil
		if curDung and curDung.dungeon and dName then
			local nk = ns.NormDungKey
			local same = nk and nk(dName) == nk(curDung.dungeon.name) or (dName == curDung.dungeon.name)
			ui.dungeonBrowseOther = (not same) and true or nil
		end
	elseif targetTab == "zone" then
		local selZone = (ui.zoneSelectLock and ui.zoneContextLock) or (ns.db and ns.db.selectedZoneMap) or nil
		if selZone and zMap == selZone then
			ui.zoneContextLock = zMap
			ui.zoneSelectLock = true
		else
			ui.zoneContextLock = (zMap and zMap ~= viewZ) and zMap or nil
			ui.zoneSelectLock = nil
			ns.db.selectedZoneMap = nil
		end
	end
	local minimal = ns.db and ns.db.minimalQuestInfo == true
	local ch = ((not minimal) or targetTab == "dungeon") and ns.ChainFor and ns.ChainFor(pin) or nil
	local bucketState = ns.PinQuestState and ns.PinQuestState(pin) or nil
	if ch and #ch.steps > 1 then
		ui.expandedChains[ch.steps[1]] = true
		local activePin, _, inLogPin, allDone = ns.ChainProgress(ch, ch.steps[1])
		if allDone then
			bucketState = "done"
		elseif inLogPin then
			bucketState = ns.PinQuestState(inLogPin)
		else
			bucketState = ns.PinQuestState(activePin)
		end
	end
	if ns.db.zoneFold then
		if bucketState == "ready" or bucketState == "log" then
			ns.db.zoneFold.active = false
		elseif bucketState == "locked" then
			ns.db.zoneFold.locked = false
		elseif bucketState == "done" then
			ns.db.zoneFold.done = false
		else
			ns.db.zoneFold.avail = false
		end
		if dName then
			ns.db.zoneFold["dung:" .. dName] = false
			ns.db.zoneFold["in:dung:" .. dName] = false
			ns.db.zoneFold["dung:onchain:" .. dName] = false
			ns.db.zoneFold["dung:quests:" .. dName] = false
		end
	end
	ui.revealPin = (exactPin or (minimal and targetTab ~= "dungeon")) and pin or ((ns.ResolveActiveChainPin and ns.ResolveActiveChainPin(pin)) or pin)
	local lockMap = targetTab == "dungeon" and ui.dungeonZoneLock or ui.zoneContextLock
	if lockMap and ns.NoteSidebarNavTarget then
		ns.NoteSidebarNavTarget(lockMap, true)
	end
	if ns.UpdatePanel then ns.UpdatePanel() end
	if not ns.SetRefLayer(targetTab, true, true) then
		if lockMap and ns.SwitchRefZone then
			ns.SwitchRefZone(lockMap)
		elseif ns.PinRefZone then
			ns.PinRefZone(nil)
		end
	end
	if ns.OnLayerChanged then ns.OnLayerChanged() end
end

---------------------------------------------------------------------------
-- Dungeon Floor Map Navigation Hooks (Stitch/Dungeons.lua)
---------------------------------------------------------------------------
function ns.BeforeOpenDungeonMap(pin, title)
	PushNavState("dungeon")
	ui.dungeonOpenPin = pin
	ui.dungeonOpenName = title
end

function ns.CancelOpenDungeonMap()
	local top = ui.history[#ui.history]
	if top and top.reason == "dungeon" then
		table.remove(ui.history)
	end
	ui.dungeonOpenPin, ui.dungeonOpenName = nil, nil
end

local function MatchDungeonPin(instName)
	local D = ns.DATA
	if not (instName and D and D.dungeons and ns.NormDungKey) then return nil end
	local want = ns.NormDungKey(instName)
	if want == "" then return nil end
	for _, dlist in pairs(D.dungeons) do
		for _, d in ipairs(dlist) do
			if d.pin and d.pin ~= 0 then
				local k = ns.NormDungKey(d.name)
				if k == want or want:find(k, 1, true) or k:find(want, 1, true) then
					return d.pin
				end
			end
		end
	end
	return nil
end

function ns.OnDungeonViewChanged(shown, instName)
	local D = ns.DATA
	if shown then
		ui.dungeonMapPref = "dungeon"
		local curDung = ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() or nil
		if not curDung then
			ui.dungeonBrowseOther = nil
		elseif instName then
			local matchedD = ns.MatchDungeon and select(1, ns.MatchDungeon(instName)) or nil
			local same = (matchedD ~= nil and matchedD == curDung.dungeon)
			if not same and ns.NormDungKey and curDung.dungeon then
				local ik = ns.NormDungKey(instName)
				local ck = ns.NormDungKey(curDung.dungeon.name)
				same = ik ~= "" and ck ~= "" and (ik == ck or ik:find(ck, 1, true) or ck:find(ik, 1, true))
			end
			if same then
				local selD = ui.dungeonActiveLock and ui.dungeonActiveLock.fromSelect and ui.dungeonActiveLock.dungeon
				local selIsOther = selD ~= nil and selD ~= curDung.dungeon
					and not (ns.NormDungKey and curDung.dungeon and ns.NormDungKey(selD.name) == ns.NormDungKey(curDung.dungeon.name))
				ui.dungeonBrowseOther = selIsOther and true or nil
			else
				ui.dungeonBrowseOther = true
			end
		end
		if instName then
			ui.dungeonOpenName = instName
			if ui.dungeonOpenPin and D and D.title[ui.dungeonOpenPin] and ns.NormDungKey then
				local pk = ns.NormDungKey(D.title[ui.dungeonOpenPin])
				local ik = ns.NormDungKey(instName)
				if pk ~= ik and not ik:find(pk, 1, true) and not pk:find(ik, 1, true) then
					ui.dungeonOpenPin = nil
				end
			end
			if not ui.dungeonOpenPin then
				ui.dungeonOpenPin = MatchDungeonPin(instName)
			end
		end
	else
		ui.dungeonOpenPin, ui.dungeonOpenName = nil, nil
		if not ui.suppressDungPrefSync and WorldMapFrame and WorldMapFrame:IsShown()
			and ns.db and ns.db.panelTab == "dungeon" then
			ui.dungeonMapPref = "world"
		end
	end
	if ui.ready then
		if ns.db and ns.db.panelTab == "dungeon" and not ui.found and ns.OnLayerChanged then
			ns.OnLayerChanged()
		elseif ns.RefreshControls then
			ns.RefreshControls()
		end
	end
end

function ns.RevealDungeonBoss(bossName)
	if not (ui.ready and ns.db and type(bossName) == "string" and bossName ~= "") then return end
	local switched = (ns.db.panelTab ~= "dungeon") or (ui.found ~= nil) or (ui.detailQuestID ~= nil)
	if switched then PushNavState("boss_pin") end
	ui.detailQuestID = nil
	ui.detailPin = nil
	if HasSearchText() then SetSearchQuiet("") end
	ns.db.panelTab = "dungeon"
	local _, activeDung = nil, nil
	if ns.ActiveDungeonContext then
		_, activeDung = ns.ActiveDungeonContext()
	end
	if activeDung and activeDung.dungeon then
		local lockedD = ui.dungeonActiveLock and ui.dungeonActiveLock.dungeon
		if lockedD then
			local nk = ns.NormDungKey
			local sameLock = lockedD == activeDung.dungeon
				or (nk and nk(lockedD.name) == nk(activeDung.dungeon.name))
			if not sameLock and ns.ClearDungeonContext then
				ns.ClearDungeonContext()
				ui.invalidDungKey = nil
				ns.db.selectedDungeonKey = nil
			end
		elseif ui.dungeonZoneLock and activeDung.zoneMap and ui.dungeonZoneLock ~= activeDung.zoneMap then
			if ns.ClearDungeonContext then ns.ClearDungeonContext() end
			ui.invalidDungKey = nil
			ns.db.selectedDungeonKey = nil
		end
		local dName = activeDung.dungeon.name
		if ns.db.zoneFold and dName then
			ns.db.zoneFold["in:dung:" .. dName] = false
			ns.db.zoneFold["dung:" .. dName] = false
			ns.db.zoneFold["bosses:" .. dName] = false
		end
		local lootKey = tostring(activeDung.instID or dName) .. ":" .. bossName
		ui.expandedBossLoot[lootKey] = true
	elseif ns.ClearDungeonContext then
		ns.ClearDungeonContext()
		ui.invalidDungKey = nil
		ns.db.selectedDungeonKey = nil
	end
	ui.revealPin = nil
	ui.revealBoss = bossName
	if ns.UpdatePanel then ns.UpdatePanel() end
	if not (ns.SetRefLayer and ns.SetRefLayer("dungeon", true)) then
		if ns.OnLayerChanged then ns.OnLayerChanged() end
	end
end

function ns.InspectPinFromDungeonView(pin, instName)
	if not (ns.DATA and pin) then return end
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	if instName then
		ui.dungeonOpenName = instName
		ui.dungeonOpenPin = MatchDungeonPin(instName) or ui.dungeonOpenPin
	end
	local activePin = (ns.ResolveActiveChainPin and ns.ResolveActiveChainPin(pin)) or pin
	ns.SetFocusedPin(activePin, true)
	ns.RevealQuestInPanel(activePin, "dungeon", true)
	local target = ns.ActivePinTarget and ns.ActivePinTarget(activePin) or activePin
	if ns.SyncQuestDetailsPane then ns.SyncQuestDetailsPane(activePin) end
	ns.ShowPinMap(target, true)
end
