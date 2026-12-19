-- daves_plater / Plates.lua
-- Full Plater-parity nameplate lifecycle, per-unit-type layouts (Enemy NPC / Enemy Player /
-- Friendly NPC / Friendly Player), cutaway damage trail, Target/Focus/Mouseover indicators,
-- taint-free Blizzard UnitFrame suppression with pool-safe restore, and complete Forever CVar sync.

local _, ns = ...

local state = {
	overlays = {},       -- [namePlateFrameBase] = overlay
	unitToPlate = {},    -- [unitToken] = namePlateFrameBase
	pool = {},
	hooked = false,
	cutawayPending = {}, -- [overlay] = flushTime
	cutawayCount = 0,
	hoveredOverlay = nil,
	hoverAccum = 0,
	ticker = CreateFrame("Frame"),
}

local function SyncOverlayFrameLevels(overlay)
	local base = overlay:GetFrameLevel()
	overlay.cutaway:SetFrameLevel(base + 1)
	overlay.healthBar:SetFrameLevel(base + 2)
	overlay.predClip:SetFrameLevel(base + 3)
	overlay.textOverlay:SetFrameLevel(base + 5)
end

local function CancelCutaway(overlay)
	if state.cutawayPending[overlay] then
		state.cutawayPending[overlay] = nil
		state.cutawayCount = math.max(0, state.cutawayCount - 1)
	end
end

local function UpdatePlateTicker(self, elapsed)
	local now = GetTime()

	-- 1. Delayed cutaway decay (0.16s after HP drop, 100% secret-safe)
	if state.cutawayCount > 0 then
		local smoothEnum = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
		for overlay, dueAt in pairs(state.cutawayPending) do
			if now >= dueAt then
				state.cutawayPending[overlay] = nil
				state.cutawayCount = math.max(0, state.cutawayCount - 1)
				if overlay:IsShown() and overlay.unit and UnitExists(overlay.unit) and not overlay.nameOnly then
					overlay.cutaway:SetMinMaxValues(0, UnitHealthMax(overlay.unit))
					if smoothEnum ~= nil then
						overlay.cutaway:SetValue(UnitHealth(overlay.unit), smoothEnum)
					else
						overlay.cutaway:SetValue(UnitHealth(overlay.unit))
					end
				end
			end
		end
	end

	-- 2. Mouseover exit watcher (clears hoverGlow when cursor leaves a plate into world/UI)
	local hov = state.hoveredOverlay
	if hov then
		state.hoverAccum = state.hoverAccum + elapsed
		if state.hoverAccum >= 0.08 then
			state.hoverAccum = 0
			local stillHovered = false
			if hov:IsShown() and hov.unit and UnitExists("mouseover") then
				local same = UnitIsUnit(hov.unit, "mouseover")
				if ns.IsNotSecret(same) and same then
					stillHovered = true
				end
			end
			if not stillHovered then
				hov.isMouseover = false
				state.hoveredOverlay = nil
				if ns.RefreshPlateBorders then ns.RefreshPlateBorders(hov, hov.unit) end
			end
		end
	end

	if state.cutawayCount == 0 and state.hoveredOverlay == nil then
		self:SetScript("OnUpdate", nil)
	end
end

local function EnsurePlateTicker()
	if (state.cutawayCount > 0 or state.hoveredOverlay ~= nil) and not state.ticker:GetScript("OnUpdate") then
		state.ticker:SetScript("OnUpdate", UpdatePlateTicker)
	end
end

---------------------------------------------------------------------------
-- Unit / Plate Eligibility & Taint-Free Blizzard UnitFrame Suppression
---------------------------------------------------------------------------
local function ShouldHandlePlate(plate, unit)
	if not (plate and unit) then return false end
	if plate:IsForbidden() then return false end
	if UnitIsGameObject and UnitIsGameObject(unit) then return false end
	if UnitNameplateShowsWidgetsOnly and UnitNameplateShowsWidgetsOnly(unit) then return false end
	local isPlayerUnit = UnitIsUnit(unit, "player")
	if ns.IsNotSecret(isPlayerUnit) and isPlayerUnit then return false end
	return true
end

local function SuppressUnitFrame(uf, overlay)
	if not uf or (uf.IsForbidden and uf:IsForbidden()) then return end
	uf:SetAlpha(0)
	if uf.selectionHighlight then
		uf.selectionHighlight:SetAlpha(0)
	end
	if overlay then
		overlay.suppressedUF = uf
	end
end

local function RestoreUnitFrame(uf)
	if not uf or (uf.IsForbidden and uf:IsForbidden()) then return end
	uf:SetAlpha(1)
	if uf.selectionHighlight then
		uf.selectionHighlight:SetAlpha(1)
	end
end

