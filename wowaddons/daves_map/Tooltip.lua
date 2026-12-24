-- daves_map / Tooltip.lua
-- Rich map pin tooltip (`ns.ShowTooltip`), bottom-center minimizable Zone Level, Coordinates &
-- Gathering Materials banner (`ns.UpdateMapBanner`), and unmapped-quest HUD veil (`ns.ShowUnmappedQuestFallback`).

local _, ns = ...

local FACTION_NAME = { "Alliance", "Horde", "Neutral" }
local FACTION_COLOR = { { .3, .55, 1 }, { 1, .3, .3 }, { 1, .82, .2 } }

local state = {
	tipOwner = nil,
	tipPin = nil,
	tipDone = nil,
	tipLocked = nil,
	tipTrackedQ = nil,
	banner = nil,
	bannerMin = nil,
	bannerAt = nil,
	bannerLine = nil,
	bannerHeaderW = 0,
	bannerGatherKey = nil,
	bannerGatherW = 0,
	bannerGatherH = 0,
	bannerAppliedW = nil,
	bannerAppliedH = nil,
	playerProfs = nil,
	playerRanks = nil,
	profMask = nil,
	gatherIcons = {},
	mapByName = nil,
	veil = nil,
	toldNoMap = {},
}

---------------------------------------------------------------------------
-- Map Pin Tooltip
---------------------------------------------------------------------------
function ns.InvalidatePinTooltip()
	state.tipPin = nil
end

function ns.HidePinTooltipIfOwned(owner)
	if owner and GameTooltip:GetOwner() == owner then
		state.tipOwner = nil
		GameTooltip:Hide()
	end
end

