-- daves_map / Options.lua
-- Map Settings lived in a separate floating window in 0.7.x; in 0.8.0 all Map Settings live directly
-- inside Dave's Map's "Layers" tab beside the World Map, synced with Blizzard's Settings panel
-- (Esc > Options > AddOns) and `/dmap options`.

local ADDON, ns = ...

local syncingSettings = false

-- Sync live changes made in Dave's Map > Layers (or slash commands) into an already-open
-- Blizzard Settings window (Esc > Options > AddOns) without re-triggering value-changed callbacks.
function ns.NotifySetting(key)
	if not (key and Settings and Settings.NotifyUpdate and SettingsPanel and SettingsPanel:IsShown()) then return end
	local was = syncingSettings
	syncingSettings = true
	pcall(Settings.NotifyUpdate, ADDON .. "_" .. key)
	syncingSettings = was
end

function ns.RestoreDefaultSettings()
	local db = ns.db
	if not db then return end
	ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	db.enabled = true
	db.mapBanner = true
	db.mapBannerGather = true
	db.mapBannerMyProfOnly = false
	db.mapBannerMinimized = false
	db.farmClusters = true
	if ns.SetNodeShimmer then ns.SetNodeShimmer(false) else db.nodeShimmer = false end
	db.hideCompleted = false
	db.trackMyZone = true
	db.focusQuest = true
	db.groupQuestCount = true
	db.trackerTrackedOnly = false
	db.minimalQuestInfo = false
	db.pinScale = 1.0
	db.panelScale = 1.0
	db.background = 0.8
	db.backgroundStyle = "dark"
	if ns.SetAllOptionalLayers then
		ns.SetAllOptionalLayers(true)
	elseif type(db.layerOn) == "table" then
		wipe(db.layerOn)
	else
		db.layerOn = {}
	end
	if daves_mapCharDB then
		daves_mapCharDB.factions = ns.DefaultFactions()
		ns.factions = daves_mapCharDB.factions
	end
	local stitch = ns.OM and ns.OM:GetModule("worldmap")
	if stitch and stitch.db and not ns.OpenMapOn() then
		if stitch.db.enabled == false then
			stitch.db.enabled = true
			ns.Print("the seamless map changes after a /reload.")
		end
		stitch.db.dungeonMaps = true
		stitch.db.icons = true
		stitch.db.autoSwitch = true
		stitch.db.openZoomed = true
		stitch.db.gapFills = true
		if ns.SetUnexploredMode then ns.SetUnexploredMode("dim") else stitch.db.unexplored = "dim" end
		if stitch.SetDungeonMaps then stitch.SetDungeonMaps(true) end
	end
	if ns.SetRefLayer then ns.SetRefLayer(nil, true) end
	if ns.OnFactionsChanged then ns.OnFactionsChanged() end
	if ns.UpdateFocus then ns.UpdateFocus(true) end
	if ns.TrackZoneQuests then ns.TrackZoneQuests(true) end
	if ns.RefreshGroupQuestCounts then ns.RefreshGroupQuestCounts() end
	if ns.UpdatePanel then ns.UpdatePanel() end
	if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
	if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
	if ns.InvalidateMapBanner then ns.InvalidateMapBanner() end
	if ns.RefreshControls then ns.RefreshControls() end
	if ns.Refresh then ns.Refresh() end
	for _, k in ipairs({
		"enabled", "trackMyZone", "hideCompleted", "focusQuest", "groupQuestCount",
		"trackerTrackedOnly", "minimalQuestInfo", "mapBanner", "mapBannerGather", "mapBannerMyProfOnly", "farmClusters", "nodeShimmer",
		"pinScale", "panelScale", "background", "backgroundStyle",
		"seamless", "dungeonMaps", "autoSwitch", "openZoomed", "gapFills", "unexplored",
	}) do
		ns.NotifySetting(k)
	end
end

function ns.IsOptionsOpen()
	return (WorldMapFrame ~= nil and WorldMapFrame:IsShown() and ns.db ~= nil
		and ns.db.panelTab == "layers") == true
end

function ns.RefreshOptions()
	if ns.OnLayerChanged then ns.OnLayerChanged() end
	if ns.RefreshStyleDialog then ns.RefreshStyleDialog() end
end

function ns.ToggleOptions()
	if WorldMapFrame and WorldMapFrame:IsShown() and ns.db then
		ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		if ns.CloseQuestDetails then ns.CloseQuestDetails(true) end
		ns.db.panelTab = "layers"
		if ns.SetSearchQuiet then ns.SetSearchQuiet("") end
		if ns.SetRefLayer then ns.SetRefLayer(nil, true) end
		if ns.UpdateFocus then ns.UpdateFocus(false) end
		if ns.UpdatePanel then ns.UpdatePanel() end
		if ns.Refresh then
			ns.Refresh()
		elseif ns.OnLayerChanged then
			ns.OnLayerChanged()
		end
		return
	end
	if not InCombatLockdown() and Settings and Settings.OpenToCategory and ns.settingsCategory then
		Settings.OpenToCategory(ns.settingsCategory:GetID())
		return
	end
	ns.Print("open the world map (M) for Base & Map Settings, or try again after combat.")
