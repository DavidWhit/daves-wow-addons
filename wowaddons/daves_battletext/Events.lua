-- daves_battletext / Events.lua
-- Forever-native, secret-safe combat & notification event router (zero CLEU, zero taint):
-- combines COMBAT_TEXT_UPDATE, UNIT_COMBAT (with target-bound SpellMatch correlation),
-- SPELL_ACTIVATION_OVERLAY_GLOW_SHOW, UNIT_HEALTH / UNIT_POWER_UPDATE vitals,
-- UPDATE_STEALTH, and CHAT_MSG_* loot/XP/rep/honor streams.

local _, ns = ...

local state = {
	recentDedupe = {},
	recentProcs = {},
	lastProcSoundAt = 0,
	lastCritSoundAt = 0,
	lastLowHealthAt = 0,
	lastLowManaAt = 0,
	lowHealthWarned = false,
	lowManaWarned = false,
	pendingCVarSync = false,
	pendingCVarToggle = false,
	lastCombo = 0,
	wasStealthed = false,
	playerUnitEvents = nil,
}

---------------------------------------------------------------------------
-- Blizzard Stock Floating Combat Text CVar Sync (Combat-Guarded + Snapshot)
---------------------------------------------------------------------------
local BLIZZ_FCT_CVARS = {
	{ name = "floatingCombatTextCombatDamage_v2", defaultOn = "1" },
	{ name = "floatingCombatTextCombatHealing_v2", defaultOn = "1" },
	{ name = "floatingCombatTextCombatLogPeriodicSpells_v2", defaultOn = "1" },
	{ name = "floatingCombatTextPetMeleeDamage_v2", defaultOn = "1" },
	{ name = "floatingCombatTextPetSpellDamage_v2", defaultOn = "1" },
	{ name = "floatingCombatTextCombatHealingAbsorbTarget_v2", defaultOn = "1" },
	{ name = "floatingCombatTextCombatHealingAbsorbSelf_v2", defaultOn = "1" },
	{ name = "enableFloatingCombatText", defaultOn = nil },
}

local function RestoreBlizzFCTCVars(db, fromToggle)
	if not (C_CVar and C_CVar.GetCVar and C_CVar.SetCVar) then return end
	local saved = (type(db.savedBlizzCVars) == "table") and db.savedBlizzCVars or nil
	for i = 1, #BLIZZ_FCT_CVARS do
		local spec = BLIZZ_FCT_CVARS[i]
		local cur = C_CVar.GetCVar(spec.name)
		if cur ~= nil then
			local targetVal = saved and saved[spec.name]
			if targetVal == nil and fromToggle then
				targetVal = spec.defaultOn
			end
			if targetVal ~= nil and tostring(cur) ~= tostring(targetVal) then
				pcall(C_CVar.SetCVar, spec.name, tostring(targetVal))
			end
		end
	end
	db.savedBlizzCVars = nil
end

function ns.SyncBlizzFCT(fromToggle)
	local db = ns.db
	if not db then return end
	local wantHide = (db.enabled ~= false) and (db.hideBlizzFCT == true)
	if not wantHide and not fromToggle and type(db.savedBlizzCVars) ~= "table" then
		return
	end
	if InCombatLockdown() then
		state.pendingCVarSync = true
		state.pendingCVarToggle = state.pendingCVarToggle or (fromToggle == true)
		return
	end
	state.pendingCVarSync = false
	state.pendingCVarToggle = false
	if not (C_CVar and C_CVar.GetCVar and C_CVar.SetCVar) then return end

	if wantHide then
		local saved = (type(db.savedBlizzCVars) == "table") and db.savedBlizzCVars or {}
		for i = 1, #BLIZZ_FCT_CVARS do
			local name = BLIZZ_FCT_CVARS[i].name
			if saved[name] == nil then
				local cur = C_CVar.GetCVar(name)
				if cur ~= nil and ns.IsNotSecret(cur) then
					saved[name] = tostring(cur)
				end
			end
		end
		db.savedBlizzCVars = saved
		for i = 1, #BLIZZ_FCT_CVARS do
			local name = BLIZZ_FCT_CVARS[i].name
			local cur = C_CVar.GetCVar(name)
			if cur ~= nil and tostring(cur) ~= "0" then
				pcall(C_CVar.SetCVar, name, "0")
			end
		end
		-- Keep COMBAT_TEXT_UPDATE feeding Dave's Battle Text even when Blizzard's self-SCT is hidden
		if C_CombatText and C_CombatText.SetActiveUnit then
			pcall(C_CombatText.SetActiveUnit, "player")
		end
	else
		RestoreBlizzFCTCVars(db, fromToggle)
	end
end

function ns:PLAYER_LOGOUT()
	local db = ns.db
	if not (db and type(db.savedBlizzCVars) == "table") then return end
	if InCombatLockdown() then return end
	RestoreBlizzFCTCVars(db, false)
end

