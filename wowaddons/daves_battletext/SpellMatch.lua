-- daves_battletext / SpellMatch.lua
-- Single owning module for Forever-native, secret-safe spell metadata caching,
-- target-bound player/pet/external cast & channel correlation, active DoT/HoT aura
-- matching, and honest weapon / spell-school icon resolution.

local _, ns = ...

local MAX_PLAYER_DMG_CASTS = 4
local MAX_PLAYER_HEAL_CASTS = 3
local MAX_EXT_TARGETS = 32
local MAX_EXT_CASTS_PER_TARGET = 4
local MAX_EXT_AOE_CASTS = 4
local MAX_AURA_SCAN = 40
local AUTO_ATTACK_SPELL_ID = 6603

local SCHOOL_BITS = { 64, 32, 16, 8, 4, 2, 1 }

-- Verified Vanilla/Forever fallback textures (resolved lazily via C_Spell.GetSpellTexture where helpful)
local SCHOOL_FALLBACK_SPELLS = {
	[2] = 585, -- Smite (Holy)
	[8] = 403, -- Lightning Bolt (Nature)
}

local SCHOOL_FALLBACK_PATHS = {
	[1] = "Interface\\Icons\\INV_Sword_04",
	[2] = "Interface\\Icons\\Spell_Holy_FlashHeal",
	[4] = "Interface\\Icons\\Spell_Fire_Fireball02",
	[8] = "Interface\\Icons\\Spell_Nature_Lightning",
	[16] = "Interface\\Icons\\Spell_Frost_FrostBolt02",
	[32] = "Interface\\Icons\\Spell_Shadow_ShadowBolt",
	[64] = "Interface\\Icons\\Spell_Arcane_StarFire",
}

local PET_MELEE_ICON = "Interface\\Icons\\INV_Misc_MonsterClaw_03"
local HEAL_FALLBACK_ICON = "Interface\\Icons\\Spell_Holy_FlashHeal"
local SHIELD_FALLBACK_ICON = "Interface\\Icons\\INV_Shield_06"
local SHIELD_BLOCK_SPELL_ID = 2565

-- Clauses that mention "damage" without describing direct outgoing damage (CC breaks, absorbs, buffs, reactive shields)
local STRIP_DMG_PATTERNS = {
	"any damage[^%.]*",
	"damage caused will[^%.]*",
	"damage caused may[^%.]*",
	"damage will interrupt[^%.]*",
	"damage may interrupt[^%.]*",
	"damage will break[^%.]*",
	"damage may break[^%.]*",
	"absorbs? [^%.]*",
	"absorbing [^%.]*",
	"heals the target of [^%.]*damage",
	"damage and healing[^%.]*",
	"damage taken[^%.]*",
	"damage done[^%.]*",
	"damage dealt[^%.]*",
	"damage you deal[^%.]*",
	"when struck[^%.]*",
	"when hit[^%.]*",
	"to attackers[^%.]*",
	"who strike [^%.]*",
}

local NEXT_SWING_PHRASES = { "melee damage by ", "next attack by ", "next melee " }
local NON_DMG_PHRASES = { "damage by ", "reduces ", "increases " }
local DMG_VERBS = {
	"causing ", "causes ", "inflicts ", "inflicting ",
	"deals ", "dealing ", "strikes ", "doing ",
}
local DIRECT_HIT_PHRASES = {
	"additional ", "another ", "and then ", "instantly ", "immediately ", "initial ",
}
local SENT_TARGET_UNITS = { "target", "pet", "focus", "mouseover" }
local AOE_PHRASES = {
	"nearby enem", "all enem", "enemies within", "enemies in ", "enemies who",
	"in front of", "target area", "in a cone", "around the caster", "jumps to",
	"nearest ally", "additional target", "additional nearby",
	"all party member", "party members within",
}

local function HasAnyPlain(str, list)
	for i = 1, #list do
		if str:find(list[i], 1, true) then return true end
	end
	return false
end

local state = {
	spellMetaCache = {},    -- [spellID] = meta
	schoolIconCache = {},   -- [schoolBit] = texture
	shieldFallbackIcon = nil,
	pendingSent = {},       -- [castGUID] = { targetGUID, targetName, isUntargeted, spellID, time }
	lastSent = nil,         -- most recent UNIT_SPELLCAST_SENT record (fallback when castGUID == "")
	playerDamageCasts = {}, -- newest-first list of player direct damage casts
	playerHealCasts = {},   -- newest-first list of player direct heal casts
	playerChannel = nil,    -- { name, icon, schoolMask, canDamage, isHeal, isAoE, targetGUID, targetName }
	lastPlayerCastTime = 0,
	lastPlayerActivityAt = 0,
	autoAttacking = false,
	autoRepeating = false,
	petCast = nil,          -- { name, icon, schoolMask, canDamage, isAoE, targetGUID, time, firstHitAt, hitGUID }
	lastPetCastTime = 0,
	extTargetCasts = {},    -- [targetGUID] = { lastAt = t, casts = { ... } }
	extTargetCount = 0,
	extAoECasts = {},       -- newest-first list of recent party/raid/friendly untargeted AoE casts
	extChannels = {},       -- [casterGUID] = { name, icon, schoolMask, canDamage, isHeal, isAoE, targetGUID, expiresAt }
	seenExtCastGUID = {},   -- [key] = time (dedupes partyN/raidN + nameplateN/focus firing on same cast)
	playerEvents = nil,
	externalEvents = nil,
	lastPruneAt = 0,
}

local M = {}
ns.SpellMatch = M

---------------------------------------------------------------------------
-- Safe Secret-Aware Helpers
---------------------------------------------------------------------------
function M.SafeGetSpellTexture(spellIdentifier)
	if spellIdentifier == nil then return nil end
	if not (C_Spell and C_Spell.GetSpellTexture) then return nil end
	if ns.IsNotSecret(spellIdentifier) then
		local t = type(spellIdentifier)
		if t ~= "number" and (t ~= "string" or spellIdentifier == "") then
			return nil
		end
	end
	local ok, icon = pcall(C_Spell.GetSpellTexture, spellIdentifier)
	if ok then
		return icon
	end
	return nil
