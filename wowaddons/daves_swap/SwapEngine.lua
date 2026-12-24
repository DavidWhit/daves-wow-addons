-- daves_swap / SwapEngine.lua
-- Owns the outgoing swap lifecycle: requesting swaps (Who whisper, Guild, General),
-- shard-aware invite filtering, transfer verification, auto-leave, and optional greeting.

local _, ns = ...

local SWAP_COOLDOWN = 8
local SWAP_TTL = 90
local DIRECT_INVITE_WAIT = 10
local STOP_MIN_AGE = 1
local SAME_LAYER_CHECK_AFTER = 5
local SAME_LAYER_AUTOLEAVE = 12
local REFUSE_CHECK_AFTER = 3.2
local LATE_INVITE_TTL = 60
local SAME_HOST_AVOID_TTL = 300
local MOVER_AVOID_TTL = 600
local FRESH_CREATURES_NEEDED = 3

local state = {
	swap = nil,        -- active swap request / in-host-group state
	swapGroup = false, -- true while inside a swap host's party
	held = nil,        -- post-swap transfer state while waiting to leave party
	done = nil,        -- recently completed swap (for late-invite cleanup)
	notice = nil,
	noticeUntil = 0,
	noticeShort = nil,
	stoppedAt = -1000,
	shardArgTrusted = true,
	liveInvite = nil,
	inviteSeq = 0,
	internalDecline = false,
	inviteAcceptedAt = -1000,
	declineHooksInstalled = false,
	sendingGreet = false,
}

---------------------------------------------------------------------------
-- Notice & State Helpers
---------------------------------------------------------------------------
function ns.SetSwapNotice(text, seconds, shortText)
	state.notice = text
	state.noticeUntil = GetTime() + (seconds or 18)
	state.noticeShort = shortText
end

function ns.GetSwapNotice(now)
	local t = now or GetTime()
	if state.notice and t < state.noticeUntil then
		return state.notice, state.noticeShort
	end
	return nil, nil
end

local function SwapTTL()
	local s = state.swap
	if s and s.where == "direct" and not s.inviter then
		local p = s.who
		if type(p) == "table" then
			if ns.GetPendingWhoSearch() == p then return SWAP_TTL end
			if type(p.lastSentAt) == "number" and p.lastSentAt > s.at then
				return DIRECT_INVITE_WAIT + (p.lastSentAt - s.at)
			end
		end
		return DIRECT_INVITE_WAIT
	end
	return SWAP_TTL
end

function ns.IsWaitingForSwap(now)
	local t = now or GetTime()
	local s = state.swap
	if not (s and not s.joinedAt) then return false end
	local baseAt = s.invitedAt or s.at
	return (t - baseAt) <= SwapTTL()
end

function ns.IsSwapBusy()
	return ns.IsWaitingForSwap()
		or (state.swapGroup and state.swap ~= nil)
		or ns.GetPendingBoxAsk() ~= nil
		or ns.GetPendingWhoSearch() ~= nil
		or (state.held ~= nil and state.swapGroup)
end

function ns.GetActiveSwap()
	return state.swap
end

function ns.GetHeldSwap()
	return state.held
end

function ns.IsInSwapGroup()
	return state.swapGroup
end

function ns.GetHeardSummary()
	local s = state.swap
	if not (s and s.replies) then return 0, 0, 0, 0 end
	local total, inviting, sameLayer, busyOrOff = 0, 0, 0, 0
	local cur = ns.GetCurrentLayer()
	local myZone = ns.GetZoneMapID("player")
	for _, r in pairs(s.replies) do
		total = total + 1
		local sameZone = myZone ~= nil and r.zone == myZone
		local onMine = r.same or (sameZone and cur and r.layer and ns.SameLayer(r.layer, cur))
		if onMine then
			sameLayer = sameLayer + 1
		elseif r.mark == "h" then
			inviting = inviting + 1
		else
			busyOrOff = busyOrOff + 1
		end
	end
	return total, inviting, sameLayer, busyOrOff
end

---------------------------------------------------------------------------
-- Party & Phase Helpers (Forever-native, secret-safe)
---------------------------------------------------------------------------
local function SafeLeaveParty()
	if IsInGroup() then
		pcall(C_PartyInfo.LeaveParty)
	end
end

