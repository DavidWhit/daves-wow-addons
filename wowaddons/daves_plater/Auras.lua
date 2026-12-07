-- daves_plater / Auras.lua
-- WoW: Forever combat-secret-safe nameplate aura engine powered by Blizzard's native
-- CustomAuraContainerTemplate + CustomAuraButtonTemplate (CC, player debuffs, extra
-- whitelist debuffs, stealable/purgeable buffs, important buffs, cooldown sweeps,
-- compact countdown timers, stack counts, and dispel-type colored borders).

local _, ns = ...

local btnMeta = setmetatable({}, { __mode = "k" })

local state = {
	configVersion = 1,
	cachedFilterVer = 0,
	blIDs = nil,
	wlIDs = nil,
	hasWL = false,
	pendingRestyle = false,
	containers = setmetatable({}, { __mode = "k" }), -- [container] = overlay.auraMeta
	durationOpts = nil,
}

local DISPEL_BORDER_OPTS = {
	style = (Enum and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset) or 3,
	showWhenHarmful = true,
	showWhenHelpful = true,
	showWithoutDispelType = false,
}

local GROUP_KEYS = { "cc", "debuffs", "extra", "buffs", "impbuffs" }

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function AurasAreSecret()
	return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() == true
end

local function GetDurationTextOptions()
	if state.durationOpts then return state.durationOpts end
	if C_StringUtil and C_StringUtil.CreateSecondsFormatter then
		local fmt = C_StringUtil.CreateSecondsFormatter()
		if Enum and Enum.SecondsFormatterAbbreviation and fmt.SetDefaultAbbreviation then
			fmt:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
		end
		if Enum and Enum.SecondsFormatterIntervalWhitespace and fmt.SetStripIntervalWhitespace then
			fmt:SetStripIntervalWhitespace(Enum.SecondsFormatterIntervalWhitespace.Strip)
		end
		if Enum and Enum.SecondsFormatterRounding and fmt.SetRounding then
			fmt:SetRounding(Enum.SecondsFormatterRounding.Truncate)
		end
		if fmt.SetCanRoundUpLastUnit then
			fmt:SetCanRoundUpLastUnit(true)
		end
		if Enum and Enum.SecondsFormatterInterval and fmt.SetMinInterval then
			fmt:SetMinInterval(Enum.SecondsFormatterInterval.Seconds)
		end
		if fmt.SetDesiredUnitCount then
			fmt:SetDesiredUnitCount(1)
		end
		if fmt.SetMillisecondsThreshold then
			fmt:SetMillisecondsThreshold(3)
		end
		state.durationOpts = { textFormatter = fmt }
		return state.durationOpts
	end
	return nil
end

local function GetIconDims(db, isCC)
	local baseW = ns.Clamp(db.auraWidth or 22, 12, 40)
	local baseH = ns.Clamp(db.auraHeight or 18, 12, 40)
	if isCC then
		local mult = ns.Clamp(db.auraCCScale or 1.25, 1.0, 1.6)
		return math.floor(baseW * mult + 0.5), math.floor(baseH * mult + 0.5)
	end
	return baseW, baseH
end

local function ApplyIconTexCoord(tex, w, h)
	if not tex then return end
	local iw = math.max(1, (w or 22) - 2)
	local ih = math.max(1, (h or 18) - 2)
	if iw > ih then
		local halfV = 0.42 * (ih / iw)
		tex:SetTexCoord(0.08, 0.92, 0.5 - halfV, 0.5 + halfV)
	elseif ih > iw then
		local halfH = 0.42 * (iw / ih)
		tex:SetTexCoord(0.5 - halfH, 0.5 + halfH, 0.08, 0.92)
	else
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

local function BuildSpellIDMap(srcTbl)
	if type(srcTbl) ~= "table" or not next(srcTbl) then return nil, false end
	local out = {}
	local any = false
	for k in pairs(srcTbl) do
		local sid = tonumber(k)
		if not sid and C_Spell and C_Spell.GetSpellIDForSpellIdentifier then
			local resolved = C_Spell.GetSpellIDForSpellIdentifier(k)
			if ns.IsNotSecret(resolved) and type(resolved) == "number" and resolved > 0 then
				sid = resolved
			end
		end
		if sid and sid > 0 then
			out[sid] = true
			any = true
		end
	end
	if not any then return nil, false end
	return out, true
end

