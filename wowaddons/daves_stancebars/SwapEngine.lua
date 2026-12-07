-- daves_stancebars / SwapEngine.lua
-- Single owner of the secure stance state driver (SecureHandlerStateTemplate) for instant
-- mid-combat Blizzard action bar paging, plus out-of-combat Dual Spec and OOC-mode sync.

local _, ns = ...

local state = {
	driver = nil,
	refsBound = false,
	driverActive = false,
	pendingRebuild = false,
	pendingOocForm = nil,
	pendingSpecLoad = nil,
	slotDirtyQueued = false,
	lastSpecGroup = nil,
	lastForm = nil,
	oocOccupied = {},
}

-- Static untainted restricted snippets (zero function keywords or {} braces).
local SNIPPET_APPLY_STANCE = [[
	local s = tonumber((...))
	if s == nil then
		s = tonumber(self:GetAttribute("state-stance")) or 0
	end
	for b = 2, 8 do
		if self:GetAttribute("en_" .. b) then
			local page = self:GetAttribute("p_" .. b .. "_" .. s)
			if not page then
				page = self:GetAttribute("def_" .. b)
			end
			for i = 1, 12 do
				local btn = self:GetFrameRef("b" .. b .. "_" .. i)
				if btn then
					btn:SetAttribute("actionpage", page)
				end
			end
		end
	end
]]

local SNIPPET_ONSTATE_STANCE = [[
	self:RunAttribute("_apply_stance", newstate)
]]

local SNIPPET_CLEAR_BAR = [[
	local b = tonumber((...))
	if not b then return end
	for i = 1, 12 do
		local btn = self:GetFrameRef("b" .. b .. "_" .. i)
		if btn then
			btn:SetAttribute("actionpage", nil)
		end
	end
]]

local function EnsureDriver()
	if state.driver then return state.driver end
	local f = CreateFrame("Frame", "DavesStanceBarsDriver", UIParent, "SecureHandlerStateTemplate")
	f:SetAttribute("_apply_stance", SNIPPET_APPLY_STANCE)
	f:SetAttribute("_onstate-stance", SNIPPET_ONSTATE_STANCE)
	f:SetAttribute("_clear_bar", SNIPPET_CLEAR_BAR)
	state.driver = f
	return f
end

local function BindButtonRefs(driver)
	if state.refsBound then return true end
	if InCombatLockdown() then return false end

	local boundAny = false
	for _, bar in ipairs(ns.BARS) do
		driver:SetAttribute("def_" .. bar.index, bar.defaultPage)
		for i = 1, 12 do
			local btn = _G[bar.buttonPrefix .. i]
			if btn then
				driver:SetFrameRef("b" .. bar.index .. "_" .. i, btn)
				boundAny = true
			end
		end
	end
	state.refsBound = boundAny
	return boundAny
end