local function CloseInvitePopup()
	local seq = state.inviteSeq
	state.liveInvite = nil
	state.internalDecline = true
	if DeclineGroup then pcall(DeclineGroup) end
	if StaticPopup_Hide then
		pcall(StaticPopup_Hide, "PARTY_INVITE")
		C_Timer.After(0, function()
			if state.inviteSeq == seq and not state.liveInvite then
				state.internalDecline = true
				pcall(StaticPopup_Hide, "PARTY_INVITE")
				state.internalDecline = false
			end
		end)
	end
	state.internalDecline = false
end

local function IsInvitePopupVisible()
	if not StaticPopup_Visible then return true end
	local ok, vis = pcall(StaticPopup_Visible, "PARTY_INVITE")
	return ok and vis ~= nil and vis ~= false
end

local function FindPartyLeaderName()
	for i = 1, 4 do
		local unit = "party" .. i
		if UnitExists(unit) and ns.IsUnitGroupLeader(unit) then
			return ns.SafeUnitName(unit)
		end
	end
	return nil
end

local function FindPartyUnitByName(targetName)
	local base = ns.BaseName(targetName)
	if not base then return nil end
	for i = 1, 4 do
		local unit = "party" .. i
		if UnitExists(unit) then
			local uName = ns.SafeUnitName(unit)
			if uName and (uName == targetName or ns.BaseName(uName) == base) then
				return unit
			end
		end
	end
	return nil
end

local function ReadHostPhase(hostName)
	local unit = FindPartyUnitByName(hostName)
	if not unit then return nil, nil end
	local z = ns.GetZoneMapID(unit)
	local r = UnitPhaseReason(unit)
	if r ~= nil and issecretvalue(r) then return nil, z end
	if r == nil then return "here", z end
	if r == 1 then return "apart", z end
	return nil, z
end

local function IsAskedHost(name)
	local s = state.swap
	local base = ns.BaseName(name)
	if not (s and base) then return false end
	if s.replies then
		for k in pairs(s.replies) do
			if ns.BaseName(k) == base then return true end
		end
	end
	return ns.WasRecentlyAsked(name, s.at - 2)
end

local function IsLateSwapInvite(name, now)
	local d = state.done
	if not d or (now - d.at) > LATE_INVITE_TTL then return false end
	local base = ns.BaseName(name)
	if not base then return false end
	if d.host and ns.BaseName(d.host) == base then return false end
	if d.replies then
		for k in pairs(d.replies) do
			if ns.BaseName(k) == base then return true end
		end
	end
	return ns.WasRecentlyAsked(name, d.askAt - 2)
end

local function IsConfirmedHostGroup(s)
	local host = FindPartyLeaderName() or (s and s.inviter)
	local base = ns.BaseName(host)
	if not base then return false end
	if s and s.replies then
		for k, r in pairs(s.replies) do
			if ns.BaseName(k) == base and r.mark == "h" then return true end
		end
	end
	local e = ns.GetHostBookEntry(base)
	if e and type(e.hAt) == "number" and (time() - e.hAt) <= 90 then
		return true
	end
	if s and s.where == "guild" and ns.IsFriendOrGuildmate(base) then
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Greeting & Auto-Leave
---------------------------------------------------------------------------
local function SendSwapGreeting()
	if not (ns.db and ns.db.greetEnabled) then return end
	if not IsInGroup() then return end
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
	local raw = tostring(ns.db.greetText or ""):gsub("|", ""):gsub("[\r\n\t]", " ")
	raw = strtrim(raw)
	if raw == "" then return end
	if #raw > 120 then raw = raw:sub(1, 120) end
	state.sendingGreet = true
	pcall(C_ChatInfo.SendChatMessage, raw, "PARTY")
	state.sendingGreet = false
end

local function ScheduleAutoLeave(heldObj, now, joinedAt)
	local delay = ns.Clamp(tonumber(ns.db.autoLeaveDelay) or 0.5, 0.0, 10.0)
	local minWait = (ns.db and ns.db.greetEnabled) and 0.25 or 0.0
	local wait = joinedAt and math.max(minWait, (joinedAt + delay) - now) or math.max(minWait, delay)
	heldObj.auto = true
	heldObj.leaveAt = now + wait
	local token = heldObj.leaveAt
	C_Timer.After(wait, function()
		if state.swapGroup and state.held == heldObj and heldObj.auto and heldObj.leaveAt == token and IsInGroup() then
			ns.Log("leave", ("Auto-leaving %s's group (%.1fs after join)"):format(
				tostring(heldObj.host or "host"),
				GetTime() - (joinedAt or now)
			))
			SafeLeaveParty()
		end
	end)
