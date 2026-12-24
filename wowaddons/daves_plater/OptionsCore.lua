-- daves_plater / OptionsCore.lua
-- Compact, consistent-size (680x560) Dave's Plater configuration window built on the same
-- HUD chrome patterns as daves_sack & daves_map: plain top-level frame with child
-- DialogBorderTranslucentTemplate (never full-screened), 5 Market.lua-style top tabs +
-- sub-tab pill bar, compact live nameplate preview strip, scrollable 2-column content,
-- WowStyle1DropdownTemplate dropdowns, and a synced Esc > Options > AddOns launch page.

local ADDON, ns = ...

local WIN_W, WIN_H = 680, 560
local PAD = 16
local INNER_W = WIN_W - PAD * 2        -- 648
local SCROLL_W = INNER_W - 22          -- 626 (leaves 6px gap + 16px MinimalScrollBar gutter)
local COL1_X, COL2_X, COL_W = 6, 322, 296
local FULL_W = 612

ns.OPT_LAYOUT = {
	WIN_W = WIN_W,
	WIN_H = WIN_H,
	CONTENT_W = SCROLL_W,
	COL1_X = COL1_X,
	COL2_X = COL2_X,
	COL_W = COL_W,
	FULL_W = FULL_W,
}

local ui = {
	frame = nil,
	border = nil,
	bg = nil,
	scrim = nil,
	metaBadge = nil,
	primaryBtns = {},
	subBtns = {},
	subBar = nil,
	panels = {},
	tabBuilders = {},
	activePrimary = 1,
	activeSubByPrimary = {},
	activeTab = "general",
	previewMode = "target",
	preview = nil,
	previewAnchor = nil,
	previewButtons = {},
	controls = {},
	colorRefreshers = {},
	dropdowns = {},
	colorPickerOwned = false,
	colorPickerHooked = false,
	syncingSettings = false,
	settingsCategory = nil,
}

ns.optUI = ui

-- 5 Primary Top Tabs -> Sub-Tabs (2-tier top navigation matching daves_sack/Market.lua)
local PRIMARY_TABS = {
	{
		key = "plates",
		label = "Plates",
		subs = {
			{ key = "general", label = "General" },
			{ key = "enemyNpc", label = "Enemy NPC" },
			{ key = "enemyPlayer", label = "Enemy Player" },
			{ key = "friendly", label = "Friendly" },
		},
	},
	{
		key = "combat",
		label = "Combat",
		subs = {
			{ key = "target", label = "Target & Focus" },
			{ key = "threat", label = "Threat & Execute" },
			{ key = "cast", label = "Cast Bar" },
		},
	},
	{
		key = "auras",
		label = "Auras & Colors",
		subs = {
			{ key = "auras", label = "Buffs & Debuffs" },
			{ key = "custom", label = "NPC & Cast Colors" },
		},
	},
	{
		key = "look",
		label = "Fonts & Bars",
		subs = {
			{ key = "textures", label = "Textures & Chrome" },
			{ key = "fonts", label = "Font Gallery" },
		},
	},
	{
		key = "system",
		label = "Profiles & CVars",
		subs = {
			{ key = "profiles", label = "Profiles & Presets" },
			{ key = "cvars", label = "CVars & Reset" },
		},
	},
}

local PREVIEW_MODES = {
	{ key = "target", label = "Enemy NPC", name = "Defias Pillager", lvl = "18", hp = 0.78, cast = "Fireball", unint = false, imp = false, crest = "crest_elite", isFriend = false, isPlayer = false, isTarget = true, isFocus = false, quest = true },
	{ key = "eplayer", label = "Enemy Player", name = "Shadowblade", guild = "<Bloodlust>", lvl = "60", hp = 0.68, cast = "Polymorph", unint = false, imp = true, crest = nil, isFriend = false, isPlayer = true, isTarget = true, isFocus = false, quest = false },
	{ key = "tank", label = "Tank Aggro", name = "Onyxian Warder", lvl = "62", hp = 0.85, cast = "Flame Lash", unint = false, imp = false, crest = "crest_elite", isFriend = false, isPlayer = false, isTarget = false, isFocus = false, quest = false },
	{ key = "offtank", label = "Off-Tank", name = "Molten Giant", lvl = "62", hp = 0.92, cast = nil, unint = false, imp = false, crest = "crest_elite", isFriend = false, isPlayer = false, isTarget = false, isFocus = true, quest = false },
	{ key = "exec", label = "Execute", name = "Baron Geddon", lvl = "??", hp = 0.16, cast = "Living Bomb", unint = true, imp = true, crest = "crest_boss", isFriend = false, isPlayer = false, isTarget = true, isFocus = false, quest = false },
	{ key = "friend", label = "Friendly", name = "Marshal Windsor", guild = "<Stormwind>", lvl = "60", hp = 1.00, cast = nil, unint = false, imp = false, crest = nil, isFriend = true, isPlayer = true, isTarget = false, isFocus = false, quest = false },
}

---------------------------------------------------------------------------
-- Sync & Registration Helpers
---------------------------------------------------------------------------
local function CloseOpenDropdowns()
	for i = 1, #ui.dropdowns do
		local dd = ui.dropdowns[i]
		if dd and dd.IsMenuOpen and dd:IsMenuOpen() and dd.CloseMenu then
			dd:CloseMenu()
		end
	end
end

function ns.NotifyPlaterSetting(key)
	if not (key and Settings and Settings.NotifyUpdate and SettingsPanel and SettingsPanel:IsShown()) then return end
	local was = ui.syncingSettings
	ui.syncingSettings = true
	pcall(Settings.NotifyUpdate, ADDON .. "_" .. key)
	ui.syncingSettings = was
end

function ns.OnPlaterOptionChanged(key, refreshAll, skipAuraInvalidate)
	if ns.RebuildExecuteCurve then ns.RebuildExecuteCurve() end
	if not skipAuraInvalidate and ns.InvalidateAuraConfig then ns.InvalidateAuraConfig() end
	if refreshAll and ns.RefreshAllPlates then
		ns.RefreshAllPlates()
	elseif ns.ApplyAllPlateStyles then
		ns.ApplyAllPlateStyles()
	end
	if ui.preview then ns.UpdatePlaterPreview() end
	if key then ns.NotifyPlaterSetting(key) end
end

function ns.RegisterOptionsTab(key, builderFn)
	ui.tabBuilders[key] = builderFn
end

function ns.ApplyOptionsChrome()
	if not (ui.frame and ns.db) then return end
	ns.ApplyDialogChrome(ui.bg, ui.scrim, ns.db.backgroundStyle, ns.db.backgroundAlpha)
	local newScale = ns.Clamp(ns.db.windowScale or 1.0, 0.50, 1.50)
	local oldScale = ui.frame:GetScale() or 1.0
	if math.abs(newScale - oldScale) > 0.0001 then
		local cx, cy = ui.frame:GetCenter()
		ui.frame:SetScale(newScale)
		if cx and cy then
			local ratio = oldScale / newScale
			ui.frame:ClearAllPoints()
			ui.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * ratio, cy * ratio)
		end
	end
end

function ns.RefreshColorSwatches()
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