local function BuildStanceCondition()
	local numForms = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
	if numForms <= 0 then
		return "0"
	end
	local parts = {}
	for i = 1, numForms do
		parts[#parts + 1] = ("[form:%d] %d"):format(i, i)
	end
	parts[#parts + 1] = "0"
	return table.concat(parts, "; ")
end

local function ClearAllBarOverrides(driver)
	for _, bar in ipairs(ns.BARS) do
		driver:SetAttribute("en_" .. bar.index, nil)
		driver:Execute(('self:RunAttribute("_clear_bar", %d)'):format(bar.index))
	end
end

function ns.IsBarOocOccupied(barIndex)
	return state.oocOccupied[barIndex] ~= nil
end

function ns.SetBarOocOccupied(barIndex, formId)
	state.oocOccupied[barIndex] = formId
end

local function ApplyOocLayoutsForForm(formId)
	if not (ns.db and ns.db.enabled) then
		state.pendingOocForm = nil
		return
	end
	if InCombatLockdown() then
		state.pendingOocForm = formId
		return
	end
	state.pendingOocForm = nil

	local specIdx = ns.GetEffectiveSpecIndex()
	local profile = ns.GetSpecProfile(specIdx)
	local prevForm = state.lastForm
	state.lastForm = formId

	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled then
			local assigned = ns.GetAssignedPage(specIdx, bar.index, formId)
			if assigned == "ooc" then
				-- Preserve the native defaultPage stance's live skills before an OOC stance overwrites it.
				if state.oocOccupied[bar.index] == nil and prevForm ~= nil and prevForm ~= formId then
					local prevAssigned = ns.GetAssignedPage(specIdx, bar.index, prevForm)
					if prevAssigned == bar.defaultPage and not (cfg.layouts and cfg.layouts[prevForm]) then
						ns.SaveBarStanceLayout(specIdx, bar.index, prevForm)
					end
				end
				local layout = cfg.layouts and cfg.layouts[formId]
				if layout then
					local ok = ns.ApplyLayoutToPage(bar.defaultPage, layout)
					if ok then
						state.oocOccupied[bar.index] = formId
					end
				end
			elseif state.oocOccupied[bar.index] ~= nil and assigned == bar.defaultPage then
				-- Returning from an OOC stance to a stance backed by bar.defaultPage: restore its saved layout.
				local layout = cfg.layouts and cfg.layouts[formId]
				if layout then
					local ok = ns.ApplyLayoutToPage(bar.defaultPage, layout)
					if ok then
						state.oocOccupied[bar.index] = nil
					end
				else
					state.oocOccupied[bar.index] = nil
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Public Engine Entry Points
---------------------------------------------------------------------------
function ns.RebuildDriver()
	if InCombatLockdown() then
		state.pendingRebuild = true
		return false
	end
	state.pendingRebuild = false

	local driver = EnsureDriver()
	if not BindButtonRefs(driver) then return false end

	if not (ns.db and ns.db.enabled) then
		state.pendingOocForm = nil
		if state.driverActive then
			UnregisterStateDriver(driver, "stance")
			state.driverActive = false
		end
		ClearAllBarOverrides(driver)
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
		return true
	end

	local specIdx = ns.GetEffectiveSpecIndex()
	local profile = ns.GetSpecProfile(specIdx)
	local numForms = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
	local maxForm = math.max(numForms, 10)
	local anyEnabled = false

	for _, bar in ipairs(ns.BARS) do
		local cfg = profile.bars[bar.index]
		if cfg and cfg.enabled then
			anyEnabled = true
			driver:SetAttribute("en_" .. bar.index, true)
			for s = 0, maxForm do
				local assigned = cfg.pages and cfg.pages[s]
				if type(assigned) == "number" then
					driver:SetAttribute("p_" .. bar.index .. "_" .. s, assigned)
				else
					-- Default or "ooc" mode keeps the bar on its own native page.
					driver:SetAttribute("p_" .. bar.index .. "_" .. s, bar.defaultPage)
				end
			end
		else
			driver:SetAttribute("en_" .. bar.index, nil)
			driver:Execute(('self:RunAttribute("_clear_bar", %d)'):format(bar.index))
		end
	end

	if not anyEnabled then
		state.pendingOocForm = nil
		if state.driverActive then
			UnregisterStateDriver(driver, "stance")
			state.driverActive = false
		end
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
		return true
	end

	local cond = BuildStanceCondition()
	RegisterStateDriver(driver, "stance", cond)
	state.driverActive = true

	-- Force immediate application even when the stance value did not change.
	driver:Execute([[
		local cur = self:GetAttribute("state-stance")
		self:RunAttribute("_apply_stance", cur)
	]])

	local curForm = GetShapeshiftForm and GetShapeshiftForm() or 0
	ApplyOocLayoutsForForm(curForm)

	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
	return true
end

function ns.IsRebuildPending()
	return state.pendingRebuild or state.pendingOocForm ~= nil or state.pendingSpecLoad ~= nil
end

---------------------------------------------------------------------------
-- Event Wiring
---------------------------------------------------------------------------
local function ScheduleConfigSlotRefresh()
	if not (ns.IsConfigUIShown and ns.IsConfigUIShown()) then return end
	if state.slotDirtyQueued then return end
	state.slotDirtyQueued = true
	C_Timer.After(0.08, function()
		state.slotDirtyQueued = false
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
	end)
end

local function HandleSpecChanged()
	local newSpec = ns.GetActiveSpecGroup()
	if state.lastSpecGroup == newSpec then return end
	state.lastSpecGroup = newSpec

	if not (ns.db and ns.db.enabled) then
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
		return
	end

	if InCombatLockdown() then
		state.pendingSpecLoad = newSpec
		state.pendingRebuild = true
		return
	end

	if ns.db.perSpec and ns.db.autoLoadOnSpecChange then
		local applied, skipped = ns.ApplyAllSpecLayouts(newSpec)
		if applied > 0 and ns.db.announceSpecLoad then
			ns.Print(("Loaded %d saved bar layout(s) for %s%s."):format(
				applied,
				ns.GetSpecLabel(newSpec),
				skipped > 0 and (" (" .. skipped .. " spell(s) skipped)") or ""
			))
		end
	end

	ns.RebuildDriver()
end

function ns.InitSwapEngine()
	ns.events:RegisterEvent("PLAYER_ENTERING_WORLD")
	ns.events:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
	ns.events:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
	ns.events:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
	ns.events:RegisterEvent("PLAYER_REGEN_ENABLED")
	ns.events:RegisterEvent("PLAYER_REGEN_DISABLED")
	ns.events:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
end

function ns.OnPlayerLogin()
	state.lastSpecGroup = ns.GetActiveSpecGroup()
	ns.RebuildDriver()
end

function ns:PLAYER_ENTERING_WORLD()
	state.lastSpecGroup = ns.GetActiveSpecGroup()
	ns.RebuildDriver()
end

function ns:UPDATE_SHAPESHIFT_FORMS()
	ns.RebuildDriver()
end

function ns:UPDATE_SHAPESHIFT_FORM()
	local formId = GetShapeshiftForm and GetShapeshiftForm() or 0
	ApplyOocLayoutsForForm(formId)
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:ACTIVE_TALENT_GROUP_CHANGED()
	-- Wait briefly for Blizzard's own Dual Spec bar/spell transition to settle.
	C_Timer.After(0.25, HandleSpecChanged)
end

function ns:PLAYER_REGEN_DISABLED()
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:PLAYER_REGEN_ENABLED()
	if state.pendingSpecLoad then
		local specToLoad = state.pendingSpecLoad
		state.pendingSpecLoad = nil
		if ns.db and ns.db.enabled and ns.db.perSpec and ns.db.autoLoadOnSpecChange then
			ns.ApplyAllSpecLayouts(specToLoad)
		end
	end
	if state.pendingRebuild then
		ns.RebuildDriver()
	elseif state.pendingOocForm ~= nil then
		ApplyOocLayoutsForForm(state.pendingOocForm)
	end
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:ACTIONBAR_SLOT_CHANGED()
	ScheduleConfigSlotRefresh()
end