end

local function IsSameUnit(a, b)
	if not (a and b and UnitExists(a) and UnitExists(b)) then return false end
	local same = UnitIsUnit(a, b)
	return ns.IsNotSecret(same) and same == true
end

local function SafeUnitGUID(unit)
	if not (unit and UnitExists(unit)) then return nil end
	local guid = UnitGUID(unit)
	return (ns.IsNotSecret(guid) and guid ~= "") and guid or nil
end

local function SafeUnitName(unit)
	if not (unit and UnitExists(unit)) then return nil end
	local name = UnitName(unit)
	return (ns.IsNotSecret(name) and name ~= "") and name or nil
end

local function SchoolsMatch(spellSchoolMask, hitSchoolMask)
	if not spellSchoolMask or spellSchoolMask == 0 then return true end
	if not ns.IsNotSecret(hitSchoolMask) then return true end
	local hm = tonumber(hitSchoolMask)
	if not hm or hm == 0 then return true end
	if bit and bit.band then
		return bit.band(spellSchoolMask, hm) ~= 0
	end
	return spellSchoolMask == hm
end

local function PrimarySchoolBit(mask)
	if not ns.IsNotSecret(mask) then return 1 end
	local m = tonumber(mask) or 1
	if SCHOOL_FALLBACK_PATHS[m] then return m end
	if bit and bit.band then
		for i = 1, #SCHOOL_BITS do
			local b = SCHOOL_BITS[i]
			if bit.band(m, b) ~= 0 then
				return b
			end
		end
	end
	return 1
end

function M.GetSchoolFallbackIcon(schoolMask)
	local b = PrimarySchoolBit(schoolMask)
	local cached = state.schoolIconCache[b]
	if cached ~= nil then
		return cached
	end
	local icon = nil
	local refSpell = SCHOOL_FALLBACK_SPELLS[b]
	if refSpell then
		icon = M.SafeGetSpellTexture(refSpell)
	end
	if icon == nil then
		icon = SCHOOL_FALLBACK_PATHS[b] or SCHOOL_FALLBACK_PATHS[1]
	end
	state.schoolIconCache[b] = icon
	return icon
end

local function GetMainHandIcon()
	return GetInventoryItemTexture and GetInventoryItemTexture("player", 16) or nil
end

local function GetRangedWeaponIcon()
	return GetInventoryItemTexture and GetInventoryItemTexture("player", 18) or nil
end

local function IsEquippedRangedWand()
	if not (GetInventoryItemID and C_Item and C_Item.GetItemInfoInstant) then return false end
	local itemID = GetInventoryItemID("player", 18)
	if not (ns.IsNotSecret(itemID) and itemID) then return false end
	local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
	return classID == 2 and subClassID == 19
end

function M.GetShieldIcon()
	if GetInventoryItemID and GetInventoryItemTexture and C_Item and C_Item.GetItemInfoInstant then
		local itemID = GetInventoryItemID("player", 17)
		if ns.IsNotSecret(itemID) and itemID then
			local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
			if classID == 4 and subClassID == 6 then
				local tex = GetInventoryItemTexture("player", 17)
				if tex ~= nil then
					return tex
				end
			end
		end
	end
	if state.shieldFallbackIcon == nil then
		local tex = M.SafeGetSpellTexture(SHIELD_BLOCK_SPELL_ID)
		state.shieldFallbackIcon = (tex ~= nil) and tex or SHIELD_FALLBACK_ICON
	end
	return state.shieldFallbackIcon
end

