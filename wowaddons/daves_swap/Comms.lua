-- daves_swap / Comms.lua
-- Forever-native addon messaging ("DavesSwap" + optional rule-compliant
-- "LayerSwap" peer interop), wire format/parsing, public channel helpers,
-- restricted chat-box prefill, and optional chat spam filtering.

local _, ns = ...

local NATIVE_PREFIX = "DavesSwap"
local INTEROP_PREFIX = "LayerSwap"
local INTEROP_RULES_VER = 3
local LAYER_CHANNEL = "layer"

local BOX_ECHO_WAIT = 3
local BOX_MAX_TTL = 300

local REQUEST_WORDS = {
	inv = true, invite = true, hop = true, swap = true, switch = true,
	change = true, pls = true, plz = true, please = true, need = true, lf = true,
}
local BLOCK_WORDS = {
	wts = true, wtb = true, wtt = true, lfm = true, lfg = true, guild = true,
	raid = true, enchant = true, enchanting = true, recruiting = true,
	selling = true, buying = true, worldbuffs = true, autoinv = true,
}
local BLOCK_PHRASES = { "what layer", "which layer", "how many layer", "auto inv", "pst for" }

local state = {
	interopBlockedByAddon = false,
	fromFull = {},
	boxPending = nil,
	boxSeq = 0,
	boxTicker = nil,
}

---------------------------------------------------------------------------
-- Capability & Interop Queries
---------------------------------------------------------------------------
function ns.IsAddonChatRestricted()
	if C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted then
		local v = C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()
		if v ~= nil and not issecretvalue(v) then
			return v == true
		end
	end
	return false
end

function ns.IsLayerSwapInteropActive()
	if state.interopBlockedByAddon then return false end
	return ns.db == nil or ns.db.layerSwapInterop ~= false
end

function ns.GetPendingBoxAsk()
	return state.boxPending
end

function ns.GetFullSender(baseName)
	return state.fromFull[baseName] or baseName
end

---------------------------------------------------------------------------
-- Safe Addon Message Sending (Forever lockdown-guarded, zero monkey-patching)
---------------------------------------------------------------------------
local function SafeSendAddon(prefix, payload, chatType, target)
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false, -1 end
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
		return false, 11
	end
	if chatType == "GUILD" and not IsInGuild() then return false, 10 end
	if chatType == "CHANNEL" and (not target or target == 0) then return false, 7 end
	local ok, res = pcall(C_ChatInfo.SendAddonMessage, prefix, payload, chatType, target)
	if not ok then return false, tostring(res) end
	if res == nil or issecretvalue(res) then return false, "secret" end
	return res == 0, res
end

function ns.SendNativeMessage(payload, chatType, target)
	return SafeSendAddon(NATIVE_PREFIX, payload, chatType, target)
end

function ns.SendInteropMessage(payload, chatType, target)
	if not ns.IsLayerSwapInteropActive() then return false, -1 end
	return SafeSendAddon(INTEROP_PREFIX, payload, chatType, target)
end

---------------------------------------------------------------------------
-- Public Channel Helpers
---------------------------------------------------------------------------
function ns.GetGeneralChannelID()
	if C_ChatInfo and C_ChatInfo.GetGeneralChannelLocalID then
		local id = C_ChatInfo.GetGeneralChannelLocalID()
		if id ~= nil and not issecretvalue(id) and type(id) == "number" and id > 0 then
			return id
		end
	end
	if C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier then
		local maxCh = (Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatChannels) or 20
		for i = 1, maxCh do
			local id, name = GetChannelName(i)
			if id ~= nil and not issecretvalue(id) and type(id) == "number" and id > 0
				and name ~= nil and not issecretvalue(name) and type(name) == "string" then
				local info = C_ChatInfo.GetChannelInfoFromIdentifier(name)
				if type(info) == "table" and info.zoneChannelID ~= nil and not issecretvalue(info.zoneChannelID)
					and info.zoneChannelID == 1 then
					return id
				end
			end
		end
	end
	return nil
end

function ns.GetLayerChannelID()
	local id = GetChannelName(LAYER_CHANNEL)
	if id ~= nil and not issecretvalue(id) and type(id) == "number" and id > 0 then
		return id
	end
	return nil
end

