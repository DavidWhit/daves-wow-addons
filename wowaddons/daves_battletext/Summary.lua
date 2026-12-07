-- daves_battletext / Summary.lua
-- End-of-fight combat summary using Forever's C_DamageMeter (unlocked out of combat)
-- with automatic live-accumulator fallback, plus Dave's translucent brass /dbt last breakdown window.

local _, ns = ...

local MAX_HISTORY = 8
local ROW_HEIGHT = 24

local state = {
	inCombat = false,
	startTime = 0,
	live = nil,
	history = {},
	selectedFight = 1,
	activeMode = "damage", -- "damage", "healing", "taken"
}

local ui = {
	frame = nil,
	bg = nil,
	scrim = nil,
	header = nil,
	modeBtns = {},
	fightBtns = {},
	rows = {},
	emptyFS = nil,
}

---------------------------------------------------------------------------
-- Live Accumulator Fallback (Non-Secret Hits During Combat)
---------------------------------------------------------------------------
local function NewLiveBucket()
	return {
		damage = { total = 0, spells = {} },
		healing = { total = 0, spells = {} },
		taken = { total = 0, spells = {} },
	}
end

function ns.RecordCombatHit(kind, spellName, icon, amount)
	if not (state.inCombat and ns.IsNotSecret(amount) and amount > 0) then return end
	if not state.live then state.live = NewLiveBucket() end
	local bucket = state.live[kind]
	if not bucket then return end
	bucket.total = bucket.total + amount
	local key = spellName or "Attack"
	local entry = bucket.spells[key]
	local safeIcon = ns.IsNotSecret(icon) and icon or nil
	if not entry then
		entry = { name = key, icon = safeIcon, total = 0, hits = 0 }
		bucket.spells[key] = entry
	end
	entry.total = entry.total + amount
	entry.hits = entry.hits + 1
	if safeIcon and not entry.icon then entry.icon = safeIcon end
end

---------------------------------------------------------------------------
-- Forever C_DamageMeter Out-Of-Combat Snapshot
---------------------------------------------------------------------------
local function QueryDamageMeterMode(dmType, duration)
	if not (C_DamageMeter and Enum and Enum.DamageMeterSessionType and dmType) then return nil end
	local avail = C_DamageMeter.IsDamageMeterAvailable and C_DamageMeter.IsDamageMeterAvailable()
	if not avail then return nil end

	local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, dmType)
	if not (ok and type(session) == "table" and type(session.combatSources) == "table") then return nil end

	local playerSrc = nil
	for i = 1, #session.combatSources do
		local src = session.combatSources[i]
		if src and src.isLocalPlayer == true then
			playerSrc = src
			break
		end
	end
	if not playerSrc then return nil end

	local total = playerSrc.totalAmount
	local aps = playerSrc.amountPerSecond
	if not (ns.IsNotSecret(total) and total > 0) then return nil end

	local spells = {}
	local srcGUID = playerSrc.sourceGUID
	if C_DamageMeter.GetCombatSessionSourceFromType and ns.IsNotSecret(srcGUID) then
		local ok2, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current, dmType, srcGUID, nil)
		if ok2 and type(detail) == "table" and type(detail.combatSpells) == "table" then
			for i = 1, #detail.combatSpells do
				local sp = detail.combatSpells[i]
				if sp and ns.IsNotSecret(sp.totalAmount) and sp.totalAmount > 0 then
					local name = "Spell"
					local icon = nil
					if ns.IsNotSecret(sp.spellID) and C_Spell and C_Spell.GetSpellInfo then
						local info = C_Spell.GetSpellInfo(sp.spellID)
						if type(info) == "table" then
							name = info.name or name
							icon = info.iconID
						end
					end
					spells[#spells + 1] = {
						name = name,
						icon = icon,
						total = sp.totalAmount,
						dps = ns.IsNotSecret(sp.amountPerSecond) and sp.amountPerSecond or (sp.totalAmount / math.max(1, duration)),
					}
				end
			end
		end
	end

	table.sort(spells, function(a, b) return a.total > b.total end)
	return {
		total = total,
		dps = ns.IsNotSecret(aps) and aps or (total / math.max(1, duration)),
		spells = spells,
	}
end

local function BuildFallbackMode(bucket, duration)
	if not bucket or bucket.total <= 0 then
		return { total = 0, dps = 0, spells = {} }
	end
	local spells = {}
	for _, sp in pairs(bucket.spells) do
		spells[#spells + 1] = {
			name = sp.name,
			icon = sp.icon,
			total = sp.total,
			dps = sp.total / math.max(1, duration),
			hits = sp.hits,
		}
	end
	table.sort(spells, function(a, b) return a.total > b.total end)
	return {
		total = bucket.total,
		dps = bucket.total / math.max(1, duration),
		spells = spells,
	}
end

function ns.OnFightStart()
	state.inCombat = true
	state.startTime = GetTime()
	state.live = NewLiveBucket()
