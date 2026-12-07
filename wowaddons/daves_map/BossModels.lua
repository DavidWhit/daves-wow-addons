-- daves_map / BossModels.lua
-- Owns dungeon/raid boss creature lookup, Blizzard Dungeon Journal (EJ_*/C_EncounterJournal) runtime
-- fallback, throttled 2D circular portrait resolution (PlayerModel probe -> SetPortraitTextureFromCreatureDisplayID),
-- and the toggleable inline 3D Boss Model card embedded inside the Dungeon tab boss list.

local _, ns = ...

local INLINE_CARD_H = 204
local INLINE_STAGE_TOP = 4
local INLINE_STAGE_BOT = 28
local INLINE_LEFT_INSET = 12
local PROBE_TIMEOUT = 0.22
local PROBE_SYNC_CAP = 6
local PORTRAIT_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

ns.BOSS_MODEL_ROW_H = INLINE_CARD_H

local state = {
	displayCache = {},      -- [npcID] = displayID (> 0) or 0 (known miss)
	probeQueue = {},        -- FIFO array of pending npcIDs
	probeQueued = {},       -- [npcID] = true
	probeHead = 1,
	probeTail = 0,
	probeCurrent = nil,
	probeDeadline = 0,
	probeFrame = nil,
	refreshPending = false,
	ejInstCache = {},       -- [cacheKey] = ejInfo table or false
	ejEncCache = {},        -- [ejID] = { byNorm = { [normName] = encInfo }, list = {...} }
	ejTierIndexed = false,
	ejByNormName = {},      -- [normName] = ejID
	instByNorm = nil,       -- lazy map from normalized instance name -> instID
	instResolveCache = {},  -- [normDungName] = instID or false
	bossNpcCache = {},      -- [cacheKey] = nids array or false
	bossByInstNorm = nil,   -- [instID] = { [normBossName] = nids }
	bossGlobalNorm = nil,   -- [normBossName] = nids
	inlineCard = nil,
	listHooked = false,
	mapHideHooked = false,
	loadedKey = nil,
	loadSeq = 0,
	hasLoadedModel = false,
	modelPendingLoad = false,
	curInfo = nil,
	curCreatures = {},      -- array of { npcID, displayID, name, iconImage }
	curIndex = 1,
	cam = {
		facing = 0.28,
		scale = 1.15,
		panY = 0,
		panZ = 0,
		dragMode = nil,
		startX = 0,
		startY = 0,
		startFacing = 0,
		startPanY = 0,
		startPanZ = 0,
	},
}

---------------------------------------------------------------------------
-- Pure Helpers & Instance / Creature Lookups (Zero Side Effects)
---------------------------------------------------------------------------
local function Norm(s)
	if type(s) ~= "string" then return "" end
	return s:lower():gsub("^the ", ""):gsub("[^%w]+", "")
end

local function SafeNum(v)
	return (type(v) == "number" and not issecretvalue(v)) and v or nil
end

local function SafeStr(v)
	return (type(v) == "string" and not issecretvalue(v) and v ~= "") and v or nil
end

local function SafeIcon(v)
	local n = SafeNum(v)
	if n and n > 0 then return n end
	return SafeStr(v)
end

local function BuildInstanceNameIndex()
	if state.instByNorm then return state.instByNorm end
	local idx = {}
	local places = ns.OM and ns.OM.MapPlaces
	if places then
		for _, g in ipairs(places.instances or {}) do
			for _, inst in ipairs(g[4] or {}) do
				local id = inst[1]
				if id and id > 0 and inst[2] then
					local k = Norm(inst[2])
					if k ~= "" and not idx[k] then idx[k] = id end
					local base = inst[2]:match("^([^%-:]+)")
					if base then
						local bk = Norm(base)
						if bk ~= "" and not idx[bk] then idx[bk] = id end
					end
				end
			end
		end
		for _, inst in ipairs(places.unplaced or {}) do
			local id = inst[1]
			if id and id > 0 and inst[2] then
				local k = Norm(inst[2])
				if k ~= "" and not idx[k] then idx[k] = id end
			end
		end
	end
	state.instByNorm = idx
	return idx
end

local function ResolveInstID(instID, dungName)
	local id = SafeNum(instID)
	if id and id > 0 then return id end
	local nk = Norm(dungName)
	if nk == "" then return nil end
	local cached = state.instResolveCache[nk]
	if cached ~= nil then return cached or nil end
	local idx = BuildInstanceNameIndex()
	local found = idx[nk]
	if not found then
		if nk == "stockade" or nk == "stockades" then
			found = idx["stormwindstockade"] or 34
		elseif nk == "templeofatalhakkar" then
			found = idx["sunkentemple"] or 109
		else
			for k, v in pairs(idx) do
				if k:find(nk, 1, true) or nk:find(k, 1, true) then
					found = v
					break
				end
			end
		end
	end
	state.instResolveCache[nk] = found or false
	return found
end

local function EnsureBossNpcIndex()
	if state.bossByInstNorm then return end
	local D = ns.DATA
	local byInst, global = {}, {}
	if D and D.bossNpc then
		for id, tbl in pairs(D.bossNpc) do
			local normTbl = {}
			byInst[id] = normTbl
			for bName, nids in pairs(tbl) do
				local nk = Norm(bName)
				if nk ~= "" then
					if not normTbl[nk] then normTbl[nk] = nids end
					if not global[nk] then global[nk] = nids end
				end
			end
		end
	end
	state.bossByInstNorm = byInst
	state.bossGlobalNorm = global
end

function ns.BossCreatureName(npcID, fallback)
	local D = ns.DATA
	local id = SafeNum(npcID)
	if D and D.bossNpcName and id and D.bossNpcName[id] then
		return D.bossNpcName[id]
	end
	return fallback or (id and ("Creature #" .. tostring(id)) or "Unknown")
end

function ns.BossCreatureIDs(instID, dungName, bossName)
	local D = ns.DATA
	local bName = SafeStr(bossName)
	if not (D and D.bossNpc and bName) then
		return nil
	end
	local id = ResolveInstID(instID, dungName)
	local key = tostring(id or 0) .. ":" .. bName
	local cached = state.bossNpcCache[key]
	if cached ~= nil then return cached or nil end
	local instTbl = id and D.bossNpc[id]
	local found = instTbl and instTbl[bName] or nil
	if not found then
		EnsureBossNpcIndex()
		local want = Norm(bName)
		local normTbl = id and state.bossByInstNorm[id]
		found = (normTbl and normTbl[want]) or state.bossGlobalNorm[want] or nil
	end
	state.bossNpcCache[key] = found or false
	return found
