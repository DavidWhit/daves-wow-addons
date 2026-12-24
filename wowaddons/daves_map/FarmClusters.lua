-- daves_map / FarmClusters.lua
-- Taint-free painted farming node cluster overlay (`DAVES_MAP_DATA.gatherClusters`):
-- draws soft, organic hand-tinted watercolor heat-cloud regions over known high-density
-- Mining ore veins, Herbalism herb pockets, and Fishing pool hotspots on both OpenMap's
-- seamless stitched world map and standard non-stitched Blizzard maps.
--
-- Strictly click-through (`EnableMouse(false)`) and layered above terrain / unexplored
-- shading yet below map pins so icons, drag-panning, and wheel-zooming stay unobstructed.
-- Hovering a painted region highlights its cartographer's dashed contour and shows a
-- breakdown tooltip; Shift/Ctrl-click drops a user waypoint at the cluster center.

local _, ns = ...

local ZONE_ASPECT = 1.5
local FILL_MARGIN = 1.18
local HIT_MARGIN = 1.05
local VIEW_PAD = 2.15

local SKILL_META = {
	m = {
		name = "Mining",
		unit = "vein spots",
		spell = 2575,
		fallback = 136248,
		hex = "ffe6b36a",
		fill = { 0.96, 0.72, 0.22 },
		ring = { 1.00, 0.86, 0.42 },
	},
	h = {
		name = "Herbalism",
		unit = "herb spots",
		spell = 2366,
		fallback = 136246,
		hex = "ff78d97c",
		fill = { 0.24, 0.90, 0.48 },
		ring = { 0.56, 1.00, 0.70 },
	},
	f = {
		name = "Fishing",
		unit = "pool spots",
		spell = 7620,
		fallback = 136245,
		hex = "ff70c4f0",
		fill = { 0.30, 0.78, 1.00 },
		ring = { 0.62, 0.92, 1.00 },
	},
}

local TIER_LABEL = {
	[1] = "Good Farming Cluster",
	[2] = "Rich Farming Cluster",
	[3] = "Prime Farming Hotspot",
}

local TIER_ALPHA = {
	[1] = 0.42,
	[2] = 0.50,
	[3] = 0.58,
}

local state = {
	frame = nil,
	tipAnchor = nil,
	fills = {},
	rings = {},
	nFills = 0,
	nRings = 0,
	drawn = {},        -- active rendered clusters for fast hover hit-testing & alpha rescaling
	nDrawn = 0,
	uvCache = {},      -- [mapID] = { l, r, t, b } or false (stitched world UV rect)
	zoneNames = {},    -- [mapID] = name
	iconMarkup = {},   -- [skill] = "|T...|t"
	hoverIdx = nil,    -- index into state.drawn (1..nDrawn)
	hoverCX = nil,
	hoverCY = nil,
	baseCanvasLvl = 3,
	curMap = nil,
	curW = 0,
	curH = 0,
	curLod = 0,
	clickHooked = false,
}

---------------------------------------------------------------------------
-- Pure Helpers & Caching
---------------------------------------------------------------------------
local function SafeNum(v)
	return (type(v) == "number" and not issecretvalue(v) and v == v and math.abs(v) < math.huge) and v or nil
end

local function DisablePixelSnap(t)
	if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
	if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
end

local function ZoneDisplayName(mapID)
	local cached = state.zoneNames[mapID]
	if cached ~= nil then return cached or nil end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	local nm = info and info.name
	if type(nm) == "string" and not issecretvalue(nm) and nm ~= "" then
		state.zoneNames[mapID] = nm
		return nm
	end
	state.zoneNames[mapID] = false
	return nil
end

local function SkillIconMarkup(skill)
	local cached = state.iconMarkup[skill]
	if cached then return cached end
	local meta = SKILL_META[skill] or SKILL_META.m
	local tex = nil
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, t = pcall(C_Spell.GetSpellTexture, meta.spell)
		if ok and t and not issecretvalue(t) then tex = t end
	end
	local m = ("|T%s:13:13:0:0:64:64:5:59:5:59|t"):format(tostring(tex or meta.fallback))
	state.iconMarkup[skill] = m
	return m
