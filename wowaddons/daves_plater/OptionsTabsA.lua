-- daves_plater / OptionsTabsA.lua
-- Clean 2-column Plater-parity option panels (Plates & Combat primary tabs):
-- General, Enemy NPC, Enemy Player, Friendly, Target & Focus, and Threat & Execute.

local _, ns = ...

local L = ns.OPT_LAYOUT
local C1, C2, CW, FW = L.COL1_X, L.COL2_X, L.COL_W, L.FULL_W

local function FormatPct(v)
	return string.format("%d%%", math.floor(v * 100 + 0.5))
end

---------------------------------------------------------------------------
-- 1. Plates > General
---------------------------------------------------------------------------
ns.RegisterOptionsTab("general", function(p)
	local yL = ns.OptHeader(p, "Core Nameplate Behaviour", C1, -6, CW)
	yL = ns.OptCheckbox(p, "Enable Dave's Plater", C1, yL,
		function() return ns.db.enabled end, function(v) ns.db.enabled = v end, "enabled", true, CW)
	yL = ns.OptCheckbox(p, "Show enemy plates in combat only", C1, yL,
		function() return ns.db.combatOnlyEnemies end, function(v) ns.db.combatOnlyEnemies = v end, nil, true, CW)
	yL = ns.OptCheckbox(p, "Smooth health bar animation", C1, yL,
		function() return ns.db.smoothBars end, function(v) ns.db.smoothBars = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Health cutaway / damage-loss trail flash", C1, yL,
		function() return ns.db.cutawayEnabled end, function(v) ns.db.cutawayEnabled = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show incoming heals and absorb shields", C1, yL,
		function() return ns.db.showHealAbsorb end, function(v) ns.db.showHealAbsorb = v end, nil, nil, CW)

	yL = ns.OptHeader(p, "Quick Actions", C1, yL - 10, CW)
	local resetColBtn = ns.CreatePillButton(p, "Reset All Colors", 136, 22, function()
		ns.ResetPaletteColors()
	end)
	resetColBtn:SetPoint("TOPLEFT", p, "TOPLEFT", C1, yL)
	yL = yL - 30

	local yR = ns.OptHeader(p, "Window Styling (Dave's Sack)", C2, -6, CW)
	yR = ns.OptSlider(p, "Window Scale", C2, yR, CW, 0.50, 1.50, 0.05, FormatPct,
		function() return ns.db.windowScale or 1.0 end,
		function(v) ns.db.windowScale = v end,
		nil,
		function() ns.ApplyOptionsChrome() end)

	yR = ns.OptSlider(p, "Background Opacity", C2, yR, CW, 0.20, 1.00, 0.05, FormatPct,
		function() return ns.db.backgroundAlpha or 0.80 end,
		function(v)
			ns.db.backgroundAlpha = v
			ns.ApplyOptionsChrome()
		end)

	yR = ns.OptDropdown(p, "Background Style", C2, yR, CW, ns.BG_STYLES,
		function() return ns.db.backgroundStyle or "dark" end,
		function(k)
			ns.db.backgroundStyle = k
			ns.ApplyOptionsChrome()
		end)

	return math.max(math.abs(yL), math.abs(yR)) + 16
end)

