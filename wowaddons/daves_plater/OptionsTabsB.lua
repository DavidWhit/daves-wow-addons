-- daves_plater / OptionsTabsB.lua
-- Clean 2-column Plater-parity option panels (Combat > Cast Bar, Auras & Colors,
-- Fonts & Bars [Textures & Chrome / Font Gallery], and Profiles & CVars).

local _, ns = ...

local L = ns.OPT_LAYOUT
local C1, C2, CW, FW = L.COL1_X, L.COL2_X, L.COL_W, L.FULL_W

local listState = {
	auraRows = {},
	customNpcRows = {},
	customCastRows = {},
	profileRows = {},
	fontButtons = {},
	hpBarButtons = {},
	castBarButtons = {},
	auraMode = "blacklist",
	auraPage = 1,
	npcPage = 1,
	castPage = 1,
	profPage = 1,
}

local function CreatePager(parent, anchorRightOf, xOff, yOff, onDelta)
	local prevBtn = ns.CreatePillButton(parent, "<", 24, 19, function() onDelta(-1) end)
	prevBtn:SetPoint("LEFT", anchorRightOf, "RIGHT", xOff or 10, yOff or 0)
	local pageFS = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	pageFS:SetPoint("LEFT", prevBtn, "RIGHT", 6, 0)
	pageFS:SetTextColor(0.88, 0.82, 0.66)
	local nextBtn = ns.CreatePillButton(parent, ">", 24, 19, function() onDelta(1) end)
	nextBtn:SetPoint("LEFT", pageFS, "RIGHT", 6, 0)
	return prevBtn, pageFS, nextBtn
end

---------------------------------------------------------------------------
-- 7. Combat > Cast Bar
---------------------------------------------------------------------------
ns.RegisterOptionsTab("cast", function(p)
	local yL = ns.OptHeader(p, "Cast Bar Behaviour", C1, -6, CW)
	yL = ns.OptCheckbox(p, "Show attached nameplate cast bar", C1, yL,
		function() return ns.db.castEnabled end, function(v) ns.db.castEnabled = v end, "castEnabled", nil, CW)
	yL = ns.OptCheckbox(p, "Show cast spark highlight", C1, yL,
		function() return ns.db.castShowSpark end, function(v) ns.db.castShowSpark = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show spell target name below bar", C1, yL,
		function() return ns.db.castShowTarget end, function(v) ns.db.castShowTarget = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Important cast gold border glow", C1, yL,
		function() return ns.db.castImportantGlow end, function(v) ns.db.castImportantGlow = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show cast bar on current Target only", C1, yL,
		function() return ns.db.castTargetOnly end, function(v) ns.db.castTargetOnly = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Hide friendly unit cast bars", C1, yL,
		function() return ns.db.castHideFriendly end, function(v) ns.db.castHideFriendly = v end, nil, nil, CW)

	yL = ns.OptHeader(p, "Cast Colors (Click to Pick)", C1, yL - 6, CW)
	yL = ns.OptColor(p, "Interruptible Cast", C1, yL, "castInterruptible", CW)
	yL = ns.OptColor(p, "Uninterruptible (Shield)", C1, yL, "castUninterruptible", CW)
	yL = ns.OptColor(p, "Channeled Spell", C1, yL, "castChannel", CW)
	yL = ns.OptColor(p, "Important Cast Border", C1, yL, "castImportant", CW)
	yL = ns.OptColor(p, "Cast Text Color", C1, yL, "castText", CW)
	yL = ns.OptColor(p, "Cast Bar Background", C1, yL, "castBg", CW)

	local yR = ns.OptHeader(p, "Geometry & Text", C2, -6, CW)
	yR = ns.OptDropdown(p, "Spell Icon Side", C2, yR, CW, {
		{ key = "left", label = "Left of Bar" },
		{ key = "right", label = "Right of Bar" },
		{ key = "none", label = "Hidden" },
	}, function() return ns.db.castIconSide end, function(k) ns.db.castIconSide = k end)

	yR = ns.OptDropdown(p, "Cast Timer Format", C2, yR, CW, {
		{ key = "remaining", label = "Remaining (1.4)" },
		{ key = "both", label = "Remaining / Total" },
		{ key = "elapsed", label = "Elapsed (1.1)" },
		{ key = "off", label = "Hidden" },
	}, function() return ns.db.castTimerMode end, function(k) ns.db.castTimerMode = k end)

	yR = ns.OptSlider(p, "Cast Bar Height", C2, yR - 2, CW, 6, 24, 1, "%d px",
		function() return ns.db.castHeight end, function(v) ns.db.castHeight = v end)
	yR = ns.OptSlider(p, "Cast Width Offset", C2, yR, CW, -30, 60, 2, "%+d px",
		function() return ns.db.castWidthDelta end, function(v) ns.db.castWidthDelta = v end)
	yR = ns.OptSlider(p, "Cast Vertical Gap", C2, yR, CW, -16, 6, 1, "%d px",
		function() return ns.db.castOffsetY end, function(v) ns.db.castOffsetY = v end)
	yR = ns.OptSlider(p, "Cast Font Size", C2, yR, CW, 7, 16, 1, "%d pt",
		function() return ns.db.castFontSize end, function(v) ns.db.castFontSize = v end)

	return math.max(math.abs(yL), math.abs(yR)) + 16
end)

