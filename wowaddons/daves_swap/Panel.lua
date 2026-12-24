-- daves_swap / Panel.lua
-- Dave's brass/gold HUD main control panel built on a plain top-level frame with
-- a child DialogBorderTranslucentTemplate (never directly inherited) and 3-sliced brass pills.

local _, ns = ...

local PANEL_W = 286
local PANEL_H = 271
local PAD = 14
local CAP_PIPS = 10

local ui = {
	panel = nil,
	ticker = nil,
}

local function BuildPanelStatusLine(now)
	local swap = ns.GetActiveSwap()
	local held = ns.GetHeldSwap()

	if ns.GetPendingBoxAsk() then
		return "|cff5ae070Request ready in chat box|r - press Enter to send, Escape to cancel."
	end
	if ns.GetPendingWhoSearch() and not (swap and swap.where == "direct") then
		return "Searching your zone for available hosts..."
	end
	if swap then
		if swap.joinedAt then
			return ("In %s's group (%s) - waiting for shard transfer..."):format(
				tostring(swap.inviter or "host"),
				ns.FormatClock(now - swap.joinedAt)
			)
		elseif swap.inviter then
			return "|cff5ae070" .. swap.inviter .. " invited you|r - accept the invite to swap."
		elseif ns.IsWaitingForSwap(now) then
			local total, inviting, sameLayer, busyOrOff = ns.GetHeardSummary()
			local reach = swap.reach or 0
			if total > 0 then
				return ("%d heard (%d inviting, %d same layer, %d busy/off) - %s"):format(
					total, inviting, sameLayer, busyOrOff, ns.FormatClock(now - swap.at)
				)
			end
			if swap.where == "direct" then
				return ("Asked %d player%s in zone (%s)..."):format(
					reach, reach == 1 and "" or "s", ns.FormatClock(now - swap.at)
				)
			end
			return ("Waiting for a host in %s (%s)..."):format(swap.where or "chat", ns.FormatClock(now - swap.at))
		end
	end

	if held and ns.IsInSwapGroup() then
		if held.auto and held.leaveAt then
			local rem = held.leaveAt - now
			if rem <= 0.75 then
				return "|cff5ae070Swapped!|r Leaving group..."
			end
			return ("|cff5ae070Swapped!|r Leaving group in %ds..."):format(math.ceil(rem))
		end
		return "|cff5ae070Swapped!|r You can leave the group; your new layer stays."
	end

	local guestCount, guestName, guestAge = 0, nil, 0
	if ns.GetHostedGuestInfo then
		guestCount, guestName, guestAge = ns.GetHostedGuestInfo()
	end
	if guestCount > 0 then
		local isLeader = ns.IsUnitGroupLeader("player")
		if guestCount == 1 then
			local tail = isLeader and " (click Kick Guest)." or "."
			return ("|cffffb240Hosting %s (%ds)|r - guest has not left yet%s"):format(
				tostring(guestName or "guest"),
				math.floor(guestAge or 0),
				tail
			)
		end
		local tail = isLeader and " (click Kick Guests)." or "."
		return ("|cffffb240Hosting %d guests (%ds)|r - waiting for them to leave%s"):format(
			guestCount,
			math.floor(guestAge or 0),
			tail
		)
	end

	local notice = ns.GetSwapNotice(now)
	if notice then return notice end

	local inst = ns.GetInstanceName()
	if inst then
		return "Dungeons and raids are instanced and do not use open-world layers."
	end
	if not ns.IsHosting() then
		return "Hosting is OFF. Click Host to invite players asking for a layer."
	end
	local pause = ns.GetHostPauseReason()
	if pause then
		return "Hosting paused (" .. pause .. "). Resumes automatically."
	end
	local capWait = ns.GetZoneCapRemainingWait()
	if capWait > 0 then
		return ("Zone cap (%d/hr) used up. Resets in %s."):format(CAP_PIPS, ns.FormatClock(capWait))
	end
	if not ns.GetCurrentLayer() then
		return "Target or mouse over any NPC so your current layer is known."
	end
	return "Ready. Click Swap Layer to find a host on another layer."