function ns.SyncInitialStealth()
	state.wasStealthed = (IsStealthed and IsStealthed() == true) or false
end

---------------------------------------------------------------------------
-- Deduplicate "target" / "focus" vs "nameplateN" firing UNIT_COMBAT on the same hit
---------------------------------------------------------------------------
local function IsDuplicateHit(unit, action, amount, schoolMask)
	local now = GetTime()
	local guid = UnitGUID(unit)
	if ns.IsNotSecret(guid) and guid ~= "" and ns.IsNotSecret(amount) and ns.IsNotSecret(schoolMask) then
		local key = guid .. ":" .. tostring(action) .. ":" .. tostring(amount) .. ":" .. tostring(schoolMask)
		local prev = state.recentDedupe[key]
		if prev and (now - prev) < 0.04 then
			return true
		end
		state.recentDedupe[key] = now
		return false
	end

	-- Fallback when GUID/amount/schoolMask is secret: dedupe nameplate against target/focus
	if unit ~= "target" and unit ~= "player" and unit ~= "pet" then
		local sameTarget = UnitIsUnit(unit, "target")
		if ns.IsNotSecret(sameTarget) and sameTarget then
			return true
		end
		if unit ~= "focus" then
			local sameFocus = UnitIsUnit(unit, "focus")
			if ns.IsNotSecret(sameFocus) and sameFocus then
				return true
			end
		end
	end
	return false
end

local function PruneDedupe()
	local now = GetTime()
	local cutoff = now - 1.0
	for k, t in pairs(state.recentDedupe) do
		if t < cutoff then
			state.recentDedupe[k] = nil
		end
	end
	local procCutoff = now - 4.0
	for k, t in pairs(state.recentProcs) do
		if t < procCutoff then
			state.recentProcs[k] = nil
		end
	end
end

local function ShouldEmitProc(procKey)
	local now = GetTime()
	if procKey and procKey ~= "" then
		local prev = state.recentProcs[procKey]
		if prev and (now - prev) < 2.0 then
			return false
		end
		state.recentProcs[procKey] = now
	end
	return true
end

local function PlayProcSoundThrottled(db)
	if not (db and db.playProcSound) then return end
	local now = GetTime()
	if (now - state.lastProcSoundAt) < 1.5 then return end
	state.lastProcSoundAt = now
	ns.Sound("IG_QUEST_LIST_COMPLETE")
end

local function EmitLowHealthAlert(db)
	local now = GetTime()
	if (now - state.lastLowHealthAt) < 6.0 then return end
	state.lowHealthWarned = true
	state.lastLowHealthAt = now
	if db.playLowVitalSound then ns.Sound("RAID_WARNING") end
	local wr, wg, wb = ns.GetColor("warning")
	ns.EmitText({ lane = "notifications", rawText = "LOW HEALTH!", isCrit = true, r = wr, g = wg, b = wb })
end

local function EmitLowManaAlert(db)
	local now = GetTime()
	if (now - state.lastLowManaAt) < 6.0 then return end
	state.lowManaWarned = true
	state.lastLowManaAt = now
	if db.playLowVitalSound then ns.Sound("ALARM_CLOCK_WARNING_3") end
	local er, eg, eb = ns.GetColor("energize")
	ns.EmitText({ lane = "notifications", rawText = "LOW MANA!", isCrit = true, r = er, g = eg, b = eb })
end

