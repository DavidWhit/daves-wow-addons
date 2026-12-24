-- daves_swap / Rules.lua
-- Pure WoW: Forever gameplay rules: hourly per-zone swap cap (10/hr),
-- combat/death/flight/instance/queue/camp checks, and proximity distance guard.

local _, ns = ...

local ZONE_CAP = 10
local ZONE_CAP_WINDOW = 3600
local ZONE_CAP_WARN = 3
local SWAP_COMBAT_REST = 6
local HOST_COMBAT_REST = 2
local HOST_REFRESH_PAUSE = 30
local HOST_AFTER_SWAP_PAUSE = 20
local HOST_RATE_CAP = 6
local HOST_RATE_WINDOW = 600

-- Forever camping & sleeping-bag auras (pause automatic hosting while resting).
local CAMP_AURAS = {
	[1229739] = true, -- Forever Campfire rest buff
	[1331671] = true, -- Cozy Sleeping Bag (lying down)
	[429960] = true,  -- Sleeping Bag (lying down)
}
local SLEEPING_BAG_BUILD_AURA = 429959
local SLEEPING_BAG_MAX_STACKS = 3

local BIG_CLASSIFICATIONS = {
	elite = true,
	rareelite = true,
	rare = true,
	worldboss = true,
}

local state = {
	inCombat = false,
	combatEndAt = nil,
	bigFightKind = nil,
	bigEndAt = nil,
	hostInviteTimes = {},
	lastOwnSwapAt = -1000,
}

---------------------------------------------------------------------------
-- Combat, Death, Flight & Queue Checks (Forever-native, secret-safe)
---------------------------------------------------------------------------
function ns.IsPlayerDead()
	local v = UnitIsDeadOrGhost("player")
	if v == nil or issecretvalue(v) then return false end
	return v == true
end

function ns.IsOnFlightPath()
	local v = UnitOnTaxi("player")
	if v == nil or issecretvalue(v) then return false end
	return v == true
end

local function CheckBigHostile(unit, requireCombat)
	if not UnitExists(unit) then return nil end
	local canAtk = UnitCanAttack("player", unit)
	if canAtk == nil or issecretvalue(canAtk) or not canAtk then return nil end
	local fighting = UnitAffectingCombat(unit)
	if fighting == nil or issecretvalue(fighting) then
		if requireCombat then return nil end
	elseif not fighting then
		return nil
	end
	local pc = UnitPlayerControlled(unit)
	if pc ~= nil and not issecretvalue(pc) and pc == true then
		return (not requireCombat) and "a player" or nil
	end
	local cls = UnitClassification(unit)
	if cls ~= nil and not issecretvalue(cls) and BIG_CLASSIFICATIONS[cls] then
		return "an elite"
	end
	local lvl = UnitLevel(unit)
	if lvl ~= nil and not issecretvalue(lvl) and lvl == -1 then
		return "a boss"
	end
	return nil
end

local function DetectBigOpponent()
	for _, u in ipairs({ "target", "focus", "boss1", "boss2", "boss3", "boss4", "boss5" }) do
		local kind = CheckBigHostile(u, false)
		if kind then return kind end
	end
	for i = 1, 40 do
		local kind = CheckBigHostile("nameplate" .. i, true)
		if kind then return kind end
	end
	return nil
end

local function UpdateCombatState(event)
	local now = GetTime()
	local inFight = InCombatLockdown() == true
	if event == "PLAYER_REGEN_DISABLED" then
		inFight = true
	elseif event == "PLAYER_REGEN_ENABLED" then
		inFight = false
	end

	if inFight then
		if not state.inCombat then
			state.bigFightKind = nil
		end
		if not state.bigFightKind then
			state.bigFightKind = DetectBigOpponent()
		end
		state.inCombat = true
		state.combatEndAt = now
		if state.bigFightKind then
			state.bigEndAt = now
		end
	elseif state.inCombat then
		state.inCombat = false
		state.combatEndAt = now
		if state.bigFightKind then
			state.bigEndAt = now
		end
	end
end

function ns.GetSwapCombatWait(now)
	UpdateCombatState()
	if state.inCombat then return true end
	if not state.combatEndAt then return nil end
	local left = SWAP_COMBAT_REST - ((now or GetTime()) - state.combatEndAt)
	return left > 0 and left or nil
end