---------------------------------------------------------------------------
-- Overlay Construction & Pooling
---------------------------------------------------------------------------
local function CreateOverlay()
	local f = CreateFrame("Frame", nil, UIParent)
	f:EnableMouse(false)

	-- Highlight border (Target brass / Focus violet / Threat border mode)
	local hiBorder = f:CreateTexture(nil, "BACKGROUND", nil, -3)
	hiBorder:SetPoint("TOPLEFT", -2, 2)
	hiBorder:SetPoint("BOTTOMRIGHT", 2, -2)
	hiBorder:Hide()
	f.hiBorder = hiBorder

	-- Outer bar border (1px / 2px / brass)
	local border = f:CreateTexture(nil, "BACKGROUND", nil, -2)
	border:SetPoint("TOPLEFT", -1, 1)
	border:SetPoint("BOTTOMRIGHT", 1, -1)
	border:SetColorTexture(0.03, 0.03, 0.04, 0.96)
	f.border = border

	-- Health bar background
	local hbBg = f:CreateTexture(nil, "BACKGROUND", nil, -1)
	hbBg:SetAllPoints(f)
	hbBg:SetColorTexture(0.06, 0.06, 0.08, 0.88)
	f.healthBg = hbBg

	-- Plater-style Damage Cutaway / Loss Trail bar (slow smooth decay behind main HP bar)
	local cutaway = CreateFrame("StatusBar", nil, f)
	cutaway:SetAllPoints(f)
	cutaway:EnableMouse(false)
	cutaway:SetStatusBarTexture(ns.MEDIA.bar_flat)
	cutaway:SetStatusBarColor(0.96, 0.92, 0.84, 0.72)
	f.cutaway = cutaway

	-- Main health StatusBar
	local hb = CreateFrame("StatusBar", nil, f)
	hb:SetAllPoints(f)
	hb:EnableMouse(false)
	f.healthBar = hb

	-- Clip container for incoming heals & absorbs (zero secret math)
	local predClip = CreateFrame("Frame", nil, hb)
	predClip:SetAllPoints(hb)
	predClip:SetClipsChildren(true)
	predClip:EnableMouse(false)
	f.predClip = predClip

	local healBar = CreateFrame("StatusBar", nil, predClip)
	healBar:EnableMouse(false)
	healBar:SetStatusBarTexture(ns.MEDIA.bar_flat)
	healBar:SetStatusBarColor(0.18, 0.82, 0.56, 0.50)
	f.healBar = healBar

	local absorbBar = CreateFrame("StatusBar", nil, predClip)
	absorbBar:EnableMouse(false)
	absorbBar:SetStatusBarTexture(ns.MEDIA.bar_flat)
	absorbBar:SetStatusBarColor(0.75, 0.88, 1.00, 0.55)
	f.absorbBar = absorbBar

	-- Execute glow overlay (secret-safe Step curve alpha) + threshold tick
	local execGlow = hb:CreateTexture(nil, "ARTWORK", nil, 2)
	execGlow:SetAllPoints(hb)
	execGlow:SetTexture(ns.MEDIA.bar_gloss)
	execGlow:SetBlendMode("ADD")
	execGlow:SetAlpha(0)
	f.execGlow = execGlow

	local execTick = hb:CreateTexture(nil, "OVERLAY", nil, 2)
	execTick:SetWidth(1)
	execTick:SetColorTexture(0.98, 0.82, 0.34, 0.72)
	execTick:Hide()
	f.execTick = execTick

	-- Target / Mouseover subtle highlight sheen
	local hoverGlow = hb:CreateTexture(nil, "OVERLAY", nil, 1)
	hoverGlow:SetAllPoints(hb)
	hoverGlow:SetColorTexture(1, 0.96, 0.84, 0.24)
	hoverGlow:SetBlendMode("ADD")
	hoverGlow:Hide()
	f.hoverGlow = hoverGlow

	-- Target chevrons flanking the bar
	local arrowL = f:CreateTexture(nil, "OVERLAY", nil, 3)
	arrowL:SetTexture(ns.MEDIA.arrow_left)
	arrowL:SetPoint("RIGHT", f, "LEFT", -3, 0)
	arrowL:Hide()
	f.arrowL = arrowL

	local arrowR = f:CreateTexture(nil, "OVERLAY", nil, 3)
	arrowR:SetTexture(ns.MEDIA.arrow_right)
	arrowR:SetPoint("LEFT", f, "RIGHT", 3, 0)
	arrowR:Hide()
	f.arrowR = arrowR

	-- Text & badge overlay kept above health bar
	local textOverlay = CreateFrame("Frame", nil, f)
	textOverlay:SetAllPoints(f)
	textOverlay:EnableMouse(false)
	f.textOverlay = textOverlay

	local nameFS = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	nameFS:SetJustifyH("CENTER")
	nameFS:SetWordWrap(false)
	f.nameText = nameFS

	local guildFS = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	guildFS:SetPoint("TOP", nameFS, "BOTTOM", 0, -1)
	guildFS:SetJustifyH("CENTER")
	guildFS:SetWordWrap(false)
	guildFS:SetTextColor(0.76, 0.78, 0.84)
	guildFS:Hide()
	f.guildText = guildFS

	local levelFS = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	levelFS:SetPoint("LEFT", f, "LEFT", 3, 0)
	levelFS:SetJustifyH("LEFT")
	f.levelText = levelFS

	local hpFS = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hpFS:SetJustifyH("RIGHT")
	f.hpText = hpFS

	local crest = textOverlay:CreateTexture(nil, "OVERLAY", nil, 4)
	crest:SetSize(16, 16)
	crest:Hide()
	f.crest = crest

	local quest = textOverlay:CreateTexture(nil, "OVERLAY", nil, 4)
	quest:SetTexture(ns.MEDIA.quest)
	quest:SetSize(15, 15)
	quest:Hide()
	f.quest = quest

	local raid = textOverlay:CreateTexture(nil, "OVERLAY", nil, 5)
	raid:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	raid:SetSize(20, 20)
	raid:Hide()
	f.raidIcon = raid

	local auraHolder = CreateFrame("Frame", nil, f)
	auraHolder:EnableMouse(false)
	auraHolder:SetSize(148, 1)
	f.auraHolder = auraHolder

	ns.CreatePlateCastBar(f)

	if PixelUtil and PixelUtil.SetRoundLayoutToNearestPixelRecursively then
		PixelUtil.SetRoundLayoutToNearestPixelRecursively(f, true)
	end

	-- Initialize secure CustomAuraContainer AFTER recursive PixelUtil walk
	if ns.InitPlateAuras then
		ns.InitPlateAuras(f)
	end

	return f
end

local function AcquireOverlay(plate)
	local n = #state.pool
	local f
	if n > 0 then
		f = state.pool[n]
		state.pool[n] = nil
	else
		f = CreateOverlay()
	end
	f:SetParent(plate)
	f:ClearAllPoints()
	f:SetPoint("CENTER", plate, "CENTER", 0, 0)
	f:SetScale(1)
	f:SetAlpha(1)
	f.unit = nil
	f.isFriend = false
	f.isPlayer = false
	f.isMinion = false
	f.isTarget = false
	f.isFocus = false
	f.isMouseover = false
	f.nameOnly = false
	f.hiddenUnit = false
	f.baseW = 148
	f.baseH = 14
	f:Show()
	return f
end

