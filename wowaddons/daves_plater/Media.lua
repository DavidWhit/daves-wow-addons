-- daves_plater / Media.lua
-- Font registry (17 bundled non-serif OFL/Apache + 3 kept WoW client + optional LibSharedMedia-3.0;
-- house rule: never include serif fonts), handcrafted TGA bar textures, brass 3-sliced pill buttons,
-- and Dave's HUD dialog chrome.

local ADDON, ns = ...

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local FONTS_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\"

ns.MEDIA = {
	bar_brass = MEDIA .. "bar_brass.tga",
	bar_gloss = MEDIA .. "bar_gloss.tga",
	bar_flat = MEDIA .. "bar_flat.tga",
	bar_bevel = MEDIA .. "bar_bevel.tga",
	bar_grain = MEDIA .. "bar_grain.tga",
	pill = MEDIA .. "pill.tga",
	arrow_left = MEDIA .. "arrow_left.tga",
	arrow_right = MEDIA .. "arrow_right.tga",
	crest_elite = MEDIA .. "crest_elite.tga",
	crest_rare = MEDIA .. "crest_rare.tga",
	crest_boss = MEDIA .. "crest_boss.tga",
	shield = MEDIA .. "shield.tga",
	quest = MEDIA .. "quest.tga",
	spark = MEDIA .. "spark.tga",
}

ns.BAR_TEXTURES = {
	{ key = "bar_brass", label = "Dave Brass", path = ns.MEDIA.bar_brass },
	{ key = "bar_gloss", label = "Dave Gloss", path = ns.MEDIA.bar_gloss },
	{ key = "bar_flat", label = "Dave Flat", path = ns.MEDIA.bar_flat },
	{ key = "bar_bevel", label = "Dave Bevel", path = ns.MEDIA.bar_bevel },
	{ key = "bar_grain", label = "Dave Grain", path = ns.MEDIA.bar_grain },
}

local BAR_BY_KEY = {}
for _, item in ipairs(ns.BAR_TEXTURES) do
	BAR_BY_KEY[item.key] = item.path
end

ns.BUILTIN_FONTS = {
	-- 17 bundled static non-serif SIL OFL / Apache 2.0 combat & nameplate fonts (never include serif fonts)
	{ key = "barlow_bold", label = "Barlow Condensed", path = FONTS_DIR .. "BarlowCondensed-Bold.ttf", group = "Custom" },
	{ key = "bebas", label = "Bebas Neue", path = FONTS_DIR .. "BebasNeue-Regular.ttf", group = "Custom" },
	{ key = "fjalla", label = "Fjalla One", path = FONTS_DIR .. "FjallaOne-Regular.ttf", group = "Custom" },
	{ key = "rajdhani", label = "Rajdhani Bold", path = FONTS_DIR .. "Rajdhani-Bold.ttf", group = "Custom" },
	{ key = "kanit", label = "Kanit Bold", path = FONTS_DIR .. "Kanit-Bold.ttf", group = "Custom" },
	{ key = "russo", label = "Russo One", path = FONTS_DIR .. "RussoOne-Regular.ttf", group = "Custom" },
	{ key = "chakra", label = "Chakra Petch", path = FONTS_DIR .. "ChakraPetch-Bold.ttf", group = "Custom" },
	{ key = "orbitron", label = "Orbitron Future", path = FONTS_DIR .. "Orbitron-Bold.ttf", group = "Custom" },
	{ key = "anton", label = "Anton Impact", path = FONTS_DIR .. "Anton-Regular.ttf", group = "Custom" },
	{ key = "archivo", label = "Archivo Black", path = FONTS_DIR .. "ArchivoBlack-Regular.ttf", group = "Custom" },
	{ key = "bangers", label = "Bangers Comic", path = FONTS_DIR .. "Bangers-Regular.ttf", group = "Custom" },
	{ key = "luckiest", label = "Luckiest Guy", path = FONTS_DIR .. "LuckiestGuy-Regular.ttf", group = "Custom" },
	{ key = "dynapuff", label = "DynaPuff Bubble", path = FONTS_DIR .. "DynaPuff-Bold.ttf", group = "Custom" },
	{ key = "marker", label = "Permanent Marker", path = FONTS_DIR .. "PermanentMarker-Regular.ttf", group = "Custom" },
	{ key = "fugaz", label = "Fugaz One", path = FONTS_DIR .. "FugazOne-Regular.ttf", group = "Custom" },
	{ key = "silkscreen", label = "Silkscreen Pixel", path = FONTS_DIR .. "Silkscreen-Regular.ttf", group = "Custom" },
	{ key = "jetbrains", label = "JetBrains Mono", path = FONTS_DIR .. "JetBrainsMono-Bold.ttf", group = "Custom" },
	-- 3 kept WoW: Forever client fonts
	{ key = "friz", label = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF", group = "WoW" },
	{ key = "arialn", label = "Arial Narrow", path = "Fonts\\ARIALN.TTF", group = "WoW" },
	{ key = "f2002", label = "2002 Clean", path = "Fonts\\2002.TTF", group = "WoW" },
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
for _, item in ipairs(ns.BUILTIN_FONTS) do
	FONT_BY_KEY[item.key] = item.path
end

function ns.NormalizeFontKey(key)
	if type(key) ~= "string" or key == "" then return "barlow_bold" end
	if RETIRED_FONT_MAP[key] then return RETIRED_FONT_MAP[key] end
	if FONT_BY_KEY[key] or (key:sub(1, 4) == "lsm:" and #key > 4) then return key end
	return "barlow_bold"
end

ns.OUTLINES = {
	{ key = "", label = "None" },
	{ key = "OUTLINE", label = "Thin" },
	{ key = "THICKOUTLINE", label = "Thick" },
	{ key = "MONOCHROME,OUTLINE", label = "Crisp" },
}

ns.BG_STYLES = {
	{ key = "dark", label = "Dark" },
	{ key = "dialog", label = "Light paper", tex = "Interface\\DialogFrame\\UI-DialogBox-Background" },
	{ key = "darkdialog", label = "Dark paper", tex = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark" },
	{ key = "marble", label = "Marble", tex = "Interface\\FrameGeneral\\UI-Background-Marble" },
	{ key = "rock", label = "Rock", tex = "Interface\\FrameGeneral\\UI-Background-Rock" },
}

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
			for name in pairs(ht) do
				names[#names + 1] = name
			end
			table.sort(names)
			for i = 1, #names do
				local n = names[i]
				list[#list + 1] = { key = "lsm:" .. n, label = n .. " (LSM)", path = ht[n], group = "LSM" }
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
	return FONT_BY_KEY["barlow_bold"] or "Fonts\\FRIZQT__.TTF"
end

function ns.GetBarTexture(key)
	if type(key) == "string" and BAR_BY_KEY[key] then
		return BAR_BY_KEY[key]
	end
	return ns.MEDIA.bar_brass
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
	local sz = ns.Clamp(math.floor((size or 11) + 0.5), 6, 48)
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
		fs:SetShadowColor(0, 0, 0, 0.92)
		fs:SetShadowOffset(1, -1)
	else
		fs:SetShadowColor(0, 0, 0, 0)
		fs:SetShadowOffset(0, 0)
	end
end

---------------------------------------------------------------------------
-- Dave's HUD Chrome & 3-Sliced Brass Pill Buttons
---------------------------------------------------------------------------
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
		bgTex:SetVertexColor(1, 1, 1, 1) -- avoid a*a double-alpha after textured styles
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
	btn:SetSize(width or 84, height or 22)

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