---------------------------------------------------------------------------
-- UNIT_COMBAT (Outgoing Target/Nameplate Hits + Pet + Player Fallback)
---------------------------------------------------------------------------
function ns:UNIT_COMBAT(unitTarget, action, flagText, amount, schoolMask)
	local db = ns.db
	if not (db and db.enabled and unitTarget) then return end
	if not ns.IsNotSecret(action) then return end

	-- Player incoming is already handled by COMBAT_TEXT_UPDATE (avoid double incoming text & double Summary counts).
	if unitTarget == "player" then
		return
	end
	if unitTarget ~= "pet" then
		local isSelf = UnitIsUnit(unitTarget, "player")
		if ns.IsNotSecret(isSelf) and isSelf then
			return
		end
	end

	local isPet = (unitTarget == "pet")
	local petOnlyHit = false
	if isPet and not db.showPet then return end
	if not isPet then
		local isTarget = (unitTarget == "target")
		local isFocus = (unitTarget == "focus")
		local isNameplate = (unitTarget:sub(1, 9) == "nameplate")
		if not (isTarget or isFocus or isNameplate) then return end

		-- In parties/raids, default to self & pet only unless showPartyDamage is enabled
		if IsInGroup and IsInGroup() and not db.showPartyDamage then
			local now = GetTime()
			local sm = ns.SpellMatch
			if action == "HEAL" then
				if not isTarget then return end
				local lastCast = sm and sm.GetLastPlayerCastTime() or 0
				if not ((sm and sm.IsPlayerChanneling()) or (now - lastCast) <= 2.0) then
					return
				end
			else
				if isTarget then
					local playerActive = sm and sm.IsPlayerActivelyAttacking(now) or false
					if not playerActive then
						if not (sm and sm.IsPetEngagedOn(db, unitTarget, now)) then
							return
						end
						petOnlyHit = true
					end
				elseif isNameplate then
					if not (sm and sm.IsPetEngagedOn(db, unitTarget, now)) then
						return
					end
					petOnlyHit = true
				else
					return
				end
			end
		end
	end

	if IsDuplicateHit(unitTarget, action, amount, schoolMask) then return end

	local isFriend = UnitIsFriend("player", unitTarget) == true
	local isCrit = ns.IsNotSecret(flagText) and (flagText == "CRITICAL")

	if action == "WOUND" then
		-- UNIT_COMBAT("pet", "WOUND") is incoming damage TAKEN by your pet, not outgoing pet damage
		if isPet then
			if not db.showIncoming then return end
			if amount == nil then return end
			local pr, pg, pb = ns.GetColor("pet")
			if ns.IsSecret(amount) then
				ns.EmitText({
					lane = "incoming",
					secretFormat = "-%s",
					secretValue = AbbreviateNumbers(amount),
					isCrit = isCrit,
					r = pr, g = pg, b = pb,
				})
				return
			end
			if amount <= 0 or amount < (db.minDamage or 0) then return end
			ns.EmitText({
				lane = "incoming",
				prefix = "-",
				amount = amount,
				spell = "Pet",
				isCrit = isCrit,
				mergeKey = "pet_taken",
				r = pr, g = pg, b = pb,
			})
			return
		end

		if isFriend then return end
		if not db.showOutgoing then return end
		if amount == nil then return end
		local isSecretAmt = ns.IsSecret(amount)
		if not isSecretAmt and (amount <= 0 or amount < (db.minDamage or 0)) then return end
		local spellName, spellIcon, sourceTag = nil, nil, "external"
		if ns.SpellMatch and ns.SpellMatch.ResolveDamageHit then
			spellName, spellIcon, sourceTag = ns.SpellMatch.ResolveDamageHit(unitTarget, schoolMask, isCrit, petOnlyHit, db)
		end
		if isSecretAmt then
			local _, sr, sg, sb = ns.GetSchoolInfo(schoolMask)
			if isCrit and db.playCritSound then
				local now = GetTime()
				if (now - state.lastCritSoundAt) >= 0.25 then
					state.lastCritSoundAt = now
					ns.Sound("UI_BONUS_LOOT_ROLL_END")
				end
			end
			ns.EmitText({
				lane = "outgoing",
				secretFormat = "%s",
				secretValue = AbbreviateNumbers(amount),
				icon = spellIcon,
				isCrit = isCrit,
				r = sr, g = sg, b = sb,
			})
			return
		end

		local schoolName, sr, sg, sb = ns.GetSchoolInfo(schoolMask)
		if not spellName and ns.IsNotSecret(schoolMask) and schoolMask > 1 then
			spellName = schoolName
		end

		if sourceTag ~= "external" and ns.RecordCombatHit then
			ns.RecordCombatHit("damage", spellName or schoolName, ns.IsNotSecret(spellIcon) and spellIcon or nil, amount)
		end
		if isCrit and db.playCritSound then
			local now = GetTime()
			if (now - state.lastCritSoundAt) >= 0.25 then
				state.lastCritSoundAt = now
				ns.Sound("UI_BONUS_LOOT_ROLL_END")
			end
		end

		local iconKey = ns.IsNotSecret(spellIcon) and tostring(spellIcon) or ""
		local mergeKey
		if sourceTag == "player" and spellName then
			mergeKey = "p:" .. spellName
		elseif sourceTag == "pet" then
			mergeKey = "pet:" .. (spellName or schoolName)
		else
			mergeKey = (sourceTag or "ext") .. ":" .. (spellName or schoolName) .. ":" .. iconKey
		end

		ns.EmitText({
			lane = "outgoing",
			amount = amount,
			spell = spellName,
			icon = spellIcon,
			isCrit = isCrit,
			suffix = isCrit and "!" or "",
			mergeKey = mergeKey,
			r = sr, g = sg, b = sb,
		})
	elseif action == "HEAL" then
		if not db.showHealing then return end
		if not isFriend and not isPet then return end
		if amount == nil then return end
		local isSecretAmt = ns.IsSecret(amount)
		if not isSecretAmt and (amount <= 0 or amount < (db.minHeal or 0)) then return end
		local hr, hg, hb = ns.GetColor(isCrit and "healCrit" or "heal")
		local spellName, spellIcon, sourceTag = nil, nil, "external"
		if ns.SpellMatch and ns.SpellMatch.ResolveHealHit then
			spellName, spellIcon, sourceTag = ns.SpellMatch.ResolveHealHit(unitTarget, false)
		end
		if isSecretAmt then
			ns.EmitText({
				lane = "healing",
				secretFormat = "+%s",
				secretValue = AbbreviateNumbers(amount),
				icon = spellIcon,
				isCrit = isCrit,
				r = hr, g = hg, b = hb,
			})
			return
		end

		if sourceTag ~= "external" and ns.RecordCombatHit then
			ns.RecordCombatHit("healing", spellName or "Heal", ns.IsNotSecret(spellIcon) and spellIcon or nil, amount)
		end

		local iconKey = ns.IsNotSecret(spellIcon) and tostring(spellIcon) or ""
		ns.EmitText({
			lane = "healing",
			prefix = "+",
			amount = amount,
			spell = spellName,
			icon = spellIcon,
			isCrit = isCrit,
			mergeKey = (sourceTag or "ext") .. ":" .. (spellName or "Heal") .. ":" .. iconKey,
			r = hr, g = hg, b = hb,
		})
	elseif db.showMitigations and (not isFriend) and db.showOutgoing then
		local label = nil
		if action == "MISS" then label = "Miss"
		elseif action == "DODGE" then label = "Dodge"
		elseif action == "PARRY" then label = "Parry"
		elseif action == "BLOCK" then label = "Block"
		elseif action == "RESIST" then label = "Resist"
		elseif action == "ABSORB" then label = "Absorb"
		elseif action == "IMMUNE" then label = "Immune"
		elseif action == "EVADE" then label = "Evade"
		elseif action == "DEFLECT" then label = "Deflect"
		elseif action == "REFLECT" then label = "Reflect"
		end
		if label then
			local mr, mg, mb = ns.GetColor("mitigation")
			ns.EmitText({
				lane = "outgoing",
				rawText = label,
				r = mr, g = mg, b = mb,
			})
		end
	end
