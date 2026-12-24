-- daves_battletext / Options.lua
-- Compact, consistent-size (640x540) Dave's Battle Text configuration window matching
-- daves_sack & daves_map HUD chrome: plain top-level frame with child DialogBorderTranslucentTemplate
-- (never full-screened), Market.lua-style 5-tab top bar, WowStyle1DropdownTemplate dropdowns,
-- 2-column live typeface font browser, and synced Esc > Options > AddOns page.

local ADDON, ns = ...

local WIN_W, WIN_H = 640, 540
local PAD = 16
local INNER_W = WIN_W - PAD * 2 -- 608
local C1, C2, CW = 6, 314, 286
local FW = 594

local ui = {
	frame = nil,
	border = nil,
	bg = nil,
	scrim = nil,
	tabs = {},
	panels = {},
	activeTab = "fonts",
	controls = {},
	colorRefreshers = {},
	dropdowns = {},
	fontButtons = {},
	fontTarget = "all",
	fontTargetBtns = {},
	fontTargetStatus = nil,
	unlockBtn = nil,
	lastColorPreviewAt = 0,
	colorPickerOwned = false,
	colorPickerHooked = false,
	syncingSettings = false,
	settingsCategory = nil,
}

local TABS = {
	{ key = "fonts", label = "Fonts & Style" },
	{ key = "general", label = "General" },
	{ key = "lanes", label = "Lanes" },
	{ key = "colors", label = "Colors" },
	{ key = "filters", label = "Filters" },
	{ key = "alerts", label = "Alerts" },
}

local FONT_TARGETS = {
	{ key = "all", label = "All Lanes", w = 88 },
	{ key = "outgoing", label = "Outgoing", w = 92 },
	{ key = "incoming", label = "Incoming", w = 92 },
	{ key = "healing", label = "Healing", w = 86 },
	{ key = "notifications", label = "Notifications", w = 124 },
	{ key = "crits", label = "Crits", w = 92 },
}

local function FormatPct(v)
	return string.format("%d%%", math.floor(v * 100 + 0.5))
end

local function FormatHex(r, g, b)
	return string.format("#%02X%02X%02X",
		math.floor(ns.Clamp(r or 1, 0, 1) * 255 + 0.5),
		math.floor(ns.Clamp(g or 1, 0, 1) * 255 + 0.5),
		math.floor(ns.Clamp(b or 1, 0, 1) * 255 + 0.5))
end

local function ApplyOptionsChrome()
	if not (ui.frame and ns.db) then return end
	ns.ApplyDialogChrome(ui.bg, ui.scrim, ns.db.backgroundStyle, ns.db.backgroundAlpha)
	ns.SetScaledPreserveCenter(ui.frame, ns.db.windowScale or 1.0)
end

local function RefreshColorSwatches()
	for i = 1, #ui.colorRefreshers do
		ui.colorRefreshers[i]()
	end
end

function ns.CloseOwnedColorPicker()
	if ui.colorPickerOwned and ColorPickerFrame and ColorPickerFrame:IsShown() then
		ui.colorPickerOwned = false
		ColorPickerFrame:Hide()
	end
end

function ns.SyncOptionsStrata()
	if not ui.frame then return end
	if EditModeManagerFrame and EditModeManagerFrame:IsShown() and not (ui.colorPickerOwned and ColorPickerFrame and ColorPickerFrame:IsShown()) then
		ui.frame:SetFrameStrata("DIALOG")
		ui.frame:SetFrameLevel(220)
	else
		ui.frame:SetFrameStrata("HIGH")
	end
end

