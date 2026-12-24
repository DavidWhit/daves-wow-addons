-- daves_stancebars / ConfigCards.lua
-- Reusable UI primitives, interactive 12-slot action strips, and pooled stance cards
-- used by ConfigUI.lua. Pure 7-bit ASCII strings, single-bind dropdown menus, and UTF-8 safe labels.

local _, ns = ...

local CARD_W = 678
local CARD_H = 116
local SLOT_SIZE = 40
local SLOT_GAP = 10
local PAGE_SLOT_COUNT = ns.PAGE_SLOT_COUNT or 12

ns.CARD_LAYOUT = {
	CARD_W = CARD_W,
	CARD_H = CARD_H,
	CARD_GAP = 8,
}

---------------------------------------------------------------------------
-- Shared UI Primitives
---------------------------------------------------------------------------
local function SetBorderColor(self, r, g, b, a)
	local edges = self._borderEdges
	if not edges then return end
	for i = 1, 4 do
		edges[i]:SetColorTexture(r, g, b, a)
	end
end

function ns.AttachPixelBorder(frame, layer, r, g, b, a)
	local drawLayer = layer or "BORDER"
	local cr, cg, cb, ca = r or 0.45, g or 0.36, b or 0.18, a or 0.70

	local top = frame:CreateTexture(nil, drawLayer)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	top:SetHeight(1)
	top:SetColorTexture(cr, cg, cb, ca)

	local bot = frame:CreateTexture(nil, drawLayer)
	bot:SetPoint("BOTTOMLEFT")
	bot:SetPoint("BOTTOMRIGHT")
	bot:SetHeight(1)
	bot:SetColorTexture(cr, cg, cb, ca)

	local left = frame:CreateTexture(nil, drawLayer)
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMLEFT")
	left:SetWidth(1)
	left:SetColorTexture(cr, cg, cb, ca)

	local right = frame:CreateTexture(nil, drawLayer)
	right:SetPoint("TOPRIGHT")
	right:SetPoint("BOTTOMRIGHT")
	right:SetWidth(1)
	right:SetColorTexture(cr, cg, cb, ca)

	frame._borderEdges = { top, bot, left, right }
	frame.SetBorderColor = SetBorderColor
	return frame
end

function ns.CreateBorderedBox(parent, r, g, b, a)
	local f = CreateFrame("Frame", nil, parent)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(r or 0.08, g or 0.08, b or 0.10, a or 0.80)
	f.bg = bg
	ns.AttachPixelBorder(f, "BORDER", 0.45, 0.36, 0.18, 0.70)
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
			GameTooltip:SetText(self.label:GetText() or label, 1, 0.82, 0)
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
	elseif btn.readOnlyReason == "bar1_unknown_page" then
		GameTooltip:AddLine("Shift into this stance once so Dave's Stance Bars can detect its native Action Bar 1 page.", 0.85, 0.75, 0.45, true)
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

	ns.AttachPixelBorder(btn, "OVERLAY", 0.45, 0.38, 0.22, 0.75)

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
			if self.readOnlyReason == "bar1_unknown_page" then
				ns.Print("Shift into this stance once first so its native Action Bar 1 page can be detected.")
			else
				ns.Print("Switch to this stance/spec or assign a backing bar page to edit slots directly.")
			end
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
			if self.readOnlyReason == "bar1_unknown_page" then
				ns.Print("Shift into this stance once first so its native Action Bar 1 page can be detected.")
			else
				ns.Print("Switch to this stance/spec or assign a backing bar page to edit slots directly.")
			end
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
-- Pooled Stance Card Builder (single-bind dropdown generators)
---------------------------------------------------------------------------
local function DescribePageOption(bar, pageInfo)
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

local function BuildBarVisibilitySig(barIndex)
	local mask = barIndex * 256
	local bitVal = 1
	for i = 1, #ns.BARS do
		local b = ns.BARS[i]
		if not b.isNativeMainBar then
			if ns.IsBlizzardBarShown(b.index) then
				mask = mask + bitVal
			end
			bitVal = bitVal * 2
		end
	end
	return mask