end

---------------------------------------------------------------------------
-- COMBAT_TEXT_UPDATE (Player Incoming Damage, Heals, Procs, Energize, State)
---------------------------------------------------------------------------
function ns:COMBAT_TEXT_UPDATE(msgType)
	local db = ns.db
	if not (db and db.enabled and msgType) then return end
	if not (C_CombatText and C_CombatText.GetCurrentEventInfo) then return end

	local data, arg3, arg4 = C_CombatText.GetCurrentEventInfo()

	-- Incoming damage (physical / spell / crit)
	if msgType == "DAMAGE" or msgType == "DAMAGE_CRIT" or msgType == "SPELL_DAMAGE" or msgType == "SPELL_DAMAGE_CRIT" or msgType == "DAMAGE_SHIELD" then
		if not db.showIncoming or data == nil then return end
		local isCrit = (msgType == "DAMAGE_CRIT" or msgType == "SPELL_DAMAGE_CRIT")
		local isSpell = (msgType == "SPELL_DAMAGE" or msgType == "SPELL_DAMAGE_CRIT")
		local cr, cg, cb = ns.GetColor(isSpell and "incomingSpell" or "incomingPhysical")
		if ns.IsSecret(data) then
			ns.EmitText({
				lane = "incoming",
				secretFormat = "-%s",
				secretValue = AbbreviateNumbers(data),
				isCrit = isCrit,
				r = cr, g = cg, b = cb,
			})
			return
		end
		local amt = tonumber(data) or 0
		if amt <= 0 or amt < (db.minDamage or 0) then return end
		if ns.RecordCombatHit then ns.RecordCombatHit("taken", isSpell and "Spell Damage" or "Melee Damage", nil, amt) end
		ns.EmitText({
			lane = "incoming",
			prefix = "-",
			amount = amt,
			spell = isSpell and "Spell" or nil,
			isCrit = isCrit,
			mergeKey = isSpell and "in_spell" or "in_phys",
			stagger = true,
			r = cr, g = cg, b = cb,
		})
	-- Incoming healing (including absorb/crit-absorb variants)
	elseif msgType == "HEAL" or msgType == "HEAL_CRIT" or msgType == "PERIODIC_HEAL" or msgType == "PERIODIC_HEAL_CRIT"
		or msgType == "HEAL_ABSORB" or msgType == "PERIODIC_HEAL_ABSORB" or msgType == "HEAL_CRIT_ABSORB" then
		if not db.showHealing or arg3 == nil then return end
		local isCrit = (msgType == "HEAL_CRIT" or msgType == "PERIODIC_HEAL_CRIT" or msgType == "HEAL_CRIT_ABSORB")
		local cr, cg, cb = ns.GetColor(isCrit and "healCrit" or "heal")
		if ns.IsSecret(arg3) then
			local recentHealIcon = nil
			if ns.SpellMatch and ns.SpellMatch.ResolveHealHit then
				recentHealIcon = select(2, ns.SpellMatch.ResolveHealHit("player", true))
			end
			ns.EmitText({
				lane = "healing",
				secretFormat = "+%s",
				secretValue = AbbreviateNumbers(arg3),
				icon = recentHealIcon,
				isCrit = isCrit,
				r = cr, g = cg, b = cb,
			})
			return
		end
		local amt = tonumber(arg3) or 0
		if amt <= 0 or amt < (db.minHeal or 0) then return end
		local caster = (ns.IsNotSecret(data) and data ~= "") and data or nil
		local selfName = UnitName("player")
		if ns.IsNotSecret(selfName) and caster == selfName then caster = nil end
		local recentHealName, healIcon, healSource = nil, nil, "player"
		if caster == nil and ns.SpellMatch and ns.SpellMatch.ResolveHealHit then
			recentHealName, healIcon, healSource = ns.SpellMatch.ResolveHealHit("player", true)
		end
		local healLabel = caster or recentHealName
		if caster == nil and healSource ~= "external" and ns.RecordCombatHit then
			ns.RecordCombatHit("healing", recentHealName or "Heal", ns.IsNotSecret(healIcon) and healIcon or nil, amt)
		end
		ns.EmitText({
			lane = "healing",
			prefix = "+",
			amount = amt,
			spell = healLabel,
			icon = healIcon,
			isCrit = isCrit,
			mergeKey = "in_heal_" .. tostring(healLabel or "self"),
			r = cr, g = cg, b = cb,
		})
	-- Incoming partial & full mitigations (preserve damage taken & mitigated amount; show shield icon for Block!)
	elseif msgType == "BLOCK" or msgType == "ABSORB" or msgType == "RESIST"
		or msgType == "SPELL_BLOCK" or msgType == "SPELL_ABSORB" or msgType == "SPELL_RESIST" then
		if not db.showIncoming then return end
		local isSpell = (msgType:sub(1, 6) == "SPELL_")
		local isBlock = (msgType == "BLOCK" or msgType == "SPELL_BLOCK")
		local clean = msgType:gsub("^SPELL_", "")
		clean = clean:sub(1, 1) .. clean:sub(2):lower()
		local blockIcon = nil
		if isBlock and ns.SpellMatch and ns.SpellMatch.GetShieldIcon then
			blockIcon = ns.SpellMatch.GetShieldIcon()
		end
		local isCrit = ns.IsNotSecret(arg4) and (arg4 == true or arg4 == 1)
		local hasPartial = (arg3 ~= nil) and (data ~= nil)
		if hasPartial then
			local cr, cg, cb = ns.GetColor(isSpell and "incomingSpell" or "incomingPhysical")
			if ns.IsSecret(data) or ns.IsSecret(arg3) then
				local dataNum = (type(data) == "number")
				local arg3Num = (type(arg3) == "number")
				if dataNum and arg3Num and db.showMitigations then
					local fmt
					if isBlock then
						fmt = (db.showIcons ~= false) and "-%s - (%s)" or "-%s - (%s Block)"
					else
						fmt = "-%s (%s " .. clean .. ")"
					end
					ns.EmitText({
						lane = "incoming",
						secretFormat = fmt,
						secretValue = AbbreviateNumbers(data),
						secretValue2 = AbbreviateNumbers(arg3),
						icon = blockIcon,
						isCrit = isCrit,
						r = cr, g = cg, b = cb,
					})
				elseif dataNum then
					ns.EmitText({
						lane = "incoming",
						secretFormat = "-%s",
						secretValue = AbbreviateNumbers(data),
						isCrit = isCrit,
						r = cr, g = cg, b = cb,
					})
				elseif db.showMitigations then
					local mr, mg, mb = ns.GetColor("mitigation")
					ns.EmitText({
						lane = "incoming",
						rawText = clean,
						icon = blockIcon,
						r = mr, g = mg, b = mb,
					})
				end
				return
			end
			local amt = tonumber(data) or 0
			local mit = tonumber(arg3) or 0
			if amt > 0 then
				if amt >= (db.minDamage or 0) then
					if ns.RecordCombatHit then
						ns.RecordCombatHit("taken", isSpell and "Spell Damage" or "Melee Damage", nil, amt)
					end
					local suffix = ""
					if db.showMitigations then
						if isBlock then
							if mit > 0 then
								local mitStr = ns.FormatNumber(mit)
								suffix = (db.showIcons ~= false) and (" - (" .. mitStr .. ")") or (" - (" .. mitStr .. " Block)")
							else
								suffix = " (Block)"
							end
						elseif mit > 0 then
							suffix = " (" .. ns.FormatNumber(mit) .. " " .. clean .. ")"
						else
							suffix = " (" .. clean .. ")"
						end
					end
					ns.EmitText({
						lane = "incoming",
						prefix = "-",
						amount = amt,
						suffix = suffix,
						icon = db.showMitigations and blockIcon or nil,
						isCrit = isCrit,
						stagger = true,
						r = cr, g = cg, b = cb,
					})
				end
				return
			elseif mit > 0 and db.showMitigations then
				local mr, mg, mb = ns.GetColor("mitigation")
				local txt
				if isBlock then
					local mitStr = ns.FormatNumber(mit)
					txt = (db.showIcons ~= false) and ("0 - (" .. mitStr .. ")") or ("0 - (" .. mitStr .. " Block)")
				else
					txt = clean .. " (" .. ns.FormatNumber(mit) .. ")"
				end
				ns.EmitText({
					lane = "incoming",
					rawText = txt,
					icon = blockIcon,
					r = mr, g = mg, b = mb,
				})
				return
			end
		end
		if db.showMitigations then
			local mr, mg, mb = ns.GetColor("mitigation")
			ns.EmitText({
				lane = "incoming",
				rawText = clean,
				icon = blockIcon,
				r = mr, g = mg, b = mb,
			})
		end
	elseif msgType == "MISS" or msgType == "DODGE" or msgType == "PARRY" or msgType == "IMMUNE"
		or msgType == "EVADE" or msgType == "DEFLECT" or msgType == "REFLECT"
		or msgType == "SPELL_MISS" or msgType == "SPELL_DODGE" or msgType == "SPELL_PARRY"
		or msgType == "SPELL_IMMUNE" or msgType == "SPELL_EVADE" or msgType == "SPELL_DEFLECT" or msgType == "SPELL_REFLECT" then
		if not (db.showIncoming and db.showMitigations) then return end
		local clean = msgType:gsub("^SPELL_", "")
		clean = clean:sub(1, 1) .. clean:sub(2):lower()
		local mr, mg, mb = ns.GetColor("mitigation")
		ns.EmitText({
			lane = "incoming",
			rawText = clean,
			r = mr, g = mg, b = mb,
		})
	-- Energize / Mana / Rage / Energy gains
	elseif msgType == "ENERGIZE" or msgType == "PERIODIC_ENERGIZE" then
		if not db.showEnergize then return end
		if not ns.IsNotSecret(data) then return end
		local amt = tonumber(data) or 0
		if amt <= 0 then return end
		local powerKey = ns.IsNotSecret(arg3) and tostring(arg3) or ""
		local pName = (powerKey ~= "" and type(_G[powerKey]) == "string") and _G[powerKey] or ""
		local er, eg, eb = ns.GetColor("energize")
		ns.EmitText({
			lane = "healing",
			prefix = "+",
			amount = amt,
			spell = pName,
			mergeKey = "energize_" .. powerKey,
			r = er, g = eg, b = eb,
		})
	-- Reactive proc alerts (Overpower!, Revenge!, Execute!, Clearcasting!, etc.)
	elseif msgType == "SPELL_ACTIVE" then
		if not db.showProcs or data == nil then return end
		local pr, pg, pb = ns.GetColor("proc")
		local procIcon = nil
		if ns.SpellMatch and ns.SpellMatch.SafeGetSpellTexture then
			procIcon = ns.SpellMatch.SafeGetSpellTexture(data)
		end
		if ns.IsNotSecret(data) then
			local text = tostring(data)
			if text == "" then return end
			local key = text:lower()
			if not ShouldEmitProc(key) then return end
			PlayProcSoundThrottled(db)
			ns.EmitText({
				lane = "notifications",
				rawText = text .. "!",
				icon = procIcon,
				isCrit = true,
				r = pr, g = pg, b = pb,
			})
		elseif ns.IsSecret(data) then
			PlayProcSoundThrottled(db)
			ns.EmitText({
				lane = "notifications",
				secretText = data,
				icon = procIcon,
				isCrit = true,
				r = pr, g = pg, b = pb,
			})
		end
	-- Low Health / Low Mana built-in triggers (deduped with UNIT_HEALTH / UNIT_POWER_UPDATE)
	elseif msgType == "HEALTH_LOW" and db.lowHealthEnabled then
		EmitLowHealthAlert(db)
	elseif msgType == "MANA_LOW" and db.lowManaEnabled then
		EmitLowManaAlert(db)
	elseif msgType == "EXTRA_ATTACKS" and db.showProcs then
		local pr, pg, pb = ns.GetColor("proc")
		ns.EmitText({ lane = "notifications", rawText = "Extra Attack!", isCrit = true, r = pr, g = pg, b = pb })
	end
