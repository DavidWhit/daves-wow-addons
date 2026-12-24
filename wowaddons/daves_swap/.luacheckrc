-- luacheck config for daves_swap (WoW: Forever / Lua 5.1)
std = "lua51"
max_line_length = false
codes = true

exclude_files = { "Libs/", "libs/", "Libraries/", ".release/" }

ignore = {
	"113",          -- accessing an undefined global (the WoW API)
	"143",          -- undefined field of a std table (WoW adds string.split, table.wipe, ...)
	"212",          -- unused argument (event handlers receive more than they use)
	"542",          -- empty if branch
	"111/SLASH_.*", -- slash command registration is meant to be global
	"111/BINDING_.*",
}

-- Globals this addon intentionally writes: SavedVariables, Compartment, Keybinds, UISpecialFrames.
globals = {
	"SlashCmdList",
	"StaticPopupDialogs",
	"UISpecialFrames",
	"daves_swapDB",
	"daves_swap_OnAddonCompartmentClick",
	"daves_swap_SwapKey",
	"daves_swap_TogglePanel",
}