end

local function ClusterMatchesMaterial(cl, matName)
	local mats = cl.m
	if not mats then return false end
	for k = 1, #mats do
		if mats[k] == matName then return true end
	end
	return false
end

local function ActiveFilterContext()
	local db = ns.db
	if not (db and db.enabled and db.farmClusters == true) then
		return false, nil, nil, nil
	end
	if ns.IsSearchActive and ns.IsSearchActive() then
		return false, nil, nil, nil
	end
	if ns.IsDungeonViewShown and ns.IsDungeonViewShown() then
		return false, nil, nil, nil
	end

	-- When actively browsing the Gathering tab, filter cleanly to the chosen material or skill.
	if db.panelTab == "gather" then
		local q = ns.GatherSearchText and ns.GatherSearchText() or ""
		if q == "" then
			if ns.GatherSelectState then
				local _, _, selEntry = ns.GatherSelectState()
				if selEntry and selEntry.name and SKILL_META[selEntry.subKind] then
					return true, selEntry.subKind, selEntry.name, nil
				end
			end
			local sk = ns.GatherSkill and ns.GatherSkill() or nil
			if sk and SKILL_META[sk] then
				return true, sk, nil, nil
			end
			if sk == "s" then
				-- Skinning has no static world nodes; avoid painting unrelated ore/herb/fishing clusters.
				return false, nil, nil, nil
			end
		end
		return true, nil, nil, nil
	end

	-- Outside the Gathering tab, respect "Only my gathering professions" if enabled.
	if db.mapBannerMyProfOnly == true and ns.PlayerGatherProfessions then
		local profs = ns.PlayerGatherProfessions()
		return true, nil, nil, profs
	end
	return true, nil, nil, nil
end

local function ClusterLodAlpha(seamless, curMap, lodZoom, hasFocusedMat)
	local lz = SafeNum(lodZoom) or 0
	if not seamless then
		local info = curMap and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(curMap)
		local mtype = info and info.mapType or Enum.UIMapType.Zone
		if mtype <= Enum.UIMapType.World then
			return hasFocusedMat and 0.65 or 0
		elseif mtype == Enum.UIMapType.Continent then
			return hasFocusedMat and 0.92 or 0.72
		end
		return 1.0
	end
	local z0 = hasFocusedMat and 1.35 or 2.0
	local z1 = hasFocusedMat and 2.20 or 3.4
	if lz <= z0 then return 0 end
	local a = 1.0
	if lz < z1 then
		local u = (lz - z0) / (z1 - z0)
		a = u * u * (3 - 2 * u)
	elseif lz > 20 then
		-- Gently soften at deep street zoom so tiny street details remain crisp
		local u = math.min(1, (lz - 20) / 16)
		a = 1.0 - 0.32 * u
	end
	return math.floor(a * 100 + 0.5) / 100
end

local function FillTexture(n)
	local t = state.fills[n]
	if not t then
		t = state.frame:CreateTexture(nil, "ARTWORK", nil, 0)
		DisablePixelSnap(t)
		t:SetTexture(ns.MEDIA .. "cluster_fill")
		state.fills[n] = t
	end
	return t
end

local function RingTexture(n)
	local t = state.rings[n]
	if not t then
		t = state.frame:CreateTexture(nil, "ARTWORK", nil, 2)
		DisablePixelSnap(t)
		t:SetTexture(ns.MEDIA .. "cluster_ring")
		t:SetBlendMode("ADD")
		state.rings[n] = t
	end
	return t
end