end

---------------------------------------------------------------------------
-- Glowing Proc Overlays, Combo Points, Low Vitals, Stealth & Combat State
---------------------------------------------------------------------------
function ns:SPELL_ACTIVATION_OVERLAY_GLOW_SHOW(spellID)
	local db = ns.db
	if not (db and db.enabled and db.showProcs and ns.IsNotSecret(spellID)) then return end
	local name, icon = nil, nil
	if ns.SpellMatch and ns.SpellMatch.ResolveSpellMeta then
		name, icon = ns.SpellMatch.ResolveSpellMeta(spellID)
	end
	if not name or name == "" then return end
	if not ShouldEmitProc(name:lower()) then return end
	PlayProcSoundThrottled(db)
	local pr, pg, pb = ns.GetColor("proc")
	ns.EmitText({
		lane = "notifications",
		rawText = name .. "!",
		icon = icon,
		isCrit = true,
		r = pr, g = pg, b = pb,
	})
end

function ns:UNIT_HEALTH(unit)
	if unit ~= "player" then return end
	local db = ns.db
	if not (db and db.enabled and db.lowHealthEnabled) then return end
	local cur = UnitHealth("player")
	local maxV = UnitHealthMax("player")
	if not (ns.IsNotSecret(cur) and ns.IsNotSecret(maxV) and maxV > 0) then return end
	local pct = (cur / maxV) * 100
	local thresh = db.lowHealthPct or 25
	if pct > 0 and pct <= thresh then
		if not state.lowHealthWarned then
			EmitLowHealthAlert(db)
		end
	elseif pct > thresh + 8 then
		state.lowHealthWarned = false
	end
