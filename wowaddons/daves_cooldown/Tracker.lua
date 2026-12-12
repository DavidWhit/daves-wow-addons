-- daves_cooldown / Tracker.lua
-- Domain module: owns tracked skill/trinket sources, per-character watched ready skills,
-- candidate skill catalog for the Ready Picker, and live cooldown state (readable + secret-safe).
-- Zero widgets created here.

local _, ns = ...

local MIN_COOLDOWN = 1.6          -- strictly above standard 1.5s GCD
local READY_FADE_DURATION = 0.35  -- clean fade-off duration once a skill becomes ready
local MIN_FINISH_AGE = 0.25       -- ignore transient active flashes shorter than this
local SECRET_POLL_INTERVAL = 0.15 -- poll NeverSecret isActive for secret combat cooldowns
local ACTION_SLOT_MAX = 180
local TRINKET_SLOTS = { 13, 14 }
local FALLBACK_PREVIEW_ICONS = {
	"Interface\\Icons\\Spell_Fire_FireBolt02",
	"Interface\\Icons\\Spell_Frost_FrostNova",
	"Interface\\Icons\\Ability_Rogue_Sprint",
	"Interface\\Icons\\Ability_Warrior_ShieldWall",
	"Interface\\Icons\\Spell_Holy_FlashHeal",
}

local state = {
	trackedSpells = {},      -- [canonicalSpellID] = icon
	trackedSpellList = {},   -- sorted canonical spellIDs for deterministic scan order
	trackedItems = {},       -- [itemID] = icon
	trackedItemList = {},    -- sorted itemIDs for deterministic scan order
	trackedActions = {},     -- [slot] = icon (macro fallback when not resolved to spell/item)
	trackedActionList = {},  -- sorted action slots for deterministic scan order
	spellBySig = {},         -- [name .. "\0" .. icon] = canonicalSpellID
	spellCanonical = {},     -- [anySpellID] = canonicalSpellID (maps lower ranks & base IDs)
	active = {},             -- [key] = entry
	activeAlias = {},        -- [suppressedKey] = winningActiveKey (for Ready Skills lookup)
	dedupBuf = {},           -- scratch buffer for DeduplicateActive
	keptBuf = {},            -- scratch buffer for DeduplicateActive
	previewIcons = {},       -- up to 6 real standard WoW skill icons for Edit Mode preview
	dirtySources = true,
	sourceScanPending = false,
	lastSecretPoll = 0,
	inited = false,
}

local KIND_PRIORITY = {
	spell = 1,
	item = 2,
	action = 3,
}

---------------------------------------------------------------------------
-- Pure queries (side-effect free)
---------------------------------------------------------------------------
function ns.GetActiveCooldowns()
	return state.active
end

function ns.GetPreviewIcons()
	return state.previewIcons
end

function ns.HasActiveCooldowns()
	return next(state.active) ~= nil
end

function ns.GetReadyFadeDuration()
	return READY_FADE_DURATION
end

local function ResolveSpellID(spellID)
	if not spellID or spellID <= 0 then return nil end
	local resolved = (C_Spell.GetOverrideSpell and C_Spell.GetOverrideSpell(spellID)) or spellID
	if not resolved or resolved <= 0 then return spellID end
	return resolved
end

-- Signature uniting multiple ranks/variants of the same spell (same base name + icon).
local function GetSpellSignature(spellID, icon)
	if not (C_Spell.GetSpellName and icon) then return nil end
	local name = C_Spell.GetSpellName(spellID)
	if not name or issecretvalue(name) or name == "" then return nil end
	return name .. "\0" .. tostring(icon)
end

-- Rank preference when two spellIDs share the same (name, icon):
-- confirmed highest-rank spellbook spell (2) > non-spellbook / rune spell (1) > low-rank spellbook spell (0);
-- then higher numeric rank subtext; then higher spellID.
local function GetSpellRankScore(spellID)
	local rankTier = 1
	if C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell and C_SpellBook.IsSpellBookItemLowRank then
		local slot, bank = C_SpellBook.FindSpellBookSlotForSpell(spellID, false, false, false, false)
		if slot and bank == Enum.SpellBookSpellBank.Player then
			rankTier = C_SpellBook.IsSpellBookItemLowRank(slot, bank) and 0 or 2
		end
	end
	local rankNum = 0
	if C_Spell.GetSpellSubtext then
		local sub = C_Spell.GetSpellSubtext(spellID)
		if sub and not issecretvalue(sub) and sub ~= "" then
			rankNum = tonumber(sub:match("(%d+)")) or 0
		end
	end
	return rankTier * 1000000 + rankNum * 1000, spellID
end

local function ShouldReplaceSpell(existingID, candidateID)
	local scoreA, idA = GetSpellRankScore(existingID)
	local scoreB, idB = GetSpellRankScore(candidateID)
	if scoreB ~= scoreA then return scoreB > scoreA end
	return idB > idA
end

