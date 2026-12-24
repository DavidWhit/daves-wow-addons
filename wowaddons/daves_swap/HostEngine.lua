-- daves_swap / HostEngine.lua
-- Owns hosting state, incoming swap request matching, claim coordination,
-- invite spacing, guest tracking, /swap kick, and helped counters.
-- Zero loot-method hijacking, zero raid-frame mutation, zero sound muting.

local _, ns = ...

local PARTY_MAX = 5
local PLAYER_COOLDOWN = 60
local INVITE_SPACING = 1.0
local PENDING_TTL = 60
local CLAIM_DELAY_MAX = 1.2
local HEARD_COOLDOWN = 10
local LATE_ACCEPT_WINDOW = 240

local state = {
	hosting = true,
	hosted = {},
	pending = {},
	came = {},
	guestSince = {},
	lastInviteAt = 0,
	lastInviteByName = {},
	claims = {},
	heardCooldown = {},
	askers = {},
	stats = { requests = 0, askers = 0, invites = 0, joined = 0, skipped = 0 },
}

---------------------------------------------------------------------------
-- Pure Queries
---------------------------------------------------------------------------
function ns.IsHosting()
	return state.hosting
end

function ns.GetHostStats()
	return state.stats
end

function ns.GetHelpedCounts()
	local h = ns.db and ns.db.helped
	if type(h) ~= "table" then return 0, 0 end
	local today = (h.day == date("%Y-%m-%d") and type(h.today) == "number") and h.today or 0
	return today, type(h.total) == "number" and h.total or 0
end

local function PendingCount()
	local now = GetTime()
	local n = 0
	for name, at in pairs(state.pending) do
		if (now - at) > PENDING_TTL then
			state.pending[name] = nil
		else
			n = n + 1
		end
	end
	return n
end