end

function ns:UNIT_POWER_UPDATE(unit, powerToken)
	if unit ~= "player" then return end
	local db = ns.db
	if not (db and db.enabled) then return end

	if powerToken == "COMBO_POINTS" and db.showComboPoints then
		local cp = GetComboPoints and GetComboPoints("player", "target")
		if ns.IsNotSecret(cp) then
			if cp > 0 and cp ~= state.lastCombo then
				local cr, cg, cb = ns.GetColor("combo")
				local isMax = (cp >= (MAX_COMBO_POINTS or 5))
				ns.EmitText({
					lane = "notifications",
					rawText = tostring(cp) .. (isMax and " Combo (MAX)!" or " Combo"),
					isCrit = isMax,
					r = cr, g = cg, b = cb,
				})
			end
			state.lastCombo = cp
		end
	elseif powerToken == "MANA" and db.lowManaEnabled then
		local cur = UnitPower("player", Enum.PowerType.Mana)
		local maxV = UnitPowerMax("player", Enum.PowerType.Mana)
		if ns.IsNotSecret(cur) and ns.IsNotSecret(maxV) and maxV > 0 then
			local pct = (cur / maxV) * 100
			local thresh = db.lowManaPct or 20
			if pct <= thresh then
				if not state.lowManaWarned then
					EmitLowManaAlert(db)
				end
			elseif pct > thresh + 8 then
				state.lowManaWarned = false
			end
		end
	end
