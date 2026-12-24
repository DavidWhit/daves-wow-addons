-- daves_stancebars / SwapEngine.lua
-- Single owner of the secure stance state driver (SecureHandlerStateTemplate) for instant
-- mid-combat Blizzard action bar paging, plus out-of-combat Dual Spec and OOC-mode sync.

local _, ns = ...

local PAGE_SLOT_COUNT = ns.PAGE_SLOT_COUNT or 12

local state = {
	driver = nil,
	refsBound = false,
	driverActive = false,
	enabledBars = {},
	pendingRebuild = false,
	pendingOocForm = nil,
	pendingSpecLoad = nil,
	slotWatchEnabled = false,
	slotDirtyQueued = false,
	bar1RecordQueued = false,
	lastSpecGroup = nil,
	specTimerSeq = 0,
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
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		if not bar.isNativeMainBar then
			driver:SetAttribute("def_" .. bar.index, bar.defaultPage)
			for slotIdx = 1, PAGE_SLOT_COUNT do
				local btn = _G[bar.buttonPrefix .. slotIdx]
				if btn then
					driver:SetFrameRef("b" .. bar.index .. "_" .. slotIdx, btn)
					boundAny = true
				end
			end
		end
	end
	state.refsBound = boundAny
	return boundAny
end

local function BuildStanceCondition()
	local numForms = ns.GetNumStances()
	if numForms <= 0 then
		return "0"
	end
	local parts = {}
	for i = 1, numForms do
		parts[i] = ("[form:%d] %d"):format(i, i)
	end
	parts[numForms + 1] = "0"
	return table.concat(parts, "; ")
end

local function ClearBarOverride(driver, barIndex)
	if not state.enabledBars[barIndex] then return end
	state.enabledBars[barIndex] = nil
	driver:SetAttribute("en_" .. barIndex, nil)
	driver:Execute(('self:RunAttribute("_clear_bar", %d)'):format(barIndex))
end

local function ClearAllBarOverrides(driver)
	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		if not bar.isNativeMainBar then
			ClearBarOverride(driver, bar.index)
		end
	end
end

function ns.IsBarOocOccupied(barIndex)
	return state.oocOccupied[barIndex] ~= nil
end

function ns.GetBarOocOccupiedForm(barIndex)
	return state.oocOccupied[barIndex]
end

function ns.SetBarOocOccupied(barIndex, formId)
	state.oocOccupied[barIndex] = formId
end

function ns.ClearAllOocOccupied()
	table.wipe(state.oocOccupied)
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

	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		if not bar.isNativeMainBar then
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
end

local function ApplySpecLayoutsWithReport(specIdx)
	if not (ns.db and ns.db.enabled and ns.db.perSpec and ns.db.autoLoadOnSpecChange) then
		return true
	end
	local applied, skipped, err = ns.ApplyAllSpecLayouts(specIdx)
	if err == "cursor_busy" then
		ns.Print("Drop the item or spell on your cursor, then click Load All Saved (or /stancebars load) for " .. ns.GetSpecLabel(specIdx) .. ".")
		return false
	end
	if applied > 0 and ns.db.announceSpecLoad then
		ns.Print(("Loaded %d saved bar layout(s) for %s%s."):format(
			applied,
			ns.GetSpecLabel(specIdx),
			skipped > 0 and (" (" .. skipped .. " spell(s) skipped)") or ""
		))
	end
	return true
end

---------------------------------------------------------------------------
-- Public Engine Entry Points
---------------------------------------------------------------------------
function ns.SetSlotWatchEnabled(enabled)
	local want = enabled and true or false
	if state.slotWatchEnabled == want then return end
	state.slotWatchEnabled = want
	if want then
		ns.events:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
	else
		ns.events:UnregisterEvent("ACTIONBAR_SLOT_CHANGED")
	end
end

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
		table.wipe(state.oocOccupied)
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
	local maxForm = math.max(ns.GetNumStances(), 10)
	local anyEnabled = false

	for i = 1, #ns.BARS do
		local bar = ns.BARS[i]
		if not bar.isNativeMainBar then
			local cfg = profile.bars[bar.index]
			if cfg and cfg.enabled then
				anyEnabled = true
				state.enabledBars[bar.index] = true
				driver:SetAttribute("en_" .. bar.index, true)
				for s = 0, maxForm do
					local assigned = cfg.pages and cfg.pages[s]
					if type(assigned) == "number" then
						driver:SetAttribute("p_" .. bar.index .. "_" .. s, assigned)
					else
						driver:SetAttribute("p_" .. bar.index .. "_" .. s, bar.defaultPage)
					end
				end
			else
				state.oocOccupied[bar.index] = nil
				ClearBarOverride(driver, bar.index)
			end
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

	RegisterStateDriver(driver, "stance", BuildStanceCondition())
	state.driverActive = true

	-- Force immediate application even when the stance value did not change.
	driver:Execute([[
		local cur = self:GetAttribute("state-stance")
		self:RunAttribute("_apply_stance", cur)
	]])

	ApplyOocLayoutsForForm(ns.GetActiveStance())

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

local function ScheduleBar1PageRecord()
	if state.bar1RecordQueued then return end
	state.bar1RecordQueued = true
	-- Defer one tick so same-frame UPDATE_SHAPESHIFT_FORM and UPDATE_BONUS_ACTIONBAR settle together.
	C_Timer.After(0, function()
		state.bar1RecordQueued = false
		local changed = ns.RecordCurrentBar1NativePage and ns.RecordCurrentBar1NativePage()
		if changed and ns.IsConfigUIShown and ns.IsConfigUIShown() and ns.RefreshConfigUI then
			ns.RefreshConfigUI()
		end
	end)
end

local function HandleSpecChanged(seq)
	if seq ~= state.specTimerSeq then return end
	local newSpec = ns.GetActiveSpecGroup()
	if state.lastSpecGroup == newSpec then return end
	state.lastSpecGroup = newSpec
	table.wipe(state.oocOccupied)

	if not (ns.db and ns.db.enabled) then
		if ns.RefreshConfigUI then ns.RefreshConfigUI() end
		return
	end

	if InCombatLockdown() then
		state.pendingSpecLoad = newSpec
		state.pendingRebuild = true
		return
	end

	ApplySpecLayoutsWithReport(newSpec)
	ns.RebuildDriver()
end

function ns.InitSwapEngine()
	ns.events:RegisterEvent("PLAYER_ENTERING_WORLD")
	ns.events:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
	ns.events:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
	ns.events:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
	ns.events:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
	ns.events:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
	ns.events:RegisterEvent("PLAYER_REGEN_ENABLED")
	ns.events:RegisterEvent("PLAYER_REGEN_DISABLED")
end

function ns.OnPlayerLogin()
	state.lastSpecGroup = ns.GetActiveSpecGroup()
	ns.InvalidateStanceCache()
	ScheduleBar1PageRecord()
end

function ns:PLAYER_ENTERING_WORLD()
	state.lastSpecGroup = ns.GetActiveSpecGroup()
	ns.InvalidateStanceCache()
	ScheduleBar1PageRecord()
	ns.RebuildDriver()
end

function ns:UPDATE_SHAPESHIFT_FORMS()
	ns.InvalidateStanceCache()
	ScheduleBar1PageRecord()
	ns.RebuildDriver()
end

function ns:UPDATE_SHAPESHIFT_FORM()
	ScheduleBar1PageRecord()
	ApplyOocLayoutsForForm(ns.GetActiveStance())
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:UPDATE_BONUS_ACTIONBAR()
	ScheduleBar1PageRecord()
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:ACTIONBAR_PAGE_CHANGED()
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:ACTIVE_TALENT_GROUP_CHANGED()
	-- Coalesce rapid transitions and wait briefly for Blizzard's Dual Spec swap to settle.
	state.specTimerSeq = state.specTimerSeq + 1
	local seq = state.specTimerSeq
	C_Timer.After(0.25, function()
		HandleSpecChanged(seq)
	end)
end

function ns:PLAYER_REGEN_DISABLED()
	if ns.RefreshConfigUI then ns.RefreshConfigUI() end
end

function ns:PLAYER_REGEN_ENABLED()
	if state.pendingSpecLoad then
		local specToLoad = state.pendingSpecLoad
		state.pendingSpecLoad = nil
		ApplySpecLayoutsWithReport(specToLoad)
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