function ns.OpenColorPicker(colorTbl, onChanged, resolveTbl)
	if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then return end
	if not ui.colorPickerHooked then
		ui.colorPickerHooked = true
		ColorPickerFrame:HookScript("OnHide", function()
			ui.colorPickerOwned = false
		end)
	end
	local prevR, prevG, prevB = colorTbl[1] or 1, colorTbl[2] or 1, colorTbl[3] or 1
	local initializing = true
	ui.colorPickerOwned = true
	ColorPickerFrame:SetupColorPickerAndShow({
		r = prevR,
		g = prevG,
		b = prevB,
		hasOpacity = false,
		swatchFunc = function()
			if initializing then return end
			local cur = resolveTbl and resolveTbl() or colorTbl
			if not cur then return end
			local r, g, b = ColorPickerFrame:GetColorRGB()
			if math.abs(r - (cur[1] or 1)) < 0.0001
				and math.abs(g - (cur[2] or 1)) < 0.0001
				and math.abs(b - (cur[3] or 1)) < 0.0001 then
				return
			end
			cur[1], cur[2], cur[3] = r, g, b
			onChanged()
		end,
		cancelFunc = function()
			local cur = resolveTbl and resolveTbl() or colorTbl
			if cur then
				cur[1], cur[2], cur[3] = prevR, prevG, prevB
			end
			onChanged()
		end,
	})
	initializing = false
	if ColorPickerFrame.Raise then
		ColorPickerFrame:Raise()
	end
end

local AURA_COLOR_KEYS = { auraCC = true, auraBuff = true, auraDebuff = true }

local function OpenPaletteColor(colorKey)
	local tbl = ns.db and ns.db.colors and ns.db.colors[colorKey]
	if not tbl then return end
	local isAuraColor = AURA_COLOR_KEYS[colorKey] == true
	ns.OpenColorPicker(tbl, function()
		ns.RefreshColorSwatches()
		ns.OnPlaterOptionChanged(nil, false, not isAuraColor)
	end, function()
		return ns.db and ns.db.colors and ns.db.colors[colorKey]
	end)
end

---------------------------------------------------------------------------
-- Shared daves_sack / daves_map Style Form Controls
---------------------------------------------------------------------------
-- Gold section title with crisp inline 1px divider anchored to column width (safe while hidden).
function ns.OptHeader(parent, text, x, y, width)
	local w = width or (FULL_W - (x - COL1_X))
	local hdr = CreateFrame("Frame", nil, parent)
	hdr:SetSize(w, 16)
	hdr:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

	local fs = hdr:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	fs:SetPoint("LEFT", hdr, "LEFT", 0, 0)
	fs:SetText(text)
	fs:SetTextColor(0.95, 0.80, 0.36)

	local line = hdr:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(1, 1, 1, 0.14)
	line:SetHeight(1)
	line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
	line:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
	return y - 22
end