end

function ns:UPDATE_STEALTH()
	local stealthed = (IsStealthed and IsStealthed() == true) or false
	if stealthed == state.wasStealthed then return end
	state.wasStealthed = stealthed
	local db = ns.db
	if not (db and db.enabled and db.showStealth) then return end
	local sr, sg, sb = ns.GetColor("stealth")
	ns.EmitText({
		lane = "notifications",
		rawText = stealthed and "Stealthed" or "Unstealthed",
		r = sr, g = sg, b = sb,
	})
end

function ns:PLAYER_REGEN_DISABLED()
	PruneDedupe()
	state.lowHealthWarned = false
	state.lowManaWarned = false
	if ns.OnFightStart then ns.OnFightStart() end
	local db = ns.db
	if db and db.enabled and db.showCombatState then
		local cr, cg, cb = ns.GetColor("combat")
		ns.EmitText({ lane = "notifications", rawText = "+ Combat", r = cr, g = cg, b = cb })
	end
end

function ns:PLAYER_ENTER_COMBAT()
	if ns.SpellMatch then ns.SpellMatch.SetAutoAttacking(true) end
end

function ns:PLAYER_LEAVE_COMBAT()
	if ns.SpellMatch then ns.SpellMatch.SetAutoAttacking(false) end
end

function ns:START_AUTOREPEAT_SPELL()
	if ns.SpellMatch then ns.SpellMatch.SetAutoRepeating(true) end
end

function ns:STOP_AUTOREPEAT_SPELL()
	if ns.SpellMatch then ns.SpellMatch.SetAutoRepeating(false) end
end

function ns:PLAYER_TARGET_CHANGED()
	if ns.SpellMatch then ns.SpellMatch.OnTargetChanged() end
end

function ns:PLAYER_REGEN_ENABLED()
	if ns.SpellMatch then ns.SpellMatch.OnCombatEnd() end
	if state.pendingCVarSync then ns.SyncBlizzFCT(state.pendingCVarToggle) end
	if ns.OnFightEnd then ns.OnFightEnd() end
	local db = ns.db
	if db and db.enabled and db.showCombatState then
		local mr, mg, mb = ns.GetColor("mitigation")
		ns.EmitText({ lane = "notifications", rawText = "- Combat", r = mr, g = mg, b = mb })
	end
end