function ns.GetQueuePauseReason()
	if C_LFGList and C_LFGList.HasActiveEntryInfo and C_LFGList.HasActiveEntryInfo() then
		return "listed in group finder"
	end
	if GetLFGMode and type(NUM_LE_LFG_CATEGORYS) == "number" then
		for cat = 1, NUM_LE_LFG_CATEGORYS do
			local mode = GetLFGMode(cat)
			if mode ~= nil and not issecretvalue(mode)
				and (mode == "queued" or mode == "listed" or mode == "rolecheck" or mode == "proposal") then
				return "queued in group finder"
			end
		end
	end
	if GetBattlefieldStatus then
		local maxQ = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or (MAX_BATTLEFIELD_QUEUES or 3)
		if issecretvalue(maxQ) or type(maxQ) ~= "number" then maxQ = 3 end
		for i = 1, maxQ do
			local status = GetBattlefieldStatus(i)
			if status ~= nil and not issecretvalue(status) and (status == "queued" or status == "confirm") then
				return "queued for battleground"
			end
		end
	end
	return nil
end

-- Strictly secret-safe aura check (never calls C_UnitAuras while auras are secret).
function ns.GetCampPauseReason()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
		return nil
	end
	if InCombatLockdown() then return nil end
	for i = 1, 40 do
		local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
		if aura == nil or issecretvalue(aura) then break end
		local sid = aura.spellId
		if sid ~= nil and not issecretvalue(sid) then
			if CAMP_AURAS[sid] then
				return sid == 1229739 and "resting at camp" or "in sleeping bag"
			end
			if sid == SLEEPING_BAG_BUILD_AURA then
				local stacks = aura.applications
				if stacks ~= nil and not issecretvalue(stacks) and type(stacks) == "number" and stacks < SLEEPING_BAG_MAX_STACKS then
					return "in sleeping bag"
				end
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Known Friend / Guildmate Protection (Forever-native O(1) lookups)
---------------------------------------------------------------------------
function ns.IsFriendOrGuildmate(name)
	local base = ns.BaseName(name)
	if not base then return false end
	if C_FriendList and C_FriendList.GetFriendInfo then
		local info = C_FriendList.GetFriendInfo(name) or (base ~= name and C_FriendList.GetFriendInfo(base))
		if info ~= nil and not issecretvalue(info) then
			return true
		end
	end
	if IsInGuild() and C_GuildInfo and C_GuildInfo.MemberExistsByName then
		local inG = C_GuildInfo.MemberExistsByName(name)
		if inG ~= nil and not issecretvalue(inG) and inG == true then
			return true
		end
		if base ~= name then
			local inGBase = C_GuildInfo.MemberExistsByName(base)
			if inGBase ~= nil and not issecretvalue(inGBase) and inGBase == true then
				return true
			end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Forever Hourly Per-Zone Swap Cap (10 swaps / 60 min per zone per character)
---------------------------------------------------------------------------
local function GetZoneCapBucket(create)
	local charKey = ns.GetCharKey()
	if not charKey or not ns.db then return nil end
	local mapKey = tostring(ns.GetZoneMapID("player") or "0")
	local all = ns.db.zoneCaps
	local charTable = all[charKey]
	if type(charTable) ~= "table" then
		if not create then return nil end
		charTable = {}
		all[charKey] = charTable
	end
	local bucket = charTable[mapKey]
	if type(bucket) ~= "table" or type(bucket.moves) ~= "table" then
		if not create then return nil end
		bucket = { start = time(), moves = {} }
		charTable[mapKey] = bucket
	end
	return bucket
end

local function CountMovesInWindow(bucket, now)
	if not bucket or type(bucket.start) ~= "number" or (now - bucket.start) >= ZONE_CAP_WINDOW then
		return now, 0
	end
	local count = 0
	for i = 1, #bucket.moves do
		if bucket.moves[i] >= bucket.start then
			count = count + 1
		end
	end
	return bucket.start, count
end

function ns.GetZoneCapSummary()
	local now = time()
	local bucket = GetZoneCapBucket(false)
	if not bucket then
		return 0, ZONE_CAP, 0
	end
	if type(bucket.holdUntil) == "number" and now < bucket.holdUntil then
		return ZONE_CAP, ZONE_CAP, bucket.holdUntil - now
	end
	local startAt, used = CountMovesInWindow(bucket, now)
	local resetSecs = used > 0 and math.max(0, (startAt + ZONE_CAP_WINDOW) - now) or 0
	return used, ZONE_CAP, resetSecs
