-- daves_plater / CastBar.lua
-- Full Plater-parity secret-safe nameplate cast & channel bar: independent texture/size/offset,
-- icon placement (left/right/none), custom per-spell cast colors, important-cast gold border glow,
-- timer formats (remaining/both/elapsed/off), target-only & hide-friendly toggles, draining channels,
-- UnitSpellTargetName spell target, interrupt flash, and single shared active-cast ticker (0ms idle CPU).

local _, ns = ...

local state = {
	active = {},
	activeCount = 0,
	ticker = CreateFrame("Frame"),
	intColor = CreateColor(0.94, 0.68, 0.16, 1),
	unintColor = CreateColor(0.60, 0.62, 0.66, 1),
	chanColor = CreateColor(0.28, 0.72, 0.94, 1),
	customColor = CreateColor(0.94, 0.68, 0.16, 1),
	trackColor = CreateColor(0.08, 0.08, 0.10, 0.90),
}

local function SyncColors()
	local pal = ns.db and ns.db.colors
	if not pal then return end
	local ci = pal.castInterruptible or { 0.94, 0.68, 0.16 }
	local cu = pal.castUninterruptible or { 0.60, 0.62, 0.66 }
	local cc = pal.castChannel or { 0.28, 0.72, 0.94 }
	local bg = pal.castBg or { 0.08, 0.08, 0.10 }
	state.intColor:SetRGBA(ci[1], ci[2], ci[3], 1)
	state.unintColor:SetRGBA(cu[1], cu[2], cu[3], 1)
	state.chanColor:SetRGBA(cc[1], cc[2], cc[3], 1)
	state.trackColor:SetRGBA(bg[1], bg[2], bg[3], 0.90)
end

local function FormatCastTime(startMs, endMs, nowMs, mode)
	if mode == "off" or not endMs then return "" end
	local left = math.max(0, (endMs - nowMs) * 0.001)
	if mode == "elapsed" and startMs then
		local elap = math.max(0, (nowMs - startMs) * 0.001)
		return string.format("%.1f", elap)
	elseif mode == "both" and startMs then
		local total = math.max(0.1, (endMs - startMs) * 0.001)
		return string.format("%.1f / %.1f", left, total)
	end
	return string.format("%.1f", left)
end

local function OnTickerUpdate(_, elapsed)
	local nowMs = GetTime() * 1000
	local remaining = 0
	local timerMode = (ns.db and ns.db.castTimerMode) or "remaining"
	for overlay, info in pairs(state.active) do
		local cb = overlay.castBar
		if info.flashTimer then
			info.flashTimer = info.flashTimer - elapsed
			if info.flashTimer <= 0 then
				cb:Hide()
				state.active[overlay] = nil
			else
				cb:SetAlpha(ns.Clamp(info.flashTimer / 0.35, 0, 1))
				remaining = remaining + 1
			end
		elseif overlay:IsShown() and cb:IsShown() then
			cb:SetValue(nowMs)
			if info.endMsNonSecret then
				local left = (info.endMsNonSecret - nowMs) * 0.001
				if left > 0 then
					if timerMode ~= "off" then
						cb.timeText:SetText(FormatCastTime(info.startMsNonSecret, info.endMsNonSecret, nowMs, timerMode))
					end
					remaining = remaining + 1
				else
					cb:Hide()
					state.active[overlay] = nil
				end
			else
				remaining = remaining + 1
			end
		else
			state.active[overlay] = nil
		end
	end
	state.activeCount = remaining
	if remaining == 0 then
		state.ticker:SetScript("OnUpdate", nil)
	end
end

local function EnsureTickerRunning()
	if state.activeCount > 0 and not state.ticker:GetScript("OnUpdate") then
		state.ticker:SetScript("OnUpdate", OnTickerUpdate)
	end
end

local function RegisterActive(overlay, info)
	if not state.active[overlay] then
		state.activeCount = state.activeCount + 1
	end
	state.active[overlay] = info
	EnsureTickerRunning()
end

local function UnregisterActive(overlay)
	if state.active[overlay] then
		state.active[overlay] = nil
		state.activeCount = math.max(0, state.activeCount - 1)
		if state.activeCount == 0 then
			state.ticker:SetScript("OnUpdate", nil)
		end
	end
end