function ns.OptCheckbox(parent, label, x, y, getFn, setFn, settingKey, refreshAll, width)
	local w = width or COL_W
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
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
		ns.OnPlaterOptionChanged(settingKey, refreshAll)
	end)
	ui.controls[#ui.controls + 1] = function()
		cb:SetChecked(getFn() == true)
	end
	return y - 24
end

function ns.OptSlider(parent, label, x, y, width, minV, maxV, step, fmt, getFn, setFn, settingKey, onCommit)
	local w = width or COL_W
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	title:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	title:SetText(label)
	title:SetTextColor(0.92, 0.90, 0.84)

	local valFS = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	valFS:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + w, y)
	valFS:SetTextColor(0.96, 0.82, 0.36)

	local s = CreateFrame("Slider", nil, parent, "UISliderTemplate")
	s:SetSize(w, 18)
	s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 15)
	s:SetHitRectInsets(0, 0, -2, -2)
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	if onCommit then
		s:SetScript("OnMouseUp", function()
			onCommit(getFn())
		end)
	end

	local function FormatSliderVal(val)
		if type(fmt) == "function" then
			return fmt(val)
		end
		return string.format(fmt, val)
	end

	local updating = false
	s:SetScript("OnValueChanged", function(_, v)
		if updating then return end
		local snapped = ns.Clamp(math.floor(v / step + 0.5) * step, minV, maxV)
		valFS:SetText(FormatSliderVal(snapped))
		if snapped ~= getFn() then
			setFn(snapped)
			if not onCommit then
				ns.OnPlaterOptionChanged(settingKey)
			end
		end
	end)

	ui.controls[#ui.controls + 1] = function()
		updating = true
		local cur = getFn()
		s:SetValue(cur)
		valFS:SetText(FormatSliderVal(cur))
		updating = false
	end
	return y - 40
end

function ns.OptDropdown(parent, label, x, y, width, items, getFn, setFn, refreshAll)
	local w = width or COL_W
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

	local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if ok and dd and dd.SetupMenu then
		-- Inset 2px horizontally to keep common-dropdown-textholder's 8px art overhang inside ScrollFrame
		dd:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y - 16)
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
						ns.OnPlaterOptionChanged(nil, refreshAll)
						ns.RefreshOptionsWindow()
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
			ns.OnPlaterOptionChanged(nil, refreshAll)
			ns.RefreshOptionsWindow()
		end)
		b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 16)
		ui.controls[#ui.controls + 1] = function()
			local it = CurrentItem()
			b.label:SetText(it and (it.label or it.text or it.name) or "")
		end
	end
	return y - 50
end

local function FormatHex(r, g, b)
	return string.format("#%02X%02X%02X",
		math.floor(ns.Clamp(r or 1, 0, 1) * 255 + 0.5),
		math.floor(ns.Clamp(g or 1, 0, 1) * 255 + 0.5),
		math.floor(ns.Clamp(b or 1, 0, 1) * 255 + 0.5))
end

function ns.OptColor(parent, label, x, y, colorKey, width)
	local w = width or 190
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
		local tbl = ns.db and ns.db.colors and ns.db.colors[colorKey]
		if tbl then
			sw:SetColorTexture(tbl[1], tbl[2], tbl[3], 1)
			hexFS:SetText(FormatHex(tbl[1], tbl[2], tbl[3]))
		end
	end

	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(label, 0.96, 0.82, 0.36)
		GameTooltip:AddLine("Click to pick color", 1, 1, 1)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

	btn:SetScript("OnClick", function()
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		OpenPaletteColor(colorKey)
	end)

	ui.colorRefreshers[#ui.colorRefreshers + 1] = RefreshSwatch
	ui.controls[#ui.controls + 1] = RefreshSwatch
	return y - 22
end

function ns.OptEditBox(parent, width, height, x, y)
	local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	eb:SetSize(width, height or 22)
	eb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	eb:SetAutoFocus(false)
	eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	return eb
end

---------------------------------------------------------------------------
-- Compact Live Interactive Nameplate Preview Strip (y = -94, h = 116)
---------------------------------------------------------------------------
local function BuildPreviewStage(parent)
	local stage = CreateFrame("Frame", nil, parent)
	stage:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, -94)
	stage:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, -94)
	stage:SetHeight(116)
	stage:SetClipsChildren(true)

	local bg = stage:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.02, 0.02, 0.03, 0.44)

	local rimT = stage:CreateTexture(nil, "ARTWORK")
	rimT:SetPoint("TOPLEFT")
	rimT:SetPoint("TOPRIGHT")
	rimT:SetHeight(1)
	rimT:SetColorTexture(0.83, 0.66, 0.31, 0.35)

	local rimB = stage:CreateTexture(nil, "ARTWORK")
	rimB:SetPoint("BOTTOMLEFT")
	rimB:SetPoint("BOTTOMRIGHT")
	rimB:SetHeight(1)
	rimB:SetColorTexture(0.83, 0.66, 0.31, 0.35)

	local hintL = stage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hintL:SetPoint("TOPLEFT", stage, "TOPLEFT", 8, -4)
	hintL:SetText("Left-click: edit")

	local hintR = stage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hintR:SetPoint("TOPRIGHT", stage, "TOPRIGHT", -8, -4)
	hintR:SetText("Right-click: color")

	local function WirePreviewZone(btn, getMeta)
		btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		local hl = btn:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1.0, 0.86, 0.35, 0.22)
		btn:SetScript("OnEnter", function(self)
			local title, tabLabel, colorLabel = getMeta()
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(title or "Nameplate Section", 0.96, 0.82, 0.36)
			if tabLabel then
				GameTooltip:AddLine("Left-click: open " .. tabLabel, 1, 1, 1)
			end
			if colorLabel then
				GameTooltip:AddLine("Right-click: pick " .. colorLabel, 0.72, 0.92, 1.0)
			end
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		btn:SetScript("OnClick", function(_, mouseBtn)
			local _, _, _, tabKey, colorKey = getMeta()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			if mouseBtn == "RightButton" and colorKey then
				OpenPaletteColor(colorKey)
			elseif tabKey and ns.SelectOptionsTab then
				ns.SelectOptionsTab(tabKey)
			end
		end)
	end

	local modeBtns = {}
	local gap = 4
	local totalW = 0
	for i = 1, #PREVIEW_MODES do
		local m = PREVIEW_MODES[i]
		local b = CreateFrame("Button", nil, stage)
		b:SetHeight(18)
		local bBg = b:CreateTexture(nil, "BACKGROUND")
		bBg:SetAllPoints()
		b.bg = bBg
		local bHl = b:CreateTexture(nil, "HIGHLIGHT")
		bHl:SetAllPoints()
		bHl:SetColorTexture(1, 1, 1, 0.08)
		local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 0)
		fs:SetText(m.label)
		b.fs = fs
		local bw = math.max(66, math.floor((fs:GetStringWidth() or 54) + 16 + 0.5))
		b:SetWidth(bw)
		b.modeKey = m.key
		b.btnW = bw
		b:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ui.previewMode = m.key
			ns.UpdatePlaterPreview()
		end)
		modeBtns[i] = b
		totalW = totalW + bw + (i > 1 and gap or 0)
	end
	local bx = -math.floor(totalW * 0.5 + 0.5)
	for i = 1, #modeBtns do
		local b = modeBtns[i]
		b:SetPoint("BOTTOMLEFT", stage, "BOTTOM", bx, 5)
		bx = bx + b.btnW + gap
	end

	local pAnchor = CreateFrame("Frame", nil, stage)
	pAnchor:SetSize(1, 1)
	pAnchor:SetPoint("CENTER", stage, "CENTER", 0, 3)
	ui.previewAnchor = pAnchor

	local p = CreateFrame("Frame", nil, pAnchor)
	p:SetPoint("CENTER", pAnchor, "CENTER", 0, 0)

	local hiBorder = p:CreateTexture(nil, "BACKGROUND", nil, -3)
	hiBorder:SetPoint("TOPLEFT", -2, 2)
	hiBorder:SetPoint("BOTTOMRIGHT", 2, -2)
	p.hiBorder = hiBorder

	local border = p:CreateTexture(nil, "BACKGROUND", nil, -2)
	border:SetPoint("TOPLEFT", -1, 1)
	border:SetPoint("BOTTOMRIGHT", 1, -1)
	p.border = border

	local hbBg = p:CreateTexture(nil, "BACKGROUND", nil, -1)
	hbBg:SetAllPoints(p)
	p.healthBg = hbBg

	local hb = CreateFrame("StatusBar", nil, p)
	hb:SetAllPoints(p)
	hb:SetMinMaxValues(0, 1)
	p.healthBar = hb

	local execGlow = hb:CreateTexture(nil, "ARTWORK", nil, 2)
	execGlow:SetAllPoints(hb)
	execGlow:SetTexture(ns.MEDIA.bar_gloss)
	execGlow:SetBlendMode("ADD")
	p.execGlow = execGlow

	local execTick = hb:CreateTexture(nil, "OVERLAY", nil, 2)
	execTick:SetWidth(1)
	execTick:SetColorTexture(0.98, 0.82, 0.34, 0.72)
	p.execTick = execTick

	local hoverGlow = hb:CreateTexture(nil, "OVERLAY", nil, 1)
	hoverGlow:SetAllPoints(hb)
	hoverGlow:SetColorTexture(0.98, 0.84, 0.38, 0.24)
	hoverGlow:SetBlendMode("ADD")
	hoverGlow:Hide()
	p.hoverGlow = hoverGlow

	local arrowL = p:CreateTexture(nil, "OVERLAY", nil, 3)
	arrowL:SetTexture(ns.MEDIA.arrow_left)
	arrowL:SetPoint("RIGHT", p, "LEFT", -3, 0)
	p.arrowL = arrowL

	local arrowR = p:CreateTexture(nil, "OVERLAY", nil, 3)
	arrowR:SetTexture(ns.MEDIA.arrow_right)
	arrowR:SetPoint("LEFT", p, "RIGHT", 3, 0)
	p.arrowR = arrowR

	local txtFrame = CreateFrame("Frame", nil, p)
	txtFrame:SetAllPoints(p)
	txtFrame:SetFrameLevel(hb:GetFrameLevel() + 4)

	local nameFS = txtFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.nameText = nameFS

	local guildFS = txtFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	guildFS:SetPoint("TOP", nameFS, "BOTTOM", 0, -1)
	guildFS:SetTextColor(0.76, 0.78, 0.84)
	p.guildText = guildFS

	local lvlFS = txtFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lvlFS:SetPoint("LEFT", p, "LEFT", 3, 0)
	p.levelText = lvlFS

	local hpFS = txtFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.hpText = hpFS

	local crest = txtFrame:CreateTexture(nil, "OVERLAY", nil, 4)
	crest:SetSize(16, 16)
	p.crest = crest

	local quest = txtFrame:CreateTexture(nil, "OVERLAY", nil, 4)
	quest:SetTexture(ns.MEDIA.quest)
	quest:SetSize(15, 15)
	p.quest = quest

	p.auras = {}
	local sampleIcons = {
		{ tex = "Interface\\Icons\\Spell_Shadow_ShadowWordPain", dur = "11s", kind = "buff", cc = false },
		{ tex = "Interface\\Icons\\Ability_Gouge", dur = "4s", kind = "cc", cc = true },
		{ tex = "Interface\\Icons\\Spell_Fire_Immolation", dur = "8s", kind = "debuff", cc = false },
	}
	for i = 1, #sampleIcons do
		local af = CreateFrame("Button", nil, p)
		af:SetFrameLevel(hb:GetFrameLevel() + 8)
		local ab = af:CreateTexture(nil, "BACKGROUND")
		ab:SetAllPoints()
		local ai = af:CreateTexture(nil, "ARTWORK")
		ai:SetPoint("TOPLEFT", 1, -1)
		ai:SetPoint("BOTTOMRIGHT", -1, 1)
		ai:SetTexture(sampleIcons[i].tex)
		ai:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local at = af:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		at:SetPoint("CENTER")
		at:SetText(sampleIcons[i].dur)
		at:SetTextColor(1, 0.96, 0.84)
		af.border = ab
		af.timer = at
		af.kind = sampleIcons[i].kind
		af.isCC = sampleIcons[i].cc
		local auraColorKey = (af.kind == "cc") and "auraCC" or ((af.kind == "buff") and "auraBuff" or "auraDebuff")
		local auraColorLbl = (af.kind == "cc") and "CC Aura Border Color" or ((af.kind == "buff") and "Enemy Buff Border Color" or "Debuff Base Border Color")
		WirePreviewZone(af, function()
			return "Aura Icon", "Buffs & Debuffs", auraColorLbl, "auras", auraColorKey
		end)
		p.auras[i] = af
	end

	local cb = CreateFrame("StatusBar", nil, p)
	cb:SetMinMaxValues(0, 1)
	cb:SetValue(0.64)
	local cImp = cb:CreateTexture(nil, "BACKGROUND", nil, -3)
	cImp:SetPoint("TOPLEFT", -2, 2)
	cImp:SetPoint("BOTTOMRIGHT", 2, -2)
	local cBorder = cb:CreateTexture(nil, "BACKGROUND", nil, -2)
	cBorder:SetPoint("TOPLEFT", -1, 1)
	cBorder:SetPoint("BOTTOMRIGHT", 1, -1)
	cBorder:SetColorTexture(0.04, 0.04, 0.05, 0.96)
	local cBg = cb:CreateTexture(nil, "BACKGROUND", nil, -1)
	cBg:SetAllPoints()
	cBg:SetColorTexture(0.08, 0.08, 0.10, 0.88)
	local cIconBox = CreateFrame("Frame", nil, cb)
	local cIconBg = cIconBox:CreateTexture(nil, "BACKGROUND")
	cIconBg:SetAllPoints()
	cIconBg:SetColorTexture(0.04, 0.04, 0.05, 0.96)
	local cIcon = cIconBox:CreateTexture(nil, "ARTWORK")
	cIcon:SetPoint("TOPLEFT", 1, -1)
	cIcon:SetPoint("BOTTOMRIGHT", -1, 1)
	cIcon:SetTexture("Interface\\Icons\\Spell_Fire_FlameBolt")
	cIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local cShield = cIconBox:CreateTexture(nil, "OVERLAY")
	cShield:SetTexture(ns.MEDIA.shield)
	cShield:SetPoint("CENTER")
	local cSpell = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cSpell:SetPoint("LEFT", cb, "LEFT", 4, 0)
	local cTime = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cTime:SetPoint("RIGHT", cb, "RIGHT", -3, 0)
	cb.impBorder = cImp
	cb.border = cBorder
	cb.bg = cBg
	cb.iconBox = cIconBox
	cb.iconBg = cIconBg
	cb.shield = cShield
	cb.spellText = cSpell
	cb.timeText = cTime
	p.castBar = cb

	-- Clickable Preview Section Hitboxes (Left = edit section, Right = pick color)
	local barHit = CreateFrame("Button", nil, p)
	barHit:SetAllPoints(hb)
	barHit:SetFrameLevel(hb:GetFrameLevel() + 5)
	WirePreviewZone(barHit, function()
		local mk = ui.previewMode
		local db = ns.db
		if mk == "tank" then return "Health Bar (Tank Aggro)", "Threat & Execute", "Tank Secure Aggro Color", "threat", "tankAggro"
		elseif mk == "offtank" then return "Health Bar (Off-Tank)", "Threat & Execute", "Off-Tank Aggro Color", "threat", "tankOffTank"
		elseif mk == "exec" then return "Health Bar (Execute)", "Threat & Execute", "Execute Glow Color", "threat", "executeGlow"
		elseif mk == "eplayer" then
			local cLbl = (db and db.enemyPlayer.classColorBar) and "Hostile Fallback (class color active)" or "Hostile Bar Color"
			return "Health Bar (Enemy Player)", "Enemy Player", cLbl, "enemyPlayer", "hostile"
		elseif mk == "friend" then
			local cLbl = (db and db.friendlyPlayer.classColorBar) and "Friendly Fallback (class color active)" or "Friendly Bar Color"
			return "Health Bar (Friendly)", "Friendly", cLbl, "friendly", "friendly"
		end
		return "Health Bar (Enemy NPC)", "Enemy NPC", "Hostile Bar Color", "enemyNpc", "hostile"
	end)
	p.barHit = barHit

	local nameHit = CreateFrame("Button", nil, p)
	nameHit:SetPoint("TOPLEFT", nameFS, "TOPLEFT", -6, 2)
	nameHit:SetPoint("BOTTOMRIGHT", nameFS, "BOTTOMRIGHT", 6, -2)
	nameHit:SetFrameLevel(hb:GetFrameLevel() + 7)
	WirePreviewZone(nameHit, function()
		local mk = ui.previewMode
		local db = ns.db
		local tabKey = (mk == "eplayer") and "enemyPlayer" or ((mk == "friend") and "friendly" or "fonts")
		local tabLbl = (mk == "eplayer") and "Enemy Player" or ((mk == "friend") and "Friendly" or "Font Gallery")
		local isFriendNameOnly = (mk == "friend" and db and db.friendlyPlayer.mode ~= "bar")
		local cKey = isFriendNameOnly and "friendly" or "nameText"
		local cLbl
		if mk == "friend" and db and db.friendlyPlayer.classColorName then
			cLbl = "Friendly Fallback (class color active)"
		elseif mk == "eplayer" and db and db.enemyPlayer.classColorName then
			cLbl = "Name Fallback (class color active)"
		else
			cLbl = (cKey == "friendly") and "Friendly Name Color" or "Name Text Color"
		end
		return "Unit Name & Font", tabLbl, cLbl, tabKey, cKey
	end)
	p.nameHit = nameHit

	local hpHit = CreateFrame("Button", nil, p)
	hpHit:SetPoint("TOPLEFT", hpFS, "TOPLEFT", -4, 2)
	hpHit:SetPoint("BOTTOMRIGHT", hpFS, "BOTTOMRIGHT", 4, -2)
	hpHit:SetFrameLevel(hb:GetFrameLevel() + 8)
	WirePreviewZone(hpHit, function()
		local tabKey = (ui.previewMode == "eplayer") and "enemyPlayer" or "enemyNpc"
		local tabLbl = (ui.previewMode == "eplayer") and "Enemy Player" or "Enemy NPC"
		return "Health Text", tabLbl, "Health Text Color", tabKey, "hpText"
	end)
	p.hpHit = hpHit

	local arrowLHit = CreateFrame("Button", nil, p)
	arrowLHit:SetAllPoints(arrowL)
	arrowLHit:SetFrameLevel(hb:GetFrameLevel() + 8)
	local arrowRHit = CreateFrame("Button", nil, p)
	arrowRHit:SetAllPoints(arrowR)
	arrowRHit:SetFrameLevel(hb:GetFrameLevel() + 8)
	local function TargetArrowMeta()
		return "Target Indicator", "Target & Focus", "Target Border Color", "target", "targetBorder"
	end
	WirePreviewZone(arrowLHit, TargetArrowMeta)
	WirePreviewZone(arrowRHit, TargetArrowMeta)
	p.arrowLHit = arrowLHit
	p.arrowRHit = arrowRHit

	local castHit = CreateFrame("Button", nil, cb)
	castHit:SetAllPoints(cb)
	castHit:SetFrameLevel(cb:GetFrameLevel() + 6)
	WirePreviewZone(castHit, function()
		local isUnint = (ui.previewMode == "exec")
		local cKey = isUnint and "castUninterruptible" or "castInterruptible"
		local cLbl = isUnint and "Uninterruptible Cast Color" or "Interruptible Cast Color"
		return "Cast Bar", "Cast Bar", cLbl, "cast", cKey
	end)
	p.castHit = castHit

	ui.preview = p
	ui.previewButtons = modeBtns