local function OpenBattleTextColorPicker(colorKey, previewLabel)
	local tbl = ns.db and ns.db.colors and ns.db.colors[colorKey]
	if not (tbl and ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then return end
	if ui.frame then
		ui.frame:SetFrameStrata("HIGH")
	end
	if not ui.colorPickerHooked then
		ui.colorPickerHooked = true
		ColorPickerFrame:HookScript("OnHide", function()
			ui.colorPickerOwned = false
		end)
	end
	local prevR, prevG, prevB = tbl[1] or 1, tbl[2] or 1, tbl[3] or 1
	local initializing = true
	ui.colorPickerOwned = true
	ColorPickerFrame:SetupColorPickerAndShow({
		r = prevR,
		g = prevG,
		b = prevB,
		hasOpacity = false,
		swatchFunc = function()
			if initializing then return end
			local cur = ns.db and ns.db.colors and ns.db.colors[colorKey]
			if not cur then return end
			local r, g, b = ColorPickerFrame:GetColorRGB()
			local changed = math.abs(r - (cur[1] or 1)) > 0.002
				or math.abs(g - (cur[2] or 1)) > 0.002
				or math.abs(b - (cur[3] or 1)) > 0.002
			cur[1], cur[2], cur[3] = r, g, b
			RefreshColorSwatches()
			if changed and ns.TestColorSample then
				local now = GetTime()
				if now - ui.lastColorPreviewAt >= 0.35 then
					ui.lastColorPreviewAt = now
					ns.TestColorSample(colorKey, previewLabel)
				end
			end
		end,
		cancelFunc = function()
			local cur = ns.db and ns.db.colors and ns.db.colors[colorKey]
			if cur then
				cur[1], cur[2], cur[3] = prevR, prevG, prevB
			end
			RefreshColorSwatches()
		end,
	})
	initializing = false
	if ColorPickerFrame.Raise then
		ColorPickerFrame:Raise()
	end
end

---------------------------------------------------------------------------
-- Sync & Control Helpers (daves_sack / daves_map Style)
---------------------------------------------------------------------------
local function CloseOpenDropdowns()
	for i = 1, #ui.dropdowns do
		local dd = ui.dropdowns[i]
		if dd and dd.IsMenuOpen and dd:IsMenuOpen() and dd.CloseMenu then
			dd:CloseMenu()
		end
	end
end

local function NotifySetting(key)
	if not (key and Settings and Settings.NotifyUpdate and SettingsPanel and SettingsPanel:IsShown()) then return end
	local was = ui.syncingSettings
	ui.syncingSettings = true
	pcall(Settings.NotifyUpdate, ADDON .. "_" .. key)
	ui.syncingSettings = was
end

local function AddSectionHeader(parent, text, x, y, width)
	local w = width or (FW - (x - C1))
	local hdr = CreateFrame("Frame", nil, parent) -- editmode-ui: ok
	hdr:SetSize(w, 16)
	hdr:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

	local fs = hdr:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	fs:SetPoint("LEFT", hdr, "LEFT", 0, 0)
	fs:SetWordWrap(false)
	fs:SetText(text)
	fs:SetTextColor(0.95, 0.80, 0.36)

	local line = hdr:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(1, 1, 1, 0.14)
	line:SetHeight(1)
	line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
	line:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
	return y - 22
end

local function AddCheckbox(parent, label, x, y, getFn, setFn, settingKey, width)
	local w = width or CW
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate") -- editmode-ui: ok
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x - 3, y + 2)
	local builtIn = cb.Text or cb.text
	if builtIn then builtIn:SetText("") end
	local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	fs:SetPoint("LEFT", cb, "RIGHT", 3, 0)
	fs:SetWidth(math.max(60, w - 26))
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	fs:SetText(label)
	fs:SetTextColor(0.92, 0.90, 0.84)
	cb:SetHitRectInsets(0, -math.max(40, w - 26), 0, 0)
	cb:SetScript("OnClick", function(self)
		ns.Sound(self:GetChecked() and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		setFn(self:GetChecked() == true)
		if settingKey then NotifySetting(settingKey) end
	end)
	ui.controls[#ui.controls + 1] = function()
		cb:SetChecked(getFn() == true)
	end
	return y - 24
end

local function AddSlider(parent, label, x, y, width, minV, maxV, step, fmt, getFn, setFn, onCommit)
	local w = width or CW
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	title:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	title:SetText(label)
	title:SetTextColor(0.92, 0.90, 0.84)

	local valFS = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	valFS:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + w, y)
	valFS:SetTextColor(0.96, 0.82, 0.36)

	local s = CreateFrame("Slider", nil, parent, "UISliderTemplate") -- editmode-ui: ok
	s:SetSize(w, 18)
	s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 15)
	s:SetHitRectInsets(0, 0, -2, -2)
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	s:EnableMouseWheel(true)
	s:SetScript("OnMouseWheel", function(self, delta)
		local cur = self:GetValue() or minV
		self:SetValue(ns.Clamp(cur + delta * step, minV, maxV))
		if onCommit then onCommit(getFn()) end
	end)
	if onCommit then
		s:SetScript("OnMouseUp", function()
			onCommit(getFn())
		end)
	end

	local function FormatVal(val)
		if type(fmt) == "function" then
			return fmt(val)
		end
		return string.format(fmt, val)
	end

	local updating = false
	s:SetScript("OnValueChanged", function(_, v)
		if updating then return end
		local snapped = ns.Clamp(math.floor(v / step + 0.5) * step, minV, maxV)
		valFS:SetText(FormatVal(snapped))
		if snapped ~= getFn() then
			setFn(snapped)
		end
	end)

	ui.controls[#ui.controls + 1] = function()
		updating = true
		local cur = getFn()
		s:SetValue(cur)
		valFS:SetText(FormatVal(cur))
		updating = false
	end
	return y - 40
end

local function AddColor(parent, label, x, y, colorKey, width, previewLabel)
	local w = width or CW
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(w, 19)
	btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(0.96, 0.80, 0.30, 0.12)

	local border = btn:CreateTexture(nil, "BACKGROUND")
	border:SetSize(22, 14)
	border:SetPoint("LEFT", btn, "LEFT", 0, 0)
	border:SetColorTexture(0.83, 0.66, 0.31, 0.92)

	local sw = btn:CreateTexture(nil, "ARTWORK")
	sw:SetPoint("TOPLEFT", border, "TOPLEFT", 1, -1)
	sw:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -1, 1)

	local hexFS = btn:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hexFS:SetPoint("RIGHT", btn, "RIGHT", -2, 0)
	hexFS:SetJustifyH("RIGHT")

	local fs = btn:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	fs:SetPoint("LEFT", border, "RIGHT", 7, 0)
	fs:SetPoint("RIGHT", hexFS, "LEFT", -6, 0)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	fs:SetText(label)
	fs:SetTextColor(0.92, 0.90, 0.84)

	local function RefreshSwatch()
		local r, g, b = ns.GetColor(colorKey)
		sw:SetColorTexture(r, g, b, 1)
		hexFS:SetText(FormatHex(r, g, b))
	end

	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(label, 0.96, 0.82, 0.36)
		GameTooltip:AddLine("Click to pick color (live preview fires as you adjust)", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	btn:SetScript("OnClick", function()
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		OpenBattleTextColorPicker(colorKey, previewLabel or label)
	end)

	ui.colorRefreshers[#ui.colorRefreshers + 1] = RefreshSwatch
	ui.controls[#ui.controls + 1] = RefreshSwatch
	return y - 21
end

local function AddDropdown(parent, label, x, y, width, items, getFn, setFn)
	local w = width or CW
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	title:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	title:SetText(label)
	title:SetTextColor(0.92, 0.90, 0.84)

	local function CurrentItem()
		local cur = getFn()
		for i = 1, #items do
			if items[i].key == cur then return items[i] end
		end
		return items[1]
	end

	local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate") -- editmode-ui: ok
	if ok and dd and dd.SetupMenu then
		dd:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y - 18)
		dd:SetWidth(math.max(60, w - 4))
		local function ShowCurrent()
			local it = CurrentItem()
			if dd.SetDefaultText and it then
				dd:SetDefaultText(it.label or it.text or it.name or "")
			end
		end
		dd:SetupMenu(function(_, root)
			for i = 1, #items do
				local it = items[i]
				root:CreateRadio(it.label or it.text or it.name or "",
					function() return getFn() == it.key end,
					function()
						setFn(it.key)
						ShowCurrent()
					end)
			end
		end)
		ShowCurrent()
		ui.dropdowns[#ui.dropdowns + 1] = dd
		ui.controls[#ui.controls + 1] = function()
			ShowCurrent()
			if dd.Update and dd.GetMenuDescription and dd:GetMenuDescription() then
				dd:Update()
			elseif dd.GenerateMenu and not (dd.IsMenuOpen and dd:IsMenuOpen()) then
				dd:GenerateMenu()
			end
		end
	else
		local b = ns.CreatePillButton(parent, "", w, 22, function()
			local cur = CurrentItem()
			for i = 1, #items do
				if items[i] == cur then
					setFn(items[(i % #items) + 1].key)
					break
				end
			end
			ns.RefreshOptionsWindow()
		end)
		b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 18)
		ui.controls[#ui.controls + 1] = function()
			local it = CurrentItem()
			b.label:SetText(it and (it.label or it.text or it.name) or "")
		end
	end
	return y - 54
end

---------------------------------------------------------------------------
-- Tab Panels (All Fit Cleanly Inside Consistent 608x420 Body)
---------------------------------------------------------------------------
local function BuildFontsTab(p)
	local db = ns.db
	local function PreviewFontTarget()
		local lane = (ui.fontTarget and ui.fontTarget ~= "all") and ui.fontTarget or "outgoing"
		ns.TestLane(lane)
	end

	local y = AddSectionHeader(p, "Typography & Transitions", C1, -6, FW)

	local ddW = 140
	AddDropdown(p, "Outline Style", C1 + 4, y, ddW, ns.OUTLINES,
		function() return db.fontOutline end,
		function(k) db.fontOutline = k; PreviewFontTarget() end)
	AddDropdown(p, "Transition In", C1 + 162, y, ddW, ns.TRANSITIONS_IN,
		function() return db.transitionIn or "none" end,
		function(k)
			db.transitionIn = k
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			PreviewFontTarget()
		end)
	AddDropdown(p, "Transition Out", C1 + 320, y, ddW, ns.TRANSITIONS_OUT,
		function() return db.transitionOut or "none" end,
		function(k)
			db.transitionOut = k
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			PreviewFontTarget()
		end)
	AddCheckbox(p, "Drop Shadow", C1 + 478, y - 18,
		function() return db.fontShadow end,
		function(v) db.fontShadow = v; PreviewFontTarget() end, nil, 118)
	y = y - 54

	local sW = 188
	AddSlider(p, "Global Font Scale", C1, y, sW, 0.65, 1.60, 0.05, "%.2fx",
		function() return db.globalScale end, function(v) db.globalScale = v end)
	AddSlider(p, "Crit Size Boost", C1 + 203, y, sW, 1.0, 2.0, 0.05, "%.2fx",
		function() return db.critScale end, function(v) db.critScale = v end)
	AddSlider(p, "Animation Speed", C1 + 406, y, sW, 0.5, 2.0, 0.05, "%.2fx",
		function() return db.animSpeed end, function(v) db.animSpeed = v end)

	local headerY = y - 44
	headerY = AddSectionHeader(p, "Choose Font (Independent Per Lane)", C1, headerY, FW)

	local tx = C1
	for i = 1, #FONT_TARGETS do
		local tgt = FONT_TARGETS[i]
		local tb = ns.CreatePillButton(p, tgt.label, tgt.w, 20, function()
			ui.fontTarget = tgt.key
			ns.RefreshOptionsWindow()
		end)
		tb:SetPoint("TOPLEFT", p, "TOPLEFT", tx, headerY)
		tb.targetKey = tgt.key
		ui.fontTargetBtns[#ui.fontTargetBtns + 1] = tb
		tx = tx + tgt.w + 4
	end

	local statusFS = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	statusFS:SetPoint("TOPLEFT", p, "TOPLEFT", C1 + 2, headerY - 24)
	statusFS:SetWidth(FW - 4)
	statusFS:SetJustifyH("LEFT")
	statusFS:SetWordWrap(false)
	statusFS:SetTextColor(0.86, 0.82, 0.72)
	ui.fontTargetStatus = statusFS

	local sf = CreateFrame("ScrollFrame", nil, p, "ScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", p, "TOPLEFT", C1, headerY - 40)
	sf:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", C1, 6)
	sf:SetWidth(FW - 18)
	if sf.ScrollBar then
		if sf.ScrollBar.SetHideIfUnscrollable then sf.ScrollBar:SetHideIfUnscrollable(true) end
		sf.ScrollBar:ClearAllPoints()
		sf.ScrollBar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 6, 0)
		sf.ScrollBar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 6, 0)
	end
	local content = CreateFrame("Frame", nil, sf) -- editmode-ui: ok
	content:SetWidth(FW - 18)
	sf:SetScrollChild(content)

	local fonts = ns.GetFontList()
	local rowH = 32
	local cardW = 282
	for i = 1, #fonts do
		local fnt = fonts[i]
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local b = CreateFrame("Button", nil, content)
		b:SetSize(cardW, 28)
		b:SetPoint("TOPLEFT", content, "TOPLEFT", col * (cardW + 10), -row * rowH)

		local border = b:CreateTexture(nil, "BACKGROUND", nil, 0)
		border:SetAllPoints()
		border:SetColorTexture(0.24, 0.20, 0.14, 0.65)
		local inner = b:CreateTexture(nil, "BACKGROUND", nil, 1)
		inner:SetPoint("TOPLEFT", 1, -1)
		inner:SetPoint("BOTTOMRIGHT", -1, 1)
		inner:SetColorTexture(0.08, 0.08, 0.10, 0.92)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetPoint("TOPLEFT", 1, -1)
		hl:SetPoint("BOTTOMRIGHT", -1, 1)
		hl:SetColorTexture(0.96, 0.80, 0.30, 0.12)
		b.border = border
		b.inner = inner

		local sampleFS = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		sampleFS:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		sampleFS:SetJustifyH("RIGHT")
		ns.ApplyFont(sampleFS, fnt.key, 14, "OUTLINE", true)
		sampleFS:SetText("4.8k!")
		sampleFS:SetTextColor(1.0, 0.82, 0.24)
		b.sampleFS = sampleFS

		local nameFS = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		nameFS:SetPoint("LEFT", b, "LEFT", 8, 0)
		nameFS:SetPoint("RIGHT", sampleFS, "LEFT", -6, 0)
		nameFS:SetJustifyH("LEFT")
		nameFS:SetWordWrap(false)
		ns.ApplyFont(nameFS, fnt.key, 14, "OUTLINE", true)
		nameFS:SetText(fnt.label)
		b.nameFS = nameFS

		b.fontKey = fnt.key
		b:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ns.SetLaneFontKey(ui.fontTarget, fnt.key)
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			ns.RefreshOptionsWindow()
			PreviewFontTarget()
		end)
		ui.fontButtons[#ui.fontButtons + 1] = b
	end
	content:SetHeight(math.max(120, math.ceil(#fonts / 2) * rowH + 6))

	ui.controls[#ui.controls + 1] = function()
		local target = ui.fontTarget or "all"
		for i = 1, #ui.fontTargetBtns do
			local tb = ui.fontTargetBtns[i]
			tb:SetActive(tb.targetKey == target)
		end
		local activeFont
		if target == "all" then
			activeFont = ns.GetSharedFontKey()
			if ui.fontTargetStatus then
				if activeFont then
					local lbl = ns.GetFontLabel(activeFont)
					ui.fontTargetStatus:SetText("Editing All Lanes  |  Current: " .. lbl .. "  (click a font to apply to all lanes)")
				else
					ui.fontTargetStatus:SetText("Editing All Lanes  |  Mixed per-lane fonts  (pick a lane above, or click a font to apply to all)")
				end
			end
		else
			activeFont = ns.GetLaneFontKey(target)
			if ui.fontTargetStatus then
				local meta = ns.LANE_META[target]
				local lbl = ns.GetFontLabel(activeFont)
				ui.fontTargetStatus:SetText("Editing " .. (meta and meta.label or target) .. "  |  Current: " .. lbl .. "  (click any font to preview)")
			end
		end
		for i = 1, #ui.fontButtons do
			local b = ui.fontButtons[i]
			if activeFont ~= nil and b.fontKey == activeFont then
				b.border:SetColorTexture(0.96, 0.80, 0.30, 1)
				b.inner:SetColorTexture(0.24, 0.19, 0.08, 0.92)
				b.nameFS:SetTextColor(1.0, 0.92, 0.56)
			else
				b.border:SetColorTexture(0.22, 0.20, 0.16, 0.65)
				b.inner:SetColorTexture(0.08, 0.08, 0.10, 0.90)
				b.nameFS:SetTextColor(0.92, 0.90, 0.84)
			end
		end
	end
end

local function BuildGeneralTab(p)
	local db = ns.db
	local yL = AddSectionHeader(p, "Core Battle Text Display", C1, -6, CW)
	yL = AddCheckbox(p, "Enable Dave's Battle Text", C1, yL,
		function() return db.enabled end,
		function(v) db.enabled = v; ns.SyncBlizzFCT(true) end, "enabled", CW)
	yL = AddCheckbox(p, "Abbreviate large numbers (12.4k)", C1, yL,
		function() return db.shortNumbers end, function(v) db.shortNumbers = v end, nil, CW)
	yL = AddCheckbox(p, "Golden bloom behind crits", C1, yL,
		function() return db.critGlow end, function(v) db.critGlow = v end, nil, CW)
	yL = AddCheckbox(p, "Hide Blizzard default combat text", C1, yL,
		function() return db.hideBlizzFCT end,
		function(v) db.hideBlizzFCT = v; ns.SyncBlizzFCT(true) end, "hideBlizzFCT", CW)

	yL = AddSectionHeader(p, "Text Formatting", C1, yL - 10, CW)
	yL = AddDropdown(p, "Line Format", C1, yL, CW, ns.LINE_FORMATS,
		function() return db.lineFormat end,
		function(k) db.lineFormat = k; ns.TestLane("outgoing") end)
	yL = AddSlider(p, "Text Lane Opacity", C1, yL, CW, 0.35, 1.0, 0.05, FormatPct,
		function() return db.laneAlpha end, function(v) db.laneAlpha = v end)
	AddSlider(p, "Notifications Scroll Speed", C1, yL, CW, 0.25, 2.00, 0.05, "%.2fx",
		function()
			local ncfg = db.lanes and db.lanes.notifications
			return (ncfg and ncfg.speed) or 0.50
		end,
		function(v)
			if db.lanes and db.lanes.notifications then
				db.lanes.notifications.speed = v
				if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			end
		end,
		function() ns.TestLane("notifications") end)

	local yR = AddSectionHeader(p, "Window Styling (Dave's Sack)", C2, -6, CW)
	yR = AddSlider(p, "Window Scale", C2, yR, CW, 0.50, 1.50, 0.05, FormatPct,
		function() return db.windowScale or 1.0 end,
		function(v) db.windowScale = v end,
		function()
			ApplyOptionsChrome()
			if ns.RefreshSummaryWindow then ns.RefreshSummaryWindow() end
		end)
	yR = AddSlider(p, "Background Opacity", C2, yR, CW, 0.20, 1.00, 0.05, FormatPct,
		function() return db.backgroundAlpha or 0.80 end,
		function(v)
			db.backgroundAlpha = v
			ApplyOptionsChrome()
			if ns.RefreshSummaryWindow then ns.RefreshSummaryWindow() end
		end)
	yR = AddDropdown(p, "Background Style", C2, yR, CW, ns.BG_STYLES,
		function() return db.backgroundStyle or "dark" end,
		function(k)
			db.backgroundStyle = k
			ApplyOptionsChrome()
			if ns.RefreshSummaryWindow then ns.RefreshSummaryWindow() end
		end)

	yR = AddSectionHeader(p, "Skill Icons (Scales With Text)", C2, yR - 6, CW)
	yR = AddCheckbox(p, "Show skill icons beside text", C2, yR,
		function() return db.showIcons end,
		function(v)
			db.showIcons = v
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			ns.TestLane("outgoing")
		end, "showIcons", CW)
	yR = AddCheckbox(p, "Beveled brass icon border", C2, yR,
		function() return db.iconBorder end,
		function(v)
			db.iconBorder = v
			ns.TestLane("outgoing")
		end, nil, CW)
	yR = AddDropdown(p, "Icon Position", C2, yR, CW, ns.ICON_SIDES,
		function() return db.iconSide or "left" end,
		function(k)
			db.iconSide = k
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			ns.TestLane("outgoing")
		end)
	AddSlider(p, "Icon Scale (relative to text)", C2, yR, CW, 0.60, 1.80, 0.05, FormatPct,
		function() return db.iconScale or 1.0 end,
		function(v)
			db.iconScale = v
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
		end,
		function() ns.TestLane("outgoing") end)
end

local function BuildLanesTab(p)
	local db = ns.db
	local y = AddSectionHeader(p, "Movable Text Lanes (Also in Blizzard Edit Mode)", C1, -6, FW)

	local tip = p:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	tip:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y)
	tip:SetText("Use Unlock Lanes (or Esc > Edit Mode) to drag lanes with magnetic snapping and per-lane settings.")
	y = y - 20

	for i = 1, #ns.LANE_ORDER do
		local k = ns.LANE_ORDER[i]
		local meta = ns.LANE_META[k]
		local row = CreateFrame("Frame", nil, p) -- editmode-ui: ok
		row:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y)
		row:SetSize(FW, 58)

		local rbg = row:CreateTexture(nil, "BACKGROUND")
		rbg:SetAllPoints()
		rbg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.045 or 0.03)

		local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate") -- editmode-ui: ok
		cb:SetSize(24, 24)
		cb:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -6)
		local builtIn = cb.Text or cb.text
		if builtIn then builtIn:SetText("") end
		local lbl = cb:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
		lbl:SetText(meta.label)
		lbl:SetTextColor(0.96, 0.82, 0.36)
		cb:SetHitRectInsets(0, -142, 0, 0)
		cb:SetScript("OnClick", function(self)
			ns.Sound(self:GetChecked() and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			db.lanes[k].enabled = self:GetChecked() == true
			ns.UpdateLaneUnlockVisuals()
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
		end)

		local fontBtn = ns.CreatePillButton(row, "", 150, 19, function()
			if ns.OpenOptionsTab then ns.OpenOptionsTab("fonts", k) end
		end)
		fontBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -218, -7)
		if fontBtn.label then
			fontBtn.label:SetWidth(138)
			fontBtn.label:SetWordWrap(false)
		end
		fontBtn:SetScript("OnEnter", function(self)
			local fontLbl = ns.GetFontLabel(ns.GetLaneFontKey(k))
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(meta.label .. " Font", 0.96, 0.82, 0.36)
			GameTooltip:AddLine("Current: " .. fontLbl, 1, 1, 1)
			GameTooltip:AddLine("Click to choose an independent font for this lane.", 0.82, 0.82, 0.82, true)
			GameTooltip:Show()
		end)
		fontBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

		local styleBtns = {}
		for sIdx = 1, #ns.ANIM_STYLES do
			local st = ns.ANIM_STYLES[sIdx]
			local sb = ns.CreatePillButton(row, st.text, 78, 19, function()
				db.lanes[k].style = st.key
				ns.RefreshOptionsWindow()
				if ns.RefreshEditDialog then ns.RefreshEditDialog() end
				ns.TestLane(k)
			end)
			sb:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8 + (sIdx - 1) * 82, 7)
			sb.styleKey = st.key
			styleBtns[#styleBtns + 1] = sb
		end

		local laneColorMap = {
			outgoing = { key = "physical", label = "Outgoing Physical" },
			incoming = { key = "incomingPhysical", label = "Incoming Physical" },
			healing = { key = "heal", label = "Healing" },
			notifications = { key = "proc", label = "Class Procs" },
		}
		local laneColSpec = laneColorMap[k]
		if laneColSpec then
			local swBtn = CreateFrame("Button", nil, row)
			swBtn:SetSize(22, 16)
			swBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -152, -9)
			local swBrd = swBtn:CreateTexture(nil, "BACKGROUND")
			swBrd:SetAllPoints()
			swBrd:SetColorTexture(0.83, 0.66, 0.31, 0.92)
			local sw = swBtn:CreateTexture(nil, "ARTWORK")
			sw:SetPoint("TOPLEFT", 1, -1)
			sw:SetPoint("BOTTOMRIGHT", -1, 1)
			local function RefreshLaneSw()
				local r, g, b = ns.GetColor(laneColSpec.key)
				sw:SetColorTexture(r, g, b, 1)
			end
			swBtn:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:SetText(laneColSpec.label .. " Color", 0.96, 0.82, 0.36)
				GameTooltip:AddLine("Click to change color (more colors in the Colors tab)", 1, 1, 1, true)
				GameTooltip:Show()
			end)
			swBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
			swBtn:SetScript("OnClick", function()
				ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
				OpenBattleTextColorPicker(laneColSpec.key, laneColSpec.label)
			end)
			ui.colorRefreshers[#ui.colorRefreshers + 1] = RefreshLaneSw
			ui.controls[#ui.controls + 1] = RefreshLaneSw
		else
			local colBtn = ns.CreatePillButton(row, "Colors", 56, 18, function()
				if ns.OpenOptionsTab then ns.OpenOptionsTab("colors") end
			end)
			colBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -152, -8)
		end

		local plusBtn = ns.CreatePillButton(row, "+", 26, 19, function()
			db.lanes[k].fontSize = ns.Clamp((db.lanes[k].fontSize or 18) + 1, 10, 42)
			ns.RefreshOptionsWindow()
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			ns.TestLane(k)
		end)
		plusBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -7)

		local minusBtn = ns.CreatePillButton(row, "-", 26, 19, function()
			db.lanes[k].fontSize = ns.Clamp((db.lanes[k].fontSize or 18) - 1, 10, 42)
			ns.RefreshOptionsWindow()
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
			ns.TestLane(k)
		end)
		minusBtn:SetPoint("RIGHT", plusBtn, "LEFT", -4, 0)

		local sizeFS = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		sizeFS:SetPoint("RIGHT", minusBtn, "LEFT", -8, 0)
		sizeFS:SetTextColor(0.92, 0.88, 0.76)

		local testBtn = ns.CreatePillButton(row, "Test", 56, 19, function()
			ns.TestLane(k)
		end)
		testBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 7)

		ui.controls[#ui.controls + 1] = function()
			local cfg = db.lanes[k]
			local fontLbl = ns.GetFontLabel(ns.GetLaneFontKey(k))
			cb:SetChecked(cfg.enabled == true)
			fontBtn.label:SetText(fontLbl)
			sizeFS:SetFormattedText("Size: %d pt", cfg.fontSize or 18)
			for j = 1, #styleBtns do
				styleBtns[j]:SetActive(styleBtns[j].styleKey == cfg.style)
			end
		end

		y = y - 63
	end
end

local function BuildColorsTab(p)
	local yL = AddSectionHeader(p, "Outgoing Spell Schools", C1, -6, CW)
	yL = AddColor(p, "Physical", C1, yL, "physical", CW, "Physical")
	yL = AddColor(p, "Holy", C1, yL, "holy", CW, "Holy")
	yL = AddColor(p, "Fire", C1, yL, "fire", CW, "Fire")
	yL = AddColor(p, "Nature", C1, yL, "nature", CW, "Nature")
	yL = AddColor(p, "Frost", C1, yL, "frost", CW, "Frost")
	yL = AddColor(p, "Shadow", C1, yL, "shadow", CW, "Shadow")
	yL = AddColor(p, "Arcane", C1, yL, "arcane", CW, "Arcane")

	yL = AddSectionHeader(p, "Incoming & Healing", C1, yL - 8, CW)
	yL = AddColor(p, "Incoming Physical", C1, yL, "incomingPhysical", CW, "Melee")
	yL = AddColor(p, "Incoming Spell", C1, yL, "incomingSpell", CW, "Spell")
	yL = AddColor(p, "Healing", C1, yL, "heal", CW, "Flash Heal")
	yL = AddColor(p, "Healing Crit", C1, yL, "healCrit", CW, "Greater Heal")
	yL = AddColor(p, "Mana / Resource Gain", C1, yL, "energize", CW, "Mana")
	yL = AddColor(p, "Mitigation (Miss / Parry)", C1, yL, "mitigation", CW, "Parry")
	AddColor(p, "Pet Damage Taken", C1, yL, "pet", CW, "Pet")

	local yR = AddSectionHeader(p, "Procs, Alerts & Gains", C2, -6, CW)
	yR = AddColor(p, "Class Procs", C2, yR, "proc", CW, "Overpower")
	yR = AddColor(p, "Combo Points", C2, yR, "combo", CW, "5 Combo")
	yR = AddColor(p, "Low Health Warning", C2, yR, "warning", CW, "LOW HEALTH")
	yR = AddColor(p, "Combat Enter Banner", C2, yR, "combat", CW, "+ Combat")
	yR = AddColor(p, "Stealth Status", C2, yR, "stealth", CW, "Stealthed")
	yR = AddColor(p, "Experience (XP)", C2, yR, "xp", CW, "+450 XP")
	yR = AddColor(p, "Reputation", C2, yR, "rep", CW, "+150 Rep")
	yR = AddColor(p, "Honor", C2, yR, "honor", CW, "+25 Honor")
	yR = AddColor(p, "Looted Items", C2, yR, "loot", CW, "Looted Item")
	yR = AddColor(p, "Looted Gold / Money", C2, yR, "money", CW, "+1g 20s")
	yR = AddColor(p, "Skill-Ups", C2, yR, "skill", CW, "Skill Up")
	yR = AddColor(p, "Fight Summary Banner", C2, yR, "summary", CW, "Fight Summary")

	local resetBtn = ns.CreatePillButton(p, "Reset All Colors", 136, 22, function()
		ns.ResetBattleTextColors()
	end)
	resetBtn:SetPoint("TOPLEFT", p, "TOPLEFT", C2, yR - 14)
end

local function BuildFiltersTab(p)
	local db = ns.db
	local y = AddSectionHeader(p, "Smart Rapid-Hit Merging & Thresholds", C1, -6, FW)
	y = AddCheckbox(p, "Merge rapid multi-hits of the same spell (e.g. Swipe 412 (x3))", C1, y,
		function() return db.mergeEnabled end, function(v) db.mergeEnabled = v end, nil, FW)
	local sW = 188
	AddSlider(p, "Merge Window", C1, y - 2, sW, 0.15, 1.0, 0.05, "%.2f s",
		function() return db.mergeWindow end, function(v) db.mergeWindow = v end)
	AddSlider(p, "Min Damage Filter", C1 + 203, y - 2, sW, 0, 500, 10, "%d",
		function() return db.minDamage end, function(v) db.minDamage = v end)
	AddSlider(p, "Min Heal Filter", C1 + 406, y - 2, sW, 0, 500, 10, "%d",
		function() return db.minHeal end, function(v) db.minHeal = v end)

	y = AddSectionHeader(p, "Displayed Categories", C1, y - 48, FW)
	local yL = y
	yL = AddCheckbox(p, "Outgoing Damage", C1, yL, function() return db.showOutgoing end, function(v) db.showOutgoing = v end, nil, CW)
	yL = AddCheckbox(p, "Incoming Damage", C1, yL, function() return db.showIncoming end, function(v) db.showIncoming = v end, nil, CW)
	yL = AddCheckbox(p, "Healing (Outgoing & Incoming)", C1, yL, function() return db.showHealing end, function(v) db.showHealing = v end, nil, CW)
	yL = AddCheckbox(p, "Pet Damage & Healing", C1, yL, function() return db.showPet end, function(v) db.showPet = v end, nil, CW)
	yL = AddCheckbox(p, "Party / group damage (off = self & pet)", C1, yL,
		function() return db.showPartyDamage end,
		function(v)
			db.showPartyDamage = v
			if ns.RefreshEditDialog then ns.RefreshEditDialog() end
		end, "showPartyDamage", CW)
	yL = AddCheckbox(p, "Miss / Dodge / Parry / Block / Resist", C1, yL, function() return db.showMitigations end, function(v) db.showMitigations = v end, nil, CW)
	yL = AddCheckbox(p, "Mana / Rage / Energy Gains", C1, yL, function() return db.showEnergize end, function(v) db.showEnergize = v end, nil, CW)
	AddCheckbox(p, "Combat Enter / Leave Banners", C1, yL, function() return db.showCombatState end, function(v) db.showCombatState = v end, nil, CW)

	local yR = y
	yR = AddCheckbox(p, "Class Procs & Reactive Alerts", C2, yR, function() return db.showProcs end, function(v) db.showProcs = v end, nil, CW)
	yR = AddCheckbox(p, "Combo Points Counter", C2, yR, function() return db.showComboPoints end, function(v) db.showComboPoints = v end, nil, CW)
	yR = AddCheckbox(p, "Experience Gains (XP)", C2, yR, function() return db.showXP end, function(v) db.showXP = v end, nil, CW)
	yR = AddCheckbox(p, "Reputation & Honor Gains", C2, yR, function() return db.showRep end, function(v) db.showRep = v; db.showHonor = v end, nil, CW)
	yR = AddCheckbox(p, "Looted Items", C2, yR, function() return db.showLoot end, function(v) db.showLoot = v end, nil, CW)
	yR = AddCheckbox(p, "Looted Money / Gold", C2, yR, function() return db.showMoney end, function(v) db.showMoney = v end, nil, CW)
	AddCheckbox(p, "Skill-Ups & Stealth Indicator", C2, yR, function() return db.showSkill end, function(v) db.showSkill = v; db.showStealth = v end, nil, CW)
end

local function BuildAlertsTab(p)
	local db = ns.db
	local yL = AddSectionHeader(p, "Low Vital Warnings", C1, -6, CW)
	yL = AddCheckbox(p, "Low Health Warning Banner", C1, yL,
		function() return db.lowHealthEnabled end, function(v) db.lowHealthEnabled = v end, nil, CW)
	yL = AddSlider(p, "Low Health Threshold", C1, yL - 2, CW, 10, 50, 5, "%d%%",
		function() return db.lowHealthPct end, function(v) db.lowHealthPct = v end)

	yL = AddCheckbox(p, "Low Mana Warning Banner", C1, yL - 6,
		function() return db.lowManaEnabled end, function(v) db.lowManaEnabled = v end, nil, CW)
	AddSlider(p, "Low Mana Threshold", C1, yL - 2, CW, 10, 50, 5, "%d%%",
		function() return db.lowManaPct end, function(v) db.lowManaPct = v end)

	local yR = AddSectionHeader(p, "Audio Cues & Fight Summary", C2, -6, CW)
	yR = AddCheckbox(p, "Play audio alert on Low Health / Mana", C2, yR,
		function() return db.playLowVitalSound end, function(v) db.playLowVitalSound = v end, nil, CW)
	yR = AddCheckbox(p, "Play audio chime on Proc / Alert", C2, yR,
		function() return db.playProcSound end, function(v) db.playProcSound = v end, nil, CW)
	yR = AddCheckbox(p, "Play crisp cue on Outgoing Crit", C2, yR,
		function() return db.playCritSound end, function(v) db.playCritSound = v end, nil, CW)
	AddCheckbox(p, "Show End-of-Fight DPS & Healing Summary", C2, yR,
		function() return db.showFightSummary end, function(v) db.showFightSummary = v end, "showFightSummary", CW)
end

---------------------------------------------------------------------------
-- Window Construction (Plain Top-Level Frame + Child DialogBorderTranslucentTemplate)
---------------------------------------------------------------------------
local function SelectTab(key)
	CloseOpenDropdowns()
	ui.activeTab = key
	for k, panel in pairs(ui.panels) do
		panel:SetShown(k == key)
	end
	for i = 1, #ui.tabs do
		local b = ui.tabs[i]
		local on = (b.tabKey == key)
		if on then
			b.bg:SetColorTexture(0.83, 0.66, 0.31, 0.30)
			b.edge:SetColorTexture(0.85, 0.68, 0.25, 0.92)
			b.fs:SetTextColor(1.0, 0.86, 0.35)
		else
			b.bg:SetColorTexture(0.12, 0.12, 0.14, 0.75)
			b.edge:SetColorTexture(1, 1, 1, 0.14)
			b.fs:SetTextColor(0.82, 0.82, 0.85)
		end
	end
end

local function CreateOptionsWindow()
	-- Plain Frame on HIGH strata (matching daves_sack & daves_plater) so ColorPickerFrame
	-- (DIALOG) and WowStyle1DropdownTemplate menus ALWAYS open strictly in front!
	local f = CreateFrame("Frame", "DavesBattleTextOptions", UIParent) -- editmode-ui: ok
	f:SetSize(WIN_W, WIN_H)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	if f.SetDontSavePosition then f:SetDontSavePosition(true) end
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:SetScale(ns.Clamp(ns.db.windowScale or 1.0, 0.50, 1.50))
	f:Hide()

	local border = CreateFrame("Frame", nil, f, "DialogBorderTranslucentTemplate") -- editmode-ui: ok
	border:SetAllPoints()
	ui.border = border

	local bg = border.Bg or border:CreateTexture(nil, "BACKGROUND", nil, -5)
	bg:ClearAllPoints()
	bg:SetPoint("TOPLEFT", border, "TOPLEFT", 7, -7)
	bg:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -7, 7)
	ui.bg = bg

	local scrim = border:CreateTexture(nil, "BACKGROUND", nil, -4)
	scrim:SetPoint("TOPLEFT", border, "TOPLEFT", 7, -7)
	scrim:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -7, 7)
	ui.scrim = scrim
	ns.ApplyDialogChrome(bg, scrim, ns.db.backgroundStyle, ns.db.backgroundAlpha)

	-- Centered title + icon (matching daves_sack/Market.lua & daves_plater)
	local title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOP", f, "TOP", 10, -14)
	title:SetText("Dave's Battle Text")

	local titleIcon = f:CreateTexture(nil, "ARTWORK")
	titleIcon:SetSize(18, 18)
	titleIcon:SetPoint("RIGHT", title, "LEFT", -6, 0)
	titleIcon:SetTexture("Interface\\Icons\\Ability_Warrior_SavageBlow")
	titleIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local verBadge = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	verBadge:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 2, -18)
	verBadge:SetText("v" .. ns.VERSION)

	local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButtonNoScripts")
	closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
	closeBtn:SetFrameLevel(f:GetFrameLevel() + 5)
	closeBtn:SetScript("OnClick", function() f:Hide() end)

	-- Clean Market.lua-Style Top Tab Bar (y = -40, h = 24, exact 608px flush width)
	local tabGap = 3
	local availW = INNER_W - (#TABS - 1) * tabGap
	local baseW = math.floor(availW / #TABS)
	local remW = availW - baseW * #TABS
	local tabX = PAD
	for i = 1, #TABS do
		local t = TABS[i]
		local tabW = baseW + ((i <= remW) and 1 or 0)
		local tb = CreateFrame("Button", nil, f)
		tb:SetSize(tabW, 24)
		tb:SetPoint("TOPLEFT", f, "TOPLEFT", tabX, -40)
		tabX = tabX + tabW + tabGap
		local bBg = tb:CreateTexture(nil, "BACKGROUND")
		bBg:SetAllPoints()
		tb.bg = bBg
		local edge = tb:CreateTexture(nil, "ARTWORK")
		edge:SetHeight(2)
		edge:SetPoint("BOTTOMLEFT")
		edge:SetPoint("BOTTOMRIGHT")
		tb.edge = edge
		local hl = tb:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.08)
		local fs = tb:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 1)
		fs:SetText(t.label)
		tb.fs = fs
		tb.tabKey = t.key
		tb:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			SelectTab(t.key)
		end)
		ui.tabs[i] = tb

		local panel = CreateFrame("Frame", nil, f) -- editmode-ui: ok
		panel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -100)
		panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 14)
		panel:Hide()
		ui.panels[t.key] = panel
	end

	-- Compact Quick Action Bar right beneath tabs (y = -70, h = 22)
	local testBtn = ns.CreatePillButton(f, "Test Text", 104, 21, function() ns.RunTestBurst() end)
	testBtn:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -70)

	local unlockBtn = ns.CreatePillButton(f, "Unlock Lanes", 118, 21, function()
		ns.SetUnlocked(not ns.unlocked)
	end)
	unlockBtn:SetPoint("LEFT", testBtn, "RIGHT", 6, 0)
	ui.unlockBtn = unlockBtn

	local lastBtn = ns.CreatePillButton(f, "Last Fight", 104, 21, function()
		ns.ToggleSummaryWindow()
	end)
	lastBtn:SetPoint("LEFT", unlockBtn, "RIGHT", 6, 0)

	local resetBtn = ns.CreatePillButton(f, "Reset Defaults", 118, 21, function()
		ns.ResetDefaults()
	end)
	resetBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -70)

	local div = f:CreateTexture(nil, "ARTWORK")
	div:SetHeight(1)
	div:SetColorTexture(1, 1, 1, 0.14)
	div:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -96)
	div:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -96)

	BuildFontsTab(ui.panels.fonts)
	BuildGeneralTab(ui.panels.general)
	BuildLanesTab(ui.panels.lanes)
	BuildColorsTab(ui.panels.colors)
	BuildFiltersTab(ui.panels.filters)
	BuildAlertsTab(ui.panels.alerts)

	SelectTab("fonts")
	f:SetScript("OnShow", function() ns.RefreshOptionsWindow() end)
	f:SetScript("OnHide", CloseOpenDropdowns)

	tinsert(UISpecialFrames, "DavesBattleTextOptions")
	ui.frame = f
	return f