function ns.JoinLayerChannel()
	if ns.GetLayerChannelID() then return true end
	if JoinPermanentChannel then
		pcall(JoinPermanentChannel, LAYER_CHANNEL)
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Wire Message Formatting & Parsing
---------------------------------------------------------------------------
function ns.BuildInteropAskText(wantLayer)
	local zone = ns.GetZoneMapID("player")
	local cur = ns.GetCurrentLayer()
	local parts = { "<LS" }
	if zone then parts[#parts + 1] = tostring(zone) end
	if wantLayer then
		parts[#parts + 1] = "want " .. wantLayer
	elseif cur then
		parts[#parts + 1] = "not " .. cur
	end
	if zone then
		parts[#parts + 1] = "r" .. INTEROP_RULES_VER
		local fx, fy = ns.GetPlayerMapFraction(zone)
		if fx and fy then
			parts[#parts + 1] = ("%.1f,%.1f"):format(fx * 100, fy * 100)
		end
	end
	return "inv layer " .. table.concat(parts, " ") .. ">"
end

function ns.BuildNativeAskPayload(wantLayer)
	local zone = ns.GetZoneMapID("player") or 0
	local cur = ns.GetCurrentLayer() or "-"
	local fx, fy = ns.GetPlayerMapFraction(zone > 0 and zone or nil)
	local coord = (fx and fy) and ("%.1f,%.1f"):format(fx * 100, fy * 100) or "-"
	return ("DS1|ASK|%d|%s|%s|%s"):format(zone, cur, wantLayer or "-", coord)
end

function ns.ParseInteropTag(msg)
	if msg == nil or issecretvalue(msg) or type(msg) ~= "string" then return nil end
	local body = msg:match("<LS([^<>]*)>")
	if not body then return nil end
	local zone = body:match("^%s*(%d+)%s") or body:match("^%s*(%d+)%s*$")
	local want = body:match("want%s+(%d+%-%d+)")
	local avoid = body:match("not%s+(%d+%-%d+)")
	local rules = tonumber((" " .. body .. " "):match("%sr(%d+)%s"))
	local px, py = body:match("(%d+%.?%d*),(%d+%.?%d*)%s*$")
	local fx, fy
	if px and py then
		local nx, ny = tonumber(px), tonumber(py)
		if nx and ny and nx >= 0 and nx <= 100 and ny >= 0 and ny <= 100 then
			fx, fy = nx / 100, ny / 100
		end
	end
	return {
		zone = zone and tonumber(zone) or nil,
		want = want,
		avoid = avoid,
		rules = rules,
		fx = fx,
		fy = fy,
	}
end

function ns.IsChatLayerRequest(msg, source)
	if msg == nil or issecretvalue(msg) or type(msg) ~= "string" then return false end
	local lower = msg:lower()
	local words = {}
	local wordCount = 0
	for w in lower:gmatch("%a+") do
		words[w] = true
		wordCount = wordCount + 1
	end
	for w in pairs(words) do
		if BLOCK_WORDS[w] then return false end
	end
	for i = 1, #BLOCK_PHRASES do
		if lower:find(BLOCK_PHRASES[i], 1, true) then return false end
	end
	local saysLayer = words.layer or words.layers
	local hasAsk = false
	for w in pairs(words) do
		if REQUEST_WORDS[w] then
			hasAsk = true
			break
		end
	end
	if source == "general" or source == "guild" or source == "whisper" then
		return saysLayer == true and hasAsk and wordCount <= 12
	end
	return saysLayer == true or words.inv == true or words.invite == true
end

---------------------------------------------------------------------------
-- Restricted Chat-Box Prefill (Guild / General / Layer Channel)
---------------------------------------------------------------------------
local function ActiveEditBox()
	if ChatFrameUtil and ChatFrameUtil.GetActiveWindow then
		local box = ChatFrameUtil.GetActiveWindow()
		if type(box) == "table" then return box end
	end
	if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.editBox) == "table" then
		return DEFAULT_CHAT_FRAME.editBox
	end
	return _G.ChatFrame1EditBox
end

local function ReadEditBoxText()
	local box = ActiveEditBox()
	if not (box and box.GetText) then return nil end
	local text = box:GetText()
	if text == nil or issecretvalue(text) or type(text) ~= "string" then return nil end
	return text
end

function ns.DropBoxAsk(reason, userNotice)
	local p = state.boxPending
	if not p then return end
	state.boxPending = nil
	if state.boxTicker then
		state.boxTicker:Cancel()
		state.boxTicker = nil
	end
	local s = ReadEditBoxText()
	if s and s:find(p.body, 1, true) then
		local box = ActiveEditBox()
		if box and box.SetText then pcall(box.SetText, box, "") end
	end
	ns.Log("box", "Dropped: " .. tostring(reason or ""))
	if userNotice and ns.SetSwapNotice then
		ns.SetSwapNotice(userNotice, 12)
	end
	ns.NotifyUI()
end

local function TickBoxAsk()
	local p = state.boxPending
	if not p then
		if state.boxTicker then
			state.boxTicker:Cancel()
			state.boxTicker = nil
		end
		return
	end
	local now = GetTime()
	local s = ReadEditBoxText()
	if s == nil then
		if (now - p.at) > BOX_MAX_TTL then
			ns.DropBoxAsk("timeout", "Request timed out - click Swap Layer again.")
		end
		return
	end
	if s:find(p.body, 1, true) then
		p.seen = true
		p.goneAt = nil
		return
	end
	if not p.seen then
		if (now - p.at) >= 2 then
			ns.DropBoxAsk("not_opened", "Could not open chat box - try again.")
		end
		return
	end
	p.goneAt = p.goneAt or now
	if (now - p.goneAt) >= BOX_ECHO_WAIT then
		ns.DropBoxAsk("cancelled", "Request cancelled.")
	end
end

function ns.OpenChatBoxAsk(where, channelID, wantLayer)
	local body = ns.BuildInteropAskText(wantLayer)
	local prefix = (where == "guild") and (SLASH_GUILD1 or "/g") or ("/" .. tostring(channelID))
	local fullLine = prefix .. " " .. body

	local lockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
	if not ns.IsAddonChatRestricted() and not lockdown and C_ChatInfo and C_ChatInfo.SendChatMessage then
		local chatType = (where == "guild") and "GUILD" or "CHANNEL"
		local ok = pcall(C_ChatInfo.SendChatMessage, body, chatType, nil, channelID)
		if ok then
			ns.SendNativeMessage(ns.BuildNativeAskPayload(wantLayer), chatType, channelID)
			return "sent"
		end
	end

	state.boxSeq = state.boxSeq + 1
	local seq = state.boxSeq
	state.boxPending = {
		id = seq,
		where = where,
		channelID = channelID,
		body = body,
		want = wantLayer,
		from = ns.GetCurrentLayer(),
		at = GetTime(),
	}

	C_Timer.After(0, function()
		if not (state.boxPending and state.boxPending.id == seq) then return end
		if ChatFrameUtil and ChatFrameUtil.OpenChat then
			pcall(ChatFrameUtil.OpenChat, fullLine, DEFAULT_CHAT_FRAME)
		end
	end)
	if not state.boxTicker then
		state.boxTicker = C_Timer.NewTicker(1, TickBoxAsk)
	end
	ns.NotifyUI()
	return "box"
end

function ns.NotifyOwnChatEcho(where, msg)
	local p = state.boxPending
	local tag = ns.ParseInteropTag(msg)
	if not (tag or (p and p.where == where)) then return end
	local want = (p and p.want) or (tag and tag.want) or nil
	local from = (p and p.from) or ns.GetCurrentLayer()
	if p then
		state.boxPending = nil
		if state.boxTicker then
			state.boxTicker:Cancel()
			state.boxTicker = nil
		end
	end
	if ns.OnPublicAskEchoed then
		ns.OnPublicAskEchoed(where, from, want)
	end
	ns.NotifyUI()
end

---------------------------------------------------------------------------
-- Incoming Addon Message Dispatcher ("DavesSwap" & "LayerSwap" peer interop)
---------------------------------------------------------------------------
function ns:CHAT_MSG_ADDON(prefix, text, distribution, sender)
	if prefix == nil or issecretvalue(prefix) or type(prefix) ~= "string" then return end
	if text == nil or issecretvalue(text) or type(text) ~= "string" then return end
	if sender == nil or issecretvalue(sender) or type(sender) ~= "string" then return end
	if distribution == nil or issecretvalue(distribution) or type(distribution) ~= "string" then return end

	local base = ns.BaseName(sender)
	local myBase = ns.BaseName(ns.PlayerFullName())
	if not base or base == myBase then return end

	if prefix == NATIVE_PREFIX then
		local ver, cmd, a1, a2, a3, a4 = strsplit("|", text)
		if ver ~= "DS1" then return end
		state.fromFull[base] = sender
		if cmd == "ASK" then
			local fx, fy
			if a4 and a4 ~= "-" then
				local px, py = a4:match("^(%d+%.?%d*),(%d+%.?%d*)$")
				if px and py then fx, fy = tonumber(px) / 100, tonumber(py) / 100 end
			end
			if ns.OnIncomingSwapRequest then
				ns.OnIncomingSwapRequest({
					sender = base,
					fullSender = sender,
					source = (distribution == "GUILD") and "guild" or (distribution == "WHISPER") and "direct" or "channel",
					protocol = "native",
					zoneMapID = tonumber(a1),
					avoid = (a2 ~= "-" and a2 ~= "") and a2 or nil,
					want = (a3 ~= "-" and a3 ~= "") and a3 or nil,
					fx = fx,
					fy = fy,
					rules = INTEROP_RULES_VER,
				})
			end
		elseif cmd == "HEARD" then
			local layer = (a1 ~= "-" and a1 ~= "") and a1 or nil
			local z = (a2 ~= "-" and a2 ~= "") and tonumber(a2) or nil
			local mark = a3 or "-"
			ns.RememberHost(base, layer, z, mark == "h" or mark == "s", mark)
			if ns.OnPeerHeardReply then
				ns.OnPeerHeardReply(base, layer, z, mark)
			end
		elseif cmd == "SAME" then
			ns.RememberHost(base, ns.GetCurrentLayer(), ns.GetZoneMapID("player"), true, "s")
			if ns.OnPeerSameReply then
				ns.OnPeerSameReply(base)
			end
		elseif cmd == "CLAIM" and a1 and a1 ~= "" then
			if ns.OnPeerClaim then
				ns.OnPeerClaim(a1, base)
			end
		end
		return
	end

	if prefix == INTEROP_PREFIX and ns.IsLayerSwapInteropActive() then
		state.fromFull[base] = sender
		if distribution == "WHISPER" and text:find("^inv layer") then
			local tag = ns.ParseInteropTag(text)
			if ns.OnIncomingSwapRequest then
				ns.OnIncomingSwapRequest({
					sender = base,
					fullSender = sender,
					source = "direct",
					protocol = "interop",
					zoneMapID = tag and tag.zone or nil,
					avoid = tag and tag.avoid or nil,
					want = tag and tag.want or nil,
					fx = tag and tag.fx or nil,
					fy = tag and tag.fy or nil,
					rules = tag and tag.rules or 0,
				})
			end
			return
		end
		local claimTarget = text:match("^claim (.+)$")
		if claimTarget then
			if ns.OnPeerClaim then ns.OnPeerClaim(claimTarget, base) end
			return
		end
		local target, layer, z, mark = text:match("^heard (.-)|([^|]*)|([^|]*)|([^|]*)$")
		if target and ns.BaseName(target) == myBase then
			local lyr = (layer ~= "-" and layer ~= "") and layer or nil
			local zId = (z ~= "-" and z ~= "") and tonumber(z) or nil
			ns.RememberHost(base, lyr, zId, mark == "h" or mark == "s", mark)
			if ns.OnPeerHeardReply then
				ns.OnPeerHeardReply(base, lyr, zId, mark)
			end
			return
		end
		if text == "same" then
			ns.RememberHost(base, ns.GetCurrentLayer(), ns.GetZoneMapID("player"), true, "s")
			if ns.OnPeerSameReply then ns.OnPeerSameReply(base) end
		end
	end
end

---------------------------------------------------------------------------
-- Channel Spam Filter & Initialization
---------------------------------------------------------------------------
local function FilterChannelSwapSpam(_, _, msg, author)
	if not (ns.db and ns.db.hideSwapChat) then return false end
	if msg == nil or issecretvalue(msg) or type(msg) ~= "string" then return false end
	if not msg:match("<LS[^<>]*>%s*$") then return false end
	if author ~= nil and not issecretvalue(author) and type(author) == "string" then
		if ns.BaseName(author) == ns.BaseName(ns.PlayerFullName()) then
			return false
		end
	end
	return true
end

function ns.InitComms()
	ns.events:RegisterEvent("CHAT_MSG_ADDON")

	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(NATIVE_PREFIX)
	end

	if ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter then
		ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_CHANNEL", FilterChannelSwapSpam)
	end

	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("ChatFrame.OnEditBoxPreSendText", function(_, box)
			local p = state.boxPending
			if not (p and box and box.GetText) then return end
			local s = box:GetText()
			if s ~= nil and not issecretvalue(s) and type(s) == "string" and s:find(p.body, 1, true) then
				p.seen = true
				if p.where == "guild" and not p.nativeSent then
					p.nativeSent = true
					ns.SendNativeMessage(ns.BuildNativeAskPayload(p.want), "GUILD")
				end
			end
		end, ns.ADDON)
	end

	if ns.InitWhoSearch then ns.InitWhoSearch() end
end

function ns.OnCommsLogin()
	-- Never conflict with LayerSwap's Send.guard() if LayerSwap is also enabled.
	state.interopBlockedByAddon = C_AddOns.IsAddOnLoaded("LayerSwap") == true
	if ns.IsLayerSwapInteropActive() and C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(INTEROP_PREFIX)
	end
	if ns.OnWhoSearchLogin then ns.OnWhoSearchLogin() end
end

function ns.OnCommsLogout()
	if ns.OnWhoSearchLogout then ns.OnWhoSearchLogout() end
	if state.boxTicker then
		state.boxTicker:Cancel()
		state.boxTicker = nil
	end
end