---------------------------------------------------------------------------
-- Loot, Money, XP, Reputation, Honor & Skill-Ups (Chat-Lockdown Secret-Safe)
---------------------------------------------------------------------------
function ns:CHAT_MSG_COMBAT_XP_GAIN(msg)
	local db = ns.db
	if not (db and db.enabled and db.showXP and ns.IsNotSecret(msg)) then return end
	local xp = msg:match("(%d+) experience")
	if xp then
		local r, g, b = ns.GetColor("xp")
		ns.EmitText({ lane = "notifications", rawText = "+" .. xp .. " XP", r = r, g = g, b = b })
	end
end

function ns:CHAT_MSG_COMBAT_FACTION_CHANGE(msg)
	local db = ns.db
	if not (db and db.enabled and db.showRep and ns.IsNotSecret(msg)) then return end
	local fac, amt = msg:match("Reputation with (.+) increased by (%d+)")
	if fac and amt then
		local r, g, b = ns.GetColor("rep")
		ns.EmitText({ lane = "notifications", rawText = "+" .. amt .. " " .. fac, r = r, g = g, b = b })
	end
end

function ns:CHAT_MSG_COMBAT_HONOR_GAIN(msg)
	local db = ns.db
	if not (db and db.enabled and db.showHonor and ns.IsNotSecret(msg)) then return end
	local amt = msg:match("(%d+)")
	if amt then
		local r, g, b = ns.GetColor("honor")
		ns.EmitText({ lane = "notifications", rawText = "+" .. amt .. " Honor", r = r, g = g, b = b })
	end
end

function ns:CHAT_MSG_MONEY(msg)
	local db = ns.db
	if not (db and db.enabled and db.showMoney and ns.IsNotSecret(msg)) then return end
	local looted = msg:match("You loot (.+)%.") or msg:match("Your share of the loot is (.+)%.")
	if looted then
		local r, g, b = ns.GetColor("money")
		ns.EmitText({ lane = "notifications", rawText = "+" .. looted, linger = 1.15, r = r, g = g, b = b })
	end
end

function ns:CHAT_MSG_LOOT(msg)
	local db = ns.db
	if not (db and db.enabled and db.showLoot and ns.IsNotSecret(msg)) then return end
	if not (msg:find("^You receive loot:") or msg:find("^You receive item:")) then return end
	local itemLink = msg:match("(|c[^|]+|Hitem:[^|]+|h%[[^%]]+%]|h|r)")
	local itemName = itemLink and itemLink:match("%[([^%]]+)%]")
	if not itemName then return end
	local count = msg:match("|h|rx(%d+)") or msg:match("x(%d+)%.?$")
	local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemLink)
	local r, g, b = ns.GetColor("loot")
	ns.EmitText({
		lane = "notifications",
		rawText = "+ " .. itemName .. (count and (" x" .. count) or ""),
		icon = icon,
		linger = 1.15,
		r = r, g = g, b = b,
	})
end

function ns:CHAT_MSG_SKILL(msg)
	local db = ns.db
	if not (db and db.enabled and db.showSkill and ns.IsNotSecret(msg)) then return end
	local skill, lvl = msg:match("Your skill in (.+) has increased to (%d+)")
	if skill and lvl then
		local r, g, b = ns.GetColor("skill")
		ns.EmitText({ lane = "notifications", rawText = skill .. " -> " .. lvl, isCrit = true, linger = 1.25, r = r, g = g, b = b })
	end
end

function ns.InitEvents()
	local ev = ns.events
	local list = {
		"COMBAT_TEXT_UPDATE",
		"UNIT_COMBAT",
		"SPELL_ACTIVATION_OVERLAY_GLOW_SHOW",
		"UPDATE_STEALTH",
		"PLAYER_REGEN_DISABLED",
		"PLAYER_REGEN_ENABLED",
		"PLAYER_ENTER_COMBAT",
		"PLAYER_LEAVE_COMBAT",
		"PLAYER_TARGET_CHANGED",
		"START_AUTOREPEAT_SPELL",
		"STOP_AUTOREPEAT_SPELL",
		"PLAYER_LOGOUT",
		"CHAT_MSG_COMBAT_XP_GAIN",
		"CHAT_MSG_COMBAT_FACTION_CHANGE",
		"CHAT_MSG_COMBAT_HONOR_GAIN",
		"CHAT_MSG_MONEY",
		"CHAT_MSG_LOOT",
		"CHAT_MSG_SKILL",
	}
	for i = 1, #list do
		ev:RegisterEvent(list[i])
	end

	-- Unit-scoped registrations avoid global raid/nameplate event dispatch overhead
	local pFrame = CreateFrame("Frame")
	pFrame:RegisterUnitEvent("UNIT_HEALTH", "player")
	pFrame:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
	pFrame:SetScript("OnEvent", function(_, event, ...)
		local fn = ns[event]
		if fn then fn(ns, ...) end
	end)
	state.playerUnitEvents = pFrame

	if ns.SpellMatch and ns.SpellMatch.Init then
		ns.SpellMatch.Init()
	end
end