---------------------------------------------------------------------------
-- Spell Metadata Classification (School, Role, Periodic, Direct Hit, AoE)
---------------------------------------------------------------------------
local function ClassifySpellDescription(desc, isHarmful, isHelpful, isSelfBuff, isAuto, isRangedAuto)
	if isAuto then return 1, true, false, false, true, false end
	if isRangedAuto then return 0, true, false, false, true, false end

	if type(desc) == "string" and desc ~= "" then
		local low = desc:lower()
		local isAoE = HasAnyPlain(low, AOE_PHRASES)
			or low:find("up to %d+ target") ~= nil
			or low:find("hitting %d+ target") ~= nil
		local isPeriodic = (low:find("over %d+%.?%d* sec") or low:find("every %d+%.?%d* sec")
			or low:find("per sec", 1, true) or low:find("each sec", 1, true)
			or low:find("bleed", 1, true) or low:find("after %d+ min")) ~= nil

		-- Sanitize CC-break, absorb, reactive-shield, and modifier clauses before damage/school parsing
		local dmgLow = low
		for i = 1, #STRIP_DMG_PATTERNS do
			dmgLow = dmgLow:gsub(STRIP_DMG_PATTERNS[i], "")
		end

		local schoolMask = 0
		if dmgLow:find("fire damage", 1, true) or (dmgLow:find("burns", 1, true) and dmgLow:find("fire", 1, true)) then schoolMask = schoolMask + 4 end
		if dmgLow:find("frost damage", 1, true) then schoolMask = schoolMask + 16 end
		if dmgLow:find("shadow damage", 1, true) then schoolMask = schoolMask + 32 end
		if dmgLow:find("nature damage", 1, true) then schoolMask = schoolMask + 8 end
		if dmgLow:find("holy damage", 1, true) then schoolMask = schoolMask + 2 end
		if dmgLow:find("arcane damage", 1, true) then schoolMask = schoolMask + 64 end
		if dmgLow:find("physical damage", 1, true) or dmgLow:find("weapon damage", 1, true) or dmgLow:find("ranged damage", 1, true) or dmgLow:find("bleed", 1, true) then
			schoolMask = schoolMask + 1
		end

		local healLow = low:gsub("reducing[^%.]*healing[^%.]*", ""):gsub("increasing[^%.]*healing[^%.]*", ""):gsub("damage and healing[^%.]*", "")
		local hasHealWord = healLow:find("heals ", 1, true) or healLow:find("heal ", 1, true) or healLow:find("healing ", 1, true)
			or (healLow:find("restores ", 1, true) and healLow:find("health", 1, true))
		local hasAbsorbOnly = (low:find("absorbs ", 1, true) or low:find("absorbing ", 1, true)) and not hasHealWord
		local hasHealthTransfer = low:find("transfers ", 1, true) and low:find("health", 1, true)
		local isPetTransfer = hasHealthTransfer and (low:find("to the pet", 1, true) ~= nil or (isHelpful and not isHarmful))
		local hasNextSwing = HasAnyPlain(dmgLow, NEXT_SWING_PHRASES)

		local hasDmgWord = (schoolMask > 0) or hasNextSwing or (hasHealthTransfer and not isPetTransfer)
			or (dmgLow:find("damage", 1, true) ~= nil and (not HasAnyPlain(dmgLow, NON_DMG_PHRASES) or HasAnyPlain(dmgLow, DMG_VERBS)))

		local canDamage = false
		if hasDmgWord then
			canDamage = true
			if schoolMask == 0 then
				if low:find("blasts nearby", 1, true) then
					schoolMask = 9 -- Thunder Clap deals Nature damage while tooltip omits the school word
				elseif hasHealthTransfer and not isPetTransfer then
					schoolMask = 32 -- Drain Life / Siphon Life Shadow health-transfer spells
				else
					schoolMask = 1
				end
			end
		end

		local isHeal = ((hasHealWord and not hasAbsorbOnly) or hasHealthTransfer) and true or false
		if (isSelfBuff or (isHelpful and not isHarmful)) and not isAoE then
			canDamage = false
		end
		if isPetTransfer then
			canDamage = false
			isHeal = true
		end

		local hasDirectHit = (not isPeriodic) or isAoE or HasAnyPlain(low, DIRECT_HIT_PHRASES)
		return schoolMask, canDamage, isHeal, isPeriodic, hasDirectHit, isAoE
	end

	-- Fallback while spell description is still loading asynchronously
	if isSelfBuff then
		return 0, false, isHelpful == true, false, true, false
	elseif isHarmful and not isHelpful then
		return 0, true, false, false, true, false
	elseif isHelpful and not isHarmful then
		return 0, false, true, false, true, false
	end
	return 0, true, isHelpful == true, false, true, false
end

local function GetSpellMeta(spellID)
	if spellID == nil then return nil end
	if not ns.IsNotSecret(spellID) then
		local icon = M.SafeGetSpellTexture(spellID)
		if icon == nil then return nil end
		return {
			name = nil,
			icon = icon,
			window = 0.65,
			schoolMask = 0,
			canDamage = true,
			isHeal = true,
			isPeriodic = false,
			hasDirectHit = true,
			isAoE = false,
			isRangedAuto = false,
			descLoaded = false,
		}
	end

	local cached = state.spellMetaCache[spellID]
	if cached and cached.descLoaded then
		return cached
	end

	local name, icon
	local window = 0.35
	if C_Spell and C_Spell.GetSpellInfo then
		local info = C_Spell.GetSpellInfo(spellID)
		if type(info) == "table" then
			name = info.name
			icon = info.iconID
			local castMs = tonumber(info.castTime) or 0
			local maxRng = tonumber(info.maxRange) or 0
			if castMs > 0 or maxRng > 8 then
				window = 1.8
			end
		end
	end
	if icon == nil then
		icon = M.SafeGetSpellTexture(spellID)
	end
	if not ns.IsNotSecret(name) then name = nil end
	if name == nil and icon == nil then return nil end

	local isHarmful = (C_Spell and C_Spell.IsSpellHarmful and C_Spell.IsSpellHarmful(spellID) == true) or false
	local isHelpful = (C_Spell and C_Spell.IsSpellHelpful and C_Spell.IsSpellHelpful(spellID) == true) or false
	local isSelfBuff = (C_Spell and C_Spell.IsSelfBuff and type(spellID) == "number" and C_Spell.IsSelfBuff(spellID) == true) or false
	local isAuto = (C_Spell and C_Spell.IsAutoAttackSpell and C_Spell.IsAutoAttackSpell(spellID) == true) or false
	local isRangedAuto = (C_Spell and C_Spell.IsRangedAutoAttackSpell and C_Spell.IsRangedAutoAttackSpell(spellID) == true) or false

	local desc = nil
	if C_Spell and C_Spell.GetSpellDescription then
		local rawDesc = C_Spell.GetSpellDescription(spellID)
		if ns.IsNotSecret(rawDesc) and type(rawDesc) == "string" and rawDesc ~= "" then
			desc = rawDesc
		end
	end
	local dataCached = (type(spellID) == "number" and C_Spell and C_Spell.IsSpellDataCached and C_Spell.IsSpellDataCached(spellID) == true) or false
	local descLoaded = (desc ~= nil) or isAuto or isRangedAuto or dataCached
	local requested = (cached and cached.requested) == true
	if not descLoaded and not requested and type(spellID) == "number" and C_Spell and C_Spell.RequestLoadSpellData then
		requested = true
		pcall(C_Spell.RequestLoadSpellData, spellID)
	end

	local schoolMask, canDamage, isHeal, isPeriodic, hasDirectHit, isAoE = ClassifySpellDescription(
		desc, isHarmful, isHelpful, isSelfBuff, isAuto, isRangedAuto
	)

	local meta = {
		name = name,
		icon = icon,
		window = window,
		schoolMask = schoolMask,
		canDamage = canDamage,
		isHeal = isHeal,
		isPeriodic = isPeriodic,
		hasDirectHit = hasDirectHit,
		isAoE = isAoE,
		isRangedAuto = isRangedAuto,
		descLoaded = descLoaded,
		requested = requested,
	}
	if type(spellID) == "number" then
		state.spellMetaCache[spellID] = meta
	end
	return meta
