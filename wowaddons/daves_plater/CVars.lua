-- daves_plater / CVars.lua
-- Combat-guarded WoW: Forever nameplate CVar management (stacking bitfield, overlap,
-- screen clamp insets, view distance, and enemy/friendly/minion/personal bar visibility).

local _, ns = ...

local state = {
	pending = false,
}

local function SafeSetCVar(name, val)
	if not (C_CVar and C_CVar.SetCVar) then return end
	if C_CVar.GetCVar and C_CVar.GetCVar(name) == nil then return end
	pcall(C_CVar.SetCVar, name, tostring(val))
end

function ns.ApplyNameplateCVars(force)
	local db = ns.db
	if not (db and (db.cvarsApply or force)) then return end
	if InCombatLockdown() then
		state.pending = true
		return
	end
	state.pending = false

	-- Forever uses nameplateStackingTypes bitfield (Enum.NamePlateStackType); fall back to nameplateMotion if present
	local stacked = db.cvarStacking == true
	if C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("nameplateStackingTypes") ~= nil
		and C_CVar.SetCVarBitfield and Enum and Enum.NamePlateStackType then
		if Enum.NamePlateStackType.Enemy then
			pcall(C_CVar.SetCVarBitfield, "nameplateStackingTypes", Enum.NamePlateStackType.Enemy, stacked)
		end
		if Enum.NamePlateStackType.Friendly then
			pcall(C_CVar.SetCVarBitfield, "nameplateStackingTypes", Enum.NamePlateStackType.Friendly, stacked)
		end
	elseif C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("nameplateMotion") ~= nil then
		SafeSetCVar("nameplateMotion", stacked and 1 or 0)
	end

	SafeSetCVar("nameplateOverlapH", string.format("%.2f", ns.Clamp(db.cvarOverlapH or 0.80, 0.3, 2.0)))
	SafeSetCVar("nameplateOverlapV", string.format("%.2f", ns.Clamp(db.cvarOverlapV or 1.10, 0.4, 2.5)))
	SafeSetCVar("nameplateMaxDistance", ns.Clamp(db.cvarMaxDistance or 41, 20, 60))
	SafeSetCVar("nameplateOtherTopInset", string.format("%.2f", ns.Clamp(db.cvarTopInset or 0.08, -1, 0.25)))
	SafeSetCVar("nameplateOtherBottomInset", string.format("%.2f", ns.Clamp(db.cvarBottomInset or 0.10, -1, 0.25)))
	SafeSetCVar("nameplateShowAll", db.cvarShowAll and 1 or 0)
	SafeSetCVar("nameplateShowEnemies", db.cvarShowEnemies and 1 or 0)
	SafeSetCVar("nameplateShowEnemyMinions", db.cvarShowEnemyMinions and 1 or 0)
	SafeSetCVar("nameplateShowEnemyMinus", db.cvarShowEnemyMinus and 1 or 0)
	SafeSetCVar("nameplateShowFriendlyPlayers", db.cvarShowFriendlyPlayers and 1 or 0)
	SafeSetCVar("nameplateShowFriendlyNpcs", db.cvarShowFriendlyNpcs and 1 or 0)
	SafeSetCVar("nameplateShowFriendlyPlayerMinions", db.cvarShowFriendlyMinions and 1 or 0)
	SafeSetCVar("nameplateShowSelf", db.cvarShowSelf and 1 or 0)
	SafeSetCVar("nameplateShowOffscreen", db.cvarShowOffscreen and 1 or 0)
end

function ns.FlushPendingCVars()
	if state.pending then
		ns.ApplyNameplateCVars()
	end
end