end

function ns.UpdatePlaterPreview()
	local p = ui.preview
	local db = ns.db
	if not (p and db) then return end

	local m = PREVIEW_MODES[1]
	for i = 1, #PREVIEW_MODES do
		if PREVIEW_MODES[i].key == ui.previewMode then m = PREVIEW_MODES[i]; break end
	end
	for i = 1, #ui.previewButtons do
		local b = ui.previewButtons[i]
		local on = (b.modeKey == m.key)
		if on then
			b.bg:SetColorTexture(0.83, 0.66, 0.31, 0.30)
			b.fs:SetTextColor(1.0, 0.86, 0.35)
		else
			b.bg:SetColorTexture(1, 1, 1, 0.06)
			b.fs:SetTextColor(0.78, 0.78, 0.80)
		end
	end

	local w = m.isFriend and (db.friendlyPlayer.width or 136) or (m.isPlayer and (db.enemyPlayer.width or 152) or (db.enemyNpc.width or 148))
	local h = m.isFriend and (db.friendlyPlayer.height or 11) or (m.isPlayer and (db.enemyPlayer.height or 15) or (db.enemyNpc.height or 14))
	if m.isTarget then h = h + ns.Clamp(db.targetHeightBoost or 0, 0, 10) end
	w = ns.Clamp(w, 80, 260)
	h = ns.Clamp(h, 6, 22)
	p:SetSize(w, h)
	p:SetScale(m.isTarget and ns.Clamp(db.targetScale or 1.12, 1.0, 1.14) or 1.0)
	p:SetAlpha(m.isTarget and 1.0 or ns.Clamp(db.nonTargetAlpha or 0.74, 0.35, 1.0))

	local nameOnly = m.isFriend and (db.friendlyPlayer.mode ~= "bar")
	p.healthBar:SetShown(not nameOnly)
	p.healthBg:SetShown(not nameOnly)
	p.border:SetShown(not nameOnly)
	p.barHit:SetShown(not nameOnly)

	local pal = db.colors
	local bPad = (db.borderStyle == "2px") and 2 or 1
	p.border:ClearAllPoints()
	p.border:SetPoint("TOPLEFT", -bPad, bPad)
	p.border:SetPoint("BOTTOMRIGHT", bPad, -bPad)
	local brdCol = pal.barBorder or ((db.borderStyle == "brass") and { 0.76, 0.58, 0.22 } or { 0.03, 0.03, 0.04 })
	p.border:SetColorTexture(brdCol[1], brdCol[2], brdCol[3], 0.96)

	local bgc = pal.barBg or { 0.06, 0.06, 0.08 }
	p.healthBg:SetColorTexture(bgc[1], bgc[2], bgc[3], ns.Clamp(db.barBgAlpha or 0.88, 0.15, 1.0))
	p.healthBar:SetStatusBarTexture(ns.GetBarTexture(db.barTexture))
	p.healthBar:SetValue(m.hp)

	local threatBorderCol = nil
	local col = pal.hostile
	if m.key == "tank" then
		if db.threatEnabled and db.threatMode == "border" then
			threatBorderCol = pal.tankAggro
		elseif db.threatEnabled then
			col = pal.tankAggro
		end
	elseif m.key == "offtank" then
		if db.threatEnabled and db.threatMode == "border" then
			threatBorderCol = pal.tankOffTank
		elseif db.threatEnabled then
			col = pal.tankOffTank
		end
	elseif m.key == "eplayer" then
		col = db.enemyPlayer.classColorBar and { 1.0, 0.96, 0.41 } or pal.hostile
	elseif m.isFriend then
		col = db.friendlyPlayer.classColorBar and { 0.96, 0.55, 0.73 } or pal.friendly
	end
	p.healthBar:SetStatusBarColor(col[1], col[2], col[3])

	local ind = db.targetIndicator or "both"
	local wantBorder = (not nameOnly) and m.isTarget and (ind == "both" or ind == "border")
	if wantBorder then
		local tc = pal.targetBorder
		p.hiBorder:SetColorTexture(tc[1], tc[2], tc[3], 0.96)
		p.hiBorder:Show()
	elseif (not nameOnly) and m.isFocus and db.focusHighlight then
		local fc = pal.focusBorder
		p.hiBorder:SetColorTexture(fc[1], fc[2], fc[3], 0.95)
		p.hiBorder:Show()
	elseif (not nameOnly) and threatBorderCol then
		p.hiBorder:SetColorTexture(threatBorderCol[1], threatBorderCol[2], threatBorderCol[3], 0.95)
		p.hiBorder:Show()
	else
		p.hiBorder:Hide()
	end
	p.hoverGlow:SetShown((not nameOnly) and m.isTarget and ind == "glow")

	local showArr = (not nameOnly) and m.isTarget and (ind == "both" or ind == "arrows")
	local arrSz = ns.Clamp(h + 2, 12, 20)
	p.arrowL:SetSize(arrSz, arrSz)
	p.arrowR:SetSize(arrSz, arrSz)
	p.arrowL:SetShown(showArr)
	p.arrowR:SetShown(showArr)
	p.arrowLHit:SetShown(showArr)
	p.arrowRHit:SetShown(showArr)

	local nameSz = m.isFriend and (db.friendlyPlayer.nameSize or 11) or (m.isPlayer and (db.enemyPlayer.nameSize or 11) or (db.enemyNpc.nameSize or 11))
	local hpSz = m.isPlayer and (db.enemyPlayer.healthTextSize or 10) or (db.enemyNpc.healthTextSize or 10)
	ns.ApplyFont(p.nameText, db.font, nameSz, db.fontOutline, db.fontShadow)
	ns.ApplyFont(p.guildText, db.font, math.max(8, nameSz - 2), db.fontOutline, db.fontShadow)
	ns.ApplyFont(p.levelText, db.font, db.enemyNpc.levelSize or 10, db.fontOutline, db.fontShadow)
	ns.ApplyFont(p.hpText, db.font, hpSz, db.fontOutline, db.fontShadow)

	local gCol = pal.guildText or { 0.76, 0.78, 0.84 }
	p.guildText:SetTextColor(gCol[1], gCol[2], gCol[3])
	local hpCol = pal.hpText or { 1.0, 1.0, 1.0 }
	p.hpText:SetTextColor(hpCol[1], hpCol[2], hpCol[3])

	local showGuild = m.guild and ((m.isFriend and db.friendlyPlayer.showGuild) or ((not m.isFriend) and m.isPlayer and db.enemyPlayer.showGuild))
	p.guildText:SetText(showGuild and m.guild or "")
	p.guildText:SetShown(showGuild == true)

	p.nameText:ClearAllPoints()
	p.guildText:ClearAllPoints()
	local npos = db.enemyNpc.namePos or "top"
	local nCol = pal.nameText or { 0.98, 0.96, 0.90 }
	if nameOnly then
		p.nameText:SetPoint("CENTER", p, "CENTER", 0, 0)
		local fnCol = db.friendlyPlayer.classColorName and { 0.96, 0.55, 0.73 } or pal.friendly
		p.nameText:SetTextColor(fnCol[1], fnCol[2], fnCol[3])
		p.guildText:SetPoint("TOP", p.nameText, "BOTTOM", 0, -1)
	else
		if npos == "inside_left" then
			p.nameText:SetPoint("LEFT", p, "LEFT", 4, 0)
			p.guildText:SetPoint("TOP", p, "BOTTOM", 0, -2)
		elseif npos == "inside_center" then
			p.nameText:SetPoint("CENTER", p, "CENTER", 0, 0)
			p.guildText:SetPoint("TOP", p, "BOTTOM", 0, -2)
		elseif npos == "bottom" then
			p.nameText:SetPoint("TOP", p, "BOTTOM", 0, -2)
			p.guildText:SetPoint("TOP", p.nameText, "BOTTOM", 0, -1)
		else
			if showGuild then
				p.guildText:SetPoint("BOTTOM", p, "TOP", 0, 2)
				p.nameText:SetPoint("BOTTOM", p.guildText, "TOP", 0, 1)
			else
				p.nameText:SetPoint("BOTTOM", p, "TOP", 0, 3)
				p.guildText:SetPoint("TOP", p.nameText, "BOTTOM", 0, -1)
			end
		end
		if m.key == "eplayer" and db.enemyPlayer.classColorName then
			p.nameText:SetTextColor(1.0, 0.96, 0.41)
		elseif m.isFriend and db.friendlyPlayer.classColorName then
			p.nameText:SetTextColor(0.96, 0.55, 0.73)
		else
			p.nameText:SetTextColor(nCol[1], nCol[2], nCol[3])
		end
	end
	p.nameText:SetText(m.name)

	if not nameOnly and db.enemyNpc.showLevel and (db.enemyNpc.namePos ~= "inside_left") then
		p.levelText:SetText(m.lvl)
		p.levelText:SetTextColor(m.lvl == "??" and 0.95 or 0.96, m.lvl == "??" and 0.25 or 0.84, m.lvl == "??" and 0.22 or 0.36)
		p.levelText:Show()
	else
		p.levelText:Hide()
	end

	p.hpText:ClearAllPoints()
	local hpPos = db.enemyNpc.healthTextPos or "right"
	if hpPos == "center" then p.hpText:SetPoint("CENTER", p, "CENTER", 0, 0)
	elseif hpPos == "left" then p.hpText:SetPoint("LEFT", p, "LEFT", 3, 0)
	else p.hpText:SetPoint("RIGHT", p, "RIGHT", -3, 0) end

	local mode = m.isPlayer and (db.enemyPlayer.healthTextMode or "percent") or (db.enemyNpc.healthTextMode or "percent")
	if nameOnly or mode == "off" then p.hpText:SetText("")
	elseif mode == "percent" then p.hpText:SetFormattedText("%.0f%%", m.hp * 100)
	elseif mode == "short" then p.hpText:SetFormattedText("%.1fk", m.hp * 14.2)
	elseif mode == "both" then p.hpText:SetFormattedText("%.1fk  %.0f%%", m.hp * 14.2, m.hp * 100)
	else p.hpText:SetFormattedText("-%.1fk", (1 - m.hp) * 14.2) end
	p.hpHit:SetShown((not nameOnly) and mode ~= "off")

	local ec = pal.executeGlow
	p.execGlow:SetVertexColor(ec[1], ec[2], ec[3], 1)
	local inExec = db.executeEnabled and (not m.isFriend) and (m.hp * 100 <= (db.executePercent or 20))
	p.execGlow:SetAlpha(inExec and 0.55 or 0)
	local tickX = math.floor(w * (ns.Clamp(db.executePercent or 20, 5, 50) / 100.0) + 0.5)
	p.execTick:ClearAllPoints()
	p.execTick:SetPoint("TOPLEFT", p.healthBar, "TOPLEFT", tickX, 0)
	p.execTick:SetPoint("BOTTOMLEFT", p.healthBar, "BOTTOMLEFT", tickX, 0)
	p.execTick:SetShown((not nameOnly) and db.executeEnabled and (not m.isFriend) and (db.executeTick ~= false))

	p.crest:ClearAllPoints()
	if showArr then p.crest:SetPoint("RIGHT", p.arrowL, "LEFT", -1, 0)
	else p.crest:SetPoint("RIGHT", p, "LEFT", -2, 0) end
	if not nameOnly and db.enemyNpc.showClassification and m.crest and ns.MEDIA[m.crest] then
		p.crest:SetTexture(ns.MEDIA[m.crest])
		p.crest:Show()
	else
		p.crest:Hide()
	end

	p.quest:ClearAllPoints()
	if showArr then p.quest:SetPoint("LEFT", p.arrowR, "RIGHT", 1, 0)
	else p.quest:SetPoint("LEFT", p, "RIGHT", 2, 0) end
	p.quest:SetShown((not nameOnly) and db.enemyNpc.showQuestIcon and m.quest == true)

	local showCast = (not nameOnly) and db.castEnabled and m.cast and (not (db.castTargetOnly and not m.isTarget))
	local auraAnchor = db.auraAnchor or "top_center"
	if ui.previewAnchor then
		local stage = ui.previewAnchor:GetParent()
		ui.previewAnchor:ClearAllPoints()
		ui.previewAnchor:SetPoint("CENTER", stage, "CENTER", 0, (auraAnchor == "bottom") and 14 or 3)
	end

	local cb = p.castBar
	local castH = ns.Clamp(db.castHeight or 11, 6, 14)
	local castYOff = ns.Clamp(db.castOffsetY or -2, -8, 4)
	if showCast then
		local isz = castH + 4
		local side = db.castIconSide or "left"
		local wDelta = ns.Clamp(db.castWidthDelta or 0, -30, 60)
		local halfDelta = math.floor(wDelta * 0.5)
		local lPad = (side == "left") and (isz + 2) or 0
		local rPad = (side == "right") and -(isz + 2) or 0
		cb:ClearAllPoints()
		cb:SetPoint("TOPLEFT", p.healthBar, "BOTTOMLEFT", lPad - halfDelta, castYOff)
		cb:SetPoint("TOPRIGHT", p.healthBar, "BOTTOMRIGHT", rPad + halfDelta, castYOff)
		cb:SetHeight(castH)
		cb:SetStatusBarTexture(ns.GetBarTexture(db.castBarTexture or db.barTexture))
		local cCol = m.unint and pal.castUninterruptible or pal.castInterruptible
		cb:SetStatusBarColor(cCol[1], cCol[2], cCol[3])
		local cbg = pal.castBg or { 0.08, 0.08, 0.10 }
		cb.bg:SetColorTexture(cbg[1], cbg[2], cbg[3], 0.88)
		cb.border:SetColorTexture(brdCol[1], brdCol[2], brdCol[3], 0.96)
		if cb.iconBg then
			cb.iconBg:SetColorTexture(brdCol[1], brdCol[2], brdCol[3], 0.96)
		end
		local impCol = pal.castImportant or { 1.0, 0.88, 0.26 }
		cb.impBorder:SetColorTexture(impCol[1], impCol[2], impCol[3], 0.95)
		cb.impBorder:SetShown(db.castImportantGlow and m.imp == true)
		cb.iconBox:ClearAllPoints()
		cb.iconBox:SetSize(isz, isz)
		if side == "left" then cb.iconBox:SetPoint("RIGHT", cb, "LEFT", -2, 0); cb.iconBox:Show()
		elseif side == "right" then cb.iconBox:SetPoint("LEFT", cb, "RIGHT", 2, 0); cb.iconBox:Show()
		else cb.iconBox:Hide() end
		cb.shield:SetSize(isz + 4, isz + 4)
		cb.shield:SetAlpha(m.unint and 1 or 0)
		ns.ApplyFont(cb.spellText, db.font, db.castFontSize or 9, db.fontOutline, db.fontShadow)
		ns.ApplyFont(cb.timeText, db.font, db.castFontSize or 9, db.fontOutline, db.fontShadow)
		local ctCol = pal.castText or { 1.0, 1.0, 1.0 }
		cb.spellText:SetTextColor(ctCol[1], ctCol[2], ctCol[3])
		cb.timeText:SetTextColor(ctCol[1], ctCol[2], ctCol[3])
		cb.spellText:SetText(m.cast)
		local tm = db.castTimerMode or "remaining"
		if tm == "off" then cb.timeText:SetText("")
		elseif tm == "both" then cb.timeText:SetText("1.4 / 2.5")
		elseif tm == "elapsed" then cb.timeText:SetText("1.1")
		else cb.timeText:SetText("1.4") end
		cb:Show()
	else
		cb:Hide()
	end

	local showAuras = db.aurasEnabled and not m.isFriend
	local aw = ns.Clamp(db.auraWidth or 22, 12, 22)
	local ahMax = (auraAnchor == "bottom" and showCast) and 13 or 16
	local ah = ns.Clamp(db.auraHeight or 18, 12, ahMax)
	local agap = ns.Clamp(db.auraSpacing or 3, 1, 6)
	local count = math.min(#p.auras, db.auraMaxDebuffs or 6)
	local totalW = count * aw + math.max(0, count - 1) * agap
	local ax
	if auraAnchor == "top_left" then
		ax = -w * 0.5
	elseif auraAnchor == "top_right" then
		ax = w * 0.5 - totalW
	else
		ax = -totalW * 0.5
	end
	local auraTopAnchor = (nameOnly or (db.enemyNpc.namePos or "top") == "top") and p.nameText or p
	local bottomYOff = showCast and (castYOff - castH - 3) or -4
	local ccCol = pal.auraCC or { 0.96, 0.78, 0.24 }
	local bfCol = pal.auraBuff or { 0.36, 0.78, 1.00 }
	local dbCol = pal.auraDebuff or { 0.05, 0.05, 0.06 }
	for i = 1, #p.auras do
		local af = p.auras[i]
		if showAuras and i <= count then
			local mult = (af.isCC and db.auraShowCC) and ns.Clamp(db.auraCCScale or 1.15, 1.0, (auraAnchor == "bottom" and showCast) and 1.05 or 1.15) or 1.0
			local iw = math.floor(aw * mult + 0.5)
			local ih = math.floor(ah * mult + 0.5)
			af:SetSize(iw, ih)
			af:ClearAllPoints()
			if auraAnchor == "bottom" then
				af:SetPoint("TOPLEFT", p, "BOTTOM", ax, bottomYOff)
			else
				af:SetPoint("BOTTOMLEFT", auraTopAnchor, "TOP", ax, 3)
			end
			ax = ax + iw + agap
			local bc = (af.kind == "cc") and ccCol or ((af.kind == "buff") and bfCol or dbCol)
			af.border:SetColorTexture(bc[1], bc[2], bc[3], 1)
			ns.ApplyFont(af.timer, db.font, ns.Clamp(db.auraTimerSize or 10, 7, 14), db.fontOutline, true)
			af.timer:SetShown(db.auraShowTimers ~= false)
			af:Show()
		else
			af:Hide()
		end
	end
end

---------------------------------------------------------------------------
-- 2-Tier Top Tab Bar (daves_sack/Market.lua Exact Style)
---------------------------------------------------------------------------
local function EnsureSubBtn(idx)
	local b = ui.subBtns[idx]
	if b then return b end
	b = CreateFrame("Button", nil, ui.subBar)
	b:SetHeight(20)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	b.bg = bg
	local edge = b:CreateTexture(nil, "ARTWORK")
	edge:SetHeight(1)
	edge:SetPoint("BOTTOMLEFT")
	edge:SetPoint("BOTTOMRIGHT")
	b.edge = edge
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	fs:SetPoint("CENTER", 0, 0)
	b.fs = fs
	ui.subBtns[idx] = b
	return b
end

local function SelectSubTab(primaryIdx, subKey)
	CloseOpenDropdowns()
	local group = PRIMARY_TABS[primaryIdx] or PRIMARY_TABS[1]
	ui.activePrimary = primaryIdx
	local targetKey = subKey or ui.activeSubByPrimary[primaryIdx] or group.subs[1].key
	ui.activeSubByPrimary[primaryIdx] = targetKey
	ui.activeTab = targetKey

	-- Refresh primary tab bar
	for i = 1, #ui.primaryBtns do
		local b = ui.primaryBtns[i]
		local on = (i == primaryIdx)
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

	-- Refresh sub-tab pill strip
	local subs = group.subs
	local sx = 0
	for i = 1, #subs do
		local spec = subs[i]
		local b = EnsureSubBtn(i)
		b.fs:SetText(spec.label)
		local bw = math.max(76, math.floor((b.fs:GetStringWidth() or 60) + 20 + 0.5))
		b:SetWidth(bw)
		b:ClearAllPoints()
		b:SetPoint("LEFT", ui.subBar, "LEFT", sx, 0)
		local on = (spec.key == targetKey)
		if on then
			b.bg:SetColorTexture(0.83, 0.66, 0.31, 0.28)
			b.edge:SetColorTexture(0.85, 0.68, 0.25, 0.88)
			b.fs:SetTextColor(1.0, 0.86, 0.35)
		else
			b.bg:SetColorTexture(1, 1, 1, 0.06)
			b.edge:SetColorTexture(1, 1, 1, 0.08)
			b.fs:SetTextColor(0.78, 0.78, 0.80)
		end
		b:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			SelectSubTab(primaryIdx, spec.key)
		end)
		b:Show()
		sx = sx + bw + 5
	end
	for i = #subs + 1, #ui.subBtns do
		ui.subBtns[i]:Hide()
	end

	-- Show selected scroll panel and reset scroll to top
	for k, panel in pairs(ui.panels) do
		local show = (k == targetKey)
		panel:SetShown(show)
		if show and panel.SetVerticalScroll then
			panel:SetVerticalScroll(0)
		end
	end