end

local function CompleteSwap(newLayer, now)
	local s = state.swap
	if not s then return end
	ns.Log("swapped", ("%s -> %s (%.1fs)"):format(tostring(s.from or "?"), tostring(newLayer or "?"), now - (s.joinedAt or now)))

	if s.inviter and s.sameShardFrom and s.sameShardFrom[s.inviter] and state.shardArgTrusted then
		state.shardArgTrusted = false
		ns.Log("shard", "Same-shard flag moved us; disabling auto-decline on flag this session")
	end

	ns.RecordOwnSwapCompleted(now)
	if s.inviter and newLayer then
		ns.AvoidHost(s.inviter, newLayer, MOVER_AVOID_TTL)
	end

	local auto = (ns.db.autoLeave ~= false) and not IsInRaid()
	local joinedAt = s.joinedAt
	state.done = { at = now, askAt = s.at, host = s.inviter, replies = s.replies }
	state.held = {
		host = s.inviter,
		from = s.from,
		to = newLayer,
		auto = auto,
		leaveAt = nil,
	}
	state.swap = nil

	SendSwapGreeting()
	if auto then
		ScheduleAutoLeave(state.held, now, joinedAt)
		ns.SetSwapNotice("Moved to a new layer - leaving group.", 10, "Swapped")
	else
		ns.SetSwapNotice("Moved to a new layer - you can leave the group.", 20, "Swapped")
	end
	ns.NotifyUI()
end

local function JudgeHostDidNotMove(s, now)
	if not (s and s.joinedAt and state.swapGroup and not state.held) then return false end

	if not s.transferAt and (now - s.joinedAt) >= REFUSE_CHECK_AFTER then
		local phase, hostZone = ReadHostPhase(s.inviter)
		local myZone = ns.GetZoneMapID("player")
		if phase == "apart" and myZone and hostZone and hostZone == myZone then
			s.refusedByServer = true
			return true
		elseif phase == "here" and myZone and hostZone and hostZone == myZone and ns.IsPrivateShardBuild() then
			s.sameLayerConfirmed = true
			return true
		end
	end

	if not s.transferAt and (now - s.joinedAt) >= SAME_LAYER_CHECK_AFTER then
		if (s.freshReads or 0) >= FRESH_CREATURES_NEEDED or (now - s.joinedAt) >= SAME_LAYER_AUTOLEAVE then
			return true
		end
	end
	return false
end

local function AutoLeaveFailedSwap(s)
	if state.swap ~= s then return end
	local canLeave = (not IsInRaid()) and (
		IsConfirmedHostGroup(s)
		or s.where == "direct"
		or s.where == "general"
		or s.where == "layer"
		or s.where == "guild"
	)
	if not canLeave then
		state.swapGroup = false
		state.swap = nil
		ns.NotifyUI()
		return
	end

	local myZone = ns.GetZoneMapID("player")
	local _, hostZone = ReadHostPhase(s.inviter)
	if s.refusedByServer then
		ns.RecordZoneSwapRefused()
		ns.SetSwapNotice("Game did not move you (zone hourly limit may be full).", 25, "Not moved")
	elseif myZone and hostZone and hostZone ~= myZone then
		local zName = ns.GetMapName(hostZone) or "another zone"
		ns.SetSwapNotice("Host was in " .. zName .. ". Click Swap Layer again.", 20, "Other zone")
	else
		local cur = ns.GetCurrentLayer()
		if s.inviter and cur then
			ns.AvoidHost(s.inviter, cur, SAME_HOST_AVOID_TTL)
		end
		ns.SetSwapNotice("Host was on your layer. Click Swap Layer again.", 20, "Same layer")
	end

	SafeLeaveParty()
	state.swapGroup = false
	state.swap = nil
	ns.NotifyUI()
end

---------------------------------------------------------------------------
-- Public Swap Actions
---------------------------------------------------------------------------
function ns.StopSwapRequest(via)
	local stopped = false
	if ns.GetPendingBoxAsk() then
		ns.DropBoxAsk("stopped", "Request cancelled.")
		stopped = true
	end
	if ns.StopWhoSearch() then
		stopped = true
	end
	if ns.IsWaitingForSwap() then
		state.stoppedAt = state.swap.at
		state.swap = nil
		stopped = true
	end
	if state.liveInvite then
		CloseInvitePopup()
		stopped = true
	end
	if stopped then
		ns.Log("stop", "Stopped asking (" .. tostring(via or "") .. ")")
		ns.SetSwapNotice("Stopped asking.", 8, "Stopped")
		ns.NotifyUI()
	end
	return stopped