end

function ns.OnFightEnd()
	if not state.inCombat then return end
	state.inCombat = false
	local duration = math.max(1, GetTime() - state.startTime)
	local liveSnap = state.live or NewLiveBucket()

	-- Defer slightly so C_DamageMeter unlocks after combat drops
	C_Timer.After(0.18, function()
		if InCombatLockdown() then return end
		local dmEnum = Enum and Enum.DamageMeterType
		local dmg = (dmEnum and QueryDamageMeterMode(dmEnum.DamageDone, duration)) or BuildFallbackMode(liveSnap.damage, duration)
		local heal = (dmEnum and QueryDamageMeterMode(dmEnum.HealingDone, duration)) or BuildFallbackMode(liveSnap.healing, duration)
		local taken = (dmEnum and QueryDamageMeterMode(dmEnum.DamageTaken, duration)) or BuildFallbackMode(liveSnap.taken, duration)

		if dmg.total <= 0 and heal.total <= 0 and taken.total <= 0 then return end

		local record = {
			duration = duration,
			timestamp = date and date("%H:%M:%S") or "",
			damage = dmg,
			healing = heal,
			taken = taken,
		}
		table.insert(state.history, 1, record)
		while #state.history > MAX_HISTORY do
			table.remove(state.history)
		end
		state.selectedFight = 1

		if ns.db and ns.db.enabled and ns.db.showFightSummary then
			local parts = {}
			if dmg.total > 0 then
				parts[#parts + 1] = ns.FormatNumber(dmg.total) .. " dmg (" .. ns.FormatNumber(dmg.dps) .. " DPS)"
			end
			if heal.total > 0 then
				parts[#parts + 1] = ns.FormatNumber(heal.total) .. " heal"
			end
			if #parts > 0 then
				local sr, sg, sb = ns.GetColor("summary")
				ns.EmitText({
					lane = "notifications",
					rawText = string.format("Fight %ds: %s", math.floor(duration + 0.5), table.concat(parts, " | ")),
					linger = 1.35,
					r = sr, g = sg, b = sb,
				})
			end
		end

		if ui.frame and ui.frame:IsShown() then
			ns.RefreshSummaryWindow()
		end
	end)
end

---------------------------------------------------------------------------
-- /dbt last Translucent Brass Fight Summary Window
---------------------------------------------------------------------------
local MODE_COLORS = {
	damage = { 0.86, 0.34, 0.16 },
	healing = { 0.22, 0.74, 0.34 },
	taken = { 0.68, 0.24, 0.76 },
}

local function CreateSummaryRow(parent, idx)
	local row = CreateFrame("Frame", nil, parent) -- editmode-ui: ok
	row:SetHeight(ROW_HEIGHT - 2)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(idx - 1) * ROW_HEIGHT)
	row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(idx - 1) * ROW_HEIGHT)

	local bar = CreateFrame("StatusBar", nil, row)
	bar:SetPoint("TOPLEFT", row, "TOPLEFT", 24, 0)
	bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
	bar:SetStatusBarTexture(ns.MEDIA.bar_brass)
	bar:SetMinMaxValues(0, 1)
	local barBg = bar:CreateTexture(nil, "BACKGROUND")
	barBg:SetAllPoints()
	barBg:SetColorTexture(0.06, 0.06, 0.08, 0.78)
	row.bar = bar

	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 20)
	icon:SetPoint("LEFT", row, "LEFT", 1, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.icon = icon

	local valFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	valFS:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
	valFS:SetJustifyH("RIGHT")
	row.valFS = valFS

	local nameFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	nameFS:SetPoint("LEFT", bar, "LEFT", 6, 0)
	nameFS:SetPoint("RIGHT", valFS, "LEFT", -6, 0)
	nameFS:SetJustifyH("LEFT")
	nameFS:SetWordWrap(false)
	row.nameFS = nameFS

	row:Hide()
	return row
end

function ns.RefreshSummaryWindow()
	if not ui.frame then return end
	ns.ApplyDialogChrome(ui.bg, ui.scrim, ns.db.backgroundStyle, ns.db.backgroundAlpha)
	ns.SetScaledPreserveCenter(ui.frame, ns.db.windowScale or 1.0)

	for i = 1, #ui.modeBtns do
		ui.modeBtns[i]:SetActive(ui.modeBtns[i].modeKey == state.activeMode)
	end

	local count = #state.history
	for i = 1, #ui.fightBtns do
		local b = ui.fightBtns[i]
		if i <= count then
			b:Show()
			b.label:SetText(i == 1 and "Last" or ("#" .. i))
			b:SetActive(i == state.selectedFight)
		else
			b:Hide()
		end
	end

	local rec = state.history[state.selectedFight]
	if not rec then
		ui.header:SetText("No recorded fights yet. Enter and leave combat to capture a fight summary.")
		ui.emptyFS:Show()
		for i = 1, #ui.rows do ui.rows[i]:Hide() end
		return
	end

	ui.emptyFS:Hide()
	local bucket = rec[state.activeMode] or { total = 0, dps = 0, spells = {} }
	local labelRate = (state.activeMode == "healing") and "HPS" or "DPS"
	ui.header:SetFormattedText(
		"Fight %s (%ds)  -  Total: %s   |   %s: %s",
		rec.timestamp or "",
		math.floor(rec.duration + 0.5),
		ns.FormatNumber(bucket.total),
		labelRate,
		ns.FormatNumber(bucket.dps)
	)

	local col = MODE_COLORS[state.activeMode] or MODE_COLORS.damage
	local top = (bucket.spells[1] and bucket.spells[1].total) or 1
	local spells = bucket.spells

	for i = 1, #ui.rows do
		local row = ui.rows[i]
		local sp = spells[i]
		if sp then
			row.icon:SetTexture(sp.icon or "Interface\\Icons\\INV_Sword_04")
			row.bar:SetValue(ns.Clamp(sp.total / math.max(1, top), 0.02, 1))
			row.bar:SetStatusBarColor(col[1], col[2], col[3], 0.92)
			row.nameFS:SetText(sp.name or "Attack")
			local pct = (bucket.total > 0) and (sp.total / bucket.total * 100) or 0
			row.valFS:SetFormattedText("%s  (%.1f%%)  -  %s/s", ns.FormatNumber(sp.total), pct, ns.FormatNumber(sp.dps or 0))
			row:Show()
		else
			row:Hide()
		end
	end
end

local function CreateSummaryWindow()
	local f = CreateFrame("Frame", "DavesBattleTextSummary", UIParent) -- editmode-ui: ok
	f:SetSize(520, 430)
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

	local title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOP", f, "TOP", 0, -14)
	title:SetText("Fight Summary")

	local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButtonNoScripts")
	closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
	closeBtn:SetFrameLevel(f:GetFrameLevel() + 5)
	closeBtn:SetScript("OnClick", function() f:Hide() end)

	-- Clean Market.lua-style 3-tab strip
	local modes = {
		{ key = "damage", label = "Damage Done" },
		{ key = "healing", label = "Healing Done" },
		{ key = "taken", label = "Damage Taken" },
	}
	local pad = 16
	local tabW = math.floor((520 - pad * 2 - (#modes - 1) * 3) / #modes)
	for i = 1, #modes do
		local m = modes[i]
		local b = CreateFrame("Button", nil, f)
		b:SetSize(tabW, 24)
		b:SetPoint("TOPLEFT", f, "TOPLEFT", pad + (i - 1) * (tabW + 3), -40)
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
		fs:SetText(m.label)
		b.fs = fs
		function b:SetActive(on)
			if on then
				self.bg:SetColorTexture(0.83, 0.66, 0.31, 0.30)
				self.edge:SetColorTexture(0.85, 0.68, 0.25, 0.92)
				self.fs:SetTextColor(1.0, 0.86, 0.35)
			else
				self.bg:SetColorTexture(0.12, 0.12, 0.14, 0.75)
				self.edge:SetColorTexture(1, 1, 1, 0.14)
				self.fs:SetTextColor(0.82, 0.82, 0.85)
			end
		end
		b:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			state.activeMode = m.key
			ns.RefreshSummaryWindow()
		end)
		b.modeKey = m.key
		ui.modeBtns[#ui.modeBtns + 1] = b
	end

	-- Fight history selector strip (all MAX_HISTORY fights accessible)
	for i = 1, MAX_HISTORY do
		local b = ns.CreatePillButton(f, "#" .. i, 44, 18, function()
			state.selectedFight = i
			ns.RefreshSummaryWindow()
		end)
		b:SetPoint("TOPLEFT", f, "TOPLEFT", 18 + (i - 1) * 48, -70)
		b:Hide()
		ui.fightBtns[#ui.fightBtns + 1] = b
	end

	local header = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	header:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -96)
	header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -96)
	header:SetJustifyH("LEFT")
	header:SetWordWrap(false)
	header:SetTextColor(0.94, 0.88, 0.72)
	ui.header = header

	local list = CreateFrame("Frame", nil, f) -- editmode-ui: ok
	list:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -118)
	list:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)

	local emptyFS = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	emptyFS:SetPoint("CENTER")
	emptyFS:SetText("No combat data captured yet.")
	ui.emptyFS = emptyFS

	for i = 1, 11 do
		ui.rows[i] = CreateSummaryRow(list, i)
	end

	f:SetScript("OnShow", function() ns.RefreshSummaryWindow() end)
	tinsert(UISpecialFrames, "DavesBattleTextSummary")
	ui.frame = f
	return f
end

function ns.ToggleSummaryWindow()
	local f = ui.frame or CreateSummaryWindow()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
		if f.Raise then f:Raise() end
	end
end

function ns.InitSummary()
	-- Nothing heavy at load; summary window builds lazily on first /dbt last.
end