local function EnsureSpellFilterMaps()
	if state.cachedFilterVer == state.configVersion then return end
	local db = ns.db or ns.DEFAULTS
	state.blIDs = BuildSpellIDMap(db.auraBlacklist)
	local wl, hasWL = BuildSpellIDMap(db.auraWhitelist)
	state.wlIDs = wl
	state.hasWL = hasWL
	state.cachedFilterVer = state.configVersion
end

local function BuildCandidateFilters(includeIDs, excludeIDs)
	if not includeIDs and not excludeIDs then return nil end
	local f = {}
	if includeIDs then f.includeSpellIDs = includeIDs end
	if excludeIDs then f.excludeSpellIDs = excludeIDs end
	return f
end

local function SafeDisableMouse(region)
	if not region or not region.EnableMouse then return end
	if (not InCombatLockdown()) or (not region:IsProtected()) then
		region:EnableMouse(false)
	end
end

---------------------------------------------------------------------------
-- CustomAuraButton Initializer & Safe Restyling
---------------------------------------------------------------------------
local function ApplyBaseBorderColor(tex, kind, db)
	local pal = db and db.colors
	if kind == "cc" then
		local c = (pal and pal.auraCC) or { 0.96, 0.78, 0.24 }
		tex:SetColorTexture(c[1], c[2], c[3], 0.98)
	elseif kind == "buff" then
		local c = (pal and pal.auraBuff) or { 0.36, 0.78, 1.00 }
		tex:SetColorTexture(c[1], c[2], c[3], 0.95)
	else
		local c = (pal and pal.auraDebuff) or { 0.05, 0.05, 0.06 }
		tex:SetColorTexture(c[1], c[2], c[3], 0.96)
	end
end

local function InitAuraButton(btn, kind)
	local db = ns.db or ns.DEFAULTS
	local isCC = (kind == "cc")
	local w, h = GetIconDims(db, isCC)

	SafeDisableMouse(btn)
	if btn.SetHideTooltipInCombat then
		btn:SetHideTooltipInCombat(true)
	end
	btn:SetSize(w, h)

	-- Base 1px border (configurable CC / enemy buff / debuff colors)
	local baseBorder = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
	baseBorder:SetAllPoints(btn)
	ApplyBaseBorderColor(baseBorder, kind, db)

	-- Dispel-type colored border overlaid on baseBorder when dispelName is present (non-CC only)
	local dispelBorder = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
	dispelBorder:SetAllPoints(btn)
	dispelBorder:SetColorTexture(1, 1, 1, 1)
	dispelBorder:Hide()

	-- Spell icon inset 1px inside border with aspect-ratio-preserving UV crop
	local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
	icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
	ApplyIconTexCoord(icon, w, h)

	-- Cooldown swipe inset 1px
	local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
	cd:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
	cd:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
	cd:SetReverse(true)
	cd:SetHideCountdownNumbers(true)
	cd:SetDrawEdge(false)
	cd:SetDrawBling(false)
	SafeDisableMouse(cd)

	-- Child holders above cooldown swipe so timer visibility can toggle without touching secret text
	local timerHolder = CreateFrame("Frame", nil, btn)
	timerHolder:SetAllPoints(btn)
	timerHolder:SetFrameLevel(cd:GetFrameLevel() + 2)
	SafeDisableMouse(timerHolder)
	timerHolder:SetShown(db.auraShowTimers ~= false)

	local timer = timerHolder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	timer:SetPoint("CENTER", timerHolder, "CENTER", 0, 0)
	timer:SetTextColor(1.0, 0.96, 0.84)
	ns.ApplyFont(timer, db.font, ns.Clamp(db.auraTimerSize or 10, 7, 16), db.fontOutline, true)

	local stackHolder = CreateFrame("Frame", nil, btn)
	stackHolder:SetAllPoints(btn)
	stackHolder:SetFrameLevel(cd:GetFrameLevel() + 2)
	SafeDisableMouse(stackHolder)

	local stack = stackHolder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	stack:SetPoint("BOTTOMRIGHT", stackHolder, "BOTTOMRIGHT", 1, -1)
	stack:SetTextColor(1, 1, 1)
	ns.ApplyFont(stack, db.font, ns.Clamp(db.auraStackSize or 9, 7, 16), "OUTLINE", true)

	btn:SetIcon(icon)
	btn:SetDurationCooldown(cd)
	btn:SetDurationText(timer, GetDurationTextOptions())
	btn:SetApplicationCount(stack)
	local wantDispel = (not isCC) and (db.auraDispelBorder ~= false)
	if wantDispel then
		btn:AddDispelTypeTexture(dispelBorder, DISPEL_BORDER_OPTS)
	end

	btnMeta[btn] = {
		kind = kind,
		isCC = isCC,
		baseBorder = baseBorder,
		icon = icon,
		timerHolder = timerHolder,
		timer = timer,
		stack = stack,
		dispelBorder = dispelBorder,
		dispelBound = wantDispel,
	}
