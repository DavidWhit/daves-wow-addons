-- daves_stancebars / ConfigCards.lua
-- Reusable UI primitives, interactive 12-slot action strips, and pooled stance cards
-- used by ConfigUI.lua. Pure 7-bit ASCII strings and UTF-8 safe label truncation.

local _, ns = ...

local CARD_W = 638
local CARD_H = 116
local SLOT_SIZE = 40
local SLOT_GAP = 10
local PAGE_SLOT_COUNT = 12

ns.CARD_LAYOUT = {
	CARD_W = CARD_W,
	CARD_H = CARD_H,
	CARD_GAP = 8,
}

---------------------------------------------------------------------------
-- Shared UI Primitives
---------------------------------------------------------------------------
function ns.CreateBorderedBox(parent, r, g, b, a)
	local f = CreateFrame("Frame", nil, parent)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(r or 0.08, g or 0.08, b or 0.10, a or 0.80)
	f.bg = bg

	local br, bgc, bb, ba = 0.45, 0.36, 0.18, 0.70
	local top = f:CreateTexture(nil, "BORDER")
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	top:SetHeight(1)
	top:SetColorTexture(br, bgc, bb, ba)

	local bot = f:CreateTexture(nil, "BORDER")
	bot:SetPoint("BOTTOMLEFT")
	bot:SetPoint("BOTTOMRIGHT")
	bot:SetHeight(1)
	bot:SetColorTexture(br, bgc, bb, ba)

	local left = f:CreateTexture(nil, "BORDER")
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMLEFT")
	left:SetWidth(1)
	left:SetColorTexture(br, bgc, bb, ba)

	local right = f:CreateTexture(nil, "BORDER")
	right:SetPoint("TOPRIGHT")
	right:SetPoint("BOTTOMRIGHT")
	right:SetWidth(1)
	right:SetColorTexture(br, bgc, bb, ba)

	f.borderTop = top
	f.borderBot = bot
	f.borderLeft = left
	f.borderRight = right

	function f:SetBorderColor(cr, cg, cb, ca)
		self.borderTop:SetColorTexture(cr, cg, cb, ca)
		self.borderBot:SetColorTexture(cr, cg, cb, ca)
		self.borderLeft:SetColorTexture(cr, cg, cb, ca)
		self.borderRight:SetColorTexture(cr, cg, cb, ca)
	end

	return f
end

function ns.CreateCheck(parent, label, tooltip, onToggle, isSyncingFn)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	fs:SetText(label)
	cb.label = fs
	cb:SetScript("OnClick", function(self)
		if isSyncingFn and isSyncingFn() then return end
		onToggle(self:GetChecked() and true or false)
	end)
	if tooltip then
		cb:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(label, 1, 0.82, 0)
			GameTooltip:AddLine(tooltip, 0.9, 0.9, 0.9, true)
			GameTooltip:Show()
		end)
		cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	return cb
end

function ns.CreateFlatButton(parent, width, height, text, onClick, tooltip)
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(width, height)
	btn:SetText(text)
	btn:SetScript("OnClick", function(self)
		if onClick then onClick(self) end
	end)
	if tooltip then
		btn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(text, 1, 0.82, 0)
			GameTooltip:AddLine(tooltip, 0.9, 0.9, 0.9, true)
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	return btn
end

