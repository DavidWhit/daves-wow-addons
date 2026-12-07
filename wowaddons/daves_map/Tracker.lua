-- daves_map / Tracker.lua
-- The quest tracker: which of your log's quests it follows, and a "Ready to Turn In" section under it.
--
-- Track only my zone's quests: the tracker shows the quests in your log for the zone you're in, and the rest are
-- untracked (they stay in the log, and the map's markers are unchanged). A quest is this zone's when the quest log
-- files it under this zone's header, or the game puts its objective on this zone's map (GetQuestUiMapID). Event driven,
-- no polling: entering a zone, the loading screen, accepting a quest. On a flight the zones go by underneath, so it
-- waits for the landing (PLAYER_CONTROL_GAINED) and changes once.
--
-- Ready to Turn In: quests whose objectives are done leave Blizzard's tracker and are listed in a collapsible section
-- of our own just under it, wherever they're turned in; the zone tracking leaves them alone. Why not a module inside
-- Blizzard's tracker (ObjectiveTrackerManager:SetModuleContainer)? Adding to it from addon code would taint the whole
-- tracker, and its quest item buttons are secure: they'd be blocked in combat. So our section is a plain frame on
-- UIParent that only reads where the tracker's contents end and sits below them (Place, below).

local _, ns = ...

local events = CreateFrame("Frame")   -- our own: Layer.lua already answers QUEST_TURNED_IN on ns.events
events:SetScript("OnEvent", function(self, event, ...) if self[event] then self[event](self, ...) end end)

---------------------------------------------------------------------------
-- The quest log
---------------------------------------------------------------------------
local function ZoneOf(mapID)   -- the zone-level map holding mapID (a city or a cave is inside one)
	local guard = 0
	while mapID and mapID ~= 0 and guard < 12 do
		local info = C_Map.GetMapInfo(mapID)
		if not info then return nil end
		if info.mapType == Enum.UIMapType.Zone then return mapID end
		if info.mapType < Enum.UIMapType.Zone then return nil end   -- continent or wider
		mapID = info.parentMapID
		guard = guard + 1
	end
end

local function NormZoneName(s)
	if type(s) ~= "string" or issecretvalue(s) then return nil end
	local n = s:lower():match("^%s*(.-)%s*$")
	if not n or n == "" then return nil end
	return (n:gsub("^the%s+", ""))
end

local function AddZoneName(names, normNames, s)
	if type(s) ~= "string" or issecretvalue(s) or s == "" then return end
	names[s] = true
	local n = NormZoneName(s)
	if n then normNames[n] = true end
end

local function HeaderMatchesZone(header, names, normNames)
	if type(header) ~= "string" or issecretvalue(header) or header == "" then return false end
	if names and names[header] then return true end
	if normNames then
		local n = NormZoneName(header)
		if n and normNames[n] then return true end
	end
	return false
end

-- the names and map IDs this zone goes by: the game's zone text, your map, its zone ancestors, map group and micro-maps
local function ZoneNames()
	local names, maps, normNames = {}, {}, {}
	for _, fn in ipairs({ GetRealZoneText, GetZoneText, GetSubZoneText }) do
		local z = fn and fn()
		AddZoneName(names, normNames, z)
	end
	local best = C_Map.GetBestMapForUnit("player")
	if type(best) == "number" and not issecretvalue(best) and best ~= 0 then
		local zoneSeeds = {}
		local function AddMap(id)
			if type(id) ~= "number" or issecretvalue(id) or id == 0 or maps[id] then return end
			local info = C_Map.GetMapInfo(id)
			if info and info.mapType and info.mapType >= Enum.UIMapType.Zone then
				maps[id] = true
				AddZoneName(names, normNames, info.name)
				if info.mapType == Enum.UIMapType.Zone then
					zoneSeeds[#zoneSeeds + 1] = id
				end
			end
		end
		-- Walk up through any micro-map or nested Zone-in-Zone ancestors (stopping strictly below Continent).
		local cur, guard = best, 0
		while type(cur) == "number" and not issecretvalue(cur) and cur ~= 0 and guard < 12 do
			local info = C_Map.GetMapInfo(cur)
			if not info or not info.mapType or info.mapType < Enum.UIMapType.Zone then break end
			AddMap(cur)
			cur = info.parentMapID
			guard = guard + 1
		end
		if C_Map.GetMapGroupID and C_Map.GetMapGroupMembersInfo then
			local seenGroup = {}
			local groupRoots = { best }
			local zBest = ZoneOf(best)
			if zBest and zBest ~= best then groupRoots[#groupRoots + 1] = zBest end
			for _, rootID in ipairs(groupRoots) do
				local gid = C_Map.GetMapGroupID(rootID)
				if type(gid) == "number" and not issecretvalue(gid) and not seenGroup[gid] then
					seenGroup[gid] = true
					local ok, members = pcall(C_Map.GetMapGroupMembersInfo, gid)
					if ok and type(members) == "table" then
						for _, m in ipairs(members) do
							if m and m.mapID then AddMap(m.mapID) end
						end
					end
				end
			end
		end
		if C_Map.GetMapChildrenInfo and Enum and Enum.UIMapType and Enum.UIMapType.Micro then
			for _, zID in ipairs(zoneSeeds) do
				local ok, children = pcall(C_Map.GetMapChildrenInfo, zID, Enum.UIMapType.Micro, true)
				if ok and type(children) == "table" then
					for _, child in ipairs(children) do
						if child and child.mapID then AddMap(child.mapID) end
					end
				end
			end
		end
	end
	return names, maps, normNames
end

local function MapInZone(m, maps)
	if type(m) ~= "number" or issecretvalue(m) or m == 0 then return false end
	if maps[m] then return true end
	local cur, guard = m, 0
	while type(cur) == "number" and not issecretvalue(cur) and cur ~= 0 and guard < 12 do
		local info = C_Map.GetMapInfo(cur)
		if not info or not info.mapType or info.mapType < Enum.UIMapType.Zone then return false end
		if maps[cur] then return true end
		cur = info.parentMapID
		guard = guard + 1
	end
	return false
end

local function IsZoneLevelMap(m)
	if type(m) ~= "number" or issecretvalue(m) or m == 0 then return false end
	local info = C_Map.GetMapInfo(m)
	return (info and info.mapType and info.mapType >= Enum.UIMapType.Zone) == true
end

local function BuildBlizzQuestsOnMap(maps)
	local onMap = {}
	if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then return onMap end
	for mapID in pairs(maps) do
		local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
		if ok and type(list) == "table" then
			for _, info in ipairs(list) do
				if type(info) == "table" then
					local q = info.questID
					if type(q) == "number" and not issecretvalue(q) and q ~= 0
						and not (not issecretvalue(info.isQuestStart) and info.isQuestStart == true)
						and not (not issecretvalue(info.isMapIndicatorQuest) and info.isMapIndicatorQuest == true) then
						local m = info.mapID
						if type(m) ~= "number" or issecretvalue(m) or m == 0 or MapInZone(m, maps) then
							onMap[q] = true
						end
					end
				end
			end
		end
	end
	return onMap
end

local function QuestInZone(q, maps, header, names, normNames, inInstance, blizzOnMap, readyNow)
	-- Strictly Blizzard live Quest Log & World Map data (zero QuestieDB dependencies):
	-- 1. Primary quest map from Blizzard's Quest Log (ignoreWaypoints = true excludes cross-zone travel waypoints).
	local qMap = ns.QuestUiMapID and ns.QuestUiMapID(q, true) or 0
	if MapInZone(qMap, maps) then return true, "blizzMap" end

	-- 2. Live per-map POIs from Blizzard's World Map (catches multi-zone quests whose primary map is
	--    another zone while they also have an active objective POI in the player's current zone).
	if blizzOnMap and blizzOnMap[q] then return true, "blizzObj" end

	-- 2b. Additional Blizzard map highlights (e.g. quests highlighting a map different from GetQuestUiMapID).
	if C_QuestLog and C_QuestLog.GetQuestAdditionalHighlights then
		local ok, hlMap = pcall(C_QuestLog.GetQuestAdditionalHighlights, q)
		if ok and MapInZone(hlMap, maps) then return true, "blizzHighlight" end
	end

	-- 3. Inside a dungeon/raid, match quests filed under the instance's header in the Quest Log.
	if inInstance and HeaderMatchesZone(header, names, normNames) then
		return true, "dungeonHeader"
	end

	-- 4. Trust the player's live Quest Log zone header for in-progress quests (normalized case-insensitively
	--    and stripping optional leading "the ", e.g. "The Hinterlands" <-> "Hinterlands").
	if not readyNow and HeaderMatchesZone(header, names, normNames) then
		return true, "header"
	end

	-- 5. Ready-to-turn-in quests defer to Blizzard's turn-in zone when known; otherwise fall back to header.
	if IsZoneLevelMap(qMap) then
		return false, "blizzOther"
	end
	if HeaderMatchesZone(header, names, normNames) then
		return true, "header"
	end
	return false, "none"
end

local function IsReady(q)
	return ns.QuestReady(q)
end

-- Each ready or dungeon quest is moved out of Blizzard's tracker once, when it's first seen ready / in log.
-- Tracking it again yourself sticks (it was untracked again on every quest log update, which fought you).
local movedOut = {}
local movedOutDung = {}
local lastHeaderOf = {}

local function QuestHeader(q)
	if issecretvalue(q) or type(q) ~= "number" or q == 0 then return nil end
	local cached = lastHeaderOf[q]
	if cached then return cached end
	local hdr = ns.QuestHeader and ns.QuestHeader(q) or nil
	if hdr then
		lastHeaderOf[q] = hdr
		return hdr
	end
	return nil
end

local function IsDungeon(q)
	return ns.DungeonInfoForQuestID ~= nil and ns.DungeonInfoForQuestID(q, QuestHeader(q)) == true
end

-- the quests in your log (plus any watched quests under collapsed/hidden Quest Log headers):
-- all of them, the set that is this zone's, the ones ready to turn in, the in-progress dungeon quests
-- (plus dungeon name/entrance pin metadata), zone names/maps, and match reasons
local function LogQuests(needZone)
	local names, maps, normNames, blizzOnMap, inInstance = {}, {}, {}, nil, false
	if needZone then
		names, maps, normNames = ZoneNames()
		blizzOnMap = BuildBlizzQuestsOnMap(maps)
		local curDung = ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() or nil
		inInstance = curDung ~= nil
		if curDung then
			AddZoneName(names, normNames, curDung.instName)
			if curDung.dungeon then
				AddZoneName(names, normNames, curDung.dungeon.name)
			end
		end
	end
	local all, here, ready, dung, dungMeta, reasons = {}, {}, {}, {}, {}, {}
	local seen, headerOf = {}, {}
	local qt = ns.db and ns.db.questTitles
	local header
	local collapsedCount = 0
	local function ClassifyQuest(q, qHeader)
		local readyNow = IsReady(q)
		if needZone then
			local inZ, why = QuestInZone(q, maps, qHeader, names, normNames, inInstance, blizzOnMap, readyNow)
			if inZ then here[q] = true end
			reasons[q] = why
		end
		if readyNow then
			ready[#ready + 1] = q
			movedOutDung[q] = nil
		else
			movedOut[q] = nil
			local isDung, dName, dPin
			if ns.DungeonInfoForQuestID then
				isDung, dName, dPin = ns.DungeonInfoForQuestID(q, qHeader)
			end
			if isDung then
				dung[#dung + 1] = q
				dungMeta[q] = { name = dName or "Dungeon", pin = dPin }
			else
				movedOutDung[q] = nil
			end
		end
	end
	for idx = 1, ns.NumQuestLogEntries() do
		local info = ns.QuestInfo(idx)
		if info then
			if info.isHeader then
				if not issecretvalue(info.isCollapsed) and info.isCollapsed == true then
					collapsedCount = collapsedCount + 1
				end
				header = (type(info.title) == "string" and not issecretvalue(info.title) and info.title ~= "") and info.title or nil
			elseif type(info.questID) == "number" and not issecretvalue(info.questID) and info.questID ~= 0 then
				local q = info.questID
				if header then
					headerOf[q] = header
					lastHeaderOf[q] = header
				end
				if not info.isHidden then
					seen[q] = true
					if qt and type(info.title) == "string" and not issecretvalue(info.title) and info.title ~= "" then
						qt[q] = info.title
					end
					all[#all + 1] = q
					ClassifyQuest(q, header)
				end
			end
		end
	end
	-- Also include any watched quest omitted from GetInfo (e.g. under a collapsed or hidden Quest Log header)
	-- so out-of-zone watched quests can never stay stuck in Blizzard's Objective Tracker.
	local numWatches = (C_QuestLog.GetNumQuestWatches and C_QuestLog.GetNumQuestWatches()) or 0
	if type(numWatches) == "number" and not issecretvalue(numWatches) then
		for w = 1, numWatches do
			local q = C_QuestLog.GetQuestIDForQuestWatchIndex and C_QuestLog.GetQuestIDForQuestWatchIndex(w)
			if type(q) == "number" and not issecretvalue(q) and q ~= 0 and not seen[q] then
				local isTask = C_QuestLog.IsQuestTask and C_QuestLog.IsQuestTask(q) == true
				local isBounty = C_QuestLog.IsQuestBounty and C_QuestLog.IsQuestBounty(q) == true
				if not isTask and not isBounty and ns.QuestInLog(q) then
					seen[q] = true
					local qHdr = headerOf[q] or QuestHeader(q)
					if qHdr then headerOf[q] = qHdr end
					all[#all + 1] = q
					ClassifyQuest(q, qHdr)
				end
			end
		end
	end
	return all, here, ready, dung, dungMeta, names, maps, reasons, headerOf, collapsedCount
end

---------------------------------------------------------------------------
-- Which quests Blizzard's tracker follows
---------------------------------------------------------------------------
local function Watched(q) return ns.QuestWatched(q) end
local function PinnedMap()
	if type(ns.pinned) == "table" then return ns.pinned end
	daves_mapCharDB = type(daves_mapCharDB) == "table" and daves_mapCharDB or {}
	if type(daves_mapCharDB.pinned) ~= "table" then daves_mapCharDB.pinned = {} end
	ns.pinned = daves_mapCharDB.pinned
	return ns.pinned
end

local syncState = {
	lastZoneKey = nil,
	lastAreaKey = nil,
	lastSubZone = nil,
	wasOnTaxi = false,
	manualUnwatched = {},  -- [questID] = true: user manually untracked this quest in the current zone
	lastSyncedSet = {},    -- [questID] = true: quests seen during the last completed zone sync
	lastSyncedHeader = {}, -- [questID] = header or false: Quest Log header at the last completed zone sync
	lastReadySet = {},     -- [questID] = true: quests that were ready on the previous log scan
	hasSyncedZone = false,
	lastZoneSyncAt = 0,
	addRetries = 0,
	seq = 0,
}

local Queue   -- forward declaration for Pass 2 transient-add retry

local ourAdd = {}     -- [questID] = token: tracked by the zone tracking, not by you (QUEST_WATCH_LIST_CHANGED)
local ourRemove = {}  -- [questID] = token: untracked by the zone/section tracking, not manually by you
local accepted = {}   -- [questID] = token: just accepted, tracked by the game's own autoQuestWatch, not by you
local keepFocus = {}  -- [questID] = token: temporarily keep super-track across our own Unwatch()
local function MarkTempFlag(tbl, q, ttl)
	local tok = syncState.seq + 1
	syncState.seq = tok
	tbl[q] = tok
	C_Timer.After(ttl or 2, function()
		if tbl[q] == tok then tbl[q] = nil end
	end)
end
-- untracks a quest, keeping its focus: Blizzard lets go of a focused quest when it's untracked (its
-- QUEST_WATCH_LIST_CHANGED handler, Blizzard_QuestSuperTracking), and a focused quest moving to Ready to Turn In needs
-- its focus most. Focused again after that event (QUEST_WATCH_LIST_CHANGED, below), unless you've focused another by then
function ns.KeepingFocus(q) return keepFocus[q] ~= nil end   -- (Focus.lua: the focus at 0 for a moment, not let go)
local function Unwatch(q)
	if ns.SuperTrackedQuest() == q then
		MarkTempFlag(keepFocus, q, 2)
	end
	MarkTempFlag(ourRemove, q, 2)
	ns.RemoveQuestWatch(q)
end

local function MoveReadyOut(ready)
	if not ObjectiveTrackerFrame then return false end
	local pinned = PinnedMap()
	local moved = false
	for _, q in ipairs(ready) do
		if not movedOut[q] then
			if Watched(q) then
				movedOut[q] = true
				pinned[q] = nil
				Unwatch(q)
				moved = true
			elseif not accepted[q] then
				movedOut[q] = true
			end
		end
	end
	return moved
end

local function MoveDungeonOut(dung)
	if not ObjectiveTrackerFrame then return false end
	local pinned = PinnedMap()
	local moved = false
	for _, q in ipairs(dung) do
		if not movedOutDung[q] then
			if Watched(q) then
				movedOutDung[q] = true
				pinned[q] = nil
				Unwatch(q)
				moved = true
			elseif not accepted[q] then
				movedOutDung[q] = true
			end
		end
	end
	return moved
end

local function TrackZoneQuests(resetManual)
	if ns.MigratePinnedIfReady then ns.MigratePinnedIfReady() end
	if resetManual then
		wipe(syncState.manualUnwatched)
		syncState.addRetries = 0
	end
	local db = ns.db
	local pinned = PinnedMap()
	local onTaxi = UnitOnTaxi and UnitOnTaxi("player") == true
	local needZone = db.trackMyZone == true and not onTaxi
	local all, here, ready, dung, dungMeta, names, _, _, headerOf = LogQuests(needZone)
	local inLog, isReady, isDung = {}, {}, {}
	for _, q in ipairs(all) do inLog[q] = true end
	for _, q in ipairs(ready) do isReady[q] = true end
	for _, q in ipairs(dung) do isDung[q] = true end
	wipe(syncState.lastReadySet)
	for q in pairs(isReady) do syncState.lastReadySet[q] = true end
	-- Prune stale per-character pins only once the Quest Log is hydrated (and never drop a quest still in log under a collapsed header).
	if #all > 0 then
		for q in pairs(pinned) do
			if (not inLog[q] and not ns.QuestInLog(q)) or isReady[q] or isDung[q] then
				pinned[q] = nil
			end
		end
	end
	-- ready and dungeon quests live in their own collapsible sections: out of Blizzard's tracker, whatever the zone
	MoveReadyOut(ready)
	MoveDungeonOut(dung)
	if not needZone then return ready, dung, dungMeta end   -- on a flight the landing comes back here
	if not next(names) then return ready, dung, dungMeta end                               -- a loading screen: leave the tracker alone
	-- Pass 1: remove out-of-zone quests first so watch slots are freed before adding current-zone quests.
	for _, q in ipairs(all) do
		if not isReady[q] and not isDung[q] and not here[q] then
			if Watched(q) then
				if not pinned[q] then
					MarkTempFlag(ourRemove, q, 2)
					ns.RemoveQuestWatch(q)
				end
			elseif pinned[q] then
				-- Unwatched out-of-zone pin is stale; clear it so sidebar/tracker stay aligned.
				pinned[q] = nil
			end
		end
	end
	-- Pass 2: add current-zone quests not manually untracked by the user in this zone.
	-- Never skip a current-zone quest just because pinned[q] is set (a stale or pre-existing pin must not block tracking).
	local maxWatches = (Constants and Constants.QuestWatchConsts and Constants.QuestWatchConsts.MAX_QUEST_WATCHES) or 25
	local hadAddFail = false
	for _, q in ipairs(all) do
		if not isReady[q] and not isDung[q] and here[q] and not Watched(q) and not syncState.manualUnwatched[q] then
			MarkTempFlag(ourAdd, q, 2)
			local ok = ns.AddQuestWatch(q)
			if not ok and not Watched(q) then
				ourAdd[q] = nil
				local curW = C_QuestLog.GetNumQuestWatches and C_QuestLog.GetNumQuestWatches() or 0
				if type(curW) == "number" and not issecretvalue(curW) and curW < maxWatches then
					hadAddFail = true
				end
			end
		end
	end
	wipe(syncState.lastSyncedSet)
	wipe(syncState.lastSyncedHeader)
	for _, q in ipairs(all) do
		syncState.lastSyncedSet[q] = true
		syncState.lastSyncedHeader[q] = headerOf[q] or false
	end
	if #all > 0 then syncState.hasSyncedZone = true end
	syncState.lastZoneSyncAt = GetTime()
	if hadAddFail and syncState.addRetries < 3 and Queue then
		syncState.addRetries = syncState.addRetries + 1
		Queue(true, 1.0)
	elseif not hadAddFail then
		syncState.addRetries = 0
	end
	return ready, dung, dungMeta
end
ns.TrackZoneQuests = function(resetManual)
	local ready, dung, dungMeta = TrackZoneQuests(resetManual)
	ns.UpdateReady(ready, dung, dungMeta)
end

---------------------------------------------------------------------------
-- Pins: a pinned quest stays tracked when you change zone. A small pin sits beside each quest in Blizzard's tracker
-- while "Track only my zone's quests" is on; click it to pin or unpin. The pins are our own buttons on UIParent,
-- anchored beside the tracker's quest blocks (read from QuestObjectiveTracker.usedBlocks, never changed). A pin goes
-- when its quest leaves the log or you untrack it yourself.
---------------------------------------------------------------------------
local function FontObject(name, fallback)
	local f = _G[name]
	if type(f) == "table" and f.GetObjectType and f:GetObjectType() == "Font" then return f end
	return fallback
end

local PIN_ATLAS = (C_Texture.GetAtlasInfo("friendslist-recentallies-pin-yellow") and "friendslist-recentallies-pin-yellow")
	or (C_Texture.GetAtlasInfo("friends-icon-pinned") and "friends-icon-pinned") or nil
local pinButtons = {}   -- pool, one per quest shown in the tracker
local groupBadges = {}  -- pool of taint-free group quest-count pills beside tracker blocks
local UpdatePins        -- forward declaration: PinButton unpinning hides removed pins immediately
local CheckZoneAndTaxi  -- forward declaration: watcher checks taxi landing and silent zone-map changes

-- Pinned down: upright, in full colour. Not pinned: tipped over and grey, brighter under the mouse.
local function PaintPin(b)
	local on = PinnedMap()[b.questID]
	b.icon:SetDesaturated(not on)
	b.icon:SetRotation(on and 0 or math.rad(-40))
	b.icon:SetAlpha(on and 1 or (b:IsMouseOver() and 1 or .6))
end

local function PinButton(n)
	local b = pinButtons[n]
	if b then return b end
	b = CreateFrame("Button", nil, UIParent)
	b:SetSize(16, 16)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	if PIN_ATLAS then b.icon:SetAtlas(PIN_ATLAS) else b.icon:SetTexture("Interface\\Buttons\\UI-CheckBox-Check") end
	b:SetScript("OnClick", function(self)
		local q = self.questID
		if not q then return end
		local pinned = PinnedMap()
		if IsReady(q) or IsDungeon(q) then
			pinned[q] = nil
			UpdatePins(false)
			return
		end
		local nowPinned = not pinned[q]
		pinned[q] = nowPinned or nil
		if ns.Sound then
			ns.Sound(nowPinned and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF", true)
		end
		if not nowPinned then
			syncState.manualUnwatched[q] = nil
			if UnitOnTaxi and UnitOnTaxi("player") then
				local _, here, _, _, _, names = LogQuests(true)
				if ns.db.trackMyZone and next(names) and not here[q] and Watched(q) then
					MarkTempFlag(ourRemove, q, 2)
					ns.RemoveQuestWatch(q)
				end
			else
				ns.TrackZoneQuests()
			end
		end
		if Watched(q) then
			PaintPin(self)
		else
			UpdatePins(false)
		end
		if ns.RefreshQuestDetails then ns.RefreshQuestDetails(false) end
		if ns.UpdateFocus then ns.UpdateFocus(false) end
		if ns.Refresh then
			ns.Refresh()
		elseif ns.db and ns.db.panelTab == "tracker" and ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
	end)
	b:SetScript("OnEnter", function(self) PaintPin(self) end)
	b:SetScript("OnLeave", function(self) PaintPin(self) end)
	pinButtons[n] = b
	return b
end

local function GroupBadge(n)
	local gb = groupBadges[n]
	if gb then return gb end
	if not ns.CreateGroupCountPill then return nil end
	gb = ns.CreateGroupCountPill(UIParent, 17, 8, "GameFontHighlightSmall", "AUTO", false)
	groupBadges[n] = gb
	return gb
end

local function SyncBadgeTooltip(badge, refresh)
	if not (badge and GameTooltip:IsShown() and GameTooltip:GetOwner() == badge) then return end
	local over = badge:IsShown() and badge:IsMouseOver()
	if not issecretvalue(over) and over then
		if refresh and badge.questID and ns.ShowGroupQuestTooltip then
			ns.ShowGroupQuestTooltip(badge, badge.questID, badge.anchorSide)
		end
	else
		if badge.hl then badge.hl:Hide() end
		GameTooltip:Hide()
	end
end

local PIN_MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }
local UpdateQuestClicks   -- the tracker's quest clicks (below, with the events); the pins' watcher runs it

-- Blizzard's pooled tracker blocks, POI buttons, headers and objective lines do not reset their alpha on acquire
-- (GetBlock / SetHeader / GetPOIButton / GetLine), so if an AddAnim (setToFinalAlpha="true", fromAlpha="0") is
-- stopped early when a newly-watched quest is untracked, or a TurnInAnim finishes after a pooled block is reused,
-- the reused block or its children stay at alpha 0 while occupying vertical space in the tracker. Pure C++ widget
-- SetAlpha/SetScale calls restore visibility without writing any Lua fields on Blizzard's frames (no taint).
local function RestoreBlockAlpha(block)
	if (block.AddAnim and block.AddAnim:IsPlaying())
		or (block.TurnInAnim and block.TurnInAnim:IsPlaying())
		or (block.RemoveAnim and block.RemoveAnim:IsPlaying()) then
		return
	end
	if block:GetAlpha() < 1 then block:SetAlpha(1) end
	if block.HeaderText and block.HeaderText:GetAlpha() < 1 then block.HeaderText:SetAlpha(1) end
	if block.HeaderGlow and block.HeaderGlow:GetAlpha() > 0 then block.HeaderGlow:SetAlpha(0) end
	local poi = block.poiButton
	if poi and not (poi.AddAnim and poi.AddAnim:IsPlaying()) then
		if poi:GetAlpha() < 1 then poi:SetAlpha(1) end
		if poi:GetScale() ~= 1 then poi:SetScale(1) end
	end
	if block.usedLines then
		for _, line in pairs(block.usedLines) do
			if not (line.FadeInAnim and line.FadeInAnim:IsPlaying())
				and not (line.FadeOutAnim and line.FadeOutAnim:IsPlaying())
				and line:GetAlpha() < 1 then
				line:SetAlpha(1)
			end
		end
	end
end

UpdatePins = function(refreshTooltip)
	local n, gn = 0, 0
	local tracker = ObjectiveTrackerFrame
	if tracker and tracker:IsVisible() then
		local ts, us = tracker:GetEffectiveScale(), UIParent:GetEffectiveScale()
		local scale = (type(ts) == "number" and type(us) == "number" and not issecretvalue(ts) and not issecretvalue(us) and us > 0) and (ts / us) or 1
		local inGroup = (not ns.ShowGroupQuestCount or ns.ShowGroupQuestCount()) and IsInGroup and IsInGroup()
		for _, name in ipairs(PIN_MODULES) do
			local m = _G[name]
			if m and m.usedBlocks and m:IsVisible() then
				for _, blocks in pairs(m.usedBlocks) do
					for id, block in pairs(blocks) do
						if type(id) == "number" and block:IsVisible() and Watched(id) and not block.cached then
							RestoreBlockAlpha(block)
							local poi = block.poiButton
							local blockLvl = block:GetFrameLevel()
							local badgeLvl = (type(blockLvl) == "number" and not issecretvalue(blockLvl)) and (blockLvl + 10) or nil
							local pinBtn
							if ns.db.trackMyZone and not IsReady(id) and not IsDungeon(id) then
								n = n + 1
								local b = PinButton(n)
								pinBtn = b
								-- just left of the quest's map icon (its POI button sits left of the title:
								-- ObjectiveTrackerQuestPOIBlockMixin:AddPOIButton); left of the title when it has none
								local anchor = (poi and poi:IsShown()) and poi or (block.HeaderText or block)
								if b.block ~= block or b.questID ~= id or b.anchor ~= anchor then
									b.block, b.questID, b.anchor = block, id, anchor
									b:SetFrameStrata(tracker:GetFrameStrata())
									if badgeLvl then b:SetFrameLevel(badgeLvl) end
									b:ClearAllPoints()
									if anchor == poi then b:SetPoint("RIGHT", poi, "LEFT", -1, 0)
									else b:SetPoint("RIGHT", anchor, "TOPLEFT", -6, -7) end
								end
								if b.scale ~= scale then
									b.scale = scale
									b:SetScale(scale)
								end
								PaintPin(b)
								b:Show()
							end
							if inGroup and ns.GroupQuestCount then
								local gCnt = ns.GroupQuestCount(id)
								if gCnt > 0 then
									gn = gn + 1
									local gb = GroupBadge(gn)
									if gb then
										local gAnchor = pinBtn or ((poi and poi:IsShown()) and poi or (block.HeaderText or block))
										local changed = gb.block ~= block or gb.questID ~= id or gb.anchor ~= gAnchor
										if changed then
											gb.block, gb.questID, gb.anchor = block, id, gAnchor
											gb:SetFrameStrata(tracker:GetFrameStrata())
											if badgeLvl then gb:SetFrameLevel(badgeLvl) end
											gb:ClearAllPoints()
											if gAnchor == pinBtn or gAnchor == poi then
												gb:SetPoint("RIGHT", gAnchor, "LEFT", -2, 0)
											else
												gb:SetPoint("RIGHT", gAnchor, "TOPLEFT", -6, -7)
											end
										end
										local countChanged = gb.count ~= gCnt
										if countChanged then
											gb.count = gCnt
											ns.StyleGroupCountPill(gb, gCnt)
										end
										if gb.scale ~= scale then
											gb.scale = scale
											gb:SetScale(scale)
										end
										gb:Show()
										SyncBadgeTooltip(gb, changed or countChanged or refreshTooltip)
									end
								end
							end
						end
					end
				end
			end
		end
	end
	for k = n + 1, #pinButtons do pinButtons[k]:Hide(); pinButtons[k].block = nil end
	for k = gn + 1, #groupBadges do
		groupBadges[k]:Hide()
		groupBadges[k].block = nil
		groupBadges[k].questID = nil
	end
end

---------------------------------------------------------------------------
-- Taint-free tracker sections: Dungeon Quests & Ready to Turn In
---------------------------------------------------------------------------
local section, rows = nil, {}
local ROW_H, TITLE_H = 16, 26
local readyCollapsed = false   -- folded with its button; this session only: opens expanded after login/reload
local dungUI = {
	collapsed = false,
	allCollapsed = false,
	rows = {},
	subHeaders = {},
}

-- the turn-in pin for a quest from the map data (Data.lua: a quest's pin and its endp), or nil
local function TurnInPin(q)
	local i = ns.DATA and ns.QuestPin(q)
	local e = i and ns.DATA.endp[i]
	return (e and e ~= 0) and e or nil
end

local function HasMapCoord(p)
	local D = ns.DATA
	return p ~= nil and p ~= 0 and D ~= nil and D.map ~= nil and D.map[p] ~= nil and D.map[p] ~= 0
end

-- the best waypoint pin for an in-progress dungeon quest (mapped active objective/quest pin, or dungeon entrance)
local function DungeonNavPin(q, fallbackPin)
	local i = ns.DATA and ns.QuestPin and ns.QuestPin(q)
	if i then
		local t = ns.ActivePinTarget and ns.ActivePinTarget(i) or i
		if HasMapCoord(t) then return t end
		if HasMapCoord(i) then return i end
	end
	return HasMapCoord(fallbackPin) and fallbackPin or nil
end

-- A tracker section row clicked: as a quest in Blizzard's tracker (Focus.lua: ns.QuestClicked): focused, its details
-- page open beside the map, the map centred on it; again, let go. With "Click a tracked quest to focus it" off, as
-- Blizzard's tracker does it: focused and its details opened, not in combat (an addon can't open the map then).
-- Shift-click: links in chat when chat is open, otherwise drops a waypoint.
local function ShowQuest(q)
	if ns.QuestClicked and ns.QuestClicked(q, "toggle", true, true) ~= nil then
		return
	end
	ns.SetSuperTrackedQuest(q)
	if InCombatLockdown() then
		ns.Print("tracking it; can't open the map in combat, click it again after.")
		return
	end
	if OpenWorldMap and not (WorldMapFrame and WorldMapFrame:IsShown()) then
		OpenWorldMap()
	end
	if ns.OpenTrackerTab then
		ns.OpenTrackerTab(nil, nil, false, true, q)
	end
end

local function OnRowClick(row)
	local q = row.questID
	if not q then return end
	if IsShiftKeyDown() then
		if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() and ns.LinkQuestInChat and ns.LinkQuestInChat(q) then
			return
		end
		local pin = row.turnIn or row.navPin
		if not pin then
			ns.Print(row.isDung and "no map location for this dungeon quest in the map data." or "no turn-in location for this quest in the map data.")
			return
		end
		if WorldMapFrame and ns.InitLayer then ns.InitLayer() end   -- the waypoint uses the map layer's positions
		if ns.Calibrate() and ns.SetWaypoint then ns.SetWaypoint(pin) end
		return
	end
	ShowQuest(q)
end

local function Row(n)
	local r = rows[n]
	if r then return r end
	r = CreateFrame("Button", nil, section)
	r:SetHeight(ROW_H * 2)
	r.title = r:CreateFontString(nil, "OVERLAY")
	r.title:SetFontObject(FontObject("ObjectiveTrackerLineFont", GameFontHighlight))
	r.title:SetPoint("TOPLEFT", 20, 0)   -- in line with the tracker's quest titles (its blockOffsetX)
	r.title:SetPoint("RIGHT", -4, 0)
	r.title:SetJustifyH("LEFT")
	r.title:SetWordWrap(false)
	r.where = r:CreateFontString(nil, "OVERLAY")
	r.where:SetFontObject(FontObject("ObjectiveTrackerLineFont", GameFontHighlightSmall))
	r.where:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 8, -2)
	r.where:SetPoint("RIGHT", -4, 0)
	r.where:SetJustifyH("LEFT")
	r.where:SetWordWrap(false)
	r.where:SetTextColor(.8, .8, .8)
	if ns.CreateGroupCountPill then
		r.groupBadge = ns.CreateGroupCountPill(r, 17, 8, "GameFontHighlightSmall", "AUTO", true)
		local rl = r:GetFrameLevel()
		if type(rl) == "number" and not issecretvalue(rl) then
			r.groupBadge:SetFrameLevel(rl + 2)
		end
		r.groupBadge:SetPoint("RIGHT", r.title, "LEFT", -4, 0)
		r.groupBadge:SetScript("OnClick", function(_, button)
			if button == "LeftButton" then OnRowClick(r) end
		end)
	end
	r:RegisterForClicks("LeftButtonUp")
	r:SetScript("OnClick", OnRowClick)
	r:SetScript("OnEnter", function(self)
		self.title:SetTextColor(1, 1, 1)
	end)
	r:SetScript("OnLeave", function(self)
		self.title:SetTextColor(1, .82, 0)
	end)
	rows[n] = r
	return r
end

local function DungSubHeader(n)
	local fs = dungUI.subHeaders[n]
	if fs then return fs end
	fs = section:CreateFontString(nil, "OVERLAY")
	fs:SetFontObject(FontObject("ObjectiveTrackerLineFont", GameFontHighlightSmall))
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	dungUI.subHeaders[n] = fs
	return fs
end

local function DungeonRow(n)
	local r = dungUI.rows[n]
	if r then return r end
	r = CreateFrame("Button", nil, section)
	r.isDung = true
	r.objLines = {}
	r.title = r:CreateFontString(nil, "OVERLAY")
	r.title:SetFontObject(FontObject("ObjectiveTrackerLineFont", GameFontHighlight))
	r.title:SetPoint("TOPLEFT", 20, 0)
	r.title:SetPoint("RIGHT", -4, 0)
	r.title:SetJustifyH("LEFT")
	r.title:SetWordWrap(false)
	if ns.CreateGroupCountPill then
		r.groupBadge = ns.CreateGroupCountPill(r, 17, 8, "GameFontHighlightSmall", "AUTO", true)
		local rl = r:GetFrameLevel()
		if type(rl) == "number" and not issecretvalue(rl) then
			r.groupBadge:SetFrameLevel(rl + 2)
		end
		r.groupBadge:SetPoint("RIGHT", r.title, "LEFT", -4, 0)
		r.groupBadge:SetScript("OnClick", function(_, button)
			if button == "LeftButton" then OnRowClick(r) end
		end)
	end
	r:RegisterForClicks("LeftButtonUp")
	r:SetScript("OnClick", OnRowClick)
	r:SetScript("OnEnter", function(self)
		self.title:SetTextColor(1, 1, 1)
	end)
	r:SetScript("OnLeave", function(self)
		self.title:SetTextColor(1, .82, 0)
	end)
	dungUI.rows[n] = r
	return r
end

local function DungeonObjLine(r, idx)
	local fs = r.objLines[idx]
	if fs then return fs end
	fs = r:CreateFontString(nil, "OVERLAY")
	fs:SetFontObject(FontObject("ObjectiveTrackerLineFont", GameFontHighlightSmall))
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(true)
	r.objLines[idx] = fs
	return fs
end

-- Where the section goes, read from the tracker (never written to):
-- - under the tracker's last section (Quests, or whatever follows it), anchored to it so the game keeps it there as
--   the tracker grows and shrinks: the container stacks its modules top to bottom and the last one that shows anything
--   is the bottom (ObjectiveTrackerContainerMixin:Update);
-- - alone: with nothing else tracked the tracker hides itself, so the section takes its place at the top under an
--   "All Objectives" header of its own, drawn as the tracker's (ObjectiveTrackerContainerHeaderTemplate);
-- - hidden while the tracker is collapsed, or hidden with something in it (a pet battle, a cinematic).
-- Why a watcher and not a hook: the tracker's updates run through a copy of its Update taken when it loaded
-- (DirtiableMixin:SetDirtyMethod), so hooksecurefunc on Update never sees them. A cheap check a few times a second
-- re-anchors only when the last section, or the tracker's shown or collapsed state, changes.
local ALL_H, GAP = 32, 4
local function IsQuestModule(m)
	for _, name in ipairs(PIN_MODULES) do
		if m == _G[name] then return true end
	end
	return false
end

-- For Quest / Campaign tracker modules, anchor below the lowest visible active (watched, non-cached) block rather than
-- the module frame's bottom: when quests are untracked or a turn-in block is cached/fading, the module's height only
-- catches up on a later layout pass, which otherwise leaves a blank gap above Ready to Turn In.
local function ModuleBottom(m)
	if not IsQuestModule(m) then return m end
	if m.IsCollapsed and m:IsCollapsed() then return m.Header or m end
	local low, lowY
	for _, blocks in pairs(m.usedBlocks or {}) do
		for id, block in pairs(blocks) do
			if block:IsShown() and not block.cached and (type(id) ~= "number" or Watched(id)) then
				local y = block:GetBottom()
				if y and not issecretvalue(y) then
					if not lowY or y < lowY then low, lowY = block, y end
				elseif not low then
					low = block
				end
			end
		end
	end
	return low
end

local function TrackerState()
	local tracker = ObjectiveTrackerFrame
	local last, bottom
	for _, m in ipairs(tracker.modules or {}) do
		if m.GetContentsHeight and (m:GetContentsHeight() or 0) > 0 and m:IsShown() then
			local b = ModuleBottom(m)
			if b then last, bottom = m, b end
		end
	end
	local shown = tracker:IsShown()
	local collapsed = tracker.IsCollapsed and tracker:IsCollapsed() or false
	return last, bottom, shown, collapsed
end

local placedLast, placedBottom, placedShown, placedCollapsed, placedWant
local function Place(force)
	local tracker = ObjectiveTrackerFrame
	if not (section and tracker) then return end
	local last, bottom, shown, collapsed = TrackerState()
	if not force and last == placedLast and bottom == placedBottom and shown == placedShown and collapsed == placedCollapsed and section.want == placedWant then return end
	placedLast, placedBottom, placedShown, placedCollapsed, placedWant = last, bottom, shown, collapsed, section.want
	local alone = not (last and shown)
	if alone ~= section.alone then
		section.alone = alone
		ns.UpdateReady()   -- lays out again with or without the All Objectives header; it calls back here
		return
	end
	section:SetShown(section.want and not collapsed and not (last and not shown))
	section:SetScale(tracker:GetEffectiveScale() / UIParent:GetEffectiveScale())   -- the tracker's size of text
	section:ClearAllPoints()
	if alone then   -- where the tracker's own header would be
		section:SetPoint("TOPLEFT", tracker.Header or tracker, "TOPLEFT")   -- its header keeps its place while hidden
	else
		section:SetPoint("TOP", bottom, "BOTTOM", 0, -(tracker.moduleSpacing or 10) - GAP)
		section:SetPoint("LEFT", last, "LEFT", 0, 0)
	end
end

local HEADER_W = 260   -- Blizzard's header frames are this wide, their art centred on them
local function Build()
	if section or not ObjectiveTrackerFrame then return end
	section = CreateFrame("Frame", "DavesMapReadyToTurnIn", UIParent)
	section:SetFrameStrata(ObjectiveTrackerFrame:GetFrameStrata())
	section:SetSize(HEADER_W, TITLE_H)
	section:Hide()

	-- "All Objectives", only while the section is alone: ObjectiveTrackerContainerHeaderTemplate's measurements
	-- (Blizzard_ObjectiveTrackerContainer.xml): 260 by 32, art centred, text 7 in, the minimize button 1 in from the right
	local all = CreateFrame("Frame", nil, section)
	all:SetSize(HEADER_W, ALL_H)
	all:SetPoint("TOPLEFT")
	local allBg = all:CreateTexture(nil, "BACKGROUND")
	allBg:SetAtlas("ui-questtracker-primary-objective-header", true)
	allBg:SetPoint("CENTER")
	local allText = all:CreateFontString(nil, "ARTWORK")
	allText:SetFontObject(FontObject("ObjectiveTrackerHeaderFont", GameFontNormalMed2 or GameFontNormal))
	allText:SetPoint("LEFT", 7, 0)
	allText:SetText(TRACKER_ALL_OBJECTIVES or "All Objectives")
	local allBtn = CreateFrame("Button", nil, all)
	allBtn:SetSize(18, 19)
	allBtn:SetPoint("RIGHT", -1, 0)
	allBtn:SetNormalAtlas("ui-questtrackerbutton-collapse-all")
	allBtn:SetPushedAtlas("ui-questtrackerbutton-collapse-all-pressed")
	allBtn:SetHighlightAtlas("ui-questtrackerbutton-red-highlight", "ADD")
	allBtn:SetScript("OnClick", function() dungUI.allCollapsed = not dungUI.allCollapsed; ns.UpdateReady() end)
	section.allBtn = allBtn
	section.all = all

	local function BuildSubHeader(onToggle)
		local h = CreateFrame("Frame", nil, section)
		h:SetSize(HEADER_W, TITLE_H)
		local bg = h:CreateTexture(nil, "BACKGROUND")
		bg:SetAtlas("UI-QuestTracker-Secondary-Objective-Header", true)
		bg:SetPoint("CENTER")
		local text = h:CreateFontString(nil, "ARTWORK")
		text:SetFontObject(FontObject("ObjectiveTrackerHeaderFont", GameFontNormalMed2 or GameFontNormal))
		text:SetPoint("LEFT", 7, 0)
		local btn = CreateFrame("Button", nil, h)
		btn:SetSize(16, 16)
		btn:SetPoint("RIGHT", 1, 0)
		btn:SetHighlightAtlas("ui-questtrackerbutton-yellow-highlight", "ADD")
		btn:SetScript("OnClick", onToggle)
		return h, text, btn
	end

	-- "Dungeon Quests (n)" and "Ready to Turn In (n)" headers matching ObjectiveTrackerModuleHeaderTemplate
	section.dungHead, section.dungText, section.dungCollapse = BuildSubHeader(function()
		dungUI.collapsed = not dungUI.collapsed
		ns.UpdateReady()
	end)
	section.head, section.text, section.collapse = BuildSubHeader(function()
		readyCollapsed = not readyCollapsed
		ns.UpdateReady()
	end)

	local watcher, elapsed, zoneTick, groupTick = CreateFrame("Frame"), 0, 0, 0
	watcher:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed < .1 then return end
		zoneTick = zoneTick + elapsed
		groupTick = groupTick + elapsed
		elapsed = 0
		Place()
		UpdatePins()
		UpdateQuestClicks()
		if CheckZoneAndTaxi then
			local pollZone = zoneTick >= 0.5
			if pollZone then zoneTick = 0 end
			CheckZoneAndTaxi(pollZone)
		end
		if groupTick >= 2.0 then
			groupTick = 0
			if ns.PollGroupQuestChanges then ns.PollGroupQuestChanges() end
		end
	end)
end

function ns.RefreshTrackerPins()
	UpdatePins(false)
end

local function ApplyCollapseAtlas(btn, collapsed)
	local atlas = collapsed and "ui-questtrackerbutton-secondary-expand" or "ui-questtrackerbutton-secondary-collapse"
	if C_Texture.GetAtlasInfo(atlas) then
		btn:SetNormalAtlas(atlas)
		btn:SetPushedAtlas(atlas .. "-pressed")
	end
end

local function SetRowGroupBadge(r, q)
	if not r.groupBadge then return end
	local gCnt = ns.GroupQuestCount and ns.GroupQuestCount(q) or 0
	if gCnt > 0 then
		r.groupBadge.questID = q
		ns.StyleGroupCountPill(r.groupBadge, gCnt)
		r.groupBadge:Show()
	else
		r.groupBadge.questID = nil
		r.groupBadge:Hide()
	end
end

function ns.UpdateReady(allReady, allDung, dungMeta)
	Build()
	if not section then return end
	if not allReady or not allDung or not dungMeta then
		local _, _, r, d, m = LogQuests()
		allReady, allDung, dungMeta = r, d, m
	end
	-- Only show quests Blizzard's tracker isn't already showing (manually re-tracking a quest shows it there instead)
	local dung, ready = {}, {}
	for _, q in ipairs(allDung) do if not Watched(q) then dung[#dung + 1] = q end end
	for _, q in ipairs(allReady) do if not Watched(q) then ready[#ready + 1] = q end end

	if #dung == 0 and #ready == 0 then
		section.want = false
		section:Hide()
		Place(true)
		return
	end

	-- a steady order: the quest log reorders itself (opening a quest, tracking one), which moved rows under the mouse.
	if ns.DATA and ns.Calibrate then ns.Calibrate() end   -- zones known from the start, so the order doesn't shift later
	local curDung = ns.CurrentPlayerDungeon and ns.CurrentPlayerDungeon() or nil
	local curDungKey = (curDung and curDung.dungeon and curDung.dungeon.name and ns.NormDungKey)
		and ns.NormDungKey(curDung.dungeon.name) or nil
	if #dung > 1 then
		local dKey = {}
		for _, q in ipairs(dung) do
			local dName = (dungMeta[q] and dungMeta[q].name) or "Dungeon"
			local isCur = (curDungKey and curDungKey ~= "" and ns.NormDungKey and ns.NormDungKey(dName) == curDungKey) and "0" or "1"
			dKey[q] = isCur .. "\1" .. dName .. "\1" .. (ns.QuestTitle(q) or "") .. "\1" .. q
		end
		table.sort(dung, function(a, b) return dKey[a] < dKey[b] end)
	end
	if #ready > 1 then
		local rKey = {}
		for _, q in ipairs(ready) do
			local e = TurnInPin(q)
			local zone = e and ns.IsCalibrated and ns.IsCalibrated() and ns.ZoneName(e) or "~"   -- unknown turn-ins last
			rKey[q] = zone .. "\1" .. (ns.QuestTitle(q) or "") .. "\1" .. q
		end
		table.sort(ready, function(a, b) return rKey[a] < rKey[b] end)
	end

	local top = section.alone and ALL_H or 0
	section.all:SetShown(section.alone and true or false)
	if section.alone and section.allBtn then
		local allAtlas = dungUI.allCollapsed and "ui-questtrackerbutton-expand-all" or "ui-questtrackerbutton-collapse-all"
		if C_Texture.GetAtlasInfo(allAtlas) then
			section.allBtn:SetNormalAtlas(allAtlas)
			section.allBtn:SetPushedAtlas(allAtlas .. "-pressed")
		end
	end

	local hideAll = section.alone and dungUI.allCollapsed
	local y = -top
	local usedSub, usedDung, usedReady = 0, 0, 0
	local modGap = (ObjectiveTrackerFrame and ObjectiveTrackerFrame.moduleSpacing) or 10

	-- 1. Dungeon Quests category
	if not hideAll and #dung > 0 then
		section.dungHead:ClearAllPoints()
		section.dungHead:SetPoint("TOPLEFT", 0, y)
		section.dungText:SetText(("Dungeon Quests (%d)"):format(#dung))
		ApplyCollapseAtlas(section.dungCollapse, dungUI.collapsed)
		section.dungHead:Show()
		y = y - TITLE_H
		if not dungUI.collapsed then
			y = y - 6
			local lastDName = nil
			for _, q in ipairs(dung) do
				local meta = dungMeta[q]
				local dName = (meta and meta.name) or "Dungeon"
				if dName ~= lastDName then
					lastDName = dName
					usedSub = usedSub + 1
					local sh = DungSubHeader(usedSub)
					sh:ClearAllPoints()
					sh:SetPoint("TOPLEFT", 12, y)
					sh:SetPoint("RIGHT", -4, 0)
					local isCur = curDungKey and curDungKey ~= "" and ns.NormDungKey and ns.NormDungKey(dName) == curDungKey
					sh:SetText(isCur and (dName .. " (Inside)") or dName)
					if isCur then
						sh:SetTextColor(0.82, 0.76, 1.0)
					else
						sh:SetTextColor(0.70, 0.64, 0.90)
					end
					sh:Show()
					y = y - 16
				end
				usedDung = usedDung + 1
				local r = DungeonRow(usedDung)
				r.questID = q
				r.turnIn = nil
				r.navPin = DungeonNavPin(q, meta and meta.pin or nil)
				r.title:SetText(ns.QuestTitle(q) or ("Quest " .. q))
				r.title:SetTextColor(1, .82, 0)
				SetRowGroupBadge(r, q)

				local rowH = ROW_H + 2
				local objCount = 0
				local objs = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(q)
				if type(objs) == "table" and #objs > 0 then
					for _, o in ipairs(objs) do
						local txt = o and o.text
						if type(txt) == "string" and not issecretvalue(txt) and txt ~= "" then
							objCount = objCount + 1
							local fs = DungeonObjLine(r, objCount)
							fs:ClearAllPoints()
							fs:SetWidth(HEADER_W - 32)
							fs:SetPoint("TOPLEFT", 28, -rowH)
							fs:SetText("- " .. txt)
							if not issecretvalue(o.finished) and o.finished then
								fs:SetTextColor(0.55, 0.82, 0.60)
							else
								fs:SetTextColor(0.8, 0.8, 0.8)
							end
							fs:Show()
							local lh = fs:GetStringHeight()
							rowH = rowH + math.max(14, (type(lh) == "number" and not issecretvalue(lh) and math.ceil(lh) or 14) + 2)
						end
					end
				end
				if objCount == 0 then
					objCount = 1
					local fs = DungeonObjLine(r, 1)
					fs:ClearAllPoints()
					fs:SetWidth(HEADER_W - 32)
					fs:SetPoint("TOPLEFT", 28, -rowH)
					fs:SetText("- " .. dName)
					fs:SetTextColor(0.75, 0.75, 0.75)
					fs:Show()
					local lh = fs:GetStringHeight()
					rowH = rowH + math.max(14, (type(lh) == "number" and not issecretvalue(lh) and math.ceil(lh) or 14) + 2)
				end
				for k = objCount + 1, #r.objLines do
					r.objLines[k]:Hide()
				end
				r:SetHeight(rowH + 2)
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, y)
				r:SetPoint("RIGHT")
				r:Show()
				y = y - (rowH + 4)
			end
		end
	else
		section.dungHead:Hide()
	end

	-- 2. Ready to Turn In category
	if not hideAll and #ready > 0 then
		if #dung > 0 then
			y = y - modGap
		end
		section.head:ClearAllPoints()
		section.head:SetPoint("TOPLEFT", 0, y)
		section.text:SetText(("Ready to Turn In (%d)"):format(#ready))
		ApplyCollapseAtlas(section.collapse, readyCollapsed)
		section.head:Show()
		y = y - TITLE_H
		if not readyCollapsed then
			y = y - 6   -- a little room under the header before the first quest, as the tracker has
			for _, q in ipairs(ready) do
				usedReady = usedReady + 1
				local r = Row(usedReady)
				r.questID, r.turnIn, r.navPin = q, TurnInPin(q), nil
				r.title:SetText(ns.QuestTitle(q) or ("Quest " .. q))
				r.title:SetTextColor(1, .82, 0)
				local where = r.turnIn and ns.DATA.title[r.turnIn]
				local zone = r.turnIn and ns.IsCalibrated and ns.IsCalibrated() and ns.ZoneName(r.turnIn)
				r.where:SetText(where and ("Turn in: " .. where .. (zone and (" (" .. zone .. ")") or "")) or "Turn in")
				SetRowGroupBadge(r, q)
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, y)
				r:SetPoint("RIGHT")
				r:Show()
				y = y - ROW_H * 2 - 2
			end
		end
	else
		section.head:Hide()
	end

	for n = usedSub + 1, #dungUI.subHeaders do dungUI.subHeaders[n]:Hide() end
	for n = usedDung + 1, #dungUI.rows do
		local r = dungUI.rows[n]
		r:Hide()
		r.questID, r.navPin = nil, nil
		if r.groupBadge then
			r.groupBadge.questID = nil
			r.groupBadge:Hide()
		end
		for _, fs in ipairs(r.objLines) do fs:Hide() end
	end
	for n = usedReady + 1, #rows do
		rows[n]:Hide()
		rows[n].questID, rows[n].turnIn = nil, nil
		if rows[n].groupBadge then
			rows[n].groupBadge.questID = nil
			rows[n].groupBadge:Hide()
		end
	end

	section:SetHeight(math.max(ALL_H, -y))
	section.want = true   -- Place shows it, unless the tracker is collapsed
	Place(true)
	for n = 1, usedDung do
		SyncBadgeTooltip(dungUI.rows[n].groupBadge, true)
	end
	for n = 1, usedReady do
		SyncBadgeTooltip(rows[n].groupBadge, true)
	end
end

function ns.OnGroupQuestsChanged()
	UpdatePins(true)
	ns.UpdateReady()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- The quest log can lag the event by a moment (a new quest, a fresh login): run once, shortly after. Zone changes and
-- new quests re-decide the zone's tracking; quest log updates (an objective done) only move ready quests, so tracking
-- a quest by hand in this zone isn't undone every time the log changes.
local queued, queuedZone
Queue = function(zone, delay)
	queuedZone = queuedZone or zone
	if queued then return end
	queued = true
	C_Timer.After(delay or 1, function()
		local z = queuedZone
		queued, queuedZone = nil, nil
		if z then
			local ready, dung, dungMeta = TrackZoneQuests()
			ns.UpdateReady(ready, dung, dungMeta)
		else
			local _, _, ready, dung, dungMeta = LogQuests()   -- just the ready and dungeon ones out of Blizzard's tracker
			MoveReadyOut(ready)
			MoveDungeonOut(dung)
			ns.UpdateReady(ready, dung, dungMeta)
		end
	end)
end
local function ZoneKey()
	local r = GetRealZoneText and GetRealZoneText()
	local z = GetZoneText and GetZoneText()
	local b = C_Map.GetBestMapForUnit("player")
	b = (type(b) == "number" and not issecretvalue(b)) and b or 0
	return ((type(r) == "string" and not issecretvalue(r)) and r or "") .. "\1"
		.. ((type(z) == "string" and not issecretvalue(z)) and z or "") .. "\1" .. b
end
local function ZoneAreaKey()
	local r = GetRealZoneText and GetRealZoneText()
	local b = C_Map.GetBestMapForUnit("player")
	local z = (type(b) == "number" and not issecretvalue(b) and b ~= 0) and (ZoneOf(b) or b) or 0
	return ((type(r) == "string" and not issecretvalue(r)) and r or "") .. "\1" .. z
end
local function NotifyTrackerZone()
	if ns.db and ns.db.panelTab == "tracker" and not ns.db.trackerTrackedOnly and ns.OnLayerChanged then
		ns.OnLayerChanged()
	end
end
local function OnZoneTransition(delay, forceReset)
	local k = ZoneKey()
	local ak = ZoneAreaKey()
	local areaChanged = forceReset == true or (syncState.lastAreaKey ~= nil and ak ~= syncState.lastAreaKey)
	local sub = GetSubZoneText and GetSubZoneText()
	syncState.lastZoneKey = k
	syncState.lastAreaKey = ak
	syncState.lastSubZone = (type(sub) == "string" and not issecretvalue(sub) and sub ~= "") and sub or nil
	syncState.addRetries = 0
	if areaChanged then
		wipe(syncState.manualUnwatched)
		wipe(syncState.lastSyncedHeader)
		syncState.hasSyncedZone = false
	end
	if ns.NumQuestLogEntries() > 0 then
		ns.TrackZoneQuests()
	end
	NotifyTrackerZone()
	Queue(true, delay)
end
local function OnTaxiLanded()
	OnZoneTransition(0.8, false)
end
CheckZoneAndTaxi = function(pollZone)
	local onTaxi = (UnitOnTaxi and UnitOnTaxi("player") == true) or false
	if syncState.wasOnTaxi and not onTaxi then
		syncState.wasOnTaxi = false
		OnTaxiLanded()
		return
	end
	syncState.wasOnTaxi = onTaxi
	if pollZone and not onTaxi and ns.db and ns.db.trackMyZone then
		local k = ZoneKey()
		if syncState.lastZoneKey and k ~= syncState.lastZoneKey then
			OnZoneTransition(0.5, false)
		elseif not syncState.lastZoneKey then
			syncState.lastZoneKey = k
			syncState.lastAreaKey = ZoneAreaKey()
		end
	end
end
events.ZONE_CHANGED_NEW_AREA = function()
	if UnitOnTaxi and UnitOnTaxi("player") then
		syncState.wasOnTaxi = true
		return
	end
	OnZoneTransition(1, false)
end
events.ZONE_CHANGED = function()
	if UnitOnTaxi and UnitOnTaxi("player") then
		syncState.wasOnTaxi = true
		return
	end
	local k = ZoneKey()
	if k ~= syncState.lastZoneKey then
		OnZoneTransition(1, false)
	elseif ns.db and ns.db.trackMyZone then
		local sub = GetSubZoneText and GetSubZoneText()
		local cleanSub = (type(sub) == "string" and not issecretvalue(sub) and sub ~= "") and sub or nil
		if cleanSub ~= syncState.lastSubZone then
			syncState.lastSubZone = cleanSub
			if cleanSub then
				local subNames, subNorm = {}, {}
				AddZoneName(subNames, subNorm, cleanSub)
				for q, hdr in pairs(lastHeaderOf) do
					if HeaderMatchesZone(hdr, subNames, subNorm) and not Watched(q) and not syncState.manualUnwatched[q]
						and ns.QuestInLog(q) and not IsReady(q) and not IsDungeon(q) then
						Queue(true, 0.3)
						break
					end
				end
			end
		end
	end
end
events.ZONE_CHANGED_INDOORS = events.ZONE_CHANGED
-- The loading screen: the rules apply at once, in this event, before the tracker draws (its updates run on the next
-- frame: DirtiableMixin), so it never shows the quests it is about to drop; then again a second later in case the
-- quest log was still filling in.
events.PLAYER_ENTERING_WORLD = function()
	syncState.wasOnTaxi = (UnitOnTaxi and UnitOnTaxi("player") == true) or false
	OnZoneTransition(1, true)
end
-- Trailing-edge coalesced catch-up whenever Blizzard's server populates/updates quest POIs (C_QuestLog.GetQuestsOnMap
-- / GetQuestUiMapID). Per-quest manualUnwatched protects manual untracks, and TrackZoneQuests is idempotent.
events.QUEST_POI_UPDATE = function()
	if not (ns.db and ns.db.trackMyZone) then return end
	if UnitOnTaxi and UnitOnTaxi("player") then return end
	if queued and queuedZone then return end
	local wait = math.max(0.3, 0.5 - (GetTime() - syncState.lastZoneSyncAt))
	Queue(true, wait)
end
events.PLAYER_CONTROL_GAINED = function()
	if UnitOnTaxi and UnitOnTaxi("player") then
		syncState.wasOnTaxi = true
		Queue(true, 0.5)
	elseif syncState.wasOnTaxi or ZoneKey() ~= syncState.lastZoneKey then
		syncState.wasOnTaxi = false
		OnTaxiLanded()
	end
end
events.UNIT_EXITED_VEHICLE = function(_, unit)
	if not issecretvalue(unit) and unit == "player" then
		if UnitOnTaxi and UnitOnTaxi("player") then
			syncState.wasOnTaxi = true
			Queue(true, 0.5)
		elseif syncState.wasOnTaxi or ZoneKey() ~= syncState.lastZoneKey then
			syncState.wasOnTaxi = false
			OnTaxiLanded()
		end
	end
end
events.UPDATE_BONUS_ACTIONBAR = function()
	if syncState.wasOnTaxi and not (UnitOnTaxi and UnitOnTaxi("player")) then
		syncState.wasOnTaxi = false
		OnTaxiLanded()
	end
end
-- QUEST_ACCEPTED payload is questID (QuestLogDocumentation, QuestAccepted).
events.QUEST_ACCEPTED = function(_, questID)
	if questID then
		local pinned = PinnedMap()
		-- ObjectiveTrackerFrame's QUEST_ACCEPTED handler runs before ours and calls C_QuestLog.AddQuestWatch
		-- synchronously, so QUEST_WATCH_LIST_CHANGED(questID, true) may already have set pinned[questID].
		if not ourAdd[questID] then pinned[questID] = nil end
		syncState.manualUnwatched[questID] = nil
		movedOut[questID] = nil
		movedOutDung[questID] = nil
		MarkTempFlag(accepted, questID, 2)
		if IsReady(questID) then
			if MoveReadyOut({ questID }) then ns.UpdateReady() end
		elseif IsDungeon(questID) then
			if MoveDungeonOut({ questID }) then ns.UpdateReady() end
		end
		-- Late-POI catch-up: if the server streams POI data after the 0.3s sync without firing QUEST_POI_UPDATE.
		C_Timer.After(1.5, function()
			if ns.db and ns.db.trackMyZone and not (UnitOnTaxi and UnitOnTaxi("player"))
				and ns.QuestInLog(questID) and not Watched(questID)
				and not IsReady(questID) and not IsDungeon(questID)
				and not syncState.manualUnwatched[questID] then
				Queue(true, 0.2)
			end
		end)
	end
	Queue(true, .3)
end
events.QUEST_TURNED_IN = function() Queue(false, .3) end
events.QUEST_REMOVED = function(_, q)
	if q then
		PinnedMap()[q] = nil
		syncState.manualUnwatched[q] = nil
		syncState.lastSyncedSet[q] = nil
		syncState.lastSyncedHeader[q] = nil
		syncState.lastReadySet[q] = nil
		movedOut[q] = nil
		movedOutDung[q] = nil
		lastHeaderOf[q] = nil
		accepted[q] = nil
		ourAdd[q] = nil
		ourRemove[q] = nil
	end
	Queue(false, .3)
end
-- A quest tracked or untracked. Untracked (by you, or moved to our sections): no longer pinned. Manual untracks
-- record only that quest in syncState.manualUnwatched so subsequent POI/log syncs respect it without cancelling
-- zone tracking for other quests. Tracked by you (quest log, shift-click, map): pinned and clears manualUnwatched.
events.QUEST_WATCH_LIST_CHANGED = function(_, q, added)
	if not q then return end
	if added == false and keepFocus[q] then   -- (Unwatch: focused again, after Blizzard's handler for this has let it go)
		C_Timer.After(0, function()
			keepFocus[q] = nil   -- (only now: Focus.lua keeps the click's focus through the moment it's 0)
			if ns.SuperTrackedQuest() == 0 and ns.QuestLogIndex(q) then
				ns.SetSuperTrackedQuest(q)
			end
		end)
	end
	if added == false then
		PinnedMap()[q] = nil
		if ourRemove[q] then
			ourRemove[q] = nil
		elseif ns.QuestInLog(q) and not IsReady(q) and not IsDungeon(q) then
			syncState.manualUnwatched[q] = true
		end
		Queue(false, .1)
		return
	end
	if added ~= true then return end
	syncState.manualUnwatched[q] = nil
	if ourAdd[q] then ourAdd[q] = nil return end
	if accepted[q] then accepted[q] = nil return end
	local isDung = IsDungeon(q)
	if ns.db.trackMyZone and not IsReady(q) and not isDung then PinnedMap()[q] = true end
	if isDung or IsReady(q) then Queue(false, .1) end
end
-- A quest whose objective advances (QUEST_WATCH_UPDATE / QUEST_LOG_CRITERIA_UPDATE): if an untracked outdoor quest
-- makes progress (e.g. a cross-zone drop), pin and track it; dungeon quests stay in the Dungeon Quests section and
-- refresh live; never silently pin quests already tracked in your zone.
local function OnQuestAdvance(_, q)
	if type(q) ~= "number" or issecretvalue(q) or q == 0 or not ns.QuestLogIndex(q) then return end
	ourAdd[q], accepted[q] = nil, nil
	syncState.manualUnwatched[q] = nil
	if IsReady(q) then
		PinnedMap()[q] = nil
		movedOutDung[q] = nil
		local moved = MoveReadyOut({ q })
		if moved or not Watched(q) then ns.UpdateReady() end
		return
	end
	movedOut[q] = nil
	if IsDungeon(q) then
		if not Watched(q) then ns.UpdateReady() end
		return
	end
	if not Watched(q) then
		if ns.AddQuestWatch(q) and ns.db.trackMyZone then
			PinnedMap()[q] = true
		end
	end
end
events.QUEST_WATCH_UPDATE = OnQuestAdvance
events.QUEST_LOG_CRITERIA_UPDATE = OnQuestAdvance
events.QUEST_LOG_UPDATE = function()   -- an objective finished, login log hydrated, header changed, or a ready quest became incomplete
	local all, _, ready, dung, dungMeta, _, _, _, headerOf = LogQuests()
	if #all > 0 and ns.MigratePinnedIfReady then ns.MigratePinnedIfReady() end
	local isReady = {}
	for _, q in ipairs(ready) do isReady[q] = true end
	local needZoneSync = false
	if ns.db and ns.db.trackMyZone and not (UnitOnTaxi and UnitOnTaxi("player")) and #all > 0 then
		if not syncState.hasSyncedZone then
			needZoneSync = true
		else
			for _, q in ipairs(all) do
				local curHdr = headerOf[q] or false
				if not syncState.lastSyncedSet[q]
					or (syncState.lastReadySet[q] and not isReady[q])
					or (syncState.lastSyncedHeader[q] ~= nil and syncState.lastSyncedHeader[q] ~= curHdr) then
					needZoneSync = true
					break
				end
			end
		end
	end
	wipe(syncState.lastReadySet)
	for q in pairs(isReady) do syncState.lastReadySet[q] = true end
	local moved = MoveReadyOut(ready)
	if MoveDungeonOut(dung) then moved = true end
	if moved then
		ns.UpdateReady(ready, dung, dungMeta)
		Queue(needZoneSync, .3)
	else
		Queue(needZoneSync, (#dung > 0 and not needZoneSync) and .1 or .3)
	end
end
-- ScenarioObjectiveTracker runs first in ObjectiveTrackerFrame:Update() and calls ShouldShowMawBuffs(), which calls
-- C_UnitAuras.GetAuraDataByIndex("player", 1, "MAW"). When AddQuestWatch / RemoveQuestWatch / SetSuperTrackedQuestID
-- marks ObjectiveTrackerFrame dirty from addon code, RunNextFrame runs Update() with addon taint; if player auras are
-- secret, GetAuraDataByIndex throws before QuestObjectiveTracker:Update() and before DirtiableMixin clears .dirty,
-- freezing the tracker and leaving untracked quest blocks in place. Guard ShouldShowMawBuffs so it cannot throw.
local mawGuarded = false
local function GuardMawBuffs()
	if mawGuarded or type(ShouldShowMawBuffs) ~= "function" then return end
	mawGuarded = true
	local orig = ShouldShowMawBuffs
	_G.ShouldShowMawBuffs = function()   -- taint-hook: ok
		if not (IsInJailersTower and IsInJailersTower()) then return false end
		local ok, res = pcall(orig)
		return ok and res or false
	end
end

events.ADDON_LOADED = function(_, name)
	if name == "Blizzard_MawBuffs" then GuardMawBuffs() end
	if name == "Blizzard_ObjectiveTracker" then Queue(true, .3) end
end

---------------------------------------------------------------------------
-- A quest clicked in Blizzard's tracker, with "Click a tracked quest to focus it" on: its name and its "..." icon (its
-- POI button) do the same as the map's "..." icons and the quest log's list (Layer.lua: ns.QuestClicked): focused, its
-- details page open beside the map, the map centred on it; the focused one again, let go. Each after Blizzard's own
-- click: the name's (hooksecurefunc on the module's OnBlockHeaderClick: it opens the details page with the map), the
-- "..." icon's (HookScript: it focuses the quest or lets it go). Left button only; not Shift (untrack), a link into
-- chat, or a quest handed in from its pop-up (auto-complete: Blizzard's complete window). Without the option,
-- Blizzard's clicks as they are.
---------------------------------------------------------------------------
-- a quest ready to hand in from its pop-up (auto-complete): Blizzard's click opens its complete window
local function HandInFromPopUp(q)
	if type(q) ~= "number" or issecretvalue(q) or not ns.QuestComplete(q) then return false end
	local info = ns.QuestInfo(ns.QuestLogIndex(q))
	return info and info.isAutoComplete or false
end

-- (the name's untrack is QUESTWATCHTOGGLE, as Blizzard's name click reads it; its "..." icon's is Shift)
local function OnNameClick(_, block, button)
	if button ~= "LeftButton" or not block or IsModifiedClick("QUESTWATCHTOGGLE") or IsModifiedClick("CHATLINK") then return end
	local q = block.id
	if type(q) ~= "number" or issecretvalue(q) or HandInFromPopUp(q) then return end
	ns.QuestClicked(q, "toggle", false, true)
end

-- only the Quests and Campaign sections (the "..." icons are pooled for the tracker's other sections too)
local QUEST_MODULES = {}
local function IsQuestPOI(poi)
	local block = poi:GetParent()
	return block and block.parentModule and QUEST_MODULES[block.parentModule] or false
end

-- each section's name clicks hooked once, each "..." icon once as it appears (Layer.lua: ns.HookQuestPOI; the
-- tracker reuses its icons for other quests and sections, so the quest and section are read at the click)
local hookedModules = {}
UpdateQuestClicks = function()   -- (declared with the pins: their watcher runs it)
	for _, name in ipairs(PIN_MODULES) do
		local m = _G[name]
		if m and not hookedModules[m] and m.OnBlockHeaderClick then
			hookedModules[m] = true
			QUEST_MODULES[m] = true
			hooksecurefunc(m, "OnBlockHeaderClick", OnNameClick)
		end
		if m and m.usedBlocks then
			for _, blocks in pairs(m.usedBlocks) do
				for _, block in pairs(blocks) do ns.HookQuestPOI(block.poiButton, IsQuestPOI) end
			end
		end
	end
end

local EVENTS = { "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_ENTERING_WORLD",
	"PLAYER_CONTROL_GAINED", "UNIT_EXITED_VEHICLE", "UPDATE_BONUS_ACTIONBAR", "QUEST_ACCEPTED",
	"QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_WATCH_LIST_CHANGED", "QUEST_WATCH_UPDATE",
	"QUEST_LOG_CRITERIA_UPDATE", "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "ADDON_LOADED" }
function ns.InitTracker()   -- Core.lua, at PLAYER_LOGIN (before the first loading screen ends)
	GuardMawBuffs()
	for _, e in ipairs(EVENTS) do events:RegisterEvent(e) end
end

-- /dmap zone [sync]: what the tracking sees (both watched and unwatched non-ready quests), to check it in game
function ns.ReportZone()
	local all, here, ready, dung, _, names, maps, reasons, headerOf, collapsedCount = LogQuests(true)
	local pinned = PinnedMap()
	local isDung, isReady = {}, {}
	for _, q in ipairs(dung) do isDung[q] = true end
	for _, q in ipairs(ready) do isReady[q] = true end
	local list, mapList = {}, {}
	for n in pairs(names) do list[#list + 1] = n end
	for id in pairs(maps) do mapList[#mapList + 1] = tostring(id) end
	table.sort(list)
	table.sort(mapList)
	local numW = C_QuestLog.GetNumQuestWatches and C_QuestLog.GetNumQuestWatches() or 0
	if issecretvalue(numW) or type(numW) ~= "number" then numW = 0 end
	local maxW = (Constants and Constants.QuestWatchConsts and Constants.QuestWatchConsts.MAX_QUEST_WATCHES) or 25
	local sub = GetSubZoneText and GetSubZoneText()
	local subTxt = (type(sub) == "string" and not issecretvalue(sub) and sub ~= "") and sub or "-"
	ns.Print(("track only my zone's quests: %s; on a flight: %s; synced: %s; watches: %d/%d%s"):format(
		ns.db.trackMyZone and "on" or "off",
		UnitOnTaxi("player") and "yes" or "no",
		syncState.hasSyncedZone and "yes" or "no",
		numW, maxW,
		(collapsedCount and collapsedCount > 0) and ("; collapsed headers: " .. collapsedCount) or ""))
	ns.Print(("this zone: %s (subzone: %s; maps: %s)"):format(
		#list > 0 and table.concat(list, ", ") or "(none)",
		subTxt,
		#mapList > 0 and table.concat(mapList, ", ") or "none"))
	local mine = {}
	for _, q in ipairs(all) do if here[q] and not isDung[q] and not isReady[q] then mine[#mine + 1] = ns.QuestTitle(q) or tostring(q) end end
	ns.Print(("your log: %d quests, %d for this zone%s; %d dungeon; %d ready to turn in"):format(#all, #mine,
		#mine > 0 and (": " .. table.concat(mine, ", ")) or "", #dung, #ready))
	for _, q in ipairs(all) do
		local watched = Watched(q)
		if watched or not isReady[q] then
			local qMap = ns.QuestUiMapID and ns.QuestUiMapID(q, true) or 0
			local qMapInfo = qMap ~= 0 and C_Map.GetMapInfo(qMap) or nil
			local qMapLabel = (qMapInfo and type(qMapInfo.name) == "string" and not issecretvalue(qMapInfo.name) and qMapInfo.name ~= "")
				and (qMap .. " " .. qMapInfo.name) or tostring(qMap)
			ns.Print(("  %s: %s (#%d) - here=%s (%s), hdr=%s, dung=%s, pinned=%s, ready=%s, manual=%s, map=%s"):format(
				watched and "watched" or "unwatched",
				ns.QuestTitle(q) or "?", q, here[q] and "yes" or "no", reasons[q] or "?",
				headerOf[q] or lastHeaderOf[q] or "-",
				isDung[q] and "yes" or "no", pinned[q] and "yes" or "no",
				isReady[q] and "yes" or "no",
				syncState.manualUnwatched[q] and "yes" or "no", qMapLabel))
		end
	end
end
