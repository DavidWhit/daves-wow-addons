-- daves_swap / Options.lua
-- Blizzard Esc > Options > AddOns > Dave's Swap vertical layout category.
-- Strictly taint-safe: addSearchTags = false on button initializers + Settings.RegisterInitializer,
-- and syncingSettings re-entrancy guard around Settings.NotifyUpdate.

local ADDON, ns = ...

local state = {
	category = nil,
	syncingSettings = false,
	settingKeys = {},
}

local function NotifySetting(key)
	if not (Settings and Settings.NotifyUpdate and SettingsPanel and SettingsPanel:IsShown()) then
		return
	end
	state.syncingSettings = true
	pcall(Settings.NotifyUpdate, ADDON .. "_" .. key)
	state.syncingSettings = false
end

function ns.SyncOptionsUI()
	if not (SettingsPanel and SettingsPanel:IsShown()) then return end
	for i = 1, #state.settingKeys do
		NotifySetting(state.settingKeys[i])
	end
end

local function AddCheckbox(category, key, label, tooltip, defaultVal, onChanged)
	state.settingKeys[#state.settingKeys + 1] = key
	local setting = Settings.RegisterAddOnSetting(
		category,
		ADDON .. "_" .. key,
		key,
		ns.db,
		Settings.VarType.Boolean,
		label,
		defaultVal
	)
	Settings.CreateCheckbox(category, setting, tooltip)
	setting:SetValueChangedCallback(function(_, value)
		if state.syncingSettings then return end
		if onChanged then onChanged(value) end
		ns.NotifyUI()
	end)
	return setting
end

local function AddSlider(category, key, label, tooltip, minV, maxV, step, defaultVal, fmtFn, onChanged)
	state.settingKeys[#state.settingKeys + 1] = key
	local setting = Settings.RegisterAddOnSetting(
		category,
		ADDON .. "_" .. key,
		key,
		ns.db,
		Settings.VarType.Number,
		label,
		defaultVal
	)
	local opts = Settings.CreateSliderOptions(minV, maxV, step)
	opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, fmtFn)
	Settings.CreateSlider(category, setting, opts, tooltip)
	setting:SetValueChangedCallback(function(_, value)
		if state.syncingSettings then return end
		if onChanged then onChanged(value) end
		ns.NotifyUI()
	end)
	return setting
end

function ns.InitOptions()
	local category = Settings.RegisterVerticalLayoutCategory("Dave's Swap")
	state.category = category

	-- Launch main HUD panel button (addSearchTags = false + Settings.RegisterInitializer: taint-safe).
	if CreateSettingsButtonInitializer and Settings.RegisterInitializer then
		local openBtn = CreateSettingsButtonInitializer(
			"Open Panel",
			"Toggle /swap Panel",
			function()
				if ns.TogglePanel then ns.TogglePanel() end
			end,
			"Open or close the Dave's Swap control panel.",
			false
		)
		Settings.RegisterInitializer(category, openBtn)
	end

	AddCheckbox(
		category,
		"hosting",
		"Host layer swaps",
		"Automatically invite solo players in your zone who ask for another layer.",
		true,
		function(v)
			if ns.SetHosting then ns.SetHosting(v == true, "options") end
		end
	)

	AddCheckbox(
		category,
		"hostOnLogin",
		"Enable Host on fresh login",
		"Turn Host back on automatically when starting a new play session (stays off across /reload).",
		true
	)

	-- Combat pause dropdown
	state.settingKeys[#state.settingKeys + 1] = "combatPauseMode"
	local combatSetting = Settings.RegisterAddOnSetting(
		category,
		ADDON .. "_combatPauseMode",
		"combatPauseMode",
		ns.db,
		Settings.VarType.String,
		"Pause hosting in combat",
		"elites"
	)
	local function CombatOptions()
		local container = Settings.CreateControlTextContainer()
		container:Add("elites", "Elites, rares, bosses & PvP")
		container:Add("all", "All combat")
		container:Add("off", "Never pause")
		return container:GetData()
	end
	Settings.CreateDropdown(
		category,
		combatSetting,
		CombatOptions,
		"Choose when automatic hosting pauses during combat."
	)
	combatSetting:SetValueChangedCallback(function()
		if state.syncingSettings then return end
		ns.NotifyUI()
	end)

	AddCheckbox(
		category,
		"skipNear",
		"Skip askers near you",
		"Skip swap requests from players standing close to your position so nobody lands on your spot.",
		false
	)

	AddSlider(
		category,
		"skipNearYards",
		"Nearby skip distance",
		"Minimum distance in yards when Skip askers near you is enabled.",
		50, 200, 10, 150,
		function(v) return ("%d yd"):format(math.floor(v + 0.5)) end
	)

	AddCheckbox(
		category,
		"autoLeave",
		"Auto-leave host group after swap",
		"Automatically leave the host's group shortly after your shard transfer completes.",
		true
	)

	AddSlider(
		category,
		"autoLeaveDelay",
		"Auto-leave delay",
		"Seconds to wait after joining/transferring before leaving the host's group automatically (0.0s = instant on shard transfer).",
		0.0, 10.0, 0.5, 0.5,
		function(v) return v <= 0.01 and "Instant" or ("%.1fs"):format(v) end
	)

	AddCheckbox(
		category,
		"guildLast",
		"Ask guildmates last",
		"When searching your zone with /who, ask players outside your guild first.",
		true
	)

	AddCheckbox(
		category,
		"layerSwapInterop",
		"LayerSwap peer compatibility",
		"Allow exchanging rule-compliant Forever layer requests with LayerSwap hosts (auto-disabled if LayerSwap is also loaded).",
		true
	)

	AddCheckbox(
		category,
		"hideSwapChat",
		"Hide tagged swap chat lines",
		"Filter outgoing <LS ...> layer-request lines from other players out of chat frames.",
		true
	)

	AddCheckbox(
		category,
		"greetEnabled",
		"Thank host in party chat",
		"Say a short thank-you message in party chat after a successful layer swap.",
		false
	)

	AddCheckbox(
		category,
		"showMiniBar",
		"Show Mini Bar",
		"Show the compact Edit Mode layer status bar on screen.",
		true,
		function()
			if ns.ApplyMiniBarVisibility then ns.ApplyMiniBarVisibility() end
		end
	)

	AddCheckbox(
		category,
		"miniOneLine",
		"One-line Mini Bar",
		"Display the Mini Bar on a single compact row instead of two lines.",
		false,
		function()
			if ns.LayoutMiniBar then ns.LayoutMiniBar() end
		end
	)

	AddSlider(
		category,
		"miniOpacity",
		"Mini Bar opacity",
		"Background opacity for the Mini Bar.",
		0, 100, 5, 78,
		function(v) return ("%d%%"):format(math.floor(v + 0.5)) end,
		function()
			if ns.ApplyMiniBarStyle then ns.ApplyMiniBarStyle() end
		end
	)

	AddSlider(
		category,
		"panelOpacity",
		"Panel opacity",
		"Background opacity for the main /swap panel.",
		30, 100, 5, 90,
		function(v) return ("%d%%"):format(math.floor(v + 0.5)) end,
		function()
			if ns.ApplyPanelStyle then ns.ApplyPanelStyle() end
		end
	)

	Settings.RegisterAddOnCategory(category)
end

function ns:OpenOptions()
	if InCombatLockdown() then
		ns.Print("Options open after combat.")
		return
	end
	if state.category then
		Settings.OpenToCategory(state.category:GetID())
	end
end