end

function ns.LeaveSwapGroup()
	if state.swapGroup and IsInGroup() then
		SafeLeaveParty()
	end
	state.swap = nil
	state.held = nil
	state.swapGroup = false
	ns.NotifyUI()
end

function ns.RequestSwap(wantLayer, via)
	local now = GetTime()
	if state.swap and not state.swap.joinedAt and (now - state.swap.at) > SwapTTL() then
		state.swap = nil
	end

	local ok, reason = ns.CanRequestSwap(false)
	if not ok then
		ns.SetSwapNotice(reason, 12, "Blocked")
		ns.NotifyUI()
		return false
	end

	if (state.swap and (now - state.swap.at) < SWAP_COOLDOWN)
		or (now - state.stoppedAt) < SWAP_COOLDOWN
		or (now - ns.GetWhoLastAt()) < SWAP_COOLDOWN then
		return false
	end

	local cur = ns.GetCurrentLayer()
	if wantLayer and cur and ns.SameLayer(wantLayer, cur) then
		ns.SetSwapNotice("You are already on that layer.", 10)
		ns.NotifyUI()
		return false
	end

	if not cur and not wantLayer then
		ns.ScanNearbyUnits(false)
		cur = ns.GetCurrentLayer()
		if not cur then
			ns.SetSwapNotice("Reading your layer - target or mouse over any NPC first.", 12, "Reading layer")
			ns.NotifyUI()
			return false
		end
	end

	-- Primary Forever path: silent /who zone host search + addon whispers.
	if ns.CanUseWhoSearch() then
		if ns.GetPendingWhoSearch() then
			ns.SetSwapNotice("Still searching for hosts...", 5, "Searching")
			return false
		end
		if ns.GetPendingBoxAsk() then ns.DropBoxAsk("replaced") end
		local started, errMsg = ns.StartWhoSwapSearch(wantLayer, via)
		if started then
			state.notice = nil
			ns.NotifyUI()
			return true
		end
		ns.SetSwapNotice(errMsg or "Search failed - try Guild or General.", 15, "Search failed")
		ns.NotifyUI()
		return false
	end

	-- Fallback: General or /layer channel (box prefill when restricted).
	return ns.RequestGeneralSwap(via, wantLayer)
end

function ns.RequestGuildSwap(via, wantLayer)
	local ok, reason = ns.CanRequestSwap(false)
	if not ok then
		ns.SetSwapNotice(reason, 12, "Blocked")
		ns.NotifyUI()
		return false
	end
	if not IsInGuild() then
		ns.SetSwapNotice("You are not in a guild.", 10)
		ns.NotifyUI()
		return false
	end
	ns.StopWhoSearch()
	local mode = ns.OpenChatBoxAsk("guild", nil, wantLayer)
	if mode == "box" then
		ns.SetSwapNotice("Request in chat box - press Enter to send, Escape to cancel.", 20, "Press Enter")
	else
		ns.SetSwapNotice("Asked your guild for a layer invite.", 15, "Asked guild")
	end
	ns.NotifyUI()
	return true
end

function ns.RequestGeneralSwap(via, wantLayer)
	local ok, reason = ns.CanRequestSwap(false)
	if not ok then
		ns.SetSwapNotice(reason, 12, "Blocked")
		ns.NotifyUI()
		return false
	end
	local chId = ns.GetGeneralChannelID() or ns.GetLayerChannelID()
	if not chId then
		ns.SetSwapNotice("Join General (/join general) to post a layer request.", 15, "No channel")
		ns.NotifyUI()
		return false
	end
	local where = (chId == ns.GetGeneralChannelID()) and "general" or "layer"
	ns.StopWhoSearch()
	local mode = ns.OpenChatBoxAsk(where, chId, wantLayer)
	if mode == "box" then
		ns.SetSwapNotice("Request in chat box - press Enter to send, Escape to cancel.", 20, "Press Enter")
	else
		ns.SetSwapNotice("Asked in channel for a layer invite.", 15, "Asked")
	end
	ns.NotifyUI()
	return true