end

---------------------------------------------------------------------------
-- Blizzard Dungeon Journal Runtime Fallback (EJ_* / C_EncounterJournal)
---------------------------------------------------------------------------
local function IndexEJTiers()
	if state.ejTierIndexed then return end
	state.ejTierIndexed = true
	if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex) then return end
	if EncounterJournal and EncounterJournal:IsShown() then
		-- Never mutate live EncounterJournal selection while the player has it open.
		state.ejTierIndexed = false
		return
	end
	local okT, numTiers = pcall(EJ_GetNumTiers)
	numTiers = okT and SafeNum(numTiers) or 0
	if numTiers <= 0 then return end
	local origTier = EJ_GetCurrentTier and select(2, pcall(EJ_GetCurrentTier)) or nil
	for t = 1, math.min(numTiers, 12) do
		if pcall(EJ_SelectTier, t) then
			for _, isRaid in ipairs({ false, true }) do
				for idx = 1, 60 do
					local okI, ejID, name = pcall(EJ_GetInstanceByIndex, idx, isRaid)
					ejID = okI and SafeNum(ejID) or nil
					name = okI and SafeStr(name) or nil
					if not ejID then break end
					if name then
						local nk = Norm(name)
						if nk ~= "" and not state.ejByNormName[nk] then
							state.ejByNormName[nk] = ejID
						end
					end
				end
			end
		end
	end
	if SafeNum(origTier) then pcall(EJ_SelectTier, origTier) end
end

function ns.EJInstanceForDungeon(instID, dungName)
	if not (EJ_GetInstanceInfo or (C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap)) then
		return nil
	end
	local id = ResolveInstID(instID, dungName)
	local key = tostring(id or 0) .. ":" .. Norm(dungName)
	local cached = state.ejInstCache[key]
	if cached ~= nil then return cached or nil end

	local ejBusy = (EncounterJournal and EncounterJournal:IsShown()) == true
	local ejID
	if id and C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap then
		local ok, found = pcall(C_EncounterJournal.GetInstanceForGameMap, id)
		ejID = ok and SafeNum(found) or nil
		if ejID == 0 then ejID = nil end
	end
	if not ejID and dungName then
		IndexEJTiers()
		local nk = Norm(dungName)
		ejID = state.ejByNormName[nk]
		if not ejID and nk == "stormwindstockade" then
			ejID = state.ejByNormName["stockade"] or state.ejByNormName["stockades"]
		end
	end
	if not ejID or not EJ_GetInstanceInfo then
		if not EJ_GetInstanceInfo or (not ejBusy and (not dungName or state.ejTierIndexed)) then
			state.ejInstCache[key] = false
		end
		return nil
	end
	local ok, name, desc, bgImage, buttonImage1, loreImage, buttonImage2, dungeonAreaMapID = pcall(EJ_GetInstanceInfo, ejID)
	if not ok or not SafeStr(name) then
		if not ejBusy then state.ejInstCache[key] = false end
		return nil
	end
	local rec = {
		ejID = ejID,
		name = name,
		description = SafeStr(desc),
		bgImage = bgImage,
		buttonImage1 = buttonImage1,
		loreImage = loreImage,
		buttonImage2 = buttonImage2,
		dungeonAreaMapID = SafeNum(dungeonAreaMapID),
	}
	state.ejInstCache[key] = rec
	return rec
end