end

function ns:OpenOptions()
	ns.ToggleOptions()
end

-- Register a synced page in Blizzard's Settings panel (Esc > Options > AddOns).
function ns:InitOptions()
	if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end

	local category = Settings.RegisterVerticalLayoutCategory("Dave's Map")

	local enabled = Settings.RegisterAddOnSetting(category, ADDON .. "_enabled", "enabled", ns.db,
		Settings.VarType.Boolean, "Show the map layer", true)
	Settings.CreateCheckbox(category, enabled, "Draw tracked quest objectives, optional POI layers, and Zone/Dungeon reference markers on the world map (/dmap toggle).")
	enabled:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
		if ns.Refresh then ns.Refresh() end
	end)

	local trackZone = Settings.RegisterAddOnSetting(category, ADDON .. "_trackMyZone", "trackMyZone", ns.db,
		Settings.VarType.Boolean, "Track only my zone's quests", true)
	Settings.CreateCheckbox(category, trackZone, "The objective tracker follows the quests in your log for the zone you're in; click the pin beside any tracked quest to keep it tracked across zones.")
	trackZone:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
		if ns.TrackZoneQuests then ns.TrackZoneQuests(true) end
	end)

	local hideCompleted = Settings.RegisterAddOnSetting(category, ADDON .. "_hideCompleted", "hideCompleted", ns.db,
		Settings.VarType.Boolean, "Hide completed quests", false)
	Settings.CreateCheckbox(category, hideCompleted, "Completed quests are shown with a green checkmark on the Zone / Dungeon reference layer and lists; tick to hide them.")
	hideCompleted:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
		if ns.Refresh then ns.Refresh() end
	end)

	local focusQuest = Settings.RegisterAddOnSetting(category, ADDON .. "_focusQuest", "focusQuest", ns.db,
		Settings.VarType.Boolean, "Click a tracked quest to focus it", true)
	Settings.CreateCheckbox(category, focusQuest, "Clicking a quest in the objective tracker, quest log, or Ready to Turn In focuses the map on that quest's objectives and turn-in.")
	focusQuest:SetValueChangedCallback(function()
		if syncingSettings then return end
		if not ns.db.focusQuest then
			if ns.SetClickFocus then ns.SetClickFocus(nil) end
			if ns.ClearTrackerFocus then ns.ClearTrackerFocus() end
		end
		ns.RefreshOptions()
		if ns.UpdateFocus then ns.UpdateFocus(true) end
		if ns.Refresh then ns.Refresh() end
	end)

	local groupQuestCount = Settings.RegisterAddOnSetting(category, ADDON .. "_groupQuestCount", "groupQuestCount", ns.db,
		Settings.VarType.Boolean, "Show party quest numbers", true)
	Settings.CreateCheckbox(category, groupQuestCount, "While in a party or raid, show a brass number badge beside quests in Dave's Map and the objective tracker (hover the number to see group member names).")
	groupQuestCount:SetValueChangedCallback(function()
		if syncingSettings then return end
		if ns.RefreshGroupQuestCounts then
			ns.RefreshGroupQuestCounts()
		else
			if ns.OnGroupQuestsChanged then ns.OnGroupQuestsChanged() end
			ns.RefreshOptions()
		end
	end)

	local trackerTrackedOnly = Settings.RegisterAddOnSetting(category, ADDON .. "_trackerTrackedOnly", "trackerTrackedOnly", ns.db,
		Settings.VarType.Boolean, "Show only tracked quests", false)
	Settings.CreateCheckbox(category, trackerTrackedOnly, "In Tracker & Log, hide untracked Quest Log quests and show only currently tracked, pinned, focused, and ready quests.")
	trackerTrackedOnly:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
	end)

	local minimalQuestInfo = Settings.RegisterAddOnSetting(category, ADDON .. "_minimalQuestInfo", "minimalQuestInfo", ns.db,
		Settings.VarType.Boolean, "Minimal quest info", false)
	Settings.CreateCheckbox(category, minimalQuestInfo, "Show only the quest row itself in quest lists (hides quest chains, chain steps, reward items, and extra Starter/XP columns).")
	minimalQuestInfo:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
	end)

	local mapBanner = Settings.RegisterAddOnSetting(category, ADDON .. "_mapBanner", "mapBanner", ns.db,
		Settings.VarType.Boolean, "Show zone & coordinates banner", true)
	Settings.CreateCheckbox(category, mapBanner, "Shows a compact minimizable pill at the bottom of the map canvas with the zone's name, difficulty-coloured level range, and cursor/player coordinates.")
	mapBanner:SetValueChangedCallback(function()
		if syncingSettings then return end
		if ns.InvalidateMapBanner then ns.InvalidateMapBanner() end
		ns.RefreshOptions()
		if ns.Refresh then ns.Refresh() end
	end)

	local mapBannerGather = Settings.RegisterAddOnSetting(category, ADDON .. "_mapBannerGather", "mapBannerGather", ns.db,
		Settings.VarType.Boolean, "Show zone gathering materials", true)
	Settings.CreateCheckbox(category, mapBannerGather, "Shows the zone's Mining ores, Herbalism herbs, Skinning leather tiers, and Fishing catches right below the coordinates inside the bottom map banner.")
	mapBannerGather:SetValueChangedCallback(function()
		if syncingSettings then return end
		if ns.InvalidateMapBanner then ns.InvalidateMapBanner() end
		ns.RefreshOptions()
	end)

	local mapBannerMyProfOnly = Settings.RegisterAddOnSetting(category, ADDON .. "_mapBannerMyProfOnly", "mapBannerMyProfOnly", ns.db,
		Settings.VarType.Boolean, "Filter map materials to my professions", false)
	Settings.CreateCheckbox(category, mapBannerMyProfOnly, "Filter gathering materials in the bottom map banner and painted farming node clusters (outside the Gathering tab) to only the gathering professions learned by this character.")
	mapBannerMyProfOnly:SetValueChangedCallback(function()
		if syncingSettings then return end
		if ns.RefreshBannerProfessions then ns.RefreshBannerProfessions() end
		ns.RefreshOptions()
	end)

	local farmClusters = Settings.RegisterAddOnSetting(category, ADDON .. "_farmClusters", "farmClusters", ns.db,
		Settings.VarType.Boolean, "Show farming node clusters", true)
	Settings.CreateCheckbox(category, farmClusters, "Paint known high-density Mining, Herbalism, and Fishing node clusters directly on the world map (/dmap clusters). Hover a painted region for materials; Shift/Ctrl-click to set a waypoint.")
	farmClusters:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
		if ns.Refresh then ns.Refresh() end
	end)

	local nodeShimmer = Settings.RegisterAddOnSetting(category, ADDON .. "_nodeShimmer", "nodeShimmer", ns.db,
		Settings.VarType.Boolean, "Shimmer nearby harvest nodes", false)
	Settings.CreateCheckbox(category, nodeShimmer, "Add a golden loot-style sparkle shimmer to nearby herbs, mining veins, and chests when facing them (uses Blizzard's soft-interact icon; restores your original settings when turned off).")
	nodeShimmer:SetValueChangedCallback(function(_, v)
		if syncingSettings then return end
		if ns.SetNodeShimmer then ns.SetNodeShimmer(v == true) end
		ns.RefreshOptions()
	end)

	local pinScale = Settings.RegisterAddOnSetting(category, ADDON .. "_pinScale", "pinScale", ns.db,
		Settings.VarType.Number, "Pin size", 1.0)
	local sliderOptions = Settings.CreateSliderOptions(0.5, 2.0, 0.05)
	sliderOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
		return ("%d%%"):format(value * 100 + 0.5)
	end)
	Settings.CreateSlider(category, pinScale, sliderOptions, "Size of the pins on the map.")
	pinScale:SetValueChangedCallback(function()
		if syncingSettings then return end
		ns.RefreshOptions()
		if ns.Refresh then ns.Refresh() end
	end)

	local panelScale = Settings.RegisterAddOnSetting(category, ADDON .. "_panelScale", "panelScale", ns.db,
		Settings.VarType.Number, "Window scale", 1.0)
	local pScaleOpts = Settings.CreateSliderOptions(0.5, 1.5, 0.05)
	pScaleOpts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
		return ("%d%%"):format(value * 100 + 0.5)
	end)
	Settings.CreateSlider(category, panelScale, pScaleOpts, "Scale of the unified Dave's Map window.")
	panelScale:SetValueChangedCallback(function()
		if syncingSettings then return end
		if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
		ns.RefreshOptions()
	end)

	local bgAlpha = Settings.RegisterAddOnSetting(category, ADDON .. "_background", "background", ns.db,
		Settings.VarType.Number, "Background", 0.8)
	local bgOpts = Settings.CreateSliderOptions(0.2, 1.0, 0.05)
	bgOpts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
		return ("%d%%"):format(value * 100 + 0.5)
	end)
	Settings.CreateSlider(category, bgAlpha, bgOpts, "Opacity of the unified Dave's Map window background.")
	bgAlpha:SetValueChangedCallback(function()
		if syncingSettings then return end
		if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
		ns.RefreshOptions()
	end)

	if Settings.CreateDropdown and Settings.CreateControlTextContainer then
		local bgStyle = Settings.RegisterAddOnSetting(category, ADDON .. "_backgroundStyle", "backgroundStyle", ns.db,
			Settings.VarType.String, "Background style", "dark")
		local function GetBgStyleOptions()
			local container = Settings.CreateControlTextContainer()
			for _, s in ipairs(ns.BACKGROUND_STYLES) do
				container:Add(s.key, s.name)
			end
			return container:GetData()
		end
		Settings.CreateDropdown(category, bgStyle, GetBgStyleOptions, "Which of Blizzard's standard backgrounds shows behind Dave's Map (same styles as Dave's Sack).")
		bgStyle:SetValueChangedCallback(function()
			if syncingSettings then return end
			if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
			ns.RefreshOptions()
		end)
	end

	local stitch = ns.OM and ns.OM:GetModule("worldmap")
	if stitch and stitch.db and not ns.OpenMapOn() then
		local seamless = Settings.RegisterAddOnSetting(category, ADDON .. "_seamless", "enabled", stitch.db,
			Settings.VarType.Boolean, "Seamless world map", true)
		Settings.CreateCheckbox(category, seamless, "Every zone stitched into one map (OpenMap's): the wheel zooms from the whole world to street level. Takes a /reload.")
		seamless:SetValueChangedCallback(function()
			if syncingSettings then return end
			ns.RefreshOptions()
			ns.Print("the seamless map changes after a /reload.")
		end)

		local dungeons = Settings.RegisterAddOnSetting(category, ADDON .. "_dungeonMaps", "dungeonMaps", stitch.db,
			Settings.VarType.Boolean, "Dungeon & raid maps", true)
		Settings.CreateCheckbox(category, dungeons, "OpenMap's dungeon and raid maps (floors, boss pins and entrance portals).")
		dungeons:SetValueChangedCallback(function(_, v)
			if syncingSettings then return end
			stitch.db.icons = v
			if stitch.SetDungeonMaps then stitch.SetDungeonMaps(v) end
			ns.RefreshOptions()
			if ns.Refresh then ns.Refresh() end
		end)

		local follow = Settings.RegisterAddOnSetting(category, ADDON .. "_autoSwitch", "autoSwitch", stitch.db,
			Settings.VarType.Boolean, "Load the zone in view", true)
		Settings.CreateCheckbox(category, follow, "Once the seamless map stops moving, load the zone in view underneath (applies to Zone and Dungeon tabs only when set to Auto with no selected zone or dungeon).")
		follow:SetValueChangedCallback(function()
			if syncingSettings then return end
			ns.RefreshOptions()
			if ns.RefreshMapStage then ns.RefreshMapStage(ns.AutoZoneMap and ns.AutoZoneMap() or nil) end
			if ns.Refresh then ns.Refresh() end
		end)

		local zoomed = Settings.RegisterAddOnSetting(category, ADDON .. "_openZoomed", "openZoomed", stitch.db,
			Settings.VarType.Boolean, "Open zoomed in on me", true)
		Settings.CreateCheckbox(category, zoomed, "The map opens on you, zoomed in as far as it goes. Off: your whole zone.")
		zoomed:SetValueChangedCallback(function()
			if syncingSettings then return end
			ns.RefreshOptions()
		end)

		local gapFills = Settings.RegisterAddOnSetting(category, ADDON .. "_gapFills", "gapFills", stitch.db,
			Settings.VarType.Boolean, "Fill gaps between zones", true)
		Settings.CreateCheckbox(category, gapFills, "Paint hand-drawn terrain across the unmapped gaps between zones and enable OpenMap's pre-baked zoom-transition tiles.")
		gapFills:SetValueChangedCallback(function()
			if syncingSettings then return end
			if stitch.Refresh then stitch:Refresh() end
			ns.RefreshOptions()
		end)

		if Settings.RegisterProxySetting and Settings.CreateDropdown and Settings.CreateControlTextContainer and ns.UNEXPLORED_MODES then
			local unexplored = Settings.RegisterProxySetting(
				category,
				ADDON .. "_unexplored",
				Settings.VarType.String,
				"Unexplored areas",
				"dim",
				function() return ns.UnexploredMode and ns.UnexploredMode() or "dim" end,
				function(v)
					if syncingSettings then return end
					if ns.SetUnexploredMode then ns.SetUnexploredMode(v) end
					ns.RefreshOptions()
				end
			)
			local function GetUnexploredOptions()
				local container = Settings.CreateControlTextContainer()
				for _, m in ipairs(ns.UNEXPLORED_MODES) do
					container:Add(m.key, m.name)
				end
				return container:GetData()
			end
			Settings.CreateDropdown(category, unexplored, GetUnexploredOptions, "How unexplored areas appear on the seamless world map: Dark shadow (smooth dark shading), Revealed (full brightness), or Hidden (blank parchment).")
		end
	end

	if Settings.RegisterProxySetting and ns.BLIZZ_MAP_FILTERS and ns.GetBlizzMapFilter and ns.SetBlizzMapFilter then
		for _, fdef in ipairs(ns.BLIZZ_MAP_FILTERS) do
			if fdef.cvar or fdef.minimapFilter then
				local fKey = fdef.key
				local defVal = true
				if fdef.default ~= nil then
					defVal = fdef.default == true
				elseif fdef.minimapFilter and C_Minimap and C_Minimap.GetDefaultTrackingValue then
					defVal = C_Minimap.GetDefaultTrackingValue(fdef.minimapFilter) == true
				end
				local proxy = Settings.RegisterProxySetting(
					category,
					ADDON .. "_" .. fKey,
					Settings.VarType.Boolean,
					fdef.label,
					defVal,
					function() return ns.GetBlizzMapFilter(fKey) == true end,
					function(v)
						if syncingSettings then return end
						ns.SetBlizzMapFilter(fKey, v == true)
						ns.RefreshOptions()
					end
				)
				Settings.CreateCheckbox(category, proxy, fdef.tip)
			end
		end
	end

	Settings.RegisterAddOnCategory(category)
	ns.settingsCategory = category