end

function M.ResolveSpellMeta(spellID)
	local meta = GetSpellMeta(spellID)
	if not meta then return nil, nil, 0.35 end
	return meta.name, meta.icon, meta.window
end

---------------------------------------------------------------------------
-- Bounded Ring, Prune & Target Capture Helpers
---------------------------------------------------------------------------
local function PushRing(list, maxLen, rec)
	table.insert(list, 1, rec)
	while #list > maxLen do
		list[#list] = nil
	end
end

local function StripRecentCast(list, spellID, name, now)
	if not list then return end
	local i = 1
	while i <= #list do
		local c = list[i]
		local sameSpell = (spellID ~= nil and c.spellID ~= nil and c.spellID == spellID)
			or (name ~= nil and c.name == name)
		if sameSpell and (now - c.castTime) <= 0.15 then
			table.remove(list, i)
		else
			i = i + 1
		end
	end
end

local function PruneOldRecords(now)
	if (now - state.lastPruneAt) < 1.5 then return end
	state.lastPruneAt = now

	for guid, rec in pairs(state.pendingSent) do
		if (now - rec.time) > 4.0 then
			state.pendingSent[guid] = nil
		end
	end
	if state.lastSent and (now - state.lastSent.time) > 4.0 then
		state.lastSent = nil
	end

	for tGUID, bucket in pairs(state.extTargetCasts) do
		if (now - bucket.lastAt) > 3.0 then
			state.extTargetCasts[tGUID] = nil
			state.extTargetCount = math.max(0, state.extTargetCount - 1)
		end
	end

	for cGUID, ch in pairs(state.extChannels) do
		if now > ch.expiresAt then
			state.extChannels[cGUID] = nil
		end
	end

	for cg, t in pairs(state.seenExtCastGUID) do
		if (now - t) > 2.5 then
			state.seenExtCastGUID[cg] = nil
		end
	end
end

local function ResolveSentTarget(targetName)
	if ns.IsNotSecret(targetName) and type(targetName) == "string" then
		if targetName == "" then
			return nil, "", true -- explicitly untargeted cast (e.g. Arcane Explosion / Whirlwind / Blizzard)
		end
		for i = 1, #SENT_TARGET_UNITS do
			local u = SENT_TARGET_UNITS[i]
			local nm = SafeUnitName(u)
			if nm and nm == targetName then
				return SafeUnitGUID(u), targetName, false
			end
		end
		return nil, targetName, false
	end
	return SafeUnitGUID("target"), SafeUnitName("target"), false
end

local function LookupPendingSentTarget(castGUID, spellID, now)
	if ns.IsNotSecret(castGUID) and castGUID ~= "" and state.pendingSent[castGUID] then
		local sent = state.pendingSent[castGUID]
		return sent.targetGUID, sent.targetName, sent.isUntargeted == true
	end
	local ls = state.lastSent
	if ls and (now - ls.time) <= 0.5 then
		local sid = ns.IsNotSecret(spellID) and spellID or nil
		if sid == nil or ls.spellID == nil or ls.spellID == sid then
			return ls.targetGUID, ls.targetName, ls.isUntargeted == true
		end
	end
	return SafeUnitGUID("target"), SafeUnitName("target"), false
end

---------------------------------------------------------------------------
-- Player / Pet / External Cast & Channel Recorders
---------------------------------------------------------------------------
local function RecordPlayerCast(castGUID, spellID)
	local now = GetTime()
	state.lastPlayerActivityAt = now
	PruneOldRecords(now)
	local meta = GetSpellMeta(spellID)
	if not meta then return end

	local targetGUID, targetName, isUntargeted = LookupPendingSentTarget(castGUID, spellID, now)
	local isAoE = meta.isAoE or isUntargeted
	local sid = ns.IsNotSecret(spellID) and spellID or nil

	local castSchool = meta.schoolMask
	local castIcon = meta.icon
	if meta.isRangedAuto then
		castSchool = IsEquippedRangedWand() and 126 or 1
		local rIcon = GetRangedWeaponIcon()
		if rIcon ~= nil then
			castIcon = rIcon
		end
	end

	if meta.canDamage then
		state.lastPlayerCastTime = now
		if meta.hasDirectHit then
			PushRing(state.playerDamageCasts, MAX_PLAYER_DMG_CASTS, {
				spellID = sid,
				name = meta.name,
				icon = castIcon,
				schoolMask = castSchool,
				isAoE = isAoE,
				targetGUID = targetGUID,
				targetName = targetName,
				castTime = now,
				window = meta.window,
				firstHitAt = 0,
				hitSchool = nil,
				hitGUID = nil,
			})
		end
	end

	if meta.isHeal then
		state.lastPlayerCastTime = now
		if meta.hasDirectHit then
			PushRing(state.playerHealCasts, MAX_PLAYER_HEAL_CASTS, {
				spellID = sid,
				name = meta.name,
				icon = castIcon,
				isAoE = isAoE,
				targetGUID = targetGUID,
				targetName = targetName,
				castTime = now,
				window = math.max(1.2, meta.window),
				firstHitAt = 0,
				hitGUID = nil,
			})
		end
	end
end

local function RecordPetCast(spellID)
	local meta = GetSpellMeta(spellID)
	local now = GetTime()
	if not meta or not meta.canDamage then return end
	state.lastPetCastTime = now
	if not meta.hasDirectHit then return end
	state.petCast = {
		name = meta.name,
		icon = meta.icon,
		schoolMask = meta.schoolMask,
		isAoE = meta.isAoE,
		targetGUID = SafeUnitGUID("pettarget"),
		time = now,
		firstHitAt = 0,
		hitGUID = nil,
	}
end

local function IsTrackedExternalUnit(unit)
	if not ns.IsNotSecret(unit) or type(unit) ~= "string" then return false end
	if unit == "player" or unit == "pet" then return false end
	if unit == "focus" or unit == "target" then return true end
	local p4 = unit:sub(1, 4)
	if p4 == "raid" or p4 == "boss" then return true end
	if unit:sub(1, 5) == "party" then return true end
	return unit:sub(1, 9) == "nameplate"
end

local function RecordExternalCast(unit, castGUID, spellID, isChannel)
	if not IsTrackedExternalUnit(unit) then return end
	if IsSameUnit(unit, "player") or IsSameUnit(unit, "pet") then return end

	local now = GetTime()
	PruneOldRecords(now)

	local meta = GetSpellMeta(spellID)
	if not meta or (not meta.canDamage and not meta.isHeal) then return end

	local targetToken = unit .. "target"
	local targetGUID = SafeUnitGUID(targetToken)
	local casterGUID = SafeUnitGUID(unit)

	-- A caster healing without targeting an ally is healing itself
	if meta.isHeal and not meta.canDamage then
		if not targetGUID or (UnitExists(targetToken) and UnitIsFriend(unit, targetToken) ~= true) then
			targetGUID = casterGUID
		end
	end

	local dedupeKey = nil
	if ns.IsNotSecret(castGUID) and castGUID ~= "" then
		dedupeKey = (isChannel and "ch:" or "c:") .. castGUID
		if state.seenExtCastGUID[dedupeKey] then return end
	end

	local sid = ns.IsNotSecret(spellID) and spellID or nil
	if isChannel then
		if targetGUID and state.extTargetCasts[targetGUID] then
			StripRecentCast(state.extTargetCasts[targetGUID].casts, sid, meta.name, now)
		end
		StripRecentCast(state.extAoECasts, sid, meta.name, now)
		if casterGUID then
			if dedupeKey then state.seenExtCastGUID[dedupeKey] = now end
			state.extChannels[casterGUID] = {
				name = meta.name,
				icon = meta.icon,
				schoolMask = meta.schoolMask,
				canDamage = meta.canDamage,
				isHeal = meta.isHeal,
				isAoE = meta.isAoE,
				targetGUID = targetGUID,
				expiresAt = now + 8.0,
			}
			return
		end
	end

	if not meta.hasDirectHit then return end

	local rec = {
		spellID = sid,
		name = meta.name,
		icon = meta.icon,
		schoolMask = meta.schoolMask,
		canDamage = meta.canDamage,
		isHeal = meta.isHeal,
		isAoE = meta.isAoE,
		castTime = now,
		window = math.max(0.55, meta.window),
		firstHitAt = 0,
		hitSchool = nil,
		hitGUID = nil,
	}

	if targetGUID then
		if dedupeKey then state.seenExtCastGUID[dedupeKey] = now end
		local bucket = state.extTargetCasts[targetGUID]
		if not bucket then
			if state.extTargetCount >= MAX_EXT_TARGETS then
				local oldestKey, oldestTime = nil, now + 1
				for k, b in pairs(state.extTargetCasts) do
					if b.lastAt < oldestTime then
						oldestTime = b.lastAt
						oldestKey = k
					end
				end
				if oldestKey then
					state.extTargetCasts[oldestKey] = nil
					state.extTargetCount = math.max(0, state.extTargetCount - 1)
				end
			end
			bucket = { lastAt = now, casts = {} }
			state.extTargetCasts[targetGUID] = bucket
			state.extTargetCount = state.extTargetCount + 1
		else
			bucket.lastAt = now
		end
		PushRing(bucket.casts, MAX_EXT_CASTS_PER_TARGET, rec)
	elseif meta.isAoE then
		if dedupeKey then state.seenExtCastGUID[dedupeKey] = now end
		PushRing(state.extAoECasts, MAX_EXT_AOE_CASTS, rec)
	end
end

---------------------------------------------------------------------------
-- Combat Activity & Auto-Attack State
---------------------------------------------------------------------------
function M.IsPlayerChanneling()
	if not state.playerChannel then return false end
	if UnitChannelInfo and UnitChannelInfo("player") == nil then
		state.playerChannel = nil
		return false
	end
	return true
end

function M.IsPlayerActivelyAttacking(now)
	now = now or GetTime()
	if state.autoAttacking or state.autoRepeating or M.IsPlayerChanneling() then
		return true
	end
	if UnitCastingInfo and UnitCastingInfo("player") ~= nil then
		return true
	end
	return (now - state.lastPlayerActivityAt) <= 3.0
end

function M.GetLastPlayerCastTime()
	return state.lastPlayerCastTime
end

function M.IsPetEngagedOn(db, unitTarget, now)
	now = now or GetTime()
	if not (db and db.showPet and UnitExists("pet") and IsSameUnit(unitTarget, "pettarget")) then
		return false
	end
	return UnitAffectingCombat("pet") == true or (now - state.lastPetCastTime) <= 3.0
end

function M.SetAutoAttacking(flag)
	state.autoAttacking = flag == true
end

function M.SetAutoRepeating(flag)
	state.autoRepeating = flag == true
end

function M.OnTargetChanged()
	if C_Spell and C_Spell.IsCurrentSpell then
		local cur = C_Spell.IsCurrentSpell(AUTO_ATTACK_SPELL_ID)
		if ns.IsNotSecret(cur) and cur == false then
			state.autoAttacking = false
		end
	end
end

function M.OnCombatEnd()
	state.autoAttacking = false
	state.autoRepeating = false
	PruneOldRecords(GetTime())
end

local function IsPlayerMeleeingUnit(unitTarget)
	if unitTarget ~= "target" then return false end
	local meleeActive = state.autoAttacking
	if C_Spell and C_Spell.IsCurrentSpell then
		local cur = C_Spell.IsCurrentSpell(AUTO_ATTACK_SPELL_ID)
		if ns.IsNotSecret(cur) then
			meleeActive = cur == true
		end
	end
	if not meleeActive then return false end
	if not InCombatLockdown() and CheckInteractDistance and CheckInteractDistance("target", 3) == false then
		return false
	end
	return true
end

local function IsPlayerAutoShootingUnit(unitTarget)
	return unitTarget == "target" and state.autoRepeating == true
end

---------------------------------------------------------------------------
-- Matching Helpers (Cast Ring, Active Channel, Target DoTs/HoTs)
---------------------------------------------------------------------------
local function ChannelTargetsUnit(ch, targetGUID, targetName)
	if ch.isAoE then return true end
	if targetGUID and ch.targetGUID then
		return targetGUID == ch.targetGUID
	end
	if targetName and ch.targetName and ch.targetName ~= "" then
		return targetName == ch.targetName
	end
	return true
end

local function MatchCastFromRing(list, now, isHeal, schoolMask, targetGUID, targetName)
	for i = 1, #list do
		local c = list[i]
		if (now - c.castTime) <= c.window then
			if (isHeal and c.isHeal ~= false) or (not isHeal and c.canDamage ~= false and SchoolsMatch(c.schoolMask, schoolMask)) then
				local targetOk = true
				if not c.isAoE then
					if targetGUID and c.targetGUID and targetGUID ~= c.targetGUID then
						targetOk = false
					elseif (not targetGUID or not c.targetGUID) and targetName and c.targetName and c.targetName ~= "" and targetName ~= c.targetName then
						targetOk = false
					end
				end
				if targetOk then
					if c.firstHitAt == 0 then
						c.firstHitAt = now
						if ns.IsNotSecret(schoolMask) then c.hitSchool = schoolMask end
						if targetGUID then c.hitGUID = targetGUID end
						return c.name, c.icon
					elseif c.isAoE and (now - c.firstHitAt) <= 0.08 then
						local schoolOk = isHeal or c.hitSchool == nil or not ns.IsNotSecret(schoolMask) or schoolMask == c.hitSchool
						local sameMob = (c.hitGUID ~= nil and targetGUID ~= nil and targetGUID == c.hitGUID)
						if schoolOk and not sameMob then
							return c.name, c.icon
						end
					end
				end
			end
		end
	end
	return nil, nil
end

local function MatchLiveTargetTargetChannel(unitTarget, isHeal, schoolMask)
	local tt = unitTarget .. "target"
	if not (UnitChannelInfo and UnitExists(tt)) then return nil, nil end
	local samePlayer = UnitIsUnit(tt, "player")
	if ns.IsNotSecret(samePlayer) then
		if samePlayer == true then return nil, nil end
	elseif UnitChannelInfo("player") ~= nil then
		return nil, nil
	end
	if IsSameUnit(tt, "pet") then return nil, nil end
	local chName, _, _, _, _, _, _, chSpellID = UnitChannelInfo(tt)
	if not (ns.IsNotSecret(chSpellID) and type(chSpellID) == "number") then return nil, nil end
	local meta = GetSpellMeta(chSpellID)
	if not meta then return nil, nil end
	local safeName = meta.name or (ns.IsNotSecret(chName) and chName or nil)
	if isHeal then
		if meta.isHeal then return safeName, meta.icon end
	elseif meta.canDamage and SchoolsMatch(meta.schoolMask, schoolMask) then
		return safeName, meta.icon
	end
	return nil, nil
end

local function MatchExternalChannel(targetGUID, now, isHeal, schoolMask)
	if not targetGUID then return nil, nil end
	for cGUID, ch in pairs(state.extChannels) do
		if now > ch.expiresAt then
			state.extChannels[cGUID] = nil
		elseif ch.targetGUID == targetGUID or ch.isAoE then
			if isHeal and ch.isHeal then
				return ch.name, ch.icon
			elseif not isHeal and ch.canDamage and SchoolsMatch(ch.schoolMask, schoolMask) then
				return ch.name, ch.icon
			end
		end
	end
	return nil, nil
end

local function MatchTargetAura(unitTarget, isHeal, schoolMask, preferPlayer)
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil, nil, nil end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() == true then
		return nil, nil, nil
	end
	if not (ns.IsNotSecret(unitTarget) and type(unitTarget) == "string" and UnitExists(unitTarget)) then
		return nil, nil, nil
	end
	local filter = isHeal and "HELPFUL" or "HARMFUL"
	local bestName, bestIcon, bestFromPlayer = nil, nil, false

	for i = 1, MAX_AURA_SCAN do
		local indexSecret = C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
			and C_Secrets.ShouldUnitAuraIndexBeSecret(unitTarget, i, filter) == true
		if not indexSecret then
			local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unitTarget, i, filter)
			if not ok or not aura then break end
			local sid = aura.spellId
			if ns.IsNotSecret(sid) and type(sid) == "number" then
				local meta = GetSpellMeta(sid)
				if meta and meta.isPeriodic then
					local matches
					if isHeal then
						matches = meta.isHeal == true
					else
						matches = (meta.canDamage == true) and SchoolsMatch(meta.schoolMask, schoolMask)
					end
					if matches then
						local fromPlayer = ns.IsNotSecret(aura.isFromPlayerOrPlayerPet) and aura.isFromPlayerOrPlayerPet == true
						local aName = (ns.IsNotSecret(aura.name) and aura.name) or meta.name
						local aIcon = aura.icon
						if aIcon == nil then
							aIcon = meta.icon
						end
						if fromPlayer and preferPlayer then
							return aName, aIcon, true
						end
						if bestIcon == nil and bestName == nil then
							bestName = aName
							bestIcon = aIcon
							bestFromPlayer = fromPlayer
						end
					end
				end
			end
		end
	end
	return bestName, bestIcon, bestFromPlayer