local function FindActiveEntry(kind, id)
	if kind == "spell" then
		local resolved = ResolveSpellID(id) or id
		local canonical = state.spellCanonical[resolved] or state.spellCanonical[id] or resolved
		local keyC = "s:" .. canonical
		local keyR = "s:" .. resolved
		local keyI = "s:" .. id
		local entry = state.active[keyC] or state.active[keyR] or state.active[keyI]
		if not entry then
			local aliasKey = state.activeAlias[keyC] or state.activeAlias[keyR] or state.activeAlias[keyI]
			if aliasKey then entry = state.active[aliasKey] end
		end
		return entry, canonical
	elseif kind == "item" then
		local key = "i:" .. id
		local entry = state.active[key]
		if not entry then
			local aliasKey = state.activeAlias[key]
			if aliasKey then entry = state.active[aliasKey] end
		end
		return entry, id
	end
	return nil, id
end

function ns.GetSkillDisplay(kind, id)
	if kind == "spell" then
		local resolved = ResolveSpellID(id) or id
		local icon = C_Spell.GetSpellTexture and (C_Spell.GetSpellTexture(resolved) or C_Spell.GetSpellTexture(id))
		local name = (C_Spell.GetSpellName and (C_Spell.GetSpellName(resolved) or C_Spell.GetSpellName(id)))
			or ("Spell " .. tostring(id))
		return icon, name, resolved
	elseif kind == "item" then
		local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
		local name = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ("Item " .. tostring(id))
		return icon, name, id
	end
	return nil, "", id
end

---------------------------------------------------------------------------
-- Per-character watched Ready Skills list (single owner; pure read query)
---------------------------------------------------------------------------
local EMPTY_LIST = {}

function ns.GetReadyList()
	local db = ns.db
	if not db or type(db.readyByChar) ~= "table" then return EMPTY_LIST end
	local key = ns.GetCharKey()
	if not key then return EMPTY_LIST end
	local list = db.readyByChar[key]
	if type(list) ~= "table" then return EMPTY_LIST end
	return list
end

local function GetOrCreateReadyList()
	local db = ns.db
	if not db then return nil end
	local key = ns.GetCharKey()
	if not key then return nil end
	if type(db.readyByChar) ~= "table" then db.readyByChar = {} end
	local list = db.readyByChar[key]
	if type(list) ~= "table" then
		list = {}
		db.readyByChar[key] = list
	end
	return list
end

function ns.FindReadySkill(kind, id)
	if not (kind and id) then return nil end
	local list = ns.GetReadyList()
	local normID = (kind == "spell") and (ResolveSpellID(id) or id) or id
	local canonID = (kind == "spell") and (state.spellCanonical[normID] or state.spellCanonical[id] or normID) or id
	local targetSig
	if kind == "spell" then
		local icon = C_Spell.GetSpellTexture and (C_Spell.GetSpellTexture(normID) or C_Spell.GetSpellTexture(id))
		targetSig = GetSpellSignature(normID, icon)
	end
	local fuzzyIdx
	for i, item in ipairs(list) do
		if item.kind == kind then
			if item.id == id then return i end
			if kind == "spell" and not fuzzyIdx then
				local itemNorm = ResolveSpellID(item.id) or item.id
				local itemCanon = state.spellCanonical[itemNorm] or state.spellCanonical[item.id] or itemNorm
				if itemNorm == normID or itemCanon == canonID then
					fuzzyIdx = i
				elseif targetSig then
					local itemIcon = C_Spell.GetSpellTexture and (C_Spell.GetSpellTexture(itemNorm) or C_Spell.GetSpellTexture(item.id))
					if GetSpellSignature(itemNorm, itemIcon) == targetSig then
						fuzzyIdx = i
					end
				end
			end
		end
	end
	return fuzzyIdx
end

local function NotifyReadyChanged()
	state.dirtySources = true
	ns:ScanTrackedSources()
	ns:RefreshCooldowns(false)
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
	if ns.RefreshReadyPicker then ns:RefreshReadyPicker() end
end

