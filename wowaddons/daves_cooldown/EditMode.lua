-- daves_cooldown / EditMode.lua
-- All placement, resizing, and settings live exclusively in Blizzard's Edit Mode,
-- using the kit's shared EditModeDialog.lua (outline, magnetic snapping, settings dialog).

local _, ns = ...

local ui = {
	frame = nil,
	selection = nil,
	grip = nil,
	dialog = nil,
}

function ns:RefreshEditDialog()
	if ui.dialog and ui.dialog:IsShown() then
		ui.dialog:Refresh()
	end
end

local function FinishResize()
	local f = ui.frame
	local grip = ui.grip
	if not (f and grip and grip.resizing) then return end
	grip.resizing = nil
	grip:SetScript("OnUpdate", nil)
	local x, y = f:GetCenter()
	if x and y then
		f:ClearAllPoints()
		f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
		ns:SavePosition()
	end
end

---------------------------------------------------------------------------
-- Dragging & corner resizing with Blizzard Edit Mode magnetic snapping
---------------------------------------------------------------------------
local function DragUpdate()
	local f = ui.frame
	local scale, uiScale = f:GetEffectiveScale(), UIParent:GetEffectiveScale()
	local k = scale / uiScale
	local cx, cy = GetCursorPosition()
	local x, y = (cx - f.grabX) / uiScale, (cy - f.grabY) / uiScale
	local w, h = ns:FrameSize()
	w, h = w * k, h * k
	local left, bottom = x - w / 2, y - h / 2
	if not IsShiftKeyDown() then
		left, bottom = ns.EditMode.SnapRect(f, left, bottom, w, h)
	end
	local W, H = UIParent:GetWidth(), UIParent:GetHeight()
	if W and H and W > w and H > h then
		left = ns.Clamp(left, 0, W - w)
		bottom = ns.Clamp(bottom, 0, H - h)
	end
	x, y = left + w / 2, bottom + h / 2
	f:ClearAllPoints()
	f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / k, y / k)
end

local function ResizeUpdate()
	local f = ui.frame
	local grip = ui.grip
	local scale, uiScale = f:GetEffectiveScale(), UIParent:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	local right, bottom = (cx - grip.offX) / uiScale, (cy - grip.offY) / uiScale
	if not IsShiftKeyDown() then
		right = ns.EditMode.SnapEdge(right, true)
		bottom = ns.EditMode.SnapEdge(bottom, false)
	end
	local rawW = (right * uiScale - grip.left) / scale
	local rawH = (grip.top - bottom * uiScale) / scale
	local pad = ns.TRACK_CROSS_PAD
	local spec = ns.GetDirectionSpec(ns.db.direction or "rtl")
	if spec.vertical then
		ns.db.iconSize = ns.Clamp(math.floor(rawW - pad + 0.5), ns.MIN_ICON, ns.MAX_ICON)
		ns.db.length = ns.Clamp(math.floor(rawH + 0.5), ns.MIN_LENGTH, ns.MAX_LENGTH)
	else
		ns.db.length = ns.Clamp(math.floor(rawW + 0.5), ns.MIN_LENGTH, ns.MAX_LENGTH)
		ns.db.iconSize = ns.Clamp(math.floor(rawH - pad + 0.5), ns.MIN_ICON, ns.MAX_ICON)
	end
	ns:Layout()
	if ui.dialog and ui.dialog:IsShown() then
		ui.dialog:RefreshValues()
	end
end

---------------------------------------------------------------------------
-- Edit Mode settings dialog (shared kit chrome via EditModeDialog.lua)
---------------------------------------------------------------------------
local function CreateDialog()
	local d = ns.EditMode.CreateDialog("DavesCooldownEditDialog", "Dave's Cooldown")
	local db = ns.db

	d:AddButtonGrid({
		label = "Direction",
		columns = 2,
		buttons = ns.DIRECTIONS,
		onClick = function(key)
			db.direction = key
			ns:Layout()
		end,
		isActive = function(key) return (db.direction or "rtl") == key end,
	})

	d:AddSlider({
		label = "Track length",
		min = ns.MIN_LENGTH, max = ns.MAX_LENGTH, step = 5, format = "%d",
		get = function() return db.length or 340 end,
		set = function(v) db.length = v; ns:Layout() end,
	})

	d:AddSlider({
		label = "Icon size",
		min = ns.MIN_ICON, max = ns.MAX_ICON, step = 1, format = "%d",
		get = function() return db.iconSize or 36 end,
		set = function(v) db.iconSize = v; ns:Layout() end,
	})

	d:AddSlider({
		label = "Scale",
		min = 0.5, max = 2.0, step = 0.05, format = "%.2f",
		get = function() return db.scale or 1.0 end,
		set = function(v) db.scale = v; ns:Layout() end,
	})

	d:AddSlider({
		label = "Max time (s)",
		min = ns.MIN_TIME, max = ns.MAX_TIME, step = 5, format = "%d",
		get = function() return db.maxTime or 60 end,
		set = function(v) db.maxTime = v; ns:Layout() end,
	})

	d:AddCheckbox({
		label = "Show track bar",
		tooltip = "Display the dark track strip and ready-line behind moving cooldown icons.",
		get = function() return db.showTrack ~= false end,
		set = function(v) db.showTrack = v; ns:Layout() end,
	})

	d:AddCheckbox({
		label = "Show time scale",
		tooltip = "Display time tick marks and second/minute labels along the cooldown bar.",
		get = function() return db.showScale ~= false end,
		set = function(v) db.showScale = v; ns:Layout() end,
	})

	d:AddCheckbox({
		label = "Show timer text",
		tooltip = "Display remaining seconds on each cooldown icon.",
		get = function() return db.showTimer ~= false end,
		set = function(v) db.showTimer = v; ns:WakeTimeline() end,
	})

	d:AddButtonGrid({
		label = "Tracked skills",
		columns = 3,
		buttons = {
			{ key = "bars", text = "Action Bars" },
			{ key = "spellbook", text = "Spellbook" },
			{ key = "both", text = "Both" },
		},
		onClick = function(key)
			db.source = key
			ns:ScanTrackedSources()
			ns:RefreshCooldowns(false)
		end,
		isActive = function(key) return (db.source or "bars") == key end,
	})

	d:AddCheckbox({
		label = "Track equipped trinkets",
		tooltip = "Include equipped trinkets (slots 13 and 14) on the cooldown timeline.",
		get = function() return db.trackTrinkets ~= false end,
		set = function(v)
			db.trackTrinkets = v
			ns:ScanTrackedSources()
			ns:RefreshCooldowns(false)
		end,
	})

	d:AddCheckbox({
		label = "Show ready skills",
		tooltip = "Show watched skill icons in a fixed order beside the cooldown bar, greying them out while on cooldown.",
		get = function() return db.showReady ~= false end,
		set = function(v) db.showReady = v; ns:RefreshReadyTray() end,
	})

	d:AddButtonGrid({
		label = "Ready position",
		columns = 4,
		buttons = ns.READY_POSITIONS,
		onClick = function(key)
			db.readyPos = key
			ns:RefreshReadyTray()
		end,
		isActive = function(key) return (db.readyPos or "left") == key end,
	})

	d:AddSlider({
		label = "Ready icon size",
		min = ns.MIN_READY_ICON, max = ns.MAX_READY_ICON, step = 1, format = "%d",
		get = function() return db.readyIconSize or 32 end,
		set = function(v) db.readyIconSize = v; ns:RefreshReadyTray() end,
	})

	d:AddButton({
		text = "Manage ready skills...",
		tooltip = "Pick and order the skills and trinkets shown in the Ready Skills tray (saved per character).",
		onClick = function() ns:OpenReadyPicker() end,
	})

	d:AddButton({
		text = "Reset position and size",
		onClick = function() ns:ResetLayout() end,
	})

	ui.dialog = d