local function LinkLine(label, list, base)
	if #list == 0 then return end
	local D = ns.DATA
	local here = ns.ZoneName(base)
	local names = {}
	for n, j in ipairs(list) do
		if n > 4 then names[#names + 1] = ("+%d more"):format(#list - 4); break end
		local z = ns.ZoneName(j)
		names[#names + 1] = D.title[j] .. ((z and z ~= here) and (" (" .. z .. ")") or "")
	end
	GameTooltip:AddLine(label .. table.concat(names, ", "), .8, .8, .8, true)
end

function ns.ShowTooltip(owner, i)
	local D = ns.DATA
	if not (D and i) then return end
	local stitch = ns.StitchWorld()
	local completed = ns.PinDone(i)
	local selPin = ns.FocusedPin()
	local isLocked = selPin ~= nil and selPin == i
	local trackedQ, trackedOwnerPin = nil, nil
	if ns.TrackedQuestForPin then
		trackedQ, trackedOwnerPin = ns.TrackedQuestForPin(i)
	end
	if GameTooltip:IsShown() and GameTooltip:GetOwner() == owner
		and state.tipOwner == owner and state.tipPin == i and state.tipDone == completed
		and state.tipLocked == isLocked and state.tipTrackedQ == trackedQ then
		return
	end
	state.tipOwner, state.tipPin, state.tipDone = owner, i, completed
	state.tipLocked, state.tipTrackedQ = isLocked, trackedQ

	local c = D.cats[D.cat[i]]
	local s = ns.CategoryStyle(D.cat[i])
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(D.title[i], 1, 1, 1, true)
	local zone = ns.ZoneName(i)
	GameTooltip:AddDoubleLine(c.title, zone or "", s.r, s.g, s.b, .7, .7, .7)
	if trackedQ then
		local qTitle = ns.QuestTitle(trackedQ) or (trackedOwnerPin and D.title[trackedOwnerPin]) or ("Quest #" .. tostring(trackedQ))
		local ready = ns.QuestReady(trackedQ) or ns.QuestComplete(trackedQ) == true
		GameTooltip:AddLine((ready and "|cffffd200Ready to Turn In:|r " or "|cff59ff73Tracked Quest:|r ") .. qTitle, .95, .95, .95, true)
	end
	local f = D.fac[i]
	if f ~= 0 then
		local fc = FACTION_COLOR[f]
		GameTooltip:AddLine(FACTION_NAME[f], fc[1], fc[2], fc[3])
	end
	local text = D.text[i]
	local rawDropsLine = nil
	if text ~= "" then
		for line in text:gmatch("[^\n]+") do
			if not line:find("Faction:") and not line:find("Side:") then
				if c.icon == "rare" and line:find("Drops:", 1, true) then
					rawDropsLine = line
				else
					GameTooltip:AddLine(line, .9, .9, .9, true)
				end
			end
		end
	end
	if c.icon == "rare" then
		local drops = D.drops and D.drops[i]
		if drops and #drops >= 2 then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Potential Known Drops:", 1, .82, .2)
			for k = 1, #drops, 2 do
				local itemID = drops[k]
				local rate10 = drops[k + 1] or 0
				local name, hex, icon, subLabel = ns.ItemDisplay(itemID)
				local leftTxt = ("|T%s:14:14:0:0:64:64:5:59:5:59|t |c%s%s|r"):format(
					tostring(icon or 134400), hex or "ffe8d8a8", name or ("Item #" .. tostring(itemID)))
				local rateTxt
				if rate10 > 0 then
					rateTxt = rate10 >= 100 and ("%d%%"):format(math.floor(rate10 / 10 + 0.5)) or ("%.1f%%"):format(rate10 / 10)
				end
				local rightTxt
				if subLabel and subLabel ~= "" and rateTxt then
					rightTxt = subLabel .. " - " .. rateTxt
				else
					rightTxt = rateTxt or subLabel or ""
				end
				if rightTxt ~= "" then
					GameTooltip:AddDoubleLine(leftTxt, rightTxt, 1, 1, 1, .72, .78, .84)
				else
					GameTooltip:AddLine(leftTxt, 1, 1, 1)
				end
			end
		elseif rawDropsLine then
			local listTxt = rawDropsLine:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s*Drops:%s*", "")
			if listTxt ~= "" then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine("Potential Known Drops:", 1, .82, .2)
				for itemName in listTxt:gmatch("[^,]+") do
					local clean = itemName:match("^%s*(.-)%s*$")
					if clean ~= "" then
						GameTooltip:AddLine("  - " .. clean, .92, .92, .92, true)
					end
				end
			end
		else
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Potential Known Drops: |cff888888None listed in QuestieDB|r", 1, .82, .2)
		end
	end
	if completed then GameTooltip:AddLine("Completed", .4, 1, .4) end
	local nextList = ns.NextOf(i)
	if c.icon == "quest" or c.icon == "repeatable" then
		local xp, exact = ns.PinXP(i, true)
		local xpTxt = ns.FormatXP(xp, exact)
		if xpTxt then
			GameTooltip:AddLine("|cffffd200Experience:|r " .. xpTxt .. (exact and "" or " |cff999999(est.)|r"), .95, .95, .95)
		end
		local rews = ns.PinRewards(i, true)
		local rewTxt = ns.FormatRewardSummary(rews, 4)
		if rewTxt then
			GameTooltip:AddLine("|cffffd200Rewards:|r " .. rewTxt, .95, .95, .95, true)
		end
		if (D.pre[i] and #D.pre[i] > 0) or (nextList and #nextList > 0) then
			local w = ns.ChainWorth(i)
			if w and w.totalSteps > 1 then
				local parts = {}
				if w.remSteps > 0 then
					parts[#parts + 1] = ("%d/%d steps left"):format(w.remSteps, w.totalSteps)
				else
					parts[#parts + 1] = ("Chain complete (%d steps)"):format(w.totalSteps)
				end
				local cxp = ns.FormatXP(w.xp, w.exactXP)
				if cxp then parts[#parts + 1] = cxp end
				local futTxt = ns.FormatRewardSummary(w.futureRewards, 3)
				GameTooltip:AddLine("|cff59ff73Chain worth:|r " .. table.concat(parts, "  -  "), .9, .95, .9, true)
				if futTxt then
					GameTooltip:AddLine("|cff59ff73Chain loot:|r " .. futTxt, .9, .95, .9, true)
				end
			end
		end
	end
	LinkLine("|cffff8c33Objectives:|r ", D.obj and D.obj[i] or {}, i)
	if D.endp[i] ~= 0 then LinkLine("|cffffd200Turn in:|r ", { D.endp[i] }, i) end
	LinkLine("|cff8ca6ffRequires:|r ", ns.EligiblePre(i), i)
	LinkLine("|cff59ff73Leads to:|r ", ns.EligibleNext(i), i)
	if D.dest[i] ~= 0 then LinkLine("|cff4de6ffTravels to:|r ", { D.dest[i] }, i) end

	local hint
	local fromCanvas = owner == (ns.HotButton and ns.HotButton())
	if c.icon == "instance" and stitch and stitch.enabled and stitch.DungeonMapsOn and stitch.DungeonMapsOn() then
		hint = "Click: open dungeon map"
	elseif not fromCanvas and (c.icon == "quest" or c.icon == "repeatable") and #ns.ChainFor(i).steps > 1 then
		hint = "Click: expand/collapse chain & show on map"
	elseif isLocked then
		hint = fromCanvas and "Click: clear highlight" or "Click: fly to location on map"
	elseif trackedQ or (ns.LogQuestIDForPin and ns.LogQuestIDForPin(i)) then
		hint = "Click: open quest text & highlight"
	else
		hint = fromCanvas and "Click: highlight on map" or "Click: fly to location on map"
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(hint .. "\nShift/Ctrl-click: set a waypoint", .5, .8, 1)
	GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Bottom-Center Minimizable Zone Banner, Coordinates & Gathering Materials
---------------------------------------------------------------------------
local GATHER_SPEC = {
	m = { spell = 2575, fallback = 136248, skillID = 186, bit = 1, color = "ffe6b36a", label = "Ore" },
	h = { spell = 2366, fallback = 136246, skillID = 182, bit = 2, color = "ff78d97c", label = "Herbs" },
	s = { spell = 8613, fallback = 134366, skillID = 393, bit = 4, color = "ffd99b66", label = "Skin" },
	f = { spell = 7620, fallback = 136245, skillID = 356, bit = 8, color = "ff70c4f0", label = "Fish" },
}
local SKILL_TO_GATHER = { [186] = "m", [182] = "h", [393] = "s", [356] = "f" }
local GATHER_KEYS = { "m", "h", "s", "f" }
local TBL_TOP_Y = 22
local TBL_HDR_H = 17
local TBL_BODY_TOP_PAD = 4
local TBL_BODY_BOT_PAD = 5
local TBL_BODY_Y = TBL_TOP_Y + TBL_HDR_H + 1 + TBL_BODY_TOP_PAD
local COL_PAD_X = 7
local COL_MIN_TEXT_W = 52

local function GatherIconMarkup(key)
	local cached = state.gatherIcons[key]
	if cached then return cached end
	local spec = GATHER_SPEC[key]
	local tex = nil
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, t = pcall(C_Spell.GetSpellTexture, spec.spell)
		if ok and t and not issecretvalue(t) then tex = t end
	end
	local markup = ("|T%s:11:11:0:0:64:64:5:59:5:59|t"):format(tostring(tex or spec.fallback))
	state.gatherIcons[key] = markup
	return markup
end

local function RecordGatherRank(ranks, gk, eff)
	if type(eff) ~= "number" or issecretvalue(eff) or eff < 0 then return end
	if not ranks[gk] or eff > ranks[gk] then
		ranks[gk] = eff
	end
end

local function PlayerGatherProfessions()
	if state.playerProfs then return state.playerProfs, state.profMask end
	local profs = { m = false, h = false, s = false, f = false }
	local ranks = {}
	if GetProfessions and GetProfessionInfo then
		local p1, p2, arch, fish, cook, firstAid = GetProfessions()
		if fish and not issecretvalue(fish) then profs.f = true end
		local slots = { p1, p2, arch, fish, cook, firstAid }
		for i = 1, 6 do
			local idx = slots[i]
			if idx and not issecretvalue(idx) then
				local _, _, rank, _, _, _, skillLine, rankMod = GetProfessionInfo(idx)
				local gk = (type(skillLine) == "number" and not issecretvalue(skillLine)) and SKILL_TO_GATHER[skillLine] or (i == 4 and "f" or nil)
				if gk then
					profs[gk] = true
					if type(rank) == "number" and not issecretvalue(rank) then
						local modVal = (type(rankMod) == "number" and not issecretvalue(rankMod)) and rankMod or 0
						RecordGatherRank(ranks, gk, rank + modVal)
					end
				end
			end
		end
	end
	if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
		for i = 1, #GATHER_KEYS do
			local k = GATHER_KEYS[i]
			local ok, sInfo = pcall(C_SkillInfo.GetSkillLineInfoByID, GATHER_SPEC[k].skillID)
			if ok and type(sInfo) == "table" and not issecretvalue(sInfo) then
				local mr = sInfo.maxRank
				if type(mr) == "number" and not issecretvalue(mr) and mr > 0 then
					profs[k] = true
					local r = sInfo.rank
					if type(r) == "number" and not issecretvalue(r) then
						local tp = (type(sInfo.tempPoints) == "number" and not issecretvalue(sInfo.tempPoints)) and sInfo.tempPoints or 0
						local mv = (type(sInfo.modifier) == "number" and not issecretvalue(sInfo.modifier)) and sInfo.modifier or 0
						RecordGatherRank(ranks, k, r + tp + mv)
					end
				end
			end
		end
	end
	local mask = 0
	for i = 1, #GATHER_KEYS do
		local k = GATHER_KEYS[i]
		if profs[k] then mask = mask + GATHER_SPEC[k].bit end
	end
	state.playerProfs, state.playerRanks, state.profMask = profs, ranks, mask
	return profs, mask
end
ns.PlayerGatherProfessions = PlayerGatherProfessions

function ns.PlayerGatherSkillRanks()
	if not state.playerRanks then
		PlayerGatherProfessions()
	end
	return state.playerRanks
end

function ns.InvalidateMapBanner()
	state.bannerGatherKey = nil
	state.bannerLine = nil
	state.bannerAt = nil
	state.bannerAppliedW = nil
	state.bannerAppliedH = nil
	if WorldMapFrame and WorldMapFrame:IsVisible() then
		local inDung = ns.IsDungeonViewShown and ns.IsDungeonViewShown() == true or false
		ns.UpdateMapBanner(inDung)
	end
end

function ns.RefreshBannerProfessions()
	state.playerProfs = nil
	state.playerRanks = nil
	state.profMask = nil
	ns.InvalidateMapBanner()
	if ns.RefreshFarmClusters then
		ns.RefreshFarmClusters()
	elseif ns.db and ns.db.panelTab == "gather" and WorldMapFrame and WorldMapFrame:IsShown() and ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
end

local function FormatGatherHeader(key)
	local spec = GATHER_SPEC[key]
	return ("%s |c%s%s|r"):format(GatherIconMarkup(key), spec.color, spec.label)
end

local function SafeWidth(fs)
	local w = fs and fs:GetStringWidth()
	return (type(w) == "number" and not issecretvalue(w)) and w or 0
end

local function SafeHeight(fs)
	local h = fs and fs:GetStringHeight()
	return (type(h) == "number" and not issecretvalue(h)) and h or 12
end

local function BannerFrameLevel()
	local top = WorldMapFrame:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_TOPMOST") + 6
	local S
	if ns.StitchWorld then
		local _
		_, S = ns.StitchWorld()
	end
	if S and S.LiveArtTop and S.artTop then
		local live = S.LiveArtTop()
		if type(live) == "number" and not issecretvalue(live) and live > S.artTop then
			top = top + (live - S.artTop)
		end
	end
	if ns.OverlayLevel then
		top = math.max(top, ns.OverlayLevel() + 20)
	end
	return math.min(top, 9860)
end

local function SetBannerMinimized(minimized)
	if not ns.db then return end
	ns.db.mapBannerMinimized = minimized == true
	if ns.Sound then
		ns.Sound(minimized and "IG_MAINMENU_OPTION_CHECKBOX_OFF" or "IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	ns.InvalidateMapBanner()
end

local function EnsureBanner()
	if state.banner then return state.banner end
	local b = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer, "BackdropTemplate")
	b:SetHeight(22)
	b:SetPoint("BOTTOM", 0, 8)
	b:SetFrameLevel(BannerFrameLevel())
	b:EnableMouse(false)
	b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	b:SetBackdropColor(0.05, 0.05, 0.07, 0.86)
	b:SetBackdropBorderColor(0.62, 0.48, 0.25, 0.85)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("TOP", 0, -5)
	b.text:SetWordWrap(false)

	local minBtn = CreateFrame("Button", nil, b)
	minBtn:SetSize(18, 18)
	minBtn:SetPoint("TOPRIGHT", -3, -2)
	minBtn:SetFrameLevel(b:GetFrameLevel() + 1)
	minBtn:SetHitRectInsets(-2, -2, -2, -2)
	minBtn:RegisterForClicks("LeftButtonUp")
	local mIcon = minBtn:CreateTexture(nil, "ARTWORK")
	mIcon:SetSize(12, 12)
	mIcon:SetPoint("CENTER")
	mIcon:SetTexture(ns.MEDIA .. "minus")
	mIcon:SetAlpha(0.78)
	local mHl = minBtn:CreateTexture(nil, "HIGHLIGHT")
	mHl:SetSize(12, 12)
	mHl:SetPoint("CENTER")
	mHl:SetTexture(ns.MEDIA .. "minus")
	mHl:SetBlendMode("ADD")
	mHl:SetAlpha(0.45)
	minBtn:SetScript("OnClick", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		SetBannerMinimized(true)
	end)
	minBtn:SetScript("OnEnter", function(self)
		mIcon:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Minimize Map Info", 1, 0.82, 0.2)
		GameTooltip:AddLine("Collapse zone coordinates and gathering materials into a compact bottom button.", 0.9, 0.9, 0.9, true)
		GameTooltip:Show()
	end)
	minBtn:SetScript("OnLeave", function(self)
		mIcon:SetAlpha(0.78)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	minBtn:SetScript("OnHide", function(self)
		mIcon:SetAlpha(0.78)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	b.minBtn = minBtn

	b.div = b:CreateTexture(nil, "ARTWORK", nil, 0)
	b.div:SetColorTexture(0.62, 0.48, 0.25, 0.45)
	b.div:SetHeight(1)
	b.div:SetPoint("TOPLEFT", 1, -21)
	b.div:SetPoint("TOPRIGHT", -1, -21)
	b.div:Hide()

	b.tblHdrBg = b:CreateTexture(nil, "ARTWORK", nil, -2)
	b.tblHdrBg:SetColorTexture(0.10, 0.09, 0.08, 0.72)
	b.tblHdrBg:SetHeight(TBL_HDR_H)
	b.tblHdrBg:SetPoint("TOPLEFT", 1, -TBL_TOP_Y)
	b.tblHdrBg:SetPoint("TOPRIGHT", -1, -TBL_TOP_Y)
	b.tblHdrBg:Hide()

	b.tblHdrDiv = b:CreateTexture(nil, "ARTWORK", nil, 0)
	b.tblHdrDiv:SetColorTexture(0.62, 0.48, 0.25, 0.30)
	b.tblHdrDiv:SetHeight(1)
	b.tblHdrDiv:SetPoint("TOPLEFT", 1, -(TBL_TOP_Y + TBL_HDR_H))
	b.tblHdrDiv:SetPoint("TOPRIGHT", -1, -(TBL_TOP_Y + TBL_HDR_H))
	b.tblHdrDiv:Hide()

	b.gatherCols = {}
	for k = 1, 4 do
		local hdr = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hdr:SetJustifyH("LEFT")
		hdr:SetJustifyV("MIDDLE")
		hdr:SetWordWrap(false)
		hdr:Hide()
		local val = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		val:SetJustifyH("LEFT")
		val:SetJustifyV("TOP")
		val:SetWordWrap(true)
		val:SetSpacing(1)
		val:Hide()
		b.gatherCols[k] = { hdr = hdr, val = val }
	end
	b.gatherVDivs = {}
	for k = 1, 3 do
		local v = b:CreateTexture(nil, "ARTWORK", nil, 0)
		v:SetColorTexture(0.62, 0.48, 0.25, 0.26)
		v:SetWidth(1)
		v:Hide()
		b.gatherVDivs[k] = v
	end
	state.banner = b
	return b
end

local function EnsureBannerMin()
	if state.bannerMin then return state.bannerMin end
	local btn = CreateFrame("Button", nil, WorldMapFrame.ScrollContainer)
	btn:SetSize(84, 20)
	btn:SetPoint("BOTTOM", 0, 6)
	btn:SetFrameLevel(BannerFrameLevel())
	btn:RegisterForClicks("LeftButtonUp")
	if ns.AddBrassPillSlices then
		ns.AddBrassPillSlices(btn, "BACKGROUND", 10)
		ns.AddBrassPillSlices(btn, "HIGHLIGHT", 10, "ADD", 0.35)
	end
	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(11, 11)
	icon:SetPoint("LEFT", 8, 0)
	icon:SetTexture(ns.MEDIA .. "plus")
	icon:SetAlpha(0.9)
	local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lbl:SetPoint("LEFT", icon, "RIGHT", 4, 0)
	lbl:SetWordWrap(false)
	lbl:SetText("|cffe8d8a8Map Info|r")
	btn.lbl = lbl
	btn:Show()
	btn:SetWidth(math.max(78, math.ceil(SafeWidth(lbl) + 30)))
	btn:SetScript("OnClick", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		SetBannerMinimized(false)
	end)
	btn:SetScript("OnEnter", function(self)
		icon:SetAlpha(1)
		lbl:SetText("|cffffd200Map Info|r")
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Expand Map Info", 1, 0.82, 0.2)
		GameTooltip:AddLine("Show zone level range, coordinates, and gathering materials.", 0.9, 0.9, 0.9, true)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function(self)
		icon:SetAlpha(0.9)
		lbl:SetText("|cffe8d8a8Map Info|r")
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	btn:SetScript("OnHide", function(self)
		icon:SetAlpha(0.9)
		lbl:SetText("|cffe8d8a8Map Info|r")
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	state.bannerMin = btn
	return btn
end

local function HideGatherTable(b)
	b.div:Hide()
	b.tblHdrBg:Hide()
	b.tblHdrDiv:Hide()
	for k = 1, 4 do
		local col = b.gatherCols[k]
		col.hdr:Hide()
		col.val:Hide()
	end
	for k = 1, 3 do
		b.gatherVDivs[k]:Hide()
	end
end

local function AllocateColumnWidths(cols, maxBannerW, headerBucket)
	local n = #cols
	local usableMax = math.max(n * 32, maxBannerW - 2 - (n - 1))
	local minW, idealW = {}, {}
	local sumMin, sumIdeal = 0, 0
	local widestIdx, widestVal = 1, -1
	for c = 1, n do
		local col = cols[c]
		local mw = math.ceil(math.max(col.hdrW + 2, COL_MIN_TEXT_W)) + COL_PAD_X * 2
		local iw = math.max(mw, math.ceil(col.valW) + COL_PAD_X * 2 + 4)
		minW[c] = mw
		idealW[c] = iw
		sumMin = sumMin + mw
		sumIdeal = sumIdeal + iw
		if col.valW > widestVal then
			widestVal = col.valW
			widestIdx = c
		end
	end
	if sumMin > usableMax then
		local scale = usableMax / sumMin
		local newSum = 0
		for c = 1, n do
			minW[c] = math.max(24, math.floor(minW[c] * scale))
			if idealW[c] < minW[c] then idealW[c] = minW[c] end
			newSum = newSum + minW[c]
		end
		if newSum > usableMax then
			local excess = newSum - usableMax
			for c = 1, n do
				local take = math.min(excess, math.max(0, minW[c] - 24))
				minW[c] = minW[c] - take
				excess = excess - take
				if excess <= 0 then break end
			end
		end
	end

	local natTableW = sumIdeal + (n - 1) + 2
	local colW = {}
	if natTableW <= maxBannerW then
		local finalW = math.min(maxBannerW, math.max(headerBucket, natTableW))
		local usable = finalW - 2 - (n - 1)
		local slack = usable - sumIdeal
		local addEach = slack > 0 and math.floor(slack / n) or 0
		local addRem = slack > 0 and (slack - addEach * n) or 0
		for c = 1, n do
			colW[c] = idealW[c] + addEach
		end
		if addRem > 0 then
			colW[widestIdx] = colW[widestIdx] + addRem
		end
		return colW, finalW
	end

	-- Water-filling proportional allocation so wrapping columns equalize line height
	local usable = usableMax
	local locked = {}
	local rem = usable
	local freeCount = n
	while freeCount > 0 do
		local textRem = math.max(0, rem - freeCount * (COL_PAD_X * 2))
		local vTot = 0
		for c = 1, n do
			if not locked[c] then
				vTot = vTot + math.max(1, cols[c].valW)
			end
		end
		local lockedMin = false
		for c = 1, n do
			if not locked[c] then
				local share = COL_PAD_X * 2 + textRem * (math.max(1, cols[c].valW) / vTot)
				if share < minW[c] then
					locked[c] = true
					colW[c] = minW[c]
					rem = rem - minW[c]
					freeCount = freeCount - 1
					lockedMin = true
				end
			end
		end
		if not lockedMin then
			local lockedIdeal = false
			for c = 1, n do
				if not locked[c] then
					local share = COL_PAD_X * 2 + textRem * (math.max(1, cols[c].valW) / vTot)
					if share >= idealW[c] then
						locked[c] = true
						colW[c] = idealW[c]
						rem = rem - idealW[c]
						freeCount = freeCount - 1
						lockedIdeal = true
					end
				end
			end
			if not lockedIdeal then
				local assigned = 0
				local lastFree = nil
				for c = 1, n do
					if not locked[c] then lastFree = c end
				end
				for c = 1, n do
					if not locked[c] then
						local w
						if c == lastFree then
							w = math.max(minW[c], rem - assigned)
						else
							local share = COL_PAD_X * 2 + textRem * (math.max(1, cols[c].valW) / vTot)
							w = math.max(minW[c], math.min(idealW[c], math.floor(share)))
						end
						colW[c] = w
						assigned = assigned + w
					end
				end
				break
			end
		end
	end

	local sumW = 0
	for c = 1, n do
		sumW = sumW + (colW[c] or minW[c])
	end
	local diff = usable - sumW
	if diff ~= 0 then
		colW[widestIdx] = math.max(24, (colW[widestIdx] or minW[widestIdx]) + diff)
	end
	return colW, maxBannerW
end

local function LayoutBannerGather(b, zMap, info, maxBannerW, headerBucket)
	local D = ns.DATA
	local showGather = ns.db and ns.db.mapBannerGather ~= false
	local myProfOnly = ns.db and ns.db.mapBannerMyProfOnly == true
	local profs, profMask
	if showGather and myProfOnly then
		profs, profMask = PlayerGatherProfessions()
	else
		profMask = -1
	end
	local gKey = ("%s:%d:%d:%d:%d"):format(
		tostring(zMap or 0), showGather and 1 or 0, profMask, maxBannerW, headerBucket)
	if gKey == state.bannerGatherKey then
		return
	end
	state.bannerGatherKey = gKey

	local gRec = (showGather and D and D.gather and info and info.mapType and info.mapType >= Enum.UIMapType.Zone)
		and D.gather[zMap] or nil
	local cols = {}
	if gRec then
		for i = 1, #GATHER_KEYS do
			local k = GATHER_KEYS[i]
			local txt = gRec[k]
			if type(txt) == "string" and txt ~= "" and (not myProfOnly or (profs and profs[k])) then
				local idx = #cols + 1
				local slot = b.gatherCols[idx]
				local hdrTxt = FormatGatherHeader(k)
				local valTxt = "|cffd8dde6" .. txt .. "|r"
				slot.hdr:Show()
				slot.hdr:SetWidth(0)
				slot.hdr:SetHeight(TBL_HDR_H)
				slot.hdr:SetText(hdrTxt)
				slot.val:Show()
				slot.val:SetWidth(0)
				slot.val:SetHeight(0)
				slot.val:SetText(valTxt)
				cols[idx] = {
					hdrTxt = hdrTxt,
					valTxt = valTxt,
					hdrW = SafeWidth(slot.hdr),
					valW = SafeWidth(slot.val),
				}
			end
		end
	end

	local nCols = #cols
	if nCols == 0 then
		HideGatherTable(b)
		state.bannerGatherW = 0
		state.bannerGatherH = 22
		return
	end

	local colW, finalW = AllocateColumnWidths(cols, maxBannerW, headerBucket)
	local x = 1
	local maxBodyH = 12
	for c = 1, 4 do
		local slot = b.gatherCols[c]
		if c <= nCols then
			local w = colW[c]
			local textW = math.max(16, w - COL_PAD_X * 2)
			slot.hdr:ClearAllPoints()
			slot.hdr:SetPoint("TOPLEFT", b, "TOPLEFT", x + COL_PAD_X, -TBL_TOP_Y)
			slot.hdr:SetSize(textW, TBL_HDR_H)
			slot.hdr:SetText(cols[c].hdrTxt)
			slot.hdr:Show()

			slot.val:ClearAllPoints()
			slot.val:SetPoint("TOPLEFT", b, "TOPLEFT", x + COL_PAD_X, -TBL_BODY_Y)
			slot.val:SetWidth(textW)
			slot.val:SetHeight(0)
			slot.val:SetText(cols[c].valTxt)
			slot.val:Show()
			local lh = math.max(12, math.ceil(SafeHeight(slot.val)))
			if lh > maxBodyH then maxBodyH = lh end

			x = x + w
			if c < nCols then
				local v = b.gatherVDivs[c]
				v:ClearAllPoints()
				v:SetPoint("TOPLEFT", b, "TOPLEFT", x, -TBL_TOP_Y)
				v:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", x, 1)
				v:Show()
				x = x + 1
			end
		else
			slot.hdr:Hide()
			slot.val:Hide()
		end
	end
	for c = nCols, 3 do
		b.gatherVDivs[c]:Hide()
	end

	b.div:Show()
	b.tblHdrBg:Show()
	b.tblHdrDiv:Show()
	state.bannerGatherW = finalW
	state.bannerGatherH = TBL_BODY_Y + maxBodyH + TBL_BODY_BOT_PAD
end

function ns.UpdateMapBanner(inDungeon)
	if not (ns.db and ns.db.mapBanner and ns.db.enabled and not inDungeon) then
		if state.banner then state.banner:Hide() end
		if state.bannerMin then state.bannerMin:Hide() end
		return
	end
	if ns.db.mapBannerMinimized then
		if state.banner then state.banner:Hide() end
		local btn = EnsureBannerMin()
		local fl = BannerFrameLevel()
		if btn:GetFrameLevel() ~= fl then btn:SetFrameLevel(fl) end
		if not btn:IsShown() then btn:Show() end
		return
	end
	if state.bannerMin and state.bannerMin:IsShown() then
		state.bannerMin:Hide()
	end
	if state.bannerLine and state.banner and state.banner:IsShown()
		and state.banner.minBtn and state.banner.minBtn:IsMouseMotionFocus() then
		return
	end
	local now = GetTime()
	if state.bannerAt and now - state.bannerAt < 0.05 then
		return
	end
	state.bannerAt = now
	local stitch, S = ns.StitchWorld()
	local over = ns.IsHoveringCanvas and ns.IsHoveringCanvas() or false
	local zMap, cx, cy
	if ns.IsSeamless() and stitch and S and S.ChainAt then
		local u, v
		if over then u, v = stitch.CursorWorld() end
		if not u then u, v = stitch.ViewNow() end
		if u then
			local list = S.ChainAt(u, v)
			for k = #list, 1, -1 do
				local id = list[k]
				local info = C_Map.GetMapInfo(id)
				if info and info.mapType >= Enum.UIMapType.Zone then
					zMap = id
					if over then cx, cy = stitch.FromWorld(id, u, v) end
					break
				end
			end
		end
	end
	if not zMap then
		zMap = ns.CurrentMap()
		if zMap and over then
			cx, cy = WorldMapFrame:GetNormalizedCursorPosition()
		end
	end
	local info = zMap and C_Map.GetMapInfo(zMap)
	if not (info and info.name) then
		if state.banner then state.banner:Hide() end
		return
	end
	local parts = { "|cffffe6b3" .. info.name .. "|r" }
	local D = ns.DATA
	local zl = D and D.zones and D.zones[zMap]
	if zl and info.mapType == Enum.UIMapType.Zone then
		local mid = math.floor((zl[1] + zl[2]) / 2)
		local dc = GetQuestDifficultyColor and GetQuestDifficultyColor(mid)
		local hex = dc and ("ff%02x%02x%02x"):format(math.floor(dc.r * 255 + .5), math.floor(dc.g * 255 + .5), math.floor(dc.b * 255 + .5)) or "ffd2b48c"
		local range = zl[1] == zl[2] and tostring(zl[1]) or (zl[1] .. "-" .. zl[2])
		parts[#parts + 1] = ("|c%s(%s)|r"):format(hex, range)
	end
	if cx and cy and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then
		parts[#parts + 1] = ("|cff888888-|r  %.1f, %.1f"):format(cx * 100, cy * 100)
	end
	local ppos = C_Map.GetPlayerMapPosition(zMap, "player")
	if ppos then
		local px, py = ppos.x, ppos.y
		if ppos.GetXY then px, py = ppos:GetXY() end
		if px and py and not issecretvalue(px) and not issecretvalue(py) and (px ~= 0 or py ~= 0) then
			parts[#parts + 1] = ("|cff888888-|r  |cff7fd4ffYou %.1f, %.1f|r"):format(px * 100, py * 100)
		end
	end
	local line = table.concat(parts, " ")
	local b = EnsureBanner()
	local fl = BannerFrameLevel()
	if b:GetFrameLevel() ~= fl then
		b:SetFrameLevel(fl)
		b.minBtn:SetFrameLevel(fl + 1)
	end
	if not b:IsShown() then b:Show() end
	local scW = WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer:GetWidth()
	scW = (type(scW) == "number" and not issecretvalue(scW) and scW > 120) and scW or 560
	local maxBannerW = math.max(260, math.floor(scW - 24))
	local maxHeaderW = math.max(120, maxBannerW - 48)
	local lineChanged = line ~= state.bannerLine
	if lineChanged then
		state.bannerLine = line
		b.text:SetWidth(0)
		b.text:SetText(line)
		state.bannerHeaderW = SafeWidth(b.text)
	end
	local headerBucket = math.min(maxBannerW, math.max(140, math.ceil((state.bannerHeaderW + 48) / 16) * 16))
	local prevGatherKey = state.bannerGatherKey
	LayoutBannerGather(b, zMap, info, maxBannerW, headerBucket)
	if lineChanged or prevGatherKey ~= state.bannerGatherKey then
		b.text:SetWidth(state.bannerHeaderW > maxHeaderW and maxHeaderW or 0)
		local wantW = math.min(maxBannerW, math.ceil(state.bannerGatherW > 0 and state.bannerGatherW or headerBucket))
		local wantH = state.bannerGatherH > 0 and state.bannerGatherH or 22
		if state.bannerAppliedW ~= wantW then
			state.bannerAppliedW = wantW
			b:SetWidth(wantW)
		end
		if state.bannerAppliedH ~= wantH then
			state.bannerAppliedH = wantH
			b:SetHeight(wantH)
		end
	end
end

---------------------------------------------------------------------------
-- Unmapped-Quest Zone Lookup & HUD Veil Overlay
---------------------------------------------------------------------------
local function QuestHeader(q)
	local idx = ns.QuestLogIndex(q)
	for k = idx or 0, 1, -1 do
		local info = ns.QuestInfo(k)
		if info and info.isHeader then return info.title end
	end
	return nil
end

local function MapNamed(name)
	if not state.mapByName then
		state.mapByName = {}
		local roots = { C_Map.GetFallbackWorldMapID and C_Map.GetFallbackWorldMapID() or 0, 946 }
		for _, root in ipairs(roots) do
			for _, info in ipairs(root ~= 0 and C_Map.GetMapChildrenInfo(root, nil, true) or {}) do
				if info.name and not state.mapByName[info.name] then state.mapByName[info.name] = info.mapID end
			end
		end
	end
	return state.mapByName[name]
end

local function ShowVeil(title, zone)
	if not state.veil then
		local v = CreateFrame("Button", nil, WorldMapFrame.ScrollContainer)
		v:SetAllPoints()
		v:SetFrameLevel(WorldMapFrame:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_TOPMOST") + 5)
		local bg = v:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, .82)
		v.title = v:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		v.title:SetPoint("BOTTOM", v, "CENTER", 0, 14)
		v.title:SetWidth(520)
		v.text = v:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		v.text:SetPoint("TOP", v, "CENTER", 0, 0)
		v.text:SetWidth(460)
		v.hint = v:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		v.hint:SetPoint("TOP", v.text, "BOTTOM", 0, -12)
		v.hint:SetText("Click to close")
		v:SetScript("OnClick", function(self) self:Hide() end)
		v:SetScript("OnHide", function(self) self:Hide() end)
		state.veil = v
	end
	state.veil.title:SetText(title)
	state.veil.text:SetText("No map location: the game has none for this quest, and QuestieDB doesn't list a spawn for it"
		.. (zone and (".\nThe quest log files it under " .. zone .. ", which has no map of its own.") or "."))
	state.veil.mapID = WorldMapFrame:GetMapID()
	state.veil:Show()
end

function ns.HideVeilIfMoved(curMap)
	if state.veil and state.veil:IsShown() and state.veil.mapID ~= curMap then
		state.veil:Hide()
	end
end

function ns.ShowUnmappedQuestFallback(q)
	local zone = QuestHeader(q)
	local mapID = zone and MapNamed(zone)
	local title = ns.QuestTitle(q) or tostring(q)
	if not mapID then
		ShowVeil(title, zone)
		return
	end
	if ns.ShowMapByID then ns.ShowMapByID(mapID) end
	if not state.toldNoMap[q] then
		state.toldNoMap[q] = true
		ns.Print(("no exact spot for \"%s\": showing its zone, %s."):format(title, zone))
	end
end