---------------------------------------------------------------------------
-- Interactive 12-Slot Skill Button
---------------------------------------------------------------------------
local function ShowSlotTooltip(btn)
	local stanceId = btn.stanceId
	local slotOffset = btn.slotOffset
	if stanceId == nil or not slotOffset then return end

	GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
	if btn.liveSlot and C_ActionBar.HasAction(btn.liveSlot) then
		GameTooltip:SetAction(btn.liveSlot)
	elseif btn.previewEntry then
		local e = btn.previewEntry
		GameTooltip:SetText(e.name or e.kind or "Saved Action", 1, 0.82, 0)
		GameTooltip:AddLine(("Type: %s (saved snapshot preview)"):format(tostring(e.kind or "action")), 0.75, 0.75, 0.75)
	else
		GameTooltip:SetText(("Slot %d (Empty)"):format(slotOffset), 0.85, 0.85, 0.85)
	end

	GameTooltip:AddLine(" ", 1, 1, 1)
	if InCombatLockdown() then
		GameTooltip:AddLine("Slot editing is locked during combat.", 1, 0.35, 0.35)
	elseif btn.readOnlyReason == "inactive_spec" then
		GameTooltip:AddLine("Inactive spec preview - switch to this spec to edit or save live slots.", 0.85, 0.75, 0.45, true)
	elseif btn.readOnlyReason == "ooc_occupied" then
		GameTooltip:AddLine("Preview only - an out-of-combat stance currently occupies this bar's default page.", 0.75, 0.75, 0.75, true)
	elseif btn.isReadOnlyPreview then
		GameTooltip:AddLine("OOC snapshot preview - switch to this stance or pick a backing page to edit live slots.", 0.75, 0.75, 0.75, true)
	else
		GameTooltip:AddLine("Drag a spell/macro/item here to set | Left-click to pick up | Right-click to clear", 0.55, 0.9, 0.55, true)
	end
	GameTooltip:Show()
end

function ns.RefreshSlotTooltip(btn)
	if btn and btn.isStanceSlotBtn and btn:IsVisible() then
		ShowSlotTooltip(btn)
	end
end

local function CreateSlotButton(parent, slotOffset, ctx)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(SLOT_SIZE, SLOT_SIZE)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:RegisterForDrag("LeftButton")
	btn.slotOffset = slotOffset
	btn.isStanceSlotBtn = true

	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.06, 0.06, 0.08, 0.92)
	btn.bg = bg

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", -2, 2)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	btn.icon = icon

	local edgeTop = btn:CreateTexture(nil, "OVERLAY")
	edgeTop:SetPoint("TOPLEFT")
	edgeTop:SetPoint("TOPRIGHT")
	edgeTop:SetHeight(1)
	edgeTop:SetColorTexture(0.45, 0.38, 0.22, 0.75)
	local edgeBot = btn:CreateTexture(nil, "OVERLAY")
	edgeBot:SetPoint("BOTTOMLEFT")
	edgeBot:SetPoint("BOTTOMRIGHT")
	edgeBot:SetHeight(1)
	edgeBot:SetColorTexture(0.45, 0.38, 0.22, 0.75)
	local edgeLeft = btn:CreateTexture(nil, "OVERLAY")
	edgeLeft:SetPoint("TOPLEFT")
	edgeLeft:SetPoint("BOTTOMLEFT")
	edgeLeft:SetWidth(1)
	edgeLeft:SetColorTexture(0.45, 0.38, 0.22, 0.75)
	local edgeRight = btn:CreateTexture(nil, "OVERLAY")
	edgeRight:SetPoint("TOPRIGHT")
	edgeRight:SetPoint("BOTTOMRIGHT")
	edgeRight:SetWidth(1)
	edgeRight:SetColorTexture(0.45, 0.38, 0.22, 0.75)

	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetPoint("TOPLEFT", 2, -2)
	hl:SetPoint("BOTTOMRIGHT", -2, 2)
	hl:SetColorTexture(1, 0.85, 0.35, 0.25)
	hl:SetBlendMode("ADD")

	local num = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	num:SetPoint("TOPLEFT", 3, -2)
	num:SetText(tostring(slotOffset))
	btn.numText = num

	local macroLbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	macroLbl:SetPoint("BOTTOMLEFT", 2, 2)
	macroLbl:SetPoint("BOTTOMRIGHT", -2, 2)
	macroLbl:SetJustifyH("CENTER")
	macroLbl:SetWordWrap(false)
	btn.macroText = macroLbl

	local function HandleDrop(self)
		if InCombatLockdown() then
			ns.Print("Cannot edit action bar slots while in combat.")
			return
		end
		if self.isReadOnlyPreview then
			ns.Print("Switch to this stance or assign a backing bar page to edit slots directly.")
			return
		end
		if GetCursorInfo() then
			ns.PlaceCursorInBarSlot(ctx.getViewedSpec(), ctx.getSelectedBar(), self.stanceId, self.slotOffset)
			ctx.queueRefresh()
		end
	end

	btn:SetScript("OnReceiveDrag", HandleDrop)
	btn:SetScript("OnClick", function(self, mouseBtn)
		if InCombatLockdown() then
			ns.Print("Cannot edit action bar slots while in combat.")
			return
		end
		if self.isReadOnlyPreview then
			ns.Print("Switch to this stance or assign a backing bar page to edit slots directly.")
			return
		end
		if mouseBtn == "RightButton" then
			ns.ClearBarSlot(ctx.getViewedSpec(), ctx.getSelectedBar(), self.stanceId, self.slotOffset)
			ctx.queueRefresh()
			return
		end
		if GetCursorInfo() then
			HandleDrop(self)
		elseif self.liveSlot and C_ActionBar.HasAction(self.liveSlot) then
			PickupAction(self.liveSlot)
			ctx.queueRefresh()
		end
	end)
	btn:SetScript("OnDragStart", function(self)
		if InCombatLockdown() or self.isReadOnlyPreview then return end
		if self.liveSlot and C_ActionBar.HasAction(self.liveSlot) then
			PickupAction(self.liveSlot)
			ctx.queueRefresh()
		end
	end)
	btn:SetScript("OnEnter", ShowSlotTooltip)
	btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

	return btn