local function LoadEJEncounters(ejID)
	if not ejID then return nil end
	local cached = state.ejEncCache[ejID]
	if cached ~= nil then return cached or nil end
	if not (EJ_GetEncounterInfoByIndex and EJ_GetCreatureInfo) then
		state.ejEncCache[ejID] = false
		return nil
	end
	local ejShown = (EncounterJournal and EncounterJournal:IsShown()) == true
	local selected = false
	local origInst
	local ok1, n1, _, id1 = pcall(EJ_GetEncounterInfoByIndex, 1, ejID)
	if not (ok1 and SafeStr(n1) and SafeNum(id1)) then
		if ejShown then
			return nil
		end
		if EJ_SelectInstance then
			origInst = EncounterJournal and SafeNum(EncounterJournal.instanceID) or nil
			if pcall(EJ_SelectInstance, ejID) then
				selected = true
			end
		end
	end
	local byNorm, list = {}, {}
	for idx = 1, 40 do
		local ok, name, desc, encID = pcall(EJ_GetEncounterInfoByIndex, idx, ejID)
		name = ok and SafeStr(name) or nil
		encID = ok and SafeNum(encID) or nil
		if not (name and encID) then break end
		local creatures = {}
		for ci = 1, 8 do
			local okC, _, cName, cDesc, dispID, iconImg = pcall(EJ_GetCreatureInfo, ci, encID)
			dispID = okC and SafeNum(dispID) or nil
			iconImg = okC and SafeIcon(iconImg) or nil
			if not okC or (not dispID and not iconImg and not SafeStr(cName)) then break end
			creatures[#creatures + 1] = {
				name = SafeStr(cName) or name,
				description = SafeStr(cDesc),
				displayID = (dispID and dispID > 0) and dispID or nil,
				iconImage = iconImg,
			}
		end
		local entry = {
			encounterID = encID,
			name = name,
			description = SafeStr(desc),
			displayID = creatures[1] and creatures[1].displayID or nil,
			iconImage = creatures[1] and creatures[1].iconImage or nil,
			creatures = creatures,
		}
		list[#list + 1] = entry
		local nk = Norm(name)
		if nk ~= "" and not byNorm[nk] then byNorm[nk] = entry end
	end
	if selected and origInst and origInst > 0 and origInst ~= ejID then
		pcall(EJ_SelectInstance, origInst)
	end
	if #list == 0 then
		state.ejEncCache[ejID] = false
		return nil
	end
	local pack = { byNorm = byNorm, list = list }
	state.ejEncCache[ejID] = pack
	return pack
end

function ns.EJEncounterForBoss(instID, dungName, bossName)
	local inst = ns.EJInstanceForDungeon(instID, dungName)
	if not (inst and bossName) then return nil end
	local pack = LoadEJEncounters(inst.ejID)
	if not pack then return nil end
	local want = Norm(bossName)
	if pack.byNorm[want] then return pack.byNorm[want] end
	for k, entry in pairs(pack.byNorm) do
		if k ~= "" and want ~= "" and (k:find(want, 1, true) or want:find(k, 1, true)) then
			return entry
		end
	end
	return nil
end

function ns.GetCachedBossDisplayID(instID, dungName, bossName)
	local ej = ns.EJEncounterForBoss(instID, dungName, bossName)
	if ej and (ej.displayID or ej.iconImage) then
		return ej.displayID, ej.iconImage, nil
	end
	local nids = ns.BossCreatureIDs(instID, dungName, bossName)
	local primary = nids and nids[1] or nil
	if primary then
		local cached = state.displayCache[primary]
		if cached and cached > 0 then
			return cached, nil, primary
		end
	end
	return nil, nil, primary
end

---------------------------------------------------------------------------
-- Throttled Hidden 1x1 PlayerModel Probe (Resolves npcID -> displayID)
---------------------------------------------------------------------------
local function NotifyPortraitResolved()
	if state.refreshPending then return end
	state.refreshPending = true
	C_Timer.After(0.05, function()
		state.refreshPending = false
		if ns.RedrawDungeonBossPins then ns.RedrawDungeonBossPins() end
		if ns.PanelUI and ns.PanelUI.panel and ns.PanelUI.panel:IsVisible() and ns.LayoutPanelRows then
			ns.LayoutPanelRows()
		end
	end)
end

local function FinishProbeItem(npcID, dispID)
	if not npcID then return end
	local valid = SafeNum(dispID)
	if valid and valid > 0 then
		if state.displayCache[npcID] ~= valid then
			state.displayCache[npcID] = valid
			NotifyPortraitResolved()
		end
	elseif state.displayCache[npcID] == nil then
		state.displayCache[npcID] = 0
	end
	state.probeQueued[npcID] = nil
	state.probeCurrent = nil
end

local function AdvanceProbeQueue()
	local probe = state.probeFrame
	if not probe then return end
	local syncDone = 0
	while not state.probeCurrent and state.probeHead <= state.probeTail do
		local npcID = state.probeQueue[state.probeHead]
		state.probeQueue[state.probeHead] = nil
		state.probeHead = state.probeHead + 1
		if npcID and state.displayCache[npcID] == nil then
			probe:ClearModel()
			local ok = pcall(probe.SetCreature, probe, npcID)
			if not ok then
				state.displayCache[npcID] = 0
				state.probeQueued[npcID] = nil
			else
				local okD, dispID = pcall(probe.GetDisplayInfo, probe)
				dispID = okD and SafeNum(dispID) or nil
				if dispID and dispID > 0 then
					FinishProbeItem(npcID, dispID)
					syncDone = syncDone + 1
					if syncDone >= PROBE_SYNC_CAP then
						return
					end
				else
					state.probeCurrent = npcID
					state.probeDeadline = GetTime() + PROBE_TIMEOUT
					return
				end
			end
		else
			if npcID then state.probeQueued[npcID] = nil end
		end
	end
	if not state.probeCurrent and state.probeHead > state.probeTail then
		wipe(state.probeQueue)
		state.probeHead, state.probeTail = 1, 0
		probe:ClearModel()
		probe:Hide()
	end
end

local function EnsureProbeFrame()
	if state.probeFrame then return state.probeFrame end
	local p = CreateFrame("PlayerModel", nil, UIParent)
	p:SetSize(1, 1)
	p:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -10, -10)
	p:SetAlpha(0)
	p:EnableMouse(false)
	if p.SetKeepModelOnHide then p:SetKeepModelOnHide(false) end
	p:SetScript("OnModelLoaded", function(self)
		local cur = state.probeCurrent
		if not cur then return end
		local okD, dispID = pcall(self.GetDisplayInfo, self)
		dispID = okD and SafeNum(dispID) or nil
		if dispID and dispID > 0 then
			FinishProbeItem(cur, dispID)
			AdvanceProbeQueue()
		end
	end)
	p:SetScript("OnUpdate", function(self)
		local cur = state.probeCurrent
		if cur then
			local okD, dispID = pcall(self.GetDisplayInfo, self)
			dispID = okD and SafeNum(dispID) or nil
			if dispID and dispID > 0 then
				FinishProbeItem(cur, dispID)
				AdvanceProbeQueue()
			elseif GetTime() >= state.probeDeadline then
				FinishProbeItem(cur, 0)
				AdvanceProbeQueue()
			end
		else
			AdvanceProbeQueue()
		end
	end)
	p:Hide()
	state.probeFrame = p
	return p
end

function ns.QueueBossPortrait(npcID)
	local id = SafeNum(npcID)
	if not id or id <= 0 then return end
	if state.displayCache[id] ~= nil or state.probeQueued[id] then return end
	state.probeQueued[id] = true
	state.probeTail = state.probeTail + 1
	state.probeQueue[state.probeTail] = id
	local probe = EnsureProbeFrame()
	if not probe:IsShown() then
		probe:Show()
	end
end

---------------------------------------------------------------------------
-- 2D Circular Boss Portrait Painter (Map Pins & Dungeon Tab Boss Rows)
---------------------------------------------------------------------------
function ns.PaintBossFallbackIcon(tex, isRare)
	if not tex then return end
	tex:SetTexCoord(0, 1, 0, 1)
	tex:SetVertexColor(1, 1, 1, 1)
	tex:SetDesaturated(false)
	tex:SetAlpha(1)
	if isRare then
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("VignetteKillElite") then
			tex:SetAtlas("VignetteKillElite")
			tex:SetVertexColor(0.55, 0.90, 1, 1)
		else
			tex:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
			tex:SetVertexColor(0.55, 0.90, 1, 1)
		end
	else
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("DungeonSkull") then
			tex:SetAtlas("DungeonSkull")
		else
			tex:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
		end
	end
end

