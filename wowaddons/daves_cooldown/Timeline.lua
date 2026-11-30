-- daves_cooldown / Timeline.lua
-- View/rendering module: owns the cooldown timeline frame, auto-hidden smooth-fading meter,
-- direct sub-pixel damped positioning (with secret-safe StatusBar + Curve fallback in combat),
-- overlap shrink-and-stack solver, pooled skill icon slots, and Edit Mode live preview.

local _, ns = ...

local CURVE_POWER = 0.58           -- generous runway near 0 while keeping long cooldowns smooth
local CURVE_SAMPLES = 24
local ICON_INSET = 2               -- matches Media/IconFrame.tga bevel so zero corner pixels peek
local ICON_CROP_LO, ICON_CROP_HI = 0.07, 0.93
local ENTRY_FADE_TIME = 0.28       -- smooth fade-in duration when a cooldown appears
local PREVIEW_SLOTS = 5
local PREVIEW_CYCLE = 12.0         -- seconds for a preview icon to travel full track and fade off
local TEST_PREVIEW_LEN = 15.0      -- /cooldown test auto-stop timeout
local TICK_CANDIDATES = { 0, 2, 5, 10, 15, 20, 30, 45, 60, 90, 120, 150, 180 }

-- Preview offsets: slots 2 & 3 share the exact same timer to demonstrate shrink-and-stack live
local PREVIEW_OFFSETS = { 0.00, 0.28, 0.28, 0.58, 0.78 }

local ui = {
	mainFrame = nil,
	animFrame = nil,
	trackFrame = nil,
	trackBg = nil,
	trackEdgeA = nil,
	trackEdgeB = nil,
	zeroLine = nil,
	trackAlpha = 0,
	ticks = {},
	iconStage = nil,
	pool = {},
	assigned = {},
	posCurve = nil,
	alphaCurve = nil,
	curveMaxTime = nil,
	formatter = nil,
	animRunning = false,
	testUntil = nil,
	previewStart = nil,
	previewEntries = {},
	previewPool = {},
	sortBuf = {},
	stackBuf = {},
	sortNow = 0,
	lastTickTime = nil,
}

for i = 1, PREVIEW_SLOTS do
	ui.previewPool[i] = { key = "p:" .. i }
end

---------------------------------------------------------------------------
-- Non-linear timeline mapping & secret-safe Blizzard Curve builders
---------------------------------------------------------------------------
local function TimeToTrackPos(rem, maxTime)
	if rem <= 0 then return 0.0 end
	if rem >= maxTime then return 1.0 end
	return (rem / maxTime) ^ CURVE_POWER
end

local function FormatRemaining(rem)
	if rem >= 60 then
		return ("%dm"):format(math.ceil(rem / 60))
	elseif rem >= 10 then
		return ("%d"):format(math.ceil(rem))
	elseif rem > 0.05 then
		return ("%.1f"):format(rem)
	end
	return ""
end

local function TimerBucket(rem)
	if rem >= 60 then return 2000 + math.ceil(rem / 60) end
	if rem >= 10 then return 1000 + math.ceil(rem) end
	if rem > 0.05 then return math.floor(rem * 10 + 0.5) end
	return 0
end

local function EnsureCurves(maxTime)
	if ui.curveMaxTime == maxTime and ui.posCurve and ui.alphaCurve then return end
	ui.curveMaxTime = maxTime
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return end

	local pos = C_CurveUtil.CreateCurve()
	pos:AddPoint(0, 0.001)
	for i = 1, CURVE_SAMPLES do
		local frac = i / CURVE_SAMPLES
		local t = maxTime * (frac * frac)
		pos:AddPoint(t, 0.001 + 0.999 * TimeToTrackPos(t, maxTime))
	end
	pos:AddPoint(maxTime * 1.15, 1.0)
	ui.posCurve = pos

	-- Stay at 1.0 down to 0 for seamless ready fade-off handoff; fade in cleanly from entry edge
	local alpha = C_CurveUtil.CreateCurve()
	alpha:AddPoint(0, 1.0)
	alpha:AddPoint(maxTime * 0.88, 1.0)
	alpha:AddPoint(maxTime * 1.04, 0.0)
	alpha:AddPoint(maxTime * 1.25, 0.0)
	ui.alphaCurve = alpha
end

local function EnsureFormatter()
	if ui.formatter then return ui.formatter end
	if not (C_StringUtil and C_StringUtil.CreateSecondsFormatter) then return nil end
	local fmt = C_StringUtil.CreateSecondsFormatter()
	if Enum and Enum.SecondsFormatterAbbreviation then
		fmt:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
	end
	if Enum and Enum.SecondsFormatterRounding then
		fmt:SetRounding(Enum.SecondsFormatterRounding.RoundUp)
	end
	if Enum and Enum.SecondsFormatterInterval then
		fmt:SetMinInterval(Enum.SecondsFormatterInterval.Seconds)
	end
	if fmt.SetMillisecondsThreshold then
		fmt:SetMillisecondsThreshold(10)
	end
	if fmt.SetStripIntervalWhitespace and Enum and Enum.SecondsFormatterIntervalWhitespace then
		fmt:SetStripIntervalWhitespace(Enum.SecondsFormatterIntervalWhitespace.Strip)
	end
	fmt:SetDesiredUnitCount(1)
	ui.formatter = fmt
	return fmt
