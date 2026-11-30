-- daves_cooldown / ReadyPicker.lua
-- Translucent HUD Edit Mode styled skill picker opened from Edit Mode ("Manage ready skills...")
-- or /cooldown ready. Supports one-click toggling from your Action Bars / Spellbook / Trinkets
-- (works directly inside Edit Mode) plus drag-and-drop from Spellbook / Bags / Action Bars.

local _, ns = ...

local PICKER_W, PICKER_H = 396, 440
local PAD = 18
local ICON_INSET = 2
local ICON_CROP_LO, ICON_CROP_HI = 0.07, 0.93
local WATCH_COLS, WATCH_ROWS, WATCH_SIZE, WATCH_GAP = 8, 2, 34, 6
local GRID_COLS, GRID_ROWS, GRID_SIZE, GRID_GAP = 8, 4, 36, 6
local SCROLL_GUTTER = 18

local ui = {
	frame = nil,
	watchTitle = nil,
	moveLeftBtn = nil,
	moveRightBtn = nil,
	clearBtn = nil,
	watchBox = nil,
	watchBtns = {},
	watchEmpty = nil,
	selectedWatch = nil,
	dragWatchIndex = nil,
	dragTargetIndex = nil,
	dragGhost = nil,
	dragGhostIcon = nil,
	dropBar = nil,
	searchBox = nil,
	searchPlaceholder = nil,
	gridHost = nil,
	gridBtns = {},
	gridEmpty = nil,
	scrollBar = nil,
	syncingScroll = false,
	scrollRow = 0,
	candidates = {},
	filtered = {},
}

---------------------------------------------------------------------------
-- Cursor drag-and-drop resolver (spells, items, spell macros)
---------------------------------------------------------------------------
local function HandleCursorDrop()
	local cursorType, a, _, d = GetCursorInfo()
	if not cursorType then return false end

	local added = false
	if cursorType == "spell" then
		local spellID = d
		if (not spellID or spellID <= 0) and a and C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
			local info = C_SpellBook.GetSpellBookItemInfo(a, Enum.SpellBookSpellBank.Player)
			if info then spellID = info.spellID or info.actionID end
		end
		if spellID and spellID > 0 then
			added = ns:AddReadySkill("spell", spellID)
		end
		ClearCursor()
	elseif cursorType == "item" and a and a > 0 then
		added = ns:AddReadySkill("item", a)
		ClearCursor()
	elseif cursorType == "macro" and a then
		local macroSpell = GetMacroSpell and GetMacroSpell(a)
		if macroSpell and macroSpell > 0 then
			added = ns:AddReadySkill("spell", macroSpell)
		end
		ClearCursor()
	end
	return added
end

---------------------------------------------------------------------------
-- Icon button factory & full reset on reuse
---------------------------------------------------------------------------
local function ShowSkillTooltip(owner, kind, id, line1, line2)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if kind == "spell" and GameTooltip.SetSpellByID then
		GameTooltip:SetSpellByID(id)
	elseif kind == "item" and GameTooltip.SetItemByID then
		GameTooltip:SetItemByID(id)
	else
		local _, name = ns.GetSkillDisplay(kind, id)
		GameTooltip:SetText(name or "")
	end
	if line1 then GameTooltip:AddLine(" ") end
	if line1 then GameTooltip:AddLine(line1, 0.40, 0.95, 0.55, true) end
	if line2 then GameTooltip:AddLine(line2, 0.85, 0.82, 0.70, true) end
	GameTooltip:Show()
end

local function HideTooltipIfOwned(btn)
	if GameTooltip:IsOwned(btn) then
		GameTooltip:Hide()
	end
end

