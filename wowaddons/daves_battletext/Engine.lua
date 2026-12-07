-- daves_battletext / Engine.lua
-- Zero-allocation pooled 60fps SCT animation engine with 5 lanes, 6 motion styles
-- (Scroll, Fountain, Left Arc, Right Arc, Pop, Horizontal), independent Transition In/Out
-- effects (or Off), two-layer guaranteed zero-overlap spacing, smart rapid-hit merger,
-- and 0.00ms idle CPU (shared animator turns OnUpdate off when queue is empty).

local _, ns = ...

local MAX_ACTIVE_PER_LANE = 26
local GAP_X = 6
local GAP_Y = 5

local state = {
	lanes = {},
	pool = {},
	active = {},
	activeCount = 0,
	mergeQueue = {},      -- [mergeKey] = entry table
	mergeCount = 0,
	fountainFlip = {},
	laneScratch = {},     -- pre-allocated scratch array for zero-GC sorting
	spawnSeq = 0,
	animator = CreateFrame("Frame"), -- separate from Edit Mode lane frames!
	testTimer = nil,
}

ns.lanes = state.lanes

---------------------------------------------------------------------------
-- Pooled Entry Widget Construction & Complete Property Reset
---------------------------------------------------------------------------
local function CreateEntryFrame()
	local f = CreateFrame("Frame", nil, UIParent)
	f:SetSize(240, 30)
	f:EnableMouse(false)
	f:SetFrameStrata("LOW")

	local glow = f:CreateTexture(nil, "BACKGROUND")
	glow:SetTexture(ns.MEDIA.crit_glow)
	glow:SetBlendMode("ADD")
	glow:SetPoint("CENTER", f, "CENTER", 0, 0)
	glow:Hide()
	f.glow = glow

	local iconBox = CreateFrame("Frame", nil, f)
	iconBox:EnableMouse(false)
	iconBox:SetSize(20, 20)
	local icon = iconBox:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local iconBorder = iconBox:CreateTexture(nil, "OVERLAY")
	iconBorder:SetAllPoints(iconBox)
	iconBorder:SetTexture(ns.MEDIA.icon_border)
	iconBox:Hide()
	f.iconBox = iconBox
	f.icon = icon
	f.iconBorder = iconBorder

	local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetPoint("CENTER", f, "CENTER", 0, 0)
	text:SetJustifyH("CENTER")
	text:SetWordWrap(false)
	f.text = text

	f:Hide()
	return f
end

local function AcquireEntry(parent)
	local n = #state.pool
	local f
	if n > 0 then
		f = state.pool[n]
		state.pool[n] = nil
	else
		f = CreateEntryFrame()
	end
	f:SetParent(parent)
	f:ClearAllPoints()
	f:SetScale(1)
	f:SetAlpha(1)
	f.glow:Hide()
	f.glow:SetAlpha(0.75)
	f.glow:SetVertexColor(1, 1, 1, 1)
	f.iconBox:Hide()
	f.iconBox:ClearAllPoints()
	f.icon:ClearAllPoints()
	f.icon:SetPoint("TOPLEFT", 1, -1)
	f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	f.icon:SetTexture(nil)
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.icon:SetVertexColor(1, 1, 1, 1)
	f.icon:SetDesaturated(false)
	f.iconBorder:SetShown(true)
	f.text:ClearAllPoints()
	f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
	f.text:SetText("")
	f.text:SetTextColor(1, 1, 1)
	f.elapsed = 0
	f.duration = 1.85
	f.baseScale = 1
	f.lane = nil
	f.laneKey = nil
	f.style = "scroll"
	f.transIn = "none"
	f.transOut = "none"
	f.inFrac = 0.15
	f.outFrac = 0.27
	f.dropDist = 80
	f.dirSign = 1
	f.laneW = 220
	f.laneH = 180
	f.halfW = 110
	f.halfH = 90
	f.x0 = 0
	f.y0 = 0
	f.xDir = 1
	f.uOffset = 0
	f.curU = 0
	f.yPush = 0
	f.boxW = 90
	f.boxH = 22
	f.curX = 0
	f.curY = 0
	f.curScale = 1
	f.curAlpha = 1
	f.spawnSeq = 0
	f.isCrit = false
	f:Show()
	return f
end