function ns.CreatePlateCastBar(overlay)
	local cb = CreateFrame("StatusBar", nil, overlay)
	cb:EnableMouse(false)
	cb:Hide()

	local importantBorder = cb:CreateTexture(nil, "BACKGROUND", nil, -3)
	importantBorder:SetPoint("TOPLEFT", -2, 2)
	importantBorder:SetPoint("BOTTOMRIGHT", 2, -2)
	importantBorder:SetColorTexture(1.0, 0.88, 0.26, 0.95)
	importantBorder:Hide()
	cb.importantBorder = importantBorder

	local border = cb:CreateTexture(nil, "BACKGROUND", nil, -2)
	border:SetPoint("TOPLEFT", -1, 1)
	border:SetPoint("BOTTOMRIGHT", 1, -1)
	border:SetColorTexture(0.04, 0.04, 0.05, 0.96)
	cb.border = border

	local bg = cb:CreateTexture(nil, "BACKGROUND", nil, -1)
	bg:SetAllPoints()
	bg:SetColorTexture(0.08, 0.08, 0.10, 0.88)
	cb.bg = bg

	local spark = cb:CreateTexture(nil, "OVERLAY")
	spark:SetTexture(ns.MEDIA.spark)
	spark:SetBlendMode("ADD")
	spark:SetSize(10, 18)
	spark:SetPoint("CENTER", cb:GetStatusBarTexture() or cb, "RIGHT", 0, 0)
	cb.spark = spark

	local iconBox = CreateFrame("Frame", nil, cb)
	iconBox:EnableMouse(false)
	local iconBg = iconBox:CreateTexture(nil, "BACKGROUND")
	iconBg:SetAllPoints()
	iconBg:SetColorTexture(0.04, 0.04, 0.05, 0.96)
	local icon = iconBox:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cb.iconBox = iconBox
	cb.iconBg = iconBg
	cb.icon = icon

	local shield = iconBox:CreateTexture(nil, "OVERLAY")
	shield:SetTexture(ns.MEDIA.shield)
	shield:SetPoint("CENTER", iconBox, "CENTER", 0, 0)
	shield:SetAlpha(0)
	cb.shield = shield

	local timeText = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	timeText:SetPoint("RIGHT", cb, "RIGHT", -3, 0)
	timeText:SetJustifyH("RIGHT")
	cb.timeText = timeText

	local spellText = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	spellText:SetPoint("LEFT", cb, "LEFT", 4, 0)
	spellText:SetPoint("RIGHT", timeText, "LEFT", -4, 0)
	spellText:SetJustifyH("LEFT")
	spellText:SetWordWrap(false)
	cb.spellText = spellText

	local targetText = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	targetText:SetPoint("TOPRIGHT", cb, "BOTTOMRIGHT", -1, -1)
	targetText:SetJustifyH("RIGHT")
	targetText:SetTextColor(0.92, 0.86, 0.68)
	cb.targetText = targetText

	overlay.castBar = cb
	ns.StylePlateCastBar(overlay)
	return cb
end