end

function ns.SelectOptionsTab(subKey)
	for pIdx = 1, #PRIMARY_TABS do
		local subs = PRIMARY_TABS[pIdx].subs
		for sIdx = 1, #subs do
			if subs[sIdx].key == subKey then
				SelectSubTab(pIdx, subKey)
				return true
			end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Window Construction (Plain Top-Level Frame + Child DialogBorderTranslucentTemplate)
---------------------------------------------------------------------------
local function CreateOptionsWindow()
	-- Plain Frame on HIGH strata (matching daves_sack/Market.lua) so ColorPickerFrame
	-- (DIALOG) and WowStyle1DropdownTemplate menus ALWAYS open strictly in front!
	local f = CreateFrame("Frame", "DavesPlaterOptions", UIParent)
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
	f:Hide()

	-- Child border frame (exact daves_sack / daves_map HUD Edit Mode chrome)
	local border = CreateFrame("Frame", nil, f, "DialogBorderTranslucentTemplate")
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
	f:SetScale(ns.Clamp(ns.db.windowScale or 1.0, 0.50, 1.50))
	ns.ApplyDialogChrome(bg, scrim, ns.db.backgroundStyle, ns.db.backgroundAlpha)

	-- Centered title + shield icon (exact daves_sack/Market.lua header)
	local title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOP", f, "TOP", 10, -14)
	title:SetText("Dave's Plater")

	local titleIcon = f:CreateTexture(nil, "ARTWORK")
	titleIcon:SetSize(18, 18)
	titleIcon:SetPoint("RIGHT", title, "LEFT", -6, 0)
	titleIcon:SetTexture("Interface\\Icons\\INV_Shield_06")
	titleIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local metaBadge = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	metaBadge:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 2, -18)
	metaBadge:SetWidth(240)
	metaBadge:SetJustifyH("LEFT")
	metaBadge:SetWordWrap(false)
	ui.metaBadge = metaBadge

	local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButtonNoScripts")
	closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
	closeBtn:SetFrameLevel(f:GetFrameLevel() + 5)
	closeBtn:SetScript("OnClick", function() f:Hide() end)

	-- Row 1: 5 Primary Top Tabs across full width (y = -40, h = 24)
	local tabGap = 3
	local tabW = math.floor((INNER_W - (#PRIMARY_TABS - 1) * tabGap) / #PRIMARY_TABS)
	for i = 1, #PRIMARY_TABS do
		local spec = PRIMARY_TABS[i]
		local b = CreateFrame("Button", nil, f)
		b:SetSize(tabW, 24)
		b:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (i - 1) * (tabW + tabGap), -40)
		local bBg = b:CreateTexture(nil, "BACKGROUND")
		bBg:SetAllPoints()
		b.bg = bBg
		local edge = b:CreateTexture(nil, "ARTWORK")
		edge:SetHeight(2)
		edge:SetPoint("BOTTOMLEFT")
		edge:SetPoint("BOTTOMRIGHT")
		b.edge = edge
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.08)
		local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 1)
		fs:SetText(spec.label)
		b.fs = fs
		b:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			SelectSubTab(i)
		end)
		ui.primaryBtns[i] = b
	end

	-- Row 2: Sub-Tab Pill Bar (y = -68, h = 20)
	local subBar = CreateFrame("Frame", nil, f)
	subBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -68)
	subBar:SetSize(INNER_W, 20)
	ui.subBar = subBar

	-- Compact Live Nameplate Preview Stage (y = -94, h = 104)
	BuildPreviewStage(f)

	-- Scrollable Content Panels (y = -216 to bottom = 16 -> consistent 328px viewport)
	for pIdx = 1, #PRIMARY_TABS do
		local subs = PRIMARY_TABS[pIdx].subs
		for sIdx = 1, #subs do
			local sub = subs[sIdx]
			local holder = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
			holder:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -216)
			holder:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 16)
			holder:SetWidth(SCROLL_W)
			holder:HookScript("OnVerticalScroll", CloseOpenDropdowns)
			if holder.ScrollBar then
				if holder.ScrollBar.SetHideIfUnscrollable then
					holder.ScrollBar:SetHideIfUnscrollable(true)
				end
				holder.ScrollBar:ClearAllPoints()
				holder.ScrollBar:SetPoint("TOPLEFT", holder, "TOPRIGHT", 6, 0)
				holder.ScrollBar:SetPoint("BOTTOMLEFT", holder, "BOTTOMRIGHT", 6, 0)
			end
			holder:Hide()

			local content = CreateFrame("Frame", nil, holder)
			content:SetWidth(SCROLL_W)
			content:SetHeight(328)
			holder:SetScrollChild(content)
			holder.content = content
			ui.panels[sub.key] = holder

			local builder = ui.tabBuilders[sub.key]
			if builder then
				local usedH = builder(content)
				if type(usedH) == "number" then
					content:SetHeight(math.max(324, usedH))
				end
			end
		end
	end

	SelectSubTab(1, "general")
	f:SetScript("OnShow", function() ns.RefreshOptionsWindow() end)
	f:SetScript("OnHide", CloseOpenDropdowns)

	tinsert(UISpecialFrames, "DavesPlaterOptions")
	ui.frame = f
	return f