end

local function MatchPetCast(now, schoolMask, targetGUID, petOnUnit, forceMatch)
	local pc = state.petCast
	if not (pc and (now - pc.time) <= 0.55 and SchoolsMatch(pc.schoolMask, schoolMask)) then
		return nil, nil
	end
	if not (forceMatch or pc.isAoE or petOnUnit or (targetGUID and pc.targetGUID and targetGUID == pc.targetGUID)) then
		return nil, nil
	end
	if pc.firstHitAt == 0 then
		pc.firstHitAt = now
		pc.hitGUID = targetGUID
		return pc.name, pc.icon
	elseif pc.isAoE and (now - pc.firstHitAt) <= 0.08 and (not targetGUID or not pc.hitGUID or targetGUID ~= pc.hitGUID) then
		return pc.name, pc.icon
	end
	return nil, nil
end

---------------------------------------------------------------------------
-- Public Resolvers Called by Events.lua
---------------------------------------------------------------------------
-- Returns: spellName, spellIcon, sourceTag ("player" | "pet" | "external")
function M.ResolveDamageHit(unitTarget, schoolMask, isCrit, petOnlyHit, db)
	local now = GetTime()
	local targetGUID = SafeUnitGUID(unitTarget)
	local targetName = SafeUnitName(unitTarget)

	-- 0. Pet-only path (e.g. group mode where pet is fighting an off-target mob)
	if petOnlyHit then
		local petName, petIcon = MatchPetCast(now, schoolMask, targetGUID, true, true)
		if petName ~= nil or petIcon ~= nil then
			return petName, petIcon, "pet"
		end
		if ns.IsNotSecret(schoolMask) and schoolMask == 1 then
			return "Pet", PET_MELEE_ICON, "pet"
		end
		return "Pet", M.GetSchoolFallbackIcon(schoolMask), "pet"
	end

	-- 1. Player's active channel (strictly matched to target & school)
	if M.IsPlayerChanneling() and state.playerChannel then
		local ch = state.playerChannel
		if ch.canDamage and SchoolsMatch(ch.schoolMask, schoolMask) and ChannelTargetsUnit(ch, targetGUID, targetName) then
			return ch.name, ch.icon, "player"
		end
	end

	-- 2. Player's recent direct damage casts (strictly matched to target & school; buffs/heals/pure-DoTs excluded)
	local pName, pIcon = MatchCastFromRing(state.playerDamageCasts, now, false, schoolMask, targetGUID, targetName)
	if pName ~= nil or pIcon ~= nil then
		return pName, pIcon, "player"
	end

	-- 3. Player's pet recent cast on this exact target
	local petOnUnit = M.IsPetEngagedOn(db, unitTarget, now)
	local petName, petIcon = MatchPetCast(now, schoolMask, targetGUID, petOnUnit, false)
	if petName ~= nil or petIcon ~= nil then
		return petName, petIcon, "pet"
	end

	-- 4. External attackers' recent casts & channels aimed at this exact unit
	if targetGUID then
		local bucket = state.extTargetCasts[targetGUID]
		if bucket then
			local eName, eIcon = MatchCastFromRing(bucket.casts, now, false, schoolMask, targetGUID, targetName)
			if eName ~= nil or eIcon ~= nil then
				return eName, eIcon, "external"
			end
		end
		local ecName, ecIcon = MatchExternalChannel(targetGUID, now, false, schoolMask)
		if ecName ~= nil or ecIcon ~= nil then
			return ecName, ecIcon, "external"
		end
	end

	-- 5. Live channel check on unitTarget's own target (catches ungrouped open-world casters / NPCs without nameplates)
	local ttName, ttIcon = MatchLiveTargetTargetChannel(unitTarget, false, schoolMask)
	if ttName ~= nil or ttIcon ~= nil then
		return ttName, ttIcon, "external"
	end

	-- 6. Recent external untargeted AoE cast matching school (e.g. party Blizzard / Consecration / Whirlwind)
	local aoeName, aoeIcon = MatchCastFromRing(state.extAoECasts, now, false, schoolMask, targetGUID, targetName)
	if aoeName ~= nil or aoeIcon ~= nil then
		return aoeName, aoeIcon, "external"
	end

	-- 7. Active periodic DoTs on this unit matching schoolMask (magic DoTs; physical bleeds only when not crit & nobody actively meleeing)
	local isPhys = ns.IsNotSecret(schoolMask) and schoolMask == 1
	local playerMelee = IsPlayerMeleeingUnit(unitTarget)
	local playerShoot = IsPlayerAutoShootingUnit(unitTarget)
	local allowAuraMatch = (not isPhys) or (not isCrit and not playerMelee and not playerShoot and not UnitExists(unitTarget .. "target"))
	if allowAuraMatch then
		local aName, aIcon, fromPlayer = MatchTargetAura(unitTarget, false, schoolMask, M.IsPlayerActivelyAttacking(now))
		if aName ~= nil or aIcon ~= nil then
			return aName, aIcon, fromPlayer and "player" or "external"
		end
	end

	-- 8. Player's own weapon auto-attack / auto-shot / wand Shoot (ONLY when player is genuinely attacking THIS target)
	local isWand = playerShoot and IsEquippedRangedWand()
	if playerShoot and ((isWand and not isPhys) or (not isWand and isPhys)) then
		local rIcon = GetRangedWeaponIcon()
		if rIcon ~= nil then
			return nil, rIcon, "player"
		end
	end
	if isPhys and playerMelee then
		local mhIcon = GetMainHandIcon()
		if mhIcon ~= nil then
			return nil, mhIcon, "player"
		end
	end
	if isPhys and petOnUnit then
		return "Pet", PET_MELEE_ICON, "pet"
	end

	-- 9. Honest combat-school fallback icon (never stamps the player's own weapon onto someone else's hit)
	local srcTag = ((isPhys and (playerMelee or (playerShoot and not isWand))) or (isWand and not isPhys)) and "player" or "external"
	return nil, M.GetSchoolFallbackIcon(schoolMask), srcTag
