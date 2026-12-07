-- daves_plater / Threat.lua
-- Pure unit classification, per-unit-type profile routing, custom NPC & spell cast colors,
-- 4-state Tank / DPS threat resolution (including Off-Tank detection), guild/realm formatting,
-- quest detection, and secret-safe execute Step curve.

local _, ns = ...

local state = {
	execCurve = nil,
	execCurvePct = -1,
	righteousFury = false,
	otherTanks = {}, -- [unitName] = true
}

---------------------------------------------------------------------------
-- Secret-Safe Execute Range Curve (Enum.LuaCurveType.Step)
---------------------------------------------------------------------------
function ns.RebuildExecuteCurve()
	local pct = (ns.db and ns.db.executePercent) or 20
	if state.execCurve and state.execCurvePct == pct then
		return state.execCurve
	end
	if not (C_CurveUtil and C_CurveUtil.CreateCurve and Enum and Enum.LuaCurveType) then
		state.execCurve = nil
		return nil
	end
	local thresh = ns.Clamp(pct, 5, 50) / 100.0
	local c = C_CurveUtil.CreateCurve()
	c:SetType(Enum.LuaCurveType.Step)
	c:AddPoint(0.0, 0.55)
	c:AddPoint(thresh, 0.0)
	c:AddPoint(1.0, 0.0)
	state.execCurve = c
	state.execCurvePct = pct
	return c
end

function ns.GetExecuteCurve()
	if not state.execCurve then
		return ns.RebuildExecuteCurve()
	end
	return state.execCurve
end

---------------------------------------------------------------------------
-- Tank & Off-Tank Detection (Forever-Safe)
---------------------------------------------------------------------------
function ns.UpdatePlayerTankAuras()
	if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return false end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
		return false
	end
	local rf = C_UnitAuras.GetPlayerAuraBySpellID(25780)
	if rf ~= nil and issecretvalue and issecretvalue(rf) then
		return false
	end
	local nowOn = (rf ~= nil)
	if nowOn ~= state.righteousFury then
		state.righteousFury = nowOn
		return true
	end
	return false
end

function ns.RefreshGroupTanks()
	wipe(state.otherTanks)
	if not IsInGroup() then return end
	local inRaid = IsInRaid()
	local count = inRaid and 40 or 4
	local prefix = inRaid and "raid" or "party"
	for i = 1, count do
		local u = prefix .. i
		if UnitExists(u) then
			local isMe = UnitIsUnit(u, "player")
			if ns.IsNotSecret(isMe) and not isMe then
				local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(u)
				if ns.IsNotSecret(role) and role == "TANK" then
					local name = UnitName(u)
					if ns.IsNotSecret(name) and name ~= "" then
						state.otherTanks[name] = true
					end
				end
			end
		end
	end
end

function ns.IsPlayerTank()
	local mode = (ns.db and ns.db.threatRole) or "auto"
	if mode == "tank" then return true end
	if mode == "dps" then return false end

	local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
	if ns.IsNotSecret(role) and role ~= "NONE" then
		return role == "TANK"
	end

	if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and C_SpecializationInfo.GetSpecializationInfo then
		local specIdx = C_SpecializationInfo.GetSpecialization()
		if specIdx then
			local _, _, _, _, specRole = C_SpecializationInfo.GetSpecializationInfo(specIdx)
			if ns.IsNotSecret(specRole) and specRole then
				return specRole == "TANK"
			end
		end
	end

	local _, classFile = UnitClass("player")
	if ns.IsNotSecret(classFile) then
		if classFile == "DRUID" and GetShapeshiftFormID then
			local formID = GetShapeshiftFormID()
			if formID == 5 or formID == 8 then return true end
		elseif classFile == "WARRIOR" and GetShapeshiftForm then
			if GetShapeshiftForm() == 2 then return true end
		elseif classFile == "PALADIN" then
			if state.righteousFury then return true end
		end
	end
	return false
end

local function IsTankedByOtherTank(unit)
	local targetUnit = unit .. "target"
	if not UnitExists(targetUnit) then return false end
	local tRole = UnitGroupRolesAssigned and UnitGroupRolesAssigned(targetUnit)
	if ns.IsNotSecret(tRole) and tRole == "TANK" then
		local isMe = UnitIsUnit(targetUnit, "player")
		if ns.IsNotSecret(isMe) and not isMe then
			return true
		end
	end
	local tName = UnitName(targetUnit)
	if ns.IsNotSecret(tName) and state.otherTanks[tName] then
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Unit ID & Custom NPC / Cast Color Lookups
---------------------------------------------------------------------------
function ns.GetNpcID(unit)
	local guid = UnitGUID(unit)
	if not ns.IsNotSecret(guid) or type(guid) ~= "string" then return nil end
	local unitType, _, _, _, _, npcID = strsplit("-", guid)
	if unitType == "Creature" or unitType == "Vehicle" then
		return npcID
	end
	return nil
