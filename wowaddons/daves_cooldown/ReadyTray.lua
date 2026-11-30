-- daves_cooldown / ReadyTray.lua
-- Docked Ready Skills icon bar anchored to Left, Top, Right, or Bottom of the cooldown bar.
-- Keeps watched skills in their fixed configured order: full color when off cooldown (ready),
-- greyed out in place while on cooldown, with a live preview in Edit Mode.

local _, ns = ...

local ICON_INSET = 2
local ICON_CROP_LO, ICON_CROP_HI = 0.07, 0.93
local TRAY_GAP = 8
local ICON_SPACING = 4
local SCALE_BOTTOM_PAD = 14   -- extra clearance when horizontal time-scale labels sit under the bar
local SCALE_RIGHT_PAD = 28    -- extra clearance when vertical time-scale labels sit right of the bar

local ui = {
	tray = nil,
	hint = nil,
	pool = {},
	displayBuf = {},
	readyBuf = {},
}

local function CreateReadySlot()
	local f = CreateFrame("Frame", nil, ui.tray)
	f:SetSize(32, 32)
	f:Hide()

	local bg = f:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetPoint("TOPLEFT", ICON_INSET - 1, -(ICON_INSET - 1))
	bg:SetPoint("BOTTOMRIGHT", -(ICON_INSET - 1), ICON_INSET - 1)
	bg:SetColorTexture(0.04, 0.04, 0.06, 0.92)

	local icon = f:CreateTexture(nil, "ARTWORK", nil, 0)
	icon:SetPoint("TOPLEFT", ICON_INSET, -ICON_INSET)
	icon:SetPoint("BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
	icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)

	local border = f:CreateTexture(nil, "OVERLAY", nil, 1)
	border:SetAllPoints()
	border:SetTexture(ns.MEDIA .. "IconFrame.tga")

	return {
		frame = f,
		icon = icon,
		border = border,
	}
end

local function ResetSlot(slot)
	slot.frame:ClearAllPoints()
	slot.frame:SetAlpha(1)
	slot.icon:SetTexture(nil)
	slot.icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
	slot.icon:SetVertexColor(1, 1, 1, 1)
	slot.icon:SetDesaturated(false)
	slot.icon:SetAlpha(1)
	slot.border:SetVertexColor(1, 1, 1, 1)
	slot.border:SetAlpha(1)
	slot.frame:Hide()
end

local function AcquireSlot(index)
	local slot = ui.pool[index]
	if not slot then
		slot = CreateReadySlot()
		ui.pool[index] = slot
	end
	return slot
end

