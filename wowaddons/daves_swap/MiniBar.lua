-- daves_swap / MiniBar.lua
-- Compact, Edit Mode-managed HUD layer bar with child-frame rotation animation
-- (zero OnUpdate on the attached Edit Mode frame; 0.00ms idle CPU).

local _, ns = ...

local COL_GOLD = "|cffe8c55a"
local COL_GREEN = "|cff5ae070"
local COL_AMBER = "|cffffb240"
local COL_GREY = "|cff8e8e8e"

local SPIN_SPEED = math.pi * 1.4 -- radians/sec while actively searching/swapping

local ui = {
	bar = nil,
	ticker = nil,
	spinning = false,
	spinAngle = 0,
}

local function BuildMiniStatus(now)
	local swap = ns.GetActiveSwap()
	local held = ns.GetHeldSwap()
	local active = false

	if swap and swap.joinedAt then
		return COL_GREEN .. "In host group|r", true
	end
	if swap and not swap.joinedAt and swap.inviter then
		return COL_GREEN .. "Invited!|r", false
	end
	if ns.IsWaitingForSwap(now) then
		local total = ns.GetHeardSummary()
		local txt = total > 0 and ("Asking (%d heard)"):format(total) or "Asking..."
		return COL_GREEN .. txt .. "|r", true
	end
	if ns.GetPendingWhoSearch() then
		return COL_GREEN .. "Searching...|r", true
	end
	if held and ns.IsInSwapGroup() then
		if held.auto and held.leaveAt then
			local rem = held.leaveAt - now
			if rem <= 0.75 then
				return COL_GREEN .. "Leaving...|r", true
			end
			return COL_GREEN .. ("Leaving in %ds|r"):format(math.ceil(rem)), true
		end
		return COL_GREEN .. "Swapped - leave group|r", false
	end
	local guestCount = ns.GetHostedGuestInfo and ns.GetHostedGuestInfo() or 0
	if guestCount > 0 then
		return COL_AMBER .. (guestCount == 1 and "Guest in group|r" or ("Guests in group (%d)|r"):format(guestCount)), false
	end
	if ns.GetInstanceName() then
		return COL_GREY .. "No layers here|r", false
	end
	if ns.GetPendingBoxAsk() then
		return COL_AMBER .. "Press Enter in chat|r", false
	end

	local notice, short = ns.GetSwapNotice(now)
	if notice then
		return COL_AMBER .. (short or "Notice") .. "|r", false
	end

	local capWait = ns.GetZoneCapRemainingWait()
	if capWait > 0 then
		return COL_AMBER .. "Cap " .. ns.FormatClock(capWait) .. "|r", false
	end
	local warn, left = ns.IsZoneCapWarning()
	if warn then
		return COL_AMBER .. ("%d swap%s left|r"):format(left, left == 1 and "" or "s"), false
	end

	local evict = ns.GetEvictionRemaining(now)
	if evict ~= nil then
		return COL_AMBER .. (evict <= 0 and "Refresh soon|r" or ("Refresh " .. ns.FormatClock(evict) .. "|r")), false
	end

	if ns.IsHosting() then
		local pause = ns.GetHostPauseReason()
		if pause then
			return COL_AMBER .. "Paused|r", false
		end
		return COL_GOLD .. "Hosting|r", active
	end
	return COL_GREY .. "Host off|r", false
end

function ns.ApplyMiniBarStyle()
	local bar = ui.bar
	if not bar then return end
	local a = ns.Clamp((tonumber(ns.db.miniOpacity) or 78) / 100, 0, 1)
	bar.bg:SetColorTexture(0.05, 0.05, 0.06, a)
	bar.bg:SetVertexColor(1, 1, 1, 1)
	local borderA = a > 0.05 and math.min(0.85, a + 0.15) or 0
	for i = 1, #bar.edges do
		bar.edges[i]:SetAlpha(borderA)
	end
end

function ns.LayoutMiniBar()
	local bar = ui.bar
	if not bar then return end
	local one = ns.db.miniOneLine == true
	local showSwap = ns.db.miniShowSwap ~= false
	local h = one and 22 or 34
	local iconSz = one and 16 or 24
	local pad = one and 5 or 7

	bar:SetHeight(h)
	bar.swapBtn:SetShown(showSwap)
	bar.swapBtn:SetSize(iconSz + 4, iconSz + 4)
	bar.swapBtn:ClearAllPoints()
	bar.swapBtn:SetPoint("RIGHT", bar, "RIGHT", -pad + 2, 0)
	bar.swapIcon:SetSize(iconSz, iconSz)

	bar.title:ClearAllPoints()
	bar.status:ClearAllPoints()
	if one then
		bar.title:SetPoint("LEFT", bar, "LEFT", pad + 2, 0)
		bar.status:Hide()
	else
		bar.title:SetPoint("TOPLEFT", bar, "TOPLEFT", pad + 2, -4)
		bar.status:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", pad + 2, 4)
		bar.status:Show()
	end
	ns.RefreshMiniBar()
end

local function SetSpinning(want)
	local bar = ui.bar
	if not bar then return end
	if ui.spinning == want then return end
	ui.spinning = want
	if want then
		bar.animFrame:SetScript("OnUpdate", function(_, elapsed)
			ui.spinAngle = (ui.spinAngle - (elapsed or 0) * SPIN_SPEED) % (math.pi * 2)
			bar.swapIcon:SetRotation(ui.spinAngle)
		end)
	else
		bar.animFrame:SetScript("OnUpdate", nil)
		ui.spinAngle = 0
		bar.swapIcon:SetRotation(0)
	end
end