end

function ns.GetCustomNpcColor(unit)
	local tbl = ns.db and ns.db.customNpcColors
	if type(tbl) ~= "table" or not next(tbl) then return nil end
	local npcID = ns.GetNpcID(unit)
	if npcID and tbl[npcID] then
		return tbl[npcID]
	end
	local name = UnitName(unit)
	if ns.IsNotSecret(name) and type(name) == "string" then
		local low = name:lower()
		if tbl[low] then return tbl[low] end
	end
	return nil
end

function ns.GetCustomCastColor(spellID, spellName)
	local tbl = ns.db and ns.db.customCastColors
	if type(tbl) ~= "table" or not next(tbl) then return nil end
	if ns.IsNotSecret(spellID) then
		local key = tostring(spellID)
		if tbl[key] then return tbl[key] end
	end
	if ns.IsNotSecret(spellName) and type(spellName) == "string" then
		local low = spellName:lower()
		if tbl[low] then return tbl[low] end
	end
	return nil
end

---------------------------------------------------------------------------
-- Bar, Threat Border & Name Colors
---------------------------------------------------------------------------
local function UnpackColor(c, dr, dg, db)
	if type(c) == "table" then
		return c[1] or dr, c[2] or dg, c[3] or db
	end
	return dr, dg, db
end

function ns.GetClassColor(unit)
	local _, classFile = UnitClass(unit)
	if ns.IsNotSecret(classFile) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile] then
		local cc = RAID_CLASS_COLORS[classFile]
		return cc.r, cc.g, cc.b
	end
	return nil
end

-- Returns threatRGB (or nil if no threat color applies)
function ns.GetThreatColor(unit, isPlayer, isFriend)
	local db = ns.db
	if isPlayer or isFriend or not (db and db.threatEnabled) then return nil end
	if not UnitAffectingCombat(unit) then return nil end
	local reaction = UnitReaction("player", unit)
	if not db.neutralCombatThreat and ns.IsNotSecret(reaction) and reaction == 4 then
		return nil
	end

	local status = UnitThreatSituation("player", unit)
	if status ~= nil and issecretvalue and issecretvalue(status) then return nil end
	local pal = db.colors

	if ns.IsPlayerTank() then
		if status == 3 then
			return UnpackColor(pal.tankAggro, 0.20, 0.78, 0.36)
		elseif status == 2 or status == 1 then
			return UnpackColor(pal.tankTransition, 0.96, 0.74, 0.16)
		elseif IsTankedByOtherTank(unit) then
			return UnpackColor(pal.tankOffTank, 0.36, 0.64, 0.94)
		elseif status == 0 or UnitAffectingCombat("player") then
			return UnpackColor(pal.tankNoAggro, 0.94, 0.20, 0.20)
		end
	else
		if status == 3 then
			return UnpackColor(pal.dpsAggro, 0.94, 0.20, 0.20)
		elseif status == 2 or status == 1 then
			return UnpackColor(pal.dpsTransition, 0.96, 0.62, 0.14)
		end
	end
	return nil
end

function ns.GetUnitBarColor(unit, isPlayer, isFriend)
	local db = ns.db
	local pal = db.colors

	if not isPlayer and UnitIsTapDenied(unit) then
		return UnpackColor(pal.tapped, 0.48, 0.48, 0.50)
	end

	-- Custom NPC Color Override (Plater priority above default reaction/threat)
	if not isPlayer then
		local custom = ns.GetCustomNpcColor(unit)
		if custom then
			return UnpackColor(custom, 0.86, 0.20, 0.20)
		end
	end

	if isPlayer then
		if isFriend then
			if db.friendlyPlayer.highlightParty then
				local inP = UnitInParty(unit)
				local inR = UnitInRaid(unit)
				if (ns.IsNotSecret(inP) and inP) or (ns.IsNotSecret(inR) and inR) then
					if db.friendlyPlayer.classColorBar then
						local cr, cg, cb = ns.GetClassColor(unit)
						if cr then return cr, cg, cb end
					end
					return UnpackColor(pal.partyMember, 0.32, 0.78, 0.98)
				end
			end
			if db.friendlyPlayer.classColorBar then
				local cr, cg, cb = ns.GetClassColor(unit)
				if cr then return cr, cg, cb end
			end
			return UnpackColor(pal.friendly, 0.24, 0.78, 0.34)
		else
			if db.enemyPlayer.classColorBar then
				local cr, cg, cb = ns.GetClassColor(unit)
				if cr then return cr, cg, cb end
			end
			return UnpackColor(pal.hostile, 0.86, 0.20, 0.20)
		end
	end

	if isFriend then
		return UnpackColor(pal.friendly, 0.24, 0.78, 0.34)
	end

	-- Enemy / Neutral NPC threat bar coloring (when threatMode == "bar")
	if db.threatMode ~= "border" then
		local tr, tg, tb = ns.GetThreatColor(unit, isPlayer, isFriend)
		if tr then return tr, tg, tb end
	end

	local reaction = UnitReaction("player", unit)
	if ns.IsNotSecret(reaction) then
		if reaction == 4 then
			return UnpackColor(pal.neutral, 0.92, 0.78, 0.20)
		elseif reaction > 4 then
			return UnpackColor(pal.friendly, 0.24, 0.78, 0.34)
		end
	end
	return UnpackColor(pal.hostile, 0.86, 0.20, 0.20)