end

---------------------------------------------------------------------------
-- Pooled icon slot creation & full reset on reuse
---------------------------------------------------------------------------
local function ConfigureSlotDirection(slot, dir, iconSize)
	local bar = slot.posBar
	local half = iconSize * 0.5
	local edge

	bar:ClearAllPoints()
	if dir == "rtl" then
		bar:SetOrientation("HORIZONTAL")
		bar:SetReverseFill(false)
		bar:SetPoint("TOPLEFT", ui.iconStage, "TOPLEFT", half, 0)
		bar:SetPoint("BOTTOMRIGHT", ui.iconStage, "BOTTOMRIGHT", -half, 0)
		edge = "RIGHT"
	elseif dir == "ltr" then
		bar:SetOrientation("HORIZONTAL")
		bar:SetReverseFill(true)
		bar:SetPoint("TOPLEFT", ui.iconStage, "TOPLEFT", half, 0)
		bar:SetPoint("BOTTOMRIGHT", ui.iconStage, "BOTTOMRIGHT", -half, 0)
		edge = "LEFT"
	elseif dir == "ttb" then
		bar:SetOrientation("VERTICAL")
		bar:SetReverseFill(false)
		bar:SetPoint("TOPLEFT", ui.iconStage, "TOPLEFT", 0, -half)
		bar:SetPoint("BOTTOMRIGHT", ui.iconStage, "BOTTOMRIGHT", 0, half)
		edge = "TOP"
	else -- "btt"
		bar:SetOrientation("VERTICAL")
		bar:SetReverseFill(true)
		bar:SetPoint("TOPLEFT", ui.iconStage, "TOPLEFT", 0, -half)
		bar:SetPoint("BOTTOMRIGHT", ui.iconStage, "BOTTOMRIGHT", 0, half)
		edge = "BOTTOM"
	end

	slot.edge = edge
	slot.dir = dir
	slot.iconSize = iconSize
	slot.posMode = nil
end

local function CreateSlot(index)
	local bar = CreateFrame("StatusBar", nil, ui.iconStage)
	bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	bar:GetStatusBarTexture():SetAlpha(0)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0.001)
	bar:Hide()

	local holder = CreateFrame("Frame", nil, bar)
	holder:SetSize(36, 36)

	local bg = holder:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetPoint("TOPLEFT", ICON_INSET - 1, -(ICON_INSET - 1))
	bg:SetPoint("BOTTOMRIGHT", -(ICON_INSET - 1), ICON_INSET - 1)
	bg:SetColorTexture(0.04, 0.04, 0.06, 0.92)

	local icon = holder:CreateTexture(nil, "ARTWORK", nil, 0)
	icon:SetPoint("TOPLEFT", ICON_INSET, -ICON_INSET)
	icon:SetPoint("BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
	icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)

	local border = holder:CreateTexture(nil, "OVERLAY", nil, 1)
	border:SetAllPoints()
	border:SetTexture(ns.MEDIA .. "IconFrame.tga")

	local timer = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
	timer:SetPoint("CENTER", holder, "CENTER", 0, 0)
	timer:SetJustifyH("CENTER")

	local binding
	if C_DurationUtil and C_DurationUtil.CreateDurationTextBinding then
		binding = C_DurationUtil.CreateDurationTextBinding()
		binding:SetFontString(timer)
		local fmt = EnsureFormatter()
		if fmt then binding:SetFormatter(fmt) end
		binding:SetZeroDurationText("")
		binding:SetExpiredText("")
		binding:SetEnabled(false)
	end

	return {
		index = index,
		posBar = bar,
		holder = holder,
		bg = bg,
		icon = icon,
		border = border,
		timer = timer,
		binding = binding,
		inUse = false,
		entryKey = nil,
		posMode = nil,
		curU = nil,
		curScale = nil,
		curPerp = nil,
		curAlpha = nil,
		lastScaleText = nil,
		lastTimerBucket = nil,
	}
end

local function ResetSlot(slot)
	slot.inUse = false
	slot.entryKey = nil
	slot.iconTex = nil
	slot.boundDurObj = nil
	slot.posMode = nil
	slot.curU = nil
	slot.curScale = nil
	slot.curPerp = nil
	slot.curAlpha = nil
	slot.lastScaleText = nil
	slot.lastTimerBucket = nil
	if slot.binding then
		slot.binding:SetEnabled(false)
	end
	slot.posBar:SetValue(0.001)
	slot.holder:ClearAllPoints()
	slot.holder:SetAlpha(1)
	slot.icon:SetTexture(nil)
	slot.icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
	slot.icon:SetVertexColor(1, 1, 1, 1)
	slot.icon:SetDesaturated(false)
	slot.icon:SetAlpha(1)
	slot.border:SetVertexColor(1, 1, 1, 1)
	slot.border:SetAlpha(1)
	slot.timer:SetText("")
	slot.timer:SetTextColor(1, 1, 1, 1)
	if slot.timer.SetTextScale then slot.timer:SetTextScale(1) end
	slot.timer:Hide()
	slot.posBar:Hide()
