-- daves_battletext / EditMode.lua
-- Attaches all 5 scrolling battle text lanes to Blizzard Edit Mode via the unmodified
-- kit EditModeDialog.lua (outline, magnetic snapping, shared per-lane settings dialog,
-- and /dbt unlock drag support without hand-rolled snapping).

local _, ns = ...

local state = {
	dialog = nil,
	handles = {},
	activeLane = "outgoing",
}

local function CurrentLaneCfg()
	return ns.db and ns.db.lanes and ns.db.lanes[state.activeLane]
end

local function SaveLanePosition(laneKey, frame)
	local cfg = ns.db and ns.db.lanes and ns.db.lanes[laneKey]
	if not (cfg and frame) then return end
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if point and relPoint then
		cfg.pos = { point, relPoint, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) }
	end
end

local function ResetLane(laneKey)
	local cfg = ns.db and ns.db.lanes and ns.db.lanes[laneKey]
	local meta = ns.LANE_META[laneKey]
	if not (cfg and meta) then return end
	cfg.width = meta.width
	cfg.height = meta.height
	cfg.font = meta.font or (ns.DEFAULTS and ns.DEFAULTS.font) or "bebas"
	cfg.style = meta.style
	cfg.dir = meta.dir
	cfg.fontSize = meta.fontSize
	cfg.speed = meta.speed or 1.0
	cfg.pos = { "CENTER", "CENTER", meta.defaultX, meta.defaultY }
	ns.ApplyLaneLayout(laneKey)
	ns.UpdateLaneUnlockVisuals()
	if state.dialog and state.dialog:IsShown() then
		state.dialog:Refresh()
	end
	if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
end