---------------------------------------------------------------------------
-- 2. Plates > Enemy NPC
---------------------------------------------------------------------------
ns.RegisterOptionsTab("enemyNpc", function(p)
	local yL = ns.OptHeader(p, "Bar Geometry", C1, -6, CW)
	yL = ns.OptSlider(p, "Bar Width", C1, yL, CW, 80, 260, 2, "%d px",
		function() return ns.db.enemyNpc.width end, function(v) ns.db.enemyNpc.width = v end)
	yL = ns.OptSlider(p, "Bar Height", C1, yL, CW, 6, 34, 1, "%d px",
		function() return ns.db.enemyNpc.height end, function(v) ns.db.enemyNpc.height = v end)
	yL = ns.OptSlider(p, "Minion / Minus Mob Scale", C1, yL, CW, 0.55, 1.0, 0.02, "%.2fx",
		function() return ns.db.enemyNpc.minionScale end, function(v) ns.db.enemyNpc.minionScale = v end)
	yL = ns.OptSlider(p, "Raid Icon Size", C1, yL, CW, 12, 34, 1, "%d px",
		function() return ns.db.enemyNpc.raidIconSize end, function(v) ns.db.enemyNpc.raidIconSize = v end)

	yL = ns.OptHeader(p, "Font Sizes", C1, yL - 4, CW)
	yL = ns.OptSlider(p, "Name Size", C1, yL, CW, 8, 18, 1, "%d pt",
		function() return ns.db.enemyNpc.nameSize end, function(v) ns.db.enemyNpc.nameSize = v end)
	yL = ns.OptSlider(p, "Health Text Size", C1, yL, CW, 8, 18, 1, "%d pt",
		function() return ns.db.enemyNpc.healthTextSize end, function(v) ns.db.enemyNpc.healthTextSize = v end)
	yL = ns.OptSlider(p, "Level Size", C1, yL, CW, 8, 18, 1, "%d pt",
		function() return ns.db.enemyNpc.levelSize end, function(v) ns.db.enemyNpc.levelSize = v end)

	yL = ns.OptHeader(p, "Enemy NPC Colors (Click to Pick)", C1, yL - 4, CW)
	yL = ns.OptColor(p, "Hostile Bar Color", C1, yL, "hostile", CW)
	yL = ns.OptColor(p, "Neutral Bar Color", C1, yL, "neutral", CW)
	yL = ns.OptColor(p, "Name Text Color", C1, yL, "nameText", CW)
	yL = ns.OptColor(p, "Health Text Color", C1, yL, "hpText", CW)

	local yR = ns.OptHeader(p, "Text & Markers", C2, -6, CW)
	yR = ns.OptDropdown(p, "Name Placement", C2, yR, CW, {
		{ key = "top", label = "Above Bar" },
		{ key = "inside_left", label = "Inside Left" },
		{ key = "inside_center", label = "Inside Center" },
		{ key = "bottom", label = "Below Bar" },
	}, function() return ns.db.enemyNpc.namePos end, function(k) ns.db.enemyNpc.namePos = k end)

	yR = ns.OptDropdown(p, "Health Text Format", C2, yR, CW, {
		{ key = "percent", label = "Percent (78%)" },
		{ key = "short", label = "Short HP (11.1k)" },
		{ key = "both", label = "HP + Percent" },
		{ key = "missing", label = "Missing HP (-3.1k)" },
		{ key = "off", label = "Hidden" },
	}, function() return ns.db.enemyNpc.healthTextMode end, function(k) ns.db.enemyNpc.healthTextMode = k end)

	yR = ns.OptDropdown(p, "Health Text Align", C2, yR, CW, {
		{ key = "right", label = "Right" },
		{ key = "center", label = "Center" },
		{ key = "left", label = "Left" },
	}, function() return ns.db.enemyNpc.healthTextPos end, function(k) ns.db.enemyNpc.healthTextPos = k end)

	yR = ns.OptDropdown(p, "Raid Marker Position", C2, yR, CW, {
		{ key = "top", label = "Above Plate" },
		{ key = "left", label = "Left of Plate" },
		{ key = "right", label = "Right of Plate" },
	}, function() return ns.db.enemyNpc.raidIconPos end, function(k) ns.db.enemyNpc.raidIconPos = k end)

	yR = ns.OptHeader(p, "Badges & Visibility", C2, yR - 4, CW)
	yR = ns.OptCheckbox(p, "Show unit level & difficulty color", C2, yR,
		function() return ns.db.enemyNpc.showLevel end, function(v) ns.db.enemyNpc.showLevel = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Hide level when matching player level", C2, yR,
		function() return ns.db.enemyNpc.hideMaxLevel end, function(v) ns.db.enemyNpc.hideMaxLevel = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show Elite / Rare / Boss crests", C2, yR,
		function() return ns.db.enemyNpc.showClassification end, function(v) ns.db.enemyNpc.showClassification = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show quest objective '!' badge", C2, yR,
		function() return ns.db.enemyNpc.showQuestIcon end, function(v) ns.db.enemyNpc.showQuestIcon = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show raid target markers", C2, yR,
		function() return ns.db.enemyNpc.showRaidIcon end, function(v) ns.db.enemyNpc.showRaidIcon = v end, nil, nil, CW)

	return math.max(math.abs(yL), math.abs(yR)) + 16
end)