end

function ns.RefreshOptionsWindow()
	if not ui.frame then return end
	ApplyOptionsChrome()
	if ui.unlockBtn then
		ui.unlockBtn.label:SetText(ns.unlocked and "Lock Lanes" or "Unlock Lanes")
		ui.unlockBtn:SetActive(ns.unlocked)
	end
	for i = 1, #ui.controls do
		ui.controls[i]()
	end
end

function ns.NotifyIconSettings()
	NotifySetting("showIcons")
end

function ns.NotifyPartyDamageSetting()
	NotifySetting("showPartyDamage")
end

function ns.NotifyAllSettings()
	NotifySetting("enabled")
	NotifySetting("showIcons")
	NotifySetting("showPartyDamage")
	NotifySetting("hideBlizzFCT")
	NotifySetting("showFightSummary")
end

function ns.OpenOptionsTab(tabKey, laneTarget)
	local f = ui.frame or CreateOptionsWindow()
	ns.SyncOptionsStrata()
	if laneTarget == "all" or (type(laneTarget) == "string" and ns.LANE_META and ns.LANE_META[laneTarget]) then
		ui.fontTarget = laneTarget
	end
	if tabKey and ui.panels[tabKey] then
		SelectTab(tabKey)
	end
	f:Show()
	ns.RefreshOptionsWindow()
	if f.Raise then f:Raise() end