function ns:AddReadySkill(kind, id)
	if (kind ~= "spell" and kind ~= "item") or type(id) ~= "number" or id <= 0 then
		return false
	end
	if kind == "spell" then
		id = ResolveSpellID(id) or id
		if C_Spell.IsSpellPassive and C_Spell.IsSpellPassive(id) then return false end
	end
	if ns.FindReadySkill(kind, id) then return false end
	local icon = ns.GetSkillDisplay(kind, id)
	if not icon then return false end

	local list = GetOrCreateReadyList()
	if not list then return false end
	list[#list + 1] = { kind = kind, id = id }
	NotifyReadyChanged()
	return true
end

function ns:RemoveReadySkill(kind, id)
	local idx = ns.FindReadySkill(kind, id)
	if not idx then return false end
	local list = ns.GetReadyList()
	if list == EMPTY_LIST then return false end
	table.remove(list, idx)
	NotifyReadyChanged()
	return true
end

function ns:ToggleReadySkill(kind, id)
	if ns.FindReadySkill(kind, id) then
		return not self:RemoveReadySkill(kind, id)
	end
	return self:AddReadySkill(kind, id)
end

function ns:ReorderReadySkill(fromIndex, toIndex)
	local list = ns.GetReadyList()
	if list == EMPTY_LIST then return false end
	local count = #list
	if fromIndex < 1 or fromIndex > count or toIndex < 1 or toIndex > count or fromIndex == toIndex then
		return false
	end
	local item = table.remove(list, fromIndex)
	table.insert(list, toIndex, item)
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
	if ns.RefreshReadyPicker then ns:RefreshReadyPicker() end
	return true
end

function ns:MoveReadySkill(index, delta)
	return self:ReorderReadySkill(index, index + delta)
end

function ns:ClearReadySkills()
	local list = ns.GetReadyList()
	if list == EMPTY_LIST or #list == 0 then return end
	wipe(list)
	NotifyReadyChanged()
end

-- Pure query: true when a user-watched skill is ready (off cooldown, ignoring 1.5s GCD and
-- resource cost like rage/mana, with at least one charge ready; items also check equipped/count).
-- Never gates watched spells on C_SpellBook.IsSpellKnown*, which returns false on WoW: Forever
-- for engraved/rune spells, Classic ranks, and other-stance abilities. Secret-safe in combat.
function ns.IsWatchedSkillReady(kind, id)
	if kind == "spell" then
		local entry, canonical = FindActiveEntry("spell", id)
		if entry and entry.active then
			-- Multi-charge spell still recharging 1..max-1 charges: check main cooldown NeverSecret flags
			if entry.fromCharge then
				local info = C_Spell.GetSpellCooldown(entry.id or canonical)
				if info and (not info.isActive or info.isOnGCD) then
					return true
				end
				if info and info.isActive and not issecretvalue(info.duration) and info.duration <= MIN_COOLDOWN then
					return true
				end
			end
			return false
		end
		return true
	elseif kind == "item" then
		if C_Item and C_Item.IsEquippableItem and C_Item.IsEquippableItem(id) then
			if C_Item.IsEquippedItem and not C_Item.IsEquippedItem(id) then
				return false
			end
		elseif C_Item and C_Item.GetItemCount then
			if (C_Item.GetItemCount(id) or 0) <= 0 then
				return false
			end
		end
		local entry = FindActiveEntry("item", id)
		return not (entry and entry.active)
	end
	return false
end

function ns.PrintReadyStatus()
	local watched = ns.GetReadyList()
	ns.Print(("Ready skills (%d):"):format(#watched))
	for i = 1, #watched do
		local item = watched[i]
		local icon, name = ns.GetSkillDisplay(item.kind, item.id)
		local ready = ns.IsWatchedSkillReady(item.kind, item.id)
		local entry = FindActiveEntry(item.kind, item.id)
		local onCd = (entry and entry.active) and "yes" or "no"
		ns.Print(("  %d. %s [%s:%d] icon=%s ready=%s onCd=%s"):format(
			i, name or "?", item.kind, item.id, icon and "yes" or "NO", ready and "yes" or "no", onCd))
	end
end

---------------------------------------------------------------------------
-- Pure candidate skill catalog for the Ready Skills Picker
---------------------------------------------------------------------------
function ns.CollectCandidateSkills()
	local out = {}
	local seen = {}
	local spellBySig = {}

	local function Push(kind, id, groupRank, fallbackIcon)
		if not id or id <= 0 then return end
		if kind == "spell" then
			id = ResolveSpellID(id) or id
			if C_Spell.IsSpellPassive and C_Spell.IsSpellPassive(id) then return end
		end
		local k = kind .. ":" .. id
		if seen[k] then return end
		local icon, name = ns.GetSkillDisplay(kind, id)
		icon = icon or fallbackIcon
		if not icon then return end
		seen[k] = true
		if kind == "spell" then
			local sig = GetSpellSignature(id, icon)
			if sig then
				local existing = spellBySig[sig]
				if existing then
					if ShouldReplaceSpell(existing.id, id) then
						existing.id = id
						existing.icon = icon
						existing.name = name or existing.name
						existing.nameLower = (existing.name or ""):lower()
					end
					if groupRank < existing.groupRank then
						existing.groupRank = groupRank
					end
					return
				end
				local rec = {
					kind = kind,
					id = id,
					icon = icon,
					name = name or "",
					nameLower = (name or ""):lower(),
					groupRank = groupRank,
				}
				spellBySig[sig] = rec
				out[#out + 1] = rec
				return
			end
		end
		out[#out + 1] = {
			kind = kind,
			id = id,
			icon = icon,
			name = name or "",
			nameLower = (name or ""):lower(),
			groupRank = groupRank,
		}
	end

	-- 1. Equipped trinkets first
	for _, invSlot in ipairs(TRINKET_SLOTS) do
		local itemID = GetInventoryItemID("player", invSlot)
		if itemID and itemID > 0 then
			Push("item", itemID, 1, GetInventoryItemTexture("player", invSlot))
		end
	end

	-- 2. Action bar skills, items, and macros
	for slot = 1, ACTION_SLOT_MAX do
		if C_ActionBar.HasAction(slot) then
			local actionType, id, subType = GetActionInfo(slot)
			local tex = C_ActionBar.GetActionTexture(slot)
			if actionType == "spell" and id then
				Push("spell", id, 2, tex)
			elseif actionType == "item" and id then
				Push("item", id, 2, tex)
			elseif actionType == "macro" and id and id > 0 then
				if subType == "spell" then
					Push("spell", id, 2, tex)
				elseif subType == "item" then
					Push("item", id, 2, tex)
				end
			end
		end
	end

	-- 3. Active player spellbook spells (non-passive, non-auto-attack)
	if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
		local bank = Enum.SpellBookSpellBank.Player
		local spellType = Enum.SpellBookItemType.Spell
		local numLines = C_SpellBook.GetNumSpellBookSkillLines()
		for i = 1, numLines do
			local line = C_SpellBook.GetSpellBookSkillLineInfo(i)
			if line and not line.isGuild and not line.shouldHide and not line.offSpecID then
				local first = line.itemIndexOffset + 1
				local last = line.itemIndexOffset + line.numSpellBookItems
				for slot = first, last do
					local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
					if info and info.itemType == spellType and not info.isPassive and not info.isOffSpec then
						local isLowRank = C_SpellBook.IsSpellBookItemLowRank and C_SpellBook.IsSpellBookItemLowRank(slot, bank)
						local isAuto = (C_SpellBook.IsAutoAttackSpellBookItem and C_SpellBook.IsAutoAttackSpellBookItem(slot, bank))
							or (C_SpellBook.IsRangedAutoAttackSpellBookItem and C_SpellBook.IsRangedAutoAttackSpellBookItem(slot, bank))
						if not isLowRank and not isAuto then
							Push("spell", info.spellID or info.actionID, 3, info.iconID)
						end
					end
				end
			end
		end
	end

	table.sort(out, function(a, b)
		if a.groupRank ~= b.groupRank then return a.groupRank < b.groupRank end
		if a.nameLower ~= b.nameLower then return a.nameLower < b.nameLower end
		return a.id < b.id
	end)
	return out
end

---------------------------------------------------------------------------
-- Source catalog scanning (action bars, spellbook, equipped trinkets, watched ready skills)
---------------------------------------------------------------------------
local function AddSpell(spellID, fallbackIcon)
	local resolved = ResolveSpellID(spellID)
	if not resolved then return end
	if C_Spell.IsSpellPassive and C_Spell.IsSpellPassive(resolved) then return end
	local icon = (C_Spell.GetSpellTexture and (C_Spell.GetSpellTexture(resolved) or C_Spell.GetSpellTexture(spellID)))
		or fallbackIcon
	if not icon then return end

	local sig = GetSpellSignature(resolved, icon)
	if sig then
		local existingID = state.spellBySig[sig]
		if existingID and existingID ~= resolved then
			if ShouldReplaceSpell(existingID, resolved) then
				state.trackedSpells[existingID] = nil
				state.trackedSpells[resolved] = icon
				state.spellBySig[sig] = resolved
				for aliasID, targetID in pairs(state.spellCanonical) do
					if targetID == existingID then
						state.spellCanonical[aliasID] = resolved
					end
				end
				state.spellCanonical[existingID] = resolved
				state.spellCanonical[resolved] = resolved
				if spellID ~= resolved then state.spellCanonical[spellID] = resolved end
			else
				state.spellCanonical[resolved] = existingID
				if spellID ~= resolved then state.spellCanonical[spellID] = existingID end
			end
			return
		end
		state.spellBySig[sig] = resolved
	end

	state.trackedSpells[resolved] = icon
	state.spellCanonical[resolved] = resolved
	if spellID ~= resolved then state.spellCanonical[spellID] = resolved end
end

local function AddItem(itemID, fallbackIcon)
	if not itemID or itemID <= 0 then return end
	local icon = (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) or fallbackIcon
	if not icon then return end
	state.trackedItems[itemID] = icon
end

local function ScanActionBars()
	for slot = 1, ACTION_SLOT_MAX do
		if C_ActionBar.HasAction(slot) then
			local actionType, id, subType = GetActionInfo(slot)
			local tex = C_ActionBar.GetActionTexture(slot)
			if actionType == "spell" and id then
				AddSpell(id, tex)
			elseif actionType == "item" and id then
				AddItem(id, tex)
			elseif actionType == "macro" then
				-- On Forever/Mainline, spell/item macros report subType == "spell"|"item" with the spellID/itemID in id.
				if subType == "spell" and id and id > 0 then
					AddSpell(id, tex)
				elseif subType == "item" and id and id > 0 then
					AddItem(id, tex)
				elseif tex then
					state.trackedActions[slot] = tex
				end
			end
		end
	end
end

local function ScanSpellBook(collectOnly)
	if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return end
	local bank = Enum.SpellBookSpellBank.Player
	local spellType = Enum.SpellBookItemType.Spell
	local numLines = C_SpellBook.GetNumSpellBookSkillLines()
	for i = 1, numLines do
		local line = C_SpellBook.GetSpellBookSkillLineInfo(i)
		if line and not line.isGuild and not line.shouldHide and not line.offSpecID then
			local first = line.itemIndexOffset + 1
			local last = line.itemIndexOffset + line.numSpellBookItems
			for slot = first, last do
				local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
				if info and info.itemType == spellType and not info.isPassive and not info.isOffSpec then
					local isLowRank = C_SpellBook.IsSpellBookItemLowRank and C_SpellBook.IsSpellBookItemLowRank(slot, bank)
					local isAuto = (C_SpellBook.IsAutoAttackSpellBookItem and C_SpellBook.IsAutoAttackSpellBookItem(slot, bank))
						or (C_SpellBook.IsRangedAutoAttackSpellBookItem and C_SpellBook.IsRangedAutoAttackSpellBookItem(slot, bank))
					if not isLowRank and not isAuto then
						local sid = info.spellID or info.actionID
						if collectOnly then
							if info.iconID and not collectOnly.seen[info.iconID] then
								collectOnly.seen[info.iconID] = true
								collectOnly.list[#collectOnly.list + 1] = info.iconID
								if #collectOnly.list >= 6 then return end
							end
						else
							AddSpell(sid, info.iconID)
						end
					end
				end
			end
		end
	end
end

local function RebuildPreviewIcons()
	wipe(state.previewIcons)
	local seen = {}
	for _, icon in pairs(state.trackedSpells) do
		if icon and not seen[icon] then
			seen[icon] = true
			state.previewIcons[#state.previewIcons + 1] = icon
			if #state.previewIcons >= 6 then return end
		end
	end
	if #state.previewIcons < 5 then
		ScanSpellBook({ list = state.previewIcons, seen = seen })
	end
	for _, fallback in ipairs(FALLBACK_PREVIEW_ICONS) do
		if #state.previewIcons >= 5 then break end
		if not seen[fallback] then
			seen[fallback] = true
			state.previewIcons[#state.previewIcons + 1] = fallback
		end
	end
end

function ns:ScanTrackedSources()
	wipe(state.trackedSpells)
	wipe(state.trackedItems)
	wipe(state.trackedActions)
	wipe(state.spellBySig)
	wipe(state.spellCanonical)
	state.dirtySources = false

	local db = ns.db
	local src = (db and db.source) or "bars"
	if src == "bars" or src == "both" then
		ScanActionBars()
	end
	if src == "spellbook" or src == "both" then
		ScanSpellBook(nil)
	end
	if not db or db.trackTrinkets ~= false then
		for _, invSlot in ipairs(TRINKET_SLOTS) do
			local itemID = GetInventoryItemID("player", invSlot)
			if itemID and itemID > 0 then
				AddItem(itemID, GetInventoryItemTexture("player", invSlot))
			end
		end
	end

	-- Always include user's watched Ready Skills so ready-state checks stay accurate
	for _, item in ipairs(ns.GetReadyList()) do
		if item.kind == "spell" then
			AddSpell(item.id, nil)
		elseif item.kind == "item" then
			AddItem(item.id, nil)
		end
	end

	wipe(state.trackedSpellList)
	for spellID in pairs(state.trackedSpells) do
		state.trackedSpellList[#state.trackedSpellList + 1] = spellID
	end
	table.sort(state.trackedSpellList)

	wipe(state.trackedItemList)
	for itemID in pairs(state.trackedItems) do
		state.trackedItemList[#state.trackedItemList + 1] = itemID
	end
	table.sort(state.trackedItemList)

	wipe(state.trackedActionList)
	for slot in pairs(state.trackedActions) do
		state.trackedActionList[#state.trackedActionList + 1] = slot
	end
	table.sort(state.trackedActionList)

	RebuildPreviewIcons()
end

---------------------------------------------------------------------------
-- Cooldown refresh (readable + secret-safe)
---------------------------------------------------------------------------
local function UpsertReadable(key, kind, id, icon, startTime, duration, now, fromCharge)
	local rem = startTime + duration - now
	if duration <= MIN_COOLDOWN or rem <= 0.05 then return end

	local entry = state.active[key]
	if entry then
		if entry.finishing or entry.isSecret or not entry.startTime or math.abs(entry.startTime - startTime) > 0.2 then
			entry.seenAt = now
		end
		entry.kind = kind
		entry.id = id
		entry.icon = icon
		entry.active = true
		entry.isSecret = false
		entry.fromCharge = fromCharge and true or false
		entry.startTime = startTime
		entry.duration = duration
		entry.durationObj = nil
		entry.finishing = false
		entry.finishAt = nil
		entry.seenThisPass = true
	else
		state.active[key] = {
			key = key,
			kind = kind,
			id = id,
			icon = icon,
			active = true,
			isSecret = false,
			fromCharge = fromCharge and true or false,
			startTime = startTime,
			duration = duration,
			durationObj = nil,
			seenAt = now,
			finishing = false,
			seenThisPass = true,
		}
	end
end

local function UpsertSecret(key, kind, id, icon, durObj, fromCharge, now)
	if not durObj then return end
	if durObj.IsZero then
		local z = durObj:IsZero()
		if not issecretvalue(z) and z then return end
	end
	local entry = state.active[key]
	if entry then
		if entry.finishing then entry.seenAt = now end
		entry.kind = kind
		entry.id = id
		entry.icon = icon
		entry.active = true
		entry.isSecret = true
		entry.fromCharge = fromCharge and true or false
		entry.startTime = nil
		entry.duration = nil
		entry.durationObj = durObj
		entry.finishing = false
		entry.finishAt = nil
		entry.seenThisPass = true
	else
		state.active[key] = {
			key = key,
			kind = kind,
			id = id,
			icon = icon,
			active = true,
			isSecret = true,
			fromCharge = fromCharge and true or false,
			startTime = nil,
			duration = nil,
			durationObj = durObj,
			seenAt = now,
			finishing = false,
			seenThisPass = true,
		}
	end
end

local function CompareEntryPriority(a, b)
	local pa = KIND_PRIORITY[a.kind] or 9
	local pb = KIND_PRIORITY[b.kind] or 9
	if pa ~= pb then return pa < pb end
	return (a.id or 0) < (b.id or 0)
end

local function ClearAliasesByPrefix(prefix)
	for key in pairs(state.activeAlias) do
		if key:sub(1, 2) == prefix then
			state.activeAlias[key] = nil
		end
	end
end

-- Collapse duplicate active cooldowns deterministically (spell > item > action, then lowest id/slot):
-- - Readable entries collapse when icon, startTime, and duration all match (within 0.08s),
--   preserving distinct skills that share a cooldown with different icons.
-- - Secret combat macro fallbacks ("action") yield to any active spell, item, or earlier macro slot
--   sharing the exact same icon.
-- - Suppressed keys are recorded in state.activeAlias so Ready Skills lookups stay accurate.
local function DeduplicateActive()
	for aliasKey, targetKey in pairs(state.activeAlias) do
		local target = state.active[targetKey]
		if not (target and target.active and not target.finishing) then
			state.activeAlias[aliasKey] = nil
		end
	end

	local list = state.dedupBuf
	wipe(list)
	for _, entry in pairs(state.active) do
		if entry.active and not entry.finishing and entry.icon then
			list[#list + 1] = entry
		end
	end

	local n = #list
	if n < 2 then return end
	table.sort(list, CompareEntryPriority)

	local kept = state.keptBuf
	wipe(kept)
	for i = 1, n do
		local entry = list[i]
		local winner = nil
		for j = 1, #kept do
			local prev = kept[j]
			if prev.icon == entry.icon then
				if not entry.isSecret and not prev.isSecret then
					if entry.startTime and entry.duration and prev.startTime and prev.duration
						and math.abs(entry.startTime - prev.startTime) < 0.08
						and math.abs(entry.duration - prev.duration) < 0.08 then
						winner = prev
						break
					end
				elseif entry.kind == "action" then
					winner = prev
					break
				end
			end
		end

		if winner then
			if entry.seenAt and (not winner.seenAt or entry.seenAt < winner.seenAt) then
				winner.seenAt = entry.seenAt
			end
			state.activeAlias[entry.key] = winner.key
			state.active[entry.key] = nil
		else
			kept[#kept + 1] = entry
		end
	end
end

function ns:MarkCooldownFinished(entry, now)
	if not entry or entry.finishing then return end
	entry.active = false
	entry.finishing = true
	entry.finishAt = now
	entry.finishDuration = READY_FADE_DURATION
	entry.durationObj = nil
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

function ns:PruneFinishedCooldowns(now)
	local changed = false
	for key, entry in pairs(state.active) do
		if entry.finishing and (now - (entry.finishAt or now)) >= (entry.finishDuration or READY_FADE_DURATION) then
			state.active[key] = nil
			changed = true
		end
	end
	return changed
end

-- Lightweight poll for active secret combat cooldowns: WoW does not always fire
-- SPELL_UPDATE_COOLDOWN when a cooldown naturally hits 0, so we check NeverSecret isActive.
function ns:PollSecretCooldowns(now)
	if (now - state.lastSecretPoll) < SECRET_POLL_INTERVAL then return end
	state.lastSecretPoll = now

	for _, entry in pairs(state.active) do
		if entry.active and entry.isSecret and not entry.finishing then
			local stillActive = false
			if entry.kind == "spell" then
				if entry.fromCharge and C_Spell.GetSpellCharges then
					local ch = C_Spell.GetSpellCharges(entry.id)
					stillActive = (ch and ch.isActive) and true or false
				else
					local info = C_Spell.GetSpellCooldown(entry.id)
					stillActive = (info and info.isActive and info.isEnabled) and true or false
				end
			elseif entry.kind == "action" then
				local info = C_ActionBar.GetActionCooldown(entry.id)
				stillActive = (info and info.isActive and info.isEnabled) and true or false
			end
			if stillActive and entry.durationObj and entry.durationObj.IsZero then
				local z = entry.durationObj:IsZero()
				if not issecretvalue(z) and z then stillActive = false end
			end
			if not stillActive then
				self:MarkCooldownFinished(entry, now)
			end
		end
	end
end

local function FinalizeCategory(kindFilter, now)
	for key, entry in pairs(state.active) do
		if (not kindFilter or entry.kind == kindFilter) and not entry.seenThisPass and not entry.finishing then
			local stillTracked = (entry.kind == "spell" and state.trackedSpells[entry.id] ~= nil)
				or (entry.kind == "item" and state.trackedItems[entry.id] ~= nil)
				or (entry.kind == "action" and state.trackedActions[entry.id] ~= nil)
			if stillTracked and entry.active and (now - (entry.seenAt or now)) >= MIN_FINISH_AGE then
				ns:MarkCooldownFinished(entry, now)
			else
				state.active[key] = nil
			end
		end
	end
end

local function ScanSpellCooldowns(now, trustGCD)
	for i = 1, #state.trackedSpellList do
		local spellID = state.trackedSpellList[i]
		local icon = state.trackedSpells[spellID]
		local info = C_Spell.GetSpellCooldown(spellID)
		local onGcd = info and info.isOnGCD
		local onCd = info and info.isActive and info.isEnabled and not onGcd
		local rawStart, rawDur, fromCharge

		-- A readable 1.5s GCD must never mask a multi-charge spell's active charge recharge
		if onCd and not issecretvalue(info.duration) and info.duration <= MIN_COOLDOWN then
			onCd = false
		end

		if onCd then
			rawStart, rawDur = info.startTime, info.duration
			if not trustGCD and (issecretvalue(rawStart) or issecretvalue(rawDur)) and C_Spell.GetSpellCharges then
				local ch = C_Spell.GetSpellCharges(spellID)
				if ch and ch.isActive and ch.maxCharges and ch.maxCharges > 1 then
					fromCharge = true
					rawStart, rawDur = ch.cooldownStartTime, ch.cooldownDuration
				end
			end
		elseif C_Spell.GetSpellCharges then
			local ch = C_Spell.GetSpellCharges(spellID)
			if ch and ch.isActive and ch.maxCharges and ch.maxCharges > 1 then
				onCd = true
				fromCharge = true
				rawStart, rawDur = ch.cooldownStartTime, ch.cooldownDuration
			end
		end

		if onCd then
			local key = "s:" .. spellID
			local curIcon = (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)) or icon
			if issecretvalue(rawStart) or issecretvalue(rawDur) then
				local existing = state.active[key]
				if trustGCD or fromCharge or (existing and existing.active) then
					local durObj = fromCharge
						and (C_Spell.GetSpellChargeDuration and C_Spell.GetSpellChargeDuration(spellID))
						or (C_Spell.GetSpellCooldownDuration and C_Spell.GetSpellCooldownDuration(spellID, true))
					UpsertSecret(key, "spell", spellID, curIcon, durObj, fromCharge, now)
				end
			else
				UpsertReadable(key, "spell", spellID, curIcon, rawStart, rawDur, now, fromCharge)
			end
		end
	end
end

local function ScanItemCooldowns(now)
	for i = 1, #state.trackedItemList do
		local itemID = state.trackedItemList[i]
		local icon = state.trackedItems[itemID]
		local startTime, duration, enable = C_Item.GetItemCooldown(itemID)
		if enable and not issecretvalue(startTime) and not issecretvalue(duration) then
			local key = "i:" .. itemID
			local curIcon = (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) or icon
			UpsertReadable(key, "item", itemID, curIcon, startTime, duration, now)
		end
	end
end

local function ScanActionCooldowns(now, trustGCD)
	for i = 1, #state.trackedActionList do
		local slot = state.trackedActionList[i]
		local icon = state.trackedActions[slot]
		local info = C_ActionBar.GetActionCooldown(slot)
		local onGcd = info and info.isOnGCD
		if info and info.isActive and info.isEnabled and not onGcd then
			local curIcon = C_ActionBar.GetActionTexture(slot) or icon
			local key = "a:" .. slot
			if issecretvalue(info.startTime) or issecretvalue(info.duration) then
				local existing = state.active[key]
				if trustGCD or (existing and existing.active) then
					local durObj = C_ActionBar.GetActionCooldownDuration and C_ActionBar.GetActionCooldownDuration(slot, true)
					UpsertSecret(key, "action", slot, curIcon, durObj, false, now)
				end
			elseif info.duration > MIN_COOLDOWN then
				UpsertReadable(key, "action", slot, curIcon, info.startTime, info.duration, now)
			end
		end
	end
end

function ns:RefreshItemCooldowns()
	if state.dirtySources then
		self:ScanTrackedSources()
	end
	local now = GetTime()
	ClearAliasesByPrefix("i:")
	for _, entry in pairs(state.active) do
		if entry.kind == "item" then entry.seenThisPass = false end
	end
	ScanItemCooldowns(now)
	FinalizeCategory("item", now)
	DeduplicateActive()
	if ns.WakeTimeline then ns:WakeTimeline() end
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

function ns:RefreshActionCooldowns()
	if state.dirtySources then
		self:ScanTrackedSources()
	end
	local now = GetTime()
	ClearAliasesByPrefix("a:")
	for _, entry in pairs(state.active) do
		if entry.kind == "action" then entry.seenThisPass = false end
	end
	ScanActionCooldowns(now, false)
	FinalizeCategory("action", now)
	DeduplicateActive()
	if ns.WakeTimeline then ns:WakeTimeline() end
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

function ns:RefreshCooldowns(trustGCD)
	if state.dirtySources then
		self:ScanTrackedSources()
	end

	local now = GetTime()
	wipe(state.activeAlias)
	for _, entry in pairs(state.active) do
		entry.seenThisPass = false
	end

	ScanSpellCooldowns(now, trustGCD)
	ScanItemCooldowns(now)
	ScanActionCooldowns(now, trustGCD)
	FinalizeCategory(nil, now)
	DeduplicateActive()

	if ns.WakeTimeline then ns:WakeTimeline() end
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

---------------------------------------------------------------------------
-- Events (coalesced source scans; synchronous SPELL_UPDATE_COOLDOWN for isOnGCD)
---------------------------------------------------------------------------
local function FlushDirtySources()
	state.sourceScanPending = false
	if state.dirtySources then
		ns:ScanTrackedSources()
	end
	ns:RefreshCooldowns(false)
	if ns.RefreshReadyPicker then ns:RefreshReadyPicker() end
end

local function MarkSourcesDirty()
	state.dirtySources = true
	if not state.sourceScanPending then
		state.sourceScanPending = true
		if C_Timer and C_Timer.After then
			C_Timer.After(0, FlushDirtySources)
		else
			FlushDirtySources()
		end
	end
end

local function OnSpellCooldown()
	-- SpellSharedDocumentation: isOnGCD is authoritative during SPELL_UPDATE_COOLDOWN.
	ns:RefreshCooldowns(true)
end

local function OnSpellCharges()
	ns:RefreshCooldowns(false)
end

local function OnActionCooldown()
	ns:RefreshActionCooldowns()
end

local function OnBagCooldown()
	ns:RefreshItemCooldowns()
end

local function OnBagDelayed()
	if ns.RefreshReadyTray then ns:RefreshReadyTray() end
end

function ns:InitTracker()
	if state.inited then return end
	state.inited = true

	ns.PLAYER_ENTERING_WORLD = MarkSourcesDirty
	ns.ACTIONBAR_SLOT_CHANGED = MarkSourcesDirty
	ns.ACTIONBAR_PAGE_CHANGED = MarkSourcesDirty
	ns.UPDATE_BONUS_ACTIONBAR = MarkSourcesDirty
	ns.UPDATE_SHAPESHIFT_FORM = MarkSourcesDirty
	ns.UPDATE_MACROS = MarkSourcesDirty
	ns.PLAYER_EQUIPMENT_CHANGED = MarkSourcesDirty
	ns.SPELLS_CHANGED = MarkSourcesDirty

	ns.SPELL_UPDATE_COOLDOWN = OnSpellCooldown
	ns.SPELL_UPDATE_CHARGES = OnSpellCharges
	ns.ACTIONBAR_UPDATE_COOLDOWN = OnActionCooldown
	ns.BAG_UPDATE_COOLDOWN = OnBagCooldown
	ns.BAG_UPDATE_DELAYED = OnBagDelayed

	local e = ns.events
	e:RegisterEvent("PLAYER_ENTERING_WORLD")
	e:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
	e:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
	e:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
	e:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
	e:RegisterEvent("UPDATE_MACROS")
	e:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
	e:RegisterEvent("SPELLS_CHANGED")
	e:RegisterEvent("SPELL_UPDATE_COOLDOWN")
	e:RegisterEvent("SPELL_UPDATE_CHARGES")
	e:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
	e:RegisterEvent("BAG_UPDATE_COOLDOWN")
	e:RegisterEvent("BAG_UPDATE_DELAYED")
end