end

-- Returns: spellName, spellIcon, sourceTag ("player" | "external")
function M.ResolveHealHit(unitTarget, isSelf)
	local now = GetTime()
	local targetGUID = SafeUnitGUID(unitTarget)
	local targetName = SafeUnitName(unitTarget)

	-- 1. Player's active healing channel (e.g. Tranquility / Health Funnel)
	if M.IsPlayerChanneling() and state.playerChannel and state.playerChannel.isHeal then
		local ch = state.playerChannel
		if ChannelTargetsUnit(ch, targetGUID, targetName) then
			return ch.name, ch.icon, "player"
		end
	end

	-- 2. Player's recent direct healing cast targeting this unit
	local pName, pIcon = MatchCastFromRing(state.playerHealCasts, now, true, nil, targetGUID, targetName)
	if pName ~= nil or pIcon ~= nil then
		return pName, pIcon, "player"
	end

	-- 3. External healer's recent cast targeting this unit
	if not isSelf and targetGUID then
		local bucket = state.extTargetCasts[targetGUID]
		if bucket then
			local eName, eIcon = MatchCastFromRing(bucket.casts, now, true, nil, targetGUID, targetName)
			if eName ~= nil or eIcon ~= nil then
				return eName, eIcon, "external"
			end
		end
		local ecName, ecIcon = MatchExternalChannel(targetGUID, now, true, nil)
		if ecName ~= nil or ecIcon ~= nil then
			return ecName, ecIcon, "external"
		end
	end

	-- 4. Active HoTs on the unit (Renew, Rejuvenation, Regrowth)
	local aName, aIcon, fromPlayer = MatchTargetAura(unitTarget, true, nil, isSelf or M.IsPlayerActivelyAttacking(now))
	if aName ~= nil or aIcon ~= nil then
		return aName, aIcon, fromPlayer and "player" or "external"
	end

	if isSelf then
		return nil, nil, "player"
	end
	return nil, HEAL_FALLBACK_ICON, "external"
