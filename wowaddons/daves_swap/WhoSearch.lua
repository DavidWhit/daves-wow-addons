-- daves_swap / WhoSearch.lua
-- Forever zone /who host discovery, level/class band slicing, host book &
-- same-layer avoidance caches, taint-safe Who UI handling, and burst whispers.

local _, ns = ...

local WHO_TIMEOUT = 5
local WHO_RELEASE_TTL = 20
local WHO_MAX_RESULTS = 50
local WHO_LIST_CAP = 49
local WHO_BURST_SIZE = 8
local WHO_BURST_INTERVAL = 1.0
local WHO_MAX_ROUNDS = 40
local WHO_PIC_TTL = 15 * 60
local WHO_BAND_SKIP = 15 * 60
local ASKED_TTL = 15 * 60
local ASKED_MAX = 1500
local BOOK_TTL = 7 * 86400
local BOOK_MAX = 150
local GONE_TTL = 600
local AVOID_DEFAULT = 20

local MAP_BANDS = { { 1, 19 }, { 20, 29 }, { 30, 39 }, { 40, 49 }, { 50, 59 }, { 60, 60 } }
local CLASS_LIST = { "WARRIOR", "PALADIN", "SHAMAN", "HUNTER", "ROGUE", "PRIEST", "MAGE", "WARLOCK", "DRUID" }

local state = {
	whoPending = nil,
	whoInFlight = nil,
	whoSeq = 0,
	whoLastAt = -1000,
	whoNoMapFilter = false,
	whoZoneBands = {},
	whoLastBand = nil,
	whoBandCursor = -1,
	whoRefused = nil,
	guildLaterSearch = nil,
	askedAt = {},
	sentTo = {},
	avoid = {},
}

---------------------------------------------------------------------------
-- Queries
---------------------------------------------------------------------------
function ns.CanUseWhoSearch()
	if state.whoRefused then return false end
	if not (C_FriendList and C_FriendList.SendWho and C_FriendList.GetNumWhoResults and C_FriendList.GetWhoInfo) then
		return false
	end
	return C_ChatInfo ~= nil and C_ChatInfo.SendAddonMessage ~= nil
end

function ns.GetPendingWhoSearch()
	return state.whoPending
end

function ns.GetWhoLastAt()
	return state.whoLastAt
end

---------------------------------------------------------------------------
-- Host Book, Recently Asked & Same-Layer Avoidance Caches
---------------------------------------------------------------------------
function ns.RememberHost(name, layer, zoneMapID, isHosting, statusMark)
	local base = ns.BaseName(name)
	if not base or not ns.db then return end
	local book = ns.db.hostBook
	local e = book[base] or {}
	e.at = time()
	e.gone = nil
	if layer then e.layer = layer end
	if zoneMapID then e.zone = tostring(zoneMapID) end
	if isHosting ~= nil then e.host = isHosting and true or nil end
	if statusMark == "h" or statusMark == "s" then
		e.deprio = nil
		if statusMark == "h" then e.hAt = e.at end
	elseif statusMark == "p" then
		e.deprio = 3
		e.pAt = e.at
	elseif statusMark == "o" then
		e.deprio = 6
	end
	book[base] = e
end

function ns.GetHostBookEntry(name)
	local base = ns.BaseName(name)
	if not base or not ns.db then return nil end
	return ns.db.hostBook[base]
end

function ns.AvoidHost(name, layerId, durationSecs)
	local base = ns.BaseName(name)
	if not base or not layerId then return end
	local now = GetTime()
	local untilAt = now + (durationSecs or AVOID_DEFAULT)
	local prev = state.avoid[base]
	if prev and ns.SameLayer(prev.layer, layerId) and prev.untilAt > untilAt then
		untilAt = prev.untilAt
	end
	state.avoid[base] = {
		layer = layerId,
		untilAt = untilAt,
		isMover = (durationSecs and durationSecs >= 300) or (prev and prev.isMover and prev.untilAt > now) or false,
	}
end

function ns.IsHostAvoided(name)
	local base = ns.BaseName(name)
	if not base then return false end
	local e = state.avoid[base]
	if not e then return false end
	local now = GetTime()
	if now > e.untilAt then
		state.avoid[base] = nil
		return false
	end
	if e.isMover and ns.IsPrivateShardBuild() then
		return true
	end
	local cur = ns.GetCurrentLayer()
	return cur ~= nil and ns.SameLayer(e.layer, cur)
