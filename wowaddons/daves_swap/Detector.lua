-- daves_swap / Detector.lua
-- Forever-only shard & layer detector, zone/coordinate queries, and eviction timer.
-- Strictly side-effect-free query getters; zero nameplate CVar manipulation.

local _, ns = ...

local VOTE_WINDOW = 5
local LAYER_TTL = 3600
local STALE_TTL = 10
local SHARD_QUIET = 3
local BORDER_QUIET = 12
local RELOAD_LAYER_TTL = 120
local ZONE_MAP_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

local NEAR_UNITS = { "softinteract", "softfriend", "softenemy", "npc", "focus" }

local state = {
	current = nil,
	currentSince = 0,
	singleSighting = false,
	lastRaw = nil,
	layerCount = 0,
	layers = {},
	votes = {},
	votedGuids = {},
	staleGuids = nil,
	staleUntil = 0,
	shardSeen = nil,
	borderGuids = nil,
	borderAt = -1000,
	lastShardAt = -1000,
	evictAt = nil,
	evictAnnouncedAt = -1000,
	loginAt = 0,
	reloadCandidate = nil,
}

---------------------------------------------------------------------------
-- Pure Layer Key & Comparison Helpers
---------------------------------------------------------------------------
function ns.LayerKey(id)
	if type(id) ~= "string" then return id end
	return id:match("^(%d+)%-") or id
end

function ns.SameLayer(a, b)
	if a == nil or b == nil then return false end
	return a == b or ns.LayerKey(a) == ns.LayerKey(b)
end

local function LetterFor(n)
	if n <= 26 then
		return string.char(64 + n)
	end
	return tostring(n)
end

local function CanonicalId(id)
	if id == nil or state.layers[id] then return id end
	local zone = ns.GetZoneName()
	local key = ns.LayerKey(id)
	for other, info in pairs(state.layers) do
		if info.zone == zone and ns.LayerKey(other) == key then
			return other
		end
	end
	return id
end

---------------------------------------------------------------------------
-- Pure Zone, Instance & Coordinate Queries (Forever-native, secret-safe)
---------------------------------------------------------------------------
function ns.GetInstanceName()
	local inInst = IsInInstance()
	if not inInst then return nil end
	local name = GetInstanceInfo()
	if name == nil or issecretvalue(name) or type(name) ~= "string" or name == "" then
		return "Instance"
	end
	return name
end

function ns.GetZoneMapID(unit)
	local targetUnit = unit or "player"
	local id = C_Map.GetBestMapForUnit(targetUnit)
	if id == nil or issecretvalue(id) or type(id) ~= "number" or id <= 0 then
		return nil
	end
	local cur = id
	for _ = 1, 6 do
		local info = C_Map.GetMapInfo(cur)
		if type(info) ~= "table" or info.mapType == nil or issecretvalue(info.mapType) then
			break
		end
		if info.mapType == ZONE_MAP_TYPE then
			return cur
		end
		local parent = info.parentMapID
		if info.mapType < ZONE_MAP_TYPE or parent == nil or issecretvalue(parent) or type(parent) ~= "number" or parent <= 0 then
			break
		end
		cur = parent
	end
	return id
end

function ns.GetMapName(mapID)
	if type(mapID) ~= "number" or mapID <= 0 then return nil end
	local info = C_Map.GetMapInfo(mapID)
	if type(info) ~= "table" then return nil end
	local name = info.name
	if name == nil or issecretvalue(name) or type(name) ~= "string" or name == "" then
		return nil
	end
	return name
end

function ns.GetZoneName()
	local mapID = ns.GetZoneMapID("player")
	local name = mapID and ns.GetMapName(mapID)
	if name then return name end
	local raw = GetRealZoneText()
	if raw == nil or issecretvalue(raw) or type(raw) ~= "string" then
		return nil
	end
	return raw
end

function ns.GetMapWorldSize(mapID)
	local id = tonumber(mapID)
	if not id or id <= 0 then return nil end
	local w, h = C_Map.GetMapWorldSize(id)
	if w == nil or h == nil or issecretvalue(w) or issecretvalue(h) then return nil end
	if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
	return w, h