end

-- Smart primary action used by Panel Swap button, MiniBar icon, and keybind.
function ns.GetPrimarySwapButtonState(now)
	local t = now or GetTime()
	if state.swapGroup then
		if state.swap and JudgeHostDidNotMove(state.swap, t) then
			return "Leave & Retry", true, "retry"
		end
		return "Leave Group", true, "leave"
	end
	if ns.GetPendingBoxAsk() then
		return "Cancel Ask", true, "stop"
	end
	local who = ns.GetPendingWhoSearch()
	if who and not who.dispatched then
		return "Stop Search", (t - who.at) >= STOP_MIN_AGE, "stop"
	end
	if ns.IsWaitingForSwap(t) then
		return "Stop Asking", (t - state.swap.at) >= STOP_MIN_AGE, "stop"
	end
	if ns.GetInstanceName() then
		return "Instance", false, "blocked"
	end
	if IsInGroup() then
		local guestCount = ns.GetHostedGuestInfo and ns.GetHostedGuestInfo() or 0
		if guestCount > 0 and ns.IsUnitGroupLeader("player") then
			return guestCount == 1 and "Kick Guest" or ("Kick Guests (%d)"):format(guestCount), true, "kick"
		end
		return "In Group", false, "blocked"
	end
	if ns.IsPlayerDead() then
		return "Dead", false, "blocked"
	end
	local fight = ns.GetSwapCombatWait(t)
	if fight == true then
		return "In Combat", false, "blocked"
	elseif type(fight) == "number" then
		return ("Swap in %ds"):format(math.ceil(fight)), false, "blocked"
	end
	local capWait = ns.GetZoneCapRemainingWait()
	if capWait > 0 then
		return "Wait " .. ns.FormatClock(capWait), false, "blocked"
	end
	if ns.IsOnFlightPath() then
		return "In Flight", false, "blocked"
	end
	if not ns.GetCurrentLayer() then
		return "Reading...", false, "reading"
	end
	local cooling = (state.swap and (t - state.swap.at) < SWAP_COOLDOWN)
		or (t - state.stoppedAt) < SWAP_COOLDOWN
		or (t - ns.GetWhoLastAt()) < SWAP_COOLDOWN
	local warn, left = ns.IsZoneCapWarning()
	local label = warn and ("Swap (%d left)"):format(left) or "Swap Layer"
	return label, not cooling, "swap"
end

function ns.TriggerSmartSwapAction(via)
	local _, enabled, action = ns.GetPrimarySwapButtonState(GetTime())
	if action == "retry" then
		local want = state.swap and state.swap.want or nil
		ns.LeaveSwapGroup()
		C_Timer.After(0.25, function() ns.RequestSwap(want, via) end)
	elseif action == "leave" then
		ns.LeaveSwapGroup()
	elseif action == "kick" and enabled then
		if ns.KickHostedGuests then
			ns.KickHostedGuests(via or "button")
			ns.NotifyUI()
		end
	elseif action == "stop" and enabled then
		ns.StopSwapRequest(via)
	elseif action == "swap" and enabled then
		ns.RequestSwap(nil, via)
	elseif action == "reading" then
		ns.ScanNearbyUnits(false)
		if ns.GetCurrentLayer() then
			ns.RequestSwap(nil, via)
		else
			ns.SetSwapNotice("Target or mouse over an NPC to detect your layer.", 10, "Reading layer")
			ns.NotifyUI()
		end
	end
end

---------------------------------------------------------------------------
-- Callbacks from Comms, Detector & Rules
---------------------------------------------------------------------------
function ns.OnWhoAskDispatched(search)
	state.swap = {
		at = GetTime(),
		from = search.from,
		want = search.want,
		where = "direct",
		who = search,
		reach = search.sent,
		replies = {},
	}
	state.notice = nil
	ns.NotifyUI()
end

function ns.OnWhoBurstProgress(search)
	if state.swap and state.swap.who == search then
		state.swap.reach = search.sent
	end
end

function ns.OnWhoAskFailed(_, msg)
	ns.SetSwapNotice(msg, 15, "No hosts")
	ns.NotifyUI()
end

function ns.ShouldRunGuildFallback(search)
	if not ns.IsWaitingForSwap() then return false end
	if not state.swap or state.swap.who ~= search or state.swap.inviter then return false end
	if ns.IsPlayerDead() or ns.GetSwapCombatWait() then return false end
	local curZone = ns.GetZoneMapID("player")
	if search.zoneMapID and curZone and curZone ~= search.zoneMapID then return false end
	return true
