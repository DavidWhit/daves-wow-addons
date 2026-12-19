-- daves_map / PanelRows.lua
-- Variable-height virtualized sidebar row pool: full-reset row rendering (`RenderRow`), inline chain steps
-- (completed greyed out, remaining green), bottom-of-quest item reward rows, embedded Layers/Settings controls,
-- and row click dispatch.

local _, ns = ...

local ui = ns.PanelUI
local C = ns.PANEL_CONST
local ROW_H, ROW_PAD = C.ROW_H, C.ROW_PAD
local HEAD_PAD = 10
local Sound = ns.Sound
local StripCodes = ns.StripCodes

-- Structured 4-column quest grid widths (anchored from right edge so Quest stretches cleanly)
local COL_XP_W = 74
local COL_LVL_W = 34
local COL_STARTER_W = 136
local COL_DROP_PCT_W = 50
local COL_DROP_TYPE_W = 128
local COL_GAP = 6
local COL_STR_GAP = 8
local CHAIN_BTN_W = 42
local BOSS_TBL_LEFT = 12

local HAS_LOCK_ATLAS = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Padlock")) ~= nil
local HAS_TURNIN_ATLAS = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestTurnin")) ~= nil
local HAS_RARE_ATLAS = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("VignetteKillElite")) ~= nil
local HAS_RARE_ALT_ATLAS = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("VignetteKill")) ~= nil
local HAS_BOSS_ATLAS = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("DungeonSkull")) ~= nil
local hoverBossRow, hoverBossName
local visDungeonItems = {}

local DUNG_STATUS_STYLE = {
	ready = {
		text = "|cffffd200Ready|r",
		plain = "Ready",
		frame = { 1.0, 0.90, 0.45, 0.98 },
		bar = { 0.30, 0.92, 0.46, 0.92 },
		bg = { 0.14, 0.70, 0.32, 0.12 },
		titleHex = "ffb8ffca",
	},
	log = {
		text = "|cff7fd4ffIn Log|r",
		plain = "In Log",
		frame = { 0.72, 0.88, 1.0, 0.94 },
		bar = { 0.34, 0.78, 1.0, 0.88 },
		bg = { 0.14, 0.48, 0.82, 0.11 },
		titleHex = "ffc8ecff",
	},
	chain_ready = {
		text = "|cffffd200On Chain|r",
		plain = "On Chain",
		frame = { 1.0, 0.90, 0.45, 0.98 },
		bar = { 0.30, 0.92, 0.46, 0.92 },
		bg = { 0.14, 0.70, 0.32, 0.12 },
		titleHex = "ffb8ffca",
	},
	chain_log = {
		text = "|cff7fd4ffOn Chain|r",
		plain = "On Chain",
		frame = { 0.72, 0.88, 1.0, 0.94 },
		bar = { 0.34, 0.78, 1.0, 0.88 },
		bg = { 0.14, 0.48, 0.82, 0.11 },
		titleHex = "ffc8ecff",
	},
	chain_prog = {
		text = "|cff78e09eIn Chain|r",
		plain = "In Chain",
		frame = { 0.68, 0.88, 0.74, 0.88 },
		bar = { 0.40, 0.80, 0.56, 0.70 },
		bg = { 0.16, 0.50, 0.34, 0.08 },
		titleHex = "ffd2f0dc",
	},
}

---------------------------------------------------------------------------
-- Pooled Row Helpers & Full Property Reset
---------------------------------------------------------------------------
local function Tick(parent)
	local box = parent:CreateTexture(nil, "ARTWORK")
	box:SetAtlas("questlog-icon-ticksquare", true)
	local mark = parent:CreateTexture(nil, "OVERLAY")
	mark:SetAtlas("questlog-icon-checkmark-yellow", true)
	mark:SetPoint("CENTER", box, "CENTER", 1, 1)
	return {
		box = box,
		SetChecked = function(_, on) mark:SetShown(on == true) end,
		SetShown = function(_, on) box:SetShown(on); if not on then mark:Hide() end end,
	}
end

local function PaintStateIcon(tex, i, state)
	local D = ns.DATA
	tex:SetDesaturated(false)
	tex:SetTexCoord(0, 1, 0, 1)
	if state == "done" then
		ns.PaintDoneIcon(tex, 1)
	elseif state == "ready" then
		if HAS_TURNIN_ATLAS then
			tex:SetAtlas("QuestTurnin")
			tex:SetVertexColor(1, 1, 1)
		else
			tex:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
			tex:SetVertexColor(1, .85, .2)
		end
		tex:SetAlpha(1)
	elseif state == "log" then
		tex:SetTexture("Interface\\GossipFrame\\IncompleteQuestIcon")
		tex:SetVertexColor(1, .9, .4)
		tex:SetAlpha(1)
	elseif state == "locked" then
		if HAS_LOCK_ATLAS then
			tex:SetAtlas("Padlock")
			tex:SetVertexColor(.7, .7, .75)
		else
			ns.PaintCategoryIcon(tex, D.cat[i])
			tex:SetVertexColor(.5, .5, .55)
		end
		tex:SetAlpha(.75)
	else
		ns.PaintCategoryIcon(tex, D.cat[i])
		tex:SetAlpha(1)
	end
end

local function PlaceRowLabels(row, leftX, hasSub, rightPad)
	local rPad = rightPad or ROW_PAD
	row.label:ClearAllPoints()
	row.sub:ClearAllPoints()
	row.count:ClearAllPoints()
	if hasSub then
		row.count:SetPoint("TOPRIGHT", row, "TOPRIGHT", -rPad, -3)
		row.label:SetPoint("TOPLEFT", row, "TOPLEFT", leftX, -3)
		row.label:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
		row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", leftX, 3)
		row.sub:SetPoint("RIGHT", row, "RIGHT", -rPad, 0)
		row.sub:Show()
	else
		row.count:SetPoint("RIGHT", row, "RIGHT", -rPad, 0)
		row.label:SetPoint("LEFT", row, "LEFT", leftX, 0)
		row.label:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
		row.sub:Hide()
	end
end

local function ResetRow(row)
	row:SetAlpha(1)
	if row.hl then row.hl:Show() end
	row.header:Hide()
	row.header.tick:SetShown(false)
	row.qcols:Hide()
	row.bcols:Hide()
	row.bossTopLine:Hide()
	row.bossDropRail:Hide()
	row.selBg:Hide()
	row.selBar:SetColorTexture(1, 0.84, 0.25, 0.95)
	row.selBar:Hide()
	row.rewardBg:Hide()
	row.bossRing:Hide()
	row.bossRing:ClearAllPoints()
	row.bossIconBg:Hide()
	row.bossIconBg:ClearAllPoints()
	row.tick:SetShown(false)
	row.icon:Hide()
	row.icon:ClearAllPoints()
	row.icon:SetSize(15, 15)
	row.icon:SetTexCoord(0, 1, 0, 1)
	row.icon:SetVertexColor(1, 1, 1)
	row.icon:SetDesaturated(false)
	row.icon:SetAlpha(1)
	row.num:SetText("")
	row.num:ClearAllPoints()
	row.label:SetText("")
	row.label:SetAlpha(1)
	row.sub:SetText("")
	row.sub:SetAlpha(1)
	row.sub:Hide()
	row.count:SetText("")
	row.count:ClearAllPoints()
	row.count:SetJustifyH("RIGHT")
	row.colType:SetText("")
	row.colType:ClearAllPoints()
	row.colType:Hide()
	row.colLvl:SetWidth(COL_LVL_W)
	row.colLvl:SetText("")
	row.colLvl:ClearAllPoints()
	row.colLvl:Hide()
	row.colXP:SetWidth(COL_XP_W)
	row.colXP:SetText("")
	row.colXP:ClearAllPoints()
	row.colXP:Hide()
	row.starterBtn:Hide()
	row.starterBtn.lbl:SetText("")
	row.chainBtn:Hide()
	row.chainBtn:ClearAllPoints()
	row.chainBtn:SetWidth(CHAIN_BTN_W)
	row.chainBtn.lbl:SetText("")
	row.groupBadge.questID = nil
	row.groupBadge:Hide()
	row.groupBadge:ClearAllPoints()
	row.statusBadge.status = nil
	row.statusBadge:Hide()
	row.statusBadge:ClearAllPoints()
	row.trackBtn.questID = nil
	row.trackBtn.tick:SetChecked(false)
	row.trackBtn:Hide()
	row.trackBtn:ClearAllPoints()
end