local function ReleaseEntry(f)
	if not f then return end
	f.text:SetText("")
	f.icon:SetTexture(nil)
	f.iconBox:Hide()
	f.glow:Hide()
	f:ClearAllPoints()
	f:Hide()
	f:SetParent(UIParent)
	f:SetFrameStrata("LOW")
	state.pool[#state.pool + 1] = f
end

---------------------------------------------------------------------------
-- 5 Lane Frames (Owned & Attached to EditModeDialog in EditMode.lua)
---------------------------------------------------------------------------
function ns.ApplyLaneLayout(laneKey)
	local f = state.lanes[laneKey]
	local cfg = ns.db and ns.db.lanes and ns.db.lanes[laneKey]
	if not (f and cfg) then return end

	local w = ns.Clamp(cfg.width or 220, 110, 520)
	local h = ns.Clamp(cfg.height or 180, 70, 420)
	f:SetSize(w, h)
	f:ClearAllPoints()
	local pos = cfg.pos
	if type(pos) == "table" and pos[1] and pos[2] then
		f:SetPoint(pos[1], UIParent, pos[2], pos[3] or 0, pos[4] or 0)
	else
		local m = ns.LANE_META[laneKey]
		f:SetPoint("CENTER", UIParent, "CENTER", m.defaultX, m.defaultY)
	end
end

function ns.ApplyAllLaneLayouts()
	for i = 1, #ns.LANE_ORDER do
		ns.ApplyLaneLayout(ns.LANE_ORDER[i])
	end
end

function ns.UpdateLaneUnlockVisuals()
	local inEdit = EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()
	local showGuide = ns.unlocked or inEdit
	for i = 1, #ns.LANE_ORDER do
		local k = ns.LANE_ORDER[i]
		local f = state.lanes[k]
		if f and f.guideBg then
			local cfg = ns.db and ns.db.lanes and ns.db.lanes[k]
			f.guideBg:SetShown(showGuide)
			f.guideTitle:SetShown(showGuide)
			if showGuide and cfg then
				local onTag = cfg.enabled and "" or " (Off)"
				f.guideTitle:SetText(ns.LANE_META[k].label .. onTag)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Line Formatting Helper (Non-Secret & Secret-Safe Paths)
---------------------------------------------------------------------------
local function FormatTextForDisplay(opts)
	local db = ns.db
	local fmt = db.lineFormat or "icon_amt_spell"
	local prefix = opts.prefix or ""
	local suffix = opts.suffix or ""
	local spell = opts.spell
	local count = opts.count or 1
	local mult = (count > 1) and (" (x" .. count .. ")") or ""

	if opts.rawText then
		return opts.rawText .. mult
	end

	local amtStr = opts.amountText or (opts.amount and ns.FormatNumber(opts.amount)) or ""
	local core = prefix .. amtStr .. suffix

	if spell and spell ~= "" and (fmt == "icon_amt_spell" or fmt == "amt_spell" or fmt == "spell_amt") then
		if fmt == "spell_amt" then
			return spell .. " " .. core .. mult
		end
		return core .. " " .. spell .. mult
	end
	return core .. mult
end

---------------------------------------------------------------------------
-- Smooth Easing, Box-Fitted Motion, Transitions & Zero-Overlap Solver
---------------------------------------------------------------------------
local function SmoothStep(u)
	return u * u * (3.0 - 2.0 * u)
end

local function EaseOutCubic(u)
	local inv = 1.0 - u
	return 1.0 - inv * inv * inv
end

local function EaseOutBack(u, c1)
	local s = c1 or 1.70158
	local c3 = s + 1.0
	local inv = u - 1.0
	return 1.0 + c3 * inv * inv * inv + s * inv * inv
end

local function ComputeTiming(laneKey, style, transIn, laneW, laneH, globalSpeed, laneSpeed, lingerMult)
	local baseDur
	if laneKey == "notifications" then
		if style == "pop" then
			baseDur = 2.15
		elseif style == "horizontal" then
			baseDur = ns.Clamp(laneW / 80.0, 2.00, 3.80)
		else
			baseDur = ns.Clamp(laneH / 70.0, 2.00, 3.80)
		end
	elseif style == "pop" then
		baseDur = 1.45
	elseif style == "horizontal" then
		baseDur = ns.Clamp(laneW / 120.0, 1.25, 3.10)
	else
		baseDur = ns.Clamp(laneH / 120.0, 1.25, 3.10)
	end
	local effSpeed = ns.Clamp(globalSpeed * laneSpeed, 0.15, 3.5)
	local duration = (baseDur / effSpeed) * ns.Clamp(lingerMult or 1.0, 0.5, 2.5)
	local targetIn = 0.26
	if transIn == "pop" then
		targetIn = 0.36
	elseif transIn == "grow" or transIn == "slide" then
		targetIn = 0.32
	end
	local inSec = ns.Clamp(targetIn / globalSpeed, 0.15, 0.45)
	local outSec = ns.Clamp((laneKey == "notifications" and 0.65 or 0.50) / globalSpeed, 0.25, 0.85)
	local inFrac = ns.Clamp(inSec / duration, 0.04, 0.30)
	local outFrac = ns.Clamp(outSec / duration, 0.08, 0.36)
	local dropDist = ns.Clamp(laneH * 0.48, 56, 130)
	return duration, inFrac, outFrac, dropDist
end

local function EvalTransitionIn(kind, t, dirSign, style, inFrac)
	local win = inFrac or 0.16
	if kind == "none" or t >= win then
		return 1.0, 1.0, 0, 0
	end
	local u = ns.Clamp(t / math.max(0.01, win), 0, 1)
	if kind == "pop" then
		return SmoothStep(math.min(1.0, u * 3.0)), 0.35 + 0.65 * EaseOutBack(u, 3.6), 0, 0
	elseif kind == "grow" then
		return SmoothStep(math.min(1.0, u * 2.5)), 0.28 + 0.72 * EaseOutCubic(u), 0, 0
	elseif kind == "slide" then
		local e = EaseOutCubic(u)
		local off = -dirSign * (1.0 - e) * 38
		local a = SmoothStep(math.min(1.0, u * 2.6))
		if style == "horizontal" then
			return a, 1.0, off, 0
		end
		return a, 1.0, 0, off
	else -- "fade" (default)
		return SmoothStep(u), 1.0, 0, 0
	end
end

local function EvalTransitionOut(kind, prog, outFrac, dropDist)
	local win = outFrac or 0.27
	local outStart = 1.0 - win
	if kind == "none" or prog <= outStart then
		return 1.0, 1.0, 0
	end
	local v = ns.Clamp((prog - outStart) / math.max(0.01, win), 0, 1)
	if kind == "shrink" then
		local a = 1.0 - SmoothStep(ns.Clamp((v - 0.35) / 0.65, 0, 1))
		return a, 1.0 - 0.82 * SmoothStep(v), 0
	elseif kind == "zoom" then
		local a = 1.0 - SmoothStep(ns.Clamp((v - 0.10) / 0.90, 0, 1))
		return a, 1.0 + 0.60 * EaseOutCubic(v), 0
	elseif kind == "drop" then
		local a = 1.0 - SmoothStep(ns.Clamp((v - 0.38) / 0.62, 0, 1))
		return a, 1.0, -(dropDist or 80) * (v * v)
	else -- "fade" (default)
		return 1.0 - SmoothStep(v), 1.0, 0
	end
end

local function EvalPathPoint(f, u, t)
	local style = f.style
	if style == "scroll" then
		return 0, -f.dirSign * f.halfH + f.dirSign * (u * f.laneH)
	elseif style == "arc_left" then
		local x = f.halfW - math.sin(math.pi * u) * f.laneW
		local y = -f.dirSign * f.halfH + f.dirSign * (u * f.laneH)
		return x, y
	elseif style == "arc_right" then
		local x = -f.halfW + math.sin(math.pi * u) * f.laneW
		local y = -f.dirSign * f.halfH + f.dirSign * (u * f.laneH)
		return x, y
	elseif style == "fountain" then
		local k = (u - 0.62) / 0.62
		local parab = 1.0 - k * k
		local x = f.xDir * f.halfW * u
		local y = -f.dirSign * f.halfH + f.dirSign * (f.laneH * parab)
		return x, y
	elseif style == "horizontal" then
		local glide = 0.35 * t + 0.65 * EaseOutCubic(t)
		local x = -f.dirSign * f.halfW + f.dirSign * (glide * f.laneW)
		local y = f.y0 + f.yPush
		return x, y
	else -- "pop"
		local drift = math.min(16, f.laneH * 0.12)
		local y = f.y0 + f.dirSign * (t * drift) + f.yPush
		return f.x0, y
	end
end

local function EvalEntryFrame(f, t, maxAlpha)
	local style = f.style
	local isPathStyle = (style == "scroll" or style == "arc_left" or style == "arc_right" or style == "fountain")
	local u = isPathStyle and ns.Clamp(t + f.uOffset, 0, 1) or t
	f.curU = isPathStyle and (t + f.uOffset) or t

	local x, y = EvalPathPoint(f, u, t)
	local animScale = 1.0

	local inWin = f.inFrac or 0.18
	if style == "pop" then
		if f.transIn ~= "pop" and f.transIn ~= "grow" and f.transIn ~= "none" and t < inWin then
			animScale = 0.60 + 0.40 * EaseOutBack(t / inWin, 2.0)
		end
	elseif f.isCrit and f.transIn ~= "none" and f.transIn ~= "pop" and f.transIn ~= "grow" and t < inWin then
		animScale = 0.80 + 0.20 * EaseOutBack(t / inWin, 2.4)
	end

	local inA, inS, inOX, inOY = EvalTransitionIn(f.transIn, t, f.dirSign, style, inWin)
	local outProg = isPathStyle and math.max(t, u) or t
	local outA, outS, outOY = EvalTransitionOut(f.transOut, outProg, f.outFrac, f.dropDist)

	f.curX = x + inOX
	f.curY = y + inOY + outOY
	f.curScale = ns.Clamp(animScale * inS * outS, 0.12, 3.0)
	f.curAlpha = ns.Clamp(inA * outA * maxAlpha, 0, 1)
end

local function ApplyEntryTransform(f)
	local s = f.curScale
	f:SetScale(s)
	f:SetAlpha(f.curAlpha)
	f:SetPoint("CENTER", f.lane or f:GetParent(), "CENTER", f.curX / s, f.curY / s)
end

local function IsUpwardDropping(e)
	return e.transOut == "drop" and e.dirSign > 0 and e.curU > (1.0 - (e.outFrac or 0.27))
end

-- Layer 1: Style-aware spawn placement & parametric path cascade (zero allocations)
local function PlaceWithoutOverlap(f, laneKey, laneH, maxAlpha)
	local style = f.style
	local isPathStyle = (style == "scroll" or style == "arc_left" or style == "arc_right" or style == "fountain")
	local scratch = state.laneScratch
	local n = 0
	for i = 1, state.activeCount do
		local e = state.active[i]
		if e and e.laneKey == laneKey and e.curU < 1.0 and not (isPathStyle and IsUpwardDropping(e)) then
			n = n + 1
			scratch[n] = e
		end
	end
	for k = n + 1, #scratch do
		scratch[k] = nil
	end
	if n == 0 then return end

	local dirSign = f.dirSign
	local _, _, startOX, startOY = EvalTransitionIn(f.transIn, 0, dirSign, style, f.inFrac)
	local baseStartX, baseStartY = EvalPathPoint(f, 0, 0)
	local startX = baseStartX + startOX
	local startY = baseStartY + startOY

	if style == "scroll" or style == "arc_left" or style == "arc_right" then
		-- Sort active entries along path progress (smallest curU first) and cascade uOffset so arcs stay true
		for i = 2, n do
			local cur = scratch[i]
			local curKey = cur.curU
			local j = i - 1
			while j >= 1 and scratch[j].curU > curKey do
				scratch[j + 1] = scratch[j]
				j = j - 1
			end
			scratch[j + 1] = cur
		end
		local anchorY = startY
		local anchorH = f.boxH
		for i = 1, n do
			local e = scratch[i]
			local minGap = (anchorH + e.boxH) * 0.5 + GAP_Y
			local dist = (e.curY - anchorY) * dirSign
			if dist < minGap then
				local shift = minGap - dist
				e.uOffset = e.uOffset + (shift / math.max(1, e.laneH))
				EvalEntryFrame(e, e.elapsed / e.duration, maxAlpha)
			end
			anchorY = e.curY
			anchorH = e.boxH
		end
	elseif style == "horizontal" or style == "pop" then
		-- Find the closest open vertical band inside [-halfH, +halfH] that overlaps no active entry
		local step = f.boxH + GAP_Y + 2
		local maxHalf = math.max(step, laneH * 0.46)
		local maxSteps = math.max(1, math.floor(maxHalf / step))
		local chosenY = nil
		for ring = 0, maxSteps do
			for sgnIdx = 1, (ring == 0 and 1 or 2) do
				local candY = (sgnIdx == 1) and (ring * step * dirSign) or (-ring * step * dirSign)
				local blocked = false
				for i = 1, n do
					local e = scratch[i]
					local minY = (f.boxH + e.boxH) * 0.5 + GAP_Y
					if math.abs(e.curY - candY) < minY or math.abs(e.curY - (candY + startOY)) < minY then
						blocked = true
						break
					end
				end
				if not blocked then
					chosenY = candY
					break
				end
			end
			if chosenY ~= nil then break end
		end
		if chosenY ~= nil then
			f.y0 = chosenY
		else
			f.y0 = 0
			local centerY = 0
			for i = 1, n do
				local e = scratch[i]
				local minY = (f.boxH + e.boxH) * 0.5 + GAP_Y
				if math.abs(e.curY - centerY) < minY then
					local pDir = (e.curY > centerY) and 1 or ((e.curY < centerY) and -1 or dirSign)
					local shift = minY - (e.curY - centerY) * pDir
					if shift > 0 then
						e.yPush = e.yPush + pDir * shift
						e.curY = e.curY + pDir * shift
					end
				end
			end
		end
	else -- "fountain"
		for i = 1, n do
			local e = scratch[i]
			local hw = (f.boxW + e.boxW) * 0.5 + GAP_X
			local hh = (f.boxH + e.boxH) * 0.5 + GAP_Y
			if math.abs(e.curX - startX) < hw and math.abs(e.curY - startY) < hh then
				local dist = (e.curY - startY) * dirSign
				local shift = hh - dist
				if shift > 0 then
					e.uOffset = e.uOffset + ns.Clamp(shift / math.max(60, e.laneH * 1.4), 0.04, 0.24)
					EvalEntryFrame(e, e.elapsed / e.duration, maxAlpha)
				end
			end
		end
	end
end

-- Layer 2: Live per-frame 2D AABB separation across same-lane entries (zero allocations)
local function ResolveLiveOverlaps(maxAlpha)
	local count = state.activeCount
	if count < 2 then return end
	local active = state.active
	for _ = 1, 2 do
		local moved = false
		for i = 1, count - 1 do
			local a = active[i]
			for j = i + 1, count do
				local b = active[j]
				if a.laneKey == b.laneKey and a.curU < 1.0 and b.curU < 1.0 then
					local sA = (a.curScale > 1.0) and a.curScale or 1.0
					local sB = (b.curScale > 1.0) and b.curScale or 1.0
					local hw = (a.boxW * sA + b.boxW * sB) * 0.5 + GAP_X
					local hh = (a.boxH * sA + b.boxH * sB) * 0.5 + GAP_Y
					if math.abs(a.curX - b.curX) < hw and math.abs(a.curY - b.curY) < hh then
						local aOlder = (a.elapsed > b.elapsed) or (a.elapsed == b.elapsed and a.spawnSeq < b.spawnSeq)
						local older = aOlder and a or b
						local newer = aOlder and b or a
						local style = older.style
						if style == "scroll" or style == "arc_left" or style == "arc_right" or style == "fountain" then
							if not IsUpwardDropping(older) then
								local pathYDir = (style == "fountain" and older.curU > 0.62) and -older.dirSign or older.dirSign
								local sep = hh - (older.curY - newer.curY) * pathYDir
								if sep > 0.5 then
									local denom = (style == "fountain") and math.max(60, older.laneH * 1.4) or math.max(1, older.laneH)
									local du = sep / denom
									if style == "fountain" then du = ns.Clamp(du, 0.02, 0.22) end
									older.uOffset = older.uOffset + du
									EvalEntryFrame(older, older.elapsed / older.duration, maxAlpha)
									moved = true
								end
							end
						else -- "horizontal" or "pop"
							local pushDir = (older.curY > newer.curY) and 1 or ((older.curY < newer.curY) and -1 or older.dirSign)
							local sep = hh - (older.curY - newer.curY) * pushDir
							if sep > 0.5 then
								older.yPush = older.yPush + pushDir * sep
								older.curY = older.curY + pushDir * sep
								moved = true
							end
						end
					end
				end
			end
		end
		if not moved then break end
	end
end

---------------------------------------------------------------------------
-- Animator & Merge Flusher (Zero Idle CPU)
---------------------------------------------------------------------------
local function EnsureAnimator()
	if (state.activeCount > 0 or state.mergeCount > 0) and not state.animator:GetScript("OnUpdate") then
		state.animator:SetScript("OnUpdate", state.onUpdate)
	end
end

local function SpawnNow(opts)
	local db = ns.db
	if not db then return end
	local isTest = opts.isTest == true
	if not db.enabled and not isTest then return end

	local laneKey = opts.lane or "outgoing"
	if not opts.forceLane and opts.isCrit and db.lanes.crits and db.lanes.crits.enabled and (laneKey == "outgoing" or laneKey == "healing") then
		laneKey = "crits"
	end

	local lane = state.lanes[laneKey]
	local cfg = db.lanes and db.lanes[laneKey]
	if not (lane and cfg) then return end
	if not cfg.enabled and not isTest then return end

	-- Cap per-lane active entries (evict truly oldest via O(1) swap-remove)
	local laneCount = 0
	local oldestIdx = nil
	local oldestElapsed = -1
	for i = 1, state.activeCount do
		local e = state.active[i]
		if e.laneKey == laneKey then
			laneCount = laneCount + 1
			if (e.elapsed or 0) > oldestElapsed then
				oldestElapsed = e.elapsed or 0
				oldestIdx = i
			end
		end
	end
	if laneCount >= MAX_ACTIVE_PER_LANE and oldestIdx then
		ReleaseEntry(state.active[oldestIdx])
		state.active[oldestIdx] = state.active[state.activeCount]
		state.active[state.activeCount] = nil
		state.activeCount = state.activeCount - 1
	end

	local f = AcquireEntry(lane)
	local inEdit = EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()
	if isTest or inEdit then
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetFrameLevel(200)
	else
		f:SetFrameStrata("LOW")
		f:SetFrameLevel(lane:GetFrameLevel() + 2)
	end
	local baseFont = ns.Clamp((cfg.fontSize or 18) * (db.globalScale or 1.0), 10, 56)
	local isCrit = opts.isCrit == true
	-- Dedicated Critical Strikes and Notifications lanes use their own exact Font Size slider without extra critScale multiplication
	local applyCritBoost = isCrit and (laneKey ~= "crits") and (laneKey ~= "notifications")
	local fontSz = ns.Clamp(applyCritBoost and math.floor(baseFont * (db.critScale or 1.42) + 0.5) or math.floor(baseFont + 0.5), 8, 64)

	local fontKey = ns.GetLaneFontKey and ns.GetLaneFontKey(laneKey) or (cfg.font or db.font)
	ns.ApplyFont(f.text, fontKey, fontSz, db.fontOutline, db.fontShadow)
	local r, g, b = opts.r or 1, opts.g or 1, opts.b or 1
	f.text:SetTextColor(r, g, b)

	-- Secret-safe text assignment
	if opts.secretFormat then
		if opts.secretValue2 ~= nil then
			f.text:SetFormattedText(opts.secretFormat, opts.secretValue, opts.secretValue2)
		else
			f.text:SetFormattedText(opts.secretFormat, opts.secretValue)
		end
	elseif opts.secretText ~= nil then
		f.text:SetText(opts.secretText)
	else
		f.text:SetText(FormatTextForDisplay(opts))
	end

	local wantIcon = (db.showIcons ~= false) and (opts.icon ~= nil)
	local iconScale = ns.Clamp(db.iconScale or 1.0, 0.60, 1.80)
	local iconSz = math.max(10, math.floor(fontSz * 1.05 * iconScale + 0.5))
	local iconGap = math.max(3, math.floor(iconSz * 0.18 + 0.5))
	if wantIcon then
		local showBorder = (db.iconBorder ~= false)
		f.iconBox:SetSize(iconSz, iconSz)
		f.icon:ClearAllPoints()
		if showBorder then
			f.icon:SetPoint("TOPLEFT", 1, -1)
			f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		else
			f.icon:SetAllPoints(f.iconBox)
		end
		f.icon:SetTexture(opts.icon)
		f.iconBorder:SetShown(showBorder)
		f.iconBox:ClearAllPoints()
		f.text:ClearAllPoints()
		local halfShift = math.floor((iconSz + iconGap) * 0.5 + 0.5)
		if db.iconSide == "right" then
			f.iconBox:SetPoint("LEFT", f.text, "RIGHT", iconGap, 0)
			f.text:SetPoint("CENTER", f, "CENTER", -halfShift, 0)
		else
			f.iconBox:SetPoint("RIGHT", f.text, "LEFT", -iconGap, 0)
			f.text:SetPoint("CENTER", f, "CENTER", halfShift, 0)
		end
		f.iconBox:Show()
	else
		f.iconBox:Hide()
		f.text:ClearAllPoints()
		f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
	end

	local style = cfg.style or "scroll"
	local dirSign = (cfg.dir == "down") and -1 or 1
	local laneW = lane:GetWidth() or 220
	local laneH = lane:GetHeight() or 180
	local globalSpeed = ns.Clamp(db.animSpeed or 1.0, 0.4, 2.5)
	local defaultLaneSpeed = (ns.LANE_META[laneKey] and ns.LANE_META[laneKey].speed) or 1.0
	local laneSpeed = ns.Clamp(cfg.speed or defaultLaneSpeed, 0.20, 2.5)
	local maxAlpha = ns.Clamp(db.laneAlpha or 1.0, 0.2, 1.0)

	-- Measure actual rendered text box (secret-safe fallback when restricted)
	local rawW = f.text:GetStringWidth()
	local rawH = f.text:GetStringHeight()
	local textW = (ns.IsNotSecret(rawW) and rawW > 0) and rawW or (fontSz * 5.2)
	local textH = (ns.IsNotSecret(rawH) and rawH > 0) and rawH or (fontSz * 1.15)
	local iconExtra = wantIcon and (iconSz + iconGap) or 0
	f.boxW = textW + iconExtra + 4
	f.boxH = math.max(textH, wantIcon and iconSz or 0) + 4

	if isCrit and db.critGlow then
		f.glow:SetSize(math.max(96, f.boxW * 1.35), math.max(40, f.boxH * 1.9))
		f.glow:SetVertexColor(r, g, b, 0.72)
		f.glow:Show()
	end

	state.spawnSeq = state.spawnSeq + 1
	f.spawnSeq = state.spawnSeq
	f.lane = lane
	f.laneKey = laneKey
	f.style = style
	f.transIn = db.transitionIn or "none"
	f.transOut = db.transitionOut or "none"
	f.dirSign = dirSign
	f.laneW = math.max(40, laneW)
	f.laneH = math.max(40, laneH)
	f.halfW = f.laneW * 0.5
	f.halfH = f.laneH * 0.5
	f.isCrit = isCrit
	f.elapsed = 0
	f.duration, f.inFrac, f.outFrac, f.dropDist = ComputeTiming(laneKey, style, f.transIn, f.laneW, f.laneH, globalSpeed, laneSpeed, opts.linger)
	f.baseScale = 1
	f.uOffset = 0
	f.curU = 0
	f.yPush = 0

	local flip = state.fountainFlip[laneKey] or 1
	state.fountainFlip[laneKey] = -flip
	f.xDir = flip

	if style == "pop" then
		f.x0 = flip * math.min(12, f.halfW * 0.14)
		f.y0 = 0
	else
		f.x0 = 0
		f.y0 = 0
	end

	PlaceWithoutOverlap(f, laneKey, f.laneH, maxAlpha)
	EvalEntryFrame(f, 0, maxAlpha)
	ApplyEntryTransform(f)
	state.activeCount = state.activeCount + 1
	state.active[state.activeCount] = f
	EnsureAnimator()
end

function ns.EmitText(opts)
	if not opts then return end
	local db = ns.db
	if not db then return end
	if not db.enabled and not opts.isTest then return end

	-- Secret values or non-mergeable events bypass merge buffer directly
	local canMerge = db.mergeEnabled
		and opts.mergeKey
		and (not opts.secretFormat)
		and (opts.secretText == nil)
		and ns.IsNotSecret(opts.amount)

	if not canMerge then
		SpawnNow(opts)
		return
	end

	local key = (opts.lane or "outgoing") .. ":" .. tostring(opts.mergeKey) .. (opts.isCrit and ":C" or "")
	local existing = state.mergeQueue[key]
	if existing then
		existing.amount = (existing.amount or 0) + (opts.amount or 0)
		existing.count = (existing.count or 1) + 1
		if opts.icon ~= nil and existing.icon == nil then existing.icon = opts.icon end
	else
		opts.count = 1
		opts.flushAt = GetTime() + ns.Clamp(db.mergeWindow or 0.35, 0.1, 1.2)
		state.mergeQueue[key] = opts
		state.mergeCount = state.mergeCount + 1
		EnsureAnimator()
	end
end

state.onUpdate = function(_, elapsed)
	local now = GetTime()
	local maxAlpha = ns.Clamp((ns.db and ns.db.laneAlpha) or 1.0, 0.2, 1.0)

	-- 1. Flush matured merge-buffer buckets
	if state.mergeCount > 0 then
		for key, item in pairs(state.mergeQueue) do
			if now >= item.flushAt then
				state.mergeQueue[key] = nil
				state.mergeCount = state.mergeCount - 1
				SpawnNow(item)
			end
		end
	end

	-- 2. Advance active animations
	local i = 1
	while i <= state.activeCount do
		local f = state.active[i]
		f.elapsed = f.elapsed + elapsed
		local t = f.elapsed / f.duration
		local u = t + f.uOffset

		if t >= 1.0 or u >= 1.0 then
			ReleaseEntry(f)
			state.active[i] = state.active[state.activeCount]
			state.active[state.activeCount] = nil
			state.activeCount = state.activeCount - 1
		else
			EvalEntryFrame(f, t, maxAlpha)
			i = i + 1
		end
	end

	-- 3. Enforce zero-overlap across active entries, prune entries pushed past the box edge, and apply transforms
	ResolveLiveOverlaps(maxAlpha)
	local k = 1
	while k <= state.activeCount do
		local f = state.active[k]
		if f.curU >= 1.0 then
			ReleaseEntry(f)
			state.active[k] = state.active[state.activeCount]
			state.active[state.activeCount] = nil
			state.activeCount = state.activeCount - 1
		else
			ApplyEntryTransform(f)
			k = k + 1
		end
	end

	-- 4. Stop OnUpdate completely when idle (0.00ms idle CPU)
	if state.activeCount == 0 and state.mergeCount == 0 then
		state.animator:SetScript("OnUpdate", nil)
	end
end

---------------------------------------------------------------------------
-- Live Test Simulator (/dbt test, per-lane Test buttons, and live Color previews)
---------------------------------------------------------------------------
local COLOR_PREVIEW_LANE = {
	physical = "outgoing",
	holy = "outgoing",
	fire = "outgoing",
	nature = "outgoing",
	frost = "outgoing",
	shadow = "outgoing",
	arcane = "outgoing",
	incomingPhysical = "incoming",
	incomingSpell = "incoming",
	mitigation = "incoming",
	pet = "incoming",
	heal = "healing",
	healCrit = "healing",
	energize = "healing",
}

function ns.TestColorSample(colorKey, label)
	local r, g, b = ns.GetColor(colorKey)
	local lane = COLOR_PREVIEW_LANE[colorKey] or "notifications"
	if lane == "outgoing" then
		ns.EmitText({ lane = "outgoing", isTest = true, forceLane = true, amount = 1480, spell = label or colorKey, icon = "Interface\\Icons\\Ability_Warrior_SavageBlow", r = r, g = g, b = b })
	elseif lane == "incoming" then
		ns.EmitText({ lane = "incoming", isTest = true, forceLane = true, prefix = "-", amount = 340, spell = label or colorKey, r = r, g = g, b = b })
	elseif lane == "healing" then
		ns.EmitText({ lane = "healing", isTest = true, forceLane = true, prefix = "+", amount = 1260, spell = label or colorKey, isCrit = (colorKey == "healCrit"), icon = "Interface\\Icons\\Spell_Holy_FlashHeal", r = r, g = g, b = b })
	else
		ns.EmitText({ lane = "notifications", isTest = true, forceLane = true, rawText = (label or colorKey) .. "!", isCrit = (colorKey == "proc" or colorKey == "warning"), r = r, g = g, b = b })
	end
end

function ns.TestLane(laneKey)
	local hasCritsLane = ns.db and ns.db.lanes and ns.db.lanes.crits and ns.db.lanes.crits.enabled == true
	if laneKey == "outgoing" then
		local _, pr, pg, pb = ns.GetSchoolInfo(1)
		local _, fr, fg, fb = ns.GetSchoolInfo(16)
		local _, ir, ig, ib = ns.GetSchoolInfo(4)
		ns.EmitText({ lane = "outgoing", isTest = true, forceLane = true, amount = 842, spell = "Mortal Strike", icon = "Interface\\Icons\\Ability_Warrior_SavageBlow", r = pr, g = pg, b = pb })
		C_Timer.After(0.22, function()
			ns.EmitText({ lane = "outgoing", isTest = true, forceLane = true, amount = 1140, spell = "Frostbolt", icon = "Interface\\Icons\\Spell_Frost_FrostBolt02", r = fr, g = fg, b = fb })
		end)
		C_Timer.After(0.44, function()
			ns.EmitText({ lane = "outgoing", isTest = true, forceLane = true, amount = 2380, spell = hasCritsLane and "Fireball" or "Pyroblast!", isCrit = not hasCritsLane, icon = "Interface\\Icons\\Spell_Fire_Fireball02", r = ir, g = ig, b = ib })
		end)
	elseif laneKey == "incoming" then
		local sr, sg, sb = ns.GetColor("incomingSpell")
		local pr, pg, pb = ns.GetColor("incomingPhysical")
		local mr, mg, mb = ns.GetColor("mitigation")
		ns.EmitText({ lane = "incoming", isTest = true, forceLane = true, prefix = "-", amount = 315, spell = "Shadow Bolt", icon = "Interface\\Icons\\Spell_Shadow_ShadowBolt", r = sr, g = sg, b = sb })
		C_Timer.After(0.22, function()
			ns.EmitText({ lane = "incoming", isTest = true, forceLane = true, prefix = "-", amount = 210, spell = "Melee", r = pr, g = pg, b = pb })
		end)
		C_Timer.After(0.44, function()
			ns.EmitText({ lane = "incoming", isTest = true, forceLane = true, rawText = "PARRY!", r = mr, g = mg, b = mb })
		end)
		C_Timer.After(0.66, function()
			local sIcon = (ns.SpellMatch and ns.SpellMatch.GetShieldIcon and ns.SpellMatch.GetShieldIcon()) or "Interface\\Icons\\INV_Shield_06"
			local blockSuffix = (ns.db and ns.db.showIcons == false) and " - (42 Block)" or " - (42)"
			ns.EmitText({ lane = "incoming", isTest = true, forceLane = true, prefix = "-", amount = 148, suffix = blockSuffix, icon = sIcon, r = pr, g = pg, b = pb })
		end)
	elseif laneKey == "healing" then
		local hr, hg, hb = ns.GetColor("heal")
		local cr, cg, cb = ns.GetColor("healCrit")
		ns.EmitText({ lane = "healing", isTest = true, forceLane = true, prefix = "+", amount = 1260, spell = "Flash Heal", icon = "Interface\\Icons\\Spell_Holy_FlashHeal", r = hr, g = hg, b = hb })
		C_Timer.After(0.22, function()
			ns.EmitText({ lane = "healing", isTest = true, forceLane = true, prefix = "+", amount = 420, spell = "Renew", icon = "Interface\\Icons\\Spell_Holy_Renew", r = hr, g = hg, b = hb })
		end)
		C_Timer.After(0.44, function()
			ns.EmitText({ lane = "healing", isTest = true, forceLane = true, prefix = "+", amount = 2490, spell = hasCritsLane and "Greater Heal" or "Greater Heal!", isCrit = not hasCritsLane, icon = "Interface\\Icons\\Spell_Holy_GreaterHeal", r = cr, g = cg, b = cb })
		end)
	elseif laneKey == "crits" then
		local _, pr, pg, pb = ns.GetSchoolInfo(1)
		local _, fr, fg, fb = ns.GetSchoolInfo(4)
		local _, ar, ag, ab = ns.GetSchoolInfo(64)
		ns.EmitText({ lane = "crits", isTest = true, forceLane = true, amount = 4620, spell = "Execute!", isCrit = true, icon = "Interface\\Icons\\INV_Sword_48", r = pr, g = pg, b = pb })
		C_Timer.After(0.22, function()
			ns.EmitText({ lane = "crits", isTest = true, forceLane = true, amount = 3890, spell = "Pyroblast!", isCrit = true, icon = "Interface\\Icons\\Spell_Fire_Fireball02", r = fr, g = fg, b = fb })
		end)
		C_Timer.After(0.44, function()
			ns.EmitText({ lane = "crits", isTest = true, forceLane = true, amount = 3120, spell = "Starfire!", isCrit = true, icon = "Interface\\Icons\\Spell_Arcane_StarFire", r = ar, g = ag, b = ab })
		end)
	else
		local pr, pg, pb = ns.GetColor("proc")
		local lr, lg, lb = ns.GetColor("loot")
		local sr, sg, sb = ns.GetColor("summary")
		ns.EmitText({ lane = "notifications", isTest = true, forceLane = true, rawText = "Overpower!", icon = "Interface\\Icons\\Ability_MeleeDamage", isCrit = true, r = pr, g = pg, b = pb })
		C_Timer.After(0.35, function()
			ns.EmitText({ lane = "notifications", isTest = true, forceLane = true, rawText = "+ Linen Cloth x3", icon = "Interface\\Icons\\INV_Fabric_Linen_01", linger = 1.15, r = lr, g = lg, b = lb })
		end)
		C_Timer.After(0.70, function()
			ns.EmitText({ lane = "notifications", isTest = true, forceLane = true, rawText = "Fight 14s: 3.4k dmg (242 DPS)", linger = 1.35, r = sr, g = sg, b = sb })
		end)
	end
end

function ns.RunTestBurst()
	local cmr, cmg, cmb = ns.GetColor("combat")
	local _, pr, pg, pb = ns.GetSchoolInfo(1)
	local sr, sg, sb = ns.GetColor("incomingSpell")
	local hcr, hcg, hcb = ns.GetColor("healCrit")
	local _, fr, fg, fb = ns.GetSchoolInfo(4)
	local pcr, pcg, pcb = ns.GetColor("proc")
	local xr, xg, xb = ns.GetColor("xp")
	local seq = {
		{ 0.00, { lane = "notifications", isTest = true, rawText = "+ Combat", r = cmr, g = cmg, b = cmb } },
		{ 0.10, { lane = "outgoing", isTest = true, amount = 420, spell = "Heroic Strike", icon = "Interface\\Icons\\Ability_Rogue_Ambush", r = pr, g = pg, b = pb } },
		{ 0.25, { lane = "outgoing", isTest = true, amount = 185, spell = "Swipe", mergeKey = "test_swipe", icon = "Interface\\Icons\\INV_Misc_MonsterClaw_03", r = pr, g = pg, b = pb } },
		{ 0.30, { lane = "outgoing", isTest = true, amount = 192, spell = "Swipe", mergeKey = "test_swipe", icon = "Interface\\Icons\\INV_Misc_MonsterClaw_03", r = pr, g = pg, b = pb } },
		{ 0.34, { lane = "outgoing", isTest = true, amount = 178, spell = "Swipe", mergeKey = "test_swipe", icon = "Interface\\Icons\\INV_Misc_MonsterClaw_03", r = pr, g = pg, b = pb } },
		{ 0.45, { lane = "incoming", isTest = true, prefix = "-", amount = 248, spell = "Shadow", icon = "Interface\\Icons\\Spell_Shadow_ShadowBolt", r = sr, g = sg, b = sb } },
		{ 0.65, { lane = "healing", isTest = true, prefix = "+", amount = 1480, spell = "Greater Heal", isCrit = true, icon = "Interface\\Icons\\Spell_Holy_GreaterHeal", r = hcr, g = hcg, b = hcb } },
		{ 0.85, { lane = "outgoing", isTest = true, amount = 3290, spell = "Execute!", isCrit = true, icon = "Interface\\Icons\\INV_Sword_48", r = fr, g = fg, b = fb } },
		{ 1.05, { lane = "notifications", isTest = true, rawText = "Overpower!", isCrit = true, icon = "Interface\\Icons\\Ability_MeleeDamage", r = pcr, g = pcg, b = pcb } },
		{ 1.35, { lane = "notifications", isTest = true, rawText = "+450 XP", r = xr, g = xg, b = xb } },
	}
	for i = 1, #seq do
		local delay, payload = seq[i][1], seq[i][2]
		C_Timer.After(delay, function() ns.EmitText(payload) end)
	end
end

function ns.InitEngine()
	for i = 1, #ns.LANE_ORDER do
		local k = ns.LANE_ORDER[i]
		local f = CreateFrame("Frame", "DavesBattleTextLane_" .. k, UIParent)
		f:SetFrameStrata("LOW")
		f:EnableMouse(false)

		local guideBg = f:CreateTexture(nil, "BACKGROUND")
		guideBg:SetAllPoints()
		guideBg:SetColorTexture(0.08, 0.07, 0.05, 0.55)
		guideBg:Hide()
		f.guideBg = guideBg

		local guideTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		guideTitle:SetPoint("TOP", f, "TOP", 0, -6)
		guideTitle:SetTextColor(0.96, 0.82, 0.36)
		guideTitle:Hide()
		f.guideTitle = guideTitle

		f.laneKey = k
		state.lanes[k] = f
	end
	ns.ApplyAllLaneLayouts()
end