end

function ns.GetZoneCapRemainingWait()
	local used, cap, resetSecs = ns.GetZoneCapSummary()
	if used >= cap and resetSecs > 0 then
		return resetSecs
	end
	return 0
end

function ns.IsZoneCapWarning()
	local used, cap = ns.GetZoneCapSummary()
	local left = cap - used
	return left > 0 and left <= ZONE_CAP_WARN, left
end

function ns.RecordZoneSwapMove()
	local now = time()
	local bucket = GetZoneCapBucket(true)
	if not bucket then return end
	local _, before = CountMovesInWindow(bucket, now)
	if before == 0 then
		bucket.start = now
	end
	bucket.moves[#bucket.moves + 1] = now
	bucket.holdUntil = nil
	while bucket.moves[1] and (now - bucket.moves[1]) > (2 * ZONE_CAP_WINDOW) do
		table.remove(bucket.moves, 1)
	end
	local _, used = CountMovesInWindow(bucket, now)
	ns.Log("cap", ("Recorded zone swap %d/%d"):format(used, ZONE_CAP))
end

function ns.RecordZoneSwapRefused()
	local now = time()
	local bucket = GetZoneCapBucket(true)
	if not bucket then return end
	local n = #bucket.moves
	local tenth = bucket.moves[n - ZONE_CAP + 1]
	local last = bucket.moves[n]
	if tenth and last and (now - last) < ZONE_CAP_WINDOW and (last - tenth) < ZONE_CAP_WINDOW then
		bucket.start = tenth
		bucket.holdUntil = last + ZONE_CAP_WINDOW
		ns.Log("cap", ("Zone cap reached; holding for %s"):format(ns.FormatClock(bucket.holdUntil - now)))
	end
end

function ns.RecordOwnSwapCompleted(now)
	state.lastOwnSwapAt = now or GetTime()
end

---------------------------------------------------------------------------
-- Swap & Host Eligibility Checks
---------------------------------------------------------------------------
function ns.CanRequestSwap(allowInGroup)
	local inst = ns.GetInstanceName()
	if inst then
		return false, "No layers in " .. inst .. " (open world only)."
	end
	if IsInGroup() and not allowInGroup then
		return false, "Leave your group first to swap layers."
	end
	if ns.IsPlayerDead() then
		return false, "Cannot swap while dead or a ghost."
	end
	if ns.IsOnFlightPath() then
		return false, "Cannot swap on a flight path."
	end
	local fightWait = ns.GetSwapCombatWait()
	if fightWait == true then
		return false, "Cannot swap while in combat."
	elseif type(fightWait) == "number" then
		return false, ("Wait %ds after combat to swap."):format(math.ceil(fightWait))
	end
	local capWait = ns.GetZoneCapRemainingWait()
	if capWait > 0 then
		return false, ("Zone cap (%d/hr) reached. Resets in %s."):format(ZONE_CAP, ns.FormatClock(capWait))
	end
	return true, nil
end

function ns.GetHostRateWait(now)
	local t = now or GetTime()
	local keep = {}
	for i = 1, #state.hostInviteTimes do
		local at = state.hostInviteTimes[i]
		if (t - at) < HOST_RATE_WINDOW then
			keep[#keep + 1] = at
		end
	end
	state.hostInviteTimes = keep
	if #keep < HOST_RATE_CAP then return nil end
	local oldest = keep[#keep - HOST_RATE_CAP + 1]
	local wait = (oldest + HOST_RATE_WINDOW) - t
	return wait > 0 and wait or nil
end

function ns.RecordHostInviteSent(now)
	state.hostInviteTimes[#state.hostInviteTimes + 1] = now or GetTime()
end

function ns.GetHostCombatPauseReason(now)
	UpdateCombatState()
	local mode = ns.db and ns.db.combatPauseMode or "elites"
	if mode == "off" then return nil end
	local t = now or GetTime()
	if mode == "all" then
		if state.inCombat then return "in combat" end
		if state.combatEndAt and (t - state.combatEndAt) < HOST_COMBAT_REST then
			return "after combat"
		end
		return nil
	end
	-- "elites" mode: only pause against elites, rares, bosses, or players.
	if state.inCombat and state.bigFightKind then
		return "fighting " .. state.bigFightKind
	end
	if state.bigEndAt and (t - state.bigEndAt) < HOST_COMBAT_REST then
		return "after elite fight"
	end
	return nil
end

function ns.GetHostGlobalPauseReason(now)
	local t = now or GetTime()
	if IsInInstance() then return "in an instance" end
	local q = ns.GetQueuePauseReason()
	if q then return q end
	local camp = ns.GetCampPauseReason()
	if camp then return camp end
	local combat = ns.GetHostCombatPauseReason(t)
	if combat then return combat end
	local evict = ns.GetEvictionRemaining(t)
	if evict ~= nil and evict <= HOST_REFRESH_PAUSE then
		return "world refresh imminent"
	end
	if (t - state.lastOwnSwapAt) < HOST_AFTER_SWAP_PAUSE then
		return ("post-swap (%ds)"):format(math.ceil(HOST_AFTER_SWAP_PAUSE - (t - state.lastOwnSwapAt)))
	end
	local rateWait = ns.GetHostRateWait(t)
	if rateWait then
		return ("rate limit (%dm)"):format(math.ceil(rateWait / 60))
	end
	return nil
end

-- Proximity check: returns true if asker is far enough away (or skipNear is off).
function ns.PassesProximityCheck(askerMapID, askerFx, askerFy)
	if not (ns.db and ns.db.skipNear) then return true, nil end
	local mine = ns.GetPlayerCoords()
	if not mine then return false, "own coordinates unreadable" end
	if not askerMapID then return false, "asker position unknown" end
	if tonumber(askerMapID) ~= mine.mapID then return true, nil end
	if not askerFx or not askerFy then return false, "asker coordinates missing" end
	local w, h = ns.GetMapWorldSize(mine.mapID)
	if not w or not h then return false, "map size unknown" end
	local ax, ay = askerFx * w, askerFy * h
	local dist = math.sqrt((mine.x - ax) ^ 2 + (mine.y - ay) ^ 2)
	local limit = ns.Clamp(tonumber(ns.db.skipNearYards) or 150, 50, 200)
	if dist < limit then
		return false, ("too close (%d yd < %d yd)"):format(math.floor(dist + 0.5), limit)
	end
	return true, nil
end

---------------------------------------------------------------------------
-- Events & Login Pruning
---------------------------------------------------------------------------
function ns.InitRules()
	ns.events:RegisterEvent("PLAYER_REGEN_DISABLED")
	ns.events:RegisterEvent("PLAYER_REGEN_ENABLED")
	ns.events:RegisterEvent("PLAYER_DEAD")
	ns.events:RegisterEvent("PLAYER_ALIVE")
	ns.events:RegisterEvent("PLAYER_UNGHOST")
end

function ns.OnRulesLogin()
	local now = time()
	local all = ns.db.zoneCaps or {}
	for charKey, zones in pairs(all) do
		if type(zones) ~= "table" then
			all[charKey] = nil
		else
			local kept = 0
			for mapKey, bucket in pairs(zones) do
				local last = type(bucket) == "table" and type(bucket.moves) == "table" and bucket.moves[#bucket.moves]
				local hold = type(bucket) == "table" and type(bucket.holdUntil) == "number" and now < bucket.holdUntil
				if hold or (type(last) == "number" and (now - last) < ZONE_CAP_WINDOW) then
					kept = kept + 1
				else
					zones[mapKey] = nil
				end
			end
			if kept == 0 then
				all[charKey] = nil
			end
		end
	end
end

function ns:PLAYER_REGEN_DISABLED()
	UpdateCombatState("PLAYER_REGEN_DISABLED")
	if ns.OnSwapCombatOrDeath then ns.OnSwapCombatOrDeath("combat") end
	ns.NotifyUI()
end

function ns:PLAYER_REGEN_ENABLED()
	UpdateCombatState("PLAYER_REGEN_ENABLED")
	ns.NotifyUI()
end

function ns:PLAYER_DEAD()
	if ns.OnSwapCombatOrDeath then ns.OnSwapCombatOrDeath("dead") end
	ns.NotifyUI()
end

function ns:PLAYER_ALIVE()
	ns.NotifyUI()
end

function ns:PLAYER_UNGHOST()
	ns.NotifyUI()
end