end

function ns.RefreshOptionsWindow()
	if not ui.frame then return end
	ns.ApplyOptionsChrome()
	if ui.metaBadge then
		ui.metaBadge:SetText("v" .. ns.VERSION .. " - " .. ns.GetActiveProfileName())
	end
	for i = 1, #ui.controls do
		ui.controls[i]()
	end
	ns.UpdatePlaterPreview()
end

function ns.ToggleOptionsWindow()
	local f = ui.frame or CreateOptionsWindow()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
		if f.Raise then f:Raise() end
	end
end

---------------------------------------------------------------------------
-- Synced Blizzard Settings Panel (With Direct Launch Button to /dplater!)
---------------------------------------------------------------------------
function ns.SyncAllBlizzardSettings()
	ns.NotifyPlaterSetting("enabled")
	ns.NotifyPlaterSetting("threatEnabled")
	ns.NotifyPlaterSetting("castEnabled")
	ns.NotifyPlaterSetting("aurasEnabled")
end

function ns.OpenBlizzardOptions()
	if InCombatLockdown() then
		ns.Print("Cannot open Blizzard Settings during combat; use /dplater for the live window.")
		return
	end
	if Settings and Settings.OpenToCategory and ui.settingsCategory then
		Settings.OpenToCategory(ui.settingsCategory:GetID())
	end