end

---------------------------------------------------------------------------
-- Map Settings & Style Dialog (two-column HUD Edit Mode dialog: Look + Map Tracking)
---------------------------------------------------------------------------
do
	local STYLE_W, STYLE_H = 540, 482
	local PAD_X, COL_W, COL_GAP = 22, 236, 24
	local COL2_X = PAD_X + COL_W + COL_GAP
	local opt, controls

	local function TryTemplate(kind, name, parent, template)
		local ok, f = pcall(CreateFrame, kind, name, parent, template)
		return ok and f or nil
	end

	local function Label(parent, text, font)
		local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
		fs:SetText(text)
		return fs
	end

	local function AddTip(region, text)
		if not text then return end
		region:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(text, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		region:HookScript("OnLeave", GameTooltip_Hide)
	end

	local function Header(parent, text, x, y, w)
		local fs = Label(parent, text, "GameFontNormal")
		fs:SetPoint("TOPLEFT", x, y)
		local line = parent:CreateTexture(nil, "ARTWORK")
		line:SetColorTexture(1, 1, 1, 0.14)
		line:SetPoint("TOPLEFT", x, y - 16)
		line:SetSize(w, 1)
	end

	local function StyleCheckbox(parent, x, y, width, label, get, set, tip)
		local cb = CreateFrame("Button", nil, parent)
		cb:SetSize(width, 24)
		cb:SetPoint("TOPLEFT", x, y)
		local hl = cb:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 0.84, 0.25, 0.12)
		local box = cb:CreateTexture(nil, "ARTWORK")
		box:SetAtlas("questlog-icon-ticksquare", true)
		box:SetPoint("LEFT", 2, 0)
		local mark = cb:CreateTexture(nil, "OVERLAY")
		mark:SetAtlas("questlog-icon-checkmark-yellow", true)
		mark:SetPoint("CENTER", box, "CENTER", 1, 1)
		local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		text:SetPoint("LEFT", box, "RIGHT", 7, 0)
		text:SetPoint("RIGHT", -2, 0)
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
		text:SetText(label)
		function cb:Refresh()
			mark:SetShown(get() == true)
		end
		cb:SetScript("OnClick", function(self)
			local nextV = not (get() == true)
			set(nextV)
			self:Refresh()
		end)
		AddTip(cb, tip)
		controls[#controls + 1] = cb
		return cb
	end

	local function StyleSlider(parent, x, y, width, label, minV, maxV, step, fmt, get, set, tip)
		local f = CreateFrame("Frame", nil, parent)
		f:SetSize(width, 40)
		f:SetPoint("TOPLEFT", x, y)
		f.label = Label(f, label, "GameFontHighlight")
		f.label:SetPoint("TOPLEFT")
		f.value = Label(f, "", "GameFontNormal")
		f.value:SetPoint("TOPRIGHT")

		local s = CreateFrame("Slider", nil, f)
		f.slider = s
		s:SetOrientation("HORIZONTAL")
		s:SetHeight(20)
		s:SetPoint("BOTTOMLEFT")
		s:SetPoint("BOTTOMRIGHT")
		s:SetMinMaxValues(minV, maxV)
		s:SetValueStep(step)
		if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Minimal_SliderBar_Button") then
			local th = s:CreateTexture(nil, "OVERLAY")
			th:SetAtlas("Minimal_SliderBar_Button", true)
			s:SetThumbTexture(th)
		else
			s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
			local th = s:GetThumbTexture()
			if th then th:SetSize(20, 20) end
		end
		local edge = s:CreateTexture(nil, "BACKGROUND", nil, -1)
		edge:SetColorTexture(0.35, 0.35, 0.38, 1)
		edge:SetPoint("LEFT", -1, 0)
		edge:SetPoint("RIGHT", 1, 0)
		edge:SetHeight(8)
		local bg = s:CreateTexture(nil, "BACKGROUND")
		bg:SetColorTexture(0, 0, 0, 0.85)
		bg:SetPoint("LEFT")
		bg:SetPoint("RIGHT")
		bg:SetHeight(6)

		s:EnableMouseWheel(true)
		s:SetScript("OnMouseWheel", function(self, d)
			local nextV = math.max(minV, math.min(maxV, self:GetValue() + d * step))
			self:SetValue(nextV)
		end)
		s:SetScript("OnValueChanged", function(_, v)
			v = math.max(minV, math.min(maxV, math.floor(v / step + 0.5) * step))
			f.value:SetText(fmt(v))
			if not f.syncing and math.abs(v - (get() or minV)) > 0.0001 then
				set(v)
			end
		end)
		AddTip(s, tip)

		function f:Refresh()
			self.syncing = true
			local v = math.max(minV, math.min(maxV, get() or minV))
			s:SetValue(v)
			self.value:SetText(fmt(v))
			self.syncing = false
		end
		controls[#controls + 1] = f
		return f
	end

	local function StyleDropdown(parent, x, y, width, label, items, get, set, tip)
		local f = CreateFrame("Frame", nil, parent)
		f:SetSize(width, 46)
		f:SetPoint("TOPLEFT", x, y)
		f.label = Label(f, label, "GameFontHighlight")
		f.label:SetPoint("TOPLEFT")
		local function Current()
			local cur = get()
			for _, it in ipairs(items) do
				if it.key == cur then return it end
			end
			return items[1]
		end
		local dd = TryTemplate("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
		if dd and dd.SetupMenu then
			dd:SetPoint("BOTTOMLEFT", 0, 0)
			dd:SetWidth(width)
			local function Show()
				if dd.SetDefaultText then dd:SetDefaultText(Current().name) end
			end
			dd:SetupMenu(function(_, root)
				for _, it in ipairs(items) do
					root:CreateRadio(it.name, function() return get() == it.key end, function()
						set(it.key)
						Show()
					end)
				end
			end)
			function f:Refresh()
				Show()
				dd:GenerateMenu()
			end
			Show()
			AddTip(dd, tip)
		else
			local b = TryTemplate("Button", nil, f, "UIPanelButtonTemplate") or CreateFrame("Button", nil, f)
			b:SetPoint("BOTTOMLEFT", 0, 0)
			b:SetSize(width, 22)
			if not b.SetText then
				b.text = Label(b, "", "GameFontHighlight")
				b.text:SetPoint("CENTER")
				b.SetText = function(_, t) b.text:SetText(t) end
			end
			b:SetScript("OnClick", function()
				local cur = Current()
				for i, it in ipairs(items) do
					if it == cur then
						set(items[(i % #items) + 1].key)
						break
					end
				end
				b:SetText(Current().name)
			end)
			function f:Refresh() b:SetText(Current().name) end
			AddTip(b, tip)
		end
		AddTip(f.label, tip)
		controls[#controls + 1] = f
		return f
	end

	local function PanelButton(parent, text, width)
		local b = TryTemplate("Button", nil, parent, "UIPanelButtonTemplate")
		if not b then
			b = CreateFrame("Button", nil, parent)
			local t = b:CreateTexture(nil, "BACKGROUND")
			t:SetColorTexture(0.45, 0.08, 0.06, 1)
			t:SetAllPoints()
			b:SetNormalFontObject("GameFontNormal")
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetColorTexture(1, 1, 1, 0.08)
			hl:SetAllPoints()
		end
		b:SetText(text)
		b:SetSize(width, 22)
		return b
	end

	local function RefreshAll()
		if not controls then return end
		for _, c in ipairs(controls) do c:Refresh() end
	end

	local function SafeNum(v)
		return (type(v) == "number" and not issecretvalue(v)) and v or nil
	end

	local function PlaceStyleDialog()
		if not opt then return end
		opt:ClearAllPoints()
		local p = (ns.WorldMapChrome and ns.WorldMapChrome()) or (ns.PanelFrame and ns.PanelFrame())
		if p and p:IsShown() then
			local pr = SafeNum(p:GetRight())
			local pl = SafeNum(p:GetLeft())
			local pt = SafeNum(p:GetTop())
			local ps = SafeNum(p:GetEffectiveScale())
			local os = SafeNum(opt:GetEffectiveScale())
			local uw = SafeNum(UIParent:GetWidth())
			local uh = SafeNum(UIParent:GetHeight())
			local us = SafeNum(UIParent:GetEffectiveScale())
			if pr and pl and pt and ps and os and os > 0 and uw and uh and us then
				local sw = uw * us
				local sh = uh * us
				-- Anchor to UIParent (never to `p`) so dragging the Window scale slider
				-- never shifts this dialog underneath the cursor.
				local topY = math.min(-16, (pt * ps - sh) / os)
				if (pr * ps + (STYLE_W + 14) * os) <= sw then
					opt:SetPoint("TOPLEFT", UIParent, "TOPLEFT", (pr * ps) / os + 6, topY)
					return
				elseif (pl * ps - (STYLE_W + 14) * os) >= 0 then
					opt:SetPoint("TOPLEFT", UIParent, "TOPLEFT", (pl * ps) / os - STYLE_W - 6, topY)
					return
				end
			end
		end
		opt:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	end

	local function BuildStyleDialog()
		controls = {}
		opt = CreateFrame("Frame", "DavesMapStyleOptions", UIParent)
		opt:SetSize(STYLE_W, STYLE_H)
		opt:SetFrameStrata("DIALOG")
		opt:SetClampedToScreen(true)
		opt:EnableMouse(true)
		opt:SetMovable(true)
		opt:RegisterForDrag("LeftButton")
		if opt.SetDontSavePosition then opt:SetDontSavePosition(true) end
		opt:SetScript("OnDragStart", opt.StartMoving)
		opt:SetScript("OnDragStop", opt.StopMovingOrSizing)
		opt:Hide()
		tinsert(UISpecialFrames, "DavesMapStyleOptions")

		local border = TryTemplate("Frame", nil, opt, "DialogBorderTranslucentTemplate")
		if border then
			border:SetAllPoints()
		else
			border = CreateFrame("Frame", nil, opt, BackdropTemplateMixin and "BackdropTemplate" or nil)
			border:SetAllPoints()
			border:SetFrameLevel(opt:GetFrameLevel())
			border:SetBackdrop({
				bgFile = "Interface\\Buttons\\WHITE8X8",
				edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
				edgeSize = 32,
				insets = { left = 11, right = 12, top = 12, bottom = 11 },
			})
			border:SetBackdropColor(0, 0, 0, 0.8)
		end
		ns.styleDialogBorder = border

		local title = Label(opt, "Map Settings", "GameFontHighlightLarge")
		title:SetPoint("TOP", 0, -15)

		local close = TryTemplate("Button", nil, opt, "UIPanelCloseButton")
		if close then
			close:SetPoint("TOPRIGHT")
		else
			close = CreateFrame("Button", nil, opt)
			close:SetSize(32, 32)
			close:SetPoint("TOPRIGHT", 2, 2)
			close:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
			close:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
			close:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
		end
		close:SetFrameLevel(opt:GetFrameLevel() + 5)
		close:SetScript("OnClick", function() opt:Hide() end)

		local db = ns.db
		Header(opt, "Size & Look", PAD_X, -48, COL_W)
		StyleSlider(opt, PAD_X, -70, COL_W, "Window scale", 0.5, 1.5, 0.05,
			function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
			function() return db.panelScale or 1.0 end,
			function(v)
				db.panelScale = v
				if ns.NotifySetting then ns.NotifySetting("panelScale") end
				if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Scale of the unified Dave's Map window (50% to 150%).")

		StyleSlider(opt, PAD_X, -118, COL_W, "Pin size", 0.5, 2.0, 0.05,
			function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
			function() return db.pinScale or 1.0 end,
			function(v)
				db.pinScale = v
				if ns.NotifySetting then ns.NotifySetting("pinScale") end
				if ns.Refresh then ns.Refresh() end
			end,
			"Size of the pins on the world map (50% to 200%).")

		StyleSlider(opt, PAD_X, -166, COL_W, "Background", 0.2, 1.0, 0.05,
			function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
			function() return db.background or 0.8 end,
			function(v)
				db.background = v
				if ns.NotifySetting then ns.NotifySetting("background") end
				if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Opacity / darkness of the unified Dave's Map window background (20% to 100%).")

		StyleDropdown(opt, PAD_X, -214, COL_W, "Background style", ns.BACKGROUND_STYLES,
			function() return db.backgroundStyle or "dark" end,
			function(key)
				db.backgroundStyle = key
				if ns.NotifySetting then ns.NotifySetting("backgroundStyle") end
				if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Which of Blizzard's standard backgrounds shows behind the unified Dave's Map window.")

		local stitch = ns.OM and ns.OM:GetModule("worldmap")
		if stitch and stitch.db and not ns.OpenMapOn() and ns.UNEXPLORED_MODES then
			StyleDropdown(opt, PAD_X, -268, COL_W, "Unexplored areas", ns.UNEXPLORED_MODES,
				function() return ns.UnexploredMode and ns.UnexploredMode() or "dim" end,
				function(key)
					if ns.SetUnexploredMode then ns.SetUnexploredMode(key) end
					if ns.NotifySetting then ns.NotifySetting("unexplored") end
					if ns.OnLayerChanged then ns.OnLayerChanged() end
				end,
				"How unexplored areas appear on the seamless world map: Dark shadow (smooth dark shading), Revealed, or Hidden.")
		end

		StyleCheckbox(opt, PAD_X, -320, COL_W, "Show zone gathering materials",
			function() return db.mapBannerGather ~= false end,
			function(v)
				db.mapBannerGather = v
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.NotifySetting then ns.NotifySetting("mapBannerGather") end
				if ns.InvalidateMapBanner then ns.InvalidateMapBanner() end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Show Mining ores, Herbalism herbs, Skinning leather tiers, and Fishing catches below the coordinates in the bottom map banner.")
		StyleCheckbox(opt, PAD_X, -346, COL_W, "Only my gathering professions",
			function() return db.mapBannerMyProfOnly == true end,
			function(v)
				db.mapBannerMyProfOnly = v
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.NotifySetting then ns.NotifySetting("mapBannerMyProfOnly") end
				if ns.RefreshBannerProfessions then ns.RefreshBannerProfessions() end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Filter the bottom map banner's gathering materials and painted farming node clusters (outside the Gathering tab) to only the gathering professions learned by this character.")
		StyleCheckbox(opt, PAD_X, -372, COL_W, "Show farming node clusters",
			function() return db.farmClusters == true end,
			function(v)
				if ns.SetFarmClusters then
					ns.SetFarmClusters(v)
				else
					db.farmClusters = v
					ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
					if ns.NotifySetting then ns.NotifySetting("farmClusters") end
					if ns.Refresh then ns.Refresh() end
				end
			end,
			"Paint known high-density Mining (gold), Herbalism (green), and Fishing (blue) node clusters directly on the world map (/dmap clusters). Hover for materials; Shift/Ctrl-click to set a waypoint.")

		Header(opt, "Map Tracking & Filters", COL2_X, -48, COL_W)
		local ty = -70
		if ns.BLIZZ_MAP_FILTERS and ns.GetBlizzMapFilter and ns.SetBlizzMapFilter then
			for _, fdef in ipairs(ns.BLIZZ_MAP_FILTERS) do
				if fdef.cvar or fdef.minimapFilter then
					local fKey = fdef.key
					StyleCheckbox(opt, COL2_X, ty, COL_W, fdef.label,
						function() return ns.GetBlizzMapFilter(fKey) == true end,
						function(v)
							if ns.SetBlizzMapFilter(fKey, v) then
								ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
								if ns.NotifySetting then ns.NotifySetting(fKey) end
								if ns.OnLayerChanged then ns.OnLayerChanged() end
							end
						end,
						fdef.tip)
					ty = ty - 26
				end
			end
		end
		StyleCheckbox(opt, COL2_X, ty, COL_W, "Track only my zone's quests",
			function() return db.trackMyZone ~= false end,
			function(v)
				db.trackMyZone = v
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.NotifySetting then ns.NotifySetting("trackMyZone") end
				if ns.TrackZoneQuests then ns.TrackZoneQuests(true) end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Objective Tracker follows quests for your current zone; check or pin quests to keep them tracked across zones.")
		ty = ty - 26
		StyleCheckbox(opt, COL2_X, ty, COL_W, "Show party quest numbers",
			function() return db.groupQuestCount ~= false end,
			function(v)
				db.groupQuestCount = v
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.NotifySetting then ns.NotifySetting("groupQuestCount") end
				if ns.RefreshGroupQuestCounts then ns.RefreshGroupQuestCounts() elseif ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"While grouped, show a brass number badge beside quests showing how many group members are on that quest.")
		ty = ty - 26
		StyleCheckbox(opt, COL2_X, ty, COL_W, "Shimmer nearby harvest nodes",
			function() return db.nodeShimmer == true end,
			function(v)
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.SetNodeShimmer then ns.SetNodeShimmer(v) else db.nodeShimmer = v end
				if ns.NotifySetting then ns.NotifySetting("nodeShimmer") end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Add a golden loot-style sparkle shimmer to nearby herbs, mining veins, and chests when facing them (uses Blizzard's soft-interact icon; restores your original settings when turned off).")
		ty = ty - 32
		Header(opt, "Quest List", COL2_X, ty, COL_W)
		ty = ty - 22
		StyleCheckbox(opt, COL2_X, ty, COL_W, "Show only tracked quests",
			function() return db.trackerTrackedOnly == true end,
			function(v)
				db.trackerTrackedOnly = v
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.NotifySetting then ns.NotifySetting("trackerTrackedOnly") end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"In Tracker & Log, hide untracked Quest Log quests and show only currently tracked, pinned, focused, and ready quests.")
		ty = ty - 26
		StyleCheckbox(opt, COL2_X, ty, COL_W, "Minimal quest info",
			function() return db.minimalQuestInfo == true end,
			function(v)
				db.minimalQuestInfo = v
				ns.Sound(v and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
				if ns.NotifySetting then ns.NotifySetting("minimalQuestInfo") end
				if ns.OnLayerChanged then ns.OnLayerChanged() end
			end,
			"Show only the quest row itself in quest lists (hides quest chains, chain steps, reward items, and extra Starter/XP columns).")

		local dockBtn = PanelButton(opt, "Reset Window", COL_W)
		dockBtn:SetPoint("BOTTOMLEFT", PAD_X, 46)
		AddTip(dockBtn, "Reset the map window position and default map & panel sizes (/dmap reset).")
		dockBtn:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			if ns.ResetPanelPosition then ns.ResetPanelPosition() end
		end)

		local resetBtn = PanelButton(opt, "Reset Look", 112)
		resetBtn:SetPoint("BOTTOMLEFT", PAD_X, 18)
		resetBtn:SetScript("OnClick", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			db.panelScale = 1.0
			db.background = 0.8
			db.backgroundStyle = "dark"
			db.pinScale = 1.0
			for _, k in ipairs({ "panelScale", "background", "backgroundStyle", "pinScale" }) do
				ns.NotifySetting(k)
			end
			if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
			RefreshAll()
			if ns.Refresh then ns.Refresh() end
		end)

		local allBtn = PanelButton(opt, "All Settings", 112)
		allBtn:SetPoint("BOTTOMLEFT", PAD_X + 124, 18)
		allBtn:SetScript("OnClick", function()
			ns.ToggleOptions()
		end)

		opt:SetScript("OnShow", function()
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
			RefreshAll()
			if ns.SyncStyleButton then ns.SyncStyleButton() end
		end)
		opt:SetScript("OnHide", function()
			if ns.SyncStyleButton then ns.SyncStyleButton() end
		end)
	end

	function ns.IsStyleDialogOpen()
		return (opt ~= nil and opt:IsShown()) == true
	end

	function ns.RefreshStyleDialog()
		if opt and opt:IsShown() then
			RefreshAll()
		end
	end

	function ns.HideStyleDialog()
		if opt and opt:IsShown() then opt:Hide() end
	end

	function ns.ToggleStyleDialog()
		if not ns.db then return end
		if not opt then BuildStyleDialog() end
		if opt:IsShown() then
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
			opt:Hide()
		else
			PlaceStyleDialog()
			opt:Show()
		end
	end
end