end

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
	title:SetWidth(168)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	card.title = title

	local usesLbl = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	usesLbl:SetPoint("LEFT", title, "RIGHT", 6, 0)
	usesLbl:SetText("Uses:")
	card.usesLbl = usesLbl

	local dd = CreateFrame("DropdownButton", nil, card, "WowStyle1DropdownTemplate")
	dd:SetSize(166, 24)
	dd:SetPoint("LEFT", usesLbl, "RIGHT", 10, 0)
	dd:SetupMenu(function(_, root)
		local bar = card.boundBar
		local specIdx = card.boundSpec
		local stanceId = card.stanceId
		if not (bar and specIdx and stanceId ~= nil) then return end

		root:CreateTitle("Combat Swap Page (Instant in Combat)")
		for i = 1, #ns.PAGES do
			local pInfo = ns.PAGES[i]
			local pageNum = pInfo.page
			root:CreateRadio(
				DescribePageOption(bar, pInfo),
				function()
					local b = card.boundBar
					return b and ns.GetAssignedPage(card.boundSpec, b.index, card.stanceId) == pageNum
				end,
				function()
					local b = card.boundBar
					if not b then return end
					ns.SetStancePageAssignment(card.boundSpec, b.index, card.stanceId, pageNum)
					ctx.queueRefresh()
				end
			)
		end
		root:CreateDivider()
		root:CreateTitle("Overflow Mode (Unlimited Layouts)")
		root:CreateRadio(
			"Saved Layout Only (Out of Combat)",
			function()
				local b = card.boundBar
				return b and ns.GetAssignedPage(card.boundSpec, b.index, card.stanceId) == "ooc"
			end,
			function()
				local b = card.boundBar
				if not b then return end
				ns.SetStancePageAssignment(card.boundSpec, b.index, card.stanceId, "ooc")
				ctx.queueRefresh()
			end
		)
	end)
	card.pageDropdown = dd
	ctx.registerDropdown(dd)

	local btnSave = ns.CreateFlatButton(card, 48, 22, "Save", function()
		local specIdx = ctx.getViewedSpec()
		local barIndex = ctx.getSelectedBar()
		local stanceId = card.stanceId
		if stanceId == nil then return end
		local snap, err = ns.SaveBarStanceLayout(specIdx, barIndex, stanceId)
		if snap then
			local n = ns.CountLayoutActions(snap)
			ns.Print(("Saved %d skill(s) for %s - %s (%s)."):format(
				n,
				ns.GetBarByIndex(barIndex).shortName,
				ns.GetStanceName(stanceId),
				ns.GetSpecLabel(specIdx)
			))
		elseif err == "inactive_spec" then
			ns.Print("Switch to this spec before saving live bar slots.")
		elseif err == "bar1_unknown_page" then
			ns.Print("Shift into this stance once first so its native Action Bar 1 page can be detected.")
		else
			ns.Print("Switch to this stance before saving its out-of-combat snapshot.")
		end
		ctx.queueRefresh()
	end, "Save these 12 action slots into this stance's Dual Spec snapshot.")
	btnSave:SetPoint("TOPLEFT", card, "TOPLEFT", 442, -9)
	card.btnSave = btnSave

	local nativePageText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	nativePageText:SetPoint("LEFT", title, "RIGHT", 8, 0)
	nativePageText:SetPoint("RIGHT", btnSave, "LEFT", -10, 0)
	nativePageText:SetJustifyH("LEFT")
	nativePageText:SetWordWrap(false)
	nativePageText:Hide()
	card.nativePageText = nativePageText

	local btnLoad = ns.CreateFlatButton(card, 48, 22, "Load", function()
		if InCombatLockdown() then
			ns.Print("Cannot load saved skill layouts while in combat.")
			return
		end
		local specIdx = ctx.getViewedSpec()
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
		elseif err == "inactive_spec" then
			ns.Print("Switch to this spec before loading its saved bar layout.")
		elseif err == "bar1_unknown_page" then
			ns.Print("Shift into this stance once first so its native Action Bar 1 page can be detected.")
		else
			ns.Print("Switch to this stance before loading its out-of-combat layout.")
		end
		ctx.queueRefresh()
	end, "Restore this stance's saved skill snapshot onto its action bar slots (out of combat).")
	btnLoad:SetPoint("LEFT", btnSave, "RIGHT", 4, 0)
	card.btnLoad = btnLoad

	local copyDD = CreateFrame("DropdownButton", nil, card, "WowStyle1DropdownTemplate")
	copyDD:SetSize(104, 24)
	copyDD:SetPoint("LEFT", btnLoad, "RIGHT", 12, 0)
	copyDD:SetDefaultText("Copy")
	copyDD:SetupMenu(function(_, root)
		local stances = card.boundStances
		local stanceId = card.stanceId
		if not stances or stanceId == nil then return end

		root:CreateTitle("Copy Skills From...")
		local added = false
		for i = 1, #stances do
			local other = stances[i]
			if other.id ~= stanceId then
				added = true
				local fromId = other.id
				local fromName = other.name
				root:CreateButton(fromName, function()
					if InCombatLockdown() then
						ns.Print("Cannot copy bar slots while in combat.")
						return
					end
					local bar = card.boundBar
					local specIdx = card.boundSpec
					if not (bar and specIdx) then return end
					local ok, err = ns.CopyStanceLayout(specIdx, bar.index, fromId, card.stanceId)
					if ok then
						ns.Print(("Copied %s skills from %s to %s."):format(
							bar.shortName,
							fromName,
							ns.GetStanceName(card.stanceId)
						))
					elseif err == "no_source" then
						ns.Print(("No saved snapshot found for %s in %s to copy from."):format(fromName, ns.GetSpecLabel(specIdx)))
					elseif err == "cursor_busy" then
						ns.Print(("Copied snapshot from %s to %s; drop the item/spell on your cursor and click Load to apply it to live slots."):format(fromName, ns.GetStanceName(card.stanceId)))
					end
					ctx.queueRefresh()
				end)
			end
		end
		if not added then
			root:CreateTitle("No other stances")
		end
	end)
	card.copyDropdown = copyDD
	ctx.registerDropdown(copyDD)

	local meta = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	meta:SetPoint("TOPLEFT", 12, -43)
	meta:SetPoint("TOPRIGHT", -12, -43)
	meta:SetJustifyH("LEFT")
	meta:SetWordWrap(false)
	card.meta = meta

	card.slots = {}
	local rowStartX = 44
	for i = 1, PAGE_SLOT_COUNT do
		local slotBtn = CreateSlotButton(card, i, ctx)
		slotBtn:SetPoint("TOPLEFT", card, "TOPLEFT", rowStartX + (i - 1) * (SLOT_SIZE + SLOT_GAP), -62)
		card.slots[i] = slotBtn
	end

	return card