---------------------------------------------------------------------------
-- 3. Plates > Enemy Player
---------------------------------------------------------------------------
ns.RegisterOptionsTab("enemyPlayer", function(p)
	local yL = ns.OptHeader(p, "Enemy Player Geometry (PvP)", C1, -6, CW)
	yL = ns.OptSlider(p, "Bar Width", C1, yL, CW, 80, 260, 2, "%d px",
		function() return ns.db.enemyPlayer.width end, function(v) ns.db.enemyPlayer.width = v end)
	yL = ns.OptSlider(p, "Bar Height", C1, yL, CW, 6, 34, 1, "%d px",
		function() return ns.db.enemyPlayer.height end, function(v) ns.db.enemyPlayer.height = v end)
	yL = ns.OptSlider(p, "Name Size", C1, yL, CW, 8, 18, 1, "%d pt",
		function() return ns.db.enemyPlayer.nameSize end, function(v) ns.db.enemyPlayer.nameSize = v end)
	yL = ns.OptSlider(p, "Health Text Size", C1, yL, CW, 8, 18, 1, "%d pt",
		function() return ns.db.enemyPlayer.healthTextSize end, function(v) ns.db.enemyPlayer.healthTextSize = v end)

	local yR = ns.OptHeader(p, "Display & Colors", C2, -6, CW)
	yR = ns.OptDropdown(p, "Health Text Format", C2, yR, CW, {
		{ key = "percent", label = "Percent (68%)" },
		{ key = "short", label = "Short HP" },
		{ key = "both", label = "HP + Percent" },
		{ key = "missing", label = "Missing HP" },
		{ key = "off", label = "Hidden" },
	}, function() return ns.db.enemyPlayer.healthTextMode end, function(k) ns.db.enemyPlayer.healthTextMode = k end)

	yR = ns.OptCheckbox(p, "Class-color enemy player health bars", C2, yR - 4,
		function() return ns.db.enemyPlayer.classColorBar end, function(v) ns.db.enemyPlayer.classColorBar = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Class-color enemy player names", C2, yR,
		function() return ns.db.enemyPlayer.classColorName end, function(v) ns.db.enemyPlayer.classColorName = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show guild subtext below player name", C2, yR,
		function() return ns.db.enemyPlayer.showGuild end, function(v) ns.db.enemyPlayer.showGuild = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Strip realm suffix (-Realm)", C2, yR,
		function() return ns.db.enemyPlayer.hideRealm end, function(v) ns.db.enemyPlayer.hideRealm = v end, nil, nil, CW)

	yL = ns.OptHeader(p, "Enemy Player Colors (Click to Pick)", C1, yL - 4, CW)
	yL = ns.OptColor(p, "Fallback Bar Color", C1, yL, "hostile", CW)
	yL = ns.OptColor(p, "Name Text Color", C1, yL, "nameText", CW)
	yL = ns.OptColor(p, "Guild Text Color", C1, yL, "guildText", CW)
	yL = ns.OptColor(p, "Health Text Color", C1, yL, "hpText", CW)

	return math.max(math.abs(yL), math.abs(yR)) + 16
end)