end

local function MakeInitializer(kind)
	return function(btn)
		InitAuraButton(btn, kind)
	end
end

local INIT_CC = MakeInitializer("cc")
local INIT_DEBUFF = MakeInitializer("debuff")
local INIT_BUFF = MakeInitializer("buff")

local function RestyleContainerButtons(container)
	if not container then return true end
	if AurasAreSecret() then
		state.pendingRestyle = true
		return false
	end
	local db = ns.db or ns.DEFAULTS
	local timerSz = ns.Clamp(db.auraTimerSize or 10, 7, 16)
	local stackSz = ns.Clamp(db.auraStackSize or 9, 7, 16)
	local showTimers = (db.auraShowTimers ~= false)
	local wantDispelGlobal = (db.auraDispelBorder ~= false)

	for g = 1, #GROUP_KEYS do
		local gKey = GROUP_KEYS[g]
		if container:HasAuraGroup(gKey) then
			local count = container:GetAuraGroupFrameCount(gKey)
			for i = 1, count do
				local btn = container:GetAuraGroupFrame(gKey, i)
				if btn then
					if btn.CanBeAccessedInContext and not btn:CanBeAccessedInContext() then
						state.pendingRestyle = true
						return false
					end
					local m = btnMeta[btn]
					if m then
						local w, h = GetIconDims(db, m.isCC)
						btn:SetSize(w, h)
						if m.baseBorder then ApplyBaseBorderColor(m.baseBorder, m.kind, db) end
						ApplyIconTexCoord(m.icon, w, h)
						m.timerHolder:SetShown(showTimers)
						ns.ApplyFont(m.timer, db.font, timerSz, db.fontOutline, true)
						ns.ApplyFont(m.stack, db.font, stackSz, "OUTLINE", true)
						local wantDispel = (not m.isCC) and wantDispelGlobal
						if m.dispelBound ~= wantDispel then
							btn:ClearDispelTypeTextures()
							if wantDispel then
								btn:AddDispelTypeTexture(m.dispelBorder, DISPEL_BORDER_OPTS)
							else
								m.dispelBorder:Hide()
							end
							m.dispelBound = wantDispel
						end
					end
				end
			end
		end
	end
	return true
end

---------------------------------------------------------------------------
-- Container Construction & Configuration
---------------------------------------------------------------------------
local function ComputeGroupLayouts(db)
	local aw, ah = GetIconDims(db, false)
	local ccW, ccH = GetIconDims(db, true)
	local gap = ns.Clamp(db.auraSpacing or 3, 1, 10)
	local rowGap = gap + 2
	return {
		cc = { elementSpacing = gap, lineSpacing = rowGap, groupSpacing = gap + 2, groupLineSpacing = rowGap, forceNewLine = false, elementWidth = ccW, elementHeight = ccH, layoutIndex = 1 },
		debuffs = { elementSpacing = gap, lineSpacing = rowGap, groupSpacing = gap + 2, groupLineSpacing = rowGap, forceNewLine = false, elementWidth = aw, elementHeight = ah, layoutIndex = 2 },
		extra = { elementSpacing = gap, lineSpacing = rowGap, groupSpacing = gap + 2, groupLineSpacing = rowGap, forceNewLine = false, elementWidth = aw, elementHeight = ah, layoutIndex = 3 },
		buffs = { elementSpacing = gap, lineSpacing = rowGap, groupSpacing = gap + 2, groupLineSpacing = rowGap, forceNewLine = true, elementWidth = aw, elementHeight = ah, layoutIndex = 4 },
		impbuffs = { elementSpacing = gap, lineSpacing = rowGap, groupSpacing = gap + 2, groupLineSpacing = rowGap, forceNewLine = true, elementWidth = aw, elementHeight = ah, layoutIndex = 5 },
	}
end