end

function ns.OnPublicAskEchoed(where, from, want)
	state.swap = {
		at = GetTime(),
		from = from,
		want = want,
		where = where,
		replies = {},
	}
	state.notice = nil
	ns.NotifyUI()
end

function ns.OnPeerHeardReply(hostName, layer, zoneMapID, mark)
	if not (state.swap and not state.swap.joinedAt) then return end
	state.swap.replies = state.swap.replies or {}
	state.swap.replies[hostName] = {
		layer = layer,
		zone = zoneMapID,
		mark = mark,
		same = false,
	}
	ns.NotifyUI()
end

function ns.OnPeerSameReply(hostName)
	if not (state.swap and not state.swap.joinedAt) then return end
	state.swap.replies = state.swap.replies or {}
	local r = state.swap.replies[hostName] or {}
	r.same = true
	r.mark = "s"
	state.swap.replies[hostName] = r
	ns.NotifyUI()
end

function ns.OnSwapCreatureRead(guid, layerId)
	local s = state.swap
	if not (s and s.joinedAt) then return end
	local cur = ns.GetCurrentLayer()
	if cur and ns.SameLayer(layerId, cur) then
		s.readGuids = s.readGuids or {}
		if not s.readGuids[guid] then
			s.readGuids[guid] = true
			s.freshReads = (s.freshReads or 0) + 1
		end
	end
end

function ns.OnLayerChanged(newLayer, _, now)
	local s = state.swap
	if s and s.joinedAt and s.from and not ns.SameLayer(s.from, newLayer) then
		CompleteSwap(newLayer, now)
	end
end

function ns.OnSameShardRawConfirmed(rawId, now)
	local s = state.swap
	if s and s.joinedAt and s.transferAt and s.rawFrom and rawId ~= s.rawFrom then
		CompleteSwap(ns.GetCurrentLayer() or rawId, now)
	end
end

function ns.OnShardTransfer(_, _, now)
	local s = state.swap
	if s and s.joinedAt and not s.transferAt then
		s.transferAt = now
		ns.Log("transfer", ("Shard transfer %.1fs after join"):format(now - s.joinedAt))
		if (now - ns.GetBorderCrossingAt()) > 3 then
			ns.RecordZoneSwapMove()
		end
		-- If host already reported its layer id in replies, adopt it immediately.
		local host = FindPartyLeaderName() or s.inviter
		local r = host and s.replies and s.replies[ns.BaseName(host) or host]
		if r and r.layer and (not s.from or not ns.SameLayer(r.layer, s.from)) then
			ns.AdoptHostReportedLayer(r.layer)
		end
		if state.swap == s then
			-- Complete transfer bookkeeping immediately even if no nearby NPCs read the new layer yet.
			CompleteSwap(ns.GetCurrentLayer() or (r and r.layer) or "new", now)
		end
		ns.NotifyUI()
	end
end

function ns.OnZoneChanged()
	if ns.GetPendingBoxAsk() then
		ns.DropBoxAsk("moved", "Zone changed - click Swap Layer again.")
	end
	ns.StopWhoSearch()
	if state.liveInvite and ns.GetZoneCapRemainingWait() > 0 and IsInvitePopupVisible() then
		if state.swap and not state.swap.joinedAt then state.swap = nil end
		CloseInvitePopup()
		ns.SetSwapNotice("Invite declined - this zone's hourly swaps are used up.", 15, "Zone cap")
	end
	ns.NotifyUI()
end

function ns.OnSwapCombatOrDeath(kind)
	if ns.GetPendingBoxAsk() then
		ns.DropBoxAsk(kind, kind == "dead" and "Swap cancelled (dead)." or "Swap cancelled (combat).")
	end
	ns.StopWhoSearch()
	if state.liveInvite and IsInvitePopupVisible() and not IsInGroup() then
		if state.swap and not state.swap.joinedAt then state.swap = nil end
		CloseInvitePopup()
		ns.SetSwapNotice(
			kind == "dead" and "Invite declined (dead)." or "Invite declined (in combat).",
			12,
			kind == "dead" and "Dead" or "In combat"
		)
		ns.NotifyUI()
	end
end