end

function ns.ApplyPanelStyle()
	local p = ui.panel
	if not p then return end
	ns.ApplyDialogChrome(p.border.Bg, p.scrim, ns.db.panelOpacity or 90)
end

function ns.RefreshPanel()
	local p = ui.panel
	if not p or not p:IsShown() then return end
	local now = GetTime()

	-- Layer card
	local cur = ns.GetCurrentLayer()
	local zone = ns.GetZoneName() or "Unknown Zone"
	local inst = ns.GetInstanceName()
	p.layerTitle:SetText(ns.GetLayerDisplayTitle())
	if inst then
		p.layerSub:SetText("Open-world layering inactive in instances")
	elseif cur then
		p.layerSub:SetText(cur .. " - " .. zone)
	else
		p.layerSub:SetText("Target or mouse over an NPC in " .. zone)
	end

	local evict = ns.GetEvictionRemaining(now)
	p.layerTitle:ClearAllPoints()
	p.layerTitle:SetPoint("TOPLEFT", p.card, "TOPLEFT", 10, -8)
	if evict ~= nil then
		p.evictText:SetText(evict <= 0 and "World refresh any moment!" or ("World refresh in " .. ns.FormatClock(evict)))
		p.evictText:Show()
		p.layerTitle:SetPoint("TOPRIGHT", p.evictText, "TOPLEFT", -6, 0)
	else
		p.evictText:SetText("")
		p.evictText:Hide()
		p.layerTitle:SetPoint("TOPRIGHT", p.card, "TOPRIGHT", -10, -8)
	end

	-- Hourly zone cap pips
	local used, cap, resetSecs = ns.GetZoneCapSummary()
	for i = 1, CAP_PIPS do
		local pip = p.pips[i]
		if i <= used then
			if used >= cap then
				pip:SetColorTexture(1.0, 0.45, 0.25, 0.95)
			elseif (cap - used) <= 3 then
				pip:SetColorTexture(1.0, 0.72, 0.24, 0.95)
			else
				pip:SetColorTexture(0.90, 0.74, 0.30, 0.95)
			end
		else
			pip:SetColorTexture(1, 1, 1, 0.14)
		end
	end
	local capStr = ("%d/%d hr"):format(used, cap)
	if resetSecs > 0 then
		capStr = capStr .. " (" .. ns.FormatClock(resetSecs) .. ")"
	end
	p.capText:SetText(capStr)

	-- Primary action buttons
	local swapLabel, swapEnabled, swapAction = ns.GetPrimarySwapButtonState(now)
	p.swapBtn:SetPillText(swapLabel)
	p.swapBtn:SetEnabled(swapEnabled)
	if not swapEnabled then
		p.swapBtn:SetPillStyle("disabled")
	elseif swapAction == "stop" or swapAction == "leave" or swapAction == "retry" or swapAction == "kick" then
		p.swapBtn:SetPillStyle("warn")
	else
		p.swapBtn:SetPillStyle("active")
	end

	local hosting = ns.IsHosting()
	local pause = ns.GetHostPauseReason()
	if not hosting then
		p.hostBtn:SetPillText("Host: OFF")
		p.hostBtn:SetPillStyle("normal")
	elseif pause then
		p.hostBtn:SetPillText("Host: PAUSED")
		p.hostBtn:SetPillStyle("warn")
	else
		p.hostBtn:SetPillText("Host: ON")
		p.hostBtn:SetPillStyle("active")
	end

	-- Secondary Ask Guild / Ask General buttons
	local inGuild = IsInGuild() == true
	p.guildBtn:SetEnabled(inGuild)
	p.guildBtn:SetPillStyle(inGuild and "normal" or "disabled")

	local hasGen = (ns.GetGeneralChannelID() ~= nil) or (ns.GetLayerChannelID() ~= nil)
	p.generalBtn:SetEnabled(hasGen)
	p.generalBtn:SetPillStyle(hasGen and "normal" or "disabled")

	p.miniBtn:SetPillText((ns.db.showMiniBar ~= false) and "Mini: ON" or "Mini: OFF")
	p.miniBtn:SetPillStyle((ns.db.showMiniBar ~= false) and "active" or "normal")

	-- Status & footer stats
	p.statusText:SetText(BuildPanelStatusLine(now))

	local today, total = ns.GetHelpedCounts()
	local stats = ns.GetHostStats()
	local interopStr = ns.IsLayerSwapInteropActive() and "Interop ON" or "Native only"
	p.footerLeft:SetText(("Helped: %s today (%s total)"):format(ns.FormatNumber(today), ns.FormatNumber(total)))
	p.footerRight:SetText(("%d inv | %s"):format(stats.invites, interopStr))