end

function ns.GetPlayerMapFraction(mapID)
	local id = mapID or ns.GetZoneMapID("player")
	if not id then return nil, nil end
	local pos = C_Map.GetPlayerMapPosition(id, "player")
	if pos == nil or issecretvalue(pos) or type(pos) ~= "table" then return nil, nil end
	local px, py = pos.x, pos.y
	if type(pos.GetXY) == "function" then
		px, py = pos:GetXY()
	end
	if px == nil or py == nil or issecretvalue(px) or issecretvalue(py) then return nil, nil end
	if type(px) ~= "number" or type(py) ~= "number" then return nil, nil end
	if px < 0 or px > 1 or py < 0 or py > 1 then return nil, nil end
	return px, py
end

-- Returns { mapID = number, x = yards, y = yards, fx = 0..1, fy = 0..1 } or nil.
function ns.GetPlayerCoords()
	local mapID = ns.GetZoneMapID("player")
	if not mapID then return nil end
	local fx, fy = ns.GetPlayerMapFraction(mapID)
	if not fx or not fy then return nil end
	local w, h = ns.GetMapWorldSize(mapID)
	if not w or not h then return nil end
	return {
		mapID = mapID,
		x = fx * w,
		y = fy * h,
		fx = fx,
		fy = fy,
	}
end

---------------------------------------------------------------------------
-- Pure Layer & Eviction Getters
---------------------------------------------------------------------------
function ns.GetCurrentLayer()
	return state.current
end

function ns.GetCurrentLayerRaw()
	return state.lastRaw
end

function ns.GetLayerLabel(id)
	if not id then return "Unknown layer" end
	local info = state.layers[id] or state.layers[CanonicalId(id)]
	if not info then return "Layer " .. ns.LayerKey(id) end
	if ns.IsPrivateShardBuild() and state.current and ns.SameLayer(id, state.current) then
		return "Current layer"
	end
	return "Layer " .. info.letter
end

function ns.GetLayerDisplayTitle()
	local inst = ns.GetInstanceName()
	if inst then return inst end
	if state.current then
		if ns.IsPrivateShardBuild() then
			return "Shard " .. ns.LayerKey(state.current)
		end
		return ns.GetLayerLabel(state.current)
	end
	if ns.IsOnFlightPath and ns.IsOnFlightPath() then
		return "In flight"
	end
	return "Detecting..."
end

function ns.GetEvictionRemaining(now)
	if not state.evictAt then return nil end
	local t = now or GetTime()
	local left = state.evictAt - t
	if left > 0 then return left end
	if t - state.evictAt < 120 then return 0 end
	return nil
end

function ns.GetLastShardTransferAt()
	return state.lastShardAt
end

function ns.GetBorderCrossingAt()
	return state.borderAt
end