function ns.OnEnterWorld(isInitialLogin)
	if ns.OnHostEnterWorld then
		ns.OnHostEnterWorld(isInitialLogin)
	end
end

---------------------------------------------------------------------------
-- Group & Invite Events
---------------------------------------------------------------------------
local function CancelActiveInvite(reason, noticeText, shortText)
	state.liveInvite = nil
	if ns.GetPendingBoxAsk() then
		ns.DropBoxAsk(reason)
	end
	ns.StopWhoSearch()
	if state.swap and not state.swap.joinedAt then
		state.swap = nil
	end
	ns.Log("decline", reason)
	ns.SetSwapNotice(noticeText, 6, shortText)
	ns.NotifyUI()
end

local function OnUserAcceptGroup()
	state.inviteAcceptedAt = GetTime()
end

local function OnUserDeclineGroup()
	if state.internalDecline then return end
	if IsInGroup() then return end
	if (GetTime() - state.inviteAcceptedAt) < 1.0 then return end
	if (state.swap and not state.swap.joinedAt and state.swap.inviter) or state.liveInvite then
		CancelActiveInvite("User declined swap invite", "Swap invite declined.", "Declined")
	end
end

function ns.InitSwapEngine()
	ns.events:RegisterEvent("PARTY_INVITE_REQUEST")
	ns.events:RegisterEvent("PARTY_INVITE_CANCEL")
	ns.events:RegisterEvent("GROUP_JOINED")
	ns.events:RegisterEvent("GROUP_LEFT")
	ns.events:RegisterEvent("ADDON_ACTION_BLOCKED")
	ns.events:RegisterEvent("ADDON_ACTION_FORBIDDEN")

	if not state.declineHooksInstalled then
		state.declineHooksInstalled = true
		if AcceptGroup then
			hooksecurefunc("AcceptGroup", OnUserAcceptGroup)
		end
		if DeclineGroup then
			hooksecurefunc("DeclineGroup", OnUserDeclineGroup)
		end
	end
end

function ns:PARTY_INVITE_CANCEL()
	local s = state.swap
	if not (s and not s.joinedAt and (s.inviter or state.liveInvite)) then return end
	local inviter = s.inviter
	local wait = math.max(0.15, 1.05 - (GetTime() - state.inviteAcceptedAt))
	C_Timer.After(wait, function()
		if state.swap == s and not s.joinedAt and s.inviter == inviter
			and not IsInGroup() and (GetTime() - state.inviteAcceptedAt) >= 1.0 then
			CancelActiveInvite("Swap invite cancelled or expired", "Swap invite cancelled.", "Cancelled")
		end
	end)
end

function ns.OnSwapLogin()
	-- Clean session start.
end

function ns:PARTY_INVITE_REQUEST(inviterName, _, _, _, _, otherShardFlag)
	state.inviteSeq = state.inviteSeq + 1
	if inviterName == nil or issecretvalue(inviterName) or type(inviterName) ~= "string" then return end
	local now = GetTime()
	local base = ns.BaseName(inviterName) or inviterName
	local s = state.swap
	local waiting = s ~= nil and not s.joinedAt and (now - s.at) <= SWAP_TTL
	local asked = waiting and IsAskedHost(base)
	local knownPersonal = ns.IsFriendOrGuildmate(base)

	-- Auto-decline late invites from other hosts right after we already swapped.
	if not asked and not knownPersonal and not IsInGroup() and IsLateSwapInvite(base, now) then
		CloseInvitePopup()
		ns.Log("decline", base .. " (late invite after swap)")
		ns.NotifyUI()
		return
	end

	if not waiting then return end

	-- Ignore unrelated player invites during silent /who searches so friends never hijack swap state.
	if s.where == "direct" and not asked then
		return
	end

	local sameShard = ns.IsPrivateShardBuild() and (otherShardFlag ~= nil and not issecretvalue(otherShardFlag) and otherShardFlag == false)
	if sameShard then
		local cur = ns.GetCurrentLayer()
		if cur then ns.AvoidHost(base, cur, SAME_HOST_AVOID_TTL) end
		s.sameShardFrom = s.sameShardFrom or {}
		s.sameShardFrom[base] = true
		if asked and not knownPersonal and state.shardArgTrusted and (s.sameDeclined or 0) < 10 then
			s.sameDeclined = (s.sameDeclined or 0) + 1
			CloseInvitePopup()
			ns.Log("decline", base .. " (same shard)")
			ns.SetSwapNotice("Declined same-layer host; still waiting for another.", 15, "Same layer")
			ns.NotifyUI()
			return
		end
	end

	if asked then
		if ns.IsPlayerDead() or ns.GetSwapCombatWait(now) then
			if state.swap == s and not s.joinedAt then state.swap = nil end
			CloseInvitePopup()
			ns.SetSwapNotice("Invite declined (combat/dead).", 12, "Unfit")
			ns.NotifyUI()
			return
		end
		if ns.GetZoneCapRemainingWait() > 0 then
			if state.swap == s and not s.joinedAt then state.swap = nil end
			CloseInvitePopup()
			ns.SetSwapNotice("Invite declined (zone hourly limit reached).", 15, "Zone cap")
			ns.NotifyUI()
			return
		end
	end

	-- Accept-ready invite: pause any remaining /who whispers immediately!
	if asked then
		state.liveInvite = { name = base, at = now }
	end
	s.inviter = base
	s.invitedAt = now
	ns.StopWhoSearch()
	if ns.GetPendingBoxAsk() then ns.DropBoxAsk("invited") end
	ns.Log("invited", base .. (sameShard and " (same shard)" or " (other shard)"))
	ns.SetSwapNotice("Invite from " .. base .. " - accept to swap layers.", 30, "Invited")
	ns.NotifyUI()