local function CreateIconButton(parent, size)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size, size)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	local bg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetPoint("TOPLEFT", ICON_INSET - 1, -(ICON_INSET - 1))
	bg:SetPoint("BOTTOMRIGHT", -(ICON_INSET - 1), ICON_INSET - 1)
	bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)

	local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
	icon:SetPoint("TOPLEFT", ICON_INSET, -ICON_INSET)
	icon:SetPoint("BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
	icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)

	local border = btn:CreateTexture(nil, "OVERLAY", nil, 1)
	border:SetAllPoints()
	border:SetTexture(ns.MEDIA .. "IconFrame.tga")

	-- Crisp gold selection frame for watched skills (zero external texture dependency)
	local sel = CreateFrame("Frame", nil, btn)
	sel:SetAllPoints()
	sel:SetFrameLevel(btn:GetFrameLevel() + 2)
	local selTop = sel:CreateTexture(nil, "OVERLAY", nil, 3)
	selTop:SetColorTexture(1.0, 0.84, 0.22, 1.0)
	selTop:SetPoint("TOPLEFT", 0, 0)
	selTop:SetPoint("TOPRIGHT", 0, 0)
	selTop:SetHeight(2)
	local selBot = sel:CreateTexture(nil, "OVERLAY", nil, 3)
	selBot:SetColorTexture(1.0, 0.84, 0.22, 1.0)
	selBot:SetPoint("BOTTOMLEFT", 0, 0)
	selBot:SetPoint("BOTTOMRIGHT", 0, 0)
	selBot:SetHeight(2)
	local selLeft = sel:CreateTexture(nil, "OVERLAY", nil, 3)
	selLeft:SetColorTexture(1.0, 0.84, 0.22, 1.0)
	selLeft:SetPoint("TOPLEFT", 0, -2)
	selLeft:SetPoint("BOTTOMLEFT", 0, 2)
	selLeft:SetWidth(2)
	local selRight = sel:CreateTexture(nil, "OVERLAY", nil, 3)
	selRight:SetColorTexture(1.0, 0.84, 0.22, 1.0)
	selRight:SetPoint("TOPRIGHT", 0, -2)
	selRight:SetPoint("BOTTOMRIGHT", 0, 2)
	selRight:SetWidth(2)
	local selGlow = sel:CreateTexture(nil, "OVERLAY", nil, 2)
	selGlow:SetColorTexture(1.0, 0.86, 0.30, 0.18)
	selGlow:SetPoint("TOPLEFT", ICON_INSET, -ICON_INSET)
	selGlow:SetPoint("BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
	sel:Hide()

	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetPoint("TOPLEFT", ICON_INSET, -ICON_INSET)
	hl:SetPoint("BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
	hl:SetColorTexture(1, 1, 1, 0.24)

	local orderText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
	orderText:SetDrawLayer("OVERLAY", 4)
	orderText:SetPoint("TOPLEFT", 3, -2)
	orderText:SetTextColor(1.0, 0.88, 0.42, 0.95)
	orderText:Hide()

	btn.icon = icon
	btn.border = border
	btn.sel = sel
	btn.orderText = orderText
	btn:Hide()
	return btn
end

local function ResetIconButton(btn)
	HideTooltipIfOwned(btn)
	btn.skillKind = nil
	btn.skillID = nil
	btn.watchIndex = nil
	btn:SetAlpha(1)
	btn.icon:SetTexture(nil)
	btn.icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
	btn.icon:SetVertexColor(1, 1, 1, 1)
	btn.icon:SetDesaturated(false)
	btn.icon:SetAlpha(1)
	btn.sel:Hide()
	if btn.orderText then
		btn.orderText:SetText("")
		btn.orderText:Hide()
	end
	btn:Hide()
end

---------------------------------------------------------------------------
-- Drag-and-drop reordering inside the Watched Ready Skills strip
---------------------------------------------------------------------------
local RenderWatched

local function AdjustSelectionOnRemove(idx)
	if not (ui.selectedWatch and idx) then return end
	if ui.selectedWatch == idx then
		ui.selectedWatch = nil
	elseif idx < ui.selectedWatch then
		ui.selectedWatch = ui.selectedWatch - 1
	end
end

local function CancelWatchDrag()
	local fromIdx = ui.dragWatchIndex
	ui.dragWatchIndex = nil
	ui.dragTargetIndex = nil
	if fromIdx and ui.watchBtns[fromIdx] then
		ui.watchBtns[fromIdx]:SetAlpha(1)
	end
	if ui.dragGhost then
		ui.dragGhost:SetScript("OnUpdate", nil)
		ui.dragGhost:Hide()
	end
	if ui.dropBar then
		ui.dropBar:Hide()
	end
end

local function FinishWatchDrag()
	local fromIdx = ui.dragWatchIndex
	local toIdx = ui.dragTargetIndex
	CancelWatchDrag()
	if fromIdx and toIdx and fromIdx ~= toIdx then
		ui.selectedWatch = toIdx
		ns:ReorderReadySkill(fromIdx, toIdx)
	end
end

local function UpdateWatchDrag()
	local fromIdx = ui.dragWatchIndex
	if not fromIdx then
		CancelWatchDrag()
		return
	end
	if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
		FinishWatchDrag()
		return
	end

	local cx, cy = GetCursorPosition()
	local uScale = UIParent:GetEffectiveScale()
	if ui.dragGhost and uScale and uScale > 0 then
		ui.dragGhost:ClearAllPoints()
		ui.dragGhost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / uScale, cy / uScale)
	end

	local box = ui.watchBox
	if not box then return end
	local bScale = box:GetEffectiveScale()
	local left, right, bottom, top = box:GetLeft(), box:GetRight(), box:GetBottom(), box:GetTop()
	if not (bScale and bScale > 0 and left and right and bottom and top) then
		ui.dragTargetIndex = nil
		if ui.dropBar then ui.dropBar:Hide() end
		return
	end

	local ux, uy = cx / bScale, cy / bScale
	local margin = 16
	if ux < left - margin or ux > right + margin or uy < bottom - margin or uy > top + margin then
		ui.dragTargetIndex = nil
		if ui.dropBar then ui.dropBar:Hide() end
		return
	end

	local watched = ns.GetReadyList()
	local maxVis = math.min(#watched, WATCH_COLS * WATCH_ROWS)
	local firstIdx, lastIdx = 1, maxVis
	if maxVis > WATCH_COLS then
		local r1 = ui.watchBtns[1]
		local r2 = ui.watchBtns[WATCH_COLS + 1]
		if r1 and r2 and r1:IsShown() and r2:IsShown() then
			local _, y1 = r1:GetCenter()
			local _, y2 = r2:GetCenter()
			if y1 and y2 then
				local midY = (y1 + y2) * 0.5
				if uy >= midY then
					firstIdx, lastIdx = 1, WATCH_COLS
				else
					firstIdx, lastIdx = WATCH_COLS + 1, maxVis
				end
			end
		end
	end

	local bestIdx, bestDist, bestBtn, bestBefore = nil, math.huge, nil, true
	for k = firstIdx, lastIdx do
		local b = ui.watchBtns[k]
		if b and b:IsShown() then
			local sx = b:GetCenter()
			if sx then
				local dist = math.abs(ux - sx)
				if dist < bestDist then
					bestDist = dist
					bestIdx = k
					bestBtn = b
					bestBefore = (ux < sx)
				end
			end
		end
	end

	if not (bestIdx and bestBtn) then
		ui.dragTargetIndex = nil
		if ui.dropBar then ui.dropBar:Hide() end
		return
	end

	local insertPos = bestBefore and bestIdx or (bestIdx + 1)
	local toIdx = (insertPos > fromIdx) and (insertPos - 1) or insertPos
	toIdx = ns.Clamp(toIdx, 1, maxVis)
	ui.dragTargetIndex = toIdx

	if ui.dropBar then
		ui.dropBar:ClearAllPoints()
		if bestBefore then
			ui.dropBar:SetPoint("RIGHT", bestBtn, "LEFT", -2, 0)
		else
			ui.dropBar:SetPoint("LEFT", bestBtn, "RIGHT", 2, 0)
		end
		ui.dropBar:Show()
	end
end

local function StartWatchDrag(btn)
	if not (btn and btn.watchIndex and btn.skillKind and btn.skillID) then return end
	if GetCursorInfo() then return end
	local watched = ns.GetReadyList()
	if #watched <= 1 then return end
	if ui.dragWatchIndex then CancelWatchDrag() end

	GameTooltip:Hide()
	ui.selectedWatch = btn.watchIndex
	ui.dragWatchIndex = btn.watchIndex
	ui.dragTargetIndex = btn.watchIndex
	if RenderWatched then RenderWatched() end

	local icon = ns.GetSkillDisplay(btn.skillKind, btn.skillID)
	if ui.dragGhost and ui.dragGhostIcon then
		ui.dragGhostIcon:SetTexture(icon)
		ui.dragGhost:Show()
		ui.dragGhost:SetScript("OnUpdate", UpdateWatchDrag)
	end
	UpdateWatchDrag()
end

---------------------------------------------------------------------------
-- Rendering watched strip & scrollable candidate grid
---------------------------------------------------------------------------
local function SyncScrollBar(totalRows)
	local sb = ui.scrollBar
	if not sb then return end
	local maxScroll = math.max(0, totalRows - GRID_ROWS)
	ui.scrollRow = ns.Clamp(ui.scrollRow, 0, maxScroll)

	ui.syncingScroll = true
	if sb.SetVisibleExtentPercentage then
		local extent = (totalRows > 0) and math.min(1, GRID_ROWS / totalRows) or 1
		sb:SetVisibleExtentPercentage(extent)
	end
	if sb.SetPanExtentPercentage and maxScroll > 0 then
		sb:SetPanExtentPercentage(1 / maxScroll)
	end
	if sb.SetScrollPercentage then
		local pct = (maxScroll > 0) and (ui.scrollRow / maxScroll) or 0
		sb:SetScrollPercentage(pct, true)
	end
	ui.syncingScroll = false
end

local function RefreshTooltipIfOwned(btn)
	if GameTooltip:IsOwned(btn) then
		local onEnter = btn:GetScript("OnEnter")
		if onEnter then onEnter(btn) end
	end
end

local function RenderGrid(fromScrollBar)
	local filtered = ui.filtered
	local total = #filtered
	local totalRows = math.ceil(total / GRID_COLS)
	if not fromScrollBar then
		SyncScrollBar(totalRows)
	else
		local maxScroll = math.max(0, totalRows - GRID_ROWS)
		ui.scrollRow = ns.Clamp(ui.scrollRow, 0, maxScroll)
	end

	local startIdx = ui.scrollRow * GRID_COLS
	local slots = GRID_COLS * GRID_ROWS

	for i = 1, slots do
		local btn = ui.gridBtns[i]
		local item = filtered[startIdx + i]
		if item then
			btn.skillKind = item.kind
			btn.skillID = item.id
			btn.icon:SetTexture(item.icon)
			btn.icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
			btn.icon:SetVertexColor(1, 1, 1, 1)
			btn.icon:SetDesaturated(false)
			btn.icon:SetAlpha(1)
			local watched = ns.FindReadySkill(item.kind, item.id) ~= nil
			btn.sel:SetShown(watched)
			btn:Show()
			RefreshTooltipIfOwned(btn)
		else
			ResetIconButton(btn)
		end
	end

	if ui.gridEmpty then
		ui.gridEmpty:SetShown(total == 0)
	end
end

local function RebuildFiltered()
	local query = ""
	if ui.searchBox then
		query = (ui.searchBox:GetText() or ""):lower():match("^%s*(.-)%s*$") or ""
	end
	if ui.searchPlaceholder then
		ui.searchPlaceholder:SetShown(query == "")
	end

	wipe(ui.filtered)
	for i = 1, #ui.candidates do
		local item = ui.candidates[i]
		if query == "" or item.nameLower:find(query, 1, true) then
			ui.filtered[#ui.filtered + 1] = item
		end
	end
	RenderGrid(false)
end

local function UpdateOrderButtons(count)
	local sel = ui.selectedWatch
	if ui.clearBtn then
		ui.clearBtn:SetEnabled(count > 0)
	end
	if ui.moveLeftBtn then
		ui.moveLeftBtn:SetEnabled(sel ~= nil and sel > 1 and sel <= count)
	end
	if ui.moveRightBtn then
		ui.moveRightBtn:SetEnabled(sel ~= nil and sel >= 1 and sel < count)
	end
end

RenderWatched = function()
	local watched = ns.GetReadyList()
	local count = #watched
	local maxSlots = WATCH_COLS * WATCH_ROWS

	if count == 0 then
		ui.selectedWatch = nil
	elseif ui.selectedWatch and ui.selectedWatch > count then
		ui.selectedWatch = count
	end

	ui.watchTitle:SetText(("Watched Ready Skills (%d)"):format(count))
	UpdateOrderButtons(count)
	ui.watchEmpty:SetShown(count == 0)

	for i = 1, maxSlots do
		local btn = ui.watchBtns[i]
		local item = watched[i]
		if item then
			local icon = ns.GetSkillDisplay(item.kind, item.id)
			btn.skillKind = item.kind
			btn.skillID = item.id
			btn.watchIndex = i
			btn:SetAlpha(ui.dragWatchIndex == i and 0.40 or 1)
			btn.icon:SetTexture(icon)
			btn.icon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
			btn.icon:SetVertexColor(1, 1, 1, 1)
			btn.icon:SetDesaturated(false)
			btn.icon:SetAlpha(1)
			btn.sel:SetShown(ui.selectedWatch == i)
			if btn.orderText then
				btn.orderText:SetText(tostring(i))
				btn.orderText:Show()
			end
			btn:Show()
			RefreshTooltipIfOwned(btn)
		else
			ResetIconButton(btn)
		end
	end
end

function ns:RefreshReadyPicker()
	if not (ui.frame and ui.frame:IsShown()) then return end
	if ui.dragWatchIndex then
		local count = #ns.GetReadyList()
		if ui.dragWatchIndex > count then CancelWatchDrag() end
	end
	ui.candidates = ns.CollectCandidateSkills()
	RenderWatched()
	RebuildFiltered()
end

---------------------------------------------------------------------------
-- Deferred UI construction (built lazily on first open)
---------------------------------------------------------------------------
local function BuildPicker()
	local f = CreateFrame("Frame", "DavesCooldownReadyPicker", UIParent)
	f:SetSize(PICKER_W, PICKER_H)
	f:SetFrameStrata("DIALOG")
	f:SetFrameLevel(220)
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local left, top = self:GetLeft(), self:GetTop()
		if left and top then
			self:ClearAllPoints()
			self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end
	end)
	f:SetScript("OnHide", function()
		CancelWatchDrag()
		GameTooltip:Hide()
	end)
	f:Hide()

	-- Translucent HUD Edit Mode dialog border (skill picker utility, not a settings panel)
	local ok, border = pcall(CreateFrame, "Frame", nil, f, "DialogBorderTranslucentTemplate") -- editmode-ui: ok
	if ok and border then
		border:SetAllPoints()
	else
		local fallbackBg = f:CreateTexture(nil, "BACKGROUND")
		fallbackBg:SetAllPoints()
		fallbackBg:SetColorTexture(0, 0, 0, 0.82)
	end

	local title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOP", 0, -14)
	title:SetText("Ready Skills")

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	-- 1. Drag-and-drop target bar
	local drop = CreateFrame("Button", nil, f)
	drop:SetPoint("TOPLEFT", PAD, -42)
	drop:SetPoint("TOPRIGHT", -PAD, -42)
	drop:SetHeight(30)
	local dropBg = drop:CreateTexture(nil, "BACKGROUND")
	dropBg:SetAllPoints()
	dropBg:SetColorTexture(0.08, 0.10, 0.14, 0.55)
	dropBg:SetVertexColor(1, 1, 1, 1)
	local dropHl = drop:CreateTexture(nil, "HIGHLIGHT")
	dropHl:SetAllPoints()
	dropHl:SetColorTexture(1, 0.85, 0.35, 0.14)
	local dropText = drop:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	dropText:SetPoint("CENTER")
	dropText:SetText("Drop a spell, item, or macro here - or click skills below")
	drop:SetScript("OnReceiveDrag", HandleCursorDrop)
	drop:SetScript("OnClick", HandleCursorDrop)

	-- 2. Watched Ready Skills header + < / > order buttons + Clear + 2-row watched strip
	local watchTitle = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	watchTitle:SetPoint("TOPLEFT", PAD, -82)
	watchTitle:SetText("Watched Ready Skills (0)")
	ui.watchTitle = watchTitle

	local clearBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	clearBtn:SetSize(54, 20)
	clearBtn:SetPoint("TOPRIGHT", -PAD, -79)
	clearBtn:SetText("Clear")
	clearBtn:SetScript("OnClick", function()
		CancelWatchDrag()
		ui.selectedWatch = nil
		ns:ClearReadySkills()
	end)
	ui.clearBtn = clearBtn

	local moveRightBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	moveRightBtn:SetSize(26, 20)
	moveRightBtn:SetPoint("RIGHT", clearBtn, "LEFT", -4, 0)
	moveRightBtn:SetText(">")
	moveRightBtn:SetScript("OnClick", function()
		local idx = ui.selectedWatch
		if idx and idx < #ns.GetReadyList() then
			ui.selectedWatch = idx + 1
			ns:MoveReadySkill(idx, 1)
		end
	end)
	moveRightBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Move selected skill right")
		GameTooltip:Show()
	end)
	moveRightBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ui.moveRightBtn = moveRightBtn

	local moveLeftBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	moveLeftBtn:SetSize(26, 20)
	moveLeftBtn:SetPoint("RIGHT", moveRightBtn, "LEFT", -2, 0)
	moveLeftBtn:SetText("<")
	moveLeftBtn:SetScript("OnClick", function()
		local idx = ui.selectedWatch
		if idx and idx > 1 then
			ui.selectedWatch = idx - 1
			ns:MoveReadySkill(idx, -1)
		end
	end)
	moveLeftBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Move selected skill left")
		GameTooltip:Show()
	end)
	moveLeftBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ui.moveLeftBtn = moveLeftBtn

	local watchBox = CreateFrame("Frame", nil, f)
	watchBox:SetPoint("TOPLEFT", PAD, -104)
	watchBox:SetPoint("TOPRIGHT", -PAD, -104)
	watchBox:SetHeight(WATCH_ROWS * WATCH_SIZE + (WATCH_ROWS - 1) * WATCH_GAP + 12)
	watchBox:EnableMouse(true)
	watchBox:SetScript("OnReceiveDrag", HandleCursorDrop)
	watchBox:SetScript("OnMouseUp", function()
		if GetCursorInfo() then HandleCursorDrop() end
	end)
	local watchBg = watchBox:CreateTexture(nil, "BACKGROUND")
	watchBg:SetAllPoints()
	watchBg:SetColorTexture(0, 0, 0, 0.24)
	watchBg:SetVertexColor(1, 1, 1, 1)
	ui.watchBox = watchBox

	local watchEmpty = watchBox:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	watchEmpty:SetPoint("CENTER")
	watchEmpty:SetText("No ready skills watched yet. Click any skill below to add it.")
	ui.watchEmpty = watchEmpty

	-- Bright gold vertical insertion indicator shown during drag-and-drop reordering
	local dropBar = CreateFrame("Frame", nil, watchBox)
	dropBar:SetSize(3, WATCH_SIZE + 4)
	dropBar:SetFrameLevel(watchBox:GetFrameLevel() + 10)
	local dropBarTex = dropBar:CreateTexture(nil, "OVERLAY", nil, 5)
	dropBarTex:SetAllPoints()
	dropBarTex:SetColorTexture(1.0, 0.86, 0.25, 1.0)
	dropBar:Hide()
	ui.dropBar = dropBar

	-- Floating cursor ghost icon used while drag-reordering watched skills
	local dragGhost = CreateFrame("Frame", nil, UIParent)
	dragGhost:SetSize(WATCH_SIZE, WATCH_SIZE)
	dragGhost:SetFrameStrata("TOOLTIP")
	dragGhost:SetAlpha(0.85)
	dragGhost:EnableMouse(false)
	local ghostIcon = dragGhost:CreateTexture(nil, "ARTWORK", nil, 0)
	ghostIcon:SetPoint("TOPLEFT", ICON_INSET, -ICON_INSET)
	ghostIcon:SetPoint("BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
	ghostIcon:SetTexCoord(ICON_CROP_LO, ICON_CROP_HI, ICON_CROP_LO, ICON_CROP_HI)
	local ghostBorder = dragGhost:CreateTexture(nil, "OVERLAY", nil, 1)
	ghostBorder:SetAllPoints()
	ghostBorder:SetTexture(ns.MEDIA .. "IconFrame.tga")
	dragGhost:Hide()
	ui.dragGhost = dragGhost
	ui.dragGhostIcon = ghostIcon

	for i = 1, WATCH_COLS * WATCH_ROWS do
		local btn = CreateIconButton(watchBox, WATCH_SIZE)
		local col = (i - 1) % WATCH_COLS
		local row = math.floor((i - 1) / WATCH_COLS)
		btn:SetPoint("TOPLEFT", 23 + col * (WATCH_SIZE + WATCH_GAP), -6 - row * (WATCH_SIZE + WATCH_GAP))
		btn:RegisterForDrag("LeftButton")
		btn:SetScript("OnDragStart", StartWatchDrag)
		btn:SetScript("OnDragStop", FinishWatchDrag)
		btn:SetScript("OnClick", function(self, button)
			if GetCursorInfo() then
				HandleCursorDrop()
				return
			end
			if not (self.skillKind and self.skillID) then return end
			if button == "RightButton" then
				CancelWatchDrag()
				AdjustSelectionOnRemove(self.watchIndex)
				ns:RemoveReadySkill(self.skillKind, self.skillID)
			elseif self.watchIndex then
				ui.selectedWatch = self.watchIndex
				RenderWatched()
			end
		end)
		btn:SetScript("OnReceiveDrag", HandleCursorDrop)
		btn:SetScript("OnEnter", function(self)
			if ui.dragWatchIndex then return end
			if not (self.skillKind and self.skillID) then return end
			ShowSkillTooltip(self, self.skillKind, self.skillID,
				"Drag to reorder - Click to select for < / >",
				"Right-click: remove")
		end)
		btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ui.watchBtns[i] = btn
	end

	-- 3. Candidate skill grid header + filter box
	local gridTitle = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	gridTitle:SetPoint("TOPLEFT", PAD, -202)
	gridTitle:SetText("Your Skills & Trinkets")

	local search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	search:SetSize(160, 22)
	search:SetPoint("TOPRIGHT", -PAD, -198)
	search:SetAutoFocus(false)
	search:SetMaxLetters(40)
	local ph = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	ph:SetPoint("LEFT", 6, 0)
	ph:SetText("Filter skills...")
	ui.searchBox = search
	ui.searchPlaceholder = ph

	search:SetScript("OnTextChanged", function()
		ui.scrollRow = 0
		RebuildFiltered()
	end)
	search:SetScript("OnEscapePressed", function(self)
		if (self:GetText() or "") ~= "" then
			self:SetText("")
		else
			self:ClearFocus()
		end
	end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

	-- 4. Scrollable 8x4 icon grid + MinimalScrollBar (with syncingScroll guard)
	local gridH = GRID_ROWS * GRID_SIZE + (GRID_ROWS - 1) * GRID_GAP + 12
	local gridHost = CreateFrame("Frame", nil, f)
	gridHost:SetPoint("TOPLEFT", PAD, -226)
	gridHost:SetPoint("TOPRIGHT", -(PAD + SCROLL_GUTTER), -226)
	gridHost:SetHeight(gridH)
	gridHost:EnableMouseWheel(true)
	local gridBg = gridHost:CreateTexture(nil, "BACKGROUND")
	gridBg:SetAllPoints()
	gridBg:SetColorTexture(0, 0, 0, 0.24)
	gridBg:SetVertexColor(1, 1, 1, 1)
	ui.gridHost = gridHost

	local gridEmpty = gridHost:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	gridEmpty:SetPoint("CENTER")
	gridEmpty:SetText("No matching skills found.")
	gridEmpty:Hide()
	ui.gridEmpty = gridEmpty

	for i = 1, GRID_COLS * GRID_ROWS do
		local btn = CreateIconButton(gridHost, GRID_SIZE)
		local col = (i - 1) % GRID_COLS
		local row = math.floor((i - 1) / GRID_COLS)
		btn:SetPoint("TOPLEFT", 6 + col * (GRID_SIZE + GRID_GAP), -6 - row * (GRID_SIZE + GRID_GAP))
		btn:SetScript("OnClick", function(self)
			if GetCursorInfo() then
				HandleCursorDrop()
				return
			end
			if not (self.skillKind and self.skillID) then return end
			local existing = ns.FindReadySkill(self.skillKind, self.skillID)
			if existing then
				CancelWatchDrag()
				AdjustSelectionOnRemove(existing)
			end
			ns:ToggleReadySkill(self.skillKind, self.skillID)
		end)
		btn:SetScript("OnReceiveDrag", HandleCursorDrop)
		btn:SetScript("OnEnter", function(self)
			if not (self.skillKind and self.skillID) then return end
			local watched = ns.FindReadySkill(self.skillKind, self.skillID) ~= nil
			local hint = watched and "Watched - click to remove" or "Click to watch for ready"
			ShowSkillTooltip(self, self.skillKind, self.skillID, hint)
		end)
		btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ui.gridBtns[i] = btn
	end

	gridHost:SetScript("OnMouseWheel", function(_, delta)
		local totalRows = math.ceil(#ui.filtered / GRID_COLS)
		local maxScroll = math.max(0, totalRows - GRID_ROWS)
		if maxScroll <= 0 then return end
		ui.scrollRow = ns.Clamp(ui.scrollRow - (delta > 0 and 1 or -1), 0, maxScroll)
		RenderGrid(false)
	end)

	local sbOk, sb = pcall(CreateFrame, "EventFrame", nil, f, "MinimalScrollBar")
	if sbOk and sb and sb.RegisterCallback then
		sb:SetPoint("TOPLEFT", gridHost, "TOPRIGHT", 4, -2)
		sb:SetPoint("BOTTOMLEFT", gridHost, "BOTTOMRIGHT", 4, 2)
		if sb.SetHideIfUnscrollable then sb:SetHideIfUnscrollable(true) end
		sb:RegisterCallback("OnScroll", function(_, pct)
			if ui.syncingScroll then return end
			local totalRows = math.ceil(#ui.filtered / GRID_COLS)
			local maxScroll = math.max(0, totalRows - GRID_ROWS)
			ui.scrollRow = math.floor(ns.Clamp((pct or 0) * maxScroll, 0, maxScroll) + 0.5)
			RenderGrid(true)
		end, gridHost)
		ui.scrollBar = sb
	end

	local foot = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	foot:SetPoint("BOTTOMLEFT", PAD, 14)
	foot:SetPoint("BOTTOMRIGHT", -PAD, 14)
	foot:SetJustifyH("LEFT")
	foot:SetText("Drag watched icons or use < / > to reorder. Right-click removes.")

	tinsert(UISpecialFrames, "DavesCooldownReadyPicker")
	ui.frame = f
end

function ns:OpenReadyPicker()
	if not ui.frame then BuildPicker() end
	local f = ui.frame
	if not f:IsShown() then
		-- Anchor to UIParent once near screen center (never anchored to scaled mainFrame)
		f:ClearAllPoints()
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
		ui.scrollRow = 0
		if ui.searchBox then ui.searchBox:SetText("") end
	end
	f:Show()
	self:RefreshReadyPicker()
end

function ns:CloseReadyPicker()
	if ui.frame and ui.frame:IsShown() then
		ui.frame:Hide()
	end
end