function ns.PaintBossPortrait(tex, instID, dungName, bossName, isRare, requestLoad, portraitOnly)
	if not tex then return "fallback" end
	local dispID, iconImg, primaryNpcID = ns.GetCachedBossDisplayID(instID, dungName, bossName)
	local safeIcon = SafeIcon(iconImg)
	tex:SetTexCoord(0, 1, 0, 1)
	tex:SetVertexColor(1, 1, 1, 1)
	tex:SetDesaturated(false)
	tex:SetAlpha(1)
	if dispID and dispID > 0 and SetPortraitTextureFromCreatureDisplayID then
		local ok = pcall(SetPortraitTextureFromCreatureDisplayID, tex, dispID)
		if ok then
			return "portrait"
		end
	end
	if safeIcon then
		tex:SetTexture(safeIcon)
		return "icon"
	end
	if requestLoad == true and primaryNpcID then
		ns.QueueBossPortrait(primaryNpcID)
	end
	if portraitOnly then
		return "fallback"
	end
	ns.PaintBossFallbackIcon(tex, isRare)
	return "fallback"
end

function ns.BossPortraitMaskFile()
	return PORTRAIT_MASK
end

---------------------------------------------------------------------------
-- Interactive Inline 3D Boss Model Card (Embedded in Dungeon Tab List)
---------------------------------------------------------------------------
local function ApplyCamera(model)
	if not model then return end
	local c = state.cam
	if model.SetPortraitZoom then pcall(model.SetPortraitZoom, model, 0) end
	if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, c.scale) end
	if model.RefreshCamera then pcall(model.RefreshCamera, model) end
	if model.SetPosition then pcall(model.SetPosition, model, 0, c.panY, c.panZ) end
	if model.SetFacing then pcall(model.SetFacing, model, c.facing) end
end

local function ResetCamera(model)
	local c = state.cam
	c.facing = 0.28
	c.scale = 1.15
	c.panY = 0
	c.panZ = 0
	ApplyCamera(model)
end

local function AdjustZoom(model, delta)
	if not (model and delta and delta ~= 0) then return end
	local c = state.cam
	c.scale = math.max(0.45, math.min(2.4, c.scale - delta * 0.14))
	if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, c.scale) end
	if model.RefreshCamera then pcall(model.RefreshCamera, model) end
	if model.SetPosition then pcall(model.SetPosition, model, 0, c.panY, c.panZ) end
	if model.SetFacing then pcall(model.SetFacing, model, c.facing) end
end

