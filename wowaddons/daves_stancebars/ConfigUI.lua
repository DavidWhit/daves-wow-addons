-- daves_stancebars / ConfigUI.lua
-- Per-character Dual Spec & Stance Action Bar configuration window (/stancebars, /dsb).
-- Built on Dave's HUD translucent dialog chrome (plain top-level frame on HIGH strata
-- with a child DialogBorderTranslucentTemplate) and pure 7-bit ASCII UI strings.

local _, ns = ...

local WIN_W, WIN_H = 700, 566
local PAD = 16

local ui = {
	frame = nil,
	border = nil,
	statusBadge = nil,
	specBtns = {},
	chkEnabled = nil,
	chkPerSpec = nil,
	chkAutoLoad = nil,
	barBtns = {},
	chkBarSwap = nil,
	btnAutoAssign = nil,
	btnSaveCurrent = nil,
	scrollFrame = nil,
	scrollChild = nil,
	emptyNote = nil,
	footerNote = nil,
	btnLoadAll = nil,
	btnResetSpec = nil,
	cards = {},
	dropdowns = {},
	selectedSpec = 1,
	selectedBar = 2,
	syncingChecks = false,
	refreshQueued = false,
}

---------------------------------------------------------------------------
-- Static Popup Confirmation for Spec Reset
---------------------------------------------------------------------------
StaticPopupDialogs["DAVES_STANCEBARS_RESET_SPEC"] = {
	text = "Reset all stance bar mappings and saved skill layouts for %s on this character?",
	button1 = "Reset",
	button2 = "Cancel",
	OnAccept = function(_, specIdx)
		ns.ResetSpecProfile(specIdx or 1)
		ns.RebuildDriver()
		ns.Print(("Reset stance bar settings for %s."):format(ns.GetSpecLabel(specIdx or 1)))
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

---------------------------------------------------------------------------
-- Window Helpers & Card Context
---------------------------------------------------------------------------
local function CloseOpenDropdowns()
	for i = 1, #ui.dropdowns do
		local dd = ui.dropdowns[i]
		if dd and dd.IsMenuOpen and dd:IsMenuOpen() and dd.CloseMenu then
			dd:CloseMenu()
		end
	end
end

local function QueueRefresh()
	if ui.refreshQueued then return end
	ui.refreshQueued = true
	C_Timer.After(0, function()
		ui.refreshQueued = false
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
	end)
end

local function GetViewedSpec()
	if ns.db and not ns.db.perSpec then
		return 1
	end
	return ui.selectedSpec or ns.GetEffectiveSpecIndex()
end

local function IsSyncingChecks()
	return ui.syncingChecks
end

local cardCtx = {
	getViewedSpec = GetViewedSpec,
	getSelectedBar = function() return ui.selectedBar end,
	queueRefresh = QueueRefresh,
	registerDropdown = function(dd) ui.dropdowns[#ui.dropdowns + 1] = dd end,
}

local function SaveWindowPosition()
	if not (ui.frame and ns.db) then return end
	local point, _, relPoint, x, y = ui.frame:GetPoint(1)
	if point then
		ns.db.windowPos = { point = point, relPoint = relPoint, x = x, y = y }
	end
end

local function RestoreWindowPosition()
	if not ui.frame then return end
	ui.frame:ClearAllPoints()
	local pos = ns.db and ns.db.windowPos
	if pos and pos.point then
		ui.frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
	else
		ui.frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	end
end

---------------------------------------------------------------------------
-- Window Construction (Deferred until first open)
---------------------------------------------------------------------------
local function BuildBarSelectorStrip(f)
	local barHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	barHdr:SetPoint("TOPLEFT", PAD, -90)
	barHdr:SetText("1. Choose which Blizzard action bars swap with your stance (left-click to edit, right-click to toggle):")

	local barBtnW = 90
	local barBtnGap = 6
	for idx, bar in ipairs(ns.BARS) do
		local b = CreateFrame("Button", nil, f)
		b:SetSize(barBtnW, 38)
		b:SetPoint("TOPLEFT", PAD + (idx - 1) * (barBtnW + barBtnGap), -108)
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.11, 0.11, 0.14, 0.90)
		b.bg = bg

		local indicator = b:CreateTexture(nil, "ARTWORK")
		indicator:SetPoint("TOPLEFT", 1, -1)
		indicator:SetPoint("BOTTOMLEFT", 1, 1)
		indicator:SetWidth(4)
		b.indicator = indicator

		local topLine = b:CreateTexture(nil, "BORDER")
		topLine:SetPoint("TOPLEFT")
		topLine:SetPoint("TOPRIGHT")
		topLine:SetHeight(1)
		local botLine = b:CreateTexture(nil, "BORDER")
		botLine:SetPoint("BOTTOMLEFT")
		botLine:SetPoint("BOTTOMRIGHT")
		botLine:SetHeight(1)
		local leftLine = b:CreateTexture(nil, "BORDER")
		leftLine:SetPoint("TOPLEFT")
		leftLine:SetPoint("BOTTOMLEFT")
		leftLine:SetWidth(1)
		local rightLine = b:CreateTexture(nil, "BORDER")
		rightLine:SetPoint("TOPRIGHT")
		rightLine:SetPoint("BOTTOMRIGHT")
		rightLine:SetWidth(1)
		b.edges = { topLine, botLine, leftLine, rightLine }

		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 0.85, 0.35, 0.16)
		hl:SetBlendMode("ADD")

		local t1 = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		t1:SetPoint("TOP", 2, -6)
		t1:SetText(bar.shortName)
		b.titleText = t1

		local t2 = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		t2:SetPoint("BOTTOM", 2, 5)
		t2:SetText(bar.desc)
		b.descText = t2

		local barIndex = bar.index
		b:SetScript("OnClick", function(_, mouseBtn)
			ui.selectedBar = barIndex
			if mouseBtn == "RightButton" then
				local specIdx = GetViewedSpec()
				local cfg = ns.EnsureBarConfig(specIdx, barIndex)
				cfg.enabled = not cfg.enabled
				if cfg.enabled and not next(cfg.pages) then
					ns.AutoAssignBarPages(specIdx, barIndex)
				end
				if specIdx == ns.GetEffectiveSpecIndex() then
					ns.RebuildDriver()
				end
			end
			ns.RefreshConfigUI()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(bar.name .. " (" .. bar.desc .. ")", 1, 0.82, 0)
			GameTooltip:AddLine("Default storage: Page " .. bar.defaultPage, 0.85, 0.85, 0.85)
			GameTooltip:AddLine("Blizzard Options: " .. (ns.IsBlizzardBarShown(barIndex) and "Visible" or "Hidden"), 0.85, 0.85, 0.85)
			GameTooltip:AddLine("Left-click to edit stances | Right-click to toggle swapping", 0.55, 0.9, 0.55)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)

		ui.barBtns[barIndex] = b
	end