---------------------------------------------------------------------------
-- 4. Plates > Friendly
---------------------------------------------------------------------------
ns.RegisterOptionsTab("friendly", function(p)
	local modeOpts = {
		{ key = "nameonly", label = "Name-Only" },
		{ key = "bar", label = "Health Bar" },
		{ key = "hide", label = "Hidden" },
	}

	local yL = ns.OptHeader(p, "Friendly Players", C1, -6, CW)
	yL = ns.OptDropdown(p, "Display Mode", C1, yL, CW, modeOpts,
		function() return ns.db.friendlyPlayer.mode end, function(k) ns.db.friendlyPlayer.mode = k end, true)
	yL = ns.OptSlider(p, "Bar Width", C1, yL, CW, 70, 240, 2, "%d px",
		function() return ns.db.friendlyPlayer.width end, function(v) ns.db.friendlyPlayer.width = v end)
	yL = ns.OptSlider(p, "Bar Height", C1, yL, CW, 6, 28, 1, "%d px",
		function() return ns.db.friendlyPlayer.height end, function(v) ns.db.friendlyPlayer.height = v end)
	yL = ns.OptSlider(p, "Name Size", C1, yL, CW, 8, 18, 1, "%d pt",
		function() return ns.db.friendlyPlayer.nameSize end, function(v) ns.db.friendlyPlayer.nameSize = v end)
	yL = ns.OptCheckbox(p, "Class-color friendly player names", C1, yL - 2,
		function() return ns.db.friendlyPlayer.classColorName end, function(v) ns.db.friendlyPlayer.classColorName = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Class-color friendly player health bars", C1, yL,
		function() return ns.db.friendlyPlayer.classColorBar end, function(v) ns.db.friendlyPlayer.classColorBar = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Distinct party / raid member tint", C1, yL,
		function() return ns.db.friendlyPlayer.highlightParty end, function(v) ns.db.friendlyPlayer.highlightParty = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Show guild subtext", C1, yL,
		function() return ns.db.friendlyPlayer.showGuild end, function(v) ns.db.friendlyPlayer.showGuild = v end, nil, nil, CW)
	yL = ns.OptCheckbox(p, "Strip realm suffix (-Realm)", C1, yL,
		function() return ns.db.friendlyPlayer.hideRealm end, function(v) ns.db.friendlyPlayer.hideRealm = v end, nil, nil, CW)

	local yR = ns.OptHeader(p, "Friendly NPCs", C2, -6, CW)
	yR = ns.OptDropdown(p, "Display Mode", C2, yR, CW, modeOpts,
		function() return ns.db.friendlyNpc.mode end, function(k) ns.db.friendlyNpc.mode = k end, true)
	yR = ns.OptSlider(p, "NPC Bar Width", C2, yR, CW, 70, 240, 2, "%d px",
		function() return ns.db.friendlyNpc.width end, function(v) ns.db.friendlyNpc.width = v end)
	yR = ns.OptSlider(p, "NPC Bar Height", C2, yR, CW, 6, 28, 1, "%d px",
		function() return ns.db.friendlyNpc.height end, function(v) ns.db.friendlyNpc.height = v end)
	yR = ns.OptSlider(p, "NPC Name Size", C2, yR, CW, 8, 18, 1, "%d pt",
		function() return ns.db.friendlyNpc.nameSize end, function(v) ns.db.friendlyNpc.nameSize = v end)
	yR = ns.OptCheckbox(p, "Show quest badge on friendly NPCs", C2, yR - 2,
		function() return ns.db.friendlyNpc.showQuestIcon end, function(v) ns.db.friendlyNpc.showQuestIcon = v end, nil, nil, CW)

	yR = ns.OptHeader(p, "Friendly Colors (Click to Pick)", C2, yR - 8, CW)
	yR = ns.OptColor(p, "Friendly Bar & Name", C2, yR, "friendly", CW)
	yR = ns.OptColor(p, "Party / Raid Member", C2, yR, "partyMember", CW)
	yR = ns.OptColor(p, "Guild Text Color", C2, yR, "guildText", CW)

	return math.max(math.abs(yL), math.abs(yR)) + 16
end)

---------------------------------------------------------------------------
-- 5. Combat > Target & Focus
---------------------------------------------------------------------------
ns.RegisterOptionsTab("target", function(p)
	local yL = ns.OptHeader(p, "Current Target Emphasis", C1, -6, CW)
	yL = ns.OptDropdown(p, "Target Indicator Style", C1, yL, CW, {
		{ key = "both", label = "Arrows + Border" },
		{ key = "arrows", label = "Arrows Only" },
		{ key = "border", label = "Border Only" },
		{ key = "glow", label = "Glow Sheen" },
		{ key = "none", label = "None" },
	}, function() return ns.db.targetIndicator end, function(k) ns.db.targetIndicator = k end)
	yL = ns.OptSlider(p, "Target Scale Boost", C1, yL, CW, 1.0, 1.45, 0.02, "%.2fx",
		function() return ns.db.targetScale end, function(v) ns.db.targetScale = v end)
	yL = ns.OptSlider(p, "Target Extra Bar Height", C1, yL, CW, 0, 10, 1, "+%d px",
		function() return ns.db.targetHeightBoost end, function(v) ns.db.targetHeightBoost = v end)
	yL = ns.OptSlider(p, "Non-Target Opacity", C1, yL, CW, 0.20, 1.0, 0.05, "%.2f",
		function() return ns.db.nonTargetAlpha end, function(v) ns.db.nonTargetAlpha = v end)

	local yR = ns.OptHeader(p, "Focus & Mouseover", C2, -6, CW)
	yR = ns.OptCheckbox(p, "Highlight Focus target with distinct border", C2, yR,
		function() return ns.db.focusHighlight end, function(v) ns.db.focusHighlight = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Highlight hovered nameplate on mouseover", C2, yR,
		function() return ns.db.mouseoverHighlight end, function(v) ns.db.mouseoverHighlight = v end, nil, nil, CW)
	yR = ns.OptSlider(p, "Mouseover Sheen Alpha", C2, yR - 4, CW, 0.08, 0.55, 0.02, "%.2f",
		function() return ns.db.mouseoverAlpha end, function(v) ns.db.mouseoverAlpha = v end)

	yR = ns.OptHeader(p, "Indicator Colors", C2, yR - 6, CW)
	yR = ns.OptColor(p, "Target Border Color", C2, yR, "targetBorder", CW)
	yR = ns.OptColor(p, "Focus Border Color", C2, yR, "focusBorder", CW)
	yR = ns.OptColor(p, "Damage Cutaway Flash", C2, yR, "cutaway", CW)

	return math.max(math.abs(yL), math.abs(yR)) + 16
end)