local function RenderRow(row, item, yTop)
	local D = ns.DATA
	row.item = item
	if not item then
		row:Hide()
		return
	end
	ResetRow(row)
	row:SetHeight(item.h or ROW_H)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 0, -yTop)
	row:SetPoint("RIGHT")
	row:Show()

	if item.kind == "qcols" then
		local qc = row.qcols
		local minimal = ns.db and ns.db.minimalQuestInfo == true
		local mode = (ns.db and ns.db.questSort) or "lvl"
		if mode ~= "lvl" and mode ~= "xp" and mode ~= "name" and mode ~= "starter" then
			mode = "lvl"
		end
		if minimal and (mode == "xp" or mode == "starter") then
			mode = "lvl"
		end
		local asc = not (ns.db and ns.db.questSortAsc == false)
		local arrow = asc and " ^" or " v"
		local function StyleCol(btn, text, active)
			btn.lbl:SetText(text)
			if active then
				btn.lbl:SetTextColor(1, 0.84, 0.25)
			else
				btn.lbl:SetTextColor(0.68, 0.70, 0.75)
			end
		end
		StyleCol(qc.nameBtn, mode == "name" and ("Quest" .. arrow) or "Quest", mode == "name")
		StyleCol(qc.starterBtn, mode == "starter" and ("Starter" .. arrow) or "Starter", mode == "starter")
		StyleCol(qc.lvlBtn, mode == "lvl" and ("Lvl" .. arrow) or "Lvl", mode == "lvl")
		StyleCol(qc.xpBtn, mode == "xp" and ("XP" .. arrow) or "XP", mode == "xp")
		qc.xpBtn:SetWidth(COL_XP_W)
		qc.lvlBtn:SetWidth(COL_LVL_W)
		qc.lvlBtn:ClearAllPoints()
		qc.nameBtn:ClearAllPoints()
		local nameLeft = (item.hasTrackCheck or (not ui.found and ns.db and ns.db.panelTab == "tracker")) and 44 or 26
		if minimal then
			qc.xpBtn:Hide()
			qc.starterBtn:Hide()
			qc.lvlBtn:SetPoint("RIGHT", qc, "RIGHT", -ROW_PAD, 0)
			qc.nameBtn:SetPoint("LEFT", qc, "LEFT", nameLeft, 0)
			qc.nameBtn:SetPoint("RIGHT", qc.lvlBtn, "LEFT", -COL_GAP, 0)
		else
			qc.xpBtn:Show()
			qc.starterBtn:Show()
			qc.lvlBtn:SetPoint("RIGHT", qc.xpBtn, "LEFT", -COL_GAP, 0)
			qc.nameBtn:SetPoint("LEFT", qc, "LEFT", nameLeft, 0)
			qc.nameBtn:SetPoint("RIGHT", qc.starterBtn, "LEFT", -COL_STR_GAP, 0)
		end
		qc:Show()
		return
	end

	if item.kind == "icols" then
		local qc = row.qcols
		local mode, asc = "lvl", true
		if ns.DungeonItemsSort then
			mode, asc = ns.DungeonItemsSort()
		end
		local arrow = asc and " ^" or " v"
		local function StyleCol(btn, text, active)
			btn.lbl:SetText(text)
			if active then
				btn.lbl:SetTextColor(1, 0.84, 0.25)
			else
				btn.lbl:SetTextColor(0.68, 0.70, 0.75)
			end
		end
		qc.xpBtn:SetWidth(COL_DROP_PCT_W)
		qc.lvlBtn:SetWidth(44)
		qc.xpBtn:Show()
		qc.starterBtn:Show()
		qc.lvlBtn:ClearAllPoints()
		qc.lvlBtn:SetPoint("RIGHT", qc.xpBtn, "LEFT", -COL_GAP, 0)
		qc.nameBtn:ClearAllPoints()
		qc.nameBtn:SetPoint("LEFT", qc, "LEFT", 30, 0)
		qc.nameBtn:SetPoint("RIGHT", qc.starterBtn, "LEFT", -COL_STR_GAP, 0)
		StyleCol(qc.nameBtn, mode == "name" and ("Item" .. arrow) or "Item", mode == "name")
		StyleCol(qc.starterBtn, mode == "source" and ("Boss / BoE" .. arrow) or "Boss / BoE", mode == "source")
		StyleCol(qc.lvlBtn, mode == "lvl" and ("Lvl" .. arrow) or "Lvl", mode == "lvl")
		StyleCol(qc.xpBtn, mode == "drop" and ("Drop" .. arrow) or "Drop", mode == "drop")
		qc:Show()
		return
	end

	local isHeader = item.kind == "lgroup" or item.kind == "zsec" or item.kind == "head"
	if isHeader then
		row.header:Show()
		local hText = row.header.hText
		if item.kind == "lgroup" then
			row.header.icon:Hide()
			row.header.right:SetText("")
			row.header.tick:SetShown(true)
			row.header.tick:SetChecked(item.allOn == true)
			if hText then
				hText:ClearAllPoints()
				hText:SetPoint("LEFT", HEAD_PAD, 0)
				hText:SetPoint("RIGHT", row.header.tick.box, "LEFT", -8, 0)
			end
			row.header:SetText(D.groups[item.gi].title)
		elseif item.kind == "zsec" then
			row.header.icon:SetSize(14, 14)
			row.header.icon:SetTexture(ns.MEDIA .. (item.closed and "plus" or "minus"))
			row.header.icon:Show()
			if hText then
				hText:ClearAllPoints()
				hText:SetPoint("LEFT", row.header.icon, "RIGHT", 6, 0)
				hText:SetPoint("RIGHT", row.header.right, "LEFT", -8, 0)
			end
			row.header:SetText(item.title)
			row.header.right:SetText(tostring(item.n or ""))
		else
			row.header.icon:Hide()
			if item.checked ~= nil then
				row.header.right:SetText("")
				row.header.tick:SetShown(true)
				row.header.tick:SetChecked(item.checked == true)
				if hText then
					hText:ClearAllPoints()
					hText:SetPoint("LEFT", HEAD_PAD, 0)
					hText:SetPoint("RIGHT", row.header.tick.box, "LEFT", -8, 0)
				end
			else
				row.header.right:SetText(item.right or "")
				if hText then
					hText:ClearAllPoints()
					hText:SetPoint("LEFT", HEAD_PAD, 0)
					hText:SetPoint("RIGHT", row.header.right, "LEFT", -8, 0)
				end
			end
			row.header:SetText(item.title)
		end
		return
	end

	if item.kind == "zsub" then
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", 6, -1)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 1)
		row.rewardBg:SetColorTexture(0.14, 0.11, 0.06, 0.56)
		row.rewardBg:Show()

		row.icon:SetSize(12, 12)
		row.icon:SetPoint("LEFT", 12, 0)
		row.icon:SetTexture(ns.MEDIA .. (item.closed and "plus" or "minus"))
		row.icon:Show()

		PlaceRowLabels(row, 28, false)
		row.label:SetText("|cffe8c870" .. (item.title or "") .. "|r")
		row.count:SetText("|cffb8b0a0" .. tostring(item.n or "") .. "|r")
		return
	end

	if item.kind == "note" then
		local leftX = 6
		if item.groupCount and item.groupCount > 0 then
			local gb = row.groupBadge
			gb.questID = item.groupQuestID
			local w = ns.StyleGroupCountPill(gb, item.groupCount)
			gb:SetPoint("LEFT", row, "LEFT", 6, 0)
			gb:Show()
			leftX = 6 + w + 6
		end
		PlaceRowLabels(row, leftX, item.sub ~= nil and item.sub ~= "")
		row.label:SetText("|cffcccccc" .. item.title .. "|r")
		row.sub:SetText(item.sub or "")
		return
	end

	if item.kind == "cat" then
		local c = D.cats[item.ci]
		local on = ns.IsLayerCatOn(c.id)
		row.tick:SetShown(true)
		row.tick:SetChecked(on)
		row.icon:SetPoint("LEFT", 22, 0)
		ns.PaintCategoryIcon(row.icon, item.ci)
		if not on then row.icon:SetAlpha(0.75) end
		row.icon:Show()
		PlaceRowLabels(row, 40, false)
		row.label:SetText(on and ("|cff59ff73" .. c.title .. "|r") or c.title)
		local n = ui.counts[item.ci] or 0
		row.count:SetText(n > 0 and tostring(n) or "|cff6666660|r")
		return
	end

	if item.kind == "ports_layer" then
		local on = ns.IsLayerCatOn(ns.PORTS_LAYER_ID)
		row.tick:SetShown(true)
		row.tick:SetChecked(on)
		row.icon:SetPoint("LEFT", 22, 0)
		if ns.PaintPortsIcon then
			ns.PaintPortsIcon(row.icon, on and 1 or 0.75)
		end
		row.icon:Show()
		PlaceRowLabels(row, 40, false)
		row.label:SetText(on and "|cff59ff73Ports & Zeppelins|r" or "Ports & Zeppelins")
		local n = ui.portsCount or 0
		row.count:SetText(n > 0 and tostring(n) or "|cff6666660|r")
		return
	end

	if item.kind == "setting_check" then
		row.tick:SetShown(true)
		row.tick:SetChecked(item.checked == true)
		PlaceRowLabels(row, 24, false)
		row.label:SetText(item.label)
		return
	end

	if item.kind == "reward" then
		local name, hex, icon, subLabel = ns.ItemDisplay(item.itemID)
		local indentPx = item.indent == 2 and 40 or 23
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", indentPx - 3, -1)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 1)
		row.rewardBg:SetColorTexture(0.10, 0.08, 0.05, item.dim and 0.28 or 0.48)
		row.rewardBg:Show()

		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", indentPx, 0)
		row.icon:SetTexture(icon or 134400)
		row.icon:SetTexCoord(.08, .92, .08, .92)
		if item.dim then
			row:SetAlpha(0.64)
			row.icon:SetDesaturated(true)
			row.icon:SetVertexColor(.72, .74, .78)
		end
		row.icon:Show()

		local rightMeta = subLabel or ""
		if item.stepNum then
			rightMeta = rightMeta ~= "" and ("Step " .. item.stepNum .. " - " .. rightMeta) or ("Step " .. item.stepNum)
		end
		PlaceRowLabels(row, indentPx + 19, false)
		row.count:SetText(rightMeta ~= "" and ("|cff9ea4b0" .. rightMeta .. "|r") or "|cff88ddaaReward|r")
		local itemLabel = ("|c%s[%s]|r"):format(item.dim and "ff8d9199" or (hex or "ffffffff"), name or ("Item #" .. tostring(item.itemID)))
		row.label:SetText(itemLabel)
		return
	end

	if item.kind == "boss" then
		local focusedBoss = item.inView and ns.FocusedDungeonBoss and ns.FocusedDungeonBoss() or nil
		local isFocused = focusedBoss ~= nil and focusedBoss == item.title
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", 4, -3)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 0)
		if item.isRare then
			row.rewardBg:SetColorTexture(0.05, 0.11, 0.16, isFocused and 0.86 or 0.68)
			row.bossTopLine:SetColorTexture(0.36, 0.78, 0.98, isFocused and 0.90 or 0.48)
		else
			row.rewardBg:SetColorTexture(0.14, 0.11, 0.06, isFocused and 0.86 or 0.68)
			row.bossTopLine:SetColorTexture(0.76, 0.58, 0.24, isFocused and 0.90 or 0.48)
		end
		row.rewardBg:Show()
		row.bossTopLine:Show()
		if isFocused then
			if item.isRare then
				row.selBar:SetColorTexture(0.38, 0.88, 1, 0.95)
			else
				row.selBar:SetColorTexture(1, 0.84, 0.25, 0.95)
			end
			row.selBar:Show()
		end
		row.num:SetPoint("LEFT", row, "LEFT", 9, -1)
		if item.isRare then
			row.num:SetText("|cff7fd4ffR|r")
			row.bossRing:SetVertexColor(0.36, 0.84, 1, 0.94)
			row.bossIconBg:SetVertexColor(0.03, 0.08, 0.13, 0.94)
			if HAS_RARE_ATLAS then
				row.icon:SetAtlas("VignetteKillElite")
				row.icon:SetVertexColor(0.86, 0.96, 1, 1)
			elseif HAS_RARE_ALT_ATLAS then
				row.icon:SetAtlas("VignetteKill")
				row.icon:SetVertexColor(0.86, 0.96, 1, 1)
			else
				row.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
				row.icon:SetDesaturated(true)
				row.icon:SetVertexColor(0.58, 0.92, 1, 1)
			end
		else
			row.num:SetText(("|cffffd100%d.|r"):format(item.bossNum or item.num or 1))
			row.bossRing:SetVertexColor(0.88, 0.68, 0.22, 0.90)
			row.bossIconBg:SetVertexColor(0.04, 0.03, 0.02, 0.94)
			if HAS_BOSS_ATLAS then
				row.icon:SetAtlas("DungeonSkull")
				row.icon:SetVertexColor(1, 1, 1, 1)
			else
				row.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
				row.icon:SetVertexColor(1, 0.92, 0.72, 1)
			end
		end
		row.bossRing:SetSize(24, 24)
		row.bossRing:SetPoint("LEFT", row, "LEFT", 27, -1)
		row.bossRing:Show()
		row.bossIconBg:SetSize(20, 20)
		row.bossIconBg:SetPoint("CENTER", row.bossRing, "CENTER", 0, 0)
		row.bossIconBg:Show()
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("CENTER", row.bossRing, "CENTER", 0, 0)
		row.icon:Show()
		local rightPad = ROW_PAD
		if item.dropCount and item.dropCount > 0 then
			local cb = row.chainBtn
			local cntTxt = tostring(item.dropCount)
			local pillW = #cntTxt >= 2 and 46 or CHAIN_BTN_W
			cb:SetWidth(pillW)
			cb:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, -1)
			cb.icon:SetTexture(ns.MEDIA .. (item.lootExpanded and "minus" or "plus"))
			cb.icon:Show()
			if item.lootExpanded then
				cb.frame:SetVertexColor(1, 0.96, 0.80, 1)
				cb.icon:SetAlpha(1)
				cb.lbl:SetText("|cffffd200" .. cntTxt .. "|r")
			else
				cb.frame:SetVertexColor(0.90, 0.84, 0.68, 0.94)
				cb.icon:SetAlpha(0.88)
				cb.lbl:SetText("|cffe8d8a8" .. cntTxt .. "|r")
			end
			cb:Show()
			rightPad = ROW_PAD + pillW + 6
		end
		row.label:ClearAllPoints()
		row.count:ClearAllPoints()
		row.count:SetPoint("RIGHT", row, "RIGHT", -rightPad, -1)
		row.label:SetPoint("LEFT", row, "LEFT", 56, -1)
		row.label:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
		row.sub:Hide()
		row.label:SetText((item.isRare and "|cff8ce0ff" or "|cffffd870") .. (item.title or "") .. "|r")
		local spots = item.spotCount or 0
		local multiFloor = item.numFloors and item.numFloors > 1
		if item.isRare then
			if item.floorNum and multiFloor then
				row.count:SetText(spots > 1 and ("|cff7fd4ffF%d - %d spots|r"):format(item.floorNum, spots) or ("|cff7fd4ffF%d - Rare|r"):format(item.floorNum))
			elseif item.floorNum then
				row.count:SetText(spots > 1 and ("|cff7fd4ff%d spots|r"):format(spots) or "|cff7fd4ffRare|r")
			else
				row.count:SetText("|cff5e8aa4Rare|r")
			end
		elseif item.floorNum and multiFloor then
			row.count:SetText(spots > 1 and ("|cff7fd4ffF%d - %d spots|r"):format(item.floorNum, spots) or ("|cff7fd4ffF%d|r"):format(item.floorNum))
		elseif item.floorNum then
			row.count:SetText(spots > 1 and ("|cffd4b56a%d spots|r"):format(spots) or "|cffd4b56aMap|r")
		else
			row.count:SetText("")
		end
		return
	end

	if item.kind == "bcols" then
		if row.hl then row.hl:Hide() end
		local bc = row.bcols
		if item.isRare then
			bc.line:SetColorTexture(0.36, 0.78, 0.98, 0.30)
			bc.rail:SetColorTexture(0.36, 0.78, 0.98, 0.36)
		else
			bc.line:SetColorTexture(0.76, 0.58, 0.24, 0.28)
			bc.rail:SetColorTexture(0.76, 0.58, 0.24, 0.34)
		end
		bc:Show()
		return
	end

	if item.kind == "boss_drop" then
		local name, hex, icon, _, _, typeLabel, iLvl = ns.ItemDisplay(item.itemID)
		local alt = item.dropIdx and item.dropIdx % 2 == 0
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", BOSS_TBL_LEFT, 0)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 0)
		if item.isRare then
			row.rewardBg:SetColorTexture(0.04, 0.08, 0.13, alt and 0.50 or 0.32)
			row.bossDropRail:SetColorTexture(0.36, 0.78, 0.98, 0.34)
		else
			row.rewardBg:SetColorTexture(0.09, 0.08, 0.06, alt and 0.46 or 0.28)
			row.bossDropRail:SetColorTexture(0.76, 0.58, 0.24, 0.32)
		end
		row.rewardBg:Show()
		row.bossDropRail:Show()

		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", BOSS_TBL_LEFT + 6, 0)
		row.icon:SetTexture(icon or 134400)
		row.icon:SetTexCoord(.08, .92, .08, .92)
		row.icon:Show()

		row.colXP:SetWidth(COL_DROP_PCT_W)
		row.colXP:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
		row.colLvl:SetPoint("RIGHT", row.colXP, "LEFT", -COL_GAP, 0)
		row.colType:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_STR_GAP, 0)
		row.label:ClearAllPoints()
		row.label:SetPoint("LEFT", row, "LEFT", BOSS_TBL_LEFT + 26, 0)
		row.label:SetPoint("RIGHT", row.colType, "LEFT", -COL_STR_GAP, 0)
		row.sub:Hide()

		local pctTxt = ns.FormatDropPct and ns.FormatDropPct(item.dropPct) or nil
		row.label:SetText(("|c%s%s|r"):format(hex or "ffffffff", name or ("Item #" .. tostring(item.itemID))))
		row.colType:SetText((typeLabel and typeLabel ~= "") and ("|cff9ea4b0" .. typeLabel .. "|r") or "|cff666666-|r")
		row.colType:Show()
		row.colLvl:SetText(iLvl and ("|cffc8ccd4" .. tostring(iLvl) .. "|r") or "|cff666666-|r")
		row.colLvl:Show()
		row.colXP:SetText(pctTxt and ("|cffd4b56a" .. pctTxt .. "|r") or "|cff666666-|r")
		row.colXP:Show()
		return
	end

	if item.kind == "ditem" then
		local e = item.entry
		if not e then return end
		local name, hex, icon, _, _, _, liveILvl, liveReq, liveBind = ns.ItemDisplay(e.itemID, true)
		local alt = item.rowIdx and item.rowIdx % 2 == 0
		local isLiveBoe = liveBind == 2
		local isBoe = e.isBoeOnly == true
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", 4, 0)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 0)
		if isBoe then
			row.rewardBg:SetColorTexture(0.05, 0.11, 0.07, alt and 0.50 or 0.32)
			row.selBar:SetColorTexture(0.28, 0.90, 0.46, 0.85)
		else
			row.rewardBg:SetColorTexture(0.09, 0.08, 0.06, alt and 0.46 or 0.28)
			row.selBar:SetColorTexture(0.76, 0.58, 0.24, 0.58)
		end
		row.rewardBg:Show()
		row.selBar:Show()

		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", ROW_PAD + 4, 0)
		row.icon:SetTexture(icon or e.icon or 134400)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.icon:Show()

		row.colXP:SetWidth(COL_DROP_PCT_W)
		row.colXP:SetPoint("TOPRIGHT", row, "TOPRIGHT", -ROW_PAD, -4)
		row.colLvl:SetWidth(44)
		row.colLvl:SetPoint("TOPRIGHT", row.colXP, "TOPLEFT", -COL_GAP, 0)

		row.label:ClearAllPoints()
		row.label:SetPoint("TOPLEFT", row, "TOPLEFT", ROW_PAD + 26, -3)
		row.label:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_STR_GAP, 0)
		row.sub:ClearAllPoints()
		row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", ROW_PAD + 26, 3)
		row.sub:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
		row.sub:Show()

		local dispName = (type(name) == "string" and name ~= "") and name or e.name or ("Item #" .. tostring(e.itemID))
		row.label:SetText(("|c%s%s|r"):format(hex or "ffe8d8a8", dispName))

		local showReq = liveReq or (e.reqLvl and e.reqLvl > 0 and e.reqLvl) or nil
		local showILvl = liveILvl or (e.iLvl and e.iLvl > 0 and e.iLvl) or nil
		if showReq then
			row.colLvl:SetText(("|c%sLv %d|r"):format(ns.DiffHex and ns.DiffHex(showReq) or "ffc8ccd4", showReq))
		elseif showILvl then
			row.colLvl:SetText(("|cffb8bcc6i%d|r"):format(showILvl))
		elseif e.dungLo and e.dungLo > 0 then
			row.colLvl:SetText(("|cff9ea4b0~%d|r"):format(e.dungLo))
		else
			row.colLvl:SetText("|cff666666-|r")
		end
		row.colLvl:Show()

		local pctTxt = (e.rate10 and e.rate10 > 0 and ns.FormatDropPct) and ns.FormatDropPct(e.rate10) or nil
		row.colXP:SetText(pctTxt and ("|cffd4b56a" .. pctTxt .. "|r") or "|cff666666-|r")
		row.colXP:Show()

		local subParts = {}
		if isBoe then
			subParts[#subParts + 1] = "|cff59ff73BoE|r"
		else
			local boeTag = (e.isBoe or isLiveBoe) and " |cff59ff73[BoE]|r" or ""
			subParts[#subParts + 1] = "|cffffd200Boss:|r |cffe2e6ec" .. (e.sourceLabel or "Boss") .. "|r" .. boeTag
		end
		if e.dungName and e.dungName ~= "" then
			subParts[#subParts + 1] = "|cffd2a6ff" .. e.dungName .. "|r"
		end
		if e.subLabel and e.subLabel ~= "" then
			subParts[#subParts + 1] = "|cff9ea4b0" .. e.subLabel .. "|r"
		end
		row.sub:SetText(table.concat(subParts, "  -  "))
		return
	end

	if item.kind == "gmat_compact" then
		local e = item.entry
		if item.expanded then
			row.selBg:SetColorTexture(0.95, 0.78, 0.25, 0.09)
			row.selBg:Show()
			row.selBar:SetColorTexture(0.86, 0.68, 0.25, 0.72)
			row.selBar:Show()
		end
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", ROW_PAD + 3, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.icon:SetTexture((e and e.icon) or 134400)
		row.icon:Show()
		local nz = (e and e.zones) and #e.zones or 0
		local tag = item.expanded and "|cffffd200[-]|r" or "|cff9a9fa8[+]|r"
		local skillPart = (item.showSkill and e and e.catLabel) and (("|c%s%s|r |cff666666-|r "):format(e.color or "ffe6b36a", e.catLabel)) or ""
		row.count:SetText(("%s|cffb8bec8%d %s|r  %s"):format(skillPart, nz, nz == 1 and "zone" or "zones", tag))
		PlaceRowLabels(row, ROW_PAD + 24, false)
		row.label:SetText(e and ("|c%s%s|r"):format(e.color or "ffe6b36a", e.name or "") or "")
		return
	end

	if item.kind == "gmat" then
		local e = item.entry
		if item.expanded then
			row.selBg:SetColorTexture(0.95, 0.78, 0.25, 0.09)
			row.selBg:Show()
			row.selBar:SetColorTexture(0.86, 0.68, 0.25, 0.72)
			row.selBar:Show()
		end
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", ROW_PAD + 2, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local titleTxt, rightTxt
		if item.isDrop and e and e.itemID then
			local name, hex, icon = ns.ItemDisplay(e.itemID)
			row.icon:SetTexture(icon or 134400)
			titleTxt = ("|c%s%s|r"):format(hex or e.color or "ffe8d8a8", name or e.name or ("Item #" .. tostring(e.itemID)))
			local pctTxt = (e.rate10 and e.rate10 > 0 and ns.FormatDropPct) and ns.FormatDropPct(e.rate10) or nil
			rightTxt = ("|c%s%s|r%s"):format(e.color or "ffd8dde6", e.catLabel or "World Drop", pctTxt and (" |cffffd200" .. pctTxt .. "|r") or "")
		elseif e then
			row.icon:SetTexture(e.icon or 134400)
			titleTxt = ("|c%s%s|r"):format(e.color or "ffe6b36a", e.name or "")
			local nz = e.zones and #e.zones or 0
			rightTxt = ("|c%s%s|r |cff888888(%d %s)|r"):format(e.color or "ffe6b36a", e.catLabel or "", nz, nz == 1 and "zone" or "zones")
		end
		row.icon:Show()
		row.count:SetText(rightTxt or "")
		PlaceRowLabels(row, ROW_PAD + 26, true)
		row.label:SetText(titleTxt or "")
		row.sub:SetText(item.sub or "")
		return
	end

	if item.kind == "gzone_item" then
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", BOSS_TBL_LEFT, 0)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 0)
		if item.isHere then
			row.rewardBg:SetColorTexture(0.16, 0.42, 0.24, 0.24)
			row.bossDropRail:SetColorTexture(0.35, 0.90, 0.48, 0.65)
		else
			row.rewardBg:SetColorTexture(0.09, 0.08, 0.06, 0.36)
			row.bossDropRail:SetColorTexture(0.76, 0.58, 0.24, 0.36)
		end
		row.rewardBg:Show()
		row.bossDropRail:Show()
		local z = item.zone
		local zName = z and z.name or ""
		if item.highlight then
			zName = "|cffffd200" .. zName .. "|r"
		elseif item.isHere then
			zName = "|cff78ff98" .. zName .. "|r |cff88c896(Here)|r"
		else
			zName = "|cffe8e2d2" .. zName .. "|r"
		end
		row.count:SetText(item.rangeTag or "")
		PlaceRowLabels(row, BOSS_TBL_LEFT + 10, false)
		row.label:SetText(zName)
		return
	end

	if item.kind == "gzones" then
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", BOSS_TBL_LEFT, 0)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 0)
		row.rewardBg:SetColorTexture(0.09, 0.08, 0.06, 0.38)
		row.rewardBg:Show()
		row.bossDropRail:SetColorTexture(0.76, 0.58, 0.24, 0.36)
		row.bossDropRail:Show()
		row.count:SetText("")
		PlaceRowLabels(row, BOSS_TBL_LEFT + 8, false)
		row.label:SetText(item.text or "")
		return
	end

	if item.kind == "dung_open" then
		local i = item.i
		if item.inView then
			row.selBg:SetColorTexture(0.58, 0.36, 0.92, 0.14)
			row.selBg:Show()
			row.selBar:SetColorTexture(0.76, 0.56, 1, 0.92)
			row.selBar:Show()
		end
		row.icon:SetPoint("LEFT", 5, 0)
		if i and i ~= 0 and D.cat[i] then
			ns.PaintCategoryIcon(row.icon, D.cat[i])
		else
			row.icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
			row.icon:SetTexCoord(.08, .92, .08, .92)
		end
		row.icon:Show()
		row.count:SetText(item.inView and "|cff59ff73Map On|r" or (item.hasMap and "|cff7fd4ffMap Off|r" or "|cffe8d8a8Entrance|r"))
		PlaceRowLabels(row, 23, true)
		row.label:SetText("|cffd2a6ff" .. item.title .. " Map|r")
		row.sub:SetText(item.sub or "")
		return
	end

	if item.kind == "logquest" then
		local tb = row.trackBtn
		tb.questID = item.questID
		tb.tick:SetChecked(item.watched == true)
		tb:SetPoint("LEFT", row, "LEFT", 4, 0)
		tb:Show()

		row.icon:SetPoint("LEFT", 24, 0)
		PaintStateIcon(row.icon, nil, item.state or "log")
		row.icon:Show()

		local onTracker = (not ui.found) and (ns.IsTrackerTab and ns.IsTrackerTab())
		local focusQ = ns.ActiveFocusQuest and ns.ActiveFocusQuest() or nil
		local selected = (focusQ ~= nil and focusQ == item.questID) or (ui.detailQuestID ~= nil and ui.detailQuestID == item.questID)
		if selected then
			if onTracker then
				row.selBg:SetColorTexture(0.20, 0.90, 0.42, 0.18)
				row.selBar:SetColorTexture(0.28, 0.98, 0.48, 0.98)
			else
				row.selBg:SetColorTexture(1, 0.84, 0.25, 0.14)
				row.selBar:SetColorTexture(1, 0.84, 0.25, 0.95)
			end
			row.selBg:Show()
			row.selBar:Show()
		elseif onTracker then
			row.selBg:SetColorTexture(1, 0.82, 0.20, 0.10)
			row.selBg:Show()
			row.selBar:SetColorTexture(1, 0.82, 0.20, 0.82)
			row.selBar:Show()
		end

		local minimal = ns.db and ns.db.minimalQuestInfo == true
		row.colXP:ClearAllPoints()
		row.colLvl:ClearAllPoints()
		row.starterBtn:ClearAllPoints()
		row.label:ClearAllPoints()
		if minimal then
			row.colLvl:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
		else
			row.colXP:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
			row.colLvl:SetPoint("RIGHT", row.colXP, "LEFT", -COL_GAP, 0)
			row.starterBtn:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_STR_GAP, 0)
		end
		if item.groupCount and item.groupCount > 0 then
			local gb = row.groupBadge
			gb.questID = item.groupQuestID
			ns.StyleGroupCountPill(gb, item.groupCount)
			gb:SetPoint("LEFT", row, "LEFT", 42, 0)
			gb:Show()
			row.label:SetPoint("LEFT", gb, "RIGHT", 6, 0)
		else
			row.label:SetPoint("LEFT", row, "LEFT", 44, 0)
		end
		if minimal then
			row.label:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_GAP, 0)
		else
			row.label:SetPoint("RIGHT", row.starterBtn, "LEFT", -COL_STR_GAP, 0)
		end
		row.sub:Hide()

		local titleColor = selected and (onTracker and "|cff59ff73" or "|cffffd200") or (onTracker and "|cffffd200" or nil)
		local rawTitle = item.title or ("Quest #" .. tostring(item.questID))
		row.label:SetText(titleColor and (titleColor .. rawTitle .. "|r") or rawTitle)
		row.colLvl:SetText(item.lvlTxt or "|cff666666-|r")
		row.colLvl:Show()
		if not minimal then
			row.starterBtn.lbl:SetText(item.zone and ("|cff9ea4b0" .. item.zone .. "|r") or "|cff666666-|r")
			row.starterBtn:Show()
			row.colXP:SetText(item.xpColTxt or "|cff7fd4ffIn Log|r")
			row.colXP:Show()
		end
		return
	end

	if item.kind == "cstep" then
		local i = item.i
		local minimal = ns.db and ns.db.minimalQuestInfo == true
		row.rewardBg:ClearAllPoints()
		row.rewardBg:SetPoint("TOPLEFT", 18, -1)
		row.rewardBg:SetPoint("BOTTOMRIGHT", -2, 1)
		row.rewardBg:SetColorTexture(0.06, 0.08, 0.10, 0.42)
		row.rewardBg:Show()

		local shiftX = 0
		if item.trackQuestID then
			local tb = row.trackBtn
			tb.questID = item.trackQuestID
			tb.tick:SetChecked(item.watched == true)
			tb:SetPoint("LEFT", row, "LEFT", 20, 0)
			tb:Show()
			shiftX = 18
		end

		-- Numbered bullet indented cleanly under the parent quest row
		row.num:SetPoint("LEFT", row, "LEFT", 24 + shiftX, 0)
		row.icon:SetSize(14, 14)
		row.icon:SetPoint("LEFT", 42 + shiftX, 0)
		PaintStateIcon(row.icon, i, item.state)
		row.icon:Show()

		-- Align cstep columns with the 4-column quest grid (`Quest | Starter | Lvl | XP`) or compact Minimal (`Quest | Status | Lvl`)
		row.colXP:ClearAllPoints()
		row.colLvl:ClearAllPoints()
		row.starterBtn:ClearAllPoints()
		row.label:ClearAllPoints()
		row.count:ClearAllPoints()
		local labelLeftAnchor, labelLeftOff
		if item.groupCount and item.groupCount > 0 then
			local gb = row.groupBadge
			gb.questID = item.groupQuestID
			ns.StyleGroupCountPill(gb, item.groupCount)
			gb:SetPoint("LEFT", row, "LEFT", 58 + shiftX, 0)
			gb:Show()
			labelLeftAnchor, labelLeftOff = gb, 5
		else
			labelLeftAnchor, labelLeftOff = nil, 60 + shiftX
		end
		if labelLeftAnchor then
			row.label:SetPoint("LEFT", labelLeftAnchor, "RIGHT", labelLeftOff, 0)
		else
			row.label:SetPoint("LEFT", row, "LEFT", labelLeftOff, 0)
		end
		if minimal then
			row.colLvl:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
			local tagTxt = nil
			if item.isDone then
				tagTxt = "|cff6d8f74Done|r"
			elseif item.state == "ready" then
				tagTxt = "|cffffd200Ready|r"
			elseif item.state == "log" then
				tagTxt = "|cff7fd4ffIn Log|r"
			elseif item.inDungeonTab and item.isCurrent and item.state == "avail" then
				tagTxt = "|cff78e09eNext|r"
			elseif item.inDungeonTab and item.isDungeonStep then
				tagTxt = "|cffb993ffDungeon|r"
			end
			if tagTxt then
				row.count:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_GAP, 0)
				row.count:SetText(tagTxt)
				row.label:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
			else
				row.label:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_GAP, 0)
			end
		else
			row.colXP:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
			row.colLvl:SetPoint("RIGHT", row.colXP, "LEFT", -COL_GAP, 0)
			row.starterBtn:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_STR_GAP, 0)
			row.label:SetPoint("RIGHT", row.starterBtn, "LEFT", -COL_STR_GAP, 0)
		end
		row.sub:Hide()

		local cleanTitle = D.title[i] or ""
		local starterTxt = item.starterName or "-"
		local onTracker = (not ui.found) and (ns.IsTrackerTab and ns.IsTrackerTab())
		local selPin = ns.FocusedPin()
		local focusQ = ns.ActiveFocusQuest and ns.ActiveFocusQuest() or nil
		local stepQ = item.inLogQuestID or item.trackQuestID or (D.qid[i] ~= 0 and D.qid[i] or nil)
		local isSelected = (selPin ~= nil and (selPin == i or (D.qid[selPin] ~= 0 and D.qid[selPin] == D.qid[i])))
			or (onTracker and stepQ ~= nil and ((focusQ ~= nil and focusQ == stepQ) or (ui.detailQuestID ~= nil and ui.detailQuestID == stepQ)))
		local isOnQuest = onTracker and (item.state == "log" or item.state == "ready" or item.inLogQuestID ~= nil)
		local dungStepStyle = nil
		if item.inDungeonTab and not item.isDone then
			if item.state == "ready" then
				dungStepStyle = DUNG_STATUS_STYLE.ready
			elseif item.state == "log" then
				dungStepStyle = DUNG_STATUS_STYLE.log
			elseif item.isCurrent and item.state == "avail" then
				dungStepStyle = DUNG_STATUS_STYLE.chain_prog
			end
		end
		if isSelected then
			if onTracker then
				row.selBg:SetColorTexture(0.20, 0.90, 0.42, 0.18)
				row.selBar:SetColorTexture(0.28, 0.98, 0.48, 0.98)
			else
				row.selBg:SetColorTexture(1, 0.84, 0.25, 0.15)
				row.selBar:SetColorTexture(1, 0.84, 0.25, 0.95)
			end
			row.selBg:Show()
			row.selBar:Show()
		elseif isOnQuest then
			row.selBg:SetColorTexture(1, 0.82, 0.20, 0.11)
			row.selBg:Show()
			row.selBar:SetColorTexture(1, 0.82, 0.20, 0.86)
			row.selBar:Show()
		elseif dungStepStyle then
			row.selBg:SetColorTexture(dungStepStyle.bg[1], dungStepStyle.bg[2], dungStepStyle.bg[3], dungStepStyle.bg[4])
			row.selBg:Show()
			row.selBar:SetColorTexture(dungStepStyle.bar[1], dungStepStyle.bar[2], dungStepStyle.bar[3], dungStepStyle.bar[4])
			row.selBar:Show()
		end
		if item.isDone then
			row:SetAlpha(isSelected and 0.90 or 0.66)
			row.num:SetText(("|cff777b84%d.|r"):format(item.n))
			row.icon:SetDesaturated(true)
			row.icon:SetVertexColor(.62, .65, .70)
			row.icon:SetAlpha(.70)
			local doneCol = isSelected and (onTracker and "|cff59ff73" or "|cffffd200") or "|cff777b84"
			row.label:SetText(doneCol .. cleanTitle .. "|r")
			if not minimal then
				row.starterBtn.lbl:SetText("|cff778899" .. starterTxt .. "|r")
				row.colXP:SetText(item.xpColTxt or "|cff6d8f74Done|r")
			end
		elseif onTracker then
			local numHex = isSelected and "ff59ff73" or (isOnQuest and "ffffdf59" or "ff98a2b0")
			local txtHex = isSelected and "ff59ff73" or (isOnQuest and "ffffd200" or "ffd0d6de")
			row.num:SetText(("|c%s%d.|r"):format(numHex, item.n))
			row.label:SetText(("|c%s%s|r"):format(txtHex, cleanTitle))
			if not minimal then
				row.starterBtn.lbl:SetText(item.starterName and ("|cff7fd4ff" .. starterTxt .. "|r") or "|cff666666-|r")
				row.colXP:SetText(item.xpColTxt or "|cff666666-|r")
			end
		elseif item.inDungeonTab then
			local numHex, txtHex
			if isSelected then
				numHex, txtHex = "ffffdf59", "ffffd200"
			elseif item.state == "ready" then
				numHex, txtHex = "ffffd200", "ffb8ffca"
			elseif item.state == "log" then
				numHex, txtHex = "ff7fd4ff", "ffc8ecff"
			elseif item.isCurrent and item.state == "avail" then
				numHex, txtHex = "ffffdf59", "ff59ff73"
			elseif item.state == "locked" then
				numHex, txtHex = "ff8f99a6", "ffc8cfd8"
			else
				numHex, txtHex = "ff59ff73", "ff59ff73"
			end
			row.num:SetText(("|c%s%d.|r"):format(numHex, item.n))
			local suffix = (not minimal and item.isDungeonStep) and " |cffb993ff[Dungeon]|r" or ""
			row.label:SetText(("|c%s%s|r%s"):format(txtHex, cleanTitle, suffix))
			if not minimal then
				row.starterBtn.lbl:SetText(item.starterName and ("|cff7fd4ff" .. starterTxt .. "|r") or "|cff666666-|r")
				row.colXP:SetText(item.xpColTxt or "|cff666666-|r")
			end
		else
			row.num:SetText(("|c%s%d.|r"):format(item.isCurrent and "ffffdf59" or "ff59ff73", item.n))
			row.label:SetText((isSelected and "|cffffd200" or "|cff59ff73") .. cleanTitle .. "|r")
			if not minimal then
				row.starterBtn.lbl:SetText(item.starterName and ("|cff7fd4ff" .. starterTxt .. "|r") or "|cff666666-|r")
				row.colXP:SetText(item.xpColTxt or "|cff666666-|r")
			end
		end
		row.colLvl:SetText(item.lvlTxt or "|cff666666-|r")
		row.colLvl:Show()
		if not minimal then
			row.starterBtn:Show()
			row.colXP:Show()
		end
		return
	end

	-- Standard `quest`, `result`, or `poi` row
	local i = item.i
	local checkShift = 0
	if item.kind == "quest" and item.trackQuestID then
		local tb = row.trackBtn
		tb.questID = item.trackQuestID
		tb.tick:SetChecked(item.watched == true)
		tb:SetPoint("LEFT", row, "LEFT", 4, 0)
		tb:Show()
		checkShift = 18
	end
	row.icon:SetPoint("LEFT", 6 + checkShift, 0)
	if item.state then
		PaintStateIcon(row.icon, i, item.state)
	else
		ns.PaintCategoryIcon(row.icon, D.cat[i])
	end
	row.icon:Show()

	local onTracker = (not ui.found) and (ns.IsTrackerTab and ns.IsTrackerTab())
	local selPin = ns.FocusedPin()
	local selQid = (selPin and D.qid[selPin] ~= 0) and D.qid[selPin] or nil
	local focusQ = onTracker and ns.ActiveFocusQuest and ns.ActiveFocusQuest() or nil
	local rowQ = item.inLogQuestID or item.trackQuestID or (D.qid[i] ~= 0 and D.qid[i] or nil)
	-- When a chain is expanded, its active child bullet displays the single selection/on-quest highlight (never duplicate on the parent row).
	local selected = false
	if not (item.hasChain and item.expanded) then
		if selPin ~= nil then
			if item.hasChain then
				selected = (selPin == i or selPin == item.activePin
					or (selQid and (D.qid[i] == selQid or (item.activePin and D.qid[item.activePin] == selQid)))
					or (item.chainSet and item.chainSet[selPin] == true))
			else
				selected = (selPin == i or (item.activePin and selPin == item.activePin)
					or (selQid and (D.qid[i] == selQid or (item.activePin and D.qid[item.activePin] == selQid))))
			end
		end
		if not selected and onTracker and rowQ ~= nil then
			selected = (focusQ ~= nil and focusQ == rowQ) or (ui.detailQuestID ~= nil and ui.detailQuestID == rowQ)
		end
	end
	local isOnQuest = onTracker and (not (item.hasChain and item.expanded))
		and (item.state == "log" or item.state == "ready" or item.inLogQuestID ~= nil)
	local dungStyle = item.dungStatus and DUNG_STATUS_STYLE[item.dungStatus.kind] or nil
	if selected then
		if onTracker then
			row.selBg:SetColorTexture(0.20, 0.90, 0.42, 0.18)
			row.selBar:SetColorTexture(0.28, 0.98, 0.48, 0.98)
		else
			row.selBg:SetColorTexture(1, 0.84, 0.25, 0.14)
			row.selBar:SetColorTexture(1, 0.84, 0.25, 0.95)
		end
		row.selBg:Show()
		row.selBar:Show()
	elseif isOnQuest then
		row.selBg:SetColorTexture(1, 0.82, 0.20, 0.10)
		row.selBg:Show()
		row.selBar:SetColorTexture(1, 0.82, 0.20, 0.82)
		row.selBar:Show()
	elseif dungStyle then
		row.selBg:SetColorTexture(dungStyle.bg[1], dungStyle.bg[2], dungStyle.bg[3], dungStyle.bg[4])
		row.selBg:Show()
		row.selBar:SetColorTexture(dungStyle.bar[1], dungStyle.bar[2], dungStyle.bar[3], dungStyle.bar[4])
		row.selBar:Show()
	end

	local hasSub = item.sub ~= nil and item.sub ~= ""
	if item.kind == "quest" and item.lvlTxt then
		local minimal = ns.db and ns.db.minimalQuestInfo == true
		-- Structured quest grid: 4 columns (`Quest | Starter | Lvl | XP`) or minimal (`Quest | Lvl`)
		row.colXP:ClearAllPoints()
		row.colLvl:ClearAllPoints()
		row.starterBtn:ClearAllPoints()
		row.label:ClearAllPoints()
		if minimal then
			row.colLvl:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
		else
			row.colXP:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
			row.colLvl:SetPoint("RIGHT", row.colXP, "LEFT", -COL_GAP, 0)
			row.starterBtn:SetPoint("RIGHT", row.colLvl, "LEFT", -COL_STR_GAP, 0)
		end
		if item.hasChain then
			local cb = row.chainBtn
			cb:ClearAllPoints()
			cb:SetPoint("LEFT", row, "LEFT", 24 + checkShift, 0)
			cb.icon:SetTexture(ns.MEDIA .. (item.expanded and "minus" or "plus"))
			cb.icon:Show()
			local steps = item.chainSteps or 2
			local doneCnt = item.chainDone or 0
			local cntTxt = doneCnt > 0 and ("%d/%d"):format(doneCnt, steps) or tostring(steps)
			local pillW = cntTxt:find("/", 1, true) and (#cntTxt >= 4 and 58 or 52) or (#cntTxt >= 2 and 46 or CHAIN_BTN_W)
			cb:SetWidth(pillW)
			if item.expanded then
				cb.frame:SetVertexColor(1, 0.96, 0.80, 1)
				cb.icon:SetAlpha(1)
				cb.lbl:SetText("|cffffd200" .. cntTxt .. "|r")
			else
				cb.frame:SetVertexColor(0.90, 0.84, 0.68, 0.94)
				cb.icon:SetAlpha(0.88)
				cb.lbl:SetText("|cffe8d8a8" .. cntTxt .. "|r")
			end
			cb:Show()
			if item.groupCount and item.groupCount > 0 and not item.expanded then
				local gb = row.groupBadge
				gb.questID = item.groupQuestID
				ns.StyleGroupCountPill(gb, item.groupCount)
				gb:SetPoint("LEFT", cb, "RIGHT", 4, 0)
				gb:Show()
				row.label:SetPoint("LEFT", gb, "RIGHT", 6, 0)
			else
				row.label:SetPoint("LEFT", cb, "RIGHT", 6, 0)
			end
		elseif item.groupCount and item.groupCount > 0 then
			local gb = row.groupBadge
			gb.questID = item.groupQuestID
			ns.StyleGroupCountPill(gb, item.groupCount)
			gb:SetPoint("LEFT", row, "LEFT", 24 + checkShift, 0)
			gb:Show()
			row.label:SetPoint("LEFT", gb, "RIGHT", 6, 0)
		else
			row.label:SetPoint("LEFT", row, "LEFT", 26 + checkShift, 0)
		end
		local rightAnchor = minimal and row.colLvl or row.starterBtn
		local rightGap = minimal and COL_GAP or COL_STR_GAP
		if dungStyle then
			local sb = row.statusBadge
			sb.status = item.dungStatus
			sb.frame:SetVertexColor(dungStyle.frame[1], dungStyle.frame[2], dungStyle.frame[3], dungStyle.frame[4])
			sb.lbl:SetText(dungStyle.text)
			local tw = sb.lbl:GetStringWidth()
			if type(tw) ~= "number" or issecretvalue(tw) or tw <= 0 then
				tw = #dungStyle.plain * 6
			end
			sb:SetWidth(math.max(44, math.ceil(tw + 14)))
			sb:ClearAllPoints()
			sb:SetPoint("RIGHT", rightAnchor, "LEFT", -rightGap, 0)
			sb:Show()
			row.label:SetPoint("RIGHT", sb, "LEFT", -6, 0)
		else
			row.label:SetPoint("RIGHT", rightAnchor, "LEFT", -rightGap, 0)
		end
		row.sub:Hide()

		local rawName = D.title[item.titlePin or i] or ""
		local nameTxt
		if selected then
			nameTxt = (onTracker and "|cff59ff73" or "|cffffd200") .. rawName .. "|r"
		elseif isOnQuest then
			nameTxt = "|cffffd200" .. rawName .. "|r"
		elseif item.state == "done" then
			nameTxt = "|cff777b84" .. rawName .. "|r"
			row.icon:SetAlpha(0.75)
		elseif dungStyle then
			nameTxt = "|c" .. dungStyle.titleHex .. rawName .. "|r"
		elseif item.state == "locked" then
			nameTxt = "|cff999999" .. rawName .. "|r"
		else
			nameTxt = rawName
		end
		row.label:SetText(nameTxt)
		row.colLvl:SetText(item.lvlTxt)
		row.colLvl:Show()
		if not minimal then
			if item.starterName then
				local sHex = (item.state == "done" and not selected) and "ff778899" or "ff7fd4ff"
				row.starterBtn.lbl:SetText("|c" .. sHex .. item.starterName .. "|r")
			else
				row.starterBtn.lbl:SetText("|cff666666-|r")
			end
			row.starterBtn:Show()
			row.colXP:SetText(item.xpColTxt or "|cff666666-|r")
			row.colXP:Show()
		end
		return
	end

	local onMap = item.here
	if onMap == nil then onMap = ns.IsPinOnCurrentMap(i) end
	local badgeTxt = item.rightTxt
	if not badgeTxt then
		if item.state then
			badgeTxt = ns.StateBadge(item.state, onMap, i)
		else
			badgeTxt = onMap and "|cff59ff73on map|r" or (ns.ZoneName(i) or "")
		end
	end
	PlaceRowLabels(row, 23, hasSub)
	local titleTxt = ns.FormatPinTitle(i, selected)
	if item.state == "done" and not selected then
		titleTxt = "|cff777b84" .. StripCodes(titleTxt) .. "|r"
		row.icon:SetAlpha(0.75)
	elseif item.state == "locked" and not selected then
		titleTxt = "|cff999999" .. StripCodes(titleTxt) .. "|r"
	end
	row.count:SetText(badgeTxt or "")
	row.label:SetText(titleTxt)
	if hasSub then row.sub:SetText(item.sub) end
end

---------------------------------------------------------------------------
-- Variable-Height Virtualized Viewport Renderer
---------------------------------------------------------------------------
local MakeRow

local function FirstVisibleIndex(items, scrollY)
	local lo, hi = 1, #items
	local ans = #items + 1
	while lo <= hi do
		local mid = math.floor((lo + hi) * 0.5)
		local it = items[mid]
		if (it.top + it.h) > scrollY then
			ans = mid
			hi = mid - 1
		else
			lo = mid + 1
		end
	end
	return ans
end

local function Render()
	if not ui.list or (ui.detailsPane and ui.detailsPane:IsShown()) then return end
	local listH = ui.list:GetHeight()
	if not listH or listH <= 0 then return end
	local items = ui.items
	local totalH = ui.totalH or 0
	local maxScroll = math.max(0, totalH - listH)

	if ui.revealItemIdx then
		local target = items[ui.revealItemIdx]
		local pinTop = target and (target.kind == "boss" or target.pinTop == true)
		ui.revealItemIdx = nil
		ui.revealPin = nil
		ui.revealBoss = nil
		if target then
			if pinTop then
				ui.scrollPx = math.min(maxScroll, math.max(0, target.top - 8))
			elseif target.top < (ui.scrollPx + 24) then
				ui.scrollPx = math.max(0, target.top - 28)
			elseif (target.top + target.h) > (ui.scrollPx + listH - 24) then
				ui.scrollPx = math.min(maxScroll, target.top + target.h - listH + 36)
			end
			if ui.lastKey then ui.scrollByKey[ui.lastKey] = ui.scrollPx end
		end
	end

	ui.scrollPx = math.max(0, math.min(ui.scrollPx or 0, maxScroll))
	local tipOwner = GameTooltip:IsShown() and GameTooltip:GetOwner() or nil
	local first = FirstVisibleIndex(items, ui.scrollPx)
	wipe(visDungeonItems)
	local r = 0
	for idx = first, #items do
		local it = items[idx]
		if it.top >= ui.scrollPx + listH then break end
		r = r + 1
		local row = ui.rows[r] or MakeRow(r)
		RenderRow(row, it, it.top - ui.scrollPx)
		if it.kind == "ditem" and it.itemID then
			visDungeonItems[#visDungeonItems + 1] = it.itemID
		end
	end
	if ns.QueueVisibleDungeonItems then
		ns.QueueVisibleDungeonItems(visDungeonItems)
	end
	for k = r + 1, #ui.rows do
		local row = ui.rows[k]
		if tipOwner and (tipOwner == row or tipOwner == row.header or tipOwner == row.groupBadge or tipOwner == row.statusBadge or tipOwner == row.starterBtn or tipOwner == row.trackBtn or tipOwner == row.chainBtn) then
			GameTooltip:Hide()
			tipOwner = nil
		end
		row:Hide()
		row.item = nil
	end
	if hoverBossRow then
		local it = hoverBossRow:IsShown() and hoverBossRow.item or nil
		local sameBoss = it and it.inView and (
			(it.kind == "boss" and it.title == hoverBossName)
			or (it.kind == "boss_drop" and it.bossName == hoverBossName)
		)
		if not sameBoss then
			hoverBossRow, hoverBossName = nil, nil
			if ns.HighlightDungeonBoss then ns.HighlightDungeonBoss(nil) end
		end
	end
	ui.rows.n = r
	if ns.SyncPanelScrollBar then
		ns.SyncPanelScrollBar(ui.scrollPx, listH, totalH)
	end

	if tipOwner then
		for k = 1, r do
			local row = ui.rows[k]
			if row and (tipOwner == row or tipOwner == row.header or tipOwner == row.groupBadge or tipOwner == row.statusBadge or tipOwner == row.starterBtn or tipOwner == row.trackBtn or tipOwner == row.chainBtn) then
				GameTooltip:Hide()
				local over = tipOwner:IsShown() and tipOwner:IsMouseOver()
				if not issecretvalue(over) and over and row.item then
					local onEnter = tipOwner:GetScript("OnEnter")
					if onEnter then onEnter(tipOwner) end
				end
				break
			end
		end
	end
end
ns.RenderPanelRows = Render

---------------------------------------------------------------------------
-- Row Click Dispatch, Settings Mutation & Tooltips
---------------------------------------------------------------------------
local function ApplySettingToggle(skey)
	local db = ns.db
	if not db then return end
	local facIdx = skey:match("^fac_(%d)$")
	if facIdx then
		local k = tonumber(facIdx)
		if not ns.factions then ns.factions = ns.DefaultFactions() end
		local nextOn = not ns.factions[k]
		ns.factions[k] = nextOn
		Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.OnFactionsChanged then ns.OnFactionsChanged() elseif ns.Refresh then ns.Refresh() end
		return
	end
	if skey:match("^blizz_") and ns.GetBlizzMapFilter and ns.SetBlizzMapFilter then
		local nextOn = not ns.GetBlizzMapFilter(skey)
		if ns.SetBlizzMapFilter(skey, nextOn) then
			Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if ns.NotifySetting then ns.NotifySetting(skey) end
			ns.OnLayerChanged()
		end
		return
	end
	local stitch = ns.OM and ns.OM:GetModule("worldmap")
	if skey == "trackMyZone" then
		db.trackMyZone = not (db.trackMyZone ~= false)
		Sound(db.trackMyZone and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("trackMyZone") end
		if ns.TrackZoneQuests then ns.TrackZoneQuests(true) end
		ns.OnLayerChanged()
	elseif skey == "focusQuest" then
		db.focusQuest = not (db.focusQuest ~= false)
		Sound(db.focusQuest and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if not db.focusQuest then
			if ns.SetClickFocus then ns.SetClickFocus(nil) end
			if ns.ClearTrackerFocus then ns.ClearTrackerFocus() end
		end
		if ns.NotifySetting then ns.NotifySetting("focusQuest") end
		if ns.UpdateFocus then ns.UpdateFocus(true) end
		if ns.Refresh then ns.Refresh() end
	elseif skey == "groupQuestCount" then
		db.groupQuestCount = not (db.groupQuestCount ~= false)
		Sound(db.groupQuestCount and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("groupQuestCount") end
		if ns.RefreshGroupQuestCounts then
			ns.RefreshGroupQuestCounts()
		else
			if ns.OnGroupQuestsChanged then ns.OnGroupQuestsChanged() end
			ns.OnLayerChanged()
		end
	elseif skey == "hideCompleted" then
		db.hideCompleted = not db.hideCompleted
		Sound(db.hideCompleted and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("hideCompleted") end
		if ns.Refresh then ns.Refresh() end
	elseif skey == "trackerTrackedOnly" then
		db.trackerTrackedOnly = not (db.trackerTrackedOnly == true)
		Sound(db.trackerTrackedOnly and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("trackerTrackedOnly") end
		if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
		ns.OnLayerChanged()
	elseif skey == "minimalQuestInfo" then
		db.minimalQuestInfo = not (db.minimalQuestInfo == true)
		Sound(db.minimalQuestInfo and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("minimalQuestInfo") end
		if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
		ns.OnLayerChanged()
	elseif skey == "enabled" then
		db.enabled = not (db.enabled ~= false)
		Sound(db.enabled and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("enabled") end
		if ns.Refresh then ns.Refresh() end
	elseif skey == "mapBanner" then
		db.mapBanner = not (db.mapBanner ~= false)
		Sound(db.mapBanner and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("mapBanner") end
		if ns.InvalidateMapBanner then ns.InvalidateMapBanner() end
		if ns.Refresh then ns.Refresh() end
	elseif skey == "mapBannerGather" then
		db.mapBannerGather = not (db.mapBannerGather ~= false)
		Sound(db.mapBannerGather and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("mapBannerGather") end
		if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
		if ns.InvalidateMapBanner then ns.InvalidateMapBanner() end
		ns.OnLayerChanged()
	elseif skey == "mapBannerMyProfOnly" then
		db.mapBannerMyProfOnly = not (db.mapBannerMyProfOnly == true)
		Sound(db.mapBannerMyProfOnly and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.NotifySetting then ns.NotifySetting("mapBannerMyProfOnly") end
		if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
		if ns.RefreshBannerProfessions then ns.RefreshBannerProfessions() end
		ns.OnLayerChanged()
	elseif skey == "nodeShimmer" then
		local nextOn = not (db.nodeShimmer == true)
		Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.SetNodeShimmer then ns.SetNodeShimmer(nextOn) else db.nodeShimmer = nextOn end
		if ns.NotifySetting then ns.NotifySetting("nodeShimmer") end
		if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
		ns.OnLayerChanged()
	elseif stitch and stitch.db then
		if skey == "stitch_enabled" then
			stitch.db.enabled = not (stitch.db.enabled ~= false)
			Sound(stitch.db.enabled and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if ns.NotifySetting then ns.NotifySetting("seamless") end
			ns.Print("the seamless map changes after a /reload.")
			ns.OnLayerChanged()
		elseif skey == "stitch_dungeonMaps" then
			local on = not (stitch.db.dungeonMaps ~= false)
			stitch.db.dungeonMaps = on
			stitch.db.icons = on
			Sound(on and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if ns.NotifySetting then ns.NotifySetting("dungeonMaps") end
			if stitch.SetDungeonMaps then stitch.SetDungeonMaps(on) end
			if ns.Refresh then ns.Refresh() end
		elseif skey == "stitch_autoSwitch" then
			stitch.db.autoSwitch = not (stitch.db.autoSwitch ~= false)
			Sound(stitch.db.autoSwitch and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if ns.NotifySetting then ns.NotifySetting("autoSwitch") end
			if ns.RefreshMapStage then ns.RefreshMapStage(ns.AutoZoneMap and ns.AutoZoneMap() or nil) end
			if ns.Refresh then ns.Refresh() else ns.OnLayerChanged() end
		elseif skey == "stitch_openZoomed" then
			stitch.db.openZoomed = not (stitch.db.openZoomed ~= false)
			Sound(stitch.db.openZoomed and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if ns.NotifySetting then ns.NotifySetting("openZoomed") end
			ns.OnLayerChanged()
		elseif skey == "stitch_gapFills" then
			stitch.db.gapFills = not (stitch.db.gapFills ~= false)
			Sound(stitch.db.gapFills and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if stitch.Refresh then stitch:Refresh() end
			if ns.NotifySetting then ns.NotifySetting("gapFills") end
			ns.OnLayerChanged()
		elseif skey == "stitch_unexplored" then
			local cur = ns.UnexploredMode and ns.UnexploredMode() or "dim"
			local nextMode = (cur == "dim") and "show" or "dim"
			if ns.SetUnexploredMode then ns.SetUnexploredMode(nextMode) end
			Sound(nextMode == "dim" and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			if ns.NotifySetting then ns.NotifySetting("unexplored") end
			if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
			ns.OnLayerChanged()
		end
	end
end

local function ShowRewardItemTooltip(owner, item)
	local D = ns.DATA
	local _, _, _, _, link = ns.ItemDisplay(item.itemID)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if link and GameTooltip.SetHyperlink then
		GameTooltip:SetHyperlink(link)
	elseif GameTooltip.SetItemByID then
		GameTooltip:SetItemByID(item.itemID)
	else
		local nm = ns.ItemDisplay(item.itemID)
		GameTooltip:SetText(nm or ("Item #" .. tostring(item.itemID)), 1, 1, 1)
	end
	if item.kind == "boss_drop" then
		GameTooltip:AddLine(" ")
		local pctTxt = ns.FormatDropPct and ns.FormatDropPct(item.dropPct) or nil
		local src = "Drops from: " .. (item.bossName or "")
		if item.isRare then src = src .. " [Rare]" end
		if pctTxt then src = src .. " (" .. pctTxt .. ")" end
		GameTooltip:AddLine(src, 1, .82, .2, true)
		GameTooltip:AddLine("Click: show boss on map  -  Shift-click: link item", .5, .8, 1)
	elseif item.questPin and D and D.title[item.questPin] then
		GameTooltip:AddLine(" ")
		local prefix = item.stepNum and ("Chain Step %d: "):format(item.stepNum) or "Reward from: "
		GameTooltip:AddLine(prefix .. D.title[item.questPin], .35, 1, .45, true)
		GameTooltip:AddLine("Click: show quest on map  -  Shift-click: link item", .5, .8, 1)
	else
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Shift-click: link item in chat", .5, .8, 1)
	end
	GameTooltip:Show()
	if IsModifiedClick and IsModifiedClick("COMPAREITEMS") and GameTooltip_ShowCompareItem then
		GameTooltip_ShowCompareItem(GameTooltip)
	end
end

local function ShowDungeonStatusTooltip(owner, item)
	local ds = item and item.dungStatus
	if not ds then return end
	local D = ns.DATA
	local stepTitle = (ds.stepPin and D and D.title and D.title[ds.stepPin])
		or (item.titlePin and D and D.title and D.title[item.titlePin])
		or (item.i and D and D.title and D.title[item.i]) or ""
	local stepTag = (ds.step and ds.total and ds.total > 1) and (" (Step %d/%d)"):format(ds.step, ds.total) or ""
	local canDetails = item.inLogQuestID and ns.QuestInLog and ns.QuestInLog(item.inLogQuestID)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if ds.kind == "ready" then
		GameTooltip:AddLine("Ready to Turn In" .. stepTag, 1, 0.82, 0.2)
		if stepTitle ~= "" then GameTooltip:AddLine(stepTitle, 1, 1, 1, true) end
		GameTooltip:AddLine("You have completed this dungeon quest's objectives and can turn it in.", 0.88, 0.92, 0.88, true)
	elseif ds.kind == "log" then
		GameTooltip:AddLine("In Your Quest Log" .. stepTag, 0.50, 0.83, 1)
		if stepTitle ~= "" then GameTooltip:AddLine(stepTitle, 1, 1, 1, true) end
		GameTooltip:AddLine("You are already on this dungeon quest.", 0.88, 0.92, 0.96, true)
	elseif ds.kind == "chain_ready" then
		GameTooltip:AddLine("On Chain - Ready" .. stepTag, 1, 0.82, 0.2)
		if stepTitle ~= "" then GameTooltip:AddLine("Current step: " .. stepTitle, 1, 1, 1, true) end
		GameTooltip:AddLine("This step of the quest chain is complete and ready to turn in.", 0.88, 0.92, 0.88, true)
	elseif ds.kind == "chain_log" then
		GameTooltip:AddLine("On Quest Chain" .. stepTag, 0.50, 0.83, 1)
		if stepTitle ~= "" then GameTooltip:AddLine("Current step: " .. stepTitle, 1, 1, 1, true) end
		GameTooltip:AddLine("You are currently on this step of the dungeon quest chain.", 0.88, 0.92, 0.96, true)
	elseif ds.kind == "chain_prog" then
		local progTag = (ds.doneCnt and ds.total) and (" (%d/%d Done)"):format(ds.doneCnt, ds.total) or ""
		GameTooltip:AddLine("Chain In Progress" .. progTag, 0.47, 0.88, 0.62)
		if stepTitle ~= "" then
			local nextTag = (ds.step and ds.total) and ("Next step (%d/%d): "):format(ds.step, ds.total) or "Next step: "
			GameTooltip:AddLine(nextTag .. stepTitle, 1, 1, 1, true)
		end
		GameTooltip:AddLine("You have completed earlier steps of this chain, but the next step is not in your Quest Log yet.", 0.86, 0.92, 0.88, true)
	end
	local hints = {}
	if item.hasChain then
		hints[#hints + 1] = item.expanded and "Click [-] to collapse chain" or "Click or click [+] to expand chain"
	end
	if canDetails then
		hints[#hints + 1] = "Right-click to read Quest Text"
	end
	if #hints > 0 then
		GameTooltip:AddLine(table.concat(hints, "  -  "), 0.5, 0.8, 1, true)
	end
	GameTooltip:Show()
end

local function ShowChainStepTooltip(owner, item)
	local D = ns.DATA
	local pin = item and item.i
	if not (D and pin) then return end
	local title = D.title[pin] or ""
	local stepTag = (item.n and item.total) and ("Step %d/%d: "):format(item.n, item.total) or ""
	local dungTag = item.isDungeonStep and " [Dungeon]" or ""
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(stepTag .. title .. dungTag, 1, 0.82, 0.2, true)
	if item.isDone then
		GameTooltip:AddLine("Completed", 0.55, 0.72, 0.58)
	elseif item.state == "ready" then
		GameTooltip:AddLine("Ready to Turn In", 1, 0.82, 0.2)
	elseif item.state == "log" then
		GameTooltip:AddLine("In Your Quest Log", 0.50, 0.83, 1)
	elseif item.state == "avail" then
		GameTooltip:AddLine(item.isCurrent and "Available (Next Step)" or "Available", 0.45, 0.92, 0.55)
	elseif item.state == "locked" then
		GameTooltip:AddLine("Locked (complete earlier steps first)", 0.72, 0.74, 0.78)
	end
	local qid = item.trackQuestID or item.inLogQuestID or (ns.LogQuestIDForPin and ns.LogQuestIDForPin(pin)) or nil
	local inLog = qid and ns.QuestInLog and ns.QuestInLog(qid)
	if inLog and C_QuestLog and C_QuestLog.GetQuestObjectives then
		local objs = C_QuestLog.GetQuestObjectives(qid)
		if type(objs) == "table" and #objs > 0 then
			for _, o in ipairs(objs) do
				local txt = o and o.text
				if type(txt) == "string" and not issecretvalue(txt) and txt ~= "" then
					if o.finished then
						GameTooltip:AddLine("  - " .. txt, 0.55, 0.82, 0.60, true)
					else
						GameTooltip:AddLine("  - " .. txt, 1, 1, 1, true)
					end
				end
			end
		end
	end
	if item.starterName and item.starterName ~= "" then
		local sLine = "Starter: " .. item.starterName
		if item.starterZone and item.starterZone ~= "" and item.starterZone ~= item.starterName then
			sLine = sLine .. " (" .. item.starterZone .. ")"
		end
		GameTooltip:AddLine(sLine, 0.86, 0.88, 0.92, true)
	elseif item.starterZone and item.starterZone ~= "" then
		GameTooltip:AddLine("Zone: " .. item.starterZone, 0.86, 0.88, 0.92, true)
	end
	local endp = D.endp and D.endp[pin]
	if endp and endp ~= 0 and D.title[endp] then
		local eLine = "Turn in: " .. D.title[endp]
		local ez = ns.ZoneName and ns.ZoneName(endp)
		if ez and ez ~= "" and ez ~= D.title[endp] then
			eLine = eLine .. " (" .. ez .. ")"
		end
		GameTooltip:AddLine(eLine, 0.95, 0.86, 0.62, true)
	end
	local onTracker = (not ui.found) and (ns.IsTrackerTab and ns.IsTrackerTab())
	if inLog and onTracker then
		GameTooltip:AddLine("Click: read Quest Text & show on map  -  Shift-click: waypoint", 0.5, 0.8, 1, true)
	elseif inLog then
		GameTooltip:AddLine("Click: show on map  -  Right-click: read Quest Text  -  Shift-click: waypoint", 0.5, 0.8, 1, true)
	else
		GameTooltip:AddLine("Click: show starter on map  -  Shift-click: drop waypoint", 0.5, 0.8, 1, true)
	end
	GameTooltip:Show()
end

local function LockIfRefTab(targetPin)
	if ui.found or not ns.db then return false end
	local tab = ns.db.panelTab
	if tab == "zone" or tab == "dungeon" then
		if ns.LockRefContext then ns.LockRefContext(tab, ui.zoneMap, targetPin) end
		return true
	end
	return false
end

local function OpenBossOnMap(row, item, bossName)
	Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	if item.inView and ns.IsDungeonViewShown and ns.IsDungeonViewShown() then
		if ns.FocusDungeonBoss then ns.FocusDungeonBoss(bossName) end
		Render()
		return
	end
	local hasPin = item.dungeonPin and item.dungeonPin ~= 0
	local fromRef = hasPin and LockIfRefTab(item.dungeonPin) or false
	ns.BeforeOpenDungeonMap(hasPin and item.dungeonPin or nil, item.dungeonName)
	local opened = false
	if ns.OpenDungeonBoss then
		opened = ns.OpenDungeonBoss(item.instID, item.dungeonName, bossName)
	end
	if not opened and item.isCurrentInstance and ns.OpenCurrentInstanceMap then
		opened = ns.OpenCurrentInstanceMap()
		if opened and ns.IsDungeonViewShown and ns.IsDungeonViewShown() and ns.FocusDungeonBoss then
			ns.FocusDungeonBoss(bossName)
		end
	end
	if not opened and ns.OpenInstancePin then
		opened = ns.OpenInstancePin(hasPin and item.dungeonPin or nil, row, item.dungeonName, true)
		if opened and ns.IsDungeonViewShown and ns.IsDungeonViewShown() and ns.FocusDungeonBoss then
			ns.FocusDungeonBoss(bossName)
		end
	end
	if not (opened and ns.IsDungeonViewShown and ns.IsDungeonViewShown()) then
		ns.CancelOpenDungeonMap()
		if not opened and hasPin then ns.ShowPinMap(item.dungeonPin, true, fromRef) end
	else
		Render()
	end
end

local function OnRowClick(row, button)
	if button == "Button4" then
		ns.GoBack()
		return
	end
	local D, db = ns.DATA, ns.db
	local item = row.item
	if not (D and db and item) or item.kind == "note" or item.kind == "qcols" or item.kind == "icols" or item.kind == "bcols" then return end

	if item.kind == "head" then
		if item.action == "toggle_all_layers" then
			local nextOn = not (item.checked == true)
			if ns.SetAllOptionalLayers then ns.SetAllOptionalLayers(nextOn) end
			Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
			ns.Refresh()
		end
		return
	elseif item.kind == "lgroup" then
		local turnOff = item.allOn == true
		for _, ci in ipairs(D.groups[item.gi].cats) do
			local cat = D.cats[ci]
			if ns.IsCategoryToggleableInLayers(cat) then
				db.layerOn[cat.id] = (not turnOff) or nil
			end
		end
		if D.groups[item.gi].id == 2 and ns.HasTransportData and ns.HasTransportData() then
			db.layerOn[ns.PORTS_LAYER_ID] = (not turnOff) or nil
			if ns.SyncOpenMapTransports then ns.SyncOpenMapTransports() end
		end
		Sound(turnOff and "IG_MAINMENU_OPTION_CHECKBOX_OFF" or "IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.Refresh()
	elseif item.kind == "cat" then
		local id = D.cats[item.ci].id
		local nextOn = not ns.IsLayerCatOn(id)
		db.layerOn[id] = nextOn or nil
		Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		ns.Refresh()
	elseif item.kind == "ports_layer" then
		local nextOn = not ns.IsLayerCatOn(ns.PORTS_LAYER_ID)
		db.layerOn[ns.PORTS_LAYER_ID] = nextOn or nil
		if ns.SyncOpenMapTransports then ns.SyncOpenMapTransports() end
		Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		ns.Refresh()
	elseif item.kind == "setting_check" then
		ApplySettingToggle(item.skey)
		return
	elseif item.kind == "zsec" or item.kind == "zsub" then
		if item.kind == "zsub" and button ~= "LeftButton" then return end
		if item.ditemFold and ns.ToggleDungeonItemsSection then
			ns.ToggleDungeonItemsSection(item.ditemFold, item.ditemSlot, item.ditemSub, item.closed, item.ditemSearching)
		else
			db.zoneFold[item.key] = not item.closed
		end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.OnLayerChanged()
		return
	elseif item.kind == "reward" then
		if IsModifiedClick and IsModifiedClick("CHATLINK") then
			local _, _, _, _, link = ns.ItemDisplay(item.itemID)
			local insertLink = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
			if link and insertLink and insertLink(link) then return end
		end
		if item.questPin then
			Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			local target = ns.ActivePinTarget(item.questPin)
			local fromRef = LockIfRefTab(target)
			if ns.CloseDungeonView then ns.CloseDungeonView(true) end
			ns.SetFocusedPin(item.questPin, true)
			if ns.SyncQuestDetailsPane then ns.SyncQuestDetailsPane(item.questPin) end
			ns.ShowPinMap(target, true, fromRef)
		end
	elseif item.kind == "boss" then
		OpenBossOnMap(row, item, item.title)
		return
	elseif item.kind == "boss_drop" then
		if IsModifiedClick and IsModifiedClick("CHATLINK") then
			local _, _, _, _, link = ns.ItemDisplay(item.itemID)
			local insertLink = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
			if link and insertLink and insertLink(link) then return end
		end
		OpenBossOnMap(row, item, item.bossName)
		return
	elseif item.kind == "gmat" or item.kind == "gmat_compact" or item.kind == "gzones" or item.kind == "gzone_item" then
		if ns.ClickGatherDropRow then ns.ClickGatherDropRow(item) end
		return
	elseif item.kind == "ditem" then
		if ns.ClickDungeonItemRow then ns.ClickDungeonItemRow(item) end
		return
	elseif item.kind == "dung_open" then
		local hasPin = item.i and item.i ~= 0
		if hasPin and (IsShiftKeyDown() or IsControlKeyDown()) then
			Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ns.SetWaypoint(item.i)
			return
		end
		if item.inView then
			if ns.ToggleActiveDungeonMap then
				ns.ToggleActiveDungeonMap()
			elseif ns.CloseDungeonView then
				ns.CloseDungeonView()
			end
			return
		end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		local fromRef = hasPin and LockIfRefTab(item.i) or false
		if not item.hasMap then
			if hasPin then ns.ShowPinMap(item.i, true, fromRef) end
		elseif item.isCurrentInstance and ns.OpenCurrentInstanceMap then
			ns.BeforeOpenDungeonMap(hasPin and item.i or nil, item.title)
			if not ns.OpenCurrentInstanceMap(true) then
				if not (ns.OpenDungeonView and ns.OpenDungeonView(item.instID, item.title, true)) then
					ns.CancelOpenDungeonMap()
					if hasPin then ns.ShowPinMap(item.i, true, fromRef) end
				end
			end
		else
			ns.BeforeOpenDungeonMap(hasPin and item.i or nil, item.title)
			local opened = ns.OpenDungeonView and ns.OpenDungeonView(item.instID, item.title, true)
			if not opened then
				ns.CancelOpenDungeonMap()
				if hasPin then ns.ShowPinMap(item.i, true, fromRef) end
			end
		end
	elseif item.kind == "logquest" then
		if IsModifiedClick and IsModifiedClick("CHATLINK") and ns.LinkQuestInChat and ns.LinkQuestInChat(item.questID) then
			return
		end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		if ns.OpenQuestDetails then
			ns.OpenQuestDetails(item.questID)
		end
		return
	elseif item.kind == "cstep" then
		local qid = item.trackQuestID or item.inLogQuestID or (ns.LogQuestIDForPin and ns.LogQuestIDForPin(item.i))
		if qid and IsModifiedClick and IsModifiedClick("CHATLINK") and ns.LinkQuestInChat and ns.LinkQuestInChat(qid) then
			return
		end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		local target = (item.isCurrent or item.state == "log" or item.state == "ready") and ns.ActivePinTarget(item.i) or item.i
		if IsShiftKeyDown() or IsControlKeyDown() then
			ns.SetWaypoint(target)
		elseif button == "RightButton" and qid and ns.QuestInLog(qid) and ns.OpenQuestDetails then
			ns.OpenQuestDetails(qid, item.i)
		else
			local fromRef = LockIfRefTab(target)
			if ns.CloseDungeonView then ns.CloseDungeonView(true) end
			ns.SetFocusedPin(item.i, true)
			ns.ShowPinMap(target, true, fromRef)
			if not ui.found and db.panelTab == "tracker" and qid and ns.QuestInLog(qid) and ns.OpenQuestDetails then
				ns.OpenQuestDetails(qid, item.i)
			end
		end
	else
		local focusTarget = item.activePin or item.i
		local qid = item.trackQuestID or item.inLogQuestID or (focusTarget and ns.LogQuestIDForPin and ns.LogQuestIDForPin(focusTarget))
		if qid and IsModifiedClick and IsModifiedClick("CHATLINK") and ns.LinkQuestInChat and ns.LinkQuestInChat(qid) then
			return
		end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		local icon = D.cats[D.cat[item.i]].icon
		if IsShiftKeyDown() or IsControlKeyDown() then
			ns.SetWaypoint(ns.ActivePinTarget(focusTarget))
		elseif button == "RightButton" and qid and ns.QuestInLog(qid) and ns.OpenQuestDetails then
			ns.OpenQuestDetails(qid, focusTarget)
		elseif icon == "instance" and ns.OpenInstancePin then
			local fromRef = LockIfRefTab(item.i)
			ns.BeforeOpenDungeonMap(item.i, D.title[item.i])
			if not ns.OpenInstancePin(item.i, row, nil, true) then
				ns.CancelOpenDungeonMap()
				ns.ShowPinMap(item.i, true, fromRef)
			end
		elseif not ui.found and db.panelTab == "tracker" and qid and ns.QuestInLog(qid) and ns.OpenQuestDetails then
			local mapTarget = ns.ActivePinTarget(focusTarget)
			if ns.CloseDungeonView then ns.CloseDungeonView(true) end
			ns.SetFocusedPin(focusTarget, true)
			ns.ShowPinMap(mapTarget, true, false)
			ns.OpenQuestDetails(qid, focusTarget)
		elseif item.hasChain then
			local mapTarget = ns.ActivePinTarget(focusTarget)
			local wasSelected = ns.FocusedPin() == focusTarget
			local nowExpanded = (item.expanded and not wasSelected) and true or ns.ToggleChainExpanded(item.i, item.expanded)
			local fromRef = nowExpanded and LockIfRefTab(mapTarget) or false
			if nowExpanded and ns.CloseDungeonView then ns.CloseDungeonView(true) end
			ns.SetFocusedPin(focusTarget, true)
			if nowExpanded then
				ns.ShowPinMap(mapTarget, true, fromRef)
			end
			ns.OnLayerChanged()
		else
			local mapTarget = ns.ActivePinTarget(focusTarget)
			local fromRef = LockIfRefTab(mapTarget)
			if ns.CloseDungeonView then ns.CloseDungeonView(true) end
			ns.SetFocusedPin(focusTarget, true)
			ns.ShowPinMap(mapTarget, true, fromRef)
		end
	end
	ns.RefreshIfMapHidden()
end

MakeRow = function(r)
	local row = CreateFrame("Button", nil, ui.list)
	row:SetHeight(ROW_H)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp", "Button4Up")
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAtlas("questlog-quest-glow-yellow")
	hl:SetAllPoints()
	hl:SetAlpha(.42)
	hl:SetBlendMode("ADD")
	row.hl = hl

	row.rewardBg = row:CreateTexture(nil, "BACKGROUND", nil, 0)
	row.rewardBg:Hide()

	row.bossTopLine = row:CreateTexture(nil, "ARTWORK")
	row.bossTopLine:SetHeight(1)
	row.bossTopLine:SetPoint("TOPLEFT", 4, -3)
	row.bossTopLine:SetPoint("TOPRIGHT", -2, -3)
	row.bossTopLine:Hide()

	row.bossDropRail = row:CreateTexture(nil, "ARTWORK")
	row.bossDropRail:SetWidth(1)
	row.bossDropRail:SetPoint("TOPLEFT", BOSS_TBL_LEFT, 0)
	row.bossDropRail:SetPoint("BOTTOMLEFT", BOSS_TBL_LEFT, 0)
	row.bossDropRail:Hide()

	row.selBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.selBg:SetAllPoints()
	row.selBg:SetColorTexture(1, 0.84, 0.25, 0.14)
	row.selBg:Hide()

	row.selBar = row:CreateTexture(nil, "OVERLAY")
	row.selBar:SetWidth(3)
	row.selBar:SetPoint("TOPLEFT", 0, -2)
	row.selBar:SetPoint("BOTTOMLEFT", 0, 2)
	row.selBar:SetColorTexture(1, 0.84, 0.25, 0.95)
	row.selBar:Hide()

	row.header = CreateFrame("Button", nil, row, "ListHeaderVisualTemplate")
	row.header:SetAllPoints()
	row.header:SetFrameLevel(row:GetFrameLevel() + 1)
	row.header:RegisterForClicks("LeftButtonUp", "Button4Up")
	row.header.CollapseButton:Hide()
	row.header:SetNormalFontObject("GameFontHighlight")
	row.header:SetHighlightFontObject("GameFontHighlight")
	row.header.icon = row.header:CreateTexture(nil, "OVERLAY")
	row.header.icon:SetPoint("LEFT", HEAD_PAD, 0)
	row.header.icon:Hide()
	row.header.right = row.header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.header.right:SetPoint("RIGHT", -HEAD_PAD, 0)
	row.header.tick = Tick(row.header)
	row.header.tick.box:SetPoint("RIGHT", -HEAD_PAD, 0)
	row.header.tick:SetShown(false)
	local hText = row.header.ButtonText or (row.header.GetTitleRegion and row.header:GetTitleRegion()) or row.header:GetFontString()
	row.header.hText = hText
	if hText then
		hText:SetFontObject("GameFontHighlight")
		hText:SetJustifyH("LEFT")
		hText:SetWordWrap(false)
		if hText.SetNonSpaceWrap then hText:SetNonSpaceWrap(false) end
		if hText.SetMaxLines then hText:SetMaxLines(1) end
		hText:ClearAllPoints()
		hText:SetPoint("LEFT", HEAD_PAD, 0)
		hText:SetPoint("RIGHT", row.header.right, "LEFT", -8, 0)
	end
	row.header:SetScript("OnClick", function(_, button) OnRowClick(row, button) end)
	row.header:SetScript("OnEnter", function(self)
		local item = row.item
		if item and item.action == "toggle_all_layers" then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine("Toggle All Optional Layers", 1, .82, .2)
			GameTooltip:AddLine("Click to toggle all optional POI map icon layers on or off at once.", .9, .9, .9, true)
			GameTooltip:Show()
			return
		end
		if item and item.kind == "zsec" then return end
		local trunc = hText and hText.IsTruncated and hText:IsTruncated()
		if trunc and not issecretvalue(trunc) then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(hText:GetText() or "", 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	row.header:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)

	row.tick = Tick(row)
	row.tick.box:SetPoint("LEFT", 4, 0)
	row.bossRing = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.bossRing:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	row.bossRing:Hide()
	row.bossIconBg = row:CreateTexture(nil, "BACKGROUND", nil, 2)
	row.bossIconBg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	row.bossIconBg:Hide()
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(15, 15)
	row.num = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	row.num:SetJustifyH("LEFT")
	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.label:SetJustifyH("LEFT")
	row.label:SetWordWrap(false)
	row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.sub:SetJustifyH("LEFT")
	row.sub:SetWordWrap(false)
	row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.count:SetJustifyH("RIGHT")
	row.colType = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.colType:SetWidth(COL_DROP_TYPE_W)
	row.colType:SetJustifyH("LEFT")
	row.colType:SetWordWrap(false)
	row.colType:Hide()
	row.colLvl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.colLvl:SetWidth(COL_LVL_W)
	row.colLvl:SetJustifyH("RIGHT")
	row.colLvl:SetWordWrap(false)
	row.colLvl:Hide()
	row.colXP = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.colXP:SetWidth(COL_XP_W)
	row.colXP:SetJustifyH("RIGHT")
	row.colXP:SetWordWrap(false)
	row.colXP:Hide()

	-- Dedicated 3-sliced brass pill chain expand/collapse button (uniform beveled pill.tga + gold plus/minus.tga)
	local cBtn = CreateFrame("Button", nil, row)
	cBtn:SetSize(CHAIN_BTN_W, 21)
	cBtn:SetFrameLevel(row:GetFrameLevel() + 2)
	cBtn:RegisterForClicks("LeftButtonUp", "Button4Up")
	cBtn.frame = ns.AddBrassPillSlices(cBtn, "BACKGROUND", 11)
	ns.AddBrassPillSlices(cBtn, "HIGHLIGHT", 11, "ADD", 0.35)
	cBtn.icon = cBtn:CreateTexture(nil, "ARTWORK")
	cBtn.icon:SetSize(13, 13)
	cBtn.icon:SetPoint("LEFT", 5, 0)
	cBtn.lbl = cBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cBtn.lbl:SetPoint("LEFT", cBtn.icon, "RIGHT", 2, 0)
	cBtn.lbl:SetPoint("RIGHT", -4, 0)
	cBtn.lbl:SetJustifyH("CENTER")
	cBtn.lbl:SetWordWrap(false)
	cBtn:SetScript("OnClick", function(_, button)
		if button == "Button4" then ns.GoBack(); return end
		local item = row.item
		if not item then return end
		if item.kind == "boss" and item.lootKey and ns.ToggleBossLootExpanded then
			Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			ns.ToggleBossLootExpanded(item.lootKey, item.lootExpanded)
			ns.OnLayerChanged()
			return
		end
		if not (item.hasChain and item.i) then return end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ns.ToggleChainExpanded(item.i, item.expanded)
		ns.OnLayerChanged()
	end)
	cBtn:SetScript("OnEnter", function(self)
		local item = row.item
		if item and item.kind == "boss" and item.dropCount and item.dropCount > 0 then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(item.lootExpanded and "Hide Boss Drops" or "Show Boss Drops", 1, 0.82, 0.2)
			GameTooltip:AddLine(("%d listed %s for %s"):format(item.dropCount, item.dropCount == 1 and "drop" or "drops", item.title or "boss"), 0.9, 0.9, 0.9, true)
			GameTooltip:Show()
		elseif item and item.hasChain then
			local steps = item.chainSteps or 2
			local doneCnt = item.chainDone or 0
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(item.expanded and "Collapse Quest Chain" or "Expand Quest Chain", 1, 0.82, 0.2)
			if doneCnt > 0 then
				GameTooltip:AddLine(("%d steps (%d completed)"):format(steps, doneCnt), 0.9, 0.9, 0.9, true)
			else
				GameTooltip:AddLine(("%d steps in this chain"):format(steps), 0.9, 0.9, 0.9, true)
			end
			GameTooltip:AddLine("Click to show or hide every step in this chain.", 0.5, 0.8, 1, true)
			GameTooltip:Show()
		end
	end)
	cBtn:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	cBtn:SetScript("OnHide", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	cBtn:Hide()
	row.chainBtn = cBtn

	local gBadge = ns.CreateGroupCountPill(row, 21, 10, "GameFontHighlightSmall", "ANCHOR_RIGHT", true)
	gBadge:SetFrameLevel(row:GetFrameLevel() + 2)
	gBadge:SetScript("OnClick", function(_, button) OnRowClick(row, button) end)
	row.groupBadge = gBadge

	-- Compact beveled brass status marker pill on Dungeon quest headers (`Ready`, `In Log`, `On Chain`, `In Chain`)
	local stBadge = CreateFrame("Button", nil, row)
	stBadge:SetSize(48, 20)
	stBadge:SetFrameLevel(row:GetFrameLevel() + 2)
	stBadge:RegisterForClicks("LeftButtonUp", "RightButtonUp", "Button4Up")
	stBadge.frame = ns.AddBrassPillSlices(stBadge, "BACKGROUND", 10)
	stBadge.hl = ns.AddBrassPillSlices(stBadge, "HIGHLIGHT", 10, "ADD", 0.32)
	stBadge.lbl = stBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	stBadge.lbl:SetPoint("CENTER", 0, 0)
	stBadge.lbl:SetJustifyH("CENTER")
	stBadge.lbl:SetJustifyV("MIDDLE")
	stBadge.lbl:SetWordWrap(false)
	stBadge:SetScript("OnClick", function(_, button) OnRowClick(row, button) end)
	stBadge:SetScript("OnEnter", function(self)
		ShowDungeonStatusTooltip(self, row.item)
	end)
	stBadge:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	stBadge:SetScript("OnHide", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	stBadge:Hide()
	row.statusBadge = stBadge

	-- Clickable Quest Log track checkbox on Tracker rows (toggles Objective Tracker watch in place)
	local tBtn = CreateFrame("Button", nil, row)
	tBtn:SetSize(18, 18)
	tBtn:SetFrameLevel(row:GetFrameLevel() + 2)
	tBtn:RegisterForClicks("LeftButtonUp", "Button4Up")
	local tHl = tBtn:CreateTexture(nil, "HIGHLIGHT")
	tHl:SetAllPoints()
	tHl:SetColorTexture(1, 0.85, 0.35, 0.20)
	tBtn.tick = Tick(tBtn)
	tBtn.tick.box:SetPoint("CENTER", 0, 0)
	tBtn:SetScript("OnClick", function(self, button)
		if button == "Button4" then ns.GoBack(); return end
		if self.questID and ns.ToggleQuestTrack then
			ns.ToggleQuestTrack(self.questID)
			if ns.UpdateFocus then ns.UpdateFocus(false) end
			if ns.Refresh then ns.Refresh() elseif ns.OnLayerChanged then ns.OnLayerChanged() end
		end
	end)
	tBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Track Quest", 1, 0.82, 0.2)
		GameTooltip:AddLine("Check to track this quest on the Objective Tracker (also pins it when tracking zone quests).", 0.9, 0.9, 0.9, true)
		GameTooltip:Show()
	end)
	tBtn:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	tBtn:Hide()
	row.trackBtn = tBtn

	-- Dedicated clickable Starter column link button (navigates straight to the starter pickup without toggling chains)
	local sBtn = CreateFrame("Button", nil, row)
	sBtn:SetSize(COL_STARTER_W, 20)
	sBtn:SetFrameLevel(row:GetFrameLevel() + 2)
	sBtn:RegisterForClicks("LeftButtonUp", "Button4Up")
	local sHl = sBtn:CreateTexture(nil, "HIGHLIGHT")
	sHl:SetAllPoints()
	sHl:SetColorTexture(0.45, 0.82, 1.0, 0.16)
	sBtn.lbl = sBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sBtn.lbl:SetAllPoints()
	sBtn.lbl:SetJustifyH("LEFT")
	sBtn.lbl:SetWordWrap(false)
	sBtn:SetScript("OnClick", function(_, button)
		if button == "Button4" then ns.GoBack(); return end
		local item = row.item
		if not item then return end
		if item.kind == "logquest" then
			OnRowClick(row, button)
			return
		end
		local targetPin = item.starterNavPin or item.i
		if not targetPin then return end
		Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		if IsShiftKeyDown() or IsControlKeyDown() then
			ns.SetWaypoint(targetPin)
			return
		end
		local fromRef = LockIfRefTab(targetPin)
		if ns.CloseDungeonView then ns.CloseDungeonView() end
		ns.SetFocusedPin(targetPin, true)
		ns.ShowPinMap(targetPin, true, fromRef)
		ns.RefreshIfMapHidden()
	end)
	sBtn:SetScript("OnEnter", function(self)
		local item = row.item
		if not item then return end
		local name = item.kind == "logquest" and item.zone or item.starterName
		local zone = item.kind == "logquest" and nil or item.starterZone
		if not (name and name ~= "") then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(name, 1, 0.82, 0.2, true)
		if zone and zone ~= "" and zone ~= name then
			GameTooltip:AddLine("Zone: " .. zone, 0.88, 0.90, 0.94, true)
		end
		if item.kind ~= "logquest" then
			GameTooltip:AddLine("Click: show starter on map  -  Shift-click: drop waypoint", 0.5, 0.8, 1)
		end
		GameTooltip:Show()
	end)
	sBtn:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	sBtn:SetScript("OnHide", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	sBtn:Hide()
	row.starterBtn = sBtn

	-- Structured sortable 4-column header bar (`Quest | Starter | Lvl | XP`)
	local qc = CreateFrame("Frame", nil, row)
	qc:SetAllPoints()
	qc:SetFrameLevel(row:GetFrameLevel() + 2)
	local qcBg = qc:CreateTexture(nil, "BACKGROUND")
	qcBg:SetAllPoints()
	qcBg:SetColorTexture(0.05, 0.06, 0.08, 0.72)
	local qcLine = qc:CreateTexture(nil, "ARTWORK")
	qcLine:SetHeight(1)
	qcLine:SetPoint("BOTTOMLEFT", 0, 0)
	qcLine:SetPoint("BOTTOMRIGHT", 0, 0)
	qcLine:SetColorTexture(1, 1, 1, 0.14)
	local function MakeColBtn(mode, justify, width)
		local b = CreateFrame("Button", nil, qc)
		b:SetHeight(20)
		if width then b:SetWidth(width) end
		b:RegisterForClicks("LeftButtonUp", "Button4Up")
		local bhl = b:CreateTexture(nil, "HIGHLIGHT")
		bhl:SetAllPoints()
		bhl:SetColorTexture(1, 0.85, 0.35, 0.14)
		b.lbl = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.lbl:SetAllPoints()
		b.lbl:SetJustifyH(justify)
		b.lbl:SetWordWrap(false)
		b:SetScript("OnClick", function(_, button)
			if button == "Button4" then ns.GoBack(); return end
			local curItem = row.item
			if curItem and curItem.kind == "icols" then
				if ns.ToggleDungeonItemsSort then
					local imode = (mode == "xp" and "drop") or (mode == "starter" and "source") or mode
					ns.ToggleDungeonItemsSort(imode)
				end
				return
			end
			if ns.ToggleQuestSort then ns.ToggleQuestSort(mode) end
		end)
		return b
	end
	qc.xpBtn = MakeColBtn("xp", "RIGHT", COL_XP_W)
	qc.xpBtn:SetPoint("RIGHT", qc, "RIGHT", -ROW_PAD, 0)
	qc.lvlBtn = MakeColBtn("lvl", "RIGHT", COL_LVL_W)
	qc.lvlBtn:SetPoint("RIGHT", qc.xpBtn, "LEFT", -COL_GAP, 0)
	qc.starterBtn = MakeColBtn("starter", "LEFT", COL_STARTER_W)
	qc.starterBtn:SetPoint("RIGHT", qc.lvlBtn, "LEFT", -COL_STR_GAP, 0)
	qc.nameBtn = MakeColBtn("name", "LEFT", nil)
	qc.nameBtn:SetPoint("LEFT", qc, "LEFT", 26, 0)
	qc.nameBtn:SetPoint("RIGHT", qc.starterBtn, "LEFT", -COL_STR_GAP, 0)
	qc:Hide()
	row.qcols = qc

	-- Structured 4-column boss drop table header bar (`Item | Type | Lvl | Drop`)
	local bc = CreateFrame("Frame", nil, row)
	bc:SetAllPoints()
	bc:SetFrameLevel(row:GetFrameLevel() + 2)
	local bcBg = bc:CreateTexture(nil, "BACKGROUND")
	bcBg:SetPoint("TOPLEFT", BOSS_TBL_LEFT, 0)
	bcBg:SetPoint("BOTTOMRIGHT", -2, 0)
	bcBg:SetColorTexture(0.05, 0.06, 0.08, 0.78)
	bc.line = bc:CreateTexture(nil, "ARTWORK")
	bc.line:SetHeight(1)
	bc.line:SetPoint("BOTTOMLEFT", BOSS_TBL_LEFT, 0)
	bc.line:SetPoint("BOTTOMRIGHT", -2, 0)
	bc.line:SetColorTexture(0.76, 0.58, 0.24, 0.28)
	bc.rail = bc:CreateTexture(nil, "ARTWORK")
	bc.rail:SetWidth(1)
	bc.rail:SetPoint("TOPLEFT", BOSS_TBL_LEFT, 0)
	bc.rail:SetPoint("BOTTOMLEFT", BOSS_TBL_LEFT, 0)
	bc.rail:SetColorTexture(0.76, 0.58, 0.24, 0.34)
	local function MakeDropColHdr(text, justify, width)
		local fs = bc:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		if width then fs:SetWidth(width) end
		fs:SetJustifyH(justify)
		fs:SetWordWrap(false)
		fs:SetTextColor(0.68, 0.70, 0.75)
		fs:SetText(text)
		return fs
	end
	bc.dropLbl = MakeDropColHdr("Drop", "RIGHT", COL_DROP_PCT_W)
	bc.dropLbl:SetPoint("RIGHT", bc, "RIGHT", -ROW_PAD, 0)
	bc.lvlLbl = MakeDropColHdr("Lvl", "RIGHT", COL_LVL_W)
	bc.lvlLbl:SetPoint("RIGHT", bc.dropLbl, "LEFT", -COL_GAP, 0)
	bc.typeLbl = MakeDropColHdr("Type", "LEFT", COL_DROP_TYPE_W)
	bc.typeLbl:SetPoint("RIGHT", bc.lvlLbl, "LEFT", -COL_STR_GAP, 0)
	bc.itemLbl = MakeDropColHdr("Item", "LEFT", nil)
	bc.itemLbl:SetPoint("LEFT", bc, "LEFT", BOSS_TBL_LEFT + 6, 0)
	bc.itemLbl:SetPoint("RIGHT", bc.typeLbl, "LEFT", -COL_STR_GAP, 0)
	bc:Hide()
	row.bcols = bc

	row:SetScript("OnClick", OnRowClick)
	row:SetScript("OnEnter", function(self)
		local D = ns.DATA
		local item = self.item
		if not (D and item) then return end
		if item.kind == "zsub" then
			local trunc = self.label and self.label.IsTruncated and self.label:IsTruncated()
			if not issecretvalue(trunc) and trunc and item.title then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(item.title, 1, .82, .2, true)
				GameTooltip:Show()
			end
		elseif item.kind == "cstep" then
			ShowChainStepTooltip(self, item)
		elseif item.kind == "quest" and item.dungStatus then
			ShowDungeonStatusTooltip(self, item)
		elseif item.kind == "quest" and item.inDungeonTab and item.hasChain then
			local steps = item.chainSteps or 2
			local title = D.title[item.titlePin or item.i] or ""
			local startTitle = item.i and D.title[item.i] or nil
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(("%s  (%d-Step Chain)"):format(title, steps), 1, 0.82, 0.2, true)
			if startTitle and startTitle ~= "" and startTitle ~= title then
				local zTxt = (item.starterZone and item.starterZone ~= "") and (" (" .. item.starterZone .. ")") or ""
				GameTooltip:AddLine("Starts with: " .. startTitle .. zTxt, 0.90, 0.92, 0.95, true)
			elseif item.starterName and item.starterName ~= "" then
				local zTxt = (item.starterZone and item.starterZone ~= "" and item.starterZone ~= item.starterName) and (" (" .. item.starterZone .. ")") or ""
				GameTooltip:AddLine("Starter: " .. item.starterName .. zTxt, 0.90, 0.92, 0.95, true)
			end
			GameTooltip:AddLine(item.expanded and "Click [-] to collapse chain" or "Click or click [+] to inspect chain steps", 0.5, 0.8, 1, true)
			GameTooltip:Show()
		elseif item.kind == "reward" then
			ShowRewardItemTooltip(self, item)
		elseif item.kind == "gmat" or item.kind == "gmat_compact" or item.kind == "gzones" or item.kind == "gzone_item" then
			if ns.ShowGatherDropTooltip then ns.ShowGatherDropTooltip(self, item) end
		elseif item.kind == "ditem" then
			if ns.ShowDungeonItemTooltip then ns.ShowDungeonItemTooltip(self, item) end
		elseif item.kind == "boss_drop" then
			if item.inView and ns.HighlightDungeonBoss then
				hoverBossRow, hoverBossName = self, item.bossName
				ns.HighlightDungeonBoss(item.bossName)
			end
			ShowRewardItemTooltip(self, item)
		elseif item.kind == "boss" then
			if item.inView and ns.HighlightDungeonBoss then
				hoverBossRow, hoverBossName = self, item.title
				ns.HighlightDungeonBoss(item.title)
			end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if item.isRare then
				GameTooltip:AddLine((item.title or "") .. "  [Rare]", 0.48, 0.88, 1)
				if item.spotCount and item.spotCount > 1 then
					GameTooltip:AddLine(("Possible spawn locations: %d (rare - not guaranteed every run)"):format(item.spotCount), 0.72, 0.90, 1, true)
				else
					GameTooltip:AddLine("Rare spawn (not guaranteed every run)", 0.72, 0.90, 1, true)
				end
			else
				GameTooltip:AddLine(("%d. %s"):format(item.bossNum or item.num or 1, item.title or ""), 1, .82, .2)
				if item.spotCount and item.spotCount > 1 then
					GameTooltip:AddLine(("Locations on map: %d"):format(item.spotCount), .55, .85, 1)
				end
			end
			if item.bossNote and item.bossNote ~= "" then
				GameTooltip:AddLine(item.bossNote, .88, .86, .80, true)
			end
			if item.dropCount and item.dropCount > 0 then
				GameTooltip:AddLine(("Drop table: %d %s (click +/- pill to %s)"):format(item.dropCount, item.dropCount == 1 and "item" or "items", item.lootExpanded and "collapse" or "expand"), .75, .92, .65)
			end
			if item.floorNum then
				if item.numFloors and item.numFloors > 1 then
					GameTooltip:AddLine(("Floor %d - Click: show on dungeon map"):format(item.floorNum), .5, .85, 1)
				else
					GameTooltip:AddLine("Click: highlight on dungeon map", .5, .85, 1)
				end
			else
				GameTooltip:AddLine(item.inView and "Click: highlight on dungeon map" or "Click: open dungeon map", .5, .85, 1)
			end
			GameTooltip:Show()
		elseif item.tip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(item.tipTitle or StripCodes(item.label or ""), 1, .82, .2)
			GameTooltip:AddLine(item.tip, .9, .9, .9, true)
			GameTooltip:Show()
		elseif item.kind == "cat" and D.cats[item.ci].info ~= "" then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(D.cats[item.ci].title, 1, 1, 1)
			GameTooltip:AddLine(D.cats[item.ci].info, .9, .9, .9, true)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function(self)
		if hoverBossRow == self then
			hoverBossRow, hoverBossName = nil, nil
			if ns.HighlightDungeonBoss then ns.HighlightDungeonBoss(nil) end
		end
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	ui.rows[r] = row
	return row
end

function ns.LayoutPanelRows()
	Render()
end