end

local function BuildConfigWindow()
	if ui.frame then return ui.frame end

	-- Plain top-level frame on HIGH strata; DialogBorderTranslucentTemplate mounted as child.
	local f = CreateFrame("Frame", "DavesStanceBarsFrame", UIParent)
	f:SetSize(WIN_W, WIN_H)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SaveWindowPosition()
	end)
	f:SetScript("OnHide", function()
		CloseOpenDropdowns()
		local owner = GameTooltip:GetOwner()
		if owner and not owner:IsForbidden() and owner.IsDescendantOf and owner:IsDescendantOf(f) then
			GameTooltip:Hide()
		end
	end)
	f:Hide()
	ui.frame = f

	if UISpecialFrames then
		table.insert(UISpecialFrames, "DavesStanceBarsFrame")
	end

	local border = CreateFrame("Frame", nil, f, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()
	local scrim = border:CreateTexture(nil, "BACKGROUND", nil, -4)
	scrim:SetPoint("TOPLEFT", 7, -7)
	scrim:SetPoint("BOTTOMRIGHT", -7, 7)
	ns.ApplyDialogChrome(border.Bg, scrim, 0.92)
	ui.border = border

	-- Header
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", PAD, -14)
	title:SetText("Dave's Stance Bars")

	local ver = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	ver:SetPoint("LEFT", title, "RIGHT", 8, -1)
	ver:SetText("v" .. ns.VERSION)

	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
	sub:SetText("Per-character stance & Dual Spec bar swapping (Action Bar 1 swaps natively)")

	-- Use UIPanelCloseButtonNoScripts so closing during combat never calls HideUIPanel().
	local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButtonNoScripts")
	closeBtn:SetPoint("TOPRIGHT", -6, -6)
	closeBtn:SetScript("OnClick", function() f:Hide() end)

	local badge = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	badge:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
	badge:SetJustifyH("RIGHT")
	ui.statusBadge = badge

	local div1 = f:CreateTexture(nil, "ARTWORK")
	div1:SetPoint("TOPLEFT", PAD, -48)
	div1:SetPoint("TOPRIGHT", -PAD, -48)
	div1:SetHeight(1)
	div1:SetColorTexture(0.55, 0.45, 0.22, 0.45)

	-- Row 1: Spec selector + global toggles
	local specY = -56
	for specIdx = 1, 2 do
		local sBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		sBtn:SetSize(124, 24)
		sBtn:SetPoint("TOPLEFT", PAD + (specIdx - 1) * 130, specY)
		sBtn:SetScript("OnClick", function()
			ui.selectedSpec = specIdx
			ns.RefreshConfigUI()
		end)
		ui.specBtns[specIdx] = sBtn
	end

	local chkEnabled = ns.CreateCheck(f, "Enabled", "Master switch for stance action bar swapping on this character.", function(checked)
		ns.db.enabled = checked
		ns.RebuildDriver()
		if ns.NotifySettingChanged then ns.NotifySettingChanged("enabled") end
		ns.RefreshConfigUI()
	end, IsSyncingChecks)
	chkEnabled:SetPoint("LEFT", ui.specBtns[2], "RIGHT", 18, 0)
	ui.chkEnabled = chkEnabled

	local chkPerSpec = ns.CreateCheck(f, "Per-Spec", "Keep separate stance bar mappings and saved skill layouts for Primary and Secondary Dual Spec.", function(checked)
		ns.db.perSpec = checked
		ns.RebuildDriver()
		if ns.NotifySettingChanged then ns.NotifySettingChanged("perSpec") end
		ns.RefreshConfigUI()
	end, IsSyncingChecks)
	chkPerSpec:SetPoint("LEFT", chkEnabled.label, "RIGHT", 14, 0)
	ui.chkPerSpec = chkPerSpec

	local chkAutoLoad = ns.CreateCheck(f, "Auto-Load Spec", "Automatically restore saved stance skill layouts onto their backing pages when switching Dual Spec.", function(checked)
		ns.db.autoLoadOnSpecChange = checked
		if ns.NotifySettingChanged then ns.NotifySettingChanged("autoLoadOnSpecChange") end
		ns.RefreshConfigUI()
	end, IsSyncingChecks)
	chkAutoLoad:SetPoint("LEFT", chkPerSpec.label, "RIGHT", 14, 0)
	ui.chkAutoLoad = chkAutoLoad

	-- Row 2: Action Bar 2..8 selector strip
	BuildBarSelectorStrip(f)

	-- Selected bar control row
	local chkBarSwap = ns.CreateCheck(f, "Swap Action Bar 2 when changing stance", "When enabled, this bar automatically switches pages (or saved layouts) whenever your stance/form changes.", function(checked)
		local specIdx = GetViewedSpec()
		local cfg = ns.EnsureBarConfig(specIdx, ui.selectedBar)
		cfg.enabled = checked
		if checked and not next(cfg.pages) then
			ns.AutoAssignBarPages(specIdx, ui.selectedBar)
		end
		if specIdx == ns.GetEffectiveSpecIndex() then
			ns.RebuildDriver()
		end
		ns.RefreshConfigUI()
	end, IsSyncingChecks)
	chkBarSwap:SetPoint("TOPLEFT", PAD, -154)
	ui.chkBarSwap = chkBarSwap

	local btnAuto = ns.CreateFlatButton(f, 146, 22, "Auto-Assign Free Bars", function()
		local specIdx = GetViewedSpec()
		local cfg = ns.EnsureBarConfig(specIdx, ui.selectedBar)
		if not cfg.enabled then
			cfg.enabled = true
		end
		local bars, combatSlots, oocSlots = ns.AutoAssignAllEnabledBars(specIdx)
		if specIdx == ns.GetEffectiveSpecIndex() then
			ns.RebuildDriver()
		end
		ns.Print(("Auto-assigned %d enabled bar(s): %d combat page slot(s)%s."):format(
			bars,
			combatSlots,
			oocSlots > 0 and (", " .. oocSlots .. " out-of-combat fallback(s)") or ""
		))
		ns.RefreshConfigUI()
	end, "Automatically assign hidden Blizzard action bars and Extra Page 2 to each stance without colliding with visible bars.")
	btnAuto:SetPoint("TOPRIGHT", -PAD, -155)
	ui.btnAutoAssign = btnAuto

	local btnSaveCur = ns.CreateFlatButton(f, 134, 22, "Save Current Stance", function()
		local specIdx = GetViewedSpec()
		if specIdx ~= ns.GetEffectiveSpecIndex() then
			ns.Print("Switch to this spec before saving live bar slots.")
			return
		end
		local formId = GetShapeshiftForm and GetShapeshiftForm() or 0
		local n = ns.SaveAllCurrentBars(specIdx, formId)
		if n > 0 then
			ns.Print(("Saved %d enabled bar(s) for %s (%s)."):format(n, ns.GetStanceName(formId), ns.GetSpecLabel(specIdx)))
		else
			ns.Print("Enable at least one bar above before saving.")
		end
		ns.RefreshConfigUI()
	end, "Snapshot all enabled bars for your currently active stance into this spec's Dual Spec storage.")
	btnSaveCur:SetPoint("RIGHT", btnAuto, "LEFT", -6, 0)
	ui.btnSaveCurrent = btnSaveCur

	-- Scrollable stance cards pane (Blizzard modern ScrollFrameTemplate + MinimalScrollBar)
	local scrollBg = ns.CreateBorderedBox(f, 0.05, 0.05, 0.07, 0.65)
	scrollBg:SetPoint("TOPLEFT", PAD, -184)
	scrollBg:SetPoint("BOTTOMRIGHT", -PAD, 50)

	local sf = CreateFrame("ScrollFrame", nil, scrollBg, "ScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 4, -4)
	sf:SetPoint("BOTTOMRIGHT", -18, 4)
	if sf.ScrollBar then
		sf.ScrollBar:SetHideIfUnscrollable(true)
		sf.ScrollBar:ClearAllPoints()
		sf.ScrollBar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 4, -2)
		sf.ScrollBar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 4, 2)
	end
	sf:HookScript("OnVerticalScroll", CloseOpenDropdowns)
	ui.scrollFrame = sf

	local sc = CreateFrame("Frame", nil, sf)
	sc:SetSize(ns.CARD_LAYOUT.CARD_W, 10)
	sf:SetScrollChild(sc)
	ui.scrollChild = sc

	local emptyNote = sc:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	emptyNote:SetPoint("TOPLEFT", 12, -14)
	emptyNote:SetWidth(ns.CARD_LAYOUT.CARD_W - 24)
	emptyNote:SetJustifyH("LEFT")
	emptyNote:Hide()
	ui.emptyNote = emptyNote

	-- Footer
	local footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footer:SetPoint("BOTTOMLEFT", PAD, 20)
	footer:SetWidth(410)
	footer:SetJustifyH("LEFT")
	footer:SetWordWrap(true)
	ui.footerNote = footer

	local btnReset = ns.CreateFlatButton(f, 92, 22, "Reset Spec", function()
		local specIdx = GetViewedSpec()
		StaticPopup_Show("DAVES_STANCEBARS_RESET_SPEC", ns.GetSpecLabel(specIdx), nil, specIdx)
	end, "Clear all stance mappings and saved layouts for the selected spec on this character.")
	btnReset:SetPoint("BOTTOMRIGHT", -PAD, 16)
	ui.btnResetSpec = btnReset

	local btnLoadAll = ns.CreateFlatButton(f, 146, 22, "Load All Saved (Spec)", function()
		if InCombatLockdown() then
			ns.Print("Cannot load saved skill layouts while in combat.")
			return
		end
		local specIdx = GetViewedSpec()
		if specIdx ~= ns.GetEffectiveSpecIndex() then
			ns.Print("Switch to this spec before loading its saved layouts.")
			return
		end
		local applied, skipped, err = ns.ApplyAllSpecLayouts(specIdx)
		if err == "cursor_busy" then
			ns.Print("Drop the item or spell on your cursor first.")
		elseif applied > 0 then
			ns.Print(("Loaded %d saved bar layout(s) for %s%s."):format(
				applied,
				ns.GetSpecLabel(specIdx),
				skipped > 0 and (" (" .. skipped .. " unavailable)") or ""
			))
		else
			ns.Print("No saved layouts found for enabled bars in " .. ns.GetSpecLabel(specIdx) .. ".")
		end
		ns.RefreshConfigUI()
	end, "Restore every saved stance layout in the selected spec onto its assigned action bar pages (out of combat).")
	btnLoadAll:SetPoint("RIGHT", btnReset, "LEFT", -6, 0)
	ui.btnLoadAll = btnLoadAll

	RestoreWindowPosition()
	return f