end

function ns.GetUnitNameColor(unit, isPlayer, isFriend, nameOnly)
	local db = ns.db
	if isPlayer then
		if isFriend and (nameOnly or db.friendlyPlayer.classColorName) then
			if db.friendlyPlayer.classColorName then
				local cr, cg, cb = ns.GetClassColor(unit)
				if cr then return cr, cg, cb end
			end
			return UnpackColor(db.colors.friendly, 0.45, 0.92, 0.52)
		elseif (not isFriend) and db.enemyPlayer.classColorName then
			local cr, cg, cb = ns.GetClassColor(unit)
			if cr then return cr, cg, cb end
		end
	elseif nameOnly and isFriend then
		return UnpackColor(db.colors.friendly, 0.45, 0.92, 0.52)
	end
	return UnpackColor(db.colors and db.colors.nameText, 0.98, 0.96, 0.90)
end

---------------------------------------------------------------------------
-- Level, Classification, Guild & Quest Queries
---------------------------------------------------------------------------
function ns.GetUnitLevelInfo(unit)
	local lvl = UnitEffectiveLevel and UnitEffectiveLevel(unit) or UnitLevel(unit)
	if not ns.IsNotSecret(lvl) then
		return "", 0.9, 0.84, 0.56
	end
	if lvl < 0 then
		return "??", 0.95, 0.25, 0.22
	end
	if ns.db and ns.db.enemyNpc.hideMaxLevel then
		local pLvl = UnitLevel("player")
		if ns.IsNotSecret(pLvl) and lvl == pLvl then
			return "", 0.9, 0.84, 0.56
		end
	end
	local c = GetQuestDifficultyColor and GetQuestDifficultyColor(lvl)
	if c then
		return tostring(lvl), c.r, c.g, c.b
	end
	return tostring(lvl), 0.92, 0.86, 0.58
end

function ns.GetUnitCrestKey(unit)
	local cls = UnitClassification(unit)
	if not ns.IsNotSecret(cls) then return nil end
	if cls == "worldboss" then return "crest_boss" end
	if cls == "elite" then return "crest_elite" end
	if cls == "rareelite" or cls == "rare" then return "crest_rare" end
	local lvl = UnitLevel(unit)
	if ns.IsNotSecret(lvl) and lvl < 0 then return "crest_boss" end
	return nil
end

function ns.IsUnitMinion(unit)
	if UnitIsMinion and UnitIsMinion(unit) then return true end
	local cls = UnitClassification(unit)
	if ns.IsNotSecret(cls) and cls == "minus" then return true end
	if UnitIsOtherPlayersPet and UnitIsOtherPlayersPet(unit) then return true end
	return false
end

function ns.IsQuestUnit(unit)
	if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
		local ok, rel = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
		if ok and ns.IsNotSecret(rel) and rel then
			return true
		end
	end
	if UnitIsQuestBoss then
		local boss = UnitIsQuestBoss(unit)
		if ns.IsNotSecret(boss) and boss then
			return true
		end
	end
	return false
end

function ns.GetUnitGuildSubtext(unit, isPlayer, isFriend)
	if not isPlayer then return nil end
	local db = ns.db
	local show = isFriend and db.friendlyPlayer.showGuild or ((not isFriend) and db.enemyPlayer.showGuild)
	if not show or not GetGuildInfo then return nil end
	local guild = GetGuildInfo(unit)
	if ns.IsNotSecret(guild) and type(guild) == "string" and guild ~= "" then
		return "<" .. guild .. ">"
	end
	return nil
end