end

function ns.ToggleOptionsWindow()
	local f = ui.frame or CreateOptionsWindow()
	if f:IsShown() then
		f:Hide()
	else
		ns.SyncOptionsStrata()
		f:Show()
		if f.Raise then f:Raise() end
	end
end

---------------------------------------------------------------------------
-- Synced Blizzard Settings Panel (Esc > Options > AddOns > Dave's Battle Text)
---------------------------------------------------------------------------
function ns.InitOptions()
	if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
	local category = Settings.RegisterVerticalLayoutCategory(ns.TITLE)
	ui.settingsCategory = category

	-- IMPORTANT (Forever taint rule): keep addSearchTags = false and register via Settings.RegisterInitializer.
	-- Passing addSearchTags = true writes initializer.searchTags outside SettingsInbound's secure AttributeDelegate,
	-- tainting SettingsPanel:FindInitializersMatchingSearchText whenever the user searches in Esc > Options
	-- (which taints search-result Blizzard controls like Action Bars 2-8 / Status Text and breaks Edit Mode).
	if Settings.RegisterInitializer and CreateSettingsButtonInitializer then
		Settings.RegisterInitializer(category, CreateSettingsButtonInitializer(
			"Full Battle Text Configuration",
			"Open /dbt",
			function() ns.OpenOptionsTab("fonts") end,
			"Open the full Dave's Battle Text window with live 20+ font showcase, lane settings, filters, alerts, and /dbt last fight summary.",
			false
		))
		Settings.RegisterInitializer(category, CreateSettingsButtonInitializer(
			"Test Battle Text",
			"Run Test",
			function() if ns.RunTestBurst then ns.RunTestBurst() end end,
			"Fire a sample combat text burst across your lanes.",
			false
		))
	end

	local function AddBool(key, name, tip, afterFn)
		local s = Settings.RegisterAddOnSetting(category, ADDON .. "_" .. key, key, ns.db,
			Settings.VarType.Boolean, name, ns.DEFAULTS[key])
		Settings.CreateCheckbox(category, s, tip)
		s:SetValueChangedCallback(function()
			if ui.syncingSettings then return end
			if afterFn then afterFn() end
			if ui.frame and ui.frame:IsShown() then ns.RefreshOptionsWindow() end
		end)
	end

	AddBool("enabled", "Enable Dave's Battle Text", "Show scrolling combat text across Dave's Battle Text lanes.", function() ns.SyncBlizzFCT(true) end)
	AddBool("showIcons", "Show skill icons beside text", "Display the spell or ability icon beside combat text (scales automatically with text size).", function()
		if ns.RefreshEditDialog then ns.RefreshEditDialog() end
		if ns.TestLane then ns.TestLane("outgoing") end
	end)
	AddBool("showPartyDamage", "Include party / group damage", "Off (default): in parties and raids, filter outgoing battle text to your active target and pet's target. On: include hits across focus and all visible enemy nameplates.", function()
		if ns.RefreshEditDialog then ns.RefreshEditDialog() end
	end)
	AddBool("hideBlizzFCT", "Hide Blizzard default floating combat text", "Turn off stock Blizzard floating damage, heals, pet numbers, and self combat text while Dave's Battle Text is active (restored automatically if unchecked or disabled).", function() ns.SyncBlizzFCT(true) end)
	AddBool("showFightSummary", "Show end-of-fight DPS/healing summary", "Display total damage, DPS, and healing when combat ends.")

	Settings.RegisterAddOnCategory(category)
end