local function SyncClusterLevel()
	if not (state.frame and WorldMapFrame) then return end
	local ovLvl = ns.OverlayLevel and ns.OverlayLevel() or 2000
	local want
	local _, S = ns.StitchWorld()
	if S and (not S.IsShownNow or S.IsShownNow()) then
		local liveArt = (S.LiveArtTop and SafeNum(S.LiveArtTop())) or SafeNum(S.artTop) or 0
		local pr = S.PinRoot and S.PinRoot()
		local prLvl = (pr and pr.GetFrameLevel) and SafeNum(pr:GetFrameLevel()) or nil
		local cap = prLvl and math.min(prLvl - 1, ovLvl - 2) or (ovLvl - 2)
		want = math.max(1, math.min(liveArt + 2, cap))
	else
		local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
		local cLvl = (canvas and canvas.GetFrameLevel) and SafeNum(canvas:GetFrameLevel()) or 3
		local base = state.baseCanvasLvl or 3
		local shift = (cLvl > base) and (cLvl - base) or 0
		local levels = WorldMapFrame.GetPinFrameLevelsManager and WorldMapFrame:GetPinFrameLevelsManager()
		local hiLvl = levels and levels.GetValidFrameLevel and SafeNum(levels:GetValidFrameLevel("PIN_FRAME_LEVEL_MAP_HIGHLIGHT")) or (cLvl + 2)
		want = math.max(cLvl + 2, math.min(hiLvl + shift, ovLvl - 3))
	end
	local cur = SafeNum(state.frame:GetFrameLevel())
	if cur ~= want then
		state.frame:SetFrameLevel(want)
	end
end
ns.SyncFarmClusterLevel = SyncClusterLevel

---------------------------------------------------------------------------
-- Hover Highlight, Tooltip & Shift/Ctrl-Click Waypoint
---------------------------------------------------------------------------
local function HideClusterTooltip()
	if state.tipAnchor and GameTooltip and GameTooltip:GetOwner() == state.tipAnchor then
		GameTooltip:Hide()
	end
end

local function HideHoverRings()
	for n = 1, state.nRings do
		state.rings[n]:Hide()
	end
	state.nRings = 0
end

local function ApplyClusterAlpha(rec, isHover)
	local base = rec.baseAlpha
	local a = math.min(0.88, (isHover and (base + 0.16) or base) * state.curLod)
	for k = rec.texStart, rec.texEnd do
		state.fills[k]:SetAlpha(a)
	end
end

local function ShowClusterTooltip(rec, anchorX, anchorY)
	if not (state.tipAnchor and rec) then return end
	local cl = rec.cl
	local meta = SKILL_META[cl.s] or SKILL_META.m
	local ax = anchorX or rec.cx
	local ay = anchorY or rec.cy
	state.tipAnchor:ClearAllPoints()
	state.tipAnchor:SetPoint("CENTER", state.frame, "TOPLEFT", ax * state.curW, -ay * state.curH)
	GameTooltip:SetOwner(state.tipAnchor, "ANCHOR_RIGHT")
	local heading = ("%s |c%s%s Node Cluster|r"):format(SkillIconMarkup(cl.s), meta.hex, meta.name)
	local zName = ZoneDisplayName(rec.mapID) or ""
	GameTooltip:AddDoubleLine(heading, zName, 1, 1, 1, 0.72, 0.74, 0.78)

	local tierText = TIER_LABEL[cl.d] or TIER_LABEL[2]
	local countText = ("%d %s"):format(cl.n or 0, meta.unit)
	if cl.d == 3 then
		GameTooltip:AddDoubleLine(tierText, countText, 1.0, 0.84, 0.28, 0.92, 0.94, 0.96)
	else
		GameTooltip:AddDoubleLine(tierText, countText, 0.78, 0.88, 0.78, 0.86, 0.88, 0.92)
	end

	if cl.m and #cl.m > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Known Nodes:", 1, 0.82, 0.2)
		GameTooltip:AddLine(table.concat(cl.m, ", "), 0.94, 0.96, 0.98, true)
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Shift/Ctrl-click: set waypoint at cluster center", 0.5, 0.8, 1)
	GameTooltip:Show()
end