end

---------------------------------------------------------------------------
-- Card Population (fast path avoids rebuilding menus unless structure changed)
---------------------------------------------------------------------------
local function UpdateCardStatusLine(card, specIdx, bar, stance, cfg, assigned, usageMap, bar1Sharing, isViewingActiveSpec, oocBusy)
	local savedLayout = cfg.layouts[stance.id]
	local savedCount = ns.CountLayoutActions(savedLayout)
	local statusParts = {}

	if bar.isNativeMainBar then
		if type(assigned) ~= "number" then
			statusParts[#statusParts + 1] = "|cffffaa44Native Bar 1 page not detected yet - shift into this stance once|r"
			if savedLayout then
				statusParts[#statusParts + 1] = ("Saved snapshot: %d skill(s)"):format(savedCount)
			end
		else
			local startSlot, endSlot = ns.PageSlotRange(assigned)
			statusParts[#statusParts + 1] = ("|cff66dd88Blizzard native swap|r (Page %d, slots %d-%d)"):format(assigned, startSlot, endSlot)
			if savedLayout then
				if not isViewingActiveSpec then
					statusParts[#statusParts + 1] = ("Saved snapshot: %d skill(s)"):format(savedCount)
				elseif ns.DoesPageMatchLayout(assigned, savedLayout) then
					statusParts[#statusParts + 1] = ("Saved: %d skill(s) (In sync)"):format(savedCount)
				else
					statusParts[#statusParts + 1] = ("|cffffcc44Saved: %d skill(s) (Modified - click Save)|r"):format(savedCount)
				end
			else
				statusParts[#statusParts + 1] = "No backup saved yet (click Save)"
			end

			local peers = bar1Sharing and bar1Sharing[assigned]
			if peers and #peers > 1 then
				for i = 1, #peers do
					if peers[i].id ~= stance.id then
						statusParts[#statusParts + 1] = "|cff88bbffShared with " .. ns.ShortenLabel(peers[i].name, 16) .. "|r"
						break
					end
				end
			end
		end
	elseif assigned == "ooc" then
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
			if not isViewingActiveSpec or (oocBusy and pageNum == bar.defaultPage) then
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
			for i = 1, #users do
				local u = users[i]
				if u.barIndex ~= bar.index or u.stanceId ~= stance.id then
					local ob = ns.GetBarByIndex(u.barIndex)
					local label = (ob and ob.shortName or ("Bar " .. u.barIndex)) .. "/" .. ns.GetStanceName(u.stanceId)
					statusParts[#statusParts + 1] = "|cffff8844Shared with " .. label .. "|r"
					break
				end
			end
		end
	end

	card.meta:SetText(table.concat(statusParts, "  |  "))
end

function ns.PopulateStanceCard(card, specIdx, bar, stance, stances, stanceSig, usageMap, bar1Sharing)
	card.boundSpec = specIdx
	card.boundBar = bar
	card.boundStances = stances
	card.stanceId = stance.id
	card.icon:SetTexture(stance.icon)

	local cfg = ns.EnsureBarConfig(specIdx, bar.index)
	local assigned = ns.GetAssignedPage(specIdx, bar.index, stance.id)
	local activeForm = ns.GetActiveStance()
	local isViewingActiveSpec = (specIdx == ns.GetEffectiveSpecIndex())
	local isCurrentStance = isViewingActiveSpec and (stance.id == activeForm)

	if isCurrentStance then
		card.title:SetText(ns.ShortenLabel(stance.name, 16) .. " |cff44ff77[ACTIVE]|r")
		card:SetBorderColor(0.85, 0.70, 0.25, 0.95)
	else
		card.title:SetText(ns.ShortenLabel(stance.name, 24))
		card:SetBorderColor(0.42, 0.35, 0.20, 0.65)
	end

	local dd = card.pageDropdown
	if bar.isNativeMainBar then
		if dd.IsMenuOpen and dd:IsMenuOpen() and dd.CloseMenu then
			dd:CloseMenu()
		end
		card.usesLbl:Hide()
		dd:Hide()
		if type(assigned) == "number" then
			card.nativePageText:SetText(("|cff66dd88Blizzard Native (Page %d)|r"):format(assigned))
		else
			card.nativePageText:SetText("|cffffcc44Shift into stance once|r")
		end
		card.nativePageText:Show()
	else
		card.nativePageText:Hide()
		card.usesLbl:Show()
		dd:Show()
		-- Refresh dropdown selection text without allocating new menus unless labels/options changed.
		if not (dd.IsMenuOpen and dd:IsMenuOpen()) then
			local visSig = BuildBarVisibilitySig(bar.index)
			if card.pageMenuSig ~= visSig or not (dd.GetMenuDescription and dd:GetMenuDescription()) then
				card.pageMenuSig = visSig
				dd:GenerateMenu()
			elseif dd.Update then
				dd:Update()
			end
		end
	end

	local copyDD = card.copyDropdown
	if not (copyDD.IsMenuOpen and copyDD:IsMenuOpen()) then
		local copySig = tostring(stance.id) .. "|" .. (stanceSig or "")
		if card.copyMenuSig ~= copySig or not (copyDD.GetMenuDescription and copyDD:GetMenuDescription()) then
			card.copyMenuSig = copySig
			copyDD:GenerateMenu()
		end
		copyDD:SetDefaultText("Copy")
	end

	local oocBusy = (not bar.isNativeMainBar) and isViewingActiveSpec and ns.IsBarOocOccupied and ns.IsBarOocOccupied(bar.index) or false
	UpdateCardStatusLine(card, specIdx, bar, stance, cfg, assigned, usageMap, bar1Sharing, isViewingActiveSpec, oocBusy)

	local savedLayout = cfg.layouts[stance.id]
	local readOnlyReason = ns.GetStanceEditBlockReason(specIdx, bar.index, stance.id)
	local isReadOnly = (readOnlyReason ~= nil)

	card.btnSave:SetEnabled(not isReadOnly)
	card.btnLoad:SetEnabled(savedLayout ~= nil and not InCombatLockdown() and not isReadOnly)

	local targetPage = ns.ResolveTargetPage(specIdx, bar.index, stance.id)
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