end

function ns.InitOptions()
	if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
	local category = Settings.RegisterVerticalLayoutCategory(ns.TITLE)
	ui.settingsCategory = category

	-- IMPORTANT (Forever taint rule): keep addSearchTags = false and register via Settings.RegisterInitializer
	-- so initializer.searchTags is never written outside SettingsInbound's secure AttributeDelegate
	-- (otherwise searching in Esc > Options taints Blizzard's search-result controls and breaks Edit Mode).
	if Settings.RegisterInitializer and CreateSettingsButtonInitializer then
		Settings.RegisterInitializer(category, CreateSettingsButtonInitializer(
			"Full Plater Configuration",
			"Open /dplater",
			function() ns.ToggleOptionsWindow() end,
			"Open the Dave's Plater configuration window with top tabs, live nameplate preview, Enemy/Friendly layouts, Auras, Cast Bar, Custom NPC/Spell Colors, Fonts, Profiles, and CVars.",
			false
		))
	end

	local function AddBool(key, name, tip, afterFn)
		local s = Settings.RegisterProxySetting(category, ADDON .. "_" .. key,
			Settings.VarType.Boolean, name, ns.DEFAULTS[key],
			function() return ns.db and ns.db[key] == true end,
			function(v)
				if not ns.db then return end
				ns.db[key] = (v == true)
			end)
		Settings.CreateCheckbox(category, s, tip)
		s:SetValueChangedCallback(function()
			if ui.syncingSettings then return end
			if afterFn then afterFn() end
			ns.OnPlaterOptionChanged()
			if ui.frame and ui.frame:IsShown() then ns.RefreshOptionsWindow() end
		end)
	end

	AddBool("enabled", "Enable Dave's Plater", "Replace Blizzard nameplates with Dave's Plater.", function() ns.RefreshAllPlates() end)
	AddBool("threatEnabled", "Threat coloring in combat", "Color enemy nameplates by tank or DPS threat status.")
	AddBool("castEnabled", "Show nameplate cast bar", "Display attached spell cast bar with interruptible shield.")
	AddBool("aurasEnabled", "Show nameplate auras", "Display CC, stealable/important buffs, and your debuffs above nameplates.")

	Settings.RegisterAddOnCategory(category)
end