local function EnsureAuraContainer(overlay)
	if overlay.auraContainer then return overlay.auraContainer end
	if not (overlay.auraHolder and AuraContainerSortMethod and AuraContainerSortDirection and AnchorUtil) then
		return nil
	end

	local ok, c = pcall(CreateFrame, "AuraContainer", nil, overlay.auraHolder, "CustomAuraContainerTemplate")
	if not (ok and c) then return nil end

	SafeDisableMouse(c)
	if c.SetEditModePreviewEnabled then
		c:SetEditModePreviewEnabled(false)
	end
	c:SetEnabled(false)
	c:Hide()

	local db = ns.db or ns.DEFAULTS
	local layouts = ComputeGroupLayouts(db)
	EnsureSpellFilterMaps()

	c:AddAuraGroup("cc", "HARMFUL|CROWD_CONTROL|INCLUDE_NAME_PLATE_ONLY", {
		maxFrameCount = math.max(1, math.min(6, db.auraMaxDebuffs or 6)),
		initializeFrame = INIT_CC,
		candidateFilters = BuildCandidateFilters(nil, state.blIDs),
		sortMethod = AuraContainerSortMethod.Expiration,
		sortDirection = AuraContainerSortDirection.Normal,
		layout = layouts.cc,
	})

	c:AddAuraGroup("debuffs", "HARMFUL|PLAYER|!CROWD_CONTROL|INCLUDE_NAME_PLATE_ONLY", {
		maxFrameCount = math.max(1, db.auraMaxDebuffs or 6),
		initializeFrame = INIT_DEBUFF,
		candidateFilters = BuildCandidateFilters(nil, state.blIDs),
		sortMethod = AuraContainerSortMethod.Expiration,
		sortDirection = AuraContainerSortDirection.Normal,
		layout = layouts.debuffs,
	})

	c:AddAuraGroup("buffs", "HELPFUL|RAID_PLAYER_DISPELLABLE|INCLUDE_NAME_PLATE_ONLY", {
		maxFrameCount = math.max(1, db.auraMaxBuffs or 4),
		initializeFrame = INIT_BUFF,
		candidateFilters = BuildCandidateFilters(nil, state.blIDs),
		sortMethod = AuraContainerSortMethod.ImportantOnly,
		sortDirection = AuraContainerSortDirection.Normal,
		layout = layouts.buffs,
	})

	local meta = {
		configVersion = 0,
		styleVersion = state.configVersion,
		isFriend = nil,
		maxLineW = 0,
	}
	overlay.auraContainer = c
	overlay.auraMeta = meta
	state.containers[c] = meta
	return c
end

local function ApplyContainerAnchorAndFlow(c, holder, db, maxLineW)
	local anchor = db.auraAnchor or "top_center"
	local growth = db.auraGrowth or "center"
	local isBottom = (anchor == "bottom")

	c:ClearAllPoints()
	if isBottom then
		if growth == "right" then
			c:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, 0)
		elseif growth == "left" then
			c:SetPoint("TOPRIGHT", holder, "BOTTOMRIGHT", 0, 0)
		else
			c:SetPoint("TOP", holder, "BOTTOM", 0, 0)
		end
	elseif anchor == "top_left" then
		c:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, 0)
	elseif anchor == "top_right" then
		c:SetPoint("BOTTOMRIGHT", holder, "TOPRIGHT", 0, 0)
	else
		if growth == "right" then
			c:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, 0)
		elseif growth == "left" then
			c:SetPoint("BOTTOMRIGHT", holder, "TOPRIGHT", 0, 0)
		else
			c:SetPoint("BOTTOM", holder, "TOP", 0, 0)
		end
	end

	local hDir = (growth == "left") and AnchorUtil.FlowDirection.Left or AnchorUtil.FlowDirection.Right
	local vDir = isBottom and AnchorUtil.FlowDirection.Down or AnchorUtil.FlowDirection.Up
	local flowAnchor
	if isBottom then
		flowAnchor = (growth == "left") and "TOPRIGHT" or "TOPLEFT"
	else
		flowAnchor = (growth == "left") and "BOTTOMRIGHT" or "BOTTOMLEFT"
	end

	c:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal)
	c:SetFlowLayoutAnchorPoint(flowAnchor)
	c:SetFlowLayoutGrowthDirection(hDir, vDir)
	c:SetFlowLayoutMaximumLineSize(math.max(maxLineW or 148, 100))
end