local function LayoutTrayIcons(count, sz, readyPos, barVertical, barW, showScale, isSamplePreview)
	local tray = ui.tray
	local main = ns.frame
	local step = sz + ICON_SPACING

	local cols, rows, growLeft, growUp
	if readyPos == "top" or readyPos == "bottom" then
		local maxFit = barVertical and 4 or math.max(4, math.floor((barW + ICON_SPACING) / step))
		cols = math.min(count, maxFit)
		rows = math.ceil(count / cols)
		growLeft = false
		growUp = (readyPos == "top")
	elseif barVertical then
		-- Beside a vertical cooldown bar: stack vertically in a tidy column
		local barLen = ns.Clamp((ns.db and ns.db.length) or 340, ns.MIN_LENGTH, ns.MAX_LENGTH)
		local maxRows = math.max(4, math.floor((barLen + ICON_SPACING) / step))
		rows = math.min(count, maxRows)
		cols = math.ceil(count / rows)
		growLeft = (readyPos == "left")
		growUp = false
	else
		-- Beside a horizontal cooldown bar: always read 1..N left-to-right
		cols = math.min(count, 8)
		rows = math.ceil(count / cols)
		growLeft = false
		growUp = false
	end

	local trayW = cols * sz + (cols - 1) * ICON_SPACING
	local trayH = rows * sz + (rows - 1) * ICON_SPACING
	tray:SetSize(math.max(1, trayW), math.max(1, trayH))

	tray:ClearAllPoints()
	if readyPos == "left" then
		tray:SetPoint("RIGHT", main, "LEFT", -TRAY_GAP, 0)
	elseif readyPos == "right" then
		local pad = (barVertical and showScale) and SCALE_RIGHT_PAD or 0
		tray:SetPoint("LEFT", main, "RIGHT", TRAY_GAP + pad, 0)
	elseif readyPos == "top" then
		tray:SetPoint("BOTTOM", main, "TOP", 0, TRAY_GAP)
	else -- "bottom"
		local pad = (not barVertical and showScale) and SCALE_BOTTOM_PAD or 0
		tray:SetPoint("TOP", main, "BOTTOM", 0, -(TRAY_GAP + pad))
	end

	local isVerticalCol = (barVertical and (readyPos == "left" or readyPos == "right"))

	for i = 1, count do
		local slot = AcquireSlot(i)
		local tex = ui.displayBuf[i]
		local isReady = ui.readyBuf[i] ~= false
		slot.icon:SetTexture(tex)
		slot.icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
		if isSamplePreview then
			slot.icon:SetDesaturated(false)
			slot.icon:SetVertexColor(1, 1, 1, 1)
			slot.border:SetVertexColor(1, 1, 1, 1)
			slot.frame:SetAlpha(0.55)
		elseif isReady then
			slot.icon:SetDesaturated(false)
			slot.icon:SetVertexColor(1, 1, 1, 1)
			slot.border:SetVertexColor(1, 1, 1, 1)
			slot.frame:SetAlpha(1.0)
		else
			slot.icon:SetDesaturated(true)
			slot.icon:SetVertexColor(0.52, 0.52, 0.52, 1)
			slot.border:SetVertexColor(0.60, 0.60, 0.60, 1)
			slot.frame:SetAlpha(0.68)
		end
		slot.frame:SetSize(sz, sz)
		slot.frame:ClearAllPoints()

		if isVerticalCol then
			local rowIdx = (i - 1) % rows
			local colIdx = math.floor((i - 1) / rows)
			local x = growLeft and (-colIdx * step) or (colIdx * step)
			local anchor = growLeft and "TOPRIGHT" or "TOPLEFT"
			slot.frame:SetPoint(anchor, tray, anchor, x, -rowIdx * step)
		else
			local colIdx = (i - 1) % cols
			local rowIdx = math.floor((i - 1) / cols)
			-- Always read 1..N left-to-right so visual order matches the Ready Skills picker
			local rowItems = math.min(cols, count - rowIdx * cols)
			local rowW = rowItems * sz + (rowItems - 1) * ICON_SPACING
			if readyPos == "top" or readyPos == "bottom" then
				local x = (trayW - rowW) * 0.5 + colIdx * step
				local y = growUp and (rowIdx * step) or (-rowIdx * step)
				local anchor = growUp and "BOTTOMLEFT" or "TOPLEFT"
				slot.frame:SetPoint(anchor, tray, anchor, x, y)
			else
				local x = colIdx * step
				slot.frame:SetPoint("TOPLEFT", tray, "TOPLEFT", x, -rowIdx * step)
			end
		end
		slot.frame:Show()
	end

	for i = count + 1, #ui.pool do
		ResetSlot(ui.pool[i])
	end

	if isSamplePreview and ui.hint then
		ui.hint:ClearAllPoints()
		if readyPos == "bottom" then
			ui.hint:SetPoint("TOP", tray, "BOTTOM", 0, -2)
		else
			ui.hint:SetPoint("BOTTOM", tray, "TOP", 0, 2)
		end
		ui.hint:SetText("Ready (add skills in settings)")
		ui.hint:Show()
	elseif ui.hint then
		ui.hint:Hide()
	end

	tray:Show()
end

function ns:RefreshReadyTray()
	if not ui.tray or not ns.db then return end
	local db = ns.db

	if db.showReady == false then
		for i = 1, #ui.pool do ResetSlot(ui.pool[i]) end
		if ui.hint then ui.hint:Hide() end
		ui.tray:Hide()
		return
	end

	local previewing = ns.inEditMode or (ns.IsTimelinePreviewing and ns.IsTimelinePreviewing())
	local watched = ns.GetReadyList()
	local buf = ui.displayBuf
	local readyBuf = ui.readyBuf
	wipe(buf)
	wipe(readyBuf)

	local isSamplePreview = false
	for i = 1, #watched do
		local item = watched[i]
		local icon = ns.GetSkillDisplay(item.kind, item.id)
		if icon then
			local idx = #buf + 1
			buf[idx] = icon
			readyBuf[idx] = ns.IsWatchedSkillReady(item.kind, item.id)
		end
	end
	if previewing and #buf == 0 then
		isSamplePreview = true
		local samples = ns.GetPreviewIcons()
		local n = math.min(3, #samples)
		for i = 1, n do
			buf[i] = samples[i]
			readyBuf[i] = true
		end
	end

	local count = #buf
	if count == 0 then
		for i = 1, #ui.pool do ResetSlot(ui.pool[i]) end
		if ui.hint then ui.hint:Hide() end
		ui.tray:Hide()
		return
	end

	local sz = ns.Clamp(math.floor((db.readyIconSize or 32) + 0.5), ns.MIN_READY_ICON, ns.MAX_READY_ICON)
	local readyPos = db.readyPos or "left"
	local spec = ns.GetDirectionSpec(db.direction or "rtl")
	local barW = ns:FrameSize()
	local showScale = db.showScale ~= false

	LayoutTrayIcons(count, sz, readyPos, spec.vertical, barW, showScale, isSamplePreview)
end

function ns:InitReadyTray()
	if ui.tray then return end
	local f = ns.frame
	local tray = CreateFrame("Frame", nil, f)
	tray:SetFrameLevel(f:GetFrameLevel() + 3)
	tray:EnableMouse(false)
	tray:Hide()
	ui.tray = tray

	local hint = tray:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetJustifyH("CENTER")
	hint:Hide()
	ui.hint = hint
end