local function CreateSharedLaneDialog()
	local d = ns.EditMode.CreateDialog("DavesBattleTextEditDialog", "Battle Text Lane")

	local origOpenFor = d.OpenFor
	function d:OpenFor(frame, title)
		if frame and frame.laneKey then
			state.activeLane = frame.laneKey
		end
		local meta = ns.LANE_META[state.activeLane]
		origOpenFor(self, frame, title or (meta and meta.label))
	end

	d:AddCheckbox({
		label = "Lane enabled",
		tooltip = "Show scrolling combat text in this lane.",
		get = function()
			local cfg = CurrentLaneCfg()
			return cfg and cfg.enabled == true
		end,
		set = function(v)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.enabled = v
				ns.UpdateLaneUnlockVisuals()
				if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
			end
		end,
	})

	d:AddButtonGrid({
		label = "Animation",
		columns = 3,
		buttons = ns.ANIM_STYLES,
		onClick = function(key)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.style = key
				ns.TestLane(state.activeLane)
				if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
			end
		end,
		isActive = function(key)
			local cfg = CurrentLaneCfg()
			return cfg and cfg.style == key
		end,
	})

	d:AddButtonGrid({
		label = "Direction",
		columns = 2,
		buttons = ns.DIRECTIONS,
		onClick = function(key)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.dir = key
				ns.TestLane(state.activeLane)
				if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
			end
		end,
		isActive = function(key)
			local cfg = CurrentLaneCfg()
			return cfg and cfg.dir == key
		end,
	})

	d:AddButtonGrid({
		label = "Transition In",
		columns = 5,
		buttons = ns.TRANSITIONS_IN,
		onClick = function(key)
			if not ns.db then return end
			ns.db.transitionIn = key
			ns.TestLane(state.activeLane)
			if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
		end,
		isActive = function(key)
			return ns.db and (ns.db.transitionIn or "none") == key
		end,
	})

	d:AddButtonGrid({
		label = "Transition Out",
		columns = 5,
		buttons = ns.TRANSITIONS_OUT,
		onClick = function(key)
			if not ns.db then return end
			ns.db.transitionOut = key
			ns.TestLane(state.activeLane)
			if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
		end,
		isActive = function(key)
			return ns.db and (ns.db.transitionOut or "none") == key
		end,
	})

	d:AddButtonGrid({
		label = "Font",
		columns = 3,
		buttons = {
			{ key = "prev", text = "< Prev" },
			{ key = "next", text = "Next >" },
			{ key = "all", text = "All Fonts..." },
		},
		onClick = function(key)
			if key == "all" then
				if state.dialog and state.dialog:IsShown() then state.dialog:Hide() end
				if ns.OpenOptionsTab then ns.OpenOptionsTab("fonts", state.activeLane) end
				return
			end
			local cfg = CurrentLaneCfg()
			if not cfg then return end
			local delta = (key == "prev") and -1 or 1
			local curFont = ns.GetLaneFontKey(state.activeLane)
			ns.SetLaneFontKey(state.activeLane, ns.GetNextFontKey(curFont, delta))
			ns.TestLane(state.activeLane)
			if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
		end,
	})

	d:AddNote({
		text = function()
			local label, idx, total = ns.GetFontLabel(ns.GetLaneFontKey(state.activeLane))
			return string.format("Lane font: %s (%d / %d)", label, idx, total)
		end,
	})

	d:AddSlider({
		label = "Font size",
		min = 10, max = 42, step = 1, format = "%d",
		get = function()
			local cfg = CurrentLaneCfg()
			return (cfg and cfg.fontSize) or 18
		end,
		set = function(v)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.fontSize = v
				if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
			end
		end,
	})

	d:AddSlider({
		label = "Lane speed",
		min = 0.25, max = 2.00, step = 0.05, format = "%.2fx",
		get = function()
			local cfg = CurrentLaneCfg()
			local meta = ns.LANE_META[state.activeLane]
			return (cfg and cfg.speed) or (meta and meta.speed) or 1.0
		end,
		set = function(v)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.speed = v
				if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
			end
		end,
	})

	d:AddButtonGrid({
		label = "Skill icon",
		columns = 3,
		buttons = {
			{ key = "off", text = "Off" },
			{ key = "left", text = "Left" },
			{ key = "right", text = "Right" },
		},
		onClick = function(key)
			if not ns.db then return end
			if key == "off" then
				ns.db.showIcons = false
			else
				ns.db.showIcons = true
				ns.db.iconSide = key
			end
			if ns.NotifyIconSettings then ns.NotifyIconSettings() end
			if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
			ns.TestLane(state.activeLane)
		end,
		isActive = function(key)
			if not ns.db then return false end
			if key == "off" then return ns.db.showIcons == false end
			return (ns.db.showIcons ~= false) and ((ns.db.iconSide or "left") == key)
		end,
	})

	d:AddSlider({
		label = "Icon scale",
		min = 0.60, max = 1.80, step = 0.05,
		format = function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end,
		get = function()
			return (ns.db and ns.db.iconScale) or 1.0
		end,
		set = function(v)
			if not ns.db then return end
			ns.db.iconScale = v
			if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
		end,
	})

	d:AddCheckbox({
		label = "Include party / group damage",
		tooltip = "Off (default): in groups, track only your active target and pet's target. On: include party/raid hits on focus and all visible enemy nameplates.",
		get = function()
			return ns.db and ns.db.showPartyDamage == true
		end,
		set = function(v)
			if not ns.db then return end
			ns.db.showPartyDamage = v
			if ns.NotifyPartyDamageSetting then ns.NotifyPartyDamageSetting() end
			if ns.RefreshOptionsWindow then ns.RefreshOptionsWindow() end
		end,
	})

	d:AddSlider({
		label = "Width",
		min = 110, max = 500, step = 10, format = "%d",
		get = function()
			local cfg = CurrentLaneCfg()
			return (cfg and cfg.width) or 220
		end,
		set = function(v)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.width = v
				ns.ApplyLaneLayout(state.activeLane)
			end
		end,
	})

	d:AddSlider({
		label = "Height",
		min = 70, max = 400, step = 10, format = "%d",
		get = function()
			local cfg = CurrentLaneCfg()
			return (cfg and cfg.height) or 180
		end,
		set = function(v)
			local cfg = CurrentLaneCfg()
			if cfg then
				cfg.height = v
				ns.ApplyLaneLayout(state.activeLane)
			end
		end,
	})

	d:AddButton({
		text = "Test this lane",
		onClick = function()
			ns.TestLane(state.activeLane)
		end,
	})

	d:AddButton({
		text = "Reset lane",
		onClick = function()
			ResetLane(state.activeLane)
		end,
	})

	return d
end

function ns.RefreshEditDialog()
	if state.dialog and state.dialog:IsShown() then
		state.dialog:Refresh()
	end
end

function ns.RefreshEditHandles()
	for i = 1, #state.handles do
		state.handles[i]:Update()
	end
	local inEdit = EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive()
	if not ns.unlocked and not inEdit and state.dialog and state.dialog:IsShown() then
		state.dialog:Hide()
	end
end

function ns.InitEditMode()
	if not (ns.EditMode and ns.EditMode.Attach and ns.EditMode.CreateDialog) then return end

	state.dialog = CreateSharedLaneDialog()

	for i = 1, #ns.LANE_ORDER do
		local k = ns.LANE_ORDER[i]
		local frame = ns.lanes[k]
		local meta = ns.LANE_META[k]
		if frame and meta then
			local handle = ns.EditMode.Attach(frame, {
				label = meta.label,
				dialog = state.dialog,
				canMove = function() return ns.unlocked == true end,
				onMoved = function(f) SaveLanePosition(k, f) end,
				onReset = function() ResetLane(k) end,
			})
			state.handles[#state.handles + 1] = handle
		end
	end

	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("EditMode.Enter", function()
			ns.UpdateLaneUnlockVisuals()
		end, ns)
		EventRegistry:RegisterCallback("EditMode.Exit", function()
			ns.UpdateLaneUnlockVisuals()
			if ns.SyncOptionsStrata then ns.SyncOptionsStrata() end
		end, ns)
	end
end