end

local function SavePanelPosition(frame)
	local l, t = frame:GetLeft(), frame:GetTop()
	if type(l) == "number" and type(t) == "number" then
		ns.db.panelPos = { left = l, top = t }
	end
end

local function AttachSnappingDrag(frame)
	local dragging = false
	local startCursorX, startCursorY = 0, 0
	local startLeft, startBottom = 0, 0

	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		local s = self:GetEffectiveScale()
		local cx, cy = GetCursorPosition()
		startCursorX, startCursorY = cx / s, cy / s
		startLeft = self:GetLeft() or 0
		startBottom = self:GetBottom() or 0
		dragging = true
		self:SetScript("OnUpdate", function(f)
			if not dragging then return end
			local sc = f:GetEffectiveScale()
			local mx, my = GetCursorPosition()
			local left = startLeft + (mx / sc - startCursorX)
			local bottom = startBottom + (my / sc - startCursorY)
			local w, h = f:GetWidth(), f:GetHeight()
			local uiW, uiH = UIParent:GetWidth(), UIParent:GetHeight()
			left = ns.Clamp(left, 4, math.max(4, uiW - w - 4))
			bottom = ns.Clamp(bottom, 4, math.max(4, uiH - h - 4))
			if ns.EditMode and ns.EditMode.SnapRect then
				left, bottom = ns.EditMode.SnapRect(f, left, bottom, w, h)
			end
			f:ClearAllPoints()
			f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
		end)
	end)
	frame:SetScript("OnDragStop", function(self)
		dragging = false
		self:SetScript("OnUpdate", nil)
		SavePanelPosition(self)
	end)
	frame.cancelDrag = function(self)
		if dragging then
			dragging = false
			self:SetScript("OnUpdate", nil)
		end
	end
end