end

local function AcquireSlot(key)
	local existing = ui.assigned[key]
	if existing then return existing end
	for _, slot in ipairs(ui.pool) do
		if not slot.inUse then
			slot.inUse = true
			slot.entryKey = key
			ui.assigned[key] = slot
			return slot
		end
	end
	local slot = CreateSlot(#ui.pool + 1)
	ui.pool[#ui.pool + 1] = slot
	slot.inUse = true
	slot.entryKey = key
	ui.assigned[key] = slot
	return slot
end

local function ReleaseSlot(key)
	local slot = ui.assigned[key]
	if not slot then return end
	ui.assigned[key] = nil
	ResetSlot(slot)
end

---------------------------------------------------------------------------
-- Track backdrop & time ticks layout
---------------------------------------------------------------------------
local function EnsureTick(index)
	local tick = ui.ticks[index]
	if tick then return tick end
	local line = ui.trackFrame:CreateTexture(nil, "ARTWORK", nil, 1)
	line:SetColorTexture(1, 1, 1, 0.22)
	local label = ui.trackFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	label:SetJustifyH("CENTER")
	tick = { line = line, label = label }
	ui.ticks[index] = tick
	return tick
end

local function FormatTickLabel(sec)
	if sec == 0 then return "0" end
	if sec >= 60 and (sec % 60 == 0) then
		return ("%dm"):format(sec / 60)
	end
	return ("%ds"):format(sec)
end

local function LayoutTrack()
	local db = ns.db
	local dir = db.direction or "rtl"
	local spec = ns.GetDirectionSpec(dir)
	local length = ns.Clamp(db.length or 340, ns.MIN_LENGTH, ns.MAX_LENGTH)
	local iconSize = ns.Clamp(db.iconSize or 36, ns.MIN_ICON, ns.MAX_ICON)
	local maxTime = ns.Clamp(db.maxTime or 60, ns.MIN_TIME, ns.MAX_TIME)

	local showBar = db.showTrack ~= false
	local showTicks = db.showScale ~= false

	ui.trackBg:SetShown(showBar)
	ui.trackEdgeA:SetShown(showBar)
	ui.trackEdgeB:SetShown(showBar)
	ui.zeroLine:SetShown(showBar)

	if showBar then
		ui.trackBg:ClearAllPoints()
		ui.trackEdgeA:ClearAllPoints()
		ui.trackEdgeB:ClearAllPoints()
		ui.zeroLine:ClearAllPoints()

		if spec.vertical then
			local barW = math.max(8, math.floor(iconSize * 0.56))
			ui.trackBg:SetWidth(barW)
			ui.trackBg:SetPoint("TOP", ui.trackFrame, "TOP", 0, -4)
			ui.trackBg:SetPoint("BOTTOM", ui.trackFrame, "BOTTOM", 0, 4)

			ui.trackEdgeA:SetWidth(1)
			ui.trackEdgeA:SetPoint("TOPLEFT", ui.trackBg, "TOPLEFT", 0, 0)
			ui.trackEdgeA:SetPoint("BOTTOMLEFT", ui.trackBg, "BOTTOMLEFT", 0, 0)

			ui.trackEdgeB:SetWidth(1)
			ui.trackEdgeB:SetPoint("TOPRIGHT", ui.trackBg, "TOPRIGHT", 0, 0)
			ui.trackEdgeB:SetPoint("BOTTOMRIGHT", ui.trackBg, "BOTTOMRIGHT", 0, 0)

			ui.zeroLine:SetSize(iconSize + 4, 2)
			if dir == "ttb" then
				ui.zeroLine:SetPoint("BOTTOM", ui.trackFrame, "BOTTOM", 0, iconSize * 0.5)
			else
				ui.zeroLine:SetPoint("TOP", ui.trackFrame, "TOP", 0, -iconSize * 0.5)
			end
		else
			local barH = math.max(8, math.floor(iconSize * 0.56))
			ui.trackBg:SetHeight(barH)
			ui.trackBg:SetPoint("LEFT", ui.trackFrame, "LEFT", 4, 0)
			ui.trackBg:SetPoint("RIGHT", ui.trackFrame, "RIGHT", -4, 0)

			ui.trackEdgeA:SetHeight(1)
			ui.trackEdgeA:SetPoint("TOPLEFT", ui.trackBg, "TOPLEFT", 0, 0)
			ui.trackEdgeA:SetPoint("TOPRIGHT", ui.trackBg, "TOPRIGHT", 0, 0)

			ui.trackEdgeB:SetHeight(1)
			ui.trackEdgeB:SetPoint("BOTTOMLEFT", ui.trackBg, "BOTTOMLEFT", 0, 0)
			ui.trackEdgeB:SetPoint("BOTTOMRIGHT", ui.trackBg, "BOTTOMRIGHT", 0, 0)

			ui.zeroLine:SetSize(2, iconSize + 4)
			if dir == "rtl" then
				ui.zeroLine:SetPoint("LEFT", ui.trackFrame, "LEFT", iconSize * 0.5, 0)
			else
				ui.zeroLine:SetPoint("RIGHT", ui.trackFrame, "RIGHT", -iconSize * 0.5, 0)
			end
		end
	end

	-- Time ticks positioned along the exact icon travel span (avoid crowding the final maxTime label)
	local span = math.max(10, length - iconSize)
	local half = iconSize * 0.5
	local endPx = half + span
	local used = 0
	local lastPx = -999
	local minGap = spec.vertical and 22 or 34

	if showTicks then
		for _, sec in ipairs(TICK_CANDIDATES) do
			if sec <= maxTime then
				local u = (sec == 0) and 0 or TimeToTrackPos(sec, maxTime)
				local px = half + u * span
				local fits
				if sec == 0 or sec == maxTime then
					fits = true
				else
					fits = (px - lastPx) >= minGap and (endPx - px) >= minGap
				end
				if fits then
					used = used + 1
					lastPx = px
					local tick = EnsureTick(used)
					tick.line:ClearAllPoints()
					tick.label:ClearAllPoints()
					tick.label:SetText(FormatTickLabel(sec))

					if dir == "rtl" then
						tick.line:SetSize(1, 6)
						tick.line:SetPoint("BOTTOM", ui.trackBg, "BOTTOMLEFT", px - 4, 0)
						tick.label:SetPoint("TOP", ui.trackFrame, "BOTTOMLEFT", px, -1)
					elseif dir == "ltr" then
						tick.line:SetSize(1, 6)
						tick.line:SetPoint("BOTTOM", ui.trackBg, "BOTTOMRIGHT", -(px - 4), 0)
						tick.label:SetPoint("TOP", ui.trackFrame, "BOTTOMRIGHT", -px, -1)
					elseif dir == "ttb" then
						tick.line:SetSize(6, 1)
						tick.line:SetPoint("RIGHT", ui.trackBg, "BOTTOMRIGHT", 0, px - 4)
						tick.label:SetPoint("LEFT", ui.trackFrame, "BOTTOMRIGHT", 3, px)
					else -- "btt"
						tick.line:SetSize(6, 1)
						tick.line:SetPoint("RIGHT", ui.trackBg, "TOPRIGHT", 0, -(px - 4))
						tick.label:SetPoint("LEFT", ui.trackFrame, "TOPRIGHT", 3, -px)
					end

					tick.line:SetShown(showBar and sec > 0)
					tick.label:Show()
				end
			end
		end
	end

	for i = used + 1, #ui.ticks do
		ui.ticks[i].line:Hide()
		ui.ticks[i].label:Hide()
	end
end

---------------------------------------------------------------------------
-- Preview generator (Edit Mode or /cooldown test; showcases shared-cooldown stacking)
---------------------------------------------------------------------------
local function IsPreviewActive(now)
	if ns.inEditMode then return true end
	if ui.testUntil then
		if now < ui.testUntil then return true end
		ui.testUntil = nil
		if ns.RefreshReadyTray then ns:RefreshReadyTray() end
	end
	return false
end

function ns.IsTimelinePreviewing()
	if ns.inEditMode then return true end
	return ui.testUntil ~= nil and GetTime() < ui.testUntil
end

local function BuildPreviewEntries(now, maxTime)
	if not ui.previewStart then ui.previewStart = now end
	local icons = ns.GetPreviewIcons()
	local iconCount = #icons
	wipe(ui.previewEntries)
	if iconCount == 0 then return ui.previewEntries end

	local fadeDur = ns.GetReadyFadeDuration()
	local travelTime = PREVIEW_CYCLE - fadeDur - 0.5
	local elapsed = now - ui.previewStart
	local startRem = maxTime * 1.08

	for i = 1, PREVIEW_SLOTS do
		local icon = icons[((i - 1) % iconCount) + 1]
		local cyclePos = (elapsed + PREVIEW_OFFSETS[i] * PREVIEW_CYCLE) % PREVIEW_CYCLE
		local slotEntry = ui.previewPool[i]
		if cyclePos < travelTime then
			local remFrac = 1.0 - (cyclePos / travelTime)
			slotEntry.icon = icon
			slotEntry.active = true
			slotEntry.isSecret = false
			slotEntry.previewRem = remFrac * startRem
			slotEntry.seenAt = now - cyclePos
			slotEntry.finishing = false
			slotEntry.finishAt = nil
			slotEntry.finishDuration = nil
			ui.previewEntries[slotEntry.key] = slotEntry
		elseif cyclePos < (travelTime + fadeDur) then
			local finAge = cyclePos - travelTime
			slotEntry.icon = icon
			slotEntry.active = false
			slotEntry.isSecret = false
			slotEntry.previewRem = nil
			slotEntry.finishing = true
			slotEntry.finishAt = now - finAge
			slotEntry.finishDuration = fadeDur
			ui.previewEntries[slotEntry.key] = slotEntry
		end
	end
	return ui.previewEntries
end

function ns:TogglePreview()
	local now = GetTime()
	if ui.testUntil and now < ui.testUntil then
		ui.testUntil = nil
		self:WakeTimeline()
		if ns.RefreshReadyTray then ns:RefreshReadyTray() end
		return false
	end
	ui.previewStart = now
	ui.testUntil = now + TEST_PREVIEW_LEN
	self:WakeTimeline()
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
	return true
end

function ns:StartEditPreview()
	ui.previewStart = GetTime()
	self:WakeTimeline()
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

function ns:StopEditPreview()
	ui.previewStart = nil
	self:WakeTimeline()
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

---------------------------------------------------------------------------
-- Overlap detection: shrink & stack icons whose cooldowns collide on the track
---------------------------------------------------------------------------
local function SortByTrackPx(a, b)
	if a.stackBucket ~= b.stackBucket then
		return a.stackBucket < b.stackBucket
	end
	return a.key < b.key
end

local function ComputeStackTargets(list, count, now, maxTime, span, iconSize)
	local buf = ui.stackBuf
	wipe(buf)

	local hideThreshold = maxTime * 1.08
	for i = 1, count do
		local entry = list[i]
		entry.targetScale = 1.0
		entry.targetPerp = 0
		if not entry.isSecret and not entry.finishing then
			local rem = entry.previewRem
			if rem == nil then
				rem = (entry.startTime or 0) + (entry.duration or 0) - now
			end
			if rem > 0 and rem <= hideThreshold then
				local px = TimeToTrackPos(rem, maxTime) * span
				entry.stackPx = px
				entry.stackBucket = math.floor(px * 20 + 0.5)
				buf[#buf + 1] = entry
			end
		end
	end

	local n = #buf
	if n < 2 then return end
	table.sort(buf, SortByTrackPx)

	-- Group contiguous overlapping icons along the track into clusters
	local threshold = iconSize * 0.78
	local cStart = 1
	while cStart <= n do
		local cEnd = cStart
		while cEnd < n and (buf[cEnd + 1].stackPx - buf[cEnd].stackPx) < threshold do
			cEnd = cEnd + 1
		end
		local m = cEnd - cStart + 1
		if m >= 2 then
			local scale
			if m == 2 then
				scale = math.max(16 / iconSize, 0.66)
			elseif m == 3 then
				scale = math.max(15 / iconSize, 0.54)
			else
				scale = math.max(14 / iconSize, 0.46)
			end
			local shrunk = iconSize * scale
			local gap = (m >= 4) and 1.5 or 2.0
			local step = shrunk + gap
			local lanes = math.min(m, 5)
			for j = 0, m - 1 do
				local entry = buf[cStart + j]
				local laneIdx = (j % lanes) + 1
				entry.targetScale = scale
				entry.targetPerp = ((lanes + 1) * 0.5 - laneIdx) * step
			end
		end
		cStart = cEnd + 1
	end
end

---------------------------------------------------------------------------
-- Per-frame rendering (direct sub-pixel smooth motion + secret combat fallback)
---------------------------------------------------------------------------
local function SortEntries(a, b)
	if a.finishing ~= b.finishing then return not a.finishing end
	if a.isSecret ~= b.isSecret then return a.isSecret end
	local now = ui.sortNow
	local ra = a.previewRem or (a.startTime and a.duration and (a.startTime + a.duration - now) or 9999)
	local rb = b.previewRem or (b.startTime and b.duration and (b.startTime + b.duration - now) or 9999)
	if ra ~= rb then return ra > rb end
	return a.key < b.key
end

local function ApplyTimerScale(slot, scale)
	if not slot.timer.SetTextScale then return end
	local ts = ns.Clamp(scale * 1.06, 0.70, 1.0)
	if not slot.lastScaleText or math.abs(slot.lastScaleText - ts) > 0.02 then
		slot.timer:SetTextScale(ts)
		slot.lastScaleText = ts
	end
end

local function PlaceDirect(slot, spec, halfSpan, span, u, perp, readySlide, effSize)
	local signedDist = -halfSpan + u * span - readySlide
	local vx = spec.dx * signedDist + spec.px * perp
	local vy = spec.dy * signedDist + spec.py * perp
	if slot.posMode ~= "direct" then
		slot.holder:ClearAllPoints()
		slot.posMode = "direct"
	end
	slot.holder:SetPoint("CENTER", ui.iconStage, "CENTER", vx, vy)
	slot.holder:SetSize(effSize, effSize)
end

local function RenderFinishing(slot, entry, now, spec, halfSpan, span, iconSize)
	if slot.binding then
		slot.binding:SetEnabled(false)
		slot.boundDurObj = nil
	end
	local finDur = entry.finishDuration or ns.GetReadyFadeDuration()
	local prog = ns.Clamp((now - (entry.finishAt or now)) / math.max(0.05, finDur), 0, 1)

	-- Clean smooth fade-off at 0 (preserving stack lane without flashy effects)
	local ease = 1.0 - (1.0 - prog) * (1.0 - prog)
	local effSize = math.max(12, iconSize * (slot.curScale or 1.0))
	local slide = effSize * 0.25 * ease

	PlaceDirect(slot, spec, halfSpan, span, 0, slot.curPerp or 0, slide, effSize)
	slot.holder:SetAlpha(ns.Clamp(1.0 - prog, 0, 1))
	slot.lastTimerBucket = nil
	slot.timer:Hide()
	slot.posBar:Show()
	return true
end

local function UpdateOneSlot(slot, entry, now, dt, db, spec, halfSpan, span, baseLevel, zRank)
	local dir = db.direction or "rtl"
	local iconSize = ns.Clamp(db.iconSize or 36, ns.MIN_ICON, ns.MAX_ICON)
	local maxTime = ns.Clamp(db.maxTime or 60, ns.MIN_TIME, ns.MAX_TIME)
	local showTimer = db.showTimer ~= false

	if slot.dir ~= dir or slot.iconSize ~= iconSize then
		ConfigureSlotDirection(slot, dir, iconSize)
	end

	if slot.iconTex ~= entry.icon then
		slot.icon:SetTexture(entry.icon)
		slot.iconTex = entry.icon
	end

	-- Keep icon levels strictly below EditModeDialog's selection overlay (mainFrame + 20 = 30).
	local holderLevel = baseLevel + math.min(zRank - 1, 17)
	if slot.holder:GetFrameLevel() ~= holderLevel then
		slot.posBar:SetFrameLevel(baseLevel)
		slot.holder:SetFrameLevel(holderLevel)
	end

	if entry.finishing then
		return RenderFinishing(slot, entry, now, spec, halfSpan, span, iconSize)
	end

	if entry.isSecret and entry.durationObj then
		-- Secret combat cooldown path: curves feed StatusBar:SetValue & Region:SetAlpha directly
		slot.lastTimerBucket = nil
		if slot.posMode ~= "secret" then
			slot.holder:ClearAllPoints()
			slot.holder:SetPoint("CENTER", slot.posBar:GetStatusBarTexture(), slot.edge, 0, 0)
			slot.holder:SetSize(iconSize, iconSize)
			slot.posMode = "secret"
			slot.curScale = 1.0
			slot.curPerp = 0
		else
			slot.holder:SetSize(iconSize, iconSize)
		end

		EnsureCurves(maxTime)
		if ui.posCurve and ui.alphaCurve then
			slot.posBar:SetValue(entry.durationObj:EvaluateRemainingDuration(ui.posCurve))
			slot.holder:SetAlpha(entry.durationObj:EvaluateRemainingDuration(ui.alphaCurve))
		else
			slot.posBar:SetValue(0.5)
			slot.holder:SetAlpha(1)
		end

		if showTimer and slot.binding then
			slot.timer:SetTextColor(1, 1, 1, 1)
			ApplyTimerScale(slot, 1.0)
			if slot.boundDurObj ~= entry.durationObj then
				slot.binding:SetDuration(entry.durationObj)
				slot.boundDurObj = entry.durationObj
			end
			slot.binding:SetEnabled(true)
			slot.timer:Show()
		else
			if slot.binding then
				slot.binding:SetEnabled(false)
				slot.boundDurObj = nil
			end
			slot.timer:Hide()
		end

		slot.posBar:Show()
		return true
	end

	-- Standard readable cooldown (and Edit Mode preview): smooth sub-pixel positioning + shrink/stack damping
	if slot.binding then
		slot.binding:SetEnabled(false)
		slot.boundDurObj = nil
	end

	local rem = entry.previewRem
	if rem == nil then
		rem = (entry.startTime or 0) + (entry.duration or 0) - now
	end

	if rem <= 0 then
		if entry.previewRem == nil then
			ns:MarkCooldownFinished(entry, now)
			return RenderFinishing(slot, entry, now, spec, halfSpan, span, iconSize)
		end
		slot.posBar:Hide()
		return false
	end

	local hideThreshold = maxTime * 1.08
	if rem > hideThreshold then
		slot.curU = nil
		slot.curAlpha = nil
		slot.lastTimerBucket = nil
		slot.posBar:Hide()
		return false
	end

	local targetU = TimeToTrackPos(rem, maxTime)
	local targetScale = entry.targetScale or 1.0
	local targetPerp = entry.targetPerp or 0

	-- Smooth entry fade-in from far end AND on initial cast appearance
	local ageFade = ns.Clamp((now - (entry.seenAt or now)) / ENTRY_FADE_TIME, 0, 1)
	ageFade = ageFade * ageFade * (3.0 - 2.0 * ageFade)
	local farStart = maxTime * 0.88
	local edgeFade = 1.0
	if rem > farStart then
		local t = ns.Clamp(1.0 - (rem - farStart) / (hideThreshold - farStart), 0, 1)
		edgeFade = t * t * (3.0 - 2.0 * t)
	end
	local targetAlpha = ageFade * edgeFade

	-- Frame-rate independent exponential smoothing
	if slot.curU == nil or math.abs(targetU - slot.curU) > 0.35 then
		slot.curU = targetU
		slot.curScale = targetScale
		slot.curPerp = targetPerp
		slot.curAlpha = targetAlpha
	else
		local kPos = 1.0 - math.exp(-24.0 * dt)
		local kStack = 1.0 - math.exp(-12.0 * dt)
		local kAlpha = 1.0 - math.exp(-16.0 * dt)
		slot.curU = slot.curU + (targetU - slot.curU) * kPos
		slot.curScale = slot.curScale + (targetScale - slot.curScale) * kStack
		slot.curPerp = slot.curPerp + (targetPerp - slot.curPerp) * kStack
		slot.curAlpha = slot.curAlpha + (targetAlpha - slot.curAlpha) * kAlpha
	end

	local effSize = math.max(12, iconSize * slot.curScale)
	PlaceDirect(slot, spec, halfSpan, span, slot.curU, slot.curPerp, 0, effSize)
	slot.holder:SetAlpha(ns.Clamp(slot.curAlpha, 0, 1))

	if showTimer then
		local bucket = TimerBucket(rem)
		if slot.lastTimerBucket ~= bucket then
			slot.lastTimerBucket = bucket
			slot.timer:SetText(FormatRemaining(rem))
		end
		ApplyTimerScale(slot, slot.curScale)
		if rem <= 3.0 then
			slot.timer:SetTextColor(1.0, 0.86, 0.36, 1)
		else
			slot.timer:SetTextColor(1, 1, 1, 1)
		end
		slot.timer:Show()
	else
		slot.lastTimerBucket = nil
		slot.timer:Hide()
	end

	slot.posBar:Show()
	return true
end

local function OnTick(_, elapsed)
	local now = GetTime()
	local db = ns.db
	if not db then return end

	local dt
	if elapsed and elapsed > 0 then
		dt = ns.Clamp(elapsed, 0.001, 0.05)
	elseif ui.lastTickTime then
		dt = ns.Clamp(now - ui.lastTickTime, 0, 0.05)
	else
		dt = 0
	end
	ui.lastTickTime = now

	local previewing = IsPreviewActive(now)
	if not previewing then
		ns:PollSecretCooldowns(now)
		ns:PruneFinishedCooldowns(now)
	end

	local maxTime = ns.Clamp(db.maxTime or 60, ns.MIN_TIME, ns.MAX_TIME)
	local length = ns.Clamp(db.length or 340, ns.MIN_LENGTH, ns.MAX_LENGTH)
	local iconSize = ns.Clamp(db.iconSize or 36, ns.MIN_ICON, ns.MAX_ICON)
	local span = math.max(10, length - iconSize)
	local halfSpan = span * 0.5

	local entries = previewing and BuildPreviewEntries(now, maxTime) or ns.GetActiveCooldowns()

	-- Release slots whose entries are no longer present
	for key in pairs(ui.assigned) do
		if not entries[key] then
			ReleaseSlot(key)
		end
	end

	local list = ui.sortBuf
	wipe(list)
	for _, entry in pairs(entries) do
		list[#list + 1] = entry
	end

	local count = #list
	if count > 0 then
		ComputeStackTargets(list, count, now, maxTime, span, iconSize)
	end
	if count > 1 then
		ui.sortNow = now
		table.sort(list, SortEntries)
	end

	local spec = ns.GetDirectionSpec(db.direction or "rtl")
	local baseLevel = ui.iconStage:GetFrameLevel()

	local visibleCount = 0
	for i = 1, count do
		local entry = list[i]
		local slot = AcquireSlot(entry.key)
		if UpdateOneSlot(slot, entry, now, dt, db, spec, halfSpan, span, baseLevel, i) then
			visibleCount = visibleCount + 1
		end
	end

	-- Always hide the meter smoothly when there are no visible cooldowns (outside Edit Mode / preview)
	local wantTrack = previewing or visibleCount > 0
	local targetTrackAlpha = wantTrack and 1.0 or 0.0
	local trackSpeed = wantTrack and 11.0 or 7.5
	if previewing and ui.trackAlpha < 0.01 then
		ui.trackAlpha = 1.0
	else
		ui.trackAlpha = ui.trackAlpha + (targetTrackAlpha - ui.trackAlpha) * (1.0 - math.exp(-trackSpeed * dt))
		if math.abs(ui.trackAlpha - targetTrackAlpha) < 0.008 then
			ui.trackAlpha = targetTrackAlpha
		end
	end

	if ui.trackAlpha > 0.005 then
		ui.trackFrame:SetAlpha(ui.trackAlpha)
		if not ui.trackFrame:IsShown() then ui.trackFrame:Show() end
	else
		ui.trackAlpha = 0
		ui.trackFrame:SetAlpha(0)
		if ui.trackFrame:IsShown() then ui.trackFrame:Hide() end
	end

	-- Pause OnUpdate completely once idle & track fade-out finishes (0 CPU between fights)
	if not previewing and count == 0 and ui.trackAlpha <= 0 then
		ui.animFrame:SetScript("OnUpdate", nil)
		ui.animRunning = false
		ui.lastTickTime = nil
	end
end

function ns:WakeTimeline()
	if not ui.animFrame then return end
	if not ui.animRunning then
		ui.animRunning = true
		ui.lastTickTime = GetTime()
		ui.animFrame:SetScript("OnUpdate", OnTick)
	end
	OnTick(ui.animFrame, nil)
end

---------------------------------------------------------------------------
-- Layout, position & apply
---------------------------------------------------------------------------
function ns:FrameSize()
	local db = ns.db
	local length = ns.Clamp(db.length or 340, ns.MIN_LENGTH, ns.MAX_LENGTH)
	local iconSize = ns.Clamp(db.iconSize or 36, ns.MIN_ICON, ns.MAX_ICON)
	local pad = ns.TRACK_CROSS_PAD
	local spec = ns.GetDirectionSpec(db.direction or "rtl")
	if spec.vertical then
		return iconSize + pad, length
	end
	return length, iconSize + pad
end

function ns:ApplyPosition()
	local db = ns.db
	local f = ui.mainFrame
	if not f then return end
	local scale = ns.Clamp(db.scale or 1.0, 0.5, 2.0)
	f:SetScale(scale)
	f:ClearAllPoints()
	f:SetPoint(db.point or "CENTER", UIParent, db.relPoint or "CENTER", db.x or 0, db.y or -180)
end

function ns:SavePosition()
	local f = ui.mainFrame
	if not f then return end
	local point, _, relPoint, x, y = f:GetPoint(1)
	if point and x and y then
		ns.db.point = point
		ns.db.relPoint = relPoint or point
		ns.db.x = math.floor(x + 0.5)
		ns.db.y = math.floor(y + 0.5)
	end
end

function ns:Layout()
	local db = ns.db
	local f = ui.mainFrame
	if not (db and f) then return end

	db.length = ns.Clamp(math.floor((db.length or 340) + 0.5), ns.MIN_LENGTH, ns.MAX_LENGTH)
	db.iconSize = ns.Clamp(math.floor((db.iconSize or 36) + 0.5), ns.MIN_ICON, ns.MAX_ICON)
	db.scale = ns.Clamp(db.scale or 1.0, 0.5, 2.0)
	db.maxTime = ns.Clamp(math.floor((db.maxTime or 60) + 0.5), ns.MIN_TIME, ns.MAX_TIME)

	local w, h = self:FrameSize()
	f:SetSize(w, h)

	-- Keep the frame's visual center fixed on screen when Scale changes
	if math.abs(f:GetScale() - db.scale) > 1e-4 then
		local cx, cy = f:GetCenter()
		local oldEff = f:GetEffectiveScale()
		f:SetScale(db.scale)
		local newEff = f:GetEffectiveScale()
		if cx and cy and oldEff and newEff and newEff > 0 then
			f:ClearAllPoints()
			f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * oldEff / newEff, cy * oldEff / newEff)
			self:SavePosition()
		end
	end

	EnsureCurves(db.maxTime)
	LayoutTrack()
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
	self:WakeTimeline()
end

function ns:Apply()
	self:ApplyPosition()
	self:Layout()
	self:ScanTrackedSources()
	self:RefreshCooldowns(false)
end

function ns:ResetLayout()
	local d = ns.DEFAULTS
	ns.db.point = d.point
	ns.db.relPoint = d.relPoint
	ns.db.x = d.x
	ns.db.y = d.y
	ns.db.length = d.length
	ns.db.iconSize = d.iconSize
	ns.db.readyIconSize = d.readyIconSize
	ns.db.scale = d.scale
	self:ApplyPosition()
	self:Layout()
	if ns.RefreshEditDialog then ns:RefreshEditDialog() end
end

function ns:InitTimeline()
	local f = CreateFrame("Frame", "DavesCooldownFrame", UIParent)
	f:SetFrameStrata("MEDIUM")
	f:SetFrameLevel(10)
	f:SetClampedToScreen(true)
	f:EnableMouse(false)
	ui.mainFrame = f
	ns.frame = f

	-- Track chrome starts strictly hidden until a cooldown or Edit Mode is active
	local track = CreateFrame("Frame", nil, f)
	track:SetAllPoints()
	track:SetFrameLevel(f:GetFrameLevel() + 1)
	track:SetAlpha(0)
	track:Hide()
	ui.trackFrame = track
	ui.trackAlpha = 0

	local bg = track:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetColorTexture(0.04, 0.05, 0.07, 0.52)
	ui.trackBg = bg

	local edgeA = track:CreateTexture(nil, "BORDER", nil, 0)
	edgeA:SetColorTexture(0.75, 0.72, 0.62, 0.24)
	ui.trackEdgeA = edgeA

	local edgeB = track:CreateTexture(nil, "BORDER", nil, 0)
	edgeB:SetColorTexture(0.75, 0.72, 0.62, 0.24)
	ui.trackEdgeB = edgeB

	local zero = track:CreateTexture(nil, "ARTWORK", nil, 2)
	zero:SetColorTexture(0.95, 0.80, 0.36, 0.62)
	ui.zeroLine = zero

	-- Stage hosting pooled icon carriers (levels 12..29, strictly below selection at 30)
	local stage = CreateFrame("Frame", nil, f)
	stage:SetAllPoints()
	stage:SetFrameLevel(f:GetFrameLevel() + 2)
	ui.iconStage = stage

	-- Dedicated child animation driver (keeps mainFrame OnUpdate untouched for Edit Mode dragging)
	ui.animFrame = CreateFrame("Frame", nil, f)
end