local function SetHoverCluster(idx, cx, cy)
	if idx == state.hoverIdx then return end
	local prev = state.hoverIdx
	state.hoverIdx = idx
	if prev and prev <= state.nDrawn and state.drawn[prev] then
		ApplyClusterAlpha(state.drawn[prev], false)
	end
	HideHoverRings()
	if not idx or idx > state.nDrawn or not state.drawn[idx] then
		state.hoverCX, state.hoverCY = nil, nil
		HideClusterTooltip()
		return
	end
	state.hoverCX, state.hoverCY = cx, cy
	local rec = state.drawn[idx]
	local meta = SKILL_META[rec.cl.s] or SKILL_META.m
	ApplyClusterAlpha(rec, true)
	local nR = 0
	for k = 1, rec.nLobes do
		local lx = rec.lx[k]
		local ly = rec.ly[k]
		local lw = rec.lw[k]
		local lh = rec.lh[k]
		nR = nR + 1
		local r = RingTexture(nR)
		r:ClearAllPoints()
		r:SetPoint("CENTER", state.frame, "TOPLEFT", lx * state.curW, -ly * state.curH)
		r:SetSize(lw, lh)
		r:SetVertexColor(meta.ring[1], meta.ring[2], meta.ring[3])
		r:SetAlpha(math.min(0.92, 0.86 * math.max(0.45, state.curLod)))
		r:Show()
	end
	state.nRings = nR
	ShowClusterTooltip(rec, cx, cy)
end

local function ClusterAt(cx, cy)
	if state.nDrawn == 0 or state.curLod < 0.20 or state.curW <= 0 or state.curH <= 0 then
		return nil
	end
	local px, py = cx * state.curW, cy * state.curH
	local best, bestScore = nil, nil
	for i = state.nDrawn, 1, -1 do
		local rec = state.drawn[i]
		for k = 1, rec.nLobes do
			local rx = rec.lw[k] * 0.5 * (HIT_MARGIN / FILL_MARGIN)
			local ry = rec.lh[k] * 0.5 * (HIT_MARGIN / FILL_MARGIN)
			if rx > 0.001 and ry > 0.001 then
				local dx = (rec.lx[k] * state.curW - px) / rx
				local dy = (rec.ly[k] * state.curH - py) / ry
				local d2 = dx * dx + dy * dy
				if d2 <= 1.0 then
					if not bestScore or d2 < bestScore then
						best, bestScore = i, d2
					end
				end
			end
		end
	end
	return best
end

function ns.UpdateFarmClusterHover(cx, cy, pinHovered)
	if not (state.frame and state.frame:IsShown()) or pinHovered or not cx or not cy then
		if state.hoverIdx then SetHoverCluster(nil) end
		return
	end
	SetHoverCluster(ClusterAt(cx, cy), cx, cy)
end

local function OnClusterCanvasClick(_, button)
	if button ~= "LeftButton" then return false end
	if not (IsShiftKeyDown() or IsControlKeyDown()) then return false end
	if not (state.hoverIdx and state.hoverIdx <= state.nDrawn and state.drawn[state.hoverIdx]) then return false end
	local rec = state.drawn[state.hoverIdx]
	local cl = rec.cl
	if not (rec.mapID and rec.zoneCX and rec.zoneCY and ns.PlaceUserWaypoint) then return false end
	if ns.PlaceUserWaypoint(rec.mapID, rec.zoneCX, rec.zoneCY) then
		if ns.DisarmPinMode then ns.DisarmPinMode() end
		ns.Sound("UI_MAP_WAYPOINT_CLICK_TO_PLACE", true)
		local meta = SKILL_META[cl.s] or SKILL_META.m
		local zName = ZoneDisplayName(rec.mapID) or "?"
		local topMat = (cl.m and cl.m[1]) and (" - " .. cl.m[1]) or ""
		ns.Print(("waypoint: %s cluster%s (%s %.1f, %.1f)."):format(
			meta.name, topMat, zName, rec.zoneCX * 100, rec.zoneCY * 100))
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Canvas Rebuild, Zoom Rescale & Public Controller Toggle
---------------------------------------------------------------------------
local function HideAll()
	if state.hoverIdx then SetHoverCluster(nil) end
	for n = 1, state.nFills do state.fills[n]:Hide() end
	state.nFills = 0
	state.nDrawn = 0
	if state.frame then state.frame:Hide() end