end

local function PruneHostBook()
	local book = ns.db and ns.db.hostBook
	if type(book) ~= "table" then return end
	local now = time()
	local keys = {}
	for k, e in pairs(book) do
		if type(e) ~= "table" or type(e.at) ~= "number" or (now - e.at) > BOOK_TTL then
			book[k] = nil
		else
			keys[#keys + 1] = k
		end
	end
	if #keys > BOOK_MAX then
		table.sort(keys, function(a, b) return book[a].at > book[b].at end)
		for i = BOOK_MAX + 1, #keys do
			book[keys[i]] = nil
		end
	end
end

local function PruneAsked()
	local now = GetTime()
	local keys = {}
	for name, at in pairs(state.askedAt) do
		if (now - at) >= ASKED_TTL then
			state.askedAt[name] = nil
		else
			keys[#keys + 1] = name
		end
	end
	if #keys > ASKED_MAX then
		table.sort(keys, function(a, b) return state.askedAt[a] > state.askedAt[b] end)
		for i = ASKED_MAX + 1, #keys do
			state.askedAt[keys[i]] = nil
		end
	end
end

function ns.WasRecentlyAsked(name, sinceTime)
	local base = ns.BaseName(name)
	if not base then return false end
	for key, at in pairs(state.askedAt) do
		if at >= sinceTime and (key == name or ns.BaseName(key) == base) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Taint-Safe /who UI Restore (Zero Blizzard Frame UnregisterEvent Mutation)
---------------------------------------------------------------------------
local function RestoreWhoUi(queryObj)
	if queryObj and state.whoInFlight ~= queryObj then return end
	state.whoInFlight = nil
	if C_FriendList and C_FriendList.SetWhoToUi then
		local keepUi = false
		for _, frameName in ipairs({ "LFGWhoListFrame", "WhoFrame" }) do
			local fr = _G[frameName]
			if type(fr) == "table" and fr.IsVisible and fr:IsVisible() then
				keepUi = true
				break
			end
		end
		if not keepUi then
			pcall(C_FriendList.SetWhoToUi, false)
		end
	end
end

---------------------------------------------------------------------------
-- Zone Slicing & Sorting Helpers
---------------------------------------------------------------------------
local function BandKey(b)
	return b[1] .. "-" .. b[2] .. (b.cls and (" " .. b.cls) or "")
end

local function BuildClassSlices(lo, hi, counts)
	local side = UnitFactionGroup("player")
	local skip = (side == "Horde") and "PALADIN" or (side == "Alliance") and "SHAMAN" or nil
	local out = {}
	for i = 1, #CLASS_LIST do
		local cls = CLASS_LIST[i]
		if cls ~= skip then
			out[#out + 1] = { lo, hi, cls = cls, n = (counts and counts[cls]) or 0, idx = i }
		end
	end
	table.sort(out, function(a, b) return a.n > b.n or (a.n == b.n and a.idx < b.idx) end)
	return out
end

local function BuildBandsFromLevels(levels)
	local counts = {}
	for i = 1, #levels do
		local lv = levels[i]
		for bIdx = 1, #MAP_BANDS do
			local b = MAP_BANDS[bIdx]
			if lv >= b[1] and lv <= b[2] then
				counts[bIdx] = (counts[bIdx] or 0) + 1
			end
		end
	end
	local out = {}
	for bIdx = 1, #MAP_BANDS do
		local b = MAP_BANDS[bIdx]
		out[#out + 1] = { b[1], b[2], n = counts[bIdx] or 0 }
	end
	table.sort(out, function(a, b) return a.n > b.n or (a.n == b.n and a[1] > b[1]) end)
	return out
end

local function NextQueuedBand(zoneRec, now)
	while type(zoneRec.queue) == "table" and #zoneRec.queue > 0 do
		local b = zoneRec.queue[1]
		local seenAt = zoneRec.seen[BandKey(b)]
		if not (seenAt and (now - seenAt) < WHO_BAND_SKIP) then
			return b
		end
		table.remove(zoneRec.queue, 1)
	end
	return nil
end

function ns.HasMoreWhoBands(search)
	if type(search) ~= "table" then return false end
	if search.full then return true end
	local lb = state.whoLastBand
	local zr = lb and state.whoZoneBands[lb.map]
	if type(zr) == "table" and type(zr.queue) == "table" and zr.at and (GetTime() - zr.at) < WHO_PIC_TTL then
		local now = GetTime()
		for i = 1, #zr.queue do
			local seenAt = zr.seen[BandKey(zr.queue[i])]
			if not (seenAt and (now - seenAt) < WHO_BAND_SKIP) then
				return true
			end
		end
	end
	return false
end

local function FormatZoneWhoTerm(zoneName)
	local tag = (WHO_TAG_ZONE ~= nil and not issecretvalue(WHO_TAG_ZONE) and type(WHO_TAG_ZONE) == "string" and WHO_TAG_ZONE ~= "")
		and WHO_TAG_ZONE or "z-"
	return tag .. '"' .. zoneName .. '"'
end

local function FormatClassWhoTerm(cls)
	local loc = type(LOCALIZED_CLASS_NAMES_MALE) == "table" and LOCALIZED_CLASS_NAMES_MALE[cls]
	if loc == nil or issecretvalue(loc) or type(loc) ~= "string" or loc == "" then
		loc = cls:sub(1, 1) .. cls:sub(2):lower()
	end
	local tag = (WHO_TAG_CLASS ~= nil and not issecretvalue(WHO_TAG_CLASS) and type(WHO_TAG_CLASS) == "string" and WHO_TAG_CLASS ~= "")
		and WHO_TAG_CLASS or "c-"
	return tag .. '"' .. loc .. '"'
end

local function BuildWhoQuery(zoneName, mapID)
	if mapID and not state.whoNoMapFilter then
		local now = GetTime()
		local zr = state.whoZoneBands[mapID] or { seen = {} }
		state.whoZoneBands[mapID] = zr
		local band = (zr.at and (now - zr.at) < WHO_PIC_TTL) and NextQueuedBand(zr, now) or nil
		state.whoLastBand = { map = mapID, lo = band and band[1], hi = band and band[2], cls = band and band.cls, ref = band }
		local text = zoneName and FormatZoneWhoTerm(zoneName) or ""
		if band then
			text = (text ~= "" and (text .. " ") or "") .. band[1] .. "-" .. band[2]
			if band.cls then
				text = text .. " " .. FormatClassWhoTerm(band.cls)
			end
		end
		return text, { classIDs = {}, raceIDs = {}, uiMapIDs = { mapID } }
	end
	state.whoLastBand = nil
	local maxLv = GetMaxPlayerLevel()
	if maxLv == nil or issecretvalue(maxLv) or type(maxLv) ~= "number" or maxLv < 10 then maxLv = 60 end
	state.whoBandCursor = (state.whoBandCursor + 1) % 7
	local z = zoneName and FormatZoneWhoTerm(zoneName) or nil
	if state.whoBandCursor == 0 then
		return z or ("1-" .. maxLv), nil
	end
	local step = math.ceil(maxLv / 6)
	local lo = (state.whoBandCursor - 1) * step + 1
	local hi = math.min(maxLv, lo + step - 1)
	local range = lo .. "-" .. hi
	return z and (z .. " " .. range) or range, nil
end

local function SortByHostBook(names)
	local book = ns.db and ns.db.hostBook
	if type(book) ~= "table" then return names end
	local now = time()
	local known, rest, deprio = {}, {}, {}
	for i = 1, #names do
		local n = names[i]
		local e = book[ns.BaseName(n) or n]
		if e and type(e.deprio) == "number" and e.deprio > 0 then
			deprio[#deprio + 1] = n
			e.deprio = e.deprio - 1
			if e.deprio <= 0 then e.deprio = nil end
		elseif e and e.host and not (type(e.gone) == "number" and (now - e.gone) < GONE_TTL) then
			known[#known + 1] = n
		else
			rest[#rest + 1] = n
		end
	end
	for i = 1, #rest do known[#known + 1] = rest[i] end
	for i = 1, #deprio do known[#known + 1] = deprio[i] end
	return known
end

local function FilterUnasked(names)
	PruneAsked()
	local book = ns.db and ns.db.hostBook or {}
	local nowWall = time()
	local out = {}
	for i = 1, #names do
		local n = names[i]
		local e = book[ns.BaseName(n) or n]
		if e and type(e.gone) == "number" and (nowWall - e.gone) < GONE_TTL then
			e = nil
		end
		if not state.askedAt[n] or (e and e.host) then
			out[#out + 1] = n
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Burst Whisper Engine & /who Lifecycle
---------------------------------------------------------------------------
local function SendWhoBurst(search)
	if state.whoPending ~= search then return end
	search.rounds = search.rounds + 1
	local sentThisRound = 0
	local interop = ns.IsLayerSwapInteropActive()

	search.nativeSent = search.nativeSent or {}
	while #search.queue > 0 and sentThisRound < WHO_BURST_SIZE do
		local target = search.queue[1]
		local ok, res
		if search.nativeSent[target] then
			ok, res = true, 0
		else
			ok, res = ns.SendNativeMessage(search.nativePayload, "WHISPER", target)
			if not ok and res == 3 then
				break -- AddonMessageThrottle: retry next second
			end
			if ok then
				search.nativeSent[target] = true
				local sentAt = GetTime()
				search.lastSentAt = sentAt
				state.askedAt[target] = sentAt
				state.sentTo[target] = sentAt
				if not search.dispatched then
					search.dispatched = true
					if ns.OnWhoAskDispatched then
						ns.OnWhoAskDispatched(search)
					end
				end
			end
		end
		if interop then
			local okI, resI = ns.SendInteropMessage(search.interopPayload, "WHISPER", target)
			if not okI and resI == 3 then
				break -- Retry interop next second without re-sending native
			end
			if not ok and okI then
				ok, res = okI, resI
			end
		end
		table.remove(search.queue, 1)
		sentThisRound = sentThisRound + 1

		if ok then
			search.sent = search.sent + 1
			search.lastSentAt = GetTime()
			state.askedAt[target] = search.lastSentAt
			state.sentTo[target] = search.lastSentAt
			if not search.dispatched then
				search.dispatched = true
				if ns.OnWhoAskDispatched then
					ns.OnWhoAskDispatched(search)
				end
			end
		else
			search.failed = (search.failed or 0) + 1
			search.failReason = search.failReason or res
		end
	end

	if ns.OnWhoBurstProgress then
		ns.OnWhoBurstProgress(search)
	end

	if #search.queue > 0 and search.rounds < WHO_MAX_ROUNDS then
		C_Timer.After(WHO_BURST_INTERVAL, function() SendWhoBurst(search) end)
		ns.NotifyUI()
		return
	end

	state.whoPending = nil
	if search.bandRef and #search.queue == 0 then
		search.bandRef.zoneRec.seen[search.bandRef.key] = GetTime()
	end
	search.doneAt = GetTime()
	ns.Log("who", ("Whispered %d/%d players"):format(search.sent, #search.names))

	if search.sent > 0 and search.guildLater and #search.guildLater > 0 and (ns.db.guildLast ~= false) then
		state.guildLaterSearch = search
		C_Timer.After(3.2, function()
			if state.guildLaterSearch ~= search then return end
			state.guildLaterSearch = nil
			if state.whoPending or not search.guildLater then return end
			if ns.ShouldRunGuildFallback and ns.ShouldRunGuildFallback(search) then
				local batch = search.guildLater
				search.guildLater = nil
				search.guildAsked = {}
				for i = 1, #batch do
					search.names[#search.names + 1] = batch[i]
					search.guildAsked[ns.BaseName(batch[i]) or batch[i]] = true
				end
				search.queue = batch
				search.rounds = 0
				state.whoPending = search
				SendWhoBurst(search)
			end
		end)
	elseif search.sent == 0 then
		if search.failReason == 1 or search.failReason == 4 then
			state.whoRefused = tostring(search.failReason)
		end
		if ns.OnWhoAskFailed then
			ns.OnWhoAskFailed(search, search.failReason and "Addon whispers blocked here - try Guild or General." or "Addon messages throttled - try again in a moment.")
		end
	end
	ns.NotifyUI()
end

function ns.StartWhoSwapSearch(wantLayer, via)
	local zoneName = ns.GetZoneName()
	local mapID = ns.GetZoneMapID("player")
	state.whoSeq = state.whoSeq + 1

	local now = GetTime()
	for target, at in pairs(state.sentTo) do
		if (now - at) > 60 then state.sentTo[target] = nil end
	end

	local queryText, filters = BuildWhoQuery(zoneName, mapID)
	local search = {
		id = state.whoSeq,
		at = now,
		via = via,
		from = ns.GetCurrentLayer(),
		want = wantLayer,
		zoneMapID = mapID,
		zoneName = zoneName,
		nativePayload = ns.BuildNativeAskPayload(wantLayer),
		interopPayload = ns.BuildInteropAskText(wantLayer),
		sent = 0,
		rounds = 0,
		dispatched = false,
	}

	state.whoPending = search
	state.whoInFlight = search
	state.guildLaterSearch = nil
	pcall(C_FriendList.SetWhoToUi, true)

	local origin = (Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social) or 1
	local ok, err
	if filters then
		ok, err = pcall(C_FriendList.SendWho, queryText, origin, filters)
		if not ok then
			state.whoNoMapFilter = true
			queryText = BuildWhoQuery(zoneName, nil)
			ok, err = pcall(C_FriendList.SendWho, queryText, origin)
		end
	else
		ok, err = pcall(C_FriendList.SendWho, queryText, origin)
	end

	if not ok then
		state.whoPending = nil
		RestoreWhoUi(search)
		ns.Log("who", "SendWho failed: " .. tostring(err))
		return false, "Player search failed - try Guild or General."
	end

	state.whoLastAt = now
	ns.Log("who", "Searching zone " .. (zoneName or "?"))
	C_Timer.After(WHO_RELEASE_TTL, function() RestoreWhoUi(search) end)
	C_Timer.After(WHO_TIMEOUT, function()
		if state.whoPending == search and not search.names then
			state.whoPending = nil
			RestoreWhoUi(search)
			ns.Log("who", "Search timed out")
			if ns.OnWhoAskFailed then
				ns.OnWhoAskFailed(search, "Player search timed out - click Swap Layer again.")
			end
			ns.NotifyUI()
		end
	end)
	return true, nil
end

function ns.StopWhoSearch()
	local p = state.whoPending
	state.whoPending = nil
	if p then
		p.guildLater = nil
	end
	if state.guildLaterSearch then
		state.guildLaterSearch.guildLater = nil
		state.guildLaterSearch = nil
	end
	return p
end

function ns:WHO_LIST_UPDATE()
	local q = state.whoInFlight
	if not q then return end
	local search = state.whoPending
	local active = (search == q and not search.names)

	local num, total = C_FriendList.GetNumWhoResults()
	if num == nil or issecretvalue(num) or type(num) ~= "number" then num = 0 end
	if total == nil or issecretvalue(total) or type(total) ~= "number" then total = num end

	local me = ns.PlayerFullName()
	local myBase = ns.BaseName(me)
	local myGuild = IsInGuild() and GetGuildInfo("player") or nil
	if myGuild ~= nil and issecretvalue(myGuild) then myGuild = nil end

	local inZone, otherZone, guildMates, seen = {}, {}, {}, {}
	local levels, classCounts = {}, {}

	for i = 1, (active and math.min(num, WHO_MAX_RESULTS) or 0) do
		local info = C_FriendList.GetWhoInfo(i)
		if type(info) == "table" and not issecretvalue(info) then
			local lv = info.level
			if lv ~= nil and not issecretvalue(lv) and type(lv) == "number" then
				levels[#levels + 1] = lv
			end
			local cls = info.filename
			if cls ~= nil and not issecretvalue(cls) and type(cls) == "string" then
				classCounts[cls] = (classCounts[cls] or 0) + 1
			end
			local fn = info.fullName
			if fn ~= nil and not issecretvalue(fn) and type(fn) == "string" and fn ~= "" and not seen[fn] then
				seen[fn] = true
				local base = ns.BaseName(fn)
				if fn ~= me and base ~= myBase and not ns.IsHostAvoided(fn) then
					local area = info.area
					local sameArea = search.zoneName and area ~= nil and not issecretvalue(area) and area == search.zoneName
					local theirGuild = info.fullGuildName
					local isMate = myGuild and theirGuild ~= nil and not issecretvalue(theirGuild)
						and type(theirGuild) == "string" and (theirGuild == myGuild or theirGuild:sub(1, #myGuild + 1) == myGuild .. "-")
					if isMate then
						guildMates[#guildMates + 1] = fn
					elseif sameArea then
						inZone[#inZone + 1] = fn
					else
						otherZone[#otherZone + 1] = fn
					end
				end
			end
		end
	end

	RestoreWhoUi(q)
	if not active then return end

	for i = 1, #otherZone do inZone[#inZone + 1] = otherZone[i] end
	local rawCount = #inZone
	local fresh = FilterUnasked(inZone)
	local skippedBefore = rawCount - #fresh

	local guildFresh = (ns.db.guildLast ~= false) and FilterUnasked(guildMates) or {}
	if #fresh == 0 and #guildFresh > 0 then
		fresh = guildFresh
		guildFresh = {}
		search.guildAsked = {}
		for i = 1, #fresh do
			search.guildAsked[ns.BaseName(fresh[i]) or fresh[i]] = true
		end
	end

	fresh = SortByHostBook(fresh)
	search.full = (num >= WHO_LIST_CAP)
	search.skippedBefore = skippedBefore
	search.names = fresh
	search.total = total
	search.guildLater = (#guildFresh > 0) and SortByHostBook(guildFresh) or nil
	search.queue = {}
	for i = 1, #fresh do search.queue[i] = fresh[i] end

	local lb = state.whoLastBand
	local zr = lb and state.whoZoneBands[lb.map]
	if type(zr) == "table" then
		local now = GetTime()
		if not lb.lo then
			zr.at = now
			zr.queue = (num >= WHO_LIST_CAP) and BuildBandsFromLevels(levels) or {}
		elseif num >= WHO_LIST_CAP then
			local split
			if lb.hi > lb.lo then
				local mid = math.floor((lb.lo + lb.hi) / 2)
				split = { { lb.lo, mid }, { mid + 1, lb.hi } }
			elseif not lb.cls then
				split = BuildClassSlices(lb.lo, lb.hi, classCounts)
			end
			if split then
				for idx = 1, #zr.queue do
					if zr.queue[idx] == lb.ref then table.remove(zr.queue, idx); break end
				end
				for idx = #split, 1, -1 do
					table.insert(zr.queue, 1, split[idx])
				end
			end
		elseif #search.queue > 0 then
			search.bandRef = { zoneRec = zr, key = BandKey(lb.ref) }
		else
			zr.seen[BandKey(lb.ref)] = now
		end
	end

	if #fresh == 0 then
		state.whoPending = nil
		local msg
		if skippedBefore > 0 then
			msg = ns.HasMoreWhoBands(search)
				and "Everyone in this slice was asked recently. Click Swap Layer for more."
				or "Everyone here was asked within 15 min. Try Guild or another zone."
		elseif #guildMates > 0 then
			msg = "Only guildmates found here. Click Ask Guild to reach them."
		else
			msg = "No players found in this zone. Try Guild or a busier zone."
		end
		if ns.OnWhoAskFailed then
			ns.OnWhoAskFailed(search, msg)
		end
		ns.NotifyUI()
		return
	end

	SendWhoBurst(search)
end

---------------------------------------------------------------------------
-- Offline Whisper Filter & Lifecycle
---------------------------------------------------------------------------
local function MatchNotFoundPlayer(text)
	local g = ERR_CHAT_PLAYER_NOT_FOUND_S
	if text == nil or issecretvalue(text) or type(text) ~= "string" then return nil end
	if g == nil or issecretvalue(g) or type(g) ~= "string" then return nil end
	local pat = "^" .. g:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
	local who = text:match(pat)
	if not who then return nil end
	local now = GetTime()
	for target, at in pairs(state.sentTo) do
		if (now - at) <= 15 and (target == who or ns.BaseName(target) == who) then
			return target
		end
	end
	return nil
end

local function FilterOfflineWhoWhisper(_, _, text)
	local target = MatchNotFoundPlayer(text)
	if target then
		local e = ns.GetHostBookEntry(target)
		if e then e.gone = time() end
		return true
	end
	return false
end

function ns.InitWhoSearch()
	ns.events:RegisterEvent("WHO_LIST_UPDATE")
	if ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter then
		ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", FilterOfflineWhoWhisper)
	end
end

function ns.OnWhoSearchLogin()
	PruneHostBook()
end

function ns.OnWhoSearchLogout()
	RestoreWhoUi(nil)
end