local function ReleaseOverlay(overlay)
	if not overlay then return end
	CancelCutaway(overlay)
	if state.hoveredOverlay == overlay then
		state.hoveredOverlay = nil
	end
	ns.ClearPlateAuras(overlay)
	ns.ClearPlateCast(overlay)
	if overlay.suppressedUF then
		RestoreUnitFrame(overlay.suppressedUF)
		overlay.suppressedUF = nil
	end
	overlay.unit = nil
	overlay.nameText:SetText("")
	overlay.guildText:SetText("")
	overlay.guildText:Hide()
	overlay.levelText:SetText("")
	overlay.hpText:SetText("")
	overlay.cutaway:SetValue(0)
	overlay.healBar:SetValue(0)
	overlay.healBar:Hide()
	overlay.absorbBar:SetValue(0)
	overlay.absorbBar:Hide()
	overlay.hiBorder:Hide()
	overlay.hoverGlow:Hide()
	overlay.arrowL:Hide()
	overlay.arrowR:Hide()
	overlay.crest:Hide()
	overlay.quest:Hide()
	overlay.raidIcon:Hide()
	overlay.raidIcon:SetTexCoord(0, 1, 0, 1)
	overlay.execGlow:SetAlpha(0)
	overlay.execTick:Hide()
	overlay:ClearAllPoints()
	overlay:Hide()
	overlay:SetParent(UIParent)
	state.pool[#state.pool + 1] = overlay
end

---------------------------------------------------------------------------
-- Unit-Type Dimensions & Styling
---------------------------------------------------------------------------
local function ComputeUnitLayout(overlay)
	local db = ns.db
	local w, h, nameSz, hpSz
	if overlay.isFriend then
		if overlay.isPlayer then
			w, h = db.friendlyPlayer.width or 136, db.friendlyPlayer.height or 11
			nameSz, hpSz = db.friendlyPlayer.nameSize or 11, 9
		else
			w, h = db.friendlyNpc.width or 132, db.friendlyNpc.height or 10
			nameSz, hpSz = db.friendlyNpc.nameSize or 11, 9
		end
	elseif overlay.isPlayer then
		w, h = db.enemyPlayer.width or 152, db.enemyPlayer.height or 15
		nameSz, hpSz = db.enemyPlayer.nameSize or 11, db.enemyPlayer.healthTextSize or 10
	else
		w, h = db.enemyNpc.width or 148, db.enemyNpc.height or 14
		if overlay.isMinion then
			local ms = ns.Clamp(db.enemyNpc.minionScale or 0.78, 0.5, 1.0)
			w = math.floor(w * ms + 0.5)
			h = math.max(6, math.floor(h * ms + 0.5))
		end
		nameSz, hpSz = db.enemyNpc.nameSize or 11, db.enemyNpc.healthTextSize or 10
	end
	overlay.baseW = ns.Clamp(w, 64, 280)
	overlay.baseH = ns.Clamp(h, 6, 36)
	return overlay.baseW, overlay.baseH, nameSz, hpSz
end

local RAID_ICON_ROWS, RAID_ICON_COLS = 4, 4

local function PositionSideBadges(overlay)
	local db = ns.db
	if not (overlay and db) then return end

	overlay.crest:ClearAllPoints()
	if overlay.arrowL:IsShown() then
		overlay.crest:SetPoint("RIGHT", overlay.arrowL, "LEFT", -1, 0)
	else
		overlay.crest:SetPoint("RIGHT", overlay, "LEFT", -2, 0)
	end

	overlay.quest:ClearAllPoints()
	if overlay.arrowR:IsShown() then
		overlay.quest:SetPoint("LEFT", overlay.arrowR, "RIGHT", 1, 0)
	else
		overlay.quest:SetPoint("LEFT", overlay, "RIGHT", 2, 0)
	end

	local rSz = ns.Clamp(db.enemyNpc.raidIconSize or 20, 12, 34)
	overlay.raidIcon:SetSize(rSz, rSz)
	overlay.raidIcon:ClearAllPoints()
	local rPos = db.enemyNpc.raidIconPos or "top"
	if rPos == "left" then
		local leftAnchor = overlay.crest:IsShown() and overlay.crest or (overlay.arrowL:IsShown() and overlay.arrowL or overlay)
		local gap = (leftAnchor == overlay) and -4 or -2
		overlay.raidIcon:SetPoint("RIGHT", leftAnchor, "LEFT", gap, 0)
	elseif rPos == "right" then
		local rightAnchor = overlay.quest:IsShown() and overlay.quest or (overlay.arrowR:IsShown() and overlay.arrowR or overlay)
		local gap = (rightAnchor == overlay) and 4 or 2
		overlay.raidIcon:SetPoint("LEFT", rightAnchor, "RIGHT", gap, 0)
	else
		local npos = db.enemyNpc.namePos or "top"
		local topAnchor = (overlay.nameOnly or npos == "top") and overlay.nameText or overlay
		local rY = (db.aurasEnabled and db.auraAnchor ~= "bottom" and not overlay.nameOnly) and ((db.auraHeight or 18) + 8) or 4
		overlay.raidIcon:SetPoint("BOTTOM", topAnchor, "TOP", 0, rY)
	end
end

function ns.StyleOverlay(overlay)
	local db = ns.db
	if not (overlay and db) then return end

	local w, h, nameSz, hpSz = ComputeUnitLayout(overlay)
	local curH = overlay.isTarget and (h + ns.Clamp(db.targetHeightBoost or 0, 0, 12)) or h
	overlay:SetSize(w, curH)

	-- Border style (1px / 2px / brass) + user-configurable border color
	local bPad = (db.borderStyle == "2px") and 2 or 1
	overlay.border:ClearAllPoints()
	overlay.border:SetPoint("TOPLEFT", -bPad, bPad)
	overlay.border:SetPoint("BOTTOMRIGHT", bPad, -bPad)
	local brdCol = db.colors.barBorder or ((db.borderStyle == "brass") and { 0.76, 0.58, 0.22 } or { 0.03, 0.03, 0.04 })
	overlay.border:SetColorTexture(brdCol[1], brdCol[2], brdCol[3], 0.96)

	local hiPad = bPad + 1
	overlay.hiBorder:ClearAllPoints()
	overlay.hiBorder:SetPoint("TOPLEFT", -hiPad, hiPad)
	overlay.hiBorder:SetPoint("BOTTOMRIGHT", hiPad, -hiPad)

	local bgc = db.colors.barBg or { 0.06, 0.06, 0.08 }
	overlay.healthBg:SetColorTexture(bgc[1], bgc[2], bgc[3], ns.Clamp(db.barBgAlpha or 0.88, 0.15, 1.0))

	local cutCol = db.colors.cutaway or { 0.96, 0.92, 0.84 }
	overlay.cutaway:SetStatusBarColor(cutCol[1], cutCol[2], cutCol[3], 0.72)
	overlay.cutaway:SetShown(db.cutawayEnabled == true and not overlay.nameOnly)

	local healCol = db.colors.healPred or { 0.18, 0.82, 0.56 }
	overlay.healBar:SetStatusBarColor(healCol[1], healCol[2], healCol[3], 0.50)
	local absCol = db.colors.absorbShield or { 0.75, 0.88, 1.00 }
	overlay.absorbBar:SetStatusBarColor(absCol[1], absCol[2], absCol[3], 0.55)

	overlay.healthBar:SetStatusBarTexture(ns.GetBarTexture(db.barTexture))
	local fillTex = overlay.healthBar:GetStatusBarTexture()
	if fillTex then
		overlay.healBar:ClearAllPoints()
		overlay.healBar:SetPoint("TOPLEFT", fillTex, "TOPRIGHT", 0, 0)
		overlay.healBar:SetPoint("BOTTOMLEFT", fillTex, "BOTTOMRIGHT", 0, 0)
		overlay.healBar:SetWidth(w)

		local healTex = overlay.healBar:GetStatusBarTexture() or fillTex
		overlay.absorbBar:ClearAllPoints()
		overlay.absorbBar:SetPoint("TOPLEFT", healTex, "TOPRIGHT", 0, 0)
		overlay.absorbBar:SetPoint("BOTTOMLEFT", healTex, "BOTTOMRIGHT", 0, 0)
		overlay.absorbBar:SetWidth(w)
	end

	local ec = db.colors.executeGlow or { 1.0, 0.34, 0.08 }
	overlay.execGlow:SetVertexColor(ec[1], ec[2], ec[3], 1)

	local tickX = math.floor(w * (ns.Clamp(db.executePercent or 20, 5, 50) / 100.0) + 0.5)
	overlay.execTick:ClearAllPoints()
	overlay.execTick:SetPoint("TOPLEFT", overlay.healthBar, "TOPLEFT", tickX, 0)
	overlay.execTick:SetPoint("BOTTOMLEFT", overlay.healthBar, "BOTTOMLEFT", tickX, 0)

	local arrowSz = ns.Clamp(curH + 2, 12, 22)
	overlay.arrowL:SetSize(arrowSz, arrowSz)
	overlay.arrowR:SetSize(arrowSz, arrowSz)

	ns.ApplyFont(overlay.nameText, db.font, nameSz, db.fontOutline, db.fontShadow)
	ns.ApplyFont(overlay.guildText, db.font, math.max(8, nameSz - 2), db.fontOutline, db.fontShadow)
	ns.ApplyFont(overlay.levelText, db.font, db.enemyNpc.levelSize or 10, db.fontOutline, db.fontShadow)
	ns.ApplyFont(overlay.hpText, db.font, hpSz, db.fontOutline, db.fontShadow)

	local hpCol = db.colors.hpText or { 1.00, 1.00, 1.00 }
	overlay.hpText:SetTextColor(hpCol[1], hpCol[2], hpCol[3])
	local gCol = db.colors.guildText or { 0.76, 0.78, 0.84 }
	overlay.guildText:SetTextColor(gCol[1], gCol[2], gCol[3])

	local npos = db.enemyNpc.namePos or "top"
	if (not overlay.nameOnly) and (npos == "inside_left" or npos == "inside_center") then
		overlay.nameText:SetWidth(math.max(40, w - 8))
	else
		overlay.nameText:SetWidth(w + 64)
	end

	-- Health text position (right / center / left)
	local hpPos = db.enemyNpc.healthTextPos or "right"
	overlay.hpText:ClearAllPoints()
	if hpPos == "center" then
		overlay.hpText:SetPoint("CENTER", overlay, "CENTER", 0, 0)
		overlay.hpText:SetJustifyH("CENTER")
	elseif hpPos == "left" then
		overlay.hpText:SetPoint("LEFT", overlay, "LEFT", 3, 0)
		overlay.hpText:SetJustifyH("LEFT")
	else
		overlay.hpText:SetPoint("RIGHT", overlay, "RIGHT", -3, 0)
		overlay.hpText:SetJustifyH("RIGHT")
	end

	local topAnchor = (overlay.nameOnly or npos == "top") and overlay.nameText or overlay

	-- Aura holder anchor & width (matches nameplate bar width for left/center/right growth)
	overlay.auraHolder:SetSize(w, 1)
	overlay.auraHolder:ClearAllPoints()
	if db.auraAnchor == "bottom" then
		overlay.auraHolder:SetPoint("TOP", overlay, "BOTTOM", 0, -(db.castHeight or 11) - 6)
	else
		overlay.auraHolder:SetPoint("BOTTOM", topAnchor, "TOP", 0, 4)
	end

	-- Side badges & raid icon size/position (clears target arrows, crest, quest badge, and top aura row)
	PositionSideBadges(overlay)

	SyncOverlayFrameLevels(overlay)
	ns.StylePlateCastBar(overlay)
end

---------------------------------------------------------------------------
-- Unit Data Updates
---------------------------------------------------------------------------
local function UpdateHealthAndPrediction(overlay, unit, immediate)
	if overlay.nameOnly or overlay.hiddenUnit then return end
	local db = ns.db
	local immEnum = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
	local smoothEnum = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
	local interp = (immediate or not db.smoothBars) and immEnum or smoothEnum

	local maxHP = UnitHealthMax(unit)
	local curHP = UnitHealth(unit)

	overlay.healthBar:SetMinMaxValues(0, maxHP)
	if interp ~= nil then
		overlay.healthBar:SetValue(curHP, interp)
	else
		overlay.healthBar:SetValue(curHP)
	end

	-- Plater cutaway trail bar: immediate snap on attach, 0.16s delayed smooth decay on hits
	if db.cutawayEnabled then
		overlay.cutaway:SetMinMaxValues(0, maxHP)
		if immediate then
			CancelCutaway(overlay)
			if immEnum ~= nil then
				overlay.cutaway:SetValue(curHP, immEnum)
			else
				overlay.cutaway:SetValue(curHP)
			end
		else
			if not state.cutawayPending[overlay] then
				state.cutawayCount = state.cutawayCount + 1
			end
			state.cutawayPending[overlay] = GetTime() + 0.16
			EnsurePlateTicker()
		end
		overlay.cutaway:Show()
	else
		CancelCutaway(overlay)
		overlay.cutaway:Hide()
	end

	if db.showHealAbsorb then
		overlay.healBar:SetMinMaxValues(0, maxHP)
		local incHeal = UnitGetIncomingHeals(unit)
		if incHeal == nil then
			overlay.healBar:SetValue(0)
		else
			overlay.healBar:SetValue(incHeal)
		end
		overlay.healBar:Show()

		overlay.absorbBar:SetMinMaxValues(0, maxHP)
		local absVal = UnitGetTotalAbsorbs(unit)
		if absVal == nil then
			overlay.absorbBar:SetValue(0)
		else
			overlay.absorbBar:SetValue(absVal)
		end
		overlay.absorbBar:Show()
	else
		overlay.healBar:Hide()
		overlay.absorbBar:Hide()
	end

	-- Secret-safe health text formatting
	local mode = overlay.isPlayer and (db.enemyPlayer.healthTextMode or "percent") or (db.enemyNpc.healthTextMode or "percent")
	if mode == "off" then
		overlay.hpText:SetText("")
	elseif mode == "percent" and CurveConstants and CurveConstants.ScaleTo100 then
		overlay.hpText:SetFormattedText("%.0f%%", UnitHealthPercent(unit, false, CurveConstants.ScaleTo100))
	elseif mode == "short" then
		overlay.hpText:SetText(AbbreviateNumbers(curHP))
	elseif mode == "both" and CurveConstants and CurveConstants.ScaleTo100 then
		overlay.hpText:SetFormattedText("%s  %.0f%%", AbbreviateNumbers(curHP), UnitHealthPercent(unit, false, CurveConstants.ScaleTo100))
	elseif mode == "missing" and UnitHealthMissing then
		overlay.hpText:SetText(AbbreviateNumbers(UnitHealthMissing(unit)))
	else
		overlay.hpText:SetText(AbbreviateNumbers(curHP))
	end

	-- Secret-safe Execute highlight via Step curve (skip dead units)
	if db.executeEnabled and (not overlay.isFriend) and (not UnitIsDeadOrGhost(unit)) then
		local curve = ns.GetExecuteCurve()
		if curve then
			overlay.execGlow:SetAlpha(UnitHealthPercent(unit, false, curve))
		else
			overlay.execGlow:SetAlpha(0)
		end
		overlay.execTick:SetShown(db.executeTick ~= false)
	else
		overlay.execGlow:SetAlpha(0)
		overlay.execTick:Hide()
	end
end

local function RefreshHighlightBorders(overlay, unit)
	local db = ns.db
	if overlay.nameOnly or overlay.hiddenUnit then
		overlay.hiBorder:Hide()
		overlay.hoverGlow:Hide()
		return
	end

	local ind = db.targetIndicator or "both"
	local wantTargetBorder = overlay.isTarget and (ind == "both" or ind == "border")
	if wantTargetBorder then
		local tc = db.colors.targetBorder or { 0.95, 0.80, 0.36 }
		overlay.hiBorder:SetColorTexture(tc[1], tc[2], tc[3], 0.96)
		overlay.hiBorder:Show()
	elseif overlay.isFocus and db.focusHighlight then
		local fc = db.colors.focusBorder or { 0.68, 0.42, 0.98 }
		overlay.hiBorder:SetColorTexture(fc[1], fc[2], fc[3], 0.95)
		overlay.hiBorder:Show()
	elseif db.threatMode == "border" and unit then
		local tr, tg, tb = ns.GetThreatColor(unit, overlay.isPlayer, overlay.isFriend)
		if tr then
			overlay.hiBorder:SetColorTexture(tr, tg, tb, 0.95)
			overlay.hiBorder:Show()
		else
			overlay.hiBorder:Hide()
		end
	else
		overlay.hiBorder:Hide()
	end

	if overlay.isTarget and ind == "glow" then
		overlay.hoverGlow:SetColorTexture(0.98, 0.84, 0.38, 0.24)
		overlay.hoverGlow:Show()
	elseif overlay.isMouseover and db.mouseoverHighlight then
		overlay.hoverGlow:SetColorTexture(1, 0.96, 0.88, ns.Clamp(db.mouseoverAlpha or 0.24, 0.05, 0.60))
		overlay.hoverGlow:Show()
	else
		overlay.hoverGlow:Hide()
	end
end
ns.RefreshPlateBorders = RefreshHighlightBorders

local function UpdateColor(overlay, unit)
	if overlay.hiddenUnit then return end
	if overlay.nameOnly then
		local nr, ng, nb = ns.GetUnitNameColor(unit, overlay.isPlayer, overlay.isFriend, true)
		overlay.nameText:SetTextColor(nr, ng, nb)
		return
	end
	local r, g, b = ns.GetUnitBarColor(unit, overlay.isPlayer, overlay.isFriend)
	overlay.healthBar:SetStatusBarColor(r, g, b)
	local nr, ng, nb = ns.GetUnitNameColor(unit, overlay.isPlayer, overlay.isFriend, false)
	overlay.nameText:SetTextColor(nr, ng, nb)
	RefreshHighlightBorders(overlay, unit)
end

local function ApplyNamePlacement(overlay, hasGuild)
	local db = ns.db
	overlay.nameText:ClearAllPoints()
	overlay.guildText:ClearAllPoints()
	if overlay.nameOnly then
		overlay.nameText:SetPoint("CENTER", overlay, "CENTER", 0, 0)
		overlay.nameText:SetJustifyH("CENTER")
		overlay.guildText:SetPoint("TOP", overlay.nameText, "BOTTOM", 0, -1)
		return
	end
	local pos = db.enemyNpc.namePos or "top"
	if pos == "inside_left" then
		overlay.nameText:SetPoint("LEFT", overlay, "LEFT", 4, 0)
		overlay.nameText:SetJustifyH("LEFT")
		overlay.guildText:SetPoint("TOP", overlay, "BOTTOM", 0, -2)
	elseif pos == "inside_center" then
		overlay.nameText:SetPoint("CENTER", overlay, "CENTER", 0, 0)
		overlay.nameText:SetJustifyH("CENTER")
		overlay.guildText:SetPoint("TOP", overlay, "BOTTOM", 0, -2)
	elseif pos == "bottom" then
		overlay.nameText:SetPoint("TOP", overlay, "BOTTOM", 0, -2)
		overlay.nameText:SetJustifyH("CENTER")
		overlay.guildText:SetPoint("TOP", overlay.nameText, "BOTTOM", 0, -1)
	else
		-- Above bar: place guild subtext cleanly above bar and lift name above guild
		if hasGuild then
			overlay.guildText:SetPoint("BOTTOM", overlay, "TOP", 0, 2)
			overlay.nameText:SetPoint("BOTTOM", overlay.guildText, "TOP", 0, 1)
		else
			overlay.nameText:SetPoint("BOTTOM", overlay, "TOP", 0, 3)
			overlay.guildText:SetPoint("TOP", overlay.nameText, "BOTTOM", 0, -1)
		end
		overlay.nameText:SetJustifyH("CENTER")
	end
end

local function UpdateQuestIcon(overlay, unit)
	if overlay.hiddenUnit or overlay.nameOnly then
		overlay.quest:Hide()
		PositionSideBadges(overlay)
		return
	end
	local db = ns.db
	local showQuest = overlay.isFriend and db.friendlyNpc.showQuestIcon or ((not overlay.isFriend) and db.enemyNpc.showQuestIcon)
	overlay.quest:SetShown(showQuest == true and ns.IsQuestUnit(unit))
	PositionSideBadges(overlay)
end

local function UpdateRaidIcon(overlay, unit)
	if overlay.hiddenUnit or not unit then
		overlay.raidIcon:Hide()
		return
	end
	if ns.db.enemyNpc.showRaidIcon then
		-- GetRaidTargetIndex is SecretReturns=true on Forever (nil if unmarked, secret 1..8 if marked);
		-- SetSpriteSheetCell accepts tainted secret cell indices directly without inspecting them.
		local idx = GetRaidTargetIndex(unit)
		if idx ~= nil then
			if overlay.raidIcon.SetSpriteSheetCell then
				overlay.raidIcon:SetSpriteSheetCell(idx, RAID_ICON_ROWS, RAID_ICON_COLS)
			elseif SetRaidTargetIconTexture then
				SetRaidTargetIconTexture(overlay.raidIcon, idx)
			end
			overlay.raidIcon:Show()
			return
		end
	end
	overlay.raidIcon:Hide()
end

local function UpdateIdentity(overlay, unit)
	local db = ns.db
	overlay.isPlayer = UnitIsPlayer(unit) == true
	overlay.isFriend = UnitIsFriend("player", unit) == true
	if overlay.isFriend and overlay.isPlayer and UnitCanAttack("player", unit) then
		overlay.isFriend = false
	end
	overlay.isMinion = (not overlay.isPlayer) and ns.IsUnitMinion(unit)

	local hiddenUnit = false
	local nameOnly = false
	if overlay.isFriend then
		local fMode = overlay.isPlayer and (db.friendlyPlayer.mode or "nameonly") or (db.friendlyNpc.mode or "nameonly")
		if fMode == "hide" then
			hiddenUnit = true
		elseif fMode == "nameonly" then
			nameOnly = true
		end
	elseif db.combatOnlyEnemies and not InCombatLockdown() then
		hiddenUnit = true
	end

	overlay.hiddenUnit = hiddenUnit
	overlay.nameOnly = nameOnly
	overlay:SetShown(not hiddenUnit)
	if hiddenUnit then
		ns.ClearPlateCast(overlay)
		ns.ClearPlateAuras(overlay)
		return
	end

	ns.StyleOverlay(overlay)

	-- Optional player guild subtext (must resolve before ApplyNamePlacement so name lifts above guild)
	local guildSub = ns.GetUnitGuildSubtext(unit, overlay.isPlayer, overlay.isFriend)
	if guildSub then
		overlay.guildText:SetText(guildSub)
		overlay.guildText:Show()
	else
		overlay.guildText:SetText("")
		overlay.guildText:Hide()
	end

	overlay.healthBar:SetShown(not nameOnly)
	overlay.healthBg:SetShown(not nameOnly)
	overlay.border:SetShown(not nameOnly)
	overlay.cutaway:SetShown((not nameOnly) and db.cutawayEnabled == true)
	ApplyNamePlacement(overlay, guildSub ~= nil)

	if nameOnly then
		overlay.hpText:SetText("")
		overlay.healBar:Hide()
		overlay.absorbBar:Hide()
		overlay.execGlow:SetAlpha(0)
		overlay.execTick:Hide()
	end

	-- Secret-safe UnitName (optionally strips "-Realm" when non-secret for players)
	local unitName = UnitName(unit)
	if unitName == nil then
		overlay.nameText:SetText("")
	elseif overlay.isPlayer and ns.IsNotSecret(unitName) then
		local hideRealm = overlay.isFriend and db.friendlyPlayer.hideRealm or ((not overlay.isFriend) and db.enemyPlayer.hideRealm)
		if hideRealm then
			overlay.nameText:SetText((unitName:gsub("%-.+$", "")))
		else
			overlay.nameText:SetText(unitName)
		end
	else
		overlay.nameText:SetText(unitName)
	end

	if not nameOnly and db.enemyNpc.showLevel and (db.enemyNpc.namePos ~= "inside_left") then
		local lvlStr, lr, lg, lb = ns.GetUnitLevelInfo(unit)
		overlay.levelText:SetText(lvlStr)
		overlay.levelText:SetTextColor(lr, lg, lb)
		overlay.levelText:SetShown(lvlStr ~= "")
	else
		overlay.levelText:Hide()
	end

	if not nameOnly and db.enemyNpc.showClassification then
		local crestKey = ns.GetUnitCrestKey(unit)
		if crestKey and ns.MEDIA[crestKey] then
			overlay.crest:SetTexture(ns.MEDIA[crestKey])
			overlay.crest:Show()
		else
			overlay.crest:Hide()
		end
	else
		overlay.crest:Hide()
	end

	UpdateQuestIcon(overlay, unit)
	UpdateRaidIcon(overlay, unit)
	UpdateColor(overlay, unit)
end

local function UpdateTargetState(overlay, unit)
	if overlay.hiddenUnit then return end
	local db = ns.db
	local hasTarget = UnitExists("target") == true
	local isTarget, isFocus, isMouseover = false, false, false
	if unit then
		if hasTarget then
			local st = UnitIsUnit(unit, "target")
			if ns.IsNotSecret(st) then isTarget = (st == true) end
		end
		if UnitExists("focus") then
			local sf = UnitIsUnit(unit, "focus")
			if ns.IsNotSecret(sf) then isFocus = (sf == true) end
		end
		if UnitExists("mouseover") then
			local sm = UnitIsUnit(unit, "mouseover")
			if ns.IsNotSecret(sm) then isMouseover = (sm == true) end
		end
	end

	local targetChanged = (overlay.isTarget ~= isTarget)
	overlay.isTarget = isTarget
	overlay.isFocus = isFocus
	overlay.isMouseover = isMouseover

	local ind = db.targetIndicator or "both"
	local wantArrows = isTarget and (not overlay.nameOnly) and (ind == "both" or ind == "arrows")
	if isTarget then
		overlay:SetScale(ns.Clamp(db.targetScale or 1.12, 1.0, 1.5))
		overlay:SetAlpha(1.0)
		overlay:SetFrameLevel(30)
		overlay.arrowL:SetShown(wantArrows)
		overlay.arrowR:SetShown(wantArrows)
	else
		overlay:SetScale(1.0)
		overlay:SetAlpha(hasTarget and ns.Clamp(db.nonTargetAlpha or 0.74, 0.2, 1.0) or 1.0)
		overlay:SetFrameLevel(isFocus and 20 or 10)
		overlay.arrowL:Hide()
		overlay.arrowR:Hide()
	end

	local curH = isTarget and (overlay.baseH + ns.Clamp(db.targetHeightBoost or 0, 0, 12)) or overlay.baseH
	overlay:SetSize(overlay.baseW, curH)
	local arrowSz = ns.Clamp(curH + 2, 12, 22)
	overlay.arrowL:SetSize(arrowSz, arrowSz)
	overlay.arrowR:SetSize(arrowSz, arrowSz)
	SyncOverlayFrameLevels(overlay)

	if isMouseover and db.mouseoverHighlight then
		state.hoveredOverlay = overlay
		state.hoverAccum = 0
		EnsurePlateTicker()
	elseif state.hoveredOverlay == overlay then
		state.hoveredOverlay = nil
	end

	RefreshHighlightBorders(overlay, unit)
	PositionSideBadges(overlay)

	if targetChanged and db.castTargetOnly then
		ns.UpdatePlateCast(overlay, unit, "TARGET_CHANGE")
	end
end

local function FullUpdatePlate(plate, unit, immediate)
	local overlay = state.overlays[plate]
	if not overlay then return end
	overlay.unit = unit
	UpdateIdentity(overlay, unit)
	if not overlay.hiddenUnit then
		UpdateHealthAndPrediction(overlay, unit, immediate)
		UpdateTargetState(overlay, unit)
		ns.UpdatePlateAuras(overlay, unit, overlay.isFriend)
		ns.UpdatePlateCast(overlay, unit, "FULL_UPDATE")
	end
end

---------------------------------------------------------------------------
-- Attach / Detach & Global Refreshes
---------------------------------------------------------------------------
local function AttachPlate(plate, unit)
	if not (ns.db and ns.db.enabled) then return end
	if not ShouldHandlePlate(plate, unit) then
		if state.overlays[plate] then
			ReleaseOverlay(state.overlays[plate])
			state.overlays[plate] = nil
		end
		return
	end

	local overlay = state.overlays[plate]
	local isNew = false
	if not overlay then
		overlay = AcquireOverlay(plate)
		state.overlays[plate] = overlay
		isNew = true
	end
	state.unitToPlate[unit] = plate
	if plate.UnitFrame then
		SuppressUnitFrame(plate.UnitFrame, overlay)
	end
	FullUpdatePlate(plate, unit, isNew)
end

local function DetachPlate(plate, unit)
	if unit and state.unitToPlate[unit] == plate then
		state.unitToPlate[unit] = nil
	end
	local overlay = state.overlays[plate]
	if overlay then
		if overlay.unit and state.unitToPlate[overlay.unit] == plate then
			state.unitToPlate[overlay.unit] = nil
		end
		ReleaseOverlay(overlay)
		state.overlays[plate] = nil
	end
	if plate and not plate:IsForbidden() and plate.UnitFrame then
		RestoreUnitFrame(plate.UnitFrame)
	end
end

function ns.ApplyAllPlateStyles(immediate)
	for plate, overlay in pairs(state.overlays) do
		if overlay.unit then
			FullUpdatePlate(plate, overlay.unit, immediate == true)
		end
	end
end

function ns.RefreshAllPlates()
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
	local enabled = ns.db and ns.db.enabled
	if not enabled then
		for plate in pairs(state.overlays) do
			DetachPlate(plate, nil)
		end
		wipe(state.unitToPlate)
		return
	end

	local plates = C_NamePlate.GetNamePlates()
	for i = 1, #plates do
		local plate = plates[i]
		if plate and not plate:IsForbidden() then
			local unit = plate.namePlateUnitToken or (plate.GetUnit and plate:GetUnit())
			if unit and UnitExists(unit) then
				AttachPlate(plate, unit)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Event Wiring
---------------------------------------------------------------------------
function ns:NAME_PLATE_UNIT_ADDED(unit)
	if not (ns.db and ns.db.enabled) then return end
	local plate = C_NamePlate.GetNamePlateForUnit(unit)
	if plate then AttachPlate(plate, unit) end
end

function ns:NAME_PLATE_UNIT_REMOVED(unit)
	local plate = state.unitToPlate[unit] or C_NamePlate.GetNamePlateForUnit(unit)
	if plate then DetachPlate(plate, unit) else state.unitToPlate[unit] = nil end
end

local function UpdateAllTargetStates()
	for _, overlay in pairs(state.overlays) do
		if overlay.unit then UpdateTargetState(overlay, overlay.unit) end
	end
end

ns.PLAYER_TARGET_CHANGED = UpdateAllTargetStates
ns.PLAYER_FOCUS_CHANGED = UpdateAllTargetStates
ns.UPDATE_MOUSEOVER_UNIT = UpdateAllTargetStates

function ns:RAID_TARGET_UPDATE()
	for _, overlay in pairs(state.overlays) do
		if overlay.unit then UpdateRaidIcon(overlay, overlay.unit) end
	end
end

function ns:QUEST_LOG_UPDATE()
	for _, overlay in pairs(state.overlays) do
		if overlay.unit then UpdateQuestIcon(overlay, overlay.unit) end
	end
end

function ns:PLAYER_REGEN_DISABLED()
	if ns.db and ns.db.combatOnlyEnemies then
		ns.ApplyAllPlateStyles(true)
	end
end

function ns:PLAYER_REGEN_ENABLED()
	if ns.FlushPendingCVars then ns.FlushPendingCVars() end
	if ns.FlushPendingAuraStyles then ns.FlushPendingAuraStyles() end
	if ns.db and ns.db.combatOnlyEnemies then
		ns.ApplyAllPlateStyles(true)
	end
end

function ns:PLAYER_ENTERING_WORLD()
	if ns.FlushPendingAuraStyles then ns.FlushPendingAuraStyles() end
end

function ns:GROUP_ROSTER_UPDATE()
	if ns.UpdatePlayerTankAuras then ns.UpdatePlayerTankAuras() end
	if ns.RefreshGroupTanks then ns.RefreshGroupTanks() end
	for _, overlay in pairs(state.overlays) do
		if overlay.unit then UpdateColor(overlay, overlay.unit) end
	end
end

local function OnUnitHealthEvent(_, unit)
	local plate = state.unitToPlate[unit]
	local overlay = plate and state.overlays[plate]
	if overlay then UpdateHealthAndPrediction(overlay, unit, false) end
end

ns.UNIT_HEALTH = OnUnitHealthEvent
ns.UNIT_MAXHEALTH = OnUnitHealthEvent
ns.UNIT_HEAL_PREDICTION = OnUnitHealthEvent
ns.UNIT_ABSORB_AMOUNT_CHANGED = OnUnitHealthEvent

local function OnUnitColorEvent(_, unit)
	local plate = state.unitToPlate[unit]
	local overlay = plate and state.overlays[plate]
	if overlay then UpdateColor(overlay, unit) end
end

ns.UNIT_THREAT_SITUATION_UPDATE = OnUnitColorEvent
ns.UNIT_THREAT_LIST_UPDATE = OnUnitColorEvent
ns.UNIT_FLAGS = OnUnitColorEvent
ns.UNIT_TARGET = OnUnitColorEvent

local function OnUnitIdentityEvent(_, unit)
	local plate = state.unitToPlate[unit]
	local overlay = plate and state.overlays[plate]
	if overlay then
		local wasFriend, wasNameOnly = overlay.isFriend, overlay.nameOnly
		UpdateIdentity(overlay, unit)
		if overlay.isFriend ~= wasFriend or overlay.nameOnly ~= wasNameOnly then
			FullUpdatePlate(plate, unit, true)
		end
	end
end

ns.UNIT_FACTION = function(_, unit)
	local plate = state.unitToPlate[unit]
	if plate and state.overlays[plate] then FullUpdatePlate(plate, unit, true) end
end
ns.UNIT_LEVEL = OnUnitIdentityEvent
ns.UNIT_CLASSIFICATION_CHANGED = OnUnitIdentityEvent
ns.UNIT_NAME_UPDATE = OnUnitIdentityEvent

local function RecolorAllPlates()
	if ns.UpdatePlayerTankAuras then ns.UpdatePlayerTankAuras() end
	if ns.RefreshGroupTanks then ns.RefreshGroupTanks() end
	for _, overlay in pairs(state.overlays) do
		if overlay.unit then UpdateColor(overlay, overlay.unit) end
	end
end

ns.UPDATE_SHAPESHIFT_FORM = RecolorAllPlates
ns.PLAYER_ROLES_ASSIGNED = RecolorAllPlates
ns.ACTIVE_PLAYER_SPECIALIZATION_CHANGED = RecolorAllPlates

function ns:UNIT_AURA(unit)
	if unit == "player" and ns.UpdatePlayerTankAuras and ns.UpdatePlayerTankAuras() then
		RecolorAllPlates()
	end
end

local CAST_EVENTS = {
	"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
	"UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED",
	"UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP",
	"UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

for i = 1, #CAST_EVENTS do
	local ev = CAST_EVENTS[i]
	ns[ev] = function(_, unit)
		local plate = state.unitToPlate[unit]
		local overlay = plate and state.overlays[plate]
		if overlay then ns.UpdatePlateCast(overlay, unit, ev) end
	end
end

function ns.InitPlates()
	local ev = ns.events
	local list = {
		"NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
		"PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UPDATE_MOUSEOVER_UNIT",
		"RAID_TARGET_UPDATE", "QUEST_LOG_UPDATE",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE",
		"UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
		"UNIT_THREAT_SITUATION_UPDATE", "UNIT_THREAT_LIST_UPDATE", "UNIT_FLAGS", "UNIT_TARGET",
		"UNIT_FACTION", "UNIT_LEVEL", "UNIT_CLASSIFICATION_CHANGED", "UNIT_NAME_UPDATE",
		"UPDATE_SHAPESHIFT_FORM", "PLAYER_ROLES_ASSIGNED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
	}
	for i = 1, #list do ev:RegisterEvent(list[i]) end
	-- CustomAuraContainer handles nameplate UNIT_AURA in Blizzard's secure environment;
	-- only listen to player UNIT_AURA here for Righteous Fury tank-stance detection.
	ev:RegisterUnitEvent("UNIT_AURA", "player")
	for i = 1, #CAST_EVENTS do ev:RegisterEvent(CAST_EVENTS[i]) end

	if ns.UpdatePlayerTankAuras then ns.UpdatePlayerTankAuras() end
	if ns.RefreshGroupTanks then ns.RefreshGroupTanks() end

	if not state.hooked then
		state.hooked = true
		if NamePlateDriverFrame and type(NamePlateDriverFrame.OnNamePlateAdded) == "function" then
			hooksecurefunc(NamePlateDriverFrame, "OnNamePlateAdded", function(_, unit)
				if not (ns.db and ns.db.enabled and unit) then return end
				local plate = C_NamePlate.GetNamePlateForUnit(unit)
				local overlay = plate and state.overlays[plate]
				if overlay and plate.UnitFrame then SuppressUnitFrame(plate.UnitFrame, overlay) end
			end)
		end
		if NamePlateBaseMixin and type(NamePlateBaseMixin.ApplyFrameOptions) == "function" then
			hooksecurefunc(NamePlateBaseMixin, "ApplyFrameOptions", function(plate)
				local overlay = state.overlays[plate]
				if overlay and ns.db and ns.db.enabled and plate.UnitFrame then SuppressUnitFrame(plate.UnitFrame, overlay) end
			end)
		end
		if type(CompactUnitFrame_UpdateCenterStatusIcon) == "function" then
			hooksecurefunc("CompactUnitFrame_UpdateCenterStatusIcon", function(frame)
				if not (frame and ns.db and ns.db.enabled) then return end
				if frame.IsForbidden and frame:IsForbidden() then return end
				local plate = frame:GetParent()
				local overlay = plate and state.overlays[plate]
				if overlay then SuppressUnitFrame(frame, overlay) end
			end)
		end
		if type(CompactUnitFrame_UpdateSelectionHighlight) == "function" then
			hooksecurefunc("CompactUnitFrame_UpdateSelectionHighlight", function(frame)
				if not (frame and ns.db and ns.db.enabled) then return end
				if frame.IsForbidden and frame:IsForbidden() then return end
				local plate = frame:GetParent()
				if plate and state.overlays[plate] and frame.selectionHighlight then
					frame.selectionHighlight:SetAlpha(0)
				end
			end)
		end
	end
end