end

local function ZoneUVRect(S, mapID)
	local r = state.uvCache[mapID]
	if r ~= nil then return r or nil end
	local l, rx, t, b = S.Rect(mapID)
	if l and rx and t and b and rx > l and b > t then
		r = { l, rx, t, b }
	else
		r = false
	end
	state.uvCache[mapID] = r
	return r or nil
end

function ns.RebuildFarmClusters(curMap, curW, curH, seamless, lodZoom)
	if not state.frame then return end
	local D = ns.DATA
	local clustersByMap = D and D.gatherClusters
	local active, skillFilter, matFilter, profs = ActiveFilterContext()
	if not (active and clustersByMap and curMap and curW and curH and curW > 0 and curH > 0) then
		HideAll()
		return
	end

	local hasFocusedMat = matFilter ~= nil
	local lodA = ClusterLodAlpha(seamless, curMap, lodZoom, hasFocusedMat)
	local prevMap = state.curMap
	state.curMap, state.curW, state.curH, state.curLod = curMap, curW, curH, lodA
	if lodA <= 0 then
		HideAll()
		return
	end

	SyncClusterLevel()
	state.frame:Show()

	local stitch, S = nil, nil
	local w1, w2, w3, w4 = nil, nil, nil, nil
	if seamless then
		stitch, S = ns.StitchWorld()
		if stitch and S and stitch.ViewNow and stitch.ViewHalfExtents then
			local u, v, zoom = stitch.ViewNow()
			if SafeNum(u) and SafeNum(v) and SafeNum(zoom) and zoom > 0 then
				local hu, hv = stitch.ViewHalfExtents(zoom)
				if SafeNum(hu) and SafeNum(hv) and hu > 0 and hv > 0 then
					w1, w2 = u - hu * VIEW_PAD, u + hu * VIEW_PAD
					w3, w4 = v - hv * VIEW_PAD, v + hv * VIEW_PAD
				end
			end
		end
		if not w1 then
			HideAll()
			return
		end
	end

	local curInfo = (not seamless) and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(curMap) or nil
	local wideMap = curInfo and curInfo.mapType and curInfo.mapType < Enum.UIMapType.Zone or false

	local prevHoverCl = (state.hoverIdx and state.drawn[state.hoverIdx]) and state.drawn[state.hoverIdx].cl or nil
	local newHoverIdx = nil
	local nFills, nDrawn = 0, 0

	local function EmitZoneClusters(zMap, clist, zRect)
		for ci = 1, #clist do
			local cl = clist[ci]
			local sk = cl.s
			local ok = SKILL_META[sk] ~= nil
			if ok and skillFilter and sk ~= skillFilter then ok = false end
			if ok and matFilter and not ClusterMatchesMaterial(cl, matFilter) then ok = false end
			if ok and profs and not profs[sk] then ok = false end

			local b = ok and cl.b or nil
			if b and #b >= 3 then
				local meta = SKILL_META[sk]
				local baseAlpha = TIER_ALPHA[cl.d] or 0.48
				if hasFocusedMat then
					baseAlpha = math.min(0.68, baseAlpha + 0.12)
				end
				local drawAlpha = math.min(0.85, baseAlpha * lodA)

				local texStart = nFills + 1
				local rec = state.drawn[nDrawn + 1]
				if not rec then
					rec = { lx = {}, ly = {}, lw = {}, lh = {} }
					state.drawn[nDrawn + 1] = rec
				end
				local nLobes = 0
				local sumX, sumY, sumZX, sumZY = 0, 0, 0, 0

				for k = 1, #b, 3 do
					local zx, zy, zr = b[k], b[k + 1], b[k + 2]
					local cx, cy, wPx, hPx = nil, nil, nil, nil
					if seamless and zRect then
						local rw = zRect[2] - zRect[1]
						local rh = zRect[4] - zRect[3]
						local u = zRect[1] + zx * rw
						local v = zRect[3] + zy * rh
						local ru = (zr / ZONE_ASPECT) * rw
						local rv = zr * rh
						if (u + ru) >= w1 and (u - ru) <= w2 and (v + rv) >= w3 and (v - rv) <= w4 then
							local x0, y0 = stitch.FromWorld(curMap, u, v)
							local x1, y1 = stitch.FromWorld(curMap, u + ru, v + rv)
							if SafeNum(x0) and SafeNum(y0) and SafeNum(x1) and SafeNum(y1) then
								cx, cy = x0, y0
								wPx = math.abs(x1 - x0) * curW * 2 * FILL_MARGIN
								hPx = math.abs(y1 - y0) * curH * 2 * FILL_MARGIN
							end
						end
					elseif zMap == curMap then
						cx, cy = zx, zy
						wPx = (zr / ZONE_ASPECT) * 2 * curW * FILL_MARGIN
						hPx = zr * 2 * curH * FILL_MARGIN
					elseif ns.MapToMap then
						local x0, y0 = ns.MapToMap(zMap, zx, zy, curMap)
						local x1, y1 = ns.MapToMap(zMap, zx + zr / ZONE_ASPECT, zy + zr, curMap)
						if x0 and y0 and x1 and y1 and x0 >= -0.15 and x0 <= 1.15 and y0 >= -0.15 and y0 <= 1.15 then
							cx, cy = x0, y0
							wPx = math.abs(x1 - x0) * curW * 2 * FILL_MARGIN
							hPx = math.abs(y1 - y0) * curH * 2 * FILL_MARGIN
						end
					end

					if cx and cy and wPx and hPx and wPx > 0.01 and hPx > 0.01 then
						nFills = nFills + 1
						local t = FillTexture(nFills)
						t:ClearAllPoints()
						t:SetPoint("CENTER", state.frame, "TOPLEFT", cx * curW, -cy * curH)
						t:SetSize(wPx, hPx)
						t:SetVertexColor(meta.fill[1], meta.fill[2], meta.fill[3])
						t:SetAlpha(drawAlpha)
						t:Show()

						nLobes = nLobes + 1
						rec.lx[nLobes], rec.ly[nLobes] = cx, cy
						rec.lw[nLobes], rec.lh[nLobes] = wPx, hPx
						sumX, sumY = sumX + cx, sumY + cy
						sumZX, sumZY = sumZX + zx, sumZY + zy
					end
				end

				if nLobes > 0 then
					nDrawn = nDrawn + 1
					rec.mapID = zMap
					rec.cl = cl
					rec.baseAlpha = baseAlpha
					rec.texStart = texStart
					rec.texEnd = nFills
					rec.nLobes = nLobes
					rec.cx = sumX / nLobes
					rec.cy = sumY / nLobes
					rec.zoneCX = sumZX / nLobes
					rec.zoneCY = sumZY / nLobes
					if prevHoverCl and cl == prevHoverCl then
						newHoverIdx = nDrawn
					end
				end
			end
		end
	end

	if seamless then
		for zMap, clist in pairs(clustersByMap) do
			local zRect = ZoneUVRect(S, zMap)
			if zRect and zRect[2] >= w1 and zRect[1] <= w2 and zRect[4] >= w3 and zRect[3] <= w4 then
				EmitZoneClusters(zMap, clist, zRect)
			end
		end
	elseif wideMap then
		for zMap, clist in pairs(clustersByMap) do
			if zMap == curMap or (ns.AncestorsOfMap and ns.AncestorsOfMap(zMap)[curMap]) then
				EmitZoneClusters(zMap, clist, nil)
			end
		end
	else
		local clist = clustersByMap[curMap]
		if clist then
			EmitZoneClusters(curMap, clist, nil)
		end
	end

	for n = nFills + 1, state.nFills do
		state.fills[n]:Hide()
	end
	state.nFills = nFills
	state.nDrawn = nDrawn

	if newHoverIdx then
		local keepX = (prevMap == curMap) and state.hoverCX or nil
		local keepY = (prevMap == curMap) and state.hoverCY or nil
		state.hoverIdx = nil
		SetHoverCluster(newHoverIdx, keepX, keepY)
	elseif state.hoverIdx then
		state.hoverIdx = nil
		state.hoverCX, state.hoverCY = nil, nil
		HideHoverRings()
		HideClusterTooltip()
	end