---------------------------------------------------------------------------
-- 8. Auras & Colors > Buffs & Debuffs
---------------------------------------------------------------------------
ns.RegisterOptionsTab("auras", function(p)
	local yL = ns.OptHeader(p, "Aura Tracking (Combat-Safe)", C1, -6, CW)
	yL = ns.OptCheckbox(p, "Show nameplate aura icons", C1, yL,
		function() return ns.db.aurasEnabled end, function(v) ns.db.aurasEnabled = v end, "aurasEnabled", nil, CW)
	yL = ns.OptCheckbox(p, "Row 1: Your debuffs on enemies", C1, yL,
		function() return ns.db.auraShowPlayerDebuffs end, function(v) ns.db.auraShowPlayerDebuffs = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Row 1: Crowd Control (enlarged gold)", C1, yL,
		function() return ns.db.auraShowCC end, function(v) ns.db.auraShowCC = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show debuffs on friendly health bars", C1, yL,
		function() return ns.db.auraShowFriendlyDebuffs end, function(v) ns.db.auraShowFriendlyDebuffs = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Row 2: Stealable / Purgeable buffs", C1, yL,
		function() return ns.db.auraShowStealable end, function(v) ns.db.auraShowStealable = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Row 2: Important enemy buffs", C1, yL,
		function() return ns.db.auraShowImportantBuffs end, function(v) ns.db.auraShowImportantBuffs = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show countdown timers on icons", C1, yL,
		function() return ns.db.auraShowTimers end, function(v) ns.db.auraShowTimers = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Color borders by dispel type", C1, yL,
		function() return ns.db.auraDispelBorder end, function(v) ns.db.auraDispelBorder = v end, nil, nil, CW)

	yL = ns.OptHeader(p, "Aura Border Colors (Click to Pick)", C1, yL - 6, CW)
	yL = ns.OptColor(p, "Crowd Control Border", C1, yL, "auraCC", CW)
	yL = ns.OptColor(p, "Enemy Buff Border", C1, yL, "auraBuff", CW)
	yL = ns.OptColor(p, "Debuff Base Border", C1, yL, "auraDebuff", CW)

	local yR = ns.OptHeader(p, "Layout & Icon Sizing", C2, -6, CW)
	yR = ns.OptDropdown(p, "Aura Anchor", C2, yR, CW, {
		{ key = "top_left", label = "Top Left" },
		{ key = "top_center", label = "Top Center" },
		{ key = "top_right", label = "Top Right" },
		{ key = "bottom", label = "Bottom" },
	}, function() return ns.db.auraAnchor end, function(k) ns.db.auraAnchor = k end)

	yR = ns.OptDropdown(p, "Growth Direction", C2, yR, CW, {
		{ key = "center", label = "Centered" },
		{ key = "right", label = "Left -> Right" },
		{ key = "left", label = "Right -> Left" },
	}, function() return ns.db.auraGrowth end, function(k) ns.db.auraGrowth = k end)

	local halfW = 142
	ns.OptSlider(p, "Icon Width", C2, yR, halfW, 12, 38, 1, "%d px",
		function() return ns.db.auraWidth end, function(v) ns.db.auraWidth = v end)
	ns.OptSlider(p, "Icon Height", C2 + 154, yR, halfW, 12, 38, 1, "%d px",
		function() return ns.db.auraHeight end, function(v) ns.db.auraHeight = v end)
	yR = yR - 40

	ns.OptSlider(p, "Max Debuffs", C2, yR, halfW, 0, 12, 1, "%d",
		function() return ns.db.auraMaxDebuffs end, function(v) ns.db.auraMaxDebuffs = v end)
	ns.OptSlider(p, "Max Buffs", C2 + 154, yR, halfW, 0, 10, 1, "%d",
		function() return ns.db.auraMaxBuffs end, function(v) ns.db.auraMaxBuffs = v end)
	yR = yR - 40

	ns.OptSlider(p, "Spacing", C2, yR, halfW, 1, 10, 1, "%d px",
		function() return ns.db.auraSpacing end, function(v) ns.db.auraSpacing = v end)
	ns.OptSlider(p, "CC Scale", C2 + 154, yR, halfW, 1.0, 1.50, 0.05, "%.2fx",
		function() return ns.db.auraCCScale end, function(v) ns.db.auraCCScale = v end)
	yR = yR - 40

	ns.OptSlider(p, "Timer Size", C2, yR, halfW, 7, 16, 1, "%d pt",
		function() return ns.db.auraTimerSize end, function(v) ns.db.auraTimerSize = v end)
	ns.OptSlider(p, "Stack Size", C2 + 154, yR, halfW, 7, 16, 1, "%d pt",
		function() return ns.db.auraStackSize end, function(v) ns.db.auraStackSize = v end)
	yR = yR - 40

	-- Interactive Aura Blacklist / Whitelist Manager
	local y = math.min(yL, yR) - 8
	y = ns.OptHeader(p, "Spell Blacklist & Whitelist (Spell ID or Exact Name)", C1, y, FW)
	local blBtn, wlBtn, auraPageFS
	local listHolder = CreateFrame("Frame", nil, p)
	listHolder:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y - 54)
	listHolder:SetSize(FW, 124)

	local function RefreshAuraList()
		local tbl = (listState.auraMode == "whitelist") and ns.db.auraWhitelist or ns.db.auraBlacklist
		blBtn:SetActive(listState.auraMode == "blacklist")
		wlBtn:SetActive(listState.auraMode == "whitelist")
		local keys = {}
		if type(tbl) == "table" then
			for k in pairs(tbl) do keys[#keys + 1] = k end
		end
		table.sort(keys)
		local perPage = 5
		local totalPages = math.max(1, math.ceil(#keys / perPage))
		listState.auraPage = ns.Clamp(listState.auraPage, 1, totalPages)
		local offset = (listState.auraPage - 1) * perPage
		if auraPageFS then
			auraPageFS:SetFormattedText("%d/%d (%d)", listState.auraPage, totalPages, #keys)
		end
		for i = 1, perPage do
			local row = listState.auraRows[i]
			local k = keys[offset + i]
			if k then
				row.lbl:SetText(k)
				row.entryKey = k
				row:Show()
			else
				row:Hide()
			end
		end
	end

	blBtn = ns.CreatePillButton(p, "Blacklist (Hide)", 130, 21, function()
		listState.auraMode = "blacklist"
		listState.auraPage = 1
		RefreshAuraList()
	end)
	blBtn:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y)

	wlBtn = ns.CreatePillButton(p, "Whitelist (Extra)", 130, 21, function()
		listState.auraMode = "whitelist"
		listState.auraPage = 1
		RefreshAuraList()
	end)
	wlBtn:SetPoint("LEFT", blBtn, "RIGHT", 6, 0)

	local eb = ns.OptEditBox(p, 230, 22, C1 + 6, y - 27)
	local addBtn = ns.CreatePillButton(p, "Add Spell", 86, 21, function()
		local txt = (eb:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
		if txt == "" then return end
		local tbl = (listState.auraMode == "whitelist") and ns.db.auraWhitelist or ns.db.auraBlacklist
		tbl[txt] = true
		eb:SetText("")
		eb:ClearFocus()
		ns.OnPlaterOptionChanged()
		RefreshAuraList()
	end)
	addBtn:SetPoint("LEFT", eb, "RIGHT", 10, 0)
	local _, pfs = CreatePager(p, addBtn, 14, 0, function(delta)
		listState.auraPage = listState.auraPage + delta
		RefreshAuraList()
	end)
	auraPageFS = pfs

	for i = 1, 5 do
		local row = CreateFrame("Frame", nil, listHolder)
		row:SetSize(FW, 22)
		row:SetPoint("TOPLEFT", listHolder, "TOPLEFT", 0, -(i - 1) * 24)
		local rbg = row:CreateTexture(nil, "BACKGROUND")
		rbg:SetAllPoints()
		rbg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.045 or 0.025)
		local del = ns.CreatePillButton(row, "Remove", 68, 18, function()
			local tbl = (listState.auraMode == "whitelist") and ns.db.auraWhitelist or ns.db.auraBlacklist
			if row.entryKey then tbl[row.entryKey] = nil end
			ns.OnPlaterOptionChanged()
			RefreshAuraList()
		end)
		del:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		local lbl = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		lbl:SetPoint("LEFT", row, "LEFT", 8, 0)
		lbl:SetPoint("RIGHT", del, "LEFT", -8, 0)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		row.lbl = lbl
		row:Hide()
		listState.auraRows[i] = row
	end

	ns.optUI.controls[#ns.optUI.controls + 1] = RefreshAuraList
	return math.abs(y) + 186
end)

---------------------------------------------------------------------------
-- 9. Auras & Colors > NPC & Cast Colors
---------------------------------------------------------------------------
ns.RegisterOptionsTab("custom", function(p)
	local y = ns.OptHeader(p, "Custom NPC Bar Color Overrides (NPC ID or Exact Name)", C1, -6, FW)

	local npcEB = ns.OptEditBox(p, 190, 22, C1 + 6, y - 2)
	local npcHolder = CreateFrame("Frame", nil, p)
	npcHolder:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y - 30)
	npcHolder:SetSize(FW, 146)
	local npcPageFS

	local function RefreshNpcRows()
		local tbl = ns.db.customNpcColors
		local keys = {}
		for k in pairs(tbl) do keys[#keys + 1] = k end
		table.sort(keys)
		local perPage = 6
		local totalPages = math.max(1, math.ceil(#keys / perPage))
		listState.npcPage = ns.Clamp(listState.npcPage, 1, totalPages)
		local offset = (listState.npcPage - 1) * perPage
		if npcPageFS then
			npcPageFS:SetFormattedText("%d/%d (%d)", listState.npcPage, totalPages, #keys)
		end
		for i = 1, perPage do
			local row = listState.customNpcRows[i]
			local k = keys[offset + i]
			if k and tbl[k] then
				local c = tbl[k]
				row.entryKey = k
				row.swatch:SetColorTexture(c[1] or 0.7, c[2] or 0.3, c[3] or 0.9, 1)
				local label = (type(c[4]) == "string" and c[4] ~= "" and c[4] ~= k) and (c[4] .. " (" .. k .. ")") or k
				row.lbl:SetText(label)
				row:Show()
			else
				row:Hide()
			end
		end
	end

	local addNpcBtn = ns.CreatePillButton(p, "Add NPC", 74, 21, function()
		local raw = (npcEB:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if raw == "" then return end
		local key = tonumber(raw) and tostring(tonumber(raw)) or raw:lower()
		ns.db.customNpcColors[key] = { 0.68, 0.32, 0.94, raw }
		npcEB:SetText("")
		npcEB:ClearFocus()
		ns.OnPlaterOptionChanged()
		RefreshNpcRows()
	end)
	addNpcBtn:SetPoint("LEFT", npcEB, "RIGHT", 6, 0)

	local grabBtn = ns.CreatePillButton(p, "Grab Target", 94, 21, function()
		if not UnitExists("target") then
			ns.Print("Target an NPC first to grab its NPC ID.")
			return
		end
		if UnitIsPlayer("target") then
			ns.Print("Target an NPC, not a player.")
			return
		end
		local npcID = ns.GetNpcID("target")
		local tName = UnitName("target")
		local cleanName = ns.IsNotSecret(tName) and tName or "NPC"
		local key = npcID or (ns.IsNotSecret(tName) and tName:lower())
		if not key then
			ns.Print("Could not read target NPC ID (restricted unit).")
			return
		end
		ns.db.customNpcColors[key] = { 0.20, 0.84, 0.96, cleanName }
		ns.OnPlaterOptionChanged()
		RefreshNpcRows()
		ns.Print("Added custom NPC color for " .. cleanName .. " (" .. key .. ").")
	end)
	grabBtn:SetPoint("LEFT", addNpcBtn, "RIGHT", 6, 0)
	local _, npfs = CreatePager(p, grabBtn, 12, 0, function(delta)
		listState.npcPage = listState.npcPage + delta
		RefreshNpcRows()
	end)
	npcPageFS = npfs

	for i = 1, 6 do
		local row = CreateFrame("Frame", nil, npcHolder)
		row:SetSize(FW, 22)
		row:SetPoint("TOPLEFT", npcHolder, "TOPLEFT", 0, -(i - 1) * 24)
		local rbg = row:CreateTexture(nil, "BACKGROUND")
		rbg:SetAllPoints()
		rbg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.045 or 0.025)
		local swBtn = CreateFrame("Button", nil, row)
		swBtn:SetSize(22, 16)
		swBtn:SetPoint("LEFT", row, "LEFT", 6, 0)
		local swBrd = swBtn:CreateTexture(nil, "BACKGROUND")
		swBrd:SetAllPoints()
		swBrd:SetColorTexture(0.83, 0.66, 0.31, 0.92)
		local sw = swBtn:CreateTexture(nil, "ARTWORK")
		sw:SetPoint("TOPLEFT", 1, -1)
		sw:SetPoint("BOTTOMRIGHT", -1, 1)
		row.swatch = sw
		swBtn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Custom NPC Color", 0.96, 0.82, 0.36)
			GameTooltip:AddLine("Click to change color", 1, 1, 1)
			GameTooltip:Show()
		end)
		swBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		swBtn:SetScript("OnClick", function()
			local key = row.entryKey
			local tbl = key and ns.db.customNpcColors[key]
			if not tbl then return end
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ns.OpenColorPicker(tbl, function()
				local cur = ns.db.customNpcColors[key]
				if cur and row.entryKey == key then
					sw:SetColorTexture(cur[1], cur[2], cur[3], 1)
				end
				ns.OnPlaterOptionChanged(nil, false, true)
			end, function()
				return ns.db and ns.db.customNpcColors and ns.db.customNpcColors[key]
			end)
		end)
		local del = ns.CreatePillButton(row, "Remove", 68, 18, function()
			if row.entryKey then ns.db.customNpcColors[row.entryKey] = nil end
			ns.OnPlaterOptionChanged()
			RefreshNpcRows()
		end)
		del:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		local lbl = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		lbl:SetPoint("LEFT", swBtn, "RIGHT", 8, 0)
		lbl:SetPoint("RIGHT", del, "LEFT", -8, 0)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		row.lbl = lbl
		row:Hide()
		listState.customNpcRows[i] = row
	end

	-- Custom Spell Cast Colors
	local y2 = y - 184
	y2 = ns.OptHeader(p, "Custom Cast Spell Color Overrides (Spell ID or Exact Name)", C1, y2, FW)
	local castEB = ns.OptEditBox(p, 230, 22, C1 + 6, y2 - 2)
	local castHolder = CreateFrame("Frame", nil, p)
	castHolder:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y2 - 30)
	castHolder:SetSize(FW, 146)
	local castPageFS

	local function RefreshCastRows()
		local tbl = ns.db.customCastColors
		local keys = {}
		for k in pairs(tbl) do keys[#keys + 1] = k end
		table.sort(keys)
		local perPage = 6
		local totalPages = math.max(1, math.ceil(#keys / perPage))
		listState.castPage = ns.Clamp(listState.castPage, 1, totalPages)
		local offset = (listState.castPage - 1) * perPage
		if castPageFS then
			castPageFS:SetFormattedText("%d/%d (%d)", listState.castPage, totalPages, #keys)
		end
		for i = 1, perPage do
			local row = listState.customCastRows[i]
			local k = keys[offset + i]
			if k and tbl[k] then
				local c = tbl[k]
				row.entryKey = k
				row.swatch:SetColorTexture(c[1] or 0.9, c[2] or 0.2, c[3] or 0.8, 1)
				local label = (type(c[4]) == "string" and c[4] ~= "" and c[4] ~= k) and (c[4] .. " (" .. k .. ")") or k
				row.lbl:SetText(label)
				row:Show()
			else
				row:Hide()
			end
		end
	end

	local addCastBtn = ns.CreatePillButton(p, "Add Cast Color", 112, 21, function()
		local raw = (castEB:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if raw == "" then return end
		local num = tonumber(raw)
		local key = num and tostring(num) or raw:lower()
		local disp = raw
		if num and C_Spell and C_Spell.GetSpellName then
			local sn = C_Spell.GetSpellName(num)
			if ns.IsNotSecret(sn) and sn then disp = sn end
		end
		ns.db.customCastColors[key] = { 0.96, 0.24, 0.72, disp }
		castEB:SetText("")
		castEB:ClearFocus()
		ns.OnPlaterOptionChanged()
		RefreshCastRows()
	end)
	addCastBtn:SetPoint("LEFT", castEB, "RIGHT", 8, 0)
	local _, cpfs = CreatePager(p, addCastBtn, 14, 0, function(delta)
		listState.castPage = listState.castPage + delta
		RefreshCastRows()
	end)
	castPageFS = cpfs

	for i = 1, 6 do
		local row = CreateFrame("Frame", nil, castHolder)
		row:SetSize(FW, 22)
		row:SetPoint("TOPLEFT", castHolder, "TOPLEFT", 0, -(i - 1) * 24)
		local rbg = row:CreateTexture(nil, "BACKGROUND")
		rbg:SetAllPoints()
		rbg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.045 or 0.025)
		local swBtn = CreateFrame("Button", nil, row)
		swBtn:SetSize(22, 16)
		swBtn:SetPoint("LEFT", row, "LEFT", 6, 0)
		local swBrd = swBtn:CreateTexture(nil, "BACKGROUND")
		swBrd:SetAllPoints()
		swBrd:SetColorTexture(0.83, 0.66, 0.31, 0.92)
		local sw = swBtn:CreateTexture(nil, "ARTWORK")
		sw:SetPoint("TOPLEFT", 1, -1)
		sw:SetPoint("BOTTOMRIGHT", -1, 1)
		row.swatch = sw
		swBtn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Custom Cast Color", 0.96, 0.82, 0.36)
			GameTooltip:AddLine("Click to change color", 1, 1, 1)
			GameTooltip:Show()
		end)
		swBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		swBtn:SetScript("OnClick", function()
			local key = row.entryKey
			local tbl = key and ns.db.customCastColors[key]
			if not tbl then return end
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ns.OpenColorPicker(tbl, function()
				local cur = ns.db.customCastColors[key]
				if cur and row.entryKey == key then
					sw:SetColorTexture(cur[1], cur[2], cur[3], 1)
				end
				ns.OnPlaterOptionChanged(nil, false, true)
			end, function()
				return ns.db and ns.db.customCastColors and ns.db.customCastColors[key]
			end)
		end)
		local del = ns.CreatePillButton(row, "Remove", 68, 18, function()
			if row.entryKey then ns.db.customCastColors[row.entryKey] = nil end
			ns.OnPlaterOptionChanged()
			RefreshCastRows()
		end)
		del:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		local lbl = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		lbl:SetPoint("LEFT", swBtn, "RIGHT", 8, 0)
		lbl:SetPoint("RIGHT", del, "LEFT", -8, 0)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		row.lbl = lbl
		row:Hide()
		listState.customCastRows[i] = row
	end

	ns.optUI.controls[#ns.optUI.controls + 1] = RefreshNpcRows
	ns.optUI.controls[#ns.optUI.controls + 1] = RefreshCastRows
	return math.abs(y2) + 186
end)

---------------------------------------------------------------------------
-- 10a. Fonts & Bars > Textures & Chrome
---------------------------------------------------------------------------
ns.RegisterOptionsTab("textures", function(p)
	local y = ns.OptHeader(p, "Health Bar & Cast Bar Textures", C1, -6, FW)

	local function BuildTexStrip(titleTxt, startY, getKey, setKey, destBtns, tint)
		local tfs = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		tfs:SetPoint("TOPLEFT", p, "TOPLEFT", C1, startY)
		tfs:SetText(titleTxt)
		tfs:SetTextColor(0.92, 0.90, 0.84)
		local cardW = math.floor((FW - (#ns.BAR_TEXTURES - 1) * 6) / #ns.BAR_TEXTURES)
		for i = 1, #ns.BAR_TEXTURES do
			local it = ns.BAR_TEXTURES[i]
			local card = CreateFrame("Button", nil, p)
			card:SetSize(cardW, 28)
			card:SetPoint("TOPLEFT", p, "TOPLEFT", C1 + (i - 1) * (cardW + 6), startY - 16)
			local brd = card:CreateTexture(nil, "BACKGROUND", nil, 0)
			brd:SetAllPoints()
			card.border = brd
			local fill = card:CreateTexture(nil, "BACKGROUND", nil, 1)
			fill:SetPoint("TOPLEFT", 2, -2)
			fill:SetPoint("BOTTOMRIGHT", -2, 2)
			fill:SetTexture(it.path)
			fill:SetVertexColor(tint[1], tint[2], tint[3], 1)
			local lbl = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			lbl:SetPoint("CENTER")
			lbl:SetText(it.label:gsub("^Dave ", ""))
			card.barKey = it.key
			card:SetScript("OnClick", function()
				ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
				setKey(it.key)
				ns.OnPlaterOptionChanged()
				ns.RefreshOptionsWindow()
			end)
			destBtns[#destBtns + 1] = card
		end
		ns.optUI.controls[#ns.optUI.controls + 1] = function()
			local cur = getKey()
			for i = 1, #destBtns do
				local b = destBtns[i]
				if b.barKey == cur then b.border:SetColorTexture(0.96, 0.80, 0.30, 1)
				else b.border:SetColorTexture(0.18, 0.16, 0.14, 0.85) end
			end
		end
		return startY - 52
	end

	y = BuildTexStrip("Health Bar Texture", y,
		function() return ns.db.barTexture end, function(k) ns.db.barTexture = k end, listState.hpBarButtons, { 0.76, 0.24, 0.20 })
	y = BuildTexStrip("Cast Bar Texture", y,
		function() return ns.db.castBarTexture end, function(k) ns.db.castBarTexture = k end, listState.castBarButtons, { 0.88, 0.62, 0.16 })

	y = ns.OptHeader(p, "Bar Backing, Borders & Prediction Colors", C1, y - 4, FW)
	local yL = ns.OptDropdown(p, "Bar Border Style", C1, y, CW, {
		{ key = "1px", label = "1px Dark" },
		{ key = "2px", label = "2px Heavy" },
		{ key = "brass", label = "Dave Brass" },
	}, function() return ns.db.borderStyle end, function(k)
		ns.db.borderStyle = k
		if k == "brass" then
			ns.db.colors.barBorder = { 0.76, 0.58, 0.22 }
		else
			local cur = ns.db.colors.barBorder
			if cur and math.abs((cur[1] or 0) - 0.76) < 0.02 and math.abs((cur[2] or 0) - 0.58) < 0.02 and math.abs((cur[3] or 0) - 0.22) < 0.02 then
				ns.db.colors.barBorder = { 0.03, 0.03, 0.04 }
			end
		end
	end)
	yL = ns.OptColor(p, "Bar Border Color", C1, yL - 2, "barBorder", CW)
	yL = ns.OptColor(p, "Bar Background Color", C1, yL, "barBg", CW)

	local yR = ns.OptSlider(p, "Bar Background Opacity", C2, y, CW, 0.15, 1.0, 0.05,
		function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end,
		function() return ns.db.barBgAlpha end, function(v) ns.db.barBgAlpha = v end)
	yR = ns.OptColor(p, "Incoming Heal Prediction", C2, yR - 6, "healPred", CW)
	yR = ns.OptColor(p, "Absorb Shield Overlay", C2, yR, "absorbShield", CW)
	return math.max(math.abs(yL), math.abs(yR)) + 20
end)

---------------------------------------------------------------------------
-- 10b. Fonts & Bars > Font Gallery
---------------------------------------------------------------------------
ns.RegisterOptionsTab("fonts", function(p)
	local y = ns.OptHeader(p, "Typography (17+ Built-In & LibSharedMedia Fonts)", C1, -6, FW)
	ns.OptDropdown(p, "Outline Style", C1, y, CW, ns.OUTLINES,
		function() return ns.db.fontOutline end, function(k) ns.db.fontOutline = k end)
	ns.OptCheckbox(p, "Drop Shadow", C2, y - 16,
		function() return ns.db.fontShadow end, function(v) ns.db.fontShadow = v end, nil, nil, CW)
	y = y - 54

	local fonts = ns.GetFontList()
	local rowH = 30
	local cardW = 300
	for i = 1, #fonts do
		local fnt = fonts[i]
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local b = CreateFrame("Button", nil, p)
		b:SetSize(cardW, 26)
		b:SetPoint("TOPLEFT", p, "TOPLEFT", C1 + col * (cardW + 12), y - row * rowH)

		local brd = b:CreateTexture(nil, "BACKGROUND", nil, 0)
		brd:SetAllPoints()
		local inner = b:CreateTexture(nil, "BACKGROUND", nil, 1)
		inner:SetPoint("TOPLEFT", 1, -1)
		inner:SetPoint("BOTTOMRIGHT", -1, 1)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetPoint("TOPLEFT", 1, -1)
		hl:SetPoint("BOTTOMRIGHT", -1, 1)
		hl:SetColorTexture(0.96, 0.80, 0.30, 0.12)
		b.border = brd
		b.inner = inner

		local lbl = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lbl:SetPoint("LEFT", b, "LEFT", 8, 0)
		lbl:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		ns.ApplyFont(lbl, fnt.key, 12, "OUTLINE", true)
		lbl:SetText(fnt.label .. "  -  12.4k 78%")
		b.lbl = lbl
		b.fontKey = fnt.key
		b:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ns.db.font = fnt.key
			ns.OnPlaterOptionChanged()
			ns.RefreshOptionsWindow()
		end)
		listState.fontButtons[#listState.fontButtons + 1] = b
	end

	ns.optUI.controls[#ns.optUI.controls + 1] = function()
		local activeFont = ns.NormalizeFontKey(ns.db and ns.db.font)
		for i = 1, #listState.fontButtons do
			local b = listState.fontButtons[i]
			if b.fontKey == activeFont then
				b.border:SetColorTexture(0.96, 0.80, 0.30, 1)
				b.inner:SetColorTexture(0.24, 0.19, 0.08, 0.92)
				b.lbl:SetTextColor(1.0, 0.90, 0.44)
			else
				b.border:SetColorTexture(0.22, 0.20, 0.16, 0.65)
				b.inner:SetColorTexture(0.08, 0.08, 0.10, 0.90)
				b.lbl:SetTextColor(0.90, 0.88, 0.82)
			end
		end
	end
	return math.abs(y) + math.ceil(#fonts / 2) * rowH + 16
end)

---------------------------------------------------------------------------
-- 11. Profiles & CVars > Profiles & Presets
---------------------------------------------------------------------------
ns.RegisterOptionsTab("profiles", function(p)
	local y = ns.OptHeader(p, "One-Click Plater Style Presets", C1, -6, FW)
	local pGap = 6
	local pW = math.floor((FW - (#ns.PRESETS - 1) * pGap) / #ns.PRESETS)
	for i = 1, #ns.PRESETS do
		local pr = ns.PRESETS[i]
		local b = ns.CreatePillButton(p, pr.key, pW, 22, function()
			ns.ApplyPreset(pr.key)
		end)
		b:SetPoint("TOPLEFT", p, "TOPLEFT", C1 + (i - 1) * (pW + pGap), y)
	end
	y = y - 32

	y = ns.OptHeader(p, "Character Profiles (Saved Per-Character)", C1, y, FW)
	local newEB = ns.OptEditBox(p, 190, 22, C1 + 6, y - 2)
	local newBtn = ns.CreatePillButton(p, "New Blank", 86, 21, function()
		local ok, err = ns.CreateProfile(newEB:GetText(), false)
		if not ok and err then ns.Print(err) else newEB:SetText(""); newEB:ClearFocus() end
	end)
	newBtn:SetPoint("LEFT", newEB, "RIGHT", 6, 0)

	local copyBtn = ns.CreatePillButton(p, "Copy Current", 96, 21, function()
		local ok, err = ns.CreateProfile(newEB:GetText(), true)
		if not ok and err then ns.Print(err) else newEB:SetText(""); newEB:ClearFocus() end
	end)
	copyBtn:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)

	local profPageFS
	local function RefreshProfileRows()
		local names = ns.GetProfileNames()
		local active = ns.GetActiveProfileName()
		local perPage = 5
		local totalPages = math.max(1, math.ceil(#names / perPage))
		listState.profPage = ns.Clamp(listState.profPage, 1, totalPages)
		local offset = (listState.profPage - 1) * perPage
		if profPageFS then
			profPageFS:SetFormattedText("%d/%d (%d)", listState.profPage, totalPages, #names)
		end
		for i = 1, perPage do
			local row = listState.profileRows[i]
			local n = names[offset + i]
			if n then
				row.profName = n
				row.lbl:SetText(n == active and (n .. "  [Active]") or n)
				row.lbl:SetTextColor(n == active and 1.0 or 0.90, n == active and 0.84 or 0.88, n == active and 0.24 or 0.82)
				row.loadBtn:SetActive(n == active)
				row.delBtn:SetShown(n ~= "Default")
				row:Show()
			else
				row:Hide()
			end
		end
	end

	local _, ppfs = CreatePager(p, copyBtn, 12, 0, function(delta)
		listState.profPage = listState.profPage + delta
		RefreshProfileRows()
	end)
	profPageFS = ppfs

	local listHolder = CreateFrame("Frame", nil, p)
	listHolder:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y - 30)
	listHolder:SetSize(FW, 122)

	for i = 1, 5 do
		local row = CreateFrame("Frame", nil, listHolder)
		row:SetSize(FW, 22)
		row:SetPoint("TOPLEFT", listHolder, "TOPLEFT", 0, -(i - 1) * 24)
		local rbg = row:CreateTexture(nil, "BACKGROUND")
		rbg:SetAllPoints()
		rbg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.045 or 0.025)
		local delBtn = ns.CreatePillButton(row, "Delete", 64, 18, function()
			if row.profName then ns.DeleteProfile(row.profName) end
		end)
		delBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		local loadBtn = ns.CreatePillButton(row, "Activate", 72, 18, function()
			if row.profName then ns.SelectProfile(row.profName) end
		end)
		loadBtn:SetPoint("RIGHT", delBtn, "LEFT", -6, 0)
		local lbl = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		lbl:SetPoint("LEFT", row, "LEFT", 8, 0)
		lbl:SetPoint("RIGHT", loadBtn, "LEFT", -8, 0)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		row.lbl = lbl
		row.delBtn = delBtn
		row.loadBtn = loadBtn
		row:Hide()
		listState.profileRows[i] = row
	end

	ns.optUI.controls[#ns.optUI.controls + 1] = RefreshProfileRows

	-- Export / Import String Box
	local y2 = y - 160
	y2 = ns.OptHeader(p, "Export / Import Profile String (DP2 Format)", C1, y2, FW)
	local ioEB = ns.OptEditBox(p, FW - 12, 24, C1 + 6, y2 - 2)
	local expBtn = ns.CreatePillButton(p, "Export Profile", 122, 22, function()
		ioEB:SetText(ns.ExportProfileString())
		ioEB:SetFocus()
		ioEB:HighlightText()
		ns.Print("Profile exported into box (Ctrl+C to copy).")
	end)
	expBtn:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y2 - 32)

	local impBtn = ns.CreatePillButton(p, "Import String", 122, 22, function()
		local ok, msg = ns.ImportProfileString(ioEB:GetText())
		ns.Print(msg)
		if ok then ioEB:ClearFocus() end
	end)
	impBtn:SetPoint("LEFT", expBtn, "RIGHT", 8, 0)
	return math.abs(y2) + 70
end)

---------------------------------------------------------------------------
-- 12. Profiles & CVars > CVars & Reset
---------------------------------------------------------------------------
ns.RegisterOptionsTab("cvars", function(p)
	local yL = ns.OptHeader(p, "Motion & Enemy CVars", C1, -6, CW)
	yL = ns.OptCheckbox(p, "Manage Blizzard nameplate CVars", C1, yL,
		function() return ns.db.cvarsApply end, function(v) ns.db.cvarsApply = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Stack nameplates vertically (off = overlap)", C1, yL,
		function() return ns.db.cvarStacking end, function(v) ns.db.cvarStacking = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Always show nameplates (off = combat only)", C1, yL,
		function() return ns.db.cvarShowAll end, function(v) ns.db.cvarShowAll = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Clamp target nameplate to screen edges", C1, yL,
		function() return ns.db.cvarShowOffscreen end, function(v) ns.db.cvarShowOffscreen = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show enemy nameplates", C1, yL,
		function() return ns.db.cvarShowEnemies end, function(v) ns.db.cvarShowEnemies = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show enemy minions / pets / totems", C1, yL,
		function() return ns.db.cvarShowEnemyMinions end, function(v) ns.db.cvarShowEnemyMinions = v; ns.ApplyNameplateCVars() end, nil, nil, CW)

	local yR = ns.OptHeader(p, "Friendly & Misc CVars", C2, -6, CW)
	yR = ns.OptCheckbox(p, "Show enemy minor / minus mobs", C2, yR,
		function() return ns.db.cvarShowEnemyMinus end, function(v) ns.db.cvarShowEnemyMinus = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show Personal Resource Bar (self)", C2, yR,
		function() return ns.db.cvarShowSelf end, function(v) ns.db.cvarShowSelf = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show friendly player nameplates", C2, yR,
		function() return ns.db.cvarShowFriendlyPlayers end, function(v) ns.db.cvarShowFriendlyPlayers = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show friendly NPC nameplates", C2, yR,
		function() return ns.db.cvarShowFriendlyNpcs end, function(v) ns.db.cvarShowFriendlyNpcs = v; ns.ApplyNameplateCVars() end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show friendly minions / pets", C2, yR,
		function() return ns.db.cvarShowFriendlyMinions end, function(v) ns.db.cvarShowFriendlyMinions = v; ns.ApplyNameplateCVars() end, nil, nil, CW)

	local y = math.min(yL, yR) - 6
	y = ns.OptHeader(p, "Spacing, Clamping & View Distance", C1, y, FW)
	ns.OptSlider(p, "Horizontal Overlap Spacing", C1, y, CW, 0.30, 1.80, 0.05, "%.2f",
		function() return ns.db.cvarOverlapH end, function(v) ns.db.cvarOverlapH = v; ns.ApplyNameplateCVars() end)
	ns.OptSlider(p, "Vertical Stacking Spacing", C2, y, CW, 0.40, 2.20, 0.05, "%.2f",
		function() return ns.db.cvarOverlapV end, function(v) ns.db.cvarOverlapV = v; ns.ApplyNameplateCVars() end)
	y = y - 40

	local thirdW = 194
	ns.OptSlider(p, "Top Clamp Inset", C1, y, thirdW, 0.00, 0.25, 0.01, "%.2f",
		function() return ns.db.cvarTopInset end, function(v) ns.db.cvarTopInset = v; ns.ApplyNameplateCVars() end)
	ns.OptSlider(p, "Bottom Clamp Inset", C1 + 209, y, thirdW, 0.00, 0.25, 0.01, "%.2f",
		function() return ns.db.cvarBottomInset end, function(v) ns.db.cvarBottomInset = v; ns.ApplyNameplateCVars() end)
	ns.OptSlider(p, "Max View Distance", C1 + 418, y, thirdW, 20, 60, 1, "%d yd",
		function() return ns.db.cvarMaxDistance end, function(v) ns.db.cvarMaxDistance = v; ns.ApplyNameplateCVars() end)
	y = y - 44

	local applyBtn = ns.CreatePillButton(p, "Apply CVars Now", 136, 22, function()
		ns.ApplyNameplateCVars(true)
		ns.Print("Applied all nameplate CVars.")
	end)
	applyBtn:SetPoint("TOPLEFT", p, "TOPLEFT", C1, y)

	local resetBtn = ns.CreatePillButton(p, "Reset Current Profile", 156, 22, function()
		ns.ResetDefaults()
	end)
	resetBtn:SetPoint("LEFT", applyBtn, "RIGHT", 10, 0)
	return math.abs(y) + 38
end)