---------------------------------------------------------------------------
-- 6. Combat > Threat & Execute
---------------------------------------------------------------------------
ns.RegisterOptionsTab("threat", function(p)
	local yL = ns.OptHeader(p, "Combat Threat Coloring", C1, -6, CW)
	yL = ns.OptCheckbox(p, "Enable combat threat coloring", C1, yL,
		function() return ns.db.threatEnabled end, function(v) ns.db.threatEnabled = v end, "threatEnabled", nil, CW)
	yL = ns.OptCheckbox(p, "Apply threat to neutral mobs in combat", C1, yL,
		function() return ns.db.neutralCombatThreat end, function(v) ns.db.neutralCombatThreat = v end, nil, nil, CW)
	yL = ns.OptDropdown(p, "Threat Role", C1, yL - 4, CW, {
		{ key = "auto", label = "Auto Detect (Spec / Form / RF)" },
		{ key = "tank", label = "Force Tank" },
		{ key = "dps", label = "Force DPS / Healer" },
	}, function() return ns.db.threatRole end, function(k) ns.db.threatRole = k end)
	yL = ns.OptDropdown(p, "Threat Display Style", C1, yL, CW, {
		{ key = "bar", label = "Color Health Bar" },
		{ key = "border", label = "Threat Border Only" },
	}, function() return ns.db.threatMode end, function(k) ns.db.threatMode = k end)

	local yR = ns.OptHeader(p, "Execute Range (Secret-Safe Curve)", C2, -6, CW)
	yR = ns.OptCheckbox(p, "Enable Execute glow highlight", C2, yR,
		function() return ns.db.executeEnabled end, function(v) ns.db.executeEnabled = v end, nil, nil, CW)
	yR = ns.OptCheckbox(p, "Show brass Execute threshold tick", C2, yR,
		function() return ns.db.executeTick end, function(v) ns.db.executeTick = v end, nil, nil, CW)
	yR = ns.OptSlider(p, "Execute Threshold", C2, yR - 4, CW, 10, 40, 1, "%d%%",
		function() return ns.db.executePercent end, function(v) ns.db.executePercent = v end)

	local yC = math.min(yL, yR) - 6
	yC = ns.OptHeader(p, "Threat & Reaction Color Palette", C1, yC, FW)
	local cW = 198
	ns.OptColor(p, "Tank: Secure Aggro", C1, yC, "tankAggro", cW)
	ns.OptColor(p, "Tank: Off-Tank Aggro", C1 + 206, yC, "tankOffTank", cW)
	ns.OptColor(p, "Tank: Transition", C1 + 412, yC, "tankTransition", cW)
	yC = yC - 22
	ns.OptColor(p, "Tank: Lost Aggro", C1, yC, "tankNoAggro", cW)
	ns.OptColor(p, "DPS: Pulling Aggro", C1 + 206, yC, "dpsAggro", cW)
	ns.OptColor(p, "DPS: High Threat", C1 + 412, yC, "dpsTransition", cW)
	yC = yC - 22
	ns.OptColor(p, "Hostile Default", C1, yC, "hostile", cW)
	ns.OptColor(p, "Neutral Default", C1 + 206, yC, "neutral", cW)
	ns.OptColor(p, "Friendly Default", C1 + 412, yC, "friendly", cW)
	yC = yC - 22
	ns.OptColor(p, "Party / Raid Member", C1, yC, "partyMember", cW)
	ns.OptColor(p, "Tap Denied", C1 + 206, yC, "tapped", cW)
	ns.OptColor(p, "Execute Glow", C1 + 412, yC, "executeGlow", cW)

	return math.abs(yC) + 34
end)