function ns.GetSeenLayersInZone()
	if ns.IsPrivateShardBuild() then return {} end
	local zone = ns.GetZoneName() or ""
	local now = time()
	local out = {}
	for id, info in pairs(state.layers) do
		if now - info.last > LAYER_TTL then
			if not ns.SameLayer(id, state.current) then
				state.layers[id] = nil
			end
		elseif info.zone == zone and not ns.SameLayer(id, state.current) then
			out[#out + 1] = info
		end
	end
	table.sort(out, function(a, b) return a.last > b.last end)
	return out
end

---------------------------------------------------------------------------
-- Sighting & Voting Engine
---------------------------------------------------------------------------
local function SnapshotVisibleGuids()
	local guids = {}
	for guid in pairs(state.votedGuids) do
		guids[guid] = true
	end
	for i = 1, 40 do
		local g = UnitGUID("nameplate" .. i)
		if g ~= nil and not issecretvalue(g) and type(g) == "string" then
			guids[g] = true
		end
	end
	for _, u in ipairs({ "target", "mouseover" }) do
		local g = UnitGUID(u)
		if g ~= nil and not issecretvalue(g) and type(g) == "string" then
			guids[g] = true
		end
	end
	return guids
end

local function ForgetVotes()
	state.votes = {}
	state.votedGuids = {}
end

local function SetCurrentLayer(id, source)
	if ns.SameLayer(id, state.current) then return end
	local now = GetTime()
	local prev = state.current
	local entry = state.layers[id]
	if not entry then
		state.layerCount = state.layerCount + 1
		entry = {
			id = id,
			n = state.layerCount,
			letter = LetterFor(state.layerCount),
			first = time(),
		}
		state.layers[id] = entry
	end
	entry.last = time()
	entry.zone = ns.GetZoneName() or ""
	state.current = id
	state.currentSince = now
	state.lastRaw = id

	ns.Log("layer", ("%s (%s) via %s"):format(id, entry.letter, source or "unit"))
	if ns.OnLayerChanged then
		ns.OnLayerChanged(id, prev, now)
	end
	ns.NotifyUI()
end

local function ObserveGuid(unit, explicitGuid)
	local guid = explicitGuid or UnitGUID(unit)
	if guid == nil or issecretvalue(guid) or type(guid) ~= "string" then return end

	local kind, _, server, _, zoneUID = strsplit("-", guid)
	if (kind ~= "Creature" and kind ~= "Vehicle") or not server or not zoneUID then return end

	if not explicitGuid then
		local pc = UnitPlayerControlled(unit)
		if pc ~= nil and not issecretvalue(pc) and pc == true then return end
	end

	local now = GetTime()
	if state.staleGuids and now >= state.staleUntil then
		state.staleGuids = nil
	end
	if state.borderGuids and (now - state.borderAt) >= BORDER_QUIET then
		state.borderGuids = nil
	end
	if state.staleGuids and state.staleGuids[guid] then
		return
	end

	local id = server .. "-" .. zoneUID
	if ns.OnSwapCreatureRead then
		ns.OnSwapCreatureRead(guid, id)
	end

	local sinceShard = now - state.lastShardAt
	local calm = (sinceShard >= STALE_TTL or (sinceShard >= SHARD_QUIET and not (state.shardSeen and state.shardSeen[guid])))
		and (now - state.borderAt >= BORDER_QUIET)
		and not (state.borderGuids and state.borderGuids[guid])
		and not (state.staleGuids and state.staleGuids[guid])

	if state.votedGuids[guid] then
		if state.current == nil and calm then
			state.singleSighting = true
			SetCurrentLayer(CanonicalId(id), unit)
		end
		return
	end

	state.votedGuids[guid] = true
	state.votes[#state.votes + 1] = id
	if #state.votes > VOTE_WINDOW then
		table.remove(state.votes, 1)
	end

	local sameCount, exactCount = 0, 0
	for i = 1, #state.votes do
		local v = state.votes[i]
		if ns.SameLayer(v, id) then sameCount = sameCount + 1 end
		if v == id then exactCount = exactCount + 1 end
	end

	if ns.SameLayer(id, state.current) then
		local curEntry = state.layers[state.current]
		if curEntry then curEntry.last = time() end
		if state.singleSighting and sameCount >= 2 then
			state.singleSighting = false
		end
	elseif not (state.current and ns.IsPrivateShardBuild()) then
		local needed = state.current and (state.singleSighting and 2 or 3) or (calm and 1 or 2)
		if sameCount >= needed then
			state.singleSighting = (sameCount == 1)
			SetCurrentLayer(CanonicalId(id), unit)
		end
	end

	if state.current and ns.SameLayer(id, state.current) and exactCount >= ((state.lastRaw and state.lastRaw ~= id) and 3 or 2) then
		state.lastRaw = id
		if ns.OnSameShardRawConfirmed then
			ns.OnSameShardRawConfirmed(id, now)
		end
	end
end

function ns.ScanNearbyUnits(skipMouseover)
	if IsInInstance() then return end
	if GetTime() - state.borderAt < BORDER_QUIET then return end
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			ObserveGuid(unit)
		end
	end
	if UnitExists("target") then ObserveGuid("target") end
	if not skipMouseover and UnitExists("mouseover") then ObserveGuid("mouseover") end
	for i = 1, #NEAR_UNITS do
		local u = NEAR_UNITS[i]
		if UnitExists(u) then ObserveGuid(u) end
	end
end

function ns.AdoptHostReportedLayer(layerId)
	if type(layerId) ~= "string" or layerId == "" then return end
	state.singleSighting = true
	SetCurrentLayer(CanonicalId(layerId), "host")
end

---------------------------------------------------------------------------
-- Events & Lifecycle
---------------------------------------------------------------------------
function ns.InitDetector()
	local evs = {
		"PLAYER_ENTERING_WORLD",
		"ZONE_CHANGED_NEW_AREA",
		"SHARD_TRANSFER",
		"SHARD_TRANSFER_IMMINENT",
		"NAME_PLATE_UNIT_ADDED",
		"PLAYER_TARGET_CHANGED",
		"UPDATE_MOUSEOVER_UNIT",
		"PLAYER_SOFT_INTERACT_CHANGED",
		"PLAYER_SOFT_FRIEND_CHANGED",
		"PLAYER_SOFT_ENEMY_CHANGED",
		"PLAYER_FOCUS_CHANGED",
		"GOSSIP_SHOW",
		"MERCHANT_SHOW",
		"QUEST_GREETING",
		"QUEST_DETAIL",
		"CHAT_MSG_MONSTER_SAY",
		"CHAT_MSG_MONSTER_YELL",
		"CHAT_MSG_MONSTER_EMOTE",
	}
	for i = 1, #evs do
		ns.events:RegisterEvent(evs[i])
	end
	local cancelEv = "SHARD_TRANSFER_CANCELLED"
	if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(cancelEv) then
		ns.events:RegisterEvent(cancelEv)
	end
end

function ns.OnDetectorLogin()
	state.loginAt = GetTime()
	local now = time()
	local saved = ns.db.layers or {}
	state.layers = {}
	state.layerCount = 0
	for id, info in pairs(saved) do
		if type(info) == "table" and type(info.last) == "number" and type(info.n) == "number" and (now - info.last) <= LAYER_TTL then
			state.layers[id] = info
			if info.n > state.layerCount then
				state.layerCount = info.n
			end
		end
	end
	ns.db.layers = state.layers

	local kept = ns.db.reloadLayer
	ns.db.reloadLayer = nil
	local charKey = ns.GetCharKey()
	if type(kept) == "table" and kept.char == charKey and type(kept.id) == "string"
		and type(kept.at) == "number" and (now - kept.at) <= RELOAD_LAYER_TTL then
		state.reloadCandidate = kept
	end
end

function ns.OnDetectorLogout()
	local charKey = ns.GetCharKey()
	if state.current and charKey then
		ns.db.reloadLayer = {
			char = charKey,
			id = state.current,
			zone = ns.GetZoneName() or "",
			at = time(),
		}
	else
		ns.db.reloadLayer = nil
	end
end

local function TryRestoreReloadLayer()
	local cand = state.reloadCandidate
	if not cand or state.current then return end
	if GetTime() - state.loginAt > 10 then
		state.reloadCandidate = nil
		return
	end
	local zone = ns.GetZoneName()
	if zone and zone ~= "" and zone == cand.zone then
		state.reloadCandidate = nil
		state.singleSighting = true
		SetCurrentLayer(CanonicalId(cand.id), "reload")
	end
end

function ns:NAME_PLATE_UNIT_ADDED(unit)
	if unit == nil or issecretvalue(unit) or type(unit) ~= "string" then return end
	if GetTime() - state.borderAt >= BORDER_QUIET then
		ObserveGuid(unit)
	end
end

function ns:PLAYER_TARGET_CHANGED()
	ObserveGuid("target")
end

function ns:UPDATE_MOUSEOVER_UNIT()
	ObserveGuid("mouseover")
end

local function ObserveNearUnits()
	if GetTime() - state.borderAt < BORDER_QUIET then return end
	for i = 1, #NEAR_UNITS do
		local u = NEAR_UNITS[i]
		if UnitExists(u) then ObserveGuid(u) end
	end
end

ns.PLAYER_SOFT_INTERACT_CHANGED = ObserveNearUnits
ns.PLAYER_SOFT_FRIEND_CHANGED = ObserveNearUnits
ns.PLAYER_SOFT_ENEMY_CHANGED = ObserveNearUnits
ns.PLAYER_FOCUS_CHANGED = ObserveNearUnits
ns.GOSSIP_SHOW = ObserveNearUnits
ns.MERCHANT_SHOW = ObserveNearUnits
ns.QUEST_GREETING = ObserveNearUnits
ns.QUEST_DETAIL = ObserveNearUnits

local function ObserveMonsterChat(_, _, _, _, _, _, _, _, _, _, _, _, guid)
	if guid == nil or issecretvalue(guid) or type(guid) ~= "string" then return end
	if GetTime() - state.borderAt >= BORDER_QUIET then
		ObserveGuid("monster_chat", guid)
	end
end

ns.CHAT_MSG_MONSTER_SAY = ObserveMonsterChat
ns.CHAT_MSG_MONSTER_YELL = ObserveMonsterChat
ns.CHAT_MSG_MONSTER_EMOTE = ObserveMonsterChat

function ns:SHARD_TRANSFER_IMMINENT()
	local left = GetEvictionTimeRemaining()
	if left ~= nil and not issecretvalue(left) and type(left) == "number" and left > 0 then
		state.evictAt = GetTime() + left
		state.evictAnnouncedAt = GetTime()
		ns.Log("evict", ("World refresh in %.0fs"):format(left))
	end
	ns.NotifyUI()
end

function ns:SHARD_TRANSFER_CANCELLED()
	local left = GetEvictionTimeRemaining()
	if left ~= nil and not issecretvalue(left) and type(left) == "number" and left > 0 then
		state.evictAt = GetTime() + left
	else
		state.evictAt = nil
	end
	ns.NotifyUI()
end

function ns:SHARD_TRANSFER()
	local now = GetTime()
	local announced = state.evictAt ~= nil
	state.evictAt = nil
	state.lastShardAt = now
	state.reloadCandidate = nil

	state.shardSeen = SnapshotVisibleGuids()
	if state.current then
		state.staleGuids = SnapshotVisibleGuids()
		state.staleUntil = now + STALE_TTL
	end

	ForgetVotes()
	local prev = state.current
	state.current = nil
	state.lastRaw = nil
	ns.Log("shard", announced and "Shard transfer (world refresh)" or "Shard transfer")

	if ns.OnShardTransfer then
		ns.OnShardTransfer(prev, announced, now)
	end

	C_Timer.After(2, function() ns.ScanNearbyUnits(true) end)
	C_Timer.After(5, function() ns.ScanNearbyUnits(true) end)
	ns.NotifyUI()
end

function ns:ZONE_CHANGED_NEW_AREA()
	local now = GetTime()
	state.borderGuids = SnapshotVisibleGuids()
	if now - state.loginAt >= 8 then
		state.borderAt = now
	end
	ForgetVotes()
	state.current = nil
	state.lastRaw = nil

	if ns.OnZoneChanged then
		ns.OnZoneChanged(now)
	end
	C_Timer.After(2, function() ns.ScanNearbyUnits(true) end)
	ns.NotifyUI()
end

function ns:PLAYER_ENTERING_WORLD(isInitialLogin, isReloadingUi)
	local now = GetTime()
	if isReloadingUi then
		local left = GetEvictionTimeRemaining()
		if left ~= nil and not issecretvalue(left) and type(left) == "number" and left > 0 then
			state.evictAt = now + left
		end
	else
		state.reloadCandidate = nil
	end

	ForgetVotes()
	if state.current == nil then
		TryRestoreReloadLayer()
		C_Timer.After(2, TryRestoreReloadLayer)
	end
	C_Timer.After(2, function() ns.ScanNearbyUnits(true) end)
	C_Timer.After(5, function() ns.ScanNearbyUnits(true) end)

	if ns.OnEnterWorld then
		ns.OnEnterWorld(isInitialLogin == true, isReloadingUi == true)
	end
	ns.NotifyUI()
end