local function BuildPanelFrame()
	local p = CreateFrame("Frame", "DavesSwapPanel", UIParent)
	p:SetSize(PANEL_W, PANEL_H)
	p:SetFrameStrata("MEDIUM")
	p:SetClampedToScreen(true)

	local pos = ns.db.panelPos
	if type(pos) == "table" and type(pos.left) == "number" and type(pos.top) == "number" then
		p:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.left, pos.top)
	else
		p:SetPoint("CENTER", UIParent, "CENTER", 320, 80)
	end

	-- Child DialogBorderTranslucentTemplate (never directly inherited on UIParent child).
	local border = CreateFrame("Frame", nil, p, "DialogBorderTranslucentTemplate") -- editmode-ui: ok
	border:SetAllPoints()
	p.border = border

	local scrim = border:CreateTexture(nil, "BACKGROUND", nil, -4)
	scrim:SetPoint("TOPLEFT", border, "TOPLEFT", 7, -7)
	scrim:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -7, 7)
	p.scrim = scrim

	AttachSnappingDrag(p)

	-- Header bar (all controls vertically centered at y = -26, well clear of the top NineSlice rim)
	local logo = p:CreateTexture(nil, "ARTWORK")
	logo:SetSize(20, 20)
	logo:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -16)
	logo:SetTexture(ns.MEDIA .. "icon")

	local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
	title:SetText("Dave's Swap")
	title:SetTextColor(1.0, 0.84, 0.28)

	-- Use UIPanelCloseButtonNoScripts so closing during combat never calls HideUIPanel().
	local closeBtn = CreateFrame("Button", nil, p, "UIPanelCloseButtonNoScripts")
	closeBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -11, -14)
	closeBtn:SetScript("OnClick", function() p:Hide() end)

	local gearBtn = ns.CreateIconButton(p, ns.MEDIA .. "gear", 22, 17)
	gearBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
	gearBtn:SetScript("OnClick", function()
		if ns.OpenOptions then ns:OpenOptions() end
	end)
	gearBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Options", 1, 0.82, 0)
		GameTooltip:AddLine("Open Dave's Swap settings.", 1, 1, 1)
		GameTooltip:Show()
	end)
	gearBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local miniBtn = ns.CreatePillButton(p, 66, 20, "Mini: ON")
	miniBtn:SetPoint("RIGHT", gearBtn, "LEFT", -5, 0)
	miniBtn:SetScript("OnClick", function()
		ns.db.showMiniBar = (ns.db.showMiniBar == false)
		if ns.ApplyMiniBarVisibility then ns.ApplyMiniBarVisibility() end
		ns.NotifyUI()
	end)
	p.miniBtn = miniBtn

	local headerRule = p:CreateTexture(nil, "ARTWORK")
	headerRule:SetColorTexture(0.70, 0.54, 0.20, 0.45)
	headerRule:SetHeight(1)
	headerRule:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -43)
	headerRule:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -43)

	-- Current Layer Card
	local card = CreateFrame("Frame", nil, p)
	p.card = card
	card:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -51)
	card:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -51)
	card:SetHeight(76)
	local cardBg = card:CreateTexture(nil, "BACKGROUND")
	cardBg:SetAllPoints()
	cardBg:SetColorTexture(0, 0, 0, 0.28)
	local cardLine = card:CreateTexture(nil, "BORDER")
	cardLine:SetColorTexture(0.65, 0.50, 0.20, 0.35)
	cardLine:SetHeight(1)
	cardLine:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 0)
	cardLine:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)

	local layerTitle = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	layerTitle:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
	layerTitle:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
	layerTitle:SetJustifyH("LEFT")
	layerTitle:SetTextColor(1.0, 0.90, 0.62)
	p.layerTitle = layerTitle

	local layerSub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	layerSub:SetPoint("TOPLEFT", layerTitle, "BOTTOMLEFT", 0, -2)
	layerSub:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -28)
	layerSub:SetJustifyH("LEFT")
	layerSub:SetWordWrap(false)
	layerSub:SetTextColor(0.78, 0.78, 0.80)
	p.layerSub = layerSub

	local evictText = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	evictText:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)
	evictText:SetJustifyH("RIGHT")
	evictText:SetTextColor(1.0, 0.62, 0.20)
	evictText:Hide()
	p.evictText = evictText

	-- Hourly Zone Swaps Pip Bar (10 pips)
	p.pips = {}
	for i = 1, CAP_PIPS do
		local pip = card:CreateTexture(nil, "ARTWORK")
		pip:SetSize(8, 6)
		pip:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10 + (i - 1) * 11, 8)
		pip:SetColorTexture(1, 1, 1, 0.14)
		p.pips[i] = pip
	end

	local capText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	capText:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 6)
	capText:SetJustifyH("RIGHT")
	p.capText = capText

	-- Primary Action Row: Swap Layer + Host toggle
	local halfW = math.floor((PANEL_W - PAD * 2 - 8) / 2)
	local swapBtn = ns.CreatePillButton(p, halfW, 26, "Swap Layer")
	swapBtn:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10)
	swapBtn:SetScript("OnClick", function() ns.TriggerSmartSwapAction("panel") end)
	swapBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Swap Layer", 1, 0.82, 0)
		GameTooltip:AddLine("Searches your current zone for hosts on another layer and asks them silently.", 1, 1, 1, true)
		GameTooltip:AddLine("WoW: Forever allows 10 swaps per hour in each zone.", 0.82, 0.82, 0.82, true)
		GameTooltip:Show()
	end)
	swapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	p.swapBtn = swapBtn

	local hostBtn = ns.CreatePillButton(p, halfW, 26, "Host: ON")
	hostBtn:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -10)
	hostBtn:SetScript("OnClick", function() ns.SetHosting(not ns.IsHosting(), "panel") end)
	hostBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Host Layer Swaps", 1, 0.82, 0)
		GameTooltip:AddLine("Automatically invite solo askers in your zone while you are not busy.", 1, 1, 1, true)
		local pause = ns.GetHostPauseReason()
		if pause then
			GameTooltip:AddLine("Currently paused: " .. pause, 1, 0.72, 0.25, true)
		end
		GameTooltip:Show()
	end)
	hostBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	p.hostBtn = hostBtn

	-- Secondary Row: Ask Guild + Ask General
	local guildBtn = ns.CreatePillButton(p, halfW, 22, "Ask Guild")
	guildBtn:SetPoint("TOPLEFT", swapBtn, "BOTTOMLEFT", 0, -6)
	guildBtn:SetScript("OnClick", function() ns.RequestGuildSwap("panel") end)
	p.guildBtn = guildBtn

	local generalBtn = ns.CreatePillButton(p, halfW, 22, "Ask General")
	generalBtn:SetPoint("TOPRIGHT", hostBtn, "BOTTOMRIGHT", 0, -6)
	generalBtn:SetScript("OnClick", function() ns.RequestGeneralSwap("panel") end)
	p.generalBtn = generalBtn

	-- Status Banner
	local statusText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	statusText:SetPoint("TOPLEFT", guildBtn, "BOTTOMLEFT", 2, -10)
	statusText:SetPoint("TOPRIGHT", generalBtn, "BOTTOMRIGHT", -2, -10)
	statusText:SetHeight(42)
	statusText:SetJustifyH("LEFT")
	statusText:SetJustifyV("TOP")
	statusText:SetWordWrap(true)
	statusText:SetTextColor(0.90, 0.88, 0.82)
	p.statusText = statusText

	-- Footer divider & stats
	local footRule = p:CreateTexture(nil, "ARTWORK")
	footRule:SetColorTexture(0.70, 0.54, 0.20, 0.30)
	footRule:SetHeight(1)
	footRule:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", PAD, 28)
	footRule:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -PAD, 28)

	local footerLeft = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footerLeft:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", PAD, 11)
	footerLeft:SetJustifyH("LEFT")
	p.footerLeft = footerLeft

	local footerRight = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footerRight:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -PAD, 11)
	footerRight:SetJustifyH("RIGHT")
	p.footerRight = footerRight

	p:SetScript("OnShow", function()
		ns.ScanNearbyUnits(true)
		ns.RefreshPanel()
		if not ui.ticker then
			ui.ticker = C_Timer.NewTicker(1, ns.RefreshPanel)
		end
	end)
	p:SetScript("OnHide", function(self)
		if self.cancelDrag then self:cancelDrag() end
		if ui.ticker then
			ui.ticker:Cancel()
			ui.ticker = nil
		end
	end)

	if type(UISpecialFrames) == "table" then
		UISpecialFrames[#UISpecialFrames + 1] = "DavesSwapPanel"
	end

	p:Hide()
	return p
end

function ns.InitPanel()
	-- Defer heavy panel creation until first toggle (OnShow discipline).
end

function ns.TogglePanel()
	if not ui.panel then
		ui.panel = BuildPanelFrame()
		ns.ApplyPanelStyle()
	end
	if ui.panel:IsShown() then
		ui.panel:Hide()
	else
		ui.panel:Show()
	end
end