function ns.StylePlateCastBar(overlay)
	local cb = overlay.castBar
	local db = ns.db
	if not (cb and db) then return end
	SyncColors()

	local h = ns.Clamp(db.castHeight or 11, 6, 26)
	local iconSz = h + 4
	local side = db.castIconSide or "left"
	local wDelta = ns.Clamp(db.castWidthDelta or 0, -40, 80)
	local yOff = ns.Clamp(db.castOffsetY or -2, -20, 10)
	local leftPad = (side == "left") and (iconSz + 2) or 0
	local rightPad = (side == "right") and -(iconSz + 2) or 0

	cb:ClearAllPoints()
	cb:SetPoint("TOPLEFT", overlay.healthBar, "BOTTOMLEFT", leftPad - math.floor(wDelta * 0.5), yOff)
	cb:SetPoint("TOPRIGHT", overlay.healthBar, "BOTTOMRIGHT", rightPad + math.floor(wDelta * 0.5), yOff)
	cb:SetHeight(h)

	local texKey = db.castBarTexture or db.barTexture
	cb:SetStatusBarTexture(ns.GetBarTexture(texKey))
	local tex = cb:GetStatusBarTexture()
	if tex then
		cb.spark:ClearAllPoints()
		cb.spark:SetSize(10, h + 8)
		cb.spark:SetPoint("CENTER", tex, "RIGHT", 0, 0)
	end

	local impCol = db.colors.castImportant or { 1.0, 0.88, 0.26 }
	cb.importantBorder:SetColorTexture(impCol[1], impCol[2], impCol[3], 0.95)
	local brdCol = db.colors.barBorder or { 0.04, 0.04, 0.05 }
	cb.border:SetColorTexture(brdCol[1], brdCol[2], brdCol[3], 0.96)
	if cb.iconBg then
		cb.iconBg:SetColorTexture(brdCol[1], brdCol[2], brdCol[3], 0.96)
	end
	local cbg = db.colors.castBg or { 0.08, 0.08, 0.10 }
	cb.bg:SetColorTexture(cbg[1], cbg[2], cbg[3], 0.88)
	cb.bg:SetVertexColor(1, 1, 1, 1)

	cb.iconBox:ClearAllPoints()
	cb.iconBox:SetSize(iconSz, iconSz)
	if side == "left" then
		cb.iconBox:SetPoint("RIGHT", cb, "LEFT", -2, 0)
		cb.iconBox:Show()
	elseif side == "right" then
		cb.iconBox:SetPoint("LEFT", cb, "RIGHT", 2, 0)
		cb.iconBox:Show()
	else
		cb.iconBox:Hide()
	end
	cb.shield:SetSize(iconSz + 4, iconSz + 4)

	ns.ApplyFont(cb.spellText, db.font, db.castFontSize or 9, db.fontOutline, db.fontShadow)
	ns.ApplyFont(cb.timeText, db.font, db.castFontSize or 9, db.fontOutline, db.fontShadow)
	ns.ApplyFont(cb.targetText, db.font, math.max(8, (db.castFontSize or 9) - 1), db.fontOutline, db.fontShadow)
	local ctCol = db.colors.castText or { 1.0, 1.0, 1.0 }
	cb.spellText:SetTextColor(ctCol[1], ctCol[2], ctCol[3])
	cb.timeText:SetTextColor(ctCol[1], ctCol[2], ctCol[3])

	cb.timeText:SetShown((db.castTimerMode or "remaining") ~= "off")
	if not db.castShowTarget then
		cb.targetText:Hide()
	end
end

function ns.ClearPlateCast(overlay)
	UnregisterActive(overlay)
	local cb = overlay.castBar
	if cb then
		SyncColors()
		cb:SetAlpha(1)
		cb:SetReverseFill(false)
		local tr, tg, tb = state.trackColor:GetRGB()
		cb.bg:SetColorTexture(tr, tg, tb, 0.88)
		cb.bg:SetVertexColor(1, 1, 1, 1)
		cb.importantBorder:Hide()
		cb.shield:SetAlpha(0)
		cb.targetText:SetText("")
		cb.targetText:Hide()
		local tex = cb:GetStatusBarTexture()
		if tex then
			cb.spark:ClearAllPoints()
			cb.spark:SetPoint("CENTER", tex, "RIGHT", 0, 0)
		end
		cb:Hide()
	end
end

