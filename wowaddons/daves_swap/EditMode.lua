-- daves_swap / EditMode.lua
-- Wires the Mini Bar into Blizzard's Edit Mode using the kit's unmodified EditModeDialog.lua.

local _, ns = ...

local DEFAULT_POS = { point = "TOP", relPoint = "TOP", x = 0, y = -120 }

local function ApplyPosition(frame)
	local pos = ns.db.pos or DEFAULT_POS
	frame:ClearAllPoints()
	frame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
end

function ns:InitEditMode(frame)
	ApplyPosition(frame)
	frame:SetScale(ns.Clamp(tonumber(ns.db.scale) or 1.0, 0.60, 1.60))

	local dialog = ns.EditMode.CreateDialog("daves_swapEditDialog", "Dave's Swap")
	dialog:AddSlider({
		label = "Scale",
		min = 0.60,
		max = 1.60,
		step = 0.05,
		format = "%.2f",
		get = function() return ns.Clamp(tonumber(ns.db.scale) or 1.0, 0.60, 1.60) end,
		set = function(v)
			ns.db.scale = v
			frame:SetScale(v)
		end,
	})
	dialog:AddSlider({
		label = "Background",
		min = 0,
		max = 100,
		step = 5,
		format = "%d%%",
		get = function() return ns.Clamp(tonumber(ns.db.miniOpacity) or 78, 0, 100) end,
		set = function(v)
			ns.db.miniOpacity = v
			if ns.ApplyMiniBarStyle then ns.ApplyMiniBarStyle() end
			ns.NotifyUI()
		end,
	})
	dialog:AddButtonGrid({
		label = "Layout",
		columns = 2,
		buttons = {
			{ key = "two", text = "Two lines" },
			{ key = "one", text = "One line" },
		},
		onClick = function(key)
			ns.db.miniOneLine = (key == "one")
			if ns.LayoutMiniBar then ns.LayoutMiniBar() end
			ns.NotifyUI()
			dialog:Refresh()
		end,
		isActive = function(key)
			return (key == "one") == (ns.db.miniOneLine == true)
		end,
	})
	dialog:AddCheckbox({
		label = "Show swap button",
		tooltip = "Show the clickable brass swap icon on the mini bar.",
		get = function() return ns.db.miniShowSwap ~= false end,
		set = function(v)
			ns.db.miniShowSwap = v and true or false
			if ns.LayoutMiniBar then ns.LayoutMiniBar() end
			ns.NotifyUI()
		end,
	})
	dialog:AddCheckbox({
		label = "Show mini bar",
		tooltip = "Display the compact layer status bar on screen.",
		get = function() return ns.db.showMiniBar ~= false end,
		set = function(v)
			ns.db.showMiniBar = v and true or false
			if ns.ApplyMiniBarVisibility then ns.ApplyMiniBarVisibility() end
			ns.NotifyUI()
		end,
	})
	dialog:AddButton({
		text = "Reset position",
		onClick = function()
			ns.db.pos = nil
			ApplyPosition(frame)
		end,
	})

	ns.editModeDialog = dialog
	ns.editMode = ns.EditMode.Attach(frame, {
		label = "Dave's Swap",
		dialog = dialog,
		onMoved = function(f)
			local point, _, relPoint, x, y = f:GetPoint(1)
			ns.db.pos = { point = point, relPoint = relPoint, x = x, y = y }
		end,
		onReset = function(f)
			ns.db.pos = nil
			ApplyPosition(f)
		end,
	})
end