local function ConfigureContainerGroups(c, db, isFriend)
	EnsureSpellFilterMaps()
	local layouts = ComputeGroupLayouts(db)
	local maxDebuffs = ns.Clamp(db.auraMaxDebuffs or 6, 0, 12)
	local maxBuffs = ns.Clamp(db.auraMaxBuffs or 4, 0, 10)
	local blFilter = BuildCandidateFilters(nil, state.blIDs)

	-- 1. Crowd Control (enemy only)
	local wantCC = (not isFriend) and (db.auraShowCC == true) and (maxDebuffs > 0)
	c:SetAuraGroupEnabled("cc", wantCC)
	if wantCC then
		c:SetAuraGroupMaxFrameCount("cc", math.min(maxDebuffs, 6))
		c:SetAuraGroupCandidateFilters("cc", blFilter)
		c:SetAuraGroupLayout("cc", layouts.cc)
	end

	-- 2. Primary Debuffs (player debuffs on enemies, or all debuffs on friendly health bars)
	local wantDebuffs = (maxDebuffs > 0) and (isFriend and (db.auraShowFriendlyDebuffs == true) or ((not isFriend) and (db.auraShowPlayerDebuffs ~= false)))
	local debuffFilter
	if isFriend then
		debuffFilter = "HARMFUL|INCLUDE_NAME_PLATE_ONLY"
	elseif wantCC then
		debuffFilter = "HARMFUL|PLAYER|!CROWD_CONTROL|INCLUDE_NAME_PLATE_ONLY"
	else
		debuffFilter = "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY"
	end
	c:SetAuraGroupFilterString("debuffs", debuffFilter)
	c:SetAuraGroupEnabled("debuffs", wantDebuffs)
	if wantDebuffs then
		c:SetAuraGroupMaxFrameCount("debuffs", maxDebuffs)
		c:SetAuraGroupCandidateFilters("debuffs", blFilter)
		c:SetAuraGroupLayout("debuffs", layouts.debuffs)
	end

	-- 3. Whitelist Extra non-player debuffs (lazy group creation so zero extra buttons unless used)
	local wantExtra = (not isFriend) and state.hasWL and (maxDebuffs > 0)
	if wantExtra then
		local extraFilter
		if wantDebuffs then
			extraFilter = wantCC and "HARMFUL|!PLAYER|!CROWD_CONTROL|INCLUDE_NAME_PLATE_ONLY" or "HARMFUL|!PLAYER|INCLUDE_NAME_PLATE_ONLY"
		else
			extraFilter = wantCC and "HARMFUL|!CROWD_CONTROL|INCLUDE_NAME_PLATE_ONLY" or "HARMFUL|INCLUDE_NAME_PLATE_ONLY"
		end
		local wlFilter = BuildCandidateFilters(state.wlIDs, state.blIDs)
		if not c:HasAuraGroup("extra") then
			c:AddAuraGroup("extra", extraFilter, {
				maxFrameCount = maxDebuffs,
				initializeFrame = INIT_DEBUFF,
				candidateFilters = wlFilter,
				sortMethod = AuraContainerSortMethod.Expiration,
				sortDirection = AuraContainerSortDirection.Normal,
				layout = layouts.extra,
			})
		else
			c:SetAuraGroupFilterString("extra", extraFilter)
			c:SetAuraGroupMaxFrameCount("extra", maxDebuffs)
			c:SetAuraGroupCandidateFilters("extra", wlFilter)
			c:SetAuraGroupLayout("extra", layouts.extra)
			c:SetAuraGroupEnabled("extra", true)
		end
	elseif c:HasAuraGroup("extra") then
		c:SetAuraGroupEnabled("extra", false)
	end

	-- 4 & 5. Row 2 Enemy Buffs (Stealable / Purgeable + Important)
	local wantSteal = (not isFriend) and (maxBuffs > 0) and (db.auraShowStealable ~= false)
	local wantImp = (not isFriend) and (maxBuffs > 0) and (db.auraShowImportantBuffs == true)

	if wantSteal and wantImp then
		c:SetAuraGroupFilterString("buffs", "HELPFUL|RAID_PLAYER_DISPELLABLE|INCLUDE_NAME_PLATE_ONLY")
		c:SetAuraGroupMaxFrameCount("buffs", maxBuffs)
		c:SetAuraGroupCandidateFilters("buffs", blFilter)
		c:SetAuraGroupLayout("buffs", layouts.buffs)
		c:SetAuraGroupEnabled("buffs", true)

		if not c:HasAuraGroup("impbuffs") then
			c:AddAuraGroup("impbuffs", "HELPFUL|IMPORTANT|!RAID_PLAYER_DISPELLABLE|INCLUDE_NAME_PLATE_ONLY", {
				maxFrameCount = maxBuffs,
				initializeFrame = INIT_BUFF,
				candidateFilters = blFilter,
				sortMethod = AuraContainerSortMethod.ImportantOnly,
				sortDirection = AuraContainerSortDirection.Normal,
				layout = layouts.impbuffs,
			})
		else
			c:SetAuraGroupFilterString("impbuffs", "HELPFUL|IMPORTANT|!RAID_PLAYER_DISPELLABLE|INCLUDE_NAME_PLATE_ONLY")
			c:SetAuraGroupMaxFrameCount("impbuffs", maxBuffs)
			c:SetAuraGroupCandidateFilters("impbuffs", blFilter)
			c:SetAuraGroupLayout("impbuffs", layouts.impbuffs)
			c:SetAuraGroupEnabled("impbuffs", true)
		end
	elseif wantSteal or wantImp then
		local bFilter = wantSteal and "HELPFUL|RAID_PLAYER_DISPELLABLE|INCLUDE_NAME_PLATE_ONLY" or "HELPFUL|IMPORTANT|INCLUDE_NAME_PLATE_ONLY"
		c:SetAuraGroupFilterString("buffs", bFilter)
		c:SetAuraGroupMaxFrameCount("buffs", maxBuffs)
		c:SetAuraGroupCandidateFilters("buffs", blFilter)
		c:SetAuraGroupLayout("buffs", layouts.buffs)
		c:SetAuraGroupEnabled("buffs", true)
		if c:HasAuraGroup("impbuffs") then
			c:SetAuraGroupEnabled("impbuffs", false)
		end
	else
		c:SetAuraGroupEnabled("buffs", false)
		if c:HasAuraGroup("impbuffs") then
			c:SetAuraGroupEnabled("impbuffs", false)
		end
	end