end

function ns.HasShownFarmClusters()
	return (state.frame ~= nil and state.frame:IsShown() and state.nDrawn > 0) == true
end

function ns.HideFarmClusters()
	HideAll()
end

function ns.RescaleFarmClusters(seamless, curMap, curW, curH, lodZoom)
	if not state.frame then return end
	local active, _, matFilter = ActiveFilterContext()
	if not active then
		if state.frame:IsShown() or state.nDrawn > 0 then HideAll() end
		return
	end
	local lodA = ClusterLodAlpha(seamless, curMap, lodZoom, matFilter ~= nil)
	if lodA <= 0 then
		if state.frame:IsShown() or state.nDrawn > 0 then HideAll() end
		return
	end
	if not state.frame:IsShown() or state.curMap ~= curMap or state.curW ~= curW or state.curH ~= curH then
		ns.RebuildFarmClusters(curMap, curW, curH, seamless, lodZoom)
		return
	end
	SyncClusterLevel()
	if math.abs(lodA - state.curLod) < 0.005 then return end
	state.curLod = lodA
	for i = 1, state.nDrawn do
		ApplyClusterAlpha(state.drawn[i], i == state.hoverIdx)
	end
	if state.hoverIdx and state.nRings > 0 then
		local ra = math.min(0.92, 0.86 * math.max(0.45, lodA))
		for n = 1, state.nRings do
			state.rings[n]:SetAlpha(ra)
		end
	end