end

---------------------------------------------------------------------------
-- Pooled Stance Card Builder & Population
---------------------------------------------------------------------------
function ns.CreateStanceCard(parent, ctx)
	local card = ns.CreateBorderedBox(parent, 0.09, 0.09, 0.11, 0.85)
	card:SetSize(CARD_W, CARD_H)

	local icon = card:CreateTexture(nil, "ARTWORK")
	icon:SetSize(24, 24)
	icon:SetPoint("TOPLEFT", 10, -8)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	card.icon = icon

	local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	title:SetWidth(152)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	card.title = title

	local usesLbl = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	usesLbl:SetPoint("LEFT", title, "RIGHT", 6, 0)
	usesLbl:SetText("Uses:")

	local dd = CreateFrame("DropdownButton", nil, card, "WowStyle1DropdownTemplate")
	dd:SetSize(166, 24)
	dd:SetPoint("LEFT", usesLbl, "RIGHT", 10, 0)
	card.pageDropdown = dd
	ctx.registerDropdown(dd)

	local btnSave = ns.CreateFlatButton(card, 48, 22, "Save", function()
		local specIdx = ctx.getViewedSpec()
		if specIdx ~= ns.GetEffectiveSpecIndex() then
			ns.Print("Switch to this spec before saving live bar slots.")
			return
		end
		local barIndex = ctx.getSelectedBar()
		local stanceId = card.stanceId
		if stanceId == nil then return end
		local snap = ns.SaveBarStanceLayout(specIdx, barIndex, stanceId)
		local n = ns.CountLayoutActions(snap)
		ns.Print(("Saved %d skill(s) for %s - %s (%s)."):format(
			n,
			ns.GetBarByIndex(barIndex).shortName,
			ns.GetStanceName(stanceId),
			ns.GetSpecLabel(specIdx)
		))
		ctx.queueRefresh()
	end, "Save these 12 action slots into this stance's Dual Spec snapshot.")
	btnSave:SetPoint("LEFT", dd, "RIGHT", 14, 0)
	card.btnSave = btnSave

	local btnLoad = ns.CreateFlatButton(card, 48, 22, "Load", function()
		if InCombatLockdown() then
			ns.Print("Cannot load saved skill layouts while in combat.")
			return
		end
		local specIdx = ctx.getViewedSpec()
		if specIdx ~= ns.GetEffectiveSpecIndex() then
			ns.Print("Switch to this spec before loading its saved bar layout.")
			return
		end
		local barIndex = ctx.getSelectedBar()
		local stanceId = card.stanceId
		if stanceId == nil then return end
		local ok, err, skipped = ns.LoadBarStanceLayout(specIdx, barIndex, stanceId)
		if ok then
			ns.Print(("Loaded saved skills for %s - %s%s."):format(
				ns.GetBarByIndex(barIndex).shortName,
				ns.GetStanceName(stanceId),
				skipped > 0 and (" (" .. skipped .. " unavailable)") or ""
			))
		elseif err == "no_layout" then
			ns.Print("No saved snapshot for this stance yet. Click Save first.")
		elseif err == "cursor_busy" then
			ns.Print("Drop the item or spell on your cursor first.")
		end
		ctx.queueRefresh()
	end, "Restore this stance's saved skill snapshot onto its action bar slots (out of combat).")
	btnLoad:SetPoint("LEFT", btnSave, "RIGHT", 4, 0)
	card.btnLoad = btnLoad

	local copyDD = CreateFrame("DropdownButton", nil, card, "WowStyle1DropdownTemplate")
	copyDD:SetSize(90, 24)
	copyDD:SetPoint("LEFT", btnLoad, "RIGHT", 12, 0)
	copyDD:SetDefaultText("Copy")
	card.copyDropdown = copyDD
	ctx.registerDropdown(copyDD)

	local meta = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	meta:SetPoint("TOPLEFT", 12, -43)
	meta:SetPoint("TOPRIGHT", -12, -43)
	meta:SetJustifyH("LEFT")
	meta:SetWordWrap(false)
	card.meta = meta

	card.slots = {}
	local rowStartX = 24
	for i = 1, PAGE_SLOT_COUNT do
		local slotBtn = CreateSlotButton(card, i, ctx)
		slotBtn:SetPoint("TOPLEFT", card, "TOPLEFT", rowStartX + (i - 1) * (SLOT_SIZE + SLOT_GAP), -62)
		card.slots[i] = slotBtn
	end

	return card