end

---------------------------------------------------------------------------
-- Public Plate Aura API
---------------------------------------------------------------------------
function ns.InitPlateAuras(overlay)
	if not overlay then return end
	EnsureAuraContainer(overlay)
end

function ns.FlushPendingAuraStyles()
	if not state.pendingRestyle or AurasAreSecret() then return end
	local allDone = true
	for container, meta in pairs(state.containers) do
		if RestyleContainerButtons(container) then
			if type(meta) == "table" then
				meta.styleVersion = state.configVersion
			end
		else
			allDone = false
		end
	end
	state.pendingRestyle = not allDone
end

function ns.InvalidateAuraConfig()
	state.configVersion = state.configVersion + 1
	state.pendingRestyle = true
	if not AurasAreSecret() then
		ns.FlushPendingAuraStyles()
	end
end

function ns.ClearPlateAuras(overlay)
	local c = overlay and overlay.auraContainer
	if not c then return end
	c:SetEnabled(false)
	c:SetUnit("none")
	c:Hide()
end

function ns.UpdatePlateAuras(overlay, unit, isFriend)
	local db = ns.db
	if not (overlay and db and db.aurasEnabled and unit and not overlay.nameOnly and not overlay.hiddenUnit) then
		ns.ClearPlateAuras(overlay)
		return
	end
	if isFriend and not db.auraShowFriendlyDebuffs then
		ns.ClearPlateAuras(overlay)
		return
	end

	local c = EnsureAuraContainer(overlay)
	if not c then return end
	local meta = overlay.auraMeta
	local maxLineW = math.max(overlay.baseW or 148, 120)
	local friendFlag = (isFriend == true)

	local configChanged = (meta.configVersion ~= state.configVersion)
	local layoutChanged = configChanged or (meta.maxLineW ~= maxLineW)
	local groupChanged = configChanged or (meta.isFriend ~= friendFlag)

	if layoutChanged then
		ApplyContainerAnchorAndFlow(c, overlay.auraHolder, db, maxLineW)
		meta.maxLineW = maxLineW
	end
	if groupChanged then
		ConfigureContainerGroups(c, db, friendFlag)
		meta.isFriend = friendFlag
	end
	if configChanged then
		meta.configVersion = state.configVersion
	end
	if meta.styleVersion ~= state.configVersion then
		if RestyleContainerButtons(c) then
			meta.styleVersion = state.configVersion
		end
	end

	c:SetUnit(unit)
	c:SetEnabled(true)
	c:Show()
end