function ns.RefreshMiniBar()
	local bar = ui.bar
	if not bar or not bar:IsShown() then return end
	local now = GetTime()
	local one = ns.db.miniOneLine == true
	local title = ns.GetLayerDisplayTitle()
	local statusLine, spinning = BuildMiniStatus(now)

	if one then
		bar.title:SetText(title .. "  " .. statusLine)
		bar.status:SetText("")
	else
		bar.title:SetText(title)
		bar.status:SetText(statusLine)
	end

	local _, swapEnabled = ns.GetPrimarySwapButtonState(now)
	local showSwap = ns.db.miniShowSwap ~= false
	bar.swapIcon:SetDesaturated(not ns.IsHosting() and not spinning)
	bar.swapIcon:SetAlpha((swapEnabled or spinning) and 1.0 or 0.45)
	SetSpinning(spinning and showSwap)

	local textW = bar.title:GetStringWidth() or 60
	if not one then
		textW = math.max(textW, bar.status:GetStringWidth() or 60)
	end
	local extra = showSwap and (one and 34 or 44) or 16
	bar:SetWidth(math.max(108, math.ceil(textW) + extra))
end

function ns.ApplyMiniBarVisibility()
	if not ui.bar then return end
	if ns.db.showMiniBar ~= false then
		ui.bar:Show()
	else
		ui.bar:Hide()
	end
end

local function CreateBarFrame()
	local bar = CreateFrame("Button", "DavesSwapMiniBar", UIParent)
	bar:SetFrameStrata("MEDIUM")
	bar:SetClampedToScreen(true)
	bar:SetSize(136, 34)
	bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bar.bg = bg

	-- Subtle antique brass hairline frame
	bar.edges = {}
	local sides = {
		{ "TOPLEFT", "TOPRIGHT", true },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", true },
		{ "TOPLEFT", "BOTTOMLEFT", false },
		{ "TOPRIGHT", "BOTTOMRIGHT", false },
	}
	for i = 1, #sides do
		local s = sides[i]
		local line = bar:CreateTexture(nil, "BORDER")
		line:SetColorTexture(0.72, 0.56, 0.22, 0.78)
		line:SetPoint(s[1], bar, s[1], 0, 0)
		line:SetPoint(s[2], bar, s[2], 0, 0)
		if s[3] then line:SetHeight(1) else line:SetWidth(1) end
		bar.edges[i] = line
	end

	local title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	title:SetTextColor(0.95, 0.87, 0.64)
	bar.title = title

	local status = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	status:SetJustifyH("LEFT")
	status:SetWordWrap(false)
	bar.status = status

	-- Separate child frame for spin animation (never puts OnUpdate on EditMode-attached frame).
	bar.animFrame = CreateFrame("Frame", nil, bar)

	local swapBtn = CreateFrame("Button", nil, bar)
	swapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local swapIcon = swapBtn:CreateTexture(nil, "ARTWORK")
	swapIcon:SetPoint("CENTER")
	swapIcon:SetTexture(ns.MEDIA .. "icon")
	local swapHl = swapBtn:CreateTexture(nil, "HIGHLIGHT")
	swapHl:SetAllPoints(swapIcon)
	swapHl:SetTexture(ns.MEDIA .. "icon")
	swapHl:SetBlendMode("ADD")
	swapHl:SetAlpha(0.40)

	swapBtn:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			if IsShiftKeyDown() then
				ns.SetHosting(not ns.IsHosting(), "minibar")
			elseif ns.TogglePanel then
				ns.TogglePanel()
			end
			return
		end
		ns.TriggerSmartSwapAction("minibar")
	end)
	swapBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		local label = ns.GetPrimarySwapButtonState(GetTime())
		GameTooltip:SetText("Dave's Swap", 1, 0.82, 0)
		GameTooltip:AddLine("Left-click: " .. label, 1, 1, 1)
		GameTooltip:AddLine("Right-click: Open panel | Shift+Right: Toggle Host", 0.72, 0.72, 0.72)
		GameTooltip:Show()
	end)
	swapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

	bar.swapBtn = swapBtn
	bar.swapIcon = swapIcon

	bar:SetScript("OnClick", function(_, button)
		if button == "RightButton" and IsShiftKeyDown() then
			ns.SetHosting(not ns.IsHosting(), "minibar")
			return
		end
		if ns.TogglePanel then ns.TogglePanel() end
	end)
	bar:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Dave's Swap", 1, 0.82, 0)
		local used, cap = ns.GetZoneCapSummary()
		GameTooltip:AddLine(("Zone swaps this hour: %d / %d"):format(used, cap), 0.92, 0.85, 0.65)
		GameTooltip:AddLine("Click: Open panel | Shift+Right: Toggle Host", 0.72, 0.72, 0.72)
		GameTooltip:Show()
	end)
	bar:SetScript("OnLeave", function() GameTooltip:Hide() end)

	bar:SetScript("OnShow", function()
		ns.RefreshMiniBar()
		if not ui.ticker then
			ui.ticker = C_Timer.NewTicker(1, ns.RefreshMiniBar)
		end
	end)
	bar:SetScript("OnHide", function()
		SetSpinning(false)
		if ui.ticker then
			ui.ticker:Cancel()
			ui.ticker = nil
		end
	end)

	bar:Hide()
	return bar
end

function ns.InitMiniBar()
	ui.bar = CreateBarFrame()
	ns.ApplyMiniBarStyle()
	ns.LayoutMiniBar()
	ns:InitEditMode(ui.bar)
end

function ns.OnMiniBarLogin()
	ns.ApplyMiniBarVisibility()
end