end

local function BindCardDropdowns(card, specIdx, bar, stance, stances, usageMap, ctx)
	local cfg = ns.EnsureBarConfig(specIdx, bar.index)
	local assigned = ns.GetAssignedPage(specIdx, bar.index, stance.id)

	local function DescribePageOption(pageInfo)
		local suffix
		if pageInfo.page == bar.defaultPage then
			suffix = " [Default]"
		elseif pageInfo.barIndex == nil or not ns.IsBlizzardBarShown(pageInfo.barIndex) then
			suffix = " [Hidden]"
		else
			suffix = " [Visible]"
		end
		return pageInfo.shortLabel .. suffix
	end

	local dd = card.pageDropdown
	if not (dd.IsMenuOpen and dd:IsMenuOpen()) then
		dd:SetupMenu(function(_, root)
			root:CreateTitle("Combat Swap Page (Instant in Combat)")
			for _, pInfo in ipairs(ns.PAGES) do
				local pageNum = pInfo.page
				local label = DescribePageOption(pInfo)
				root:CreateRadio(
					label,
					function() return ns.GetAssignedPage(specIdx, bar.index, stance.id) == pageNum end,
					function()
						local c = ns.EnsureBarConfig(specIdx, bar.index)
						c.pages[stance.id] = pageNum
						if specIdx == ns.GetEffectiveSpecIndex() then
							ns.RebuildDriver()
						end
						ctx.queueRefresh()
					end
				)
			end
			root:CreateDivider()
			root:CreateTitle("Overflow Mode (Unlimited Layouts)")
			root:CreateRadio(
				"Saved Layout Only (Out of Combat)",
				function() return ns.GetAssignedPage(specIdx, bar.index, stance.id) == "ooc" end,
				function()
					local c = ns.EnsureBarConfig(specIdx, bar.index)
					c.pages[stance.id] = "ooc"
					if specIdx == ns.GetEffectiveSpecIndex() then
						ns.RebuildDriver()
					end
					ctx.queueRefresh()
				end
			)
		end)
	end

	local copyDD = card.copyDropdown
	if not (copyDD.IsMenuOpen and copyDD:IsMenuOpen()) then
		copyDD:SetupMenu(function(_, root)
			root:CreateTitle("Copy Skills From...")
			local added = false
			for _, other in ipairs(stances) do
				if other.id ~= stance.id then
					added = true
					local fromId = other.id
					root:CreateButton(other.name, function()
						if InCombatLockdown() then
							ns.Print("Cannot copy bar slots while in combat.")
							return
						end
						local ok, err = ns.CopyStanceLayout(specIdx, bar.index, fromId, stance.id)
						if ok then
							ns.Print(("Copied %s skills from %s to %s."):format(
								bar.shortName,
								other.name,
								stance.name
							))
						elseif err == "no_source" then
							ns.Print(("No saved snapshot found for %s in %s to copy from."):format(other.name, ns.GetSpecLabel(specIdx)))
						end
						ctx.queueRefresh()
					end)
				end
			end
			if not added then
				root:CreateTitle("No other stances")
			end
		end)
		copyDD:SetDefaultText("Copy")
	end

	local isViewingActiveSpec = (specIdx == ns.GetEffectiveSpecIndex())
	local oocBusyHere = isViewingActiveSpec and ns.IsBarOocOccupied and ns.IsBarOocOccupied(bar.index)
	local savedLayout = cfg.layouts[stance.id]
	local savedCount = ns.CountLayoutActions(savedLayout)
	local statusParts = {}

	if assigned == "ooc" then
		statusParts[#statusParts + 1] = "|cff88ccffOut-of-combat layout swap|r"
		if savedLayout then
			statusParts[#statusParts + 1] = ("Saved: %d skill(s)"):format(savedCount)
		else
			statusParts[#statusParts + 1] = "|cffffaa44No saved snapshot yet (click Save)|r"
		end
	else
		local pageNum = (type(assigned) == "number") and assigned or bar.defaultPage
		statusParts[#statusParts + 1] = ("|cff66dd88Mid-combat swap|r via Page %d"):format(pageNum)
		if savedLayout then
			if not isViewingActiveSpec or (oocBusyHere and pageNum == bar.defaultPage) then
				statusParts[#statusParts + 1] = ("Saved snapshot: %d skill(s)"):format(savedCount)
			elseif ns.DoesPageMatchLayout(pageNum, savedLayout) then
				statusParts[#statusParts + 1] = ("Saved: %d skill(s) (In sync)"):format(savedCount)
			else
				statusParts[#statusParts + 1] = ("|cffffcc44Saved: %d skill(s) (Modified - click Save)|r"):format(savedCount)
			end
		else
			statusParts[#statusParts + 1] = "No Dual Spec snapshot saved yet"
		end

		local users = usageMap[pageNum]
		if users and #users > 1 then
			local others = {}
			for _, u in ipairs(users) do
				if u.barIndex ~= bar.index or u.stanceId ~= stance.id then
					local ob = ns.GetBarByIndex(u.barIndex)
					others[#others + 1] = (ob and ob.shortName or ("Bar " .. u.barIndex)) .. "/" .. ns.GetStanceName(u.stanceId)
				end
			end
			if #others > 0 then
				statusParts[#statusParts + 1] = "|cffff8844Shared with " .. others[1] .. "|r"
			end
		end
	end

	card.meta:SetText(table.concat(statusParts, "  |  "))
end

function ns.PopulateStanceCard(card, specIdx, bar, stance, stances, usageMap, ctx)
	card.stanceId = stance.id
	card.icon:SetTexture(stance.icon)

	local cfg = ns.EnsureBarConfig(specIdx, bar.index)
	local assigned = ns.GetAssignedPage(specIdx, bar.index, stance.id)
	local activeForm = GetShapeshiftForm and GetShapeshiftForm() or 0
	local isViewingActiveSpec = (specIdx == ns.GetEffectiveSpecIndex())
	local isCurrentStance = isViewingActiveSpec and (stance.id == activeForm)

	if isCurrentStance then
		local shortName = ns.ShortenLabel(stance.name, 14)
		card.title:SetText(shortName .. " |cff44ff77[ACTIVE]|r")
		card:SetBorderColor(0.85, 0.70, 0.25, 0.95)
	else
		card.title:SetText(ns.ShortenLabel(stance.name, 22))
		card:SetBorderColor(0.42, 0.35, 0.20, 0.65)
	end

	BindCardDropdowns(card, specIdx, bar, stance, stances, usageMap, ctx)

	local savedLayout = cfg.layouts[stance.id]
	local oocBusy = isViewingActiveSpec and ns.IsBarOocOccupied and ns.IsBarOocOccupied(bar.index)
	local targetPage = ns.ResolveTargetPage(specIdx, bar.index, stance.id)
	local isOocInactive = (assigned == "ooc") and (not isCurrentStance)
	local isDefaultOccupiedByOoc = oocBusy and (assigned == bar.defaultPage) and (not isCurrentStance)

	local readOnlyReason = nil
	if not isViewingActiveSpec then
		readOnlyReason = "inactive_spec"
	elseif isDefaultOccupiedByOoc then
		readOnlyReason = "ooc_occupied"
	elseif isOocInactive then
		readOnlyReason = "ooc_inactive"
	end
	local isReadOnly = (readOnlyReason ~= nil)

	card.btnSave:SetEnabled(isViewingActiveSpec and not isDefaultOccupiedByOoc)
	card.btnLoad:SetEnabled(isViewingActiveSpec and savedLayout ~= nil and not InCombatLockdown() and not isDefaultOccupiedByOoc)

	local startSlot = (not isReadOnly and targetPage) and ns.PageSlotRange(targetPage) or nil

	for i = 1, PAGE_SLOT_COUNT do
		local slotBtn = card.slots[i]
		slotBtn.stanceId = stance.id
		slotBtn.isReadOnlyPreview = isReadOnly
		slotBtn.readOnlyReason = readOnlyReason
		slotBtn.liveSlot = nil
		slotBtn.previewEntry = nil
		slotBtn.icon:SetTexture(nil)
		slotBtn.icon:SetDesaturated(false)
		slotBtn.icon:SetAlpha(1)
		slotBtn.macroText:SetText("")

		if isReadOnly then
			local entry = savedLayout and savedLayout[i]
			slotBtn.previewEntry = entry
			if entry and entry.icon then
				slotBtn.icon:SetTexture(entry.icon)
				slotBtn.icon:SetAlpha(0.85)
				if entry.kind == "macro" and entry.name then
					slotBtn.macroText:SetText(ns.ShortenLabel(entry.name, 5))
				end
			end
		elseif startSlot then
			local liveSlot = startSlot + i - 1
			slotBtn.liveSlot = liveSlot
			if C_ActionBar.HasAction(liveSlot) then
				local tex = C_ActionBar.GetActionTexture(liveSlot)
				if tex and not issecretvalue(tex) then
					slotBtn.icon:SetTexture(tex)
				end
				local actText = C_ActionBar.GetActionText(liveSlot)
				if actText and not issecretvalue(actText) and actText ~= "" then
					slotBtn.macroText:SetText(ns.ShortenLabel(actText, 5))
				end
			end
		end
	end
end