local function SyncModelViewport(f, hostW)
	if not (f and f.stage and f.model) then return end
	local listParent = f:GetParent()
	local minBase = listParent and ((SafeNum(listParent:GetFrameLevel()) or 2) + 4) or 6
	local curBase = SafeNum(f:GetFrameLevel()) or 2
	if curBase < minBase then
		local baseLvl = math.min(9984, minBase)
		f:SetFrameLevel(baseLvl)
		f.stage:SetFrameLevel(baseLvl + 1)
		if f.clipNotice then f.clipNotice:SetFrameLevel(baseLvl + 2) end
		if f.switchBar then f.switchBar:SetFrameLevel(baseLvl + 4) end
	end
	local multi = #state.curCreatures > 1
	local uiScale = SafeNum(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
	local stageScale = SafeNum(f.stage:GetEffectiveScale()) or uiScale
	local relScale = (uiScale > 0 and stageScale > 0) and (stageScale / uiScale) or 1
	if math.abs((SafeNum(f.model:GetScale()) or 1) - relScale) > 0.001 then
		f.model:SetScale(relScale)
	end
	local strata = (f.stage.GetFrameStrata and f.stage:GetFrameStrata()) or "MEDIUM"
	if f.model:GetFrameStrata() ~= strata then
		f.model:SetFrameStrata(strata)
	end
	local stageLvl = SafeNum(f.stage:GetFrameLevel()) or 2
	local wantLvl = math.min(9990, stageLvl + 1)
	if f.model:GetFrameLevel() ~= wantLvl then
		f.model:SetFrameLevel(wantLvl)
	end
	local topInset = multi and 24 or 2
	local sw = SafeNum(f.stage:GetWidth()) or 0
	local sh = SafeNum(f.stage:GetHeight()) or 0
	if sw < 20 and hostW and hostW > 0 then
		sw = math.max(80, hostW - INLINE_LEFT_INSET - 12)
	end
	if sh < 20 then
		sh = INLINE_CARD_H - INLINE_STAGE_TOP - INLINE_STAGE_BOT
	end
	f.model:ClearAllPoints()
	f.model:SetSize(math.max(40, sw - 4), math.max(40, sh - topInset - 2))
	f.model:SetPoint("TOPLEFT", f.stage, "TOPLEFT", 2, -topInset)
	f.model:SetPoint("BOTTOMRIGHT", f.stage, "BOTTOMRIGHT", -2, 2)
end

function ns.SyncBossModelViewport()
	local f = state.inlineCard
	if not (f and f.model) then return end
	if not f:IsVisible() then
		if f.model:IsShown() then f.model:Hide() end
		return
	end
	SyncModelViewport(f)
	if f.model:IsShown() and state.hasLoadedModel then
		ApplyCamera(f.model)
	end
end

local function UpdateSwitchBar(f, hostW)
	local list = state.curCreatures
	local count = #list
	local multi = count > 1
	local idx = math.max(1, math.min(count, state.curIndex or 1))
	state.curIndex = idx
	local entry = list[idx]
	f.switchBar:SetShown(multi)
	SyncModelViewport(f, hostW)
	if multi and entry then
		f.switchLabel:SetText(("%d / %d: %s"):format(idx, count, entry.name or "Boss"))
	end
end

local function ShowCurrentCreature(hostW)
	local f = state.inlineCard
	if not f then return end
	UpdateSwitchBar(f, hostW)
	local entry = state.curCreatures[state.curIndex]
	local wantDisp = entry and SafeNum(entry.displayID) or nil
	if (not wantDisp or wantDisp <= 0) and entry and entry.npcID and entry.npcID > 0 then
		local cached = SafeNum(state.displayCache[entry.npcID])
		if cached and cached > 0 then
			wantDisp = cached
			entry.displayID = cached
		end
	end
	local hasTarget = entry and ((wantDisp and wantDisp > 0 and f.model.SetDisplayInfo)
		or (entry.npcID and entry.npcID > 0 and f.model.SetCreature))
	if not f:IsVisible() then
		state.hasLoadedModel = false
		state.modelPendingLoad = hasTarget == true
		if f.model:IsShown() then f.model:Hide() end
		f.emptyText:SetShown(not hasTarget)
		return
	end
	if hasTarget then
		f.model:Show()
	end
	f.model:ClearModel()
	local c = state.cam
	c.facing = 0.28
	c.scale = 1.15
	c.panY = 0
	c.panZ = 0

	local loaded = false
	if entry then
		if wantDisp and wantDisp > 0 and f.model.SetDisplayInfo then
			loaded = pcall(f.model.SetDisplayInfo, f.model, wantDisp) == true
		end
		if not loaded and entry.npcID and entry.npcID > 0 and f.model.SetCreature then
			loaded = pcall(f.model.SetCreature, f.model, entry.npcID) == true
		end
	end

	state.hasLoadedModel = loaded == true
	state.modelPendingLoad = false
	state.loadSeq = (state.loadSeq or 0) + 1
	local seq = state.loadSeq
	f.model:SetShown(state.hasLoadedModel)
	if state.hasLoadedModel then
		ApplyCamera(f.model)
		C_Timer.After(0, function()
			if state.loadSeq ~= seq or not state.hasLoadedModel then return end
			local card = state.inlineCard
			if not (card and card:IsVisible() and card.model and card.model:IsShown()) then return end
			SyncModelViewport(card)
			local cur = state.curCreatures[state.curIndex]
			if cur then
				local hasDisp, hasFile = false, false
				if card.model.GetDisplayInfo then
					local okD, dispID = pcall(card.model.GetDisplayInfo, card.model)
					hasDisp = okD and SafeNum(dispID) ~= nil and SafeNum(dispID) > 0
				end
				if card.model.GetModelFileID then
					local okF, fid = pcall(card.model.GetModelFileID, card.model)
					hasFile = okF and SafeNum(fid) ~= nil and SafeNum(fid) > 0
				end
				if not hasDisp and not hasFile then
					local retryDisp = SafeNum(cur.displayID)
					if (not retryDisp or retryDisp <= 0) and cur.npcID and cur.npcID > 0 then
						local cached = SafeNum(state.displayCache[cur.npcID])
						if cached and cached > 0 then
							retryDisp = cached
							cur.displayID = cached
						end
					end
					if retryDisp and retryDisp > 0 and card.model.SetDisplayInfo then
						pcall(card.model.SetDisplayInfo, card.model, retryDisp)
					elseif cur.npcID and cur.npcID > 0 and card.model.SetCreature then
						pcall(card.model.SetCreature, card.model, cur.npcID)
					end
				end
			end
			ApplyCamera(card.model)
		end)
	end
	f.emptyText:SetShown(not state.hasLoadedModel)
end

local function UpdateClipPortrait(f, info)
	if not (f and f.clipPort and f.clipIcon and info) then return end
	local isRare = info.isRare == true
	local entry = state.curCreatures[state.curIndex]
	f.clipPort:SetTexCoord(0, 1, 0, 1)
	f.clipPort:SetVertexColor(1, 1, 1, 1)
	f.clipPort:SetDesaturated(false)
	f.clipPort:SetAlpha(1)
	local painted = false
	if entry then
		local dispID = SafeNum(entry.displayID)
		if (not dispID or dispID <= 0) and entry.npcID then
			dispID = SafeNum(state.displayCache[entry.npcID])
		end
		if dispID and dispID > 0 and SetPortraitTextureFromCreatureDisplayID then
			painted = pcall(SetPortraitTextureFromCreatureDisplayID, f.clipPort, dispID) == true
		end
		if not painted then
			local safeIcon = SafeIcon(entry.iconImage)
			if safeIcon then
				f.clipPort:SetTexture(safeIcon)
				painted = true
			end
		end
	end
	if not painted then
		local mode = ns.PaintBossPortrait(f.clipPort, info.instID, info.dungeonName, info.bossName, isRare, false, true)
		painted = (mode == "portrait" or mode == "icon")
	end
	if painted then
		f.clipPort:Show()
		f.clipIcon:Hide()
	else
		f.clipPort:Hide()
		ns.PaintBossFallbackIcon(f.clipIcon, isRare)
		f.clipIcon:Show()
	end
end

local function OnModelDragUpdate(m)
	local c = state.cam
	local btn = c.dragMode == "rotate" and "LeftButton" or "RightButton"
	if not c.dragMode or (IsMouseButtonDown and not IsMouseButtonDown(btn)) then
		c.dragMode = nil
		m:SetScript("OnUpdate", nil)
		return
	end
	local nx, ny = GetCursorPosition()
	local es = SafeNum(m:GetEffectiveScale()) or 1
	local dx = (nx - c.startX) / es
	local dy = (ny - c.startY) / es
	if c.dragMode == "rotate" then
		c.facing = c.startFacing + dx * 0.016
		if m.SetFacing then pcall(m.SetFacing, m, c.facing) end
	else
		c.panY = math.max(-1.8, math.min(1.8, c.startPanY + dx * 0.008))
		c.panZ = math.max(-1.8, math.min(1.8, c.startPanZ + dy * 0.008))
		if m.SetPosition then pcall(m.SetPosition, m, 0, c.panY, c.panZ) end
	end
end

local function HandleInlineWheel(delta)
	local f = state.inlineCard
	if IsShiftKeyDown and IsShiftKeyDown() and f and f.model and f.model:IsShown() then
		AdjustZoom(f.model, delta)
	elseif ns.ScrollPanelList then
		ns.ScrollPanelList(delta)
	end
end

local function BuildInlineCard(listParent)
	if state.inlineCard then return state.inlineCard end
	if not listParent then return nil end

	local f = CreateFrame("Frame", nil, listParent)
	f:EnableMouse(true)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta) HandleInlineWheel(delta) end)
	f:SetScript("OnMouseUp", function(_, button)
		if button == "Button4" and ns.GoBack then ns.GoBack() end
	end)
	f:SetScript("OnHide", function()
		state.cam.dragMode = nil
		if f.model then
			f.model:SetScript("OnUpdate", nil)
			if f.model:IsShown() then f.model:Hide() end
		end
	end)

	-- Match boss drop table card background & left rail
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.06, 0.05, 0.04, 0.72)
	f.bg = bg

	local rail = f:CreateTexture(nil, "ARTWORK")
	rail:SetWidth(1)
	rail:SetPoint("TOPLEFT", 0, 0)
	rail:SetPoint("BOTTOMLEFT", 0, 0)
	rail:SetColorTexture(0.76, 0.58, 0.24, 0.42)
	f.rail = rail

	local botLine = f:CreateTexture(nil, "ARTWORK")
	botLine:SetHeight(1)
	botLine:SetPoint("BOTTOMLEFT", 0, 0)
	botLine:SetPoint("BOTTOMRIGHT", 0, 0)
	botLine:SetColorTexture(0.76, 0.58, 0.24, 0.30)
	f.botLine = botLine

	-- Framed 3D viewport stage
	local stage = CreateFrame("Frame", nil, f, "BackdropTemplate")
	stage:SetPoint("TOPLEFT", 6, -INLINE_STAGE_TOP)
	stage:SetPoint("BOTTOMRIGHT", -4, INLINE_STAGE_BOT)
	stage:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	stage:SetBackdropColor(0.03, 0.03, 0.05, 0.90)
	stage:SetBackdropBorderColor(0.68, 0.52, 0.22, 0.78)
	stage:EnableMouse(true)
	stage:EnableMouseWheel(true)
	stage:SetScript("OnMouseWheel", function(_, delta) HandleInlineWheel(delta) end)
	stage:SetScript("OnMouseUp", function(_, button)
		if button == "Button4" and ns.GoBack then ns.GoBack() end
	end)
	f.stage = stage

	-- Subtle radial backlight behind the 3D creature
	local glow = stage:CreateTexture(nil, "BACKGROUND")
	glow:SetPoint("CENTER", stage, "CENTER", 0, 4)
	glow:SetSize(148, 148)
	glow:SetTexture(PORTRAIT_MASK)
	glow:SetVertexColor(0.34, 0.26, 0.14, 0.24)
	f.stageGlow = glow

	-- Parent the 3D PlayerModel to UIParent (outside ui.list:SetClipsChildren(true) and
	-- WorldMapFrame frameBuffer="true", which suppress 3D model rendering), while anchoring
	-- and scale-syncing it tightly to f.stage and hiding it immediately whenever clipped or hidden.
	local model = CreateFrame("PlayerModel", nil, UIParent)
	model:SetSize(240, INLINE_CARD_H - INLINE_STAGE_TOP - INLINE_STAGE_BOT - 4)
	model:SetPoint("TOPLEFT", stage, "TOPLEFT", 2, -2)
	model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -2, 2)
	model:EnableMouse(true)
	model:EnableMouseWheel(true)
	if model.SetKeepModelOnHide then model:SetKeepModelOnHide(true) end
	model:RegisterEvent("UI_SCALE_CHANGED")
	model:RegisterEvent("DISPLAY_SIZE_CHANGED")
	model:SetScript("OnEvent", function()
		ns.SyncBossModelViewport()
	end)
	model:SetScript("OnHide", function(self)
		state.cam.dragMode = nil
		self:SetScript("OnUpdate", nil)
	end)
	model:SetScript("OnSizeChanged", function(self)
		if state.hasLoadedModel and self:IsShown() then
			ApplyCamera(self)
		end
	end)
	model:SetScript("OnModelLoaded", function(self)
		ApplyCamera(self)
		local entry = state.curCreatures[state.curIndex]
		if entry and entry.npcID and (not state.displayCache[entry.npcID] or state.displayCache[entry.npcID] == 0) then
			local okD, dispID = pcall(self.GetDisplayInfo, self)
			dispID = okD and SafeNum(dispID) or nil
			if dispID and dispID > 0 then
				state.displayCache[entry.npcID] = dispID
				entry.displayID = dispID
				NotifyPortraitResolved()
			end
		end
	end)
	model:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" and button ~= "RightButton" then return end
		local cx, cy = GetCursorPosition()
		local c = state.cam
		c.dragMode = button == "LeftButton" and "rotate" or "pan"
		c.startX, c.startY = cx, cy
		c.startFacing = c.facing
		c.startPanY, c.startPanZ = c.panY, c.panZ
		self:SetScript("OnUpdate", OnModelDragUpdate)
	end)
	model:SetScript("OnMouseUp", function(self, button)
		if button == "Button4" and ns.GoBack then ns.GoBack() end
		state.cam.dragMode = nil
		self:SetScript("OnUpdate", nil)
	end)
	model:SetScript("OnMouseWheel", function(_, delta) HandleInlineWheel(delta) end)
	model:Hide()
	f.model = model

	-- 2D fallback shown only while card is partially scrolled past ui.list top/bottom edge
	-- (prevents WoW's unclipped 3D PlayerModel viewport from bleeding outside ui.list)
	local clipNotice = CreateFrame("Frame", nil, stage)
	clipNotice:SetAllPoints()
	clipNotice:EnableMouse(false)
	local clipRing = clipNotice:CreateTexture(nil, "BACKGROUND", nil, 1)
	clipRing:SetSize(48, 48)
	clipRing:SetPoint("CENTER", 0, 12)
	clipRing:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	clipRing:SetVertexColor(0.84, 0.66, 0.24, 0.88)
	f.clipRing = clipRing
	local clipPortBg = clipNotice:CreateTexture(nil, "BACKGROUND", nil, 2)
	clipPortBg:SetSize(42, 42)
	clipPortBg:SetPoint("CENTER", clipRing, "CENTER", 0, 0)
	clipPortBg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	clipPortBg:SetVertexColor(0.04, 0.03, 0.02, 0.94)
	local clipPort = clipNotice:CreateTexture(nil, "ARTWORK")
	clipPort:SetSize(42, 42)
	clipPort:SetPoint("CENTER", clipRing, "CENTER", 0, 0)
	local cpMask = clipNotice:CreateMaskTexture()
	cpMask:SetTexture(PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	cpMask:SetAllPoints(clipPort)
	clipPort:AddMaskTexture(cpMask)
	f.clipPort = clipPort
	local clipIcon = clipNotice:CreateTexture(nil, "ARTWORK")
	clipIcon:SetSize(28, 28)
	clipIcon:SetPoint("CENTER", clipRing, "CENTER", 0, 0)
	clipIcon:Hide()
	f.clipIcon = clipIcon
	local clipLbl = clipNotice:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	clipLbl:SetPoint("TOP", clipRing, "BOTTOM", 0, -6)
	clipLbl:SetTextColor(0.72, 0.69, 0.62)
	clipLbl:SetText("Scroll fully into view for 3D model")
	clipNotice:Hide()
	f.clipNotice = clipNotice

	f.emptyText = stage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.emptyText:SetPoint("CENTER")
	f.emptyText:SetTextColor(0.65, 0.62, 0.56)
	f.emptyText:SetText("No 3D model available")
	f.emptyText:Hide()

	local function MakeSmallBtn(parentBtn, text, w, tipTitle, tipBody, onClick)
		local b = CreateFrame("Button", nil, parentBtn)
		b:SetSize(w, 19)
		b:RegisterForClicks("LeftButtonUp", "Button4Up")
		if ns.AddBrassPillSlices then
			b.frame = ns.AddBrassPillSlices(b, "BACKGROUND", 8, nil, 0.94, 0.90, 0.82, 0.82)
			b.hl = ns.AddBrassPillSlices(b, "HIGHLIGHT", 8, "ADD", 0.35)
		end
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("CENTER", 0, 0)
		b.text:SetText(text)
		b:SetScript("OnClick", function(_, button)
			if button == "Button4" then
				if ns.GoBack then ns.GoBack() end
				return
			end
			onClick()
		end)
		if tipTitle then
			b:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(tipTitle, 1, 0.82, 0.2)
				if tipBody then GameTooltip:AddLine(tipBody, 0.9, 0.9, 0.9, true) end
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function(self)
				if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
			end)
			b:SetScript("OnHide", function(self)
				if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
			end)
		end
		return b
	end

	-- Multi-creature switcher bar docked along the top of the stage (multi-boss encounters only)
	local sw = CreateFrame("Frame", nil, stage)
	sw:SetHeight(22)
	sw:SetPoint("TOPLEFT", 1, -1)
	sw:SetPoint("TOPRIGHT", -1, -1)
	sw:SetFrameLevel(stage:GetFrameLevel() + 4)
	local swBg = sw:CreateTexture(nil, "BACKGROUND")
	swBg:SetAllPoints()
	swBg:SetColorTexture(0.05, 0.05, 0.08, 0.88)
	local swLine = sw:CreateTexture(nil, "ARTWORK")
	swLine:SetHeight(1)
	swLine:SetPoint("BOTTOMLEFT", 0, 0)
	swLine:SetPoint("BOTTOMRIGHT", 0, 0)
	swLine:SetColorTexture(0.68, 0.52, 0.22, 0.45)
	f.switchLine = swLine
	sw:Hide()
	f.switchBar = sw

	local prevBtn = MakeSmallBtn(sw, "<", 22, "Previous Boss Model", nil, function()
		if #state.curCreatures <= 1 then return end
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		state.curIndex = ((state.curIndex - 2) % #state.curCreatures) + 1
		if not f.clipNotice:IsShown() then
			ShowCurrentCreature()
		else
			state.modelPendingLoad = true
			UpdateSwitchBar(f)
			UpdateClipPortrait(f, state.curInfo)
		end
	end)
	prevBtn:SetPoint("LEFT", 2, 0)

	local nextBtn = MakeSmallBtn(sw, ">", 22, "Next Boss Model", nil, function()
		if #state.curCreatures <= 1 then return end
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		state.curIndex = (state.curIndex % #state.curCreatures) + 1
		if not f.clipNotice:IsShown() then
			ShowCurrentCreature()
		else
			state.modelPendingLoad = true
			UpdateSwitchBar(f)
			UpdateClipPortrait(f, state.curInfo)
		end
	end)
	nextBtn:SetPoint("RIGHT", -2, 0)

	f.switchLabel = sw:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.switchLabel:SetPoint("LEFT", prevBtn, "RIGHT", 6, 0)
	f.switchLabel:SetPoint("RIGHT", nextBtn, "LEFT", -6, 0)
	f.switchLabel:SetJustifyH("CENTER")
	f.switchLabel:SetWordWrap(false)
	f.switchLabel:SetTextColor(1, 0.86, 0.42)

	-- Compact bottom control bar (Hide / Reset / + / - and control hint)
	local hideBtn = MakeSmallBtn(f, "Hide", 40, "Hide 3D Boss Model", "Close this inline boss model preview.", function()
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
		if ns.CloseBossModel then ns.CloseBossModel() else ns.DetachBossModel(false) end
		if ns.OnLayerChanged then ns.OnLayerChanged() end
	end)
	hideBtn:SetPoint("BOTTOMRIGHT", -4, 4)
	f.hideBtn = hideBtn

	local resetBtn = MakeSmallBtn(f, "Reset", 44, "Reset Camera", "Reset rotation, pan, and zoom.", function()
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		ResetCamera(f.model)
	end)
	resetBtn:SetPoint("RIGHT", hideBtn, "LEFT", -3, 0)
	f.resetBtn = resetBtn

	local zoomInBtn = MakeSmallBtn(f, "+", 21, "Zoom In", "Zoom camera closer (or Shift + Mouse Wheel).", function()
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		AdjustZoom(f.model, 1)
	end)
	zoomInBtn:SetPoint("RIGHT", resetBtn, "LEFT", -3, 0)

	local zoomOutBtn = MakeSmallBtn(f, "-", 21, "Zoom Out", "Zoom camera further out (or Shift + Mouse Wheel).", function()
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		AdjustZoom(f.model, -1)
	end)
	zoomOutBtn:SetPoint("RIGHT", zoomInBtn, "LEFT", -3, 0)

	f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.hint:SetPoint("LEFT", f, "BOTTOMLEFT", 8, 13)
	f.hint:SetPoint("RIGHT", zoomOutBtn, "LEFT", -6, 0)
	f.hint:SetJustifyH("LEFT")
	f.hint:SetWordWrap(false)
	f.hint:SetTextColor(0.64, 0.62, 0.58)
	f.hint:SetText("Drag: Rotate / Pan  |  Shift+Wheel: Zoom")

	f:Hide()
	if not state.listHooked and listParent and listParent.HookScript then
		state.listHooked = true
		listParent:HookScript("OnHide", function()
			if state.inlineCard and state.inlineCard.model and state.inlineCard.model:IsShown() then
				state.inlineCard.model:SetScript("OnUpdate", nil)
				state.inlineCard.model:Hide()
			end
		end)
	end
	if not state.mapHideHooked and WorldMapFrame and WorldMapFrame.HookScript then
		state.mapHideHooked = true
		WorldMapFrame:HookScript("OnHide", ns.HideBossModelPreview)
	end
	state.inlineCard = f
	return f
end

local function GatherCreatures(info)
	local creatures = {}
	local ej = ns.EJEncounterForBoss(info.instID, info.dungeonName, info.bossName)
	if ej and ej.creatures and #ej.creatures > 0 then
		for _, c in ipairs(ej.creatures) do
			if c.displayID and c.displayID > 0 then
				creatures[#creatures + 1] = {
					displayID = c.displayID,
					name = c.name or info.bossName,
					iconImage = c.iconImage,
				}
			end
		end
	end
	if #creatures == 0 then
		local nids = ns.BossCreatureIDs(info.instID, info.dungeonName, info.bossName)
		for _, nid in ipairs(nids or {}) do
			creatures[#creatures + 1] = {
				npcID = nid,
				displayID = (state.displayCache[nid] and state.displayCache[nid] > 0) and state.displayCache[nid] or nil,
				name = ns.BossCreatureName(nid, info.bossName),
			}
		end
	end
	return creatures
end

function ns.AttachBossModelToRow(hostRow, info, listH, yTop)
	if not (hostRow and type(info) == "table" and info.bossName) then return false end
	local listParent = hostRow:GetParent()
	local f = BuildInlineCard(listParent)
	if not f then return false end

	local wasHidden = not f:IsShown()
	local hostW = SafeNum(hostRow:GetWidth())
	if not hostW or hostW < 20 then
		hostW = listParent and SafeNum(listParent:GetWidth()) or nil
	end
	if not hostW or hostW < 20 then hostW = 460 end
	f:ClearAllPoints()
	f:SetSize(math.max(120, hostW - INLINE_LEFT_INSET - 2), INLINE_CARD_H)
	f:SetPoint("TOPLEFT", hostRow, "TOPLEFT", INLINE_LEFT_INSET, 0)
	f:SetPoint("BOTTOMRIGHT", hostRow, "BOTTOMRIGHT", -2, 0)
	local baseLvl = math.min(9984, (SafeNum(hostRow:GetFrameLevel()) or 2) + 3)
	f:SetFrameLevel(baseLvl)
	f.stage:SetFrameLevel(baseLvl + 1)
	f.clipNotice:SetFrameLevel(baseLvl + 2)
	f.switchBar:SetFrameLevel(baseLvl + 4)

	local stageTop = (yTop or 0) + INLINE_STAGE_TOP + 2
	local stageBot = (yTop or 0) + INLINE_CARD_H - INLINE_STAGE_BOT - 2
	local clipped = (stageTop < 0) or (stageBot > (listH or 0))
	local key = info.modelKey or (tostring(info.instID or info.dungeonName or "") .. ":" .. info.bossName)

	if state.loadedKey ~= key then
		state.loadedKey = key
		state.curInfo = info
		state.curCreatures = GatherCreatures(info)
		state.curIndex = 1
		state.hasLoadedModel = false
		state.modelPendingLoad = false

		local isRare = info.isRare == true
		if isRare then
			f.bg:SetColorTexture(0.03, 0.06, 0.10, 0.78)
			f.rail:SetColorTexture(0.36, 0.78, 0.98, 0.42)
			f.botLine:SetColorTexture(0.36, 0.78, 0.98, 0.30)
			f.stage:SetBackdropBorderColor(0.36, 0.78, 0.96, 0.80)
			f.stageGlow:SetVertexColor(0.18, 0.34, 0.44, 0.26)
			f.switchLine:SetColorTexture(0.36, 0.78, 0.96, 0.45)
			f.clipRing:SetVertexColor(0.36, 0.84, 1, 0.90)
		else
			f.bg:SetColorTexture(0.07, 0.06, 0.04, 0.76)
			f.rail:SetColorTexture(0.76, 0.58, 0.24, 0.42)
			f.botLine:SetColorTexture(0.76, 0.58, 0.24, 0.30)
			f.stage:SetBackdropBorderColor(0.68, 0.52, 0.22, 0.80)
			f.stageGlow:SetVertexColor(0.36, 0.28, 0.14, 0.26)
			f.switchLine:SetColorTexture(0.68, 0.52, 0.22, 0.45)
			f.clipRing:SetVertexColor(0.88, 0.68, 0.22, 0.90)
		end

		UpdateSwitchBar(f, hostW)
		f:Show()
		if clipped then
			state.modelPendingLoad = true
			f.model:ClearModel()
			f.model:Hide()
		else
			ShowCurrentCreature(hostW)
		end
	else
		state.curInfo = info
		if wasHidden then f:Show() end
		SyncModelViewport(f, hostW)
		if clipped then
			state.cam.dragMode = nil
			f.model:SetScript("OnUpdate", nil)
			if f.model:IsShown() then f.model:Hide() end
		else
			if state.modelPendingLoad then
				ShowCurrentCreature(hostW)
			elseif state.hasLoadedModel then
				local modelWasHidden = not f.model:IsShown()
				if modelWasHidden then f.model:Show() end
				if wasHidden or modelWasHidden then
					local hasMesh = false
					if f.model.GetModelFileID then
						local okF, fid = pcall(f.model.GetModelFileID, f.model)
						hasMesh = okF and SafeNum(fid) ~= nil and SafeNum(fid) > 0
					end
					if hasMesh then
						ApplyCamera(f.model)
					else
						ShowCurrentCreature(hostW)
					end
				end
			end
		end
	end

	if clipped then
		UpdateClipPortrait(f, info)
	end
	f.clipNotice:SetShown(clipped)
	f.emptyText:SetShown((not clipped) and (not state.hasLoadedModel))
	return true
end

function ns.DetachBossModel(keepLoaded)
	local f = state.inlineCard
	state.cam.dragMode = nil
	if f then
		if f.model then
			f.model:SetScript("OnUpdate", nil)
			if f.model:IsShown() then f.model:Hide() end
			if not keepLoaded then
				f.model:ClearModel()
			end
		end
		if f:IsShown() then f:Hide() end
	end
	if not keepLoaded then
		state.loadedKey = nil
		state.loadSeq = (state.loadSeq or 0) + 1
		state.curInfo = nil
		state.curCreatures = {}
		state.curIndex = 1
		state.hasLoadedModel = false
		state.modelPendingLoad = false
	end
end

function ns.HideBossModelPreview()
	local had = false
	if ns.CloseBossModel then
		had = ns.CloseBossModel() == true
	else
		ns.DetachBossModel(false)
	end
	if had and ns.PanelUI then
		ns.PanelUI.dirtyHidden = true
	end
end

function ns.IsBossModelPreviewShown()
	return (state.inlineCard and state.inlineCard:IsShown()) == true
end