local function ReadPartyMembers()
	if not IsInGroup() then return {} end
	if IsInRaid() then return nil end
	local list = {}
	for i = 1, PARTY_MAX - 1 do
		local unit = "party" .. i
		if UnitExists(unit) then
			local name = ns.SafeUnitName(unit)
			if not name then return nil end
			list[#list + 1] = ns.BaseName(name) or name
		end
	end
	return list
end

function ns.CanHostInvite()
	if not state.hosting then return false, "host off" end
	if ns.IsSwapBusy and ns.IsSwapBusy() then return false, "own swap active" end

	local globalPause = ns.GetHostGlobalPauseReason()
	if globalPause then return false, globalPause end

	local members = ReadPartyMembers()
	if not members then return false, "in a raid" end
	for i = 1, #members do
		if not state.hosted[members[i]] then
			return false, "in a group"
		end
	end
	if #members > 0 and not ns.IsUnitGroupLeader("player") then
		return false, "not group leader"
	end
	if (1 + #members + PendingCount()) >= PARTY_MAX then
		return false, "group full"
	end
	return true, nil
end

function ns.GetHostPauseReason()
	if not state.hosting then return nil end
	if ns.IsSwapBusy and ns.IsSwapBusy() then return nil end
	local ok, why = ns.CanHostInvite()
	if ok then return nil end
	return why
end

function ns.GetHostedGuestInfo()
	if not IsInGroup() or IsInRaid() then return 0, nil, 0 end
	local now = GetTime()
	local count, oldestName, oldestSince = 0, nil, nil
	for name, since in pairs(state.guestSince) do
		count = count + 1
		if not oldestSince or since < oldestSince then
			oldestName = name
			oldestSince = since
		end
	end
	if count == 0 then return 0, nil, 0 end
	return count, oldestName, math.max(0, now - oldestSince)
end

---------------------------------------------------------------------------
-- Hosting Controls & Guest Cleanup
---------------------------------------------------------------------------
function ns.KickHostedGuests(reason)
	local members = ReadPartyMembers() or {}
	if #members == 0 or not ns.IsUnitGroupLeader("player") then return 0 end
	local removed = 0
	for i = 1, #members do
		local name = members[i]
		if state.hosted[name] then
			pcall(C_PartyInfo.UninviteUnit, name)
			removed = removed + 1
		end
	end
	if removed > 0 then
		ns.Log("kick", ("Requested removal of %d hosted guest(s) (%s)"):format(removed, tostring(reason or "")))
	end
	return removed
end

function ns.SetHosting(on, via)
	local want = on == true
	if state.hosting == want then return end
	state.hosting = want
	ns.db.hosting = want
	ns.Log("host", (want and "ON" or "OFF") .. (via and (" (" .. via .. ")") or ""))
	if not want then
		local n = ns.KickHostedGuests("host off")
		if n > 0 then
			ns.Print(("Host OFF: removed %d hosted guest(s)."):format(n))
		end
	end
	ns.NotifyUI()
end

---------------------------------------------------------------------------
-- Peer Replies (Heard / Same / Claim)
---------------------------------------------------------------------------
local function SendHeardReply(req, mark)
	local sender = req.sender
	local now = GetTime()
	if state.heardCooldown[sender] and (now - state.heardCooldown[sender]) < HEARD_COOLDOWN then
		return
	end
	state.heardCooldown[sender] = now

	local cur = ns.GetCurrentLayer() or "-"
	local myZone = ns.GetZoneMapID("player")
	local zoneStr = myZone and tostring(myZone) or "-"
	local dist = (req.source == "guild") and "GUILD" or "WHISPER"
	local target = (dist == "WHISPER") and (req.fullSender or ns.GetFullSender(sender)) or nil

	if req.protocol == "native" then
		ns.SendNativeMessage(("DS1|HEARD|%s|%s|%s"):format(cur, zoneStr, mark), dist, target)
	elseif req.protocol == "interop" and ns.IsLayerSwapInteropActive() then
		ns.SendInteropMessage(("heard %s|%s|%s|%s"):format(sender, cur, zoneStr, mark), dist, target)
	end
end

local function SendSameReply(req)
	local target = req.fullSender or ns.GetFullSender(req.sender)
	if not target then return end
	if req.protocol == "native" then
		ns.SendNativeMessage("DS1|SAME", "WHISPER", target)
	elseif req.protocol == "interop" and ns.IsLayerSwapInteropActive() then
		ns.SendInteropMessage("same", "WHISPER", target)
	end
end

local function SendClaim(req)
	if req.source == "direct" or req.source == "whisper" then return end
	local dist = (req.source == "guild") and "GUILD" or "CHANNEL"
	local ch = (dist == "CHANNEL") and ns.GetLayerChannelID() or nil
	if dist == "CHANNEL" and not ch then return end
	ns.SendNativeMessage("DS1|CLAIM|" .. req.sender, dist, ch)
	if ns.IsLayerSwapInteropActive() then
		ns.SendInteropMessage("claim " .. req.sender, dist, ch)
	end
end

function ns.OnPeerClaim(targetName, byHost)
	local base = ns.BaseName(targetName)
	if base then
		state.claims[base] = { by = byHost, at = GetTime() }
	end
end

---------------------------------------------------------------------------
-- Invite Execution & Incoming Request Evaluation
---------------------------------------------------------------------------
local function ExecuteInvite(req)
	local name = req.sender
	if state.pending[name] then return end
	local now = GetTime()
	if (now - state.lastInviteAt) < INVITE_SPACING then
		C_Timer.After(INVITE_SPACING, function()
			if state.hosting then ExecuteInvite(req) end
		end)
		return
	end
	local ok, why = ns.CanHostInvite()
	if not ok then
		state.stats.skipped = state.stats.skipped + 1
		ns.Log("skip", ("%s: %s"):format(name, why))
		SendHeardReply(req, "p")
		return
	end

	state.lastInviteAt = now
	state.lastInviteByName[name] = now
	state.pending[name] = now
	state.hosted[name] = true
	state.stats.invites = state.stats.invites + 1
	ns.RecordHostInviteSent(now)

	SendHeardReply(req, "h")
	local target = req.fullSender or name
	local called, err = pcall(C_PartyInfo.InviteUnit, target)
	ns.Log("invite", ("%s (%s): %s"):format(name, req.source, called and "sent" or tostring(err)))
	ns.NotifyUI()
end

function ns.OnIncomingSwapRequest(req)
	if type(req) ~= "table" or not req.sender then return end
	local sender = req.sender
	local myBase = ns.BaseName(ns.PlayerFullName())
	if sender == myBase then return end

	state.stats.requests = state.stats.requests + 1
	if not state.askers[sender] then
		state.askers[sender] = true
		state.stats.askers = state.stats.askers + 1
	end

	if not state.hosting then
		SendHeardReply(req, "o")
		ns.NotifyUI()
		return
	end

	-- Per-player cooldown
	local last = state.lastInviteByName[sender]
	if last and (GetTime() - last) < PLAYER_COOLDOWN then
		state.stats.skipped = state.stats.skipped + 1
		SendHeardReply(req, "s")
		return
	end

	-- Zone match check
	local myZone = ns.GetZoneMapID("player")
	if req.zoneMapID then
		if not myZone or tonumber(req.zoneMapID) ~= myZone then
			state.stats.skipped = state.stats.skipped + 1
			SendHeardReply(req, "s")
			return
		end
	elseif req.source == "direct" then
		state.stats.skipped = state.stats.skipped + 1
		SendHeardReply(req, "s")
		return
	end

	-- Layer match check
	local cur = ns.GetCurrentLayer()
	if req.want then
		if not cur or not ns.SameLayer(cur, req.want) then
			state.stats.skipped = state.stats.skipped + 1
			SendHeardReply(req, "s")
			return
		end
	elseif req.avoid then
		if not cur then
			ns.ScanNearbyUnits(true)
			cur = ns.GetCurrentLayer()
		end
		if not cur then
			state.stats.skipped = state.stats.skipped + 1
			SendHeardReply(req, "s")
			return
		end
		if ns.SameLayer(cur, req.avoid) then
			state.stats.skipped = state.stats.skipped + 1
			SendHeardReply(req, "s")
			if ns.CanHostInvite() then
				SendSameReply(req)
			end
			return
		end
	end

	-- Optional proximity check (skip nearby askers)
	local farEnough, nearWhy = ns.PassesProximityCheck(req.zoneMapID, req.fx, req.fy)
	if not farEnough then
		state.stats.skipped = state.stats.skipped + 1
		ns.Log("skip", ("%s: %s"):format(sender, nearWhy or "nearby"))
		SendHeardReply(req, "s")
		return
	end

	local ok, pauseWhy = ns.CanHostInvite()
	if not ok then
		state.stats.skipped = state.stats.skipped + 1
		ns.Log("skip", ("%s: %s"):format(sender, pauseWhy or "paused"))
		SendHeardReply(req, "p")
		return
	end

	-- Direct whispers invite immediately; channel/guild asks yield briefly to avoid duplicate invites.
	if req.source == "direct" then
		ExecuteInvite(req)
		return
	end

	local heardAt = GetTime()
	local delay = 0.15 + math.random() * CLAIM_DELAY_MAX
	C_Timer.After(delay, function()
		if not state.hosting then return end
		local claim = state.claims[sender]
		if claim and claim.at >= (heardAt - 0.5) then
			ns.Log("yield", ("%s claimed by %s"):format(sender, claim.by))
			SendHeardReply(req, "s")
			return
		end
		SendClaim(req)
		ExecuteInvite(req)
	end)
end

---------------------------------------------------------------------------
-- Public Chat Listener (General, Guild, /layer, Whisper)
---------------------------------------------------------------------------
local function HandlePublicChat(source, msg, sender)
	if sender == nil or issecretvalue(sender) or type(sender) ~= "string" then return end
	if msg == nil or issecretvalue(msg) or type(msg) ~= "string" then return end

	local base = ns.BaseName(sender)
	local myBase = ns.BaseName(ns.PlayerFullName())
	if not base then return end

	if base == myBase then
		ns.NotifyOwnChatEcho(source, msg)
		return
	end

	if not ns.IsChatLayerRequest(msg, source) then return end

	local tag = ns.ParseInteropTag(msg)
	ns.OnIncomingSwapRequest({
		sender = base,
		fullSender = sender,
		source = source,
		protocol = tag and "interop" or "chat",
		zoneMapID = tag and tag.zone or nil,
		avoid = tag and tag.avoid or nil,
		want = tag and tag.want or nil,
		fx = tag and tag.fx or nil,
		fy = tag and tag.fy or nil,
		rules = tag and tag.rules or 0,
	})
end

---------------------------------------------------------------------------
-- Roster & System Decline Tracking
---------------------------------------------------------------------------
local function IncrementHelped()
	local h = ns.db.helped
	local day = date("%Y-%m-%d")
	if h.day ~= day then
		h.day = day
		h.today = 0
	end
	h.today = (h.today or 0) + 1
	h.total = (h.total or 0) + 1
end

local function SyncRoster()
	if IsInRaid() then
		wipe(state.guestSince)
		wipe(state.hosted)
		wipe(state.came)
		wipe(state.pending)
		ns.NotifyUI()
		return
	end
	local members = ReadPartyMembers()
	if not members then return end
	local now = GetTime()
	local present = {}

	for i = 1, #members do
		local name = members[i]
		present[name] = true
		if state.hosted[name] and not state.came[name] then
			local invitedAt = state.lastInviteByName[name]
			if not invitedAt or (now - invitedAt) > LATE_ACCEPT_WINDOW then
				state.hosted[name] = nil
				state.pending[name] = nil
			else
				state.pending[name] = nil
				state.came[name] = true
				state.guestSince[name] = now
				if state.hosting then
					state.stats.joined = state.stats.joined + 1
					IncrementHelped()
					ns.Log("guest", name .. " joined host group")
				else
					ns.Log("guest", name .. " accepted late invite while Host OFF")
				end
			end
		end
	end

	for name in pairs(state.guestSince) do
		if not present[name] then
			state.guestSince[name] = nil
			state.hosted[name] = nil
			state.came[name] = nil
			state.pending[name] = nil
		end
	end
	ns.NotifyUI()
end

local function MatchSystemPattern(text, globalKey)
	local pat = _G[globalKey]
	if pat == nil or issecretvalue(pat) or type(pat) ~= "string" or not pat:find("%s", 1, true) then
		return false
	end
	local matched = false
	for part in (pat .. "%s"):gmatch("(.-)%%s") do
		part = strtrim(part)
		if part ~= "" then
			if not text:find(part, 1, true) then return false end
			matched = true
		end
	end
	return matched
end

---------------------------------------------------------------------------
-- Events & Lifecycle
---------------------------------------------------------------------------
function ns.InitHostEngine()
	local evs = {
		"CHAT_MSG_CHANNEL",
		"CHAT_MSG_GUILD",
		"CHAT_MSG_WHISPER",
		"CHAT_MSG_SYSTEM",
		"GROUP_ROSTER_UPDATE",
		"UNIT_NAME_UPDATE",
	}
	for i = 1, #evs do
		ns.events:RegisterEvent(evs[i])
	end
end

function ns.OnHostLogin()
	state.hosting = (ns.db.hosting ~= false)
end

function ns.OnHostLogout()
	-- Nothing to persist beyond ns.db.helped and ns.db.hosting.
end

function ns.OnHostEnterWorld(isInitialLogin)
	if isInitialLogin and ns.db.hostOnLogin ~= false and not state.hosting then
		state.hosting = true
		ns.db.hosting = true
		ns.Log("host", "ON (fresh login)")
	end
end

function ns:CHAT_MSG_CHANNEL(msg, sender, _, _, _, _, zoneChannelID, _, channelBaseName)
	local source
	if channelBaseName ~= nil and not issecretvalue(channelBaseName) and type(channelBaseName) == "string"
		and channelBaseName:lower() == "layer" then
		source = "layer"
	elseif zoneChannelID ~= nil and not issecretvalue(zoneChannelID) and zoneChannelID == 1 then
		source = "general"
	end
	if source then
		HandlePublicChat(source, msg, sender)
	end
end

function ns:CHAT_MSG_GUILD(msg, sender)
	HandlePublicChat("guild", msg, sender)
end

function ns:CHAT_MSG_WHISPER(msg, sender)
	HandlePublicChat("whisper", msg, sender)
end

function ns:CHAT_MSG_SYSTEM(text)
	if text == nil or issecretvalue(text) or type(text) ~= "string" then return end
	local isDecline = MatchSystemPattern(text, "ERR_DECLINE_GROUP_S")
	local isBusy = MatchSystemPattern(text, "ERR_ALREADY_IN_GROUP_S")
		or text:lower():find("already in a group", 1, true) ~= nil
	if not (isDecline or isBusy) then return end

	for name in pairs(state.pending) do
		if text:find(name, 1, true) then
			state.pending[name] = nil
			state.hosted[name] = nil
			if isBusy then
				state.lastInviteByName[name] = nil
			end
			ns.Log("freed", name .. (isDecline and " declined" or " already grouped"))
		end
	end
end

function ns:GROUP_ROSTER_UPDATE()
	SyncRoster()
end

function ns:UNIT_NAME_UPDATE(unit)
	if unit ~= nil and not issecretvalue(unit) and type(unit) == "string"
		and unit:find("^party%d") and IsInGroup() then
		SyncRoster()
	end
end