end

function ns:GROUP_JOINED()
	state.liveInvite = nil
	local s = state.swap
	local now = GetTime()
	if s and s.inviter and not s.joinedAt and (now - (s.invitedAt or s.at)) <= SWAP_TTL then
		s.joinedAt = now
		s.rawFrom = ns.GetCurrentLayerRaw()
		state.swapGroup = true
		ns.StopWhoSearch()
		if ns.GetPendingBoxAsk() then ns.DropBoxAsk("joined") end
		ns.Log("joined", "Joined host " .. tostring(s.inviter))

		-- Handle rare packet order where SHARD_TRANSFER fired moments before GROUP_JOINED.
		local lastShard = ns.GetLastShardTransferAt and ns.GetLastShardTransferAt() or -1000
		if (now - lastShard) <= 2.0 and (now - state.inviteAcceptedAt) <= 4.0 and lastShard >= (state.inviteAcceptedAt - 0.1) then
			ns.OnShardTransfer(nil, false, now)
			return
		end

		ns.ScanNearbyUnits(false)
		C_Timer.After(1.5, function() ns.ScanNearbyUnits(false) end)
		C_Timer.After(REFUSE_CHECK_AFTER + 0.1, function()
			if state.swap == s and JudgeHostDidNotMove(s, GetTime()) and (s.refusedByServer or s.sameLayerConfirmed) then
				AutoLeaveFailedSwap(s)
			end
		end)
		C_Timer.After(SAME_LAYER_CHECK_AFTER + 0.3, function()
			local leader = FindPartyLeaderName()
			if leader then s.inviter = ns.BaseName(leader) or leader end
			local function pollVerdict()
				if state.swap ~= s then return end
				ns.ScanNearbyUnits(true)
				local t = GetTime()
				if JudgeHostDidNotMove(s, t) and (s.refusedByServer or s.sameLayerConfirmed or (t - s.joinedAt) >= SAME_LAYER_AUTOLEAVE) then
					AutoLeaveFailedSwap(s)
				elseif (t - s.joinedAt) < 45 then
					C_Timer.After(2.0, pollVerdict)
				end
			end
			pollVerdict()
		end)
		ns.NotifyUI()
	elseif ns.GetPendingBoxAsk() then
		ns.DropBoxAsk("grouped", "In a group - request cancelled.")
	end
end

function ns:GROUP_LEFT()
	if state.swapGroup then
		state.swapGroup = false
		state.swap = nil
		if state.held then
			state.held = nil
		end
		ns.Log("left", "Left swap group")
		C_Timer.After(1.5, function() ns.ScanNearbyUnits(true) end)
		ns.NotifyUI()
	end
end

function ns:ADDON_ACTION_BLOCKED(addonName, fn)
	if addonName == ns.ADDON then
		ns.Log("blocked", tostring(fn))
	end
end

function ns:ADDON_ACTION_FORBIDDEN(addonName, fn)
	if addonName == ns.ADDON then
		ns.Log("forbidden", tostring(fn))
	end
end