end

function ns.RefreshFarmClusters()
	if ns.Refresh then ns.Refresh() end
end

function ns.SetFarmClusters(on, silent)
	if not ns.db then return false end
	local nextOn = on == true
	if (ns.db.farmClusters == true) == nextOn then return false end
	ns.db.farmClusters = nextOn
	if not silent and ns.Sound then
		ns.Sound(nextOn and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
	end
	if ns.NotifySetting then ns.NotifySetting("farmClusters") end
	if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
	if ns.Refresh then ns.Refresh() end
	return true
end

function ns.ToggleFarmClusters(silent)
	local cur = ns.db ~= nil and ns.db.farmClusters == true
	ns.SetFarmClusters(not cur, silent)
	return ns.db ~= nil and ns.db.farmClusters == true
end

function ns.InitFarmClusters(canvas)
	if state.frame or not canvas then return end
	local cLvl = canvas.GetFrameLevel and SafeNum(canvas:GetFrameLevel())
	state.baseCanvasLvl = (cLvl and cLvl <= 20) and cLvl or 3
	local f = CreateFrame("Frame", nil, canvas)
	f:SetAllPoints(canvas)
	f:EnableMouse(false)
	f:SetScript("OnHide", function()
		if state.hoverIdx then SetHoverCluster(nil) end
	end)
	f:Hide()
	state.frame = f

	local anchor = CreateFrame("Frame", nil, f)
	anchor:SetSize(1, 1)
	anchor:EnableMouse(false)
	state.tipAnchor = anchor

	if not state.clickHooked and WorldMapFrame and WorldMapFrame.AddCanvasClickHandler then
		state.clickHooked = true
		WorldMapFrame:AddCanvasClickHandler(OnClusterCanvasClick, 1050)
	end
	SyncClusterLevel()
end