end

function ns:OpenSettings()
	if not ui.dialog then CreateDialog() end
	ui.dialog:OpenFor(ui.frame)
end

---------------------------------------------------------------------------
-- Edit Mode enter / exit handling (exclusively editable while in Edit Mode)
---------------------------------------------------------------------------
local function SetEditMode(active)
	ns.inEditMode = active
	if not ui.selection then return end

	ui.selection:SetShown(active)
	ui.grip:SetShown(active)
	ui.frame:EnableMouse(active)
	if active then
		ui.frame:RegisterForDrag("LeftButton")
		ns:StartEditPreview()
	else
		ui.frame:RegisterForDrag()
		ui.frame:SetScript("OnUpdate", nil)
		if ui.frame.dragged then
			ui.frame.dragged = nil
			ns:SavePosition()
		end
		FinishResize()
		if ui.dialog then ui.dialog:Hide() end
		if ns.CloseReadyPicker then ns:CloseReadyPicker() end
		GameTooltip:Hide()
		ns:StopEditPreview()
	end
end

function ns:InitEditMode()
	local f = ns.frame
	ui.frame = f

	local sel = ns.EditMode.CreateSelection(f, "Dave's Cooldown")
	ui.selection = sel

	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", 4, -4)
	grip:SetFrameLevel(sel:GetFrameLevel() + 5)
	grip:SetIgnoreParentAlpha(true)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:Hide()
	grip:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" or not ns.inEditMode then return end
		local l, t, r, b = f:GetLeft(), f:GetTop(), f:GetRight(), f:GetBottom()
		if not (l and t and r and b) then return end
		local scale = f:GetEffectiveScale()
		local left, top = l * scale, t * scale
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
		local cx, cy = GetCursorPosition()
		self.left, self.top = left, top
		self.offX = cx - r * scale
		self.offY = cy - b * scale
		self.resizing = true
		self:SetScript("OnUpdate", ResizeUpdate)
	end)
	grip:SetScript("OnMouseUp", function(self)
		if not self.resizing then return end
		FinishResize()
		ns:RefreshEditDialog()
	end)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Resize")
		GameTooltip:AddLine("Drag to change track length and icon size. Hold Shift to ignore the grid.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ui.grip = grip

	f:SetMovable(true)
	f:SetScript("OnDragStart", function(self)
		if not ns.inEditMode then return end
		local ox, oy = self:GetCenter()
		if not (ox and oy) then return end
		local scale = self:GetEffectiveScale()
		local cx, cy = GetCursorPosition()
		self.grabX, self.grabY = cx - ox * scale, cy - oy * scale
		self.dragged = true
		self:SetScript("OnUpdate", DragUpdate)
	end)
	f:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		ns:SavePosition()
	end)
	f:SetScript("OnMouseUp", function(self, button)
		if not ns.inEditMode then return end
		if self.dragged then
			self.dragged = nil
		elseif button == "LeftButton" then
			ns:OpenSettings()
		elseif button == "RightButton" then
			ns:ResetLayout()
		end
	end)
	f:SetScript("OnEnter", function(self)
		if not ns.inEditMode then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Dave's Cooldown")
		GameTooltip:AddLine("Click for settings. Drag to move (snaps to the Edit Mode grid; hold Shift to place freely). Drag the corner to resize. Right-click to reset.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)

	if EventRegistry then
		EventRegistry:RegisterCallback("EditMode.Enter", function() SetEditMode(true) end, ns)
		EventRegistry:RegisterCallback("EditMode.Exit", function() SetEditMode(false) end, ns)
	end
end
