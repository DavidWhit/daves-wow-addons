-- daves_stancebars / Options.lua
-- Blizzard Settings panel (Esc > Options > AddOns > Dave's Stance Bars),
-- two-way synced with /stancebars via a re-entrancy guard.

local ADDON, ns = ...

local optState = {
	category = nil,
	syncingSettings = false,
}

function ns.NotifySettingChanged(key)
	if not (key and Settings and Settings.NotifyUpdate and SettingsPanel and SettingsPanel:IsShown()) then
		return
	end
	local was = optState.syncingSettings
	optState.syncingSettings = true
	pcall(Settings.NotifyUpdate, ADDON .. "_" .. key)
	optState.syncingSettings = was
end

function ns.InitOptions()
	if optState.category then return end
	if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end

	local category = Settings.RegisterVerticalLayoutCategory("Dave's Stance Bars")
	optState.category = category

	-- IMPORTANT (Forever taint rule): keep addSearchTags = false and register via Settings.RegisterInitializer
	-- so initializer.searchTags is never written outside SettingsInbound's secure AttributeDelegate
	-- (otherwise searching in Esc > Options taints Blizzard's search-result controls and breaks Edit Mode).
	if Settings.RegisterInitializer and CreateSettingsButtonInitializer then
		Settings.RegisterInitializer(category, CreateSettingsButtonInitializer(
			"Stance Bar Configurator",
			"Open /stancebars",
			function()
				if ns.OpenConfigUI then ns.OpenConfigUI() end
			end,
			"Open the Dave's Stance Bars window to save/restore Action Bar 1 layouts, pick which Bars 2-8 swap on stance change, and edit per-stance skills.",
			false
		))
	end

	local function AddBool(key, name, tooltip, defaultVal, onChange)
		local setting = Settings.RegisterAddOnSetting(
			category,
			ADDON .. "_" .. key,
			key,
			ns.db,
			Settings.VarType.Boolean,
			name,
			defaultVal
		)
		Settings.CreateCheckbox(category, setting, tooltip)
		setting:SetValueChangedCallback(function()
			if optState.syncingSettings then return end
			if onChange then onChange() end
			if ns.RefreshConfigUI then ns.RefreshConfigUI() end
		end)
	end

	AddBool(
		"enabled",
		"Enable stance action bar swapping",
		"Master toggle for swapping configured Blizzard action bars (Bars 2-8) when changing stance or form on this character.",
		true,
		function() ns.RebuildDriver() end
	)

	AddBool(
		"perSpec",
		"Separate Dual Spec profiles (Primary / Secondary)",
		"Store independent stance bar mappings and saved skill layouts for Primary Spec and Secondary Spec.",
		true,
		function()
			if ns.SyncViewedSpec then ns.SyncViewedSpec() end
			ns.RebuildDriver()
		end
	)

	AddBool(
		"autoLoadOnSpecChange",
		"Auto-load saved skill layouts on Dual Spec switch",
		"When switching between Primary and Secondary Spec out of combat, automatically restore that spec's saved stance layouts (including Action Bar 1 if enabled) onto their action bar pages.",
		true
	)

	AddBool(
		"announceSpecLoad",
		"Announce loaded spec layouts in chat",
		"Print a brief chat summary when saved bar layouts are loaded after switching Dual Spec.",
		true
	)

	Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
	if InCombatLockdown() then
		ns.Print("Cannot open Blizzard Settings during combat; opening /stancebars instead.")
		if ns.OpenConfigUI then ns.OpenConfigUI() end
		return
	end
	if optState.category and Settings and Settings.OpenToCategory then
		Settings.OpenToCategory(optState.category:GetID())
	elseif ns.OpenConfigUI then
		ns.OpenConfigUI()
	end
end