function ns.UpdatePlateCast(overlay, unit, event)
	local cb = overlay.castBar
	local db = ns.db
	if not (cb and db and unit) then return end
	if not db.castEnabled or overlay.nameOnly or overlay.hiddenUnit then
		ns.ClearPlateCast(overlay)
		return
	end
	if db.castHideFriendly and overlay.isFriend then
		ns.ClearPlateCast(overlay)
		return
	end
	if db.castTargetOnly and not overlay.isTarget then
		ns.ClearPlateCast(overlay)
		return
	end

	if event == "UNIT_SPELLCAST_INTERRUPTED" then
		if cb:IsShown() then
			cb:SetAlpha(1)
			cb:SetReverseFill(false)
			cb:SetMinMaxValues(0, 1)
			cb:SetValue(1)
			local tr, tg, tb = state.trackColor:GetRGB()
			cb.bg:SetColorTexture(tr, tg, tb, 0.88)
			cb.bg:SetVertexColor(1, 1, 1, 1)
			local tex = cb:GetStatusBarTexture()
			if tex then tex:SetVertexColor(0.88, 0.16, 0.16, 1) end
			cb.importantBorder:Hide()
			cb.shield:SetAlpha(0)
			cb.targetText:SetText("")
			cb.targetText:Hide()
			cb.spellText:SetText("Interrupted")
			cb.timeText:SetText("")
			cb.spark:Hide()
			RegisterActive(overlay, { flashTimer = 0.35 })
		end
		return
	end

	if state.active[overlay] and state.active[overlay].flashTimer then
		if event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" or event == "UNIT_SPELLCAST_FAILED" then
			return
		end
	end

	local name, _, texture, startTimeMS, endTimeMS, _, _, notInterruptible, spellID = UnitCastingInfo(unit)
	local isChannel = false
	if name == nil then
		name, _, texture, startTimeMS, endTimeMS, _, notInterruptible, spellID = UnitChannelInfo(unit)
		isChannel = (name ~= nil)
	end

	if name == nil or startTimeMS == nil or endTimeMS == nil then
		ns.ClearPlateCast(overlay)
		return
	end

	SyncColors()
	cb:SetAlpha(1)
	cb:SetReverseFill(isChannel)
	cb:SetMinMaxValues(startTimeMS, endTimeMS)
	cb:SetValue(GetTime() * 1000)

	cb.icon:SetTexture(texture)
	cb.spellText:SetText(name)
	cb.spark:SetShown(db.castShowSpark ~= false)

	-- Important spell border glow (when spellID is non-secret)
	local isImportant = false
	if db.castImportantGlow and ns.IsNotSecret(spellID) and C_Spell and C_Spell.IsSpellImportant then
		isImportant = C_Spell.IsSpellImportant(spellID) == true
	end
	cb.importantBorder:SetShown(isImportant)

	-- Custom per-spell cast color override (Plater signature feature)
	local activeCol = isChannel and state.chanColor or state.intColor
	local customCol = ns.GetCustomCastColor(spellID, name)
	if customCol then
		state.customColor:SetRGBA(customCol[1] or 0.94, customCol[2] or 0.68, customCol[3] or 0.16, 1)
		activeCol = state.customColor
	end

	local tex = cb:GetStatusBarTexture()
	if isChannel then
		cb.bg:SetTexture(ns.GetBarTexture(db.castBarTexture or db.barTexture))
		if cb.bg.SetVertexColorFromBoolean then
			cb.bg:SetVertexColorFromBoolean(notInterruptible, state.unintColor, activeCol)
		else
			cb.bg:SetVertexColor(activeCol:GetRGB())
		end
		if tex then
			tex:SetVertexColor(state.trackColor:GetRGBA())
			cb.spark:ClearAllPoints()
			cb.spark:SetPoint("CENTER", tex, "LEFT", 0, 0)
		end
	else
		local tr, tg, tb = state.trackColor:GetRGB()
		cb.bg:SetColorTexture(tr, tg, tb, 0.88)
		cb.bg:SetVertexColor(1, 1, 1, 1)
		if tex and tex.SetVertexColorFromBoolean then
			tex:SetVertexColorFromBoolean(notInterruptible, state.unintColor, activeCol)
		elseif tex then
			tex:SetVertexColor(activeCol:GetRGB())
		end
		if tex then
			cb.spark:ClearAllPoints()
			cb.spark:SetPoint("CENTER", tex, "RIGHT", 0, 0)
		end
	end

	if cb.shield.SetAlphaFromBoolean then
		cb.shield:SetAlphaFromBoolean(notInterruptible, 1, 0)
	else
		cb.shield:SetAlpha(0)
	end

	local startNonSecret = ns.IsNotSecret(startTimeMS) and startTimeMS or nil
	local endNonSecret = ns.IsNotSecret(endTimeMS) and endTimeMS or nil
	local timerMode = db.castTimerMode or "remaining"
	if endNonSecret and timerMode ~= "off" then
		cb.timeText:SetText(FormatCastTime(startNonSecret, endNonSecret, GetTime() * 1000, timerMode))
	else
		cb.timeText:SetText("")
	end

	if db.castShowTarget then
		local shownTarget = false
		if UnitShouldDisplaySpellTargetName and UnitSpellTargetName and UnitShouldDisplaySpellTargetName(unit) then
			local stName = UnitSpellTargetName(unit)
			if stName ~= nil then
				cb.targetText:SetText(stName)
				cb.targetText:Show()
				shownTarget = true
			end
		end
		if not shownTarget then
			local targetUnit = unit .. "target"
			if UnitExists(targetUnit) then
				local tName = UnitName(targetUnit)
				if tName ~= nil then
					cb.targetText:SetText(tName)
					cb.targetText:Show()
					shownTarget = true
				end
			end
		end
		if not shownTarget then
			cb.targetText:SetText("")
			cb.targetText:Hide()
		end
	else
		cb.targetText:Hide()
	end

	cb:Show()
	RegisterActive(overlay, { startMsNonSecret = startNonSecret, endMsNonSecret = endNonSecret })
end