end

---------------------------------------------------------------------------
-- Event Wiring (Player/Pet Casts + External Casts Targeting Observed Units)
---------------------------------------------------------------------------
function M.Init()
	if state.playerEvents then return end

	local pFrame = CreateFrame("Frame")
	pFrame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player", "pet")
	pFrame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player", "pet")
	pFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
	pFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player", "pet")
	pFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player", "pet")
	pFrame:SetScript("OnEvent", function(_, event, unit, arg2, arg3, arg4)
		if not ns.IsNotSecret(unit) then return end
		if event == "UNIT_SPELLCAST_SENT" then
			if unit == "player" then
				local targetName, castGUID, spellID = arg2, arg3, arg4
				local now = GetTime()
				state.lastPlayerActivityAt = now
				PruneOldRecords(now)
				local tGUID, tName, isUntargeted = ResolveSentTarget(targetName)
				local rec = {
					targetGUID = tGUID,
					targetName = tName,
					isUntargeted = isUntargeted,
					spellID = ns.IsNotSecret(spellID) and spellID or nil,
					time = now,
				}
				if ns.IsNotSecret(castGUID) and castGUID ~= "" then
					state.pendingSent[castGUID] = rec
				end
				state.lastSent = rec
			end
		elseif event == "UNIT_SPELLCAST_START" then
			if unit == "player" then
				state.playerChannel = nil
				state.lastPlayerActivityAt = GetTime()
			end
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			local castGUID, spellID = arg2, arg3
			if unit == "player" then
				RecordPlayerCast(castGUID, spellID)
			elseif unit == "pet" then
				RecordPetCast(spellID)
			end
		elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
			local castGUID, spellID = arg2, arg3
			if unit == "player" then
				local meta = GetSpellMeta(spellID)
				local now = GetTime()
				state.lastPlayerActivityAt = now
				if meta then
					local sid = ns.IsNotSecret(spellID) and spellID or nil
					StripRecentCast(state.playerDamageCasts, sid, meta.name, now)
					StripRecentCast(state.playerHealCasts, sid, meta.name, now)
					local tGUID, tName, isUntargeted = LookupPendingSentTarget(castGUID, spellID, now)
					state.playerChannel = {
						name = meta.name,
						icon = meta.icon,
						schoolMask = meta.schoolMask,
						canDamage = meta.canDamage,
						isHeal = meta.isHeal,
						isAoE = meta.isAoE or isUntargeted,
						targetGUID = tGUID,
						targetName = tName,
					}
					if meta.canDamage or meta.isHeal then
						state.lastPlayerCastTime = now
					end
				else
					state.playerChannel = nil
				end
			elseif unit == "pet" then
				RecordPetCast(spellID)
			end
		elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
			if unit == "player" then
				if UnitChannelInfo and UnitChannelInfo("player") ~= nil then return end
				state.playerChannel = nil
			end
		end
	end)
	state.playerEvents = pFrame

	-- Track other attackers' completed casts & channels so targeting a mob already under attack shows accurate spell icons
	local eFrame = CreateFrame("Frame")
	eFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	eFrame:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	eFrame:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	eFrame:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
		local db = ns.db
		if not (db and db.enabled) then return end
		if not IsTrackedExternalUnit(unit) then return end
		if IsSameUnit(unit, "player") or IsSameUnit(unit, "pet") then return end
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			RecordExternalCast(unit, castGUID, spellID, false)
		elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
			RecordExternalCast(unit, castGUID, spellID, true)
		elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
			local cGUID = SafeUnitGUID(unit)
			if cGUID and state.extChannels[cGUID] then
				state.extChannels[cGUID] = nil
			end
		end
	end)
	state.externalEvents = eFrame
end
