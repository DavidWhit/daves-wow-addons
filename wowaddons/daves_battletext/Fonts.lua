-- daves_battletext / Fonts.lua
-- 20 curated non-serif fonts (17 bundled static SIL OFL / Apache 2.0 combat fonts + 3 WoW Forever client fonts;
-- house rule: never include serif fonts) plus automatic LibSharedMedia-3.0 discovery,
-- spell school palette, and Dave's HUD chrome helpers.

local ADDON, ns = ...

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local FONTS_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\"

ns.MEDIA = {
	pill = MEDIA .. "pill.tga",
	bar_brass = MEDIA .. "bar_brass.tga",
	icon_border = MEDIA .. "icon_border.tga",
	crit_glow = MEDIA .. "crit_glow.tga",
}

ns.BUILTIN_FONTS = {
	-- 17 bundled static non-serif SIL OFL / Apache 2.0 combat & display fonts (never include serif fonts)
	{ key = "bebas", label = "Bebas Neue", path = FONTS_DIR .. "BebasNeue-Regular.ttf", tag = "Condensed" },
	{ key = "barlow_bold", label = "Barlow Condensed", path = FONTS_DIR .. "BarlowCondensed-Bold.ttf", tag = "Clean" },
	{ key = "fjalla", label = "Fjalla One", path = FONTS_DIR .. "FjallaOne-Regular.ttf", tag = "Condensed" },
	{ key = "rajdhani", label = "Rajdhani Bold", path = FONTS_DIR .. "Rajdhani-Bold.ttf", tag = "HUD" },
	{ key = "kanit", label = "Kanit Bold", path = FONTS_DIR .. "Kanit-Bold.ttf", tag = "Modern" },
	{ key = "russo", label = "Russo One", path = FONTS_DIR .. "RussoOne-Regular.ttf", tag = "Heavy" },
	{ key = "chakra", label = "Chakra Petch", path = FONTS_DIR .. "ChakraPetch-Bold.ttf", tag = "Tech" },
	{ key = "orbitron", label = "Orbitron Future", path = FONTS_DIR .. "Orbitron-Bold.ttf", tag = "Future" },
	{ key = "anton", label = "Anton Impact", path = FONTS_DIR .. "Anton-Regular.ttf", tag = "Impact" },
	{ key = "archivo", label = "Archivo Black", path = FONTS_DIR .. "ArchivoBlack-Regular.ttf", tag = "Heavy" },
	{ key = "bangers", label = "Bangers Comic", path = FONTS_DIR .. "Bangers-Regular.ttf", tag = "Arcade" },
	{ key = "luckiest", label = "Luckiest Guy", path = FONTS_DIR .. "LuckiestGuy-Regular.ttf", tag = "Comic" },
	{ key = "dynapuff", label = "DynaPuff Bubble", path = FONTS_DIR .. "DynaPuff-Bold.ttf", tag = "Bubble" },
	{ key = "marker", label = "Permanent Marker", path = FONTS_DIR .. "PermanentMarker-Regular.ttf", tag = "Brush" },
	{ key = "fugaz", label = "Fugaz One", path = FONTS_DIR .. "FugazOne-Regular.ttf", tag = "Dynamic" },
	{ key = "silkscreen", label = "Silkscreen Pixel", path = FONTS_DIR .. "Silkscreen-Regular.ttf", tag = "Pixel" },
	{ key = "jetbrains", label = "JetBrains Mono", path = FONTS_DIR .. "JetBrainsMono-Bold.ttf", tag = "Mono" },
	-- 3 kept WoW: Forever client fonts
	{ key = "friz", label = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF", tag = "WoW" },
	{ key = "arialn", label = "Arial Narrow", path = "Fonts\\ARIALN.TTF", tag = "WoW" },
	{ key = "f2002", label = "2002 Clean", path = "Fonts\\2002.TTF", tag = "WoW" },
}

local RETIRED_FONT_MAP = {
	f2002b = "f2002",
	blackops = "chakra",
	cinzel = "fjalla",
	uncial = "fugaz",
	skurri = "anton",
	morpheus = "friz",
	kdamage = "archivo",
	kpage = "arialn",
}

local FONT_BY_KEY = {}
for i = 1, #ns.BUILTIN_FONTS do
	local f = ns.BUILTIN_FONTS[i]
	FONT_BY_KEY[f.key] = f.path
end

function ns.NormalizeFontKey(key)
	if type(key) ~= "string" or key == "" then return "bebas" end
	if RETIRED_FONT_MAP[key] then return RETIRED_FONT_MAP[key] end
	if FONT_BY_KEY[key] or (key:sub(1, 4) == "lsm:" and #key > 4) then return key end
	return "bebas"
end

function ns.GetLaneFontKey(laneKey)
	local db = ns.db
	local cfg = db and db.lanes and laneKey and db.lanes[laneKey]
	return ns.NormalizeFontKey((cfg and cfg.font) or (db and db.font))
end

function ns.SetLaneFontKey(laneKey, fontKey)
	local db = ns.db
	if not db then return end
	local norm = ns.NormalizeFontKey(fontKey)
	if laneKey == "all" or not laneKey then
		db.font = norm
		if type(db.lanes) == "table" then
			for i = 1, #ns.LANE_ORDER do
				local cfg = db.lanes[ns.LANE_ORDER[i]]
				if type(cfg) == "table" then
					cfg.font = norm
				end
			end
		end
	elseif type(db.lanes) == "table" and type(db.lanes[laneKey]) == "table" then
		db.lanes[laneKey].font = norm
	end
end

function ns.GetSharedFontKey()
	local db = ns.db
	if not (db and type(db.lanes) == "table") then
		return ns.NormalizeFontKey(db and db.font)
	end
	local first = nil
	for i = 1, #ns.LANE_ORDER do
		local k = ns.GetLaneFontKey(ns.LANE_ORDER[i])
		if first == nil then
			first = k
		elseif k ~= first then
			return nil
		end
	end
	return first or ns.NormalizeFontKey(db.font)
end

ns.OUTLINES = {
	{ key = "", label = "None" },
	{ key = "OUTLINE", label = "Thin" },
	{ key = "THICKOUTLINE", label = "Thick" },
	{ key = "MONOCHROME,OUTLINE", label = "Crisp" },
}

ns.LINE_FORMATS = {
	{ key = "icon_amt_spell", label = "Amount + Spell" },
	{ key = "icon_amt", label = "Amount Only" },
	{ key = "spell_amt", label = "Spell + Amount" },
}

ns.ICON_SIDES = {
	{ key = "left", text = "Left", label = "Left of Text" },
	{ key = "right", text = "Right", label = "Right of Text" },
}

ns.ANIM_STYLES = {
	{ key = "scroll", text = "Scroll" },
	{ key = "fountain", text = "Fountain" },
	{ key = "arc_left", text = "Left Arc" },
	{ key = "arc_right", text = "Right Arc" },
	{ key = "pop", text = "Pop" },
	{ key = "horizontal", text = "Horizontal" },
}

ns.TRANSITIONS_IN = {
	{ key = "none", text = "Off", label = "Off" },
	{ key = "fade", text = "Fade", label = "Fade" },
	{ key = "pop", text = "Pop", label = "Pop" },
	{ key = "grow", text = "Zoom", label = "Zoom" },
	{ key = "slide", text = "Slide", label = "Slide" },
}

ns.TRANSITIONS_OUT = {
	{ key = "none", text = "Off", label = "Off" },
	{ key = "fade", text = "Fade", label = "Fade" },
	{ key = "shrink", text = "Shrink", label = "Shrink" },
	{ key = "zoom", text = "Zoom", label = "Zoom" },
	{ key = "drop", text = "Drop", label = "Drop" },
}

ns.DIRECTIONS = {
	{ key = "up", text = "Up" },
	{ key = "down", text = "Down" },
}

ns.BG_STYLES = {
	{ key = "dark", label = "Dark" },
	{ key = "dialog", label = "Light paper", tex = "Interface\\DialogFrame\\UI-DialogBox-Background" },
	{ key = "darkdialog", label = "Dark paper", tex = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark" },
	{ key = "marble", label = "Marble", tex = "Interface\\FrameGeneral\\UI-Background-Marble" },
	{ key = "rock", label = "Rock", tex = "Interface\\FrameGeneral\\UI-Background-Rock" },
}

---------------------------------------------------------------------------
-- Spell School Colors & Names (Bitmask Aware + User Overrides)
---------------------------------------------------------------------------
local SCHOOLS = {
	[1] = { key = "physical", name = "Physical", r = 1.00, g = 0.92, b = 0.70 },
	[2] = { key = "holy", name = "Holy", r = 1.00, g = 0.90, b = 0.50 },
	[4] = { key = "fire", name = "Fire", r = 1.00, g = 0.48, b = 0.16 },
	[8] = { key = "nature", name = "Nature", r = 0.36, g = 0.94, b = 0.42 },
	[16] = { key = "frost", name = "Frost", r = 0.42, g = 0.84, b = 1.00 },
	[32] = { key = "shadow", name = "Shadow", r = 0.72, g = 0.44, b = 0.98 },
	[64] = { key = "arcane", name = "Arcane", r = 0.96, g = 0.58, b = 0.98 },
}

ns.CATEGORY_COLORS = {
	incomingPhysical = { 0.96, 0.28, 0.24 },
	incomingSpell = { 0.88, 0.40, 0.94 },
	heal = { 0.26, 0.94, 0.42 },
	healCrit = { 0.48, 1.00, 0.58 },
	energize = { 0.34, 0.68, 1.00 },
	mitigation = { 0.78, 0.82, 0.88 },
	proc = { 1.00, 0.84, 0.24 },
	combo = { 1.00, 0.72, 0.18 },
	xp = { 0.72, 0.48, 1.00 },
	rep = { 0.45, 0.72, 1.00 },
	honor = { 1.00, 0.78, 0.22 },
	loot = { 0.94, 0.88, 0.64 },
	money = { 1.00, 0.86, 0.26 },
	skill = { 0.46, 0.84, 1.00 },
	combat = { 0.98, 0.36, 0.26 },
	stealth = { 0.64, 0.74, 0.96 },
	warning = { 1.00, 0.22, 0.18 },
	summary = { 0.96, 0.82, 0.36 },
	pet = { 0.86, 0.76, 0.56 },
}

local SCHOOL_BITS = { 64, 32, 16, 8, 4, 2, 1 }

function ns.GetColor(key)
	local pal = ns.db and ns.db.colors
	local c = (pal and pal[key]) or ns.CATEGORY_COLORS[key]
	if c then
		return c[1] or 1, c[2] or 1, c[3] or 1
	end
	return 1, 1, 1
end

local function ResolveSchoolColor(s)
	local pal = ns.db and ns.db.colors
	local c = pal and pal[s.key]
	if c then
		return s.name, c[1] or s.r, c[2] or s.g, c[3] or s.b
	end
	return s.name, s.r, s.g, s.b
end

function ns.GetSchoolInfo(mask)
	if not ns.IsNotSecret(mask) then
		return ResolveSchoolColor(SCHOOLS[1])
	end
	local m = tonumber(mask) or 1
	if SCHOOLS[m] then
		return ResolveSchoolColor(SCHOOLS[m])
	end
	-- Multi-school bitmask: prioritize magic schools over physical
	if bit and bit.band then
		for i = 1, #SCHOOL_BITS do
			local bitVal = SCHOOL_BITS[i]
			if bit.band(m, bitVal) ~= 0 then
				return ResolveSchoolColor(SCHOOLS[bitVal])
			end
		end
	end
	return ResolveSchoolColor(SCHOOLS[1])
end

---------------------------------------------------------------------------
-- Font Lookup & Application
---------------------------------------------------------------------------
local function GetLSM()
	local ls = _G.LibStub
	if type(ls) == "table" and ls.GetLibrary then
		local ok, lsm = pcall(ls.GetLibrary, ls, "LibSharedMedia-3.0", true)
		if ok and type(lsm) == "table" then return lsm end
	end
	return nil
end

function ns.GetFontList()
	local list = {}
	for i = 1, #ns.BUILTIN_FONTS do
		list[i] = ns.BUILTIN_FONTS[i]
	end
	local lsm = GetLSM()
	if lsm and lsm.HashTable then
		local ht = lsm:HashTable("font")
		if type(ht) == "table" then
			local names = {}
			for name in pairs(ht) do names[#names + 1] = name end
			table.sort(names)
			for i = 1, #names do
				local n = names[i]
				list[#list + 1] = { key = "lsm:" .. n, label = n, path = ht[n], tag = "LSM" }
			end
		end
	end
	return list
end

function ns.GetFontPath(key)
	key = ns.NormalizeFontKey(key)
	if FONT_BY_KEY[key] then return FONT_BY_KEY[key] end
	if key:sub(1, 4) == "lsm:" then
		local lsm = GetLSM()
		if lsm and lsm.Fetch then
			local p = lsm:Fetch("font", key:sub(5), true)
			if type(p) == "string" and p ~= "" then return p end
		end
	end
	return FONT_BY_KEY["bebas"] or "Fonts\\FRIZQT__.TTF"
end

function ns.GetFontLabel(key)
	key = ns.NormalizeFontKey(key)
	local list = ns.GetFontList()
	local total = #list
	for i = 1, total do
		if list[i].key == key then
			return list[i].label, i, total
		end
	end
	if type(key) == "string" and key:sub(1, 4) == "lsm:" then
		return key:sub(5), 1, math.max(1, total)
	end
	return (list[1] and list[1].label) or "Bebas Neue", 1, math.max(1, total)
end

function ns.GetNextFontKey(currentKey, delta)
	currentKey = ns.NormalizeFontKey(currentKey)
	local list = ns.GetFontList()
	local total = #list
	if total == 0 then return currentKey or "bebas" end
	local idx = 1
	for i = 1, total do
		if list[i].key == currentKey then
			idx = i
			break
		end
	end
	local step = (delta and delta < 0) and -1 or 1
	local nextIdx = ((idx - 1 + step) % total) + 1
	return list[nextIdx].key
end

local failedFontPaths = {}

local function SafeSetFont(fs, path, sz, flags, cacheFailure)
	if type(path) ~= "string" or path == "" then return false end
	if cacheFailure and failedFontPaths[path] then return false end
	local callOk, applied = pcall(fs.SetFont, fs, path, sz, flags)
	if not callOk then
		if cacheFailure then
			failedFontPaths[path] = true
		end
		return false
	end
	return applied == true
end

function ns.ApplyFont(fs, key, size, outline, shadow)
	if not fs then return end
	local path = ns.GetFontPath(key)
	local sz = ns.Clamp(math.floor((size or 18) + 0.5), 8, 64)
	local flags = outline or ""
	local fallback = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
	local ok = SafeSetFont(fs, path, sz, flags, path ~= fallback)
	if not ok and flags ~= "" and not failedFontPaths[path] then
		ok = SafeSetFont(fs, path, sz, "", false)
	end
	if not ok then
		ok = SafeSetFont(fs, fallback, sz, flags, false)
	end
	if not ok and flags ~= "" then
		ok = SafeSetFont(fs, fallback, sz, "", false)
	end
	if not ok then
		fs:SetFontObject("GameFontNormal")
	end
	if shadow then
		fs:SetShadowColor(0, 0, 0, 0.95)
		fs:SetShadowOffset(1.5, -1.5)
	else
		fs:SetShadowColor(0, 0, 0, 0)
		fs:SetShadowOffset(0, 0)
	end
end

---------------------------------------------------------------------------
-- Dave's HUD Chrome & 3-Sliced Brass Pill Buttons
---------------------------------------------------------------------------
function ns.SetScaledPreserveCenter(f, newScale)
	if not f then return end
	local s = ns.Clamp(newScale or 1.0, 0.50, 1.50)
	local old = f:GetScale() or 1.0
	if math.abs(old - s) < 0.0001 then return end
	local cx, cy = f:GetCenter()
	f:SetScale(s)
	if cx and cy then
		local r = old / s
		f:ClearAllPoints()
		f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * r, cy * r)
	end
end

function ns.ApplyDialogChrome(bgTex, scrimTex, styleKey, alpha)
	if not bgTex then return end
	local a = ns.Clamp(alpha or 0.80, 0.20, 1.00)
	local found = nil
	for i = 1, #ns.BG_STYLES do
		if ns.BG_STYLES[i].key == styleKey then
			found = ns.BG_STYLES[i]
			break
		end
	end
	if found and found.tex then
		bgTex:SetTexture(found.tex, "REPEAT", "REPEAT")
		bgTex:SetTexCoord(0, 1, 0, 1)
		bgTex:SetHorizTile(true)
		bgTex:SetVertTile(true)
		bgTex:SetVertexColor(1, 1, 1, a)
	else
		bgTex:SetHorizTile(false)
		bgTex:SetVertTile(false)
		bgTex:SetColorTexture(0, 0, 0, a)
		bgTex:SetVertexColor(1, 1, 1, 1)
	end
	if scrimTex then
		local scrimA = 0
		if styleKey == "marble" then
			scrimA = 0.42 * a
		elseif styleKey == "dialog" then
			scrimA = 0.18 * a
		end
		scrimTex:SetColorTexture(0, 0, 0, scrimA)
		scrimTex:SetVertexColor(1, 1, 1, 1)
	end
end

local function SetPillSlices(btn, texPath, layer, blend, alpha)
	local h = btn:GetHeight()
	local cap = math.min(math.floor(h * 0.5 + 0.5), math.floor(btn:GetWidth() * 0.48))
	local l = btn:CreateTexture(nil, layer)
	l:SetTexture(texPath)
	l:SetTexCoord(0, 0.25, 0, 1)
	l:SetPoint("TOPLEFT")
	l:SetPoint("BOTTOMLEFT")
	l:SetWidth(cap)

	local r = btn:CreateTexture(nil, layer)
	r:SetTexture(texPath)
	r:SetTexCoord(0.75, 1, 0, 1)
	r:SetPoint("TOPRIGHT")
	r:SetPoint("BOTTOMRIGHT")
	r:SetWidth(cap)

	local m = btn:CreateTexture(nil, layer)
	m:SetTexture(texPath)
	m:SetTexCoord(0.25, 0.75, 0, 1)
	m:SetPoint("TOPLEFT", l, "TOPRIGHT")
	m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")

	if blend then
		l:SetBlendMode(blend)
		m:SetBlendMode(blend)
		r:SetBlendMode(blend)
	end
	if alpha then
		l:SetAlpha(alpha)
		m:SetAlpha(alpha)
		r:SetAlpha(alpha)
	end
	return l, m, r
end

function ns.CreatePillButton(parent, label, width, height, onClick)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 88, height or 22)

	btn.bgL, btn.bgM, btn.bgR = SetPillSlices(btn, ns.MEDIA.pill, "BACKGROUND", nil, 1)
	btn.hlL, btn.hlM, btn.hlR = SetPillSlices(btn, ns.MEDIA.pill, "HIGHLIGHT", "ADD", 0.35)
	btn.actL, btn.actM, btn.actR = SetPillSlices(btn, ns.MEDIA.pill, "OVERLAY", "ADD", 0.30)
	btn.actL:Hide()
	btn.actM:Hide()
	btn.actR:Hide()

	local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetText(label or "")
	fs:SetTextColor(0.91, 0.85, 0.66)
	btn.label = fs

	function btn:SetActive(active)
		local on = active == true
		self.actL:SetShown(on)
		self.actM:SetShown(on)
		self.actR:SetShown(on)
		if on then
			self.label:SetTextColor(1.0, 0.84, 0.16)
		else
			self.label:SetTextColor(0.91, 0.85, 0.66)
		end
	end

	if onClick then
		btn:SetScript("OnClick", function(self)
			ns.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			onClick(self)
		end)
	end
	return btn
end