end

---------------------------------------------------------------------------
-- Live Refresh
---------------------------------------------------------------------------
function ns.RefreshConfigUI()
	if not (ui.frame and ui.frame:IsShown() and ns.db) then return end

	local activeSpec = ns.GetActiveSpecGroup()
	local effectiveSpec = ns.GetEffectiveSpecIndex()
	if not ns.db.perSpec then
		ui.selectedSpec = 1
	end
	local viewedSpec = GetViewedSpec()
	local activeForm = GetShapeshiftForm and GetShapeshiftForm() or 0
	local inCombat = InCombatLockdown()

	-- Header live status
	local badgeText = ("%s  |  %s"):format(ns.GetStanceName(activeForm), ns.GetSpecLabel(activeSpec))
	if inCombat then
		badgeText = "|cffff5555[IN COMBAT]|r  " .. badgeText
	end
	ui.statusBadge:SetText(badgeText)

	-- Spec buttons
	local dualUnlocked = ns.IsDualSpecUnlocked()
	for specIdx = 1, 2 do
		local btn = ui.specBtns[specIdx]
		local label = ns.GetSpecLabel(specIdx)
		if not ns.db.perSpec and specIdx == 1 then
			label = "Shared Profile"
		elseif specIdx == activeSpec then
			label = label .. " *"
		end
		btn:SetText(label)
		btn:SetEnabled((specIdx == 1) or (ns.db.perSpec and true or false))
		if specIdx == viewedSpec then
			btn:LockHighlight()
		else
			btn:UnlockHighlight()
		end
		if specIdx == 2 and not dualUnlocked and ns.db.perSpec then
			btn:SetAlpha(0.75)
		else
			btn:SetAlpha(1.0)
		end
	end

	-- Global checkboxes
	ui.syncingChecks = true
	ui.chkEnabled:SetChecked(ns.db.enabled and true or false)
	ui.chkPerSpec:SetChecked(ns.db.perSpec and true or false)
	ui.chkAutoLoad:SetChecked(ns.db.autoLoadOnSpecChange and true or false)
	ui.chkAutoLoad:SetEnabled(ns.db.perSpec and true or false)
	ui.syncingChecks = false

	-- Action Bar 2..8 selector strip
	local profile = ns.GetSpecProfile(viewedSpec)
	for _, bar in ipairs(ns.BARS) do
		local b = ui.barBtns[bar.index]
		local cfg = profile.bars[bar.index]
		local isSwapOn = cfg and cfg.enabled and true or false
		local isSelected = (ui.selectedBar == bar.index)

		if isSwapOn then
			b.indicator:SetColorTexture(0.95, 0.78, 0.22, 1.0)
			b.titleText:SetTextColor(1, 0.85, 0.25)
		else
			b.indicator:SetColorTexture(0.28, 0.28, 0.32, 0.80)
			b.titleText:SetTextColor(0.72, 0.72, 0.75)
		end

		local er, eg, eb, ea = 0.35, 0.30, 0.20, 0.60
		if isSelected then
			er, eg, eb, ea = 1.0, 0.82, 0.25, 1.0
			b.bg:SetColorTexture(0.18, 0.16, 0.11, 0.96)
		else
			b.bg:SetColorTexture(0.10, 0.10, 0.13, 0.88)
		end
		for _, edge in ipairs(b.edges) do
			edge:SetColorTexture(er, eg, eb, ea)
		end
	end

	-- Selected bar checkbox & header
	local selBar = ns.GetBarByIndex(ui.selectedBar) or ns.BARS[1]
	local selCfg = ns.EnsureBarConfig(viewedSpec, selBar.index)
	ui.syncingChecks = true
	ui.chkBarSwap:SetChecked(selCfg.enabled and true or false)
	ui.chkBarSwap.label:SetText(("Swap %s (%s) on stance change"):format(selBar.name, selBar.desc))
	ui.syncingChecks = false

	local isViewingActiveSpec = (viewedSpec == effectiveSpec)
	ui.btnSaveCurrent:SetEnabled(isViewingActiveSpec)
	ui.btnLoadAll:SetEnabled(isViewingActiveSpec and not inCombat)

	-- Populate stance cards
	local stances = ns.GetCharacterStances()
	local usageMap = ns.BuildPageUsageMap(profile)
	local y = -6

	if not selCfg.enabled then
		ui.emptyNote:SetText(("Swapping is currently OFF for %s. Check the box above (or click Auto-Assign Free Bars) to enable stance swapping for this bar. You can still preview its slots below."):format(selBar.name))
		ui.emptyNote:Show()
		y = -42
	else
		ui.emptyNote:Hide()
	end

	local tooltipOwner = GameTooltip:GetOwner()
	local safeOwner = (tooltipOwner and not tooltipOwner:IsForbidden()) and tooltipOwner or nil
	for idx, stance in ipairs(stances) do
		local card = ui.cards[idx]
		if not card then
			card = ns.CreateStanceCard(ui.scrollChild, cardCtx)
			ui.cards[idx] = card
		end
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", ui.scrollChild, "TOPLEFT", 2, y)
		ns.PopulateStanceCard(card, viewedSpec, selBar, stance, stances, usageMap, cardCtx)
		card:SetAlpha(selCfg.enabled and 1.0 or 0.72)
		card:Show()
		y = y - ns.CARD_LAYOUT.CARD_H - ns.CARD_LAYOUT.CARD_GAP
	end

	for idx = #stances + 1, #ui.cards do
		local extra = ui.cards[idx]
		if extra:IsShown() then
			if safeOwner and safeOwner.IsDescendantOf and safeOwner:IsDescendantOf(extra) then
				GameTooltip:Hide()
				safeOwner = nil
			end
			extra:Hide()
		end
	end

	if safeOwner and safeOwner.isStanceSlotBtn and safeOwner.IsDescendantOf and safeOwner:IsDescendantOf(ui.scrollChild) then
		ns.RefreshSlotTooltip(safeOwner)
	end

	ui.scrollChild:SetHeight(math.max(10, -y + 6))
	if ui.scrollFrame and ui.scrollFrame.ScrollBar and ui.scrollFrame.ScrollBar.Update then
		ui.scrollFrame.ScrollBar:Update()
	end

	-- Footer tip / combat notice
	if inCombat or (ns.IsRebuildPending and ns.IsRebuildPending()) then
		ui.footerNote:SetText("|cffff6644In combat: page mapping changes are queued and will apply when combat ends.|r")
	elseif viewedSpec ~= effectiveSpec then
		ui.footerNote:SetText("|cffffcc44Viewing inactive spec. Click Load All Saved after switching to this spec, or enable Auto-Load Spec.|r")
	else
		ui.footerNote:SetText("Tip: Drag skills onto slots above, or switch stance in-game and drag straight onto your Blizzard bar. Hide backing bars (Bar 6-8) in Esc > Options > Action Bars.")
	end
end

function ns.IsConfigUIShown()
	return ui.frame ~= nil and ui.frame:IsShown()
end

function ns.OpenConfigUI()
	local f = BuildConfigWindow()
	ui.selectedSpec = ns.GetEffectiveSpecIndex()
	f:Show()
	ns.RefreshConfigUI()
end

function ns.ToggleConfigUI()
	if ui.frame and ui.frame:IsShown() then
		ui.frame:Hide()
	else
		ns.OpenConfigUI()
	end
end
