local Theme = {
	WINDOW_W = 960,
	WINDOW_H = 620,
	TITLE_H = 44,
	TAB_H = 36,
	FOOTER_H = 30,
	CONTENT_BOTTOM = 30,
	GUTTER = 12,
	ICON_ITEMS = 20,
	ICON_ADVICE = 26,
	FONT_MIN = 11,
	SLIDER_W = 10,
	SLIDER_THUMB_H = 32,
	QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
	LOGO_ICON = "Interface\\AddOns\\Huck\\Media\\Shared\\HuckLogo",
	GOLD_ICON = "Interface\\MoneyFrame\\UI-GoldIcon",
	SILVER_ICON = "Interface\\MoneyFrame\\UI-SilverIcon",
	COPPER_ICON = "Interface\\MoneyFrame\\UI-CopperIcon",
	CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask",
	MINIMAP_MASK = "Interface\\Minimap\\UI-Minimap-Background",
	MINIMAP_BORDER = "Interface\\Minimap\\MiniMap-TrackingBorder",
	MINIMAP_HIGHLIGHT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight",
	TICK_TEXTURE = "Interface\\Buttons\\UI-CheckBox-Check",
	WARNING_TEXTURE = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew",
	FRIZ = "Fonts\\FRIZQT__.TTF",
	ARIALN = "Fonts\\ARIALN.TTF",
}

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb3(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

-- Default WoW-Native Bronze tokens (mutated in-place when switching themes).
Theme.WINDOW = Hex(23, 18, 13, 1)
Theme.CARD = Hex(34, 27, 20, 1)
Theme.WELL = Hex(19, 15, 10, 1)
Theme.CHROME_HEADER = Hex(44, 34, 23, 1)
Theme.CHROME_HEADER_BOT = Hex(32, 24, 16, 1)
Theme.CHROME_FRAME = Hex(61, 46, 31, 1)
Theme.BORDER_FRAME = Hex(117, 91, 56, 1)
Theme.BORDER = Hex(79, 62, 42, 1)
Theme.BORDER_SUBTLE = Hex(52, 40, 28, 1)

Theme.ACCENT = Rgb3(230, 188, 90)
Theme.BRASS = Rgb3(184, 141, 62)
Theme.LEAF_ACCENT = Rgb3(122, 194, 83)
Theme.LEAF_FOCUS = Rgb3(157, 212, 90)
Theme.TEXT = Rgb3(244, 237, 226)
Theme.TEXT_SECONDARY = Rgb3(198, 184, 162)
Theme.MUTED = Rgb3(142, 127, 105)

Theme.POSITIVE = Rgb3(82, 201, 138)
Theme.NEGATIVE = Rgb3(229, 115, 92)
Theme.WARNING = Rgb3(230, 174, 69)
Theme.INFO = Rgb3(105, 171, 232)

Theme.NET_LINE = Rgb3(230, 188, 90)
Theme.GOLD_LINE = Rgb3(105, 171, 232)
Theme.CHART_GRID = Hex(52, 40, 28, 1)
Theme.CHART_BAND = Hex(29, 23, 16, 1)

Theme.CASH_COL = Rgb3(230, 188, 90)
Theme.BAGS_COL = Rgb3(105, 171, 232)
Theme.BANK_COL = Rgb3(82, 201, 138)
Theme.GEAR_COL = Rgb3(184, 94, 232)

Theme.IN_BAR = Rgb3(82, 201, 138)
Theme.OUT_BAR = Rgb3(229, 115, 92)
Theme.UNKNOWN_BAR = Rgb3(181, 101, 82)

Theme.XP_FILL = Rgb3(184, 141, 62)
Theme.RESTED_FILL = Rgb3(105, 171, 232)

Theme.CHIP = Hex(45, 36, 27, 1)
Theme.CHIP_HOVER = Hex(61, 49, 36, 1)
Theme.CHIP_ON = Hex(61, 47, 30, 1)
Theme.TRACK = Hex(16, 13, 9, 1)
Theme.BAR_TRACK = Hex(36, 28, 20, 1)

Theme.INPUT_BG = Hex(16, 13, 9, 1)
Theme.INPUT_BORDER = Hex(79, 62, 42, 1)
Theme.INPUT_FOCUS = Hex(230, 188, 90, 1)

Theme.SCROLL_TRACK = Hex(13, 11, 7, 1)
Theme.SCROLL_THUMB = Hex(184, 145, 67, 1)
Theme.SCROLL_THUMB_HOVER = Hex(217, 174, 82, 1)

Theme.TAB_ACTIVE = Hex(61, 47, 30, 1)
Theme.TAB_ACTIVE_BOT = Hex(38, 29, 18, 1)
Theme.TAB_HOVER = Hex(54, 42, 29, 1)

Theme.ROW_BG = Hex(27, 21, 15, 1)
Theme.ROW_ALT = Hex(31, 24, 18, 1)
Theme.ROW_HOVER = Hex(45, 35, 25, 1)
Theme.ROW_SELECTED = Hex(54, 42, 27, 1)
Theme.ROW_BORDER_HOVER = Hex(217, 174, 82, 1)

Theme.BTN_PRIMARY = Hex(94, 66, 27, 1)
Theme.BTN_PRIMARY_HOVER = Hex(117, 83, 34, 1)
Theme.BTN_PRIMARY_PRESSED = Hex(65, 44, 17, 1)
Theme.BTN_PRIMARY_BORDER = Hex(217, 174, 82, 1)
Theme.BTN_PRIMARY_BORDER_HOVER = Hex(242, 203, 107, 1)
Theme.BTN_PRIMARY_TEXT = Rgb3(255, 241, 206)
Theme.BTN_PRIMARY_TEXT_HOVER = Rgb3(255, 245, 220)
Theme.BTN_PRIMARY_HILITE = Hex(138, 101, 46, 0.75)

Theme.BTN_SECONDARY = Hex(45, 36, 27, 1)
Theme.BTN_SECONDARY_HOVER = Hex(61, 49, 36, 1)
Theme.BTN_SECONDARY_PRESSED = Hex(34, 26, 19, 1)
Theme.BTN_SECONDARY_BORDER = Hex(106, 84, 56, 1)
Theme.BTN_SECONDARY_BORDER_HOVER = Hex(166, 131, 72, 1)
Theme.BTN_SECONDARY_TEXT = Rgb3(232, 222, 201)
Theme.BTN_SECONDARY_TEXT_HOVER = Rgb3(247, 239, 226)
Theme.BTN_SECONDARY_HILITE = Hex(74, 59, 43, 0.7)

Theme.BTN_DANGER = Hex(61, 33, 27, 1)
Theme.BTN_DANGER_HOVER = Hex(110, 44, 34, 1)
Theme.BTN_DANGER_PRESSED = Hex(74, 27, 20, 1)
Theme.BTN_DANGER_BORDER = Hex(117, 68, 56, 1)
Theme.BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1)
Theme.BTN_DANGER_TEXT = Rgb3(232, 210, 198)
Theme.BTN_DANGER_TEXT_HOVER = Rgb3(255, 241, 206)
Theme.BTN_DANGER_HILITE = Hex(128, 66, 54, 0.6)

Theme.BTN_DISABLED = Hex(28, 22, 16, 0.7)
Theme.BTN_DISABLED_BORDER = Hex(52, 40, 28, 0.7)
Theme.BTN_DISABLED_TEXT = Rgb3(117, 104, 87)

Theme.PILL_LIVE_BG = Hex(22, 38, 27, 1)
Theme.PILL_LIVE_TEXT = Rgb3(184, 232, 205)
Theme.PILL_CACHED_BG = Hex(38, 32, 19, 1)
Theme.PILL_CACHED_TEXT = Rgb3(240, 212, 155)
Theme.PILL_STALE_BG = Hex(43, 24, 21, 1)
Theme.PILL_STALE_TEXT = Rgb3(245, 181, 168)
Theme.PILL_MUTED_BG = Hex(30, 24, 18, 1)
Theme.PILL_MUTED_TEXT = Rgb3(198, 184, 162)

Theme.TAG_BG = Hex(30, 24, 18, 1)
Theme.TAG_TEXT = Rgb3(198, 184, 162)
Theme.TAG_BORDER = Hex(61, 48, 34, 1)

Theme.VERDICT_DE_FG = Rgb3(184, 94, 232)
Theme.VERDICT_DE_BG = Hex(37, 22, 46, 1)
Theme.VERDICT_DE_BORDER = Hex(104, 56, 130, 1)

Theme.VERDICT_AH_FG = Rgb3(105, 171, 232)
Theme.VERDICT_AH_BG = Hex(20, 34, 48, 1)
Theme.VERDICT_AH_BORDER = Hex(53, 97, 138, 1)

Theme.VERDICT_VENDOR_FG = Rgb3(230, 174, 69)
Theme.VERDICT_VENDOR_BG = Hex(42, 33, 18, 1)
Theme.VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1)

Theme.VERDICT_KEEP_FG = Rgb3(198, 184, 162)
Theme.VERDICT_KEEP_BG = Hex(36, 30, 23, 1)
Theme.VERDICT_KEEP_BORDER = Hex(79, 62, 42, 1)

Theme.CONF_HIGH_FG = Rgb3(82, 201, 138)
Theme.CONF_HIGH_BG = Hex(22, 38, 27, 1)
Theme.CONF_HIGH_BORDER = Hex(45, 89, 62, 1)

Theme.CONF_MED_FG = Rgb3(105, 171, 232)
Theme.CONF_MED_BG = Hex(20, 34, 48, 1)
Theme.CONF_MED_BORDER = Hex(47, 84, 120, 1)

Theme.CONF_UNKNOWN_FG = Rgb3(142, 127, 105)
Theme.CONF_UNKNOWN_BG = Hex(30, 24, 18, 1)
Theme.CONF_UNKNOWN_BORDER = Hex(66, 53, 38, 1)

Theme.QUALITY = {
	[0] = Rgb3(157, 157, 157),
	[1] = Rgb3(244, 237, 226),
	[2] = Rgb3(46, 230, 64),
	[3] = Rgb3(51, 145, 235),
	[4] = Rgb3(184, 94, 232),
	[5] = Rgb3(255, 138, 31),
}

Theme.STANDING_COLOR = {
	[1] = Rgb3(229, 82, 72),
	[2] = Rgb3(229, 115, 92),
	[3] = Rgb3(230, 148, 82),
	[4] = Rgb3(230, 188, 90),
	[5] = Rgb3(140, 206, 86),
	[6] = Rgb3(105, 171, 232),
	[7] = Rgb3(82, 190, 210),
	[8] = Rgb3(82, 201, 138),
}

local S = {
	pendingIcons = {},
	iconFrame = nil,
	themes = {},
	themeOrder = {},
	activeThemeId = "bronze",
	textSize = "normal",
	ambientMotion = true,
	listeners = {},
	fonts = setmetatable({}, { __mode = "k" }),
	surfaces = setmetatable({}, { __mode = "k" }),
}

local TEXT_SIZE_DELTAS = {
	compact = -1,
	normal = 0,
	large = 2,
}

local CHIP_METRICS = {
	DEFAULT_PAD = 10,
	DOT_INSET = 8,
	DOT_SIZE = 6,
	DOT_GAP = 6,
	WARN_SIZE = 12,
	WARN_INSET = 6,
}

local MONEY_GAP_PREFIX = 1
local MONEY_GAP_COIN = 3
local MONEY_GAP_GROUP = 4

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return
	end
	return packed[2], packed[3], packed[4], packed[5]
end

local function EnsureUi()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		HuckDB.ui = {}
	end
	return HuckDB.ui
end

local function SetShown(region, on)
	if region == nil then
		return
	end
	if on then
		if region.Show then
			region:Show()
		end
		return
	end
	if region.Hide then
		region:Hide()
	end
end

local function SetText(fs, text)
	if fs ~= nil and fs.SetText then
		if fs.themeSize == nil then
			Theme.ApplyFont(fs, "body", Theme.FONT_MIN)
		end
		fs:SetText(text or "")
	end
end

local function SetColor(fs, rgb)
	if fs ~= nil and fs.SetTextColor and type(rgb) == "table" then
		fs:SetTextColor(rgb[1], rgb[2], rgb[3], rgb[4] or 1)
	end
end

local function SetFill(tex, rgb, alpha)
	if tex ~= nil and tex.SetColorTexture and type(rgb) == "table" then
		tex:SetColorTexture(rgb[1], rgb[2], rgb[3], alpha or rgb[4] or 1)
	end
end

local function CopyRgb(dst, src)
	if type(dst) ~= "table" or type(src) ~= "table" then
		return
	end
	dst[1] = src[1]
	dst[2] = src[2]
	dst[3] = src[3]
	dst[4] = src[4]
end

local function ApplyTokenTable(tokens)
	if type(tokens) ~= "table" then
		return
	end
	for key, val in pairs(tokens) do
		if type(val) == "table" then
			if key == "QUALITY" or key == "STANDING_COLOR" then
				if type(Theme[key]) ~= "table" then
					Theme[key] = {}
				end
				for idx, sub in pairs(val) do
					if type(Theme[key][idx]) == "table" then
						CopyRgb(Theme[key][idx], sub)
					else
						Theme[key][idx] = { sub[1], sub[2], sub[3], sub[4] }
					end
				end
			elseif type(Theme[key]) == "table" then
				CopyRgb(Theme[key], val)
			else
				Theme[key] = { val[1], val[2], val[3], val[4] }
			end
		end
	end
end

local function NotifyThemeChanged()
	for surface, kind in pairs(S.surfaces) do
		if type(surface) == "table" then
			if type(surface.Repaint) == "function" then
				pcall(surface.Repaint, surface)
			elseif kind == "card" then
				SetFill(surface.themeFill, Theme.CARD)
				Theme.PaintBorder(surface.themeEdges, Theme.BORDER)
			elseif kind == "well" then
				SetFill(surface.themeFill, Theme.WELL)
				Theme.PaintBorder(surface.themeEdges, Theme.BORDER_SUBTLE)
			elseif kind == "input" then
				SetFill(surface.themeFill, Theme.INPUT_BG)
				Theme.PaintBorder(surface.themeBorder, surface.focused and Theme.INPUT_FOCUS or Theme.INPUT_BORDER)
				SetColor(surface, Theme.TEXT)
				SetColor(surface.placeholder, Theme.MUTED)
			elseif kind == "slider" then
				SetFill(surface.themeTrack, Theme.SCROLL_TRACK)
				SetFill(surface.themeThumb, surface.hovering and Theme.SCROLL_THUMB_HOVER or Theme.SCROLL_THUMB)
			end
		end
	end
	local i = 1
	while i <= #S.listeners do
		local fn = S.listeners[i]
		if type(fn) == "function" then
			pcall(fn, S.activeThemeId, S.textSize)
		end
		i = i + 1
	end
end

function Theme.RegisterTheme(id, spec)
	if type(id) ~= "string" or id == "" or type(spec) ~= "table" then
		return false
	end
	if S.themes[id] == nil then
		S.themeOrder[#S.themeOrder + 1] = id
	end
	spec.id = id
	S.themes[id] = spec
	if id == S.activeThemeId then
		ApplyTokenTable(spec.tokens)
	end
	return true
end

function Theme.GetTheme(id)
	local key = id or S.activeThemeId
	return S.themes[key] or S.themes.bronze
end

function Theme.ActiveThemeId()
	return S.activeThemeId
end

function Theme.ListThemes()
	local out = {}
	local i = 1
	while i <= #S.themeOrder do
		local id = S.themeOrder[i]
		local spec = S.themes[id]
		if type(spec) == "table" then
			out[#out + 1] = {
				id = id,
				name = spec.name or id,
				shortName = spec.shortName or spec.name or id,
				description = spec.description or "",
				hasMotion = type(spec.motion) == "table" and type(spec.motion.textures) == "table" and #spec.motion.textures > 0,
			}
		end
		i = i + 1
	end
	return out
end

function Theme.ActiveMotionSpec()
	local spec = Theme.GetTheme()
	if type(spec) == "table" and type(spec.motion) == "table" and type(spec.motion.textures) == "table" and #spec.motion.textures > 0 then
		return spec.motion
	end
	return nil
end

function Theme.SetTheme(id, opts)
	opts = opts or {}
	local resolved = id
	if type(resolved) ~= "string" or S.themes[resolved] == nil then
		resolved = "bronze"
	end
	S.activeThemeId = resolved
	local spec = S.themes[resolved]
	if type(spec) == "table" then
		ApplyTokenTable(spec.tokens)
	end
	if opts.persist ~= false then
		local ui = EnsureUi()
		ui.theme = resolved
	end
	if opts.silent ~= true then
		NotifyThemeChanged()
	end
	return resolved
end

function Theme.TextSize()
	return S.textSize
end

function Theme.TextSizeDelta()
	return TEXT_SIZE_DELTAS[S.textSize] or 0
end

function Theme.NormalizeTextSize(preset)
	if preset == "compact" or preset == "normal" or preset == "large" then
		return preset
	end
	return "normal"
end

function Theme.SetTextSize(preset, opts)
	opts = opts or {}
	local resolved = Theme.NormalizeTextSize(preset)
	S.textSize = resolved
	if opts.persist ~= false then
		local ui = EnsureUi()
		ui.textSize = resolved
	end
	for fs in pairs(S.fonts) do
		if type(fs) == "table" and type(fs.themeBaseSize) == "number" then
			Theme.ApplyFont(fs, fs.themeStyle, fs.themeBaseSize)
		end
	end
	if opts.silent ~= true then
		NotifyThemeChanged()
	end
	return resolved
end

function Theme.AmbientMotion()
	return S.ambientMotion == true
end

function Theme.NormalizeAmbientMotion(val)
	if val == false then
		return false
	end
	return true
end

function Theme.SetAmbientMotion(on, opts)
	opts = opts or {}
	local resolved = Theme.NormalizeAmbientMotion(on)
	S.ambientMotion = resolved
	if opts.persist ~= false then
		local ui = EnsureUi()
		ui.ambientMotion = resolved
	end
	if opts.silent ~= true then
		NotifyThemeChanged()
	end
	return resolved
end

function Theme.LoadPreferences()
	local ui = EnsureUi()
	local savedTheme = ui.theme or "bronze"
	local savedSize = ui.textSize or "normal"
	local savedMotion = Theme.NormalizeAmbientMotion(ui.ambientMotion)
	if ui.ambientMotion == nil then
		ui.ambientMotion = savedMotion
	end
	Theme.SetTheme(savedTheme, { persist = false, silent = true })
	Theme.SetTextSize(savedSize, { persist = false, silent = true })
	Theme.SetAmbientMotion(savedMotion, { persist = false, silent = true })
	NotifyThemeChanged()
end

function Theme.SyncBackdrop(frame, kind)
	if type(frame) ~= "table" then
		return
	end
	local activeId = S.activeThemeId
	local i = 1
	while i <= #S.themeOrder do
		local id = S.themeOrder[i]
		local spec = S.themes[id]
		if id ~= activeId and type(spec) == "table" and type(spec.ClearBackdrop) == "function" then
			pcall(spec.ClearBackdrop, frame, kind)
		end
		i = i + 1
	end
	local activeSpec = S.themes[activeId]
	if type(activeSpec) == "table" and type(activeSpec.ApplyBackdrop) == "function" then
		pcall(activeSpec.ApplyBackdrop, frame, kind)
	end
end

function Theme.OnThemeChanged(fn)
	if type(fn) ~= "function" then
		return
	end
	local i = 1
	while i <= #S.listeners do
		if S.listeners[i] == fn then
			return
		end
		i = i + 1
	end
	S.listeners[#S.listeners + 1] = fn
end

function Theme.Rgb(hexRgb, a)
	if type(hexRgb) ~= "table" then
		return Theme.TEXT
	end
	return { hexRgb[1], hexRgb[2], hexRgb[3], a or 1 }
end

function Theme.QualityColor(quality)
	local rgb = Theme.QUALITY[quality]
	if type(rgb) == "table" then
		return rgb
	end
	return Theme.TEXT
end

function Theme.StandingColor(reaction)
	local rgb = Theme.STANDING_COLOR[reaction]
	if type(rgb) == "table" then
		return rgb
	end
	return Theme.INFO
end

function Theme.Fill(parent, rgb, a)
	local tex = parent:CreateTexture(nil, "BACKGROUND")
	tex:SetAllPoints(parent)
	local color = rgb or Theme.WINDOW
	SetFill(tex, color, a or color[4] or 1)
	return tex
end

function Theme.ShadeRgb(rgb, factor)
	if type(rgb) ~= "table" then
		return rgb
	end
	local f = type(factor) == "number" and factor or 1
	return {
		math.max(0, math.min(1, (rgb[1] or 0) * f)),
		math.max(0, math.min(1, (rgb[2] or 0) * f)),
		math.max(0, math.min(1, (rgb[3] or 0) * f)),
		rgb[4] or 1,
	}
end

function Theme.SetVerticalGradient(tex, topRgb, botRgb)
	if tex == nil or type(topRgb) ~= "table" then
		return false, "none"
	end
	if type(botRgb) ~= "table" then
		SetFill(tex, topRgb)
		return false, "flat"
	end
	local tr, tg, tb, ta = topRgb[1] or 0, topRgb[2] or 0, topRgb[3] or 0, topRgb[4] or 1
	local br, bg, bb, ba = botRgb[1] or 0, botRgb[2] or 0, botRgb[3] or 0, botRgb[4] or 1
	if type(tex.SetGradient) == "function" and type(CreateColor) == "function" then
		local okMin, minCol = pcall(CreateColor, br, bg, bb, ba)
		local okMax, maxCol = pcall(CreateColor, tr, tg, tb, ta)
		if okMin and okMax and minCol ~= nil and maxCol ~= nil then
			if tex.SetColorTexture then
				tex:SetColorTexture(1, 1, 1, 1)
			end
			local ok = pcall(tex.SetGradient, tex, "VERTICAL", minCol, maxCol)
			if ok then
				return true, "gradient"
			end
		end
	end
	if type(tex.SetGradientAlpha) == "function" then
		if tex.SetColorTexture then
			tex:SetColorTexture(1, 1, 1, 1)
		end
		local ok = pcall(tex.SetGradientAlpha, tex, "VERTICAL", br, bg, bb, ba, tr, tg, tb, ta)
		if ok then
			return true, "gradient_alpha"
		end
	end
	SetFill(tex, topRgb)
	return false, "flat"
end

Theme.ApplyGradient = Theme.SetVerticalGradient

function Theme.Hairline(parent, rgb)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	local color = rgb or Theme.BORDER_SUBTLE
	SetFill(tex, color, color[4] or 1)
	return tex
end

function Theme.PaintBorder(edges, rgb)
	if type(edges) ~= "table" or type(rgb) ~= "table" then
		return
	end
	local names = { "top", "bottom", "left", "right" }
	local i = 1
	while i <= #names do
		SetFill(edges[names[i]], rgb, rgb[4] or 1)
		i = i + 1
	end
end

function Theme.Border(parent, rgb, thickness)
	local color = rgb or Theme.BORDER
	local t = type(thickness) == "number" and thickness >= 1 and thickness or 1
	local edges = {}
	local function edge(pointA, relA, pointB, relB, w, h)
		local tex = parent:CreateTexture(nil, "BORDER")
		tex:SetPoint(pointA, parent, relA, 0, 0)
		tex:SetPoint(pointB, parent, relB, 0, 0)
		if w then
			tex:SetWidth(w)
		end
		if h then
			tex:SetHeight(h)
		end
		SetFill(tex, color, color[4] or 1)
		return tex
	end
	edges.top = edge("TOPLEFT", "TOPLEFT", "TOPRIGHT", "TOPRIGHT", nil, t)
	edges.bottom = edge("BOTTOMLEFT", "BOTTOMLEFT", "BOTTOMRIGHT", "BOTTOMRIGHT", nil, t)
	edges.left = edge("TOPLEFT", "TOPLEFT", "BOTTOMLEFT", "BOTTOMLEFT", t, nil)
	edges.right = edge("TOPRIGHT", "TOPRIGHT", "BOTTOMRIGHT", "BOTTOMRIGHT", t, nil)
	return edges
end

function Theme.Mask(tex, path)
	if tex == nil or type(path) ~= "string" or tex.SetMask == nil then
		return
	end
	SafeCall(tex.SetMask, tex, path)
end

local function ClampFont(size)
	if type(size) ~= "number" or size < Theme.FONT_MIN then
		return Theme.FONT_MIN
	end
	return size
end

function Theme.ApplyFont(fs, style, size)
	if fs == nil then
		return
	end
	local base = type(size) == "number" and size or Theme.FONT_MIN
	local actual = ClampFont(base + Theme.TextSizeDelta())
	local path = Theme.ARIALN
	if style == "title" or style == "tab" then
		path = Theme.FRIZ
	end
	if fs.SetFont then
		SafeCall(fs.SetFont, fs, path, actual, "")
	elseif fs.SetFontObject then
		if actual <= 11 then
			fs:SetFontObject(GameFontNormalSmall)
		else
			fs:SetFontObject(GameFontNormal)
		end
	end
	fs.themeStyle = style
	fs.themeBaseSize = base
	fs.themeSize = actual
	S.fonts[fs] = true
end

function Theme.Label(parent, style, size, rgb)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	Theme.ApplyFont(fs, style or "body", size)
	local color = rgb or Theme.TEXT
	SetColor(fs, color)
	if fs.SetShadowOffset then
		fs:SetShadowOffset(1, -1)
	end
	if fs.SetShadowColor then
		fs:SetShadowColor(0, 0, 0, 0.90)
	end
	if fs.SetJustifyH then
		fs:SetJustifyH("LEFT")
	end
	return fs
end

function Theme.Card(parent, x, y, w, h, opts)
	opts = opts or {}
	local card = CreateFrame("Frame", nil, parent)
	card:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	card:SetSize(w, h)
	local isWell = opts.well == true
	card.themeFill = Theme.Fill(card, isWell and Theme.WELL or Theme.CARD)
	card.themeEdges = Theme.Border(card, isWell and Theme.BORDER_SUBTLE or Theme.BORDER)
	S.surfaces[card] = isWell and "well" or "card"
	return card
end

function Theme.Well(parent, x, y, w, h)
	return Theme.Card(parent, x, y, w, h, { well = true })
end

-- Tooltip composition that preserves interactive visual handlers on controls.
local function InvokeHoverPair(frame, kind)
	if frame == nil then
		return
	end
	if kind == "enter" then
		if type(frame.themeStateEnter) == "function" then
			frame.themeStateEnter(frame)
		end
		if type(frame.themeTooltipEnter) == "function" then
			frame.themeTooltipEnter(frame)
		end
	else
		if type(frame.themeStateLeave) == "function" then
			frame.themeStateLeave(frame)
		end
		if type(frame.themeTooltipLeave) == "function" then
			frame.themeTooltipLeave(frame)
		end
	end
end

local function BindHoverDispatch(frame)
	if frame == nil or frame.SetScript == nil or frame.themeHoverBound == true then
		return
	end
	frame.themeHoverBound = true
	frame:SetScript("OnEnter", function(self)
		InvokeHoverPair(self, "enter")
	end)
	frame:SetScript("OnLeave", function(self)
		InvokeHoverPair(self, "leave")
	end)
end

local function PaintButtonVisual(btn)
	if btn == nil then
		return
	end
	local variant = btn.variant or "secondary"
	local state = btn.enabled == false and "disabled" or (btn.pressed and "pressed" or (btn.hovering and "hover" or "default"))
	btn.state = state
	local fillRgb, borderRgb, textRgb, hiliteRgb
	if state == "disabled" then
		fillRgb = Theme.BTN_DISABLED
		borderRgb = Theme.BTN_DISABLED_BORDER
		textRgb = Theme.BTN_DISABLED_TEXT
		hiliteRgb = nil
	elseif variant == "primary" then
		if state == "pressed" then
			fillRgb = Theme.BTN_PRIMARY_PRESSED
			borderRgb = Theme.BTN_PRIMARY_BORDER
			textRgb = Theme.BTN_PRIMARY_TEXT
			hiliteRgb = nil
		elseif state == "hover" then
			fillRgb = Theme.BTN_PRIMARY_HOVER
			borderRgb = Theme.BTN_PRIMARY_BORDER_HOVER
			textRgb = Theme.BTN_PRIMARY_TEXT_HOVER
			hiliteRgb = Theme.BTN_PRIMARY_HILITE
		else
			fillRgb = Theme.BTN_PRIMARY
			borderRgb = Theme.BTN_PRIMARY_BORDER
			textRgb = Theme.BTN_PRIMARY_TEXT
			hiliteRgb = Theme.BTN_PRIMARY_HILITE
		end
	elseif variant == "danger" then
		if state == "pressed" then
			fillRgb = Theme.BTN_DANGER_PRESSED
			borderRgb = Theme.BTN_DANGER_BORDER_HOVER
			textRgb = Theme.BTN_DANGER_TEXT_HOVER
			hiliteRgb = nil
		elseif state == "hover" then
			fillRgb = Theme.BTN_DANGER_HOVER
			borderRgb = Theme.BTN_DANGER_BORDER_HOVER
			textRgb = Theme.BTN_DANGER_TEXT_HOVER
			hiliteRgb = Theme.BTN_DANGER_HILITE
		else
			fillRgb = Theme.BTN_DANGER
			borderRgb = Theme.BTN_DANGER_BORDER
			textRgb = Theme.BTN_DANGER_TEXT
			hiliteRgb = Theme.BTN_DANGER_HILITE
		end
	else
		if state == "pressed" then
			fillRgb = Theme.BTN_SECONDARY_PRESSED
			borderRgb = Theme.BTN_SECONDARY_BORDER
			textRgb = Theme.BTN_SECONDARY_TEXT
			hiliteRgb = nil
		elseif state == "hover" then
			fillRgb = Theme.BTN_SECONDARY_HOVER
			borderRgb = Theme.BTN_SECONDARY_BORDER_HOVER
			textRgb = Theme.BTN_SECONDARY_TEXT_HOVER
			hiliteRgb = Theme.BTN_SECONDARY_HILITE
		else
			fillRgb = Theme.BTN_SECONDARY
			borderRgb = Theme.BTN_SECONDARY_BORDER
			textRgb = Theme.BTN_SECONDARY_TEXT
			hiliteRgb = Theme.BTN_SECONDARY_HILITE
		end
	end
	if btn.active == true and state ~= "disabled" then
		fillRgb = Theme.CHIP_ON
		borderRgb = btn.activeColor or Theme.ACCENT
		textRgb = btn.activeColor or Theme.BTN_PRIMARY_TEXT
	end
	if state == "disabled" then
		SetFill(btn.fill, fillRgb)
	elseif state == "pressed" then
		Theme.SetVerticalGradient(btn.fill, Theme.ShadeRgb(fillRgb, 0.85), fillRgb)
	else
		Theme.SetVerticalGradient(btn.fill, fillRgb, Theme.ShadeRgb(fillRgb, 0.72))
	end
	Theme.PaintBorder(btn.edges, borderRgb)
	SetColor(btn.label, textRgb)
	if btn.topHighlight ~= nil then
		if hiliteRgb ~= nil then
			SetFill(btn.topHighlight, hiliteRgb)
			SetShown(btn.topHighlight, true)
		else
			SetShown(btn.topHighlight, false)
		end
	end
end

function Theme.Button(parent, text, opts)
	opts = opts or {}
	local btn = CreateFrame("Button", nil, parent)
	local h = type(opts.height) == "number" and opts.height or 28
	local w = type(opts.width) == "number" and opts.width or 92
	btn:SetSize(w, h)
	if btn.EnableMouse then
		btn:EnableMouse(true)
	end
	btn.variant = opts.variant or "secondary"
	btn.enabled = opts.enabled ~= false
	btn.hovering = false
	btn.pressed = false
	btn.active = opts.active == true
	btn.activeColor = opts.activeColor
	btn.fill = Theme.Fill(btn, Theme.BTN_SECONDARY, 1)
	btn.topHighlight = btn:CreateTexture(nil, "ARTWORK")
	btn.topHighlight:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
	btn.topHighlight:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -1, -1)
	btn.topHighlight:SetHeight(1)
	btn.edges = Theme.Border(btn, Theme.BTN_SECONDARY_BORDER)
	btn.label = Theme.Label(btn, opts.style or "body", opts.fontSize or 12, Theme.BTN_SECONDARY_TEXT)
	btn.label:SetPoint("CENTER", btn, "CENTER", 0, 0)
	if btn.label.SetJustifyH then
		btn.label:SetJustifyH("CENTER")
	end
	SetText(btn.label, text or "")
	function btn:Repaint()
		PaintButtonVisual(self)
	end
	function btn:SetButtonText(newText)
		SetText(self.label, newText or "")
	end
	function btn:SetVariant(variant)
		self.variant = variant or "secondary"
		PaintButtonVisual(self)
	end
	function btn:SetActive(on, rgb)
		self.active = on == true
		self.activeColor = rgb
		PaintButtonVisual(self)
	end
	function btn:SetButtonEnabled(on)
		self.enabled = on ~= false
		if not self.enabled then
			self.hovering = false
			self.pressed = false
		end
		PaintButtonVisual(self)
	end
	local origSetEnabled = btn.SetEnabled
	function btn:SetEnabled(on)
		if type(origSetEnabled) == "function" then
			origSetEnabled(self, on)
		end
		self:SetButtonEnabled(on)
	end
	function btn:IsEnabled()
		return self.enabled ~= false
	end
	btn.themeStateEnter = function(self)
		if self.enabled == false then
			return
		end
		self.hovering = true
		PaintButtonVisual(self)
	end
	btn.themeStateLeave = function(self)
		self.hovering = false
		self.pressed = false
		PaintButtonVisual(self)
	end
	BindHoverDispatch(btn)
	btn:SetScript("OnMouseDown", function(self)
		if self.enabled == false then
			return
		end
		self.pressed = true
		PaintButtonVisual(self)
	end)
	btn:SetScript("OnMouseUp", function(self)
		self.pressed = false
		PaintButtonVisual(self)
	end)
	if type(opts.onClick) == "function" then
		btn:SetScript("OnClick", function(self, ...)
			if self.enabled == false then
				return
			end
			opts.onClick(self, ...)
		end)
	end
	if opts.tooltipTitle ~= nil or opts.tooltipLines ~= nil then
		Theme.Hover(btn, opts.tooltipTitle, opts.tooltipLines)
	end
	PaintButtonVisual(btn)
	S.surfaces[btn] = "button"
	return btn
end

function Theme.Chip(parent, text, w)
	local btn = Theme.Button(parent, text, {
		variant = "secondary",
		width = w or 64,
		height = 24,
		fontSize = 11,
	})
	return btn
end

function Theme.PaintChip(btn, on, rgb)
	if btn == nil then
		return
	end
	if type(btn.SetActive) == "function" then
		btn:SetActive(on == true, rgb)
		return
	end
	local fillRgb = on and Theme.CHIP_ON or Theme.CHIP
	local borderRgb = on and (rgb or Theme.ACCENT) or Theme.BORDER
	local labelRgb = on and (rgb or Theme.ACCENT) or Theme.MUTED
	Theme.SetVerticalGradient(btn.fill, fillRgb, Theme.ShadeRgb(fillRgb, 0.72))
	Theme.PaintBorder(btn.edges, borderRgb)
	SetColor(btn.label, labelRgb)
end

function Theme.ActionChip(parent, text, w)
	return Theme.Button(parent, text, {
		variant = "primary",
		width = w or 72,
		height = 24,
		fontSize = 11,
	})
end

function Theme.SegmentedControl(parent, options, opts)
	opts = opts or {}
	local height = type(opts.height) == "number" and opts.height or 26
	local pad = 2
	local gap = 2
	local seg = CreateFrame("Frame", nil, parent)
	seg:SetSize(10, height)
	seg.fill = Theme.Fill(seg, Theme.WELL, 1)
	seg.edges = Theme.Border(seg, Theme.BORDER_SUBTLE)
	seg.options = options or {}
	seg.buttons = {}
	seg.byId = {}
	seg.selected = opts.selected or (seg.options[1] and seg.options[1].id)
	seg.onChange = opts.onChange
	seg.fontSize = opts.fontSize or 11
	seg.pad = pad
	seg.gap = gap
	seg.height = height

	local function PaintOption(optBtn)
		local isSelected = seg.selected == optBtn.optionId
		local accent = optBtn.optionColor or Theme.ACCENT
		if isSelected then
			optBtn.state = "selected"
			Theme.SetVerticalGradient(optBtn.fill, Theme.TAB_ACTIVE, Theme.TAB_ACTIVE_BOT)
			Theme.PaintBorder(optBtn.edges, accent)
			SetColor(optBtn.label, optBtn.optionColor or Theme.BTN_PRIMARY_TEXT)
		elseif optBtn.hovering then
			optBtn.state = "hover"
			SetFill(optBtn.fill, Theme.TAB_HOVER)
			Theme.PaintBorder(optBtn.edges, Theme.BORDER)
			SetColor(optBtn.label, Theme.TEXT)
		else
			optBtn.state = "default"
			SetFill(optBtn.fill, { 0, 0, 0, 0 }, 0)
			Theme.PaintBorder(optBtn.edges, { 0, 0, 0, 0 })
			SetColor(optBtn.label, Theme.TEXT_SECONDARY)
		end
	end

	local i = 1
	while i <= #seg.options do
		local spec = seg.options[i]
		local b = CreateFrame("Button", nil, seg)
		b.optionId = spec.id
		b.optionColor = spec.color
		b.fixedWidth = spec.width
		b.hovering = false
		b.fill = Theme.Fill(b, { 0, 0, 0, 0 }, 0)
		b.edges = Theme.Border(b, { 0, 0, 0, 0 })
		b.label = Theme.Label(b, "body", seg.fontSize, Theme.TEXT_SECONDARY)
		b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
		if b.label.SetJustifyH then
			b.label:SetJustifyH("CENTER")
		end
		SetText(b.label, spec.label or spec.id or "")
		b.themeStateEnter = function(self)
			self.hovering = true
			PaintOption(self)
		end
		b.themeStateLeave = function(self)
			self.hovering = false
			PaintOption(self)
		end
		BindHoverDispatch(b)
		b:SetScript("OnClick", function()
			seg:SetSelected(spec.id)
		end)
		seg.buttons[i] = b
		seg.byId[spec.id] = b
		i = i + 1
	end

	function seg:Relayout()
		local x = self.pad
		local innerH = self.height - (self.pad * 2)
		local idx = 1
		local placed = 0
		while idx <= #self.buttons do
			local b = self.buttons[idx]
			if b:IsShown() ~= false then
				local bw = b.fixedWidth
				if type(bw) ~= "number" then
					bw = Theme.TextWidth(b.label) + 18
					if bw < 38 then
						bw = 38
					end
				end
				if placed > 0 then
					x = x + self.gap
				end
				b:ClearAllPoints()
				b:SetPoint("LEFT", self, "LEFT", x, 0)
				b:SetSize(bw, innerH)
				x = x + bw
				placed = placed + 1
			end
			idx = idx + 1
		end
		self:SetSize(math.max(x + self.pad, 20), self.height)
	end

	function seg:Repaint()
		SetFill(self.fill, Theme.WELL)
		Theme.PaintBorder(self.edges, Theme.BORDER_SUBTLE)
		local idx = 1
		while idx <= #self.buttons do
			PaintOption(self.buttons[idx])
			idx = idx + 1
		end
	end

	function seg:SetSelected(id, silent)
		self.selected = id
		self:Repaint()
		if silent ~= true and type(self.onChange) == "function" then
			self.onChange(id)
		end
	end

	function seg:GetSelected()
		return self.selected
	end

	function seg:SetOptionLabel(id, label)
		local b = self.byId[id]
		if b ~= nil then
			SetText(b.label, label or "")
			self:Relayout()
		end
	end

	function seg:SetOptionShown(id, on)
		local b = self.byId[id]
		if b ~= nil then
			SetShown(b, on == true)
			self:Relayout()
		end
	end

	seg:Relayout()
	seg:Repaint()
	S.surfaces[seg] = "segmented"
	return seg
end

function Theme.Dot(parent, size, rgb)
	local dim = type(size) == "number" and size or 6
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetSize(dim, dim)
	local color = rgb or Theme.POSITIVE
	SetFill(tex, color, color[4] or 1)
	Theme.Mask(tex, Theme.CIRCLE_MASK)
	return tex
end

local function MarkTexture(parent, path, size)
	local dim = type(size) == "number" and size or 12
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetSize(dim, dim)
	if tex.SetTexture then
		tex:SetTexture(path)
	else
		SetFill(tex, Theme.ACCENT, 1)
	end
	SetShown(tex, false)
	return tex
end

function Theme.Tick(parent, size)
	return MarkTexture(parent, Theme.TICK_TEXTURE, size)
end

function Theme.WarningMark(parent, size)
	return MarkTexture(parent, Theme.WARNING_TEXTURE, size)
end

function Theme.PaintTick(tex, on)
	SetShown(tex, on == true)
end

function Theme.PaintWarning(tex, on)
	SetShown(tex, on == true)
end

function Theme.CoinBadge(parent, size)
	local dim = type(size) == "number" and size or 24
	local badge = CreateFrame("Frame", nil, parent)
	badge:SetSize(dim, dim)
	badge.fill = Theme.Fill(badge, Theme.WELL, 1)
	badge.edges = Theme.Border(badge, Theme.BRASS)
	local coin = badge:CreateTexture(nil, "ARTWORK")
	local coinSize = math.max(14, dim - 2)
	coin:SetSize(coinSize, coinSize)
	coin:SetPoint("CENTER", badge, "CENTER", 0, 0)
	if coin.SetTexture then
		coin:SetTexture(Theme.LOGO_ICON)
	else
		SetFill(coin, Theme.ACCENT, 1)
	end
	badge.coin = coin
	function badge:Repaint()
		SetFill(self.fill, Theme.WELL)
		Theme.PaintBorder(self.edges, Theme.BRASS)
	end
	S.surfaces[badge] = "badge"
	return badge
end

function Theme.FitView(raw, heights)
	if type(raw) ~= "number" or type(heights) ~= "table" then
		return raw
	end
	local used = 0
	local i = 1
	while i <= #heights do
		local h = heights[i]
		if type(h) ~= "number" or h <= 0 then
			break
		end
		if used + h > raw then
			if used == 0 then
				return raw
			end
			return used
		end
		used = used + h
		i = i + 1
	end
	return raw
end

function Theme.StatusChip(parent, text, w)
	local pill = CreateFrame("Frame", nil, parent)
	pill:SetSize(type(w) == "number" and w or 24, 22)
	pill.fill = Theme.Fill(pill, Theme.PILL_MUTED_BG, 1)
	-- Read-only status pills have NO button bevel border.
	pill.dot = Theme.Dot(pill, CHIP_METRICS.DOT_SIZE, Theme.POSITIVE)
	pill.dot:SetPoint("LEFT", pill, "LEFT", CHIP_METRICS.DOT_INSET, 0)
	pill.warn = Theme.WarningMark(pill, CHIP_METRICS.WARN_SIZE)
	pill.warn:SetPoint("RIGHT", pill, "RIGHT", -CHIP_METRICS.WARN_INSET, 0)
	pill.label = Theme.Label(pill, "body", 11, Theme.PILL_MUTED_TEXT)
	pill.label:SetPoint("LEFT", pill.dot, "RIGHT", CHIP_METRICS.DOT_GAP, 0)
	if pill.label.SetJustifyH then
		pill.label:SetJustifyH("LEFT")
	end
	SetText(pill.label, text)
	pill.fitLead = CHIP_METRICS.DOT_INSET + CHIP_METRICS.DOT_SIZE + CHIP_METRICS.DOT_GAP - CHIP_METRICS.DEFAULT_PAD
	pill.fitTail = 0
	pill.statusKind = "muted"
	pill.isReadOnlyPill = true
	if type(w) ~= "number" then
		pill.autoFit = true
		Theme.FitChip(pill)
	end
	function pill:Repaint()
		Theme.PaintStatusChip(self, self.statusKind, self.label:GetText())
	end
	S.surfaces[pill] = "pill"
	return pill
end

Theme.StatusPill = Theme.StatusChip

function Theme.PaintStatusChip(chip, kind, text)
	if chip == nil then
		return
	end
	chip.statusKind = kind or "muted"
	SetText(chip.label, text)
	local dotRgb = Theme.MUTED
	local bgRgb = Theme.PILL_MUTED_BG
	local txtRgb = Theme.PILL_MUTED_TEXT
	if kind == "live" then
		dotRgb = Theme.POSITIVE
		bgRgb = Theme.PILL_LIVE_BG
		txtRgb = Theme.PILL_LIVE_TEXT
	elseif kind == "cached" then
		dotRgb = Theme.WARNING
		bgRgb = Theme.PILL_CACHED_BG
		txtRgb = Theme.PILL_CACHED_TEXT
	elseif kind == "stale" then
		dotRgb = Theme.NEGATIVE
		bgRgb = Theme.PILL_STALE_BG
		txtRgb = Theme.PILL_STALE_TEXT
	end
	SetFill(chip.dot, dotRgb, 1)
	SetFill(chip.fill, bgRgb, 1)
	Theme.PaintWarning(chip.warn, kind == "stale")
	SetColor(chip.label, txtRgb)
	if chip.autoFit == true then
		chip.fitTail = kind == "stale" and CHIP_METRICS.WARN_SIZE or 0
		Theme.FitChip(chip)
	end
end

Theme.PaintStatusPill = Theme.PaintStatusChip

function Theme.Tag(parent, text, opts)
	opts = opts or {}
	local tag = CreateFrame("Frame", nil, parent)
	local h = type(opts.height) == "number" and opts.height or 20
	tag:SetSize(type(opts.width) == "number" and opts.width or 48, h)
	tag.fill = Theme.Fill(tag, opts.bg or Theme.TAG_BG, 1)
	tag.label = Theme.Label(tag, "body", opts.fontSize or 11, opts.fg or Theme.TAG_TEXT)
	tag.label:SetPoint("CENTER", tag, "CENTER", 0, 0)
	if tag.label.SetJustifyH then
		tag.label:SetJustifyH("CENTER")
	end
	tag.isReadOnlyPill = true
	tag.autoFit = opts.width == nil
	SetText(tag.label, text or "")
	if tag.autoFit then
		Theme.FitChip(tag, 7, opts.minWidth or 34)
	end
	function tag:Repaint()
		SetFill(self.fill, self.customBg or Theme.TAG_BG)
		SetColor(self.label, self.customFg or Theme.TAG_TEXT)
	end
	S.surfaces[tag] = "tag"
	return tag
end

function Theme.PaintTag(tag, text, fg, bg)
	if tag == nil then
		return
	end
	tag.customFg = fg
	tag.customBg = bg
	SetText(tag.label, text or "")
	SetColor(tag.label, fg or Theme.TAG_TEXT)
	SetFill(tag.fill, bg or Theme.TAG_BG)
	if tag.autoFit then
		Theme.FitChip(tag, 7, 34)
	end
end

function Theme.VerdictBadge(parent, opts)
	opts = opts or {}
	local badge = CreateFrame("Frame", nil, parent)
	badge:SetSize(opts.width or 76, opts.height or 20)
	badge.fill = Theme.Fill(badge, Theme.VERDICT_KEEP_BG, 1)
	badge.edges = Theme.Border(badge, Theme.VERDICT_KEEP_BORDER)
	badge.label = Theme.Label(badge, "body", opts.fontSize or 11, Theme.VERDICT_KEEP_FG)
	badge.label:SetPoint("CENTER", badge, "CENTER", 0, 0)
	if badge.label.SetJustifyH then
		badge.label:SetJustifyH("CENTER")
	end
	badge.isReadOnlyPill = true
	badge.verdict = "keep"
	badge.autoFit = opts.autoFit ~= false
	function badge:Repaint()
		Theme.PaintVerdictBadge(self, self.verdict, self.customLabel)
	end
	S.surfaces[badge] = "verdict"
	return badge
end

function Theme.PaintVerdictBadge(badge, verdict, labelText)
	if badge == nil then
		return
	end
	badge.verdict = verdict or "keep"
	badge.customLabel = labelText
	local fg, bg, border, text = Theme.VERDICT_KEEP_FG, Theme.VERDICT_KEEP_BG, Theme.VERDICT_KEEP_BORDER, "Keep"
	if verdict == "disenchant" then
		fg, bg, border, text = Theme.VERDICT_DE_FG, Theme.VERDICT_DE_BG, Theme.VERDICT_DE_BORDER, "Disenchant"
	elseif verdict == "ah" then
		fg, bg, border, text = Theme.VERDICT_AH_FG, Theme.VERDICT_AH_BG, Theme.VERDICT_AH_BORDER, "Sell on AH"
	elseif verdict == "vendor" then
		fg, bg, border, text = Theme.VERDICT_VENDOR_FG, Theme.VERDICT_VENDOR_BG, Theme.VERDICT_VENDOR_BORDER, "Vendor"
	end
	SetText(badge.label, labelText or text)
	SetColor(badge.label, fg)
	SetFill(badge.fill, bg)
	Theme.PaintBorder(badge.edges, border)
	if badge.autoFit then
		Theme.FitChip(badge, 8, 56)
	end
end

function Theme.ConfidenceBadge(parent, opts)
	opts = opts or {}
	local compact = opts.compact == true
	local badge = CreateFrame("Frame", nil, parent)
	badge:SetSize(compact and 22 or (opts.width or 78), opts.height or 18)
	badge.compact = compact
	badge.fill = Theme.Fill(badge, Theme.CONF_UNKNOWN_BG, 1)
	badge.edges = Theme.Border(badge, Theme.CONF_UNKNOWN_BORDER)
	badge.tick = Theme.Tick(badge, 12)
	badge.label = Theme.Label(badge, "body", 11, Theme.CONF_UNKNOWN_FG)
	if compact then
		badge.tick:SetPoint("CENTER", badge, "CENTER", 0, 0)
		badge.label:SetPoint("CENTER", badge, "CENTER", 0, 0)
		if badge.label.SetJustifyH then
			badge.label:SetJustifyH("CENTER")
		end
	else
		badge.tick:SetPoint("LEFT", badge, "LEFT", 5, 0)
		badge.label:SetPoint("LEFT", badge.tick, "RIGHT", 3, 0)
	end
	badge.isReadOnlyPill = true
	badge.confidence = "unknown"
	function badge:Repaint()
		Theme.PaintConfidenceBadge(self, self.confidence)
	end
	S.surfaces[badge] = "confidence"
	return badge
end

function Theme.PaintConfidenceBadge(badge, confidence)
	if badge == nil then
		return
	end
	badge.confidence = confidence or "unknown"
	local isHigh = confidence == "high"
	local isLikely = confidence == "medium" or confidence == "low"
	local fg, bg, border = Theme.CONF_UNKNOWN_FG, Theme.CONF_UNKNOWN_BG, Theme.CONF_UNKNOWN_BORDER
	local text = badge.compact and "?" or "? Unknown"
	if isHigh then
		fg, bg, border = Theme.CONF_HIGH_FG, Theme.CONF_HIGH_BG, Theme.CONF_HIGH_BORDER
		text = badge.compact and "" or "Verified"
	elseif isLikely then
		fg, bg, border = Theme.CONF_MED_FG, Theme.CONF_MED_BG, Theme.CONF_MED_BORDER
		text = badge.compact and "~" or "~ Likely"
	end
	SetFill(badge.fill, bg)
	Theme.PaintBorder(badge.edges, border)
	Theme.PaintTick(badge.tick, isHigh)
	SetText(badge.label, text)
	SetColor(badge.label, fg)
	if not badge.compact then
		badge.label:ClearAllPoints()
		if isHigh then
			badge.label:SetPoint("LEFT", badge.tick, "RIGHT", 3, 0)
		else
			badge.label:SetPoint("CENTER", badge, "CENTER", 0, 0)
		end
	end
end

function Theme.ProgressBar(parent, w, h, opts)
	opts = opts or {}
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetSize(w or 200, h or 8)
	bar.trackW = w or 200
	bar.trackH = h or 8
	bar.track = Theme.Fill(bar, Theme.WELL, 1)
	bar.edges = Theme.Border(bar, Theme.BORDER_SUBTLE)
	bar.primaryColor = opts.primaryColor or Theme.XP_FILL
	bar.secondaryColor = opts.secondaryColor or Theme.RESTED_FILL
	bar.secondaryFill = bar:CreateTexture(nil, "ARTWORK")
	bar.secondaryFill:SetPoint("LEFT", bar, "LEFT", 1, 0)
	bar.secondaryFill:SetSize(1, math.max(1, bar.trackH - 2))
	SetFill(bar.secondaryFill, bar.secondaryColor, 0.75)
	SetShown(bar.secondaryFill, false)
	bar.primaryFill = bar:CreateTexture(nil, "OVERLAY")
	bar.primaryFill:SetPoint("LEFT", bar, "LEFT", 1, 0)
	bar.primaryFill:SetSize(1, math.max(1, bar.trackH - 2))
	SetFill(bar.primaryFill, bar.primaryColor, 1)
	SetShown(bar.primaryFill, false)

	function bar:SetValues(value, maxValue, secondaryExtra)
		local innerW = math.max(1, (self:GetWidth() or self.trackW) - 2)
		local innerH = math.max(1, (self:GetHeight() or self.trackH) - 2)
		local ratio = 0
		if type(value) == "number" and type(maxValue) == "number" and maxValue > 0 then
			ratio = math.max(0, math.min(1, value / maxValue))
		end
		if ratio > 0 then
			self.primaryFill:SetSize(math.max(2, math.floor(innerW * ratio + 0.5)), innerH)
			SetShown(self.primaryFill, true)
		else
			SetShown(self.primaryFill, false)
		end
		if type(secondaryExtra) == "number" and secondaryExtra > 0 and type(maxValue) == "number" and maxValue > 0 then
			local secRatio = math.max(ratio, math.min(1, ((value or 0) + secondaryExtra) / maxValue))
			if secRatio > ratio then
				self.secondaryFill:SetSize(math.max(2, math.floor(innerW * secRatio + 0.5)), innerH)
				SetShown(self.secondaryFill, true)
			else
				SetShown(self.secondaryFill, false)
			end
		else
			SetShown(self.secondaryFill, false)
		end
	end

	function bar:SetColors(primaryRgb, secondaryRgb)
		if type(primaryRgb) == "table" then
			self.primaryColor = primaryRgb
			SetFill(self.primaryFill, primaryRgb, 1)
		end
		if type(secondaryRgb) == "table" then
			self.secondaryColor = secondaryRgb
			SetFill(self.secondaryFill, secondaryRgb, 0.75)
		end
	end

	function bar:Repaint()
		SetFill(self.track, Theme.WELL)
		Theme.PaintBorder(self.edges, Theme.BORDER_SUBTLE)
		SetFill(self.primaryFill, self.primaryColor, 1)
		SetFill(self.secondaryFill, self.secondaryColor, 0.75)
	end

	S.surfaces[bar] = "progressbar"
	return bar
end

function Theme.ActionRow(parent, w, h, opts)
	opts = opts or {}
	local row = CreateFrame("Button", nil, parent)
	row:SetSize(w or 300, h or 44)
	if row.EnableMouse then
		row:EnableMouse(true)
	end
	row.hovering = false
	row.selected = false
	row.alt = opts.alt == true
	row.fill = Theme.Fill(row, row.alt and Theme.ROW_ALT or Theme.ROW_BG)
	row.edges = Theme.Border(row, Theme.BORDER_SUBTLE)
	row.cue = row:CreateTexture(nil, "OVERLAY")
	row.cue:SetSize(5, 5)
	row.cue:SetPoint("LEFT", row, "LEFT", 5, 0)
	SetFill(row.cue, Theme.ACCENT, 1)
	SetShown(row.cue, false)

	local function PaintRow()
		local active = row.selected or row.hovering
		if row.selected then
			SetFill(row.fill, Theme.ROW_SELECTED)
			Theme.PaintBorder(row.edges, Theme.ROW_BORDER_HOVER)
		elseif row.hovering then
			SetFill(row.fill, Theme.ROW_HOVER)
			Theme.PaintBorder(row.edges, Theme.ROW_BORDER_HOVER)
		else
			SetFill(row.fill, row.alt and Theme.ROW_ALT or Theme.ROW_BG)
			Theme.PaintBorder(row.edges, Theme.BORDER_SUBTLE)
		end
		local spec = Theme.GetTheme()
		if type(spec) == "table" and type(spec.PaintRowCue) == "function" then
			spec.PaintRowCue(row.cue, active)
		else
			SetFill(row.cue, Theme.ACCENT, 1)
			SetShown(row.cue, active)
		end
	end

	function row:SetSelected(on)
		self.selected = on == true
		PaintRow()
	end
	function row:Repaint()
		PaintRow()
	end
	row.themeStateEnter = function(self)
		self.hovering = true
		PaintRow()
	end
	row.themeStateLeave = function(self)
		self.hovering = false
		PaintRow()
	end
	BindHoverDispatch(row)
	PaintRow()
	S.surfaces[row] = "actionrow"
	return row
end

function Theme.EmptyRing(parent, size)
	local dim = type(size) == "number" and size or 48
	local ring = CreateFrame("Frame", nil, parent)
	ring:SetSize(dim, dim)
	local disc = ring:CreateTexture(nil, "BACKGROUND")
	disc:SetAllPoints(ring)
	if disc.SetTexture then
		disc:SetTexture(Theme.MINIMAP_MASK)
	end
	if disc.SetVertexColor then
		disc:SetVertexColor(Theme.BRASS[1], Theme.BRASS[2], Theme.BRASS[3], 1)
	else
		SetFill(disc, Theme.BRASS, 1)
	end
	Theme.Mask(disc, Theme.CIRCLE_MASK)
	local coin = ring:CreateTexture(nil, "ARTWORK")
	local coinSize = math.max(18, math.floor(dim * 0.68))
	coin:SetSize(coinSize, coinSize)
	coin:SetPoint("CENTER", ring, "CENTER", 0, 0)
	if coin.SetTexture then
		coin:SetTexture(Theme.LOGO_ICON)
	else
		SetFill(coin, Theme.ACCENT, 1)
	end
	Theme.Mask(coin, Theme.CIRCLE_MASK)
	ring.disc = disc
	ring.coin = coin
	return ring
end

function Theme.DressMinimapButton(btn)
	if btn == nil then
		return btn
	end
	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(22, 22)
	icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
	if icon.SetTexture then
		icon:SetTexture(Theme.LOGO_ICON)
	else
		SetFill(icon, Theme.ACCENT, 1)
	end
	Theme.Mask(icon, Theme.MINIMAP_MASK)
	local overlay = btn:CreateTexture(nil, "OVERLAY")
	overlay:SetSize(54, 54)
	overlay:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
	if overlay.SetTexture then
		overlay:SetTexture(Theme.MINIMAP_BORDER)
	end
	if btn.SetHighlightTexture then
		btn:SetHighlightTexture(Theme.MINIMAP_HIGHLIGHT)
	end
	btn.themeIcon = icon
	btn.themeOverlay = overlay
	btn.coin = icon
	return btn
end

function Theme.TextWidth(fs)
	if fs == nil then
		return 0
	end
	local width
	if fs.GetUnboundedStringWidth then
		width = SafeCall(fs.GetUnboundedStringWidth, fs)
	end
	if type(width) ~= "number" and fs.GetStringWidth then
		width = SafeCall(fs.GetStringWidth, fs)
	end
	if type(width) ~= "number" then
		return 0
	end
	return math.ceil(width)
end

function Theme.FitChip(chip, pad, minWidth)
	if chip == nil or chip.label == nil then
		return 0
	end
	local width = (chip.fitLead or 0) + Theme.TextWidth(chip.label) + (chip.fitTail or 0) + 2 * (pad or CHIP_METRICS.DEFAULT_PAD)
	if type(minWidth) == "number" and width < minWidth then
		width = minWidth
	end
	chip:SetWidth(width)
	return width
end

local function MemberSize(member)
	local isText = member.GetObjectType ~= nil and member:GetObjectType() == "FontString"
	if isText then
		local height = member.GetStringHeight and SafeCall(member.GetStringHeight, member)
		if type(height) ~= "number" then
			height = member.themeSize or Theme.FONT_MIN
		end
		local width = member.GetWidth and member:GetWidth() or 0
		if type(width) ~= "number" or width <= 0 then
			width = Theme.TextWidth(member)
		end
		return width, math.ceil(height)
	end
	return member:GetWidth() or 0, member:GetHeight() or 0
end

local function MemberShown(member)
	return member.IsShown == nil or member:IsShown() == true
end

function Theme.Row(parent, gap)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(1, 1)
	row.members = {}
	row.gap = gap or 8
	function row:Add(member)
		self.members[#self.members + 1] = member
		return member
	end
	function row:Layout()
		local x = 0
		local tallest = 0
		local placed = 0
		local i = 1
		while i <= #self.members do
			local member = self.members[i]
			if MemberShown(member) then
				local width, height = MemberSize(member)
				if placed > 0 then
					x = x + self.gap
				end
				member:ClearAllPoints()
				member:SetPoint("LEFT", self, "LEFT", x, 0)
				x = x + width
				placed = placed + 1
				if height > tallest then
					tallest = height
				end
			end
			i = i + 1
		end
		self:SetSize(math.max(x, 1), math.max(tallest, 1))
		return x, tallest
	end
	return row
end

function Theme.Stack(parent, gap)
	local stack = CreateFrame("Frame", nil, parent)
	stack:SetSize(1, 1)
	stack.members = {}
	stack.gap = gap or 6
	function stack:Add(member)
		self.members[#self.members + 1] = member
		return member
	end
	function stack:Layout()
		local y = 0
		local widest = 0
		local placed = 0
		local i = 1
		while i <= #self.members do
			local member = self.members[i]
			if MemberShown(member) then
				local width, height = MemberSize(member)
				if placed > 0 then
					y = y + self.gap
				end
				member:ClearAllPoints()
				member:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -y)
				y = y + height
				placed = placed + 1
				if width > widest then
					widest = width
				end
			end
			i = i + 1
		end
		self:SetSize(math.max(widest, 1), math.max(y, 1))
		return widest, y
	end
	return stack
end

function Theme.Text(parent, style, size, rgb, width, overflow)
	local fs = Theme.Label(parent, style, size, rgb)
	if fs.SetJustifyH then
		fs:SetJustifyH("LEFT")
	end
	if type(width) == "number" and width > 0 then
		fs:SetWidth(width)
	end
	if overflow == "wrap" then
		if fs.SetWordWrap then
			fs:SetWordWrap(true)
		end
	else
		if fs.SetWordWrap then
			fs:SetWordWrap(false)
		end
		fs.huckTruncates = true
	end
	return fs
end

-- One look for every typed field: a recessed well with explicit font, warm focus
-- border, optional placeholder hint, and Escape focus clearing.
function Theme.TextInput(box, optsOrSize)
	if box == nil then
		return box
	end
	local opts = type(optsOrSize) == "table" and optsOrSize or {}
	local size = type(optsOrSize) == "number" and optsOrSize or (opts.size or 12)
	box.themeFill = Theme.Fill(box, Theme.INPUT_BG, 1)
	box.themeBorder = Theme.Border(box, Theme.INPUT_BORDER)
	Theme.ApplyFont(box, "body", size)
	SetColor(box, Theme.TEXT)
	if box.SetTextInsets then
		box:SetTextInsets(8, 8, 0, 0)
	end
	if box.SetAutoFocus then
		box:SetAutoFocus(false)
	end
	if type(opts.placeholder) == "string" and opts.placeholder ~= "" then
		local ph = Theme.Label(box, "body", size, Theme.MUTED)
		ph:SetPoint("LEFT", box, "LEFT", 8, 0)
		SetText(ph, opts.placeholder)
		box.placeholder = ph
	end
	local function SyncPlaceholder(self)
		if self.placeholder == nil then
			return
		end
		local txt = self.GetText and (self:GetText() or "") or ""
		SetShown(self.placeholder, txt == "")
	end
	local prevFocusGain = box.GetScript and box:GetScript("OnEditFocusGained")
	local prevFocusLost = box.GetScript and box:GetScript("OnEditFocusLost")
	box:SetScript("OnEditFocusGained", function(self, ...)
		self.focused = true
		Theme.PaintBorder(self.themeBorder, Theme.INPUT_FOCUS)
		if type(prevFocusGain) == "function" then
			prevFocusGain(self, ...)
		end
	end)
	box:SetScript("OnEditFocusLost", function(self, ...)
		self.focused = false
		Theme.PaintBorder(self.themeBorder, Theme.INPUT_BORDER)
		if type(prevFocusLost) == "function" then
			prevFocusLost(self, ...)
		end
	end)
	box:SetScript("OnEscapePressed", function(self)
		if self.ClearFocus then
			self:ClearFocus()
		end
		if type(opts.onEscape) == "function" then
			opts.onEscape(self)
		end
	end)
	if type(opts.onEnter) == "function" then
		box:SetScript("OnEnterPressed", function(self)
			opts.onEnter(self)
			if opts.clearFocusOnEnter ~= false and self.ClearFocus then
				self:ClearFocus()
			end
		end)
	end
	if box.placeholder ~= nil then
		box:HookScript("OnTextChanged", SyncPlaceholder)
		SyncPlaceholder(box)
	end
	box.themeInput = true
	S.surfaces[box] = "input"
	return box
end

function Theme.ThinSlider(parent, height, step)
	local slider = CreateFrame("Slider", nil, parent)
	slider:SetOrientation("VERTICAL")
	slider:SetSize(Theme.SLIDER_W, height)
	if slider.EnableMouse then
		slider:EnableMouse(true)
	end
	if type(step) == "number" and slider.SetValueStep then
		slider:SetValueStep(step)
	end
	if slider.SetObeyStepOnDrag then
		slider:SetObeyStepOnDrag(true)
	end
	slider:SetMinMaxValues(0, 0)
	slider:SetValue(0)
	slider.themeTrack = Theme.Fill(slider, Theme.SCROLL_TRACK, 1)
	slider.themeEdges = Theme.Border(slider, Theme.BORDER_SUBTLE)
	local thumb = slider:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(Theme.SLIDER_W, Theme.SLIDER_THUMB_H)
	SetFill(thumb, Theme.SCROLL_THUMB, 1)
	if slider.SetThumbTexture then
		slider:SetThumbTexture(thumb)
	end
	slider.themeThumb = thumb
	slider.hovering = false
	slider.themeStateEnter = function(self)
		self.hovering = true
		SetFill(self.themeThumb, Theme.SCROLL_THUMB_HOVER, 1)
	end
	slider.themeStateLeave = function(self)
		self.hovering = false
		SetFill(self.themeThumb, Theme.SCROLL_THUMB, 1)
	end
	BindHoverDispatch(slider)
	S.surfaces[slider] = "slider"
	return slider
end

function Theme.Columns(widths, gutter)
	local g = type(gutter) == "number" and math.max(gutter, Theme.GUTTER) or Theme.GUTTER
	local cols = { gutter = g, widths = widths, xs = {} }
	local x = 0
	local i = 1
	while i <= #widths do
		cols.xs[i] = x
		x = x + widths[i] + g
		i = i + 1
	end
	cols.total = x - g
	return cols
end

function Theme.ColX(cols, index)
	if type(cols) ~= "table" or type(cols.xs) ~= "table" then
		return 0
	end
	return cols.xs[index] or 0
end

function Theme.ColW(cols, index)
	if type(cols) ~= "table" or type(cols.widths) ~= "table" then
		return 0
	end
	return cols.widths[index] or 0
end

local function CoinTex(parent, size, path)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetSize(size, size)
	if tex.SetTexture then
		tex:SetTexture(path)
	else
		SetFill(tex, Theme.ACCENT, 1)
	end
	return tex
end

local function Floor(value)
	if type(value) ~= "number" then
		return nil
	end
	if value >= 0 then
		return math.floor(value)
	end
	return -math.floor(-value)
end

function Theme.Comma(n)
	local num = Floor(n)
	if num == nil then
		return ""
	end
	local sign = ""
	if num < 0 then
		sign = "-"
		num = -num
	end
	local s = tostring(num)
	local k
	repeat
		s, k = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return sign .. s
end

function Theme.TextureMarkup(path, size)
	if type(path) ~= "string" or path == "" then
		return ""
	end
	local dim = (type(size) == "number" and size >= 1) and size or 12
	return "|T" .. path .. ":" .. tostring(dim) .. ":" .. tostring(dim) .. "|t"
end

function Theme.SplitCopper(copper)
	local n = Floor(copper)
	if n == nil then
		return nil
	end
	local neg = n < 0
	if neg then
		n = -n
	end
	return math.floor(n / 10000), math.floor((n % 10000) / 100), n % 100, neg
end

function Theme.MoneyMarkup(copper, opts)
	opts = opts or {}
	if type(copper) ~= "number" then
		return opts.missing or "incomplete"
	end
	local g, s, c, neg = Theme.SplitCopper(copper)
	local sign = ""
	if opts.signed then
		if copper > 0 then
			sign = "+"
		elseif neg then
			sign = "-"
		end
	elseif neg then
		sign = "-"
	end
	local iconSize = opts.size or 12
	local goldIcon = Theme.TextureMarkup(Theme.GOLD_ICON, iconSize)
	local silverIcon = Theme.TextureMarkup(Theme.SILVER_ICON, iconSize)
	local text = sign .. Theme.Comma(g) .. " " .. goldIcon .. " " .. string.format("%02d", s) .. " " .. silverIcon
	if opts.withCopper == true then
		text = text .. " " .. string.format("%02d", c) .. " " .. Theme.TextureMarkup(Theme.COPPER_ICON, iconSize)
	end
	return text
end

function Theme.Money(parent, opts)
	opts = opts or {}
	local size = opts.size or 10
	local row = { parent = parent, size = size, withCopper = opts.withCopper == true }
	local fontSize = opts.fontSize or 12
	row.prefix = Theme.Label(parent, "number", fontSize, Theme.POSITIVE)
	row.gold = Theme.Label(parent, "number", fontSize, Theme.TEXT)
	row.goldCoin = CoinTex(parent, size, Theme.GOLD_ICON)
	row.silver = Theme.Label(parent, "number", fontSize, Theme.TEXT)
	row.silverCoin = CoinTex(parent, size, Theme.SILVER_ICON)
	row.copperFs = Theme.Label(parent, "number", fontSize, Theme.TEXT)
	row.copperCoin = CoinTex(parent, size, Theme.COPPER_ICON)
	return row
end

local function MoneyParts(row)
	return {
		row.prefix,
		row.gold,
		row.goldCoin,
		row.silver,
		row.silverCoin,
		row.copperFs,
		row.copperCoin,
	}
end

local function RegionShown(region)
	if region == nil then
		return false
	end
	if region.IsShown then
		return region:IsShown() == true
	end
	return false
end

local function GapBeforePart(row, part)
	if part == row.gold then
		return MONEY_GAP_PREFIX
	end
	if part == row.goldCoin or part == row.silverCoin or part == row.copperCoin then
		return MONEY_GAP_COIN
	end
	if part == row.silver or part == row.copperFs then
		return MONEY_GAP_GROUP
	end
	return 0
end

local function VisibleMoneyParts(row)
	local parts = MoneyParts(row)
	local visible = {}
	local i = 1
	while i <= #parts do
		local part = parts[i]
		if part == row.prefix or RegionShown(part) then
			visible[#visible + 1] = part
		end
		i = i + 1
	end
	if #visible == 0 and row.gold ~= nil then
		visible[1] = row.gold
	end
	return visible
end

local function RelayoutMoney(row)
	if row == nil or row.prefix == nil then
		return
	end
	local parts = MoneyParts(row)
	local i = 1
	while i <= #parts do
		if parts[i] ~= nil and parts[i].ClearAllPoints then
			parts[i]:ClearAllPoints()
		end
		i = i + 1
	end
	local visible = VisibleMoneyParts(row)
	row.tail = visible[#visible]
	if #visible == 0 then
		return
	end
	if row.align == "right" then
		local anchor = row.rightAnchor
		if type(anchor) ~= "table" then
			return
		end
		local last = visible[#visible]
		last:SetPoint("RIGHT", anchor[1], anchor[2], anchor[3], anchor[4])
		local n = #visible - 1
		while n >= 1 do
			visible[n]:SetPoint("RIGHT", last, "LEFT", -GapBeforePart(row, last), 0)
			last = visible[n]
			n = n - 1
		end
		return
	end
	local anchor = row.leftAnchor
	if type(anchor) ~= "table" then
		return
	end
	visible[1]:SetPoint("LEFT", anchor[1], anchor[2], anchor[3], anchor[4])
	local prev = visible[1]
	i = 2
	while i <= #visible do
		visible[i]:SetPoint("LEFT", prev, "RIGHT", GapBeforePart(row, visible[i]), 0)
		prev = visible[i]
		i = i + 1
	end
end

local function DenomNumber(value, following)
	if following then
		return string.format("%02d", value)
	end
	return tostring(value)
end

function Theme.PlaceMoney(row, anchor, relative, x, y)
	if row == nil or row.prefix == nil then
		return
	end
	row.align = "left"
	row.leftAnchor = { anchor, relative or "LEFT", x, y }
	row.rightAnchor = nil
	RelayoutMoney(row)
end

function Theme.PlaceMoneyRight(row, anchor, relative, x, y)
	if row == nil or row.prefix == nil then
		return
	end
	row.align = "right"
	row.rightAnchor = { anchor, relative or "RIGHT", x, y }
	row.leftAnchor = nil
	RelayoutMoney(row)
end

function Theme.PaintMoney(row, copper, opts)
	opts = opts or {}
	if row == nil then
		return
	end
	local goldFs, silverFs, copperFs = row.gold, row.silver, row.copperFs
	local goldCoin, silverCoin, copperCoin = row.goldCoin, row.silverCoin, row.copperCoin
	local prefix = row.prefix
	local rgb = opts.rgb or Theme.TEXT
	local function HideDenom(fs, coin)
		SetText(fs, "")
		SetShown(fs, false)
		SetShown(coin, false)
	end
	if copper == nil then
		SetText(prefix, "")
		SetText(goldFs, opts.missing or "incomplete")
		SetShown(goldFs, true)
		SetShown(prefix, true)
		HideDenom(silverFs, silverCoin)
		HideDenom(copperFs, copperCoin)
		SetShown(goldCoin, false)
		SetColor(goldFs, opts.missingRgb or Theme.MUTED)
		row.plain = opts.missing or "incomplete"
		row.copper = nil
		RelayoutMoney(row)
		return
	end
	if copper == 0 then
		SetText(prefix, "")
		SetText(goldFs, "0")
		SetShown(goldFs, true)
		SetShown(prefix, true)
		HideDenom(silverFs, silverCoin)
		HideDenom(copperFs, copperCoin)
		SetShown(goldCoin, false)
		SetColor(goldFs, rgb)
		row.plain = "0"
		row.copper = 0
		RelayoutMoney(row)
		return
	end
	local g, s, c, neg = Theme.SplitCopper(copper)
	local sign = ""
	if opts.signed then
		if copper > 0 then
			sign = "+"
		elseif neg then
			sign = "-"
		end
	elseif neg then
		sign = "-"
	end
	local prefixRgb = opts.prefixRgb
	if prefixRgb == nil then
		if opts.signed and copper > 0 then
			prefixRgb = Theme.POSITIVE
		elseif (opts.signed and copper < 0) or neg then
			prefixRgb = Theme.NEGATIVE
		else
			prefixRgb = rgb
		end
	end
	local compact = copperFs ~= nil and opts.hideCopper ~= true and row.withCopper ~= false
	if g == 0 and copperFs ~= nil then
		compact = true
	end
	local showGold = g > 0
	local showSilver = s > 0
	local showCopper = compact and c > 0
	if compact ~= true then
		showGold = true
		showSilver = true
		showCopper = false
	end
	SetText(prefix, sign)
	SetShown(prefix, true)
	SetColor(prefix, prefixRgb)
	local following = false
	local plain = sign
	if showGold then
		local goldText = Theme.Comma(g)
		SetText(goldFs, goldText)
		SetColor(goldFs, rgb)
		SetShown(goldFs, true)
		SetShown(goldCoin, true)
		plain = plain .. goldText .. "g"
		following = true
	else
		HideDenom(goldFs, goldCoin)
	end
	if showSilver then
		local silverText = DenomNumber(s, following)
		SetText(silverFs, silverText)
		SetColor(silverFs, rgb)
		SetShown(silverFs, true)
		SetShown(silverCoin, true)
		if following then
			plain = plain .. " "
		end
		plain = plain .. silverText .. "s"
		following = true
	else
		HideDenom(silverFs, silverCoin)
	end
	if showCopper then
		local copperText = DenomNumber(c, following)
		SetText(copperFs, copperText)
		SetColor(copperFs, rgb)
		SetShown(copperFs, true)
		SetShown(copperCoin, true)
		if following then
			plain = plain .. " "
		end
		plain = plain .. copperText .. "c"
	else
		HideDenom(copperFs, copperCoin)
	end
	row.plain = plain
	row.copper = copper
	RelayoutMoney(row)
end

local function OutlineEdge(parent, point, rel, w, h)
	local tex = parent:CreateTexture(nil, "OVERLAY")
	tex:SetPoint(point, parent, rel, 0, 0)
	tex:SetSize(w, h)
	SetFill(tex, { 1, 1, 1, 1 }, 1)
	return tex
end

function Theme.ItemIcon(parent, size)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size + 2, size + 2)
	local icon = holder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER", holder, "CENTER", 0, 0)
	icon:SetSize(size, size)
	if icon.SetTexture then
		icon:SetTexture(Theme.QUESTION_ICON)
	end
	local edges = {
		top = OutlineEdge(holder, "TOPLEFT", "TOPLEFT", size + 2, 1),
		bottom = OutlineEdge(holder, "BOTTOMLEFT", "BOTTOMLEFT", size + 2, 1),
		left = OutlineEdge(holder, "TOPLEFT", "TOPLEFT", 1, size + 2),
		right = OutlineEdge(holder, "TOPRIGHT", "TOPRIGHT", 1, size + 2),
	}
	return { frame = holder, icon = icon, edges = edges, size = size }
end

function Theme.LookupItemIcon(itemId)
	if type(itemId) ~= "number" then
		return nil
	end
	if C_Item ~= nil and type(C_Item.GetItemIconByID) == "function" then
		local icon = HuckIdentity.StoreValue(SafeCall(C_Item.GetItemIconByID, itemId))
		if (type(icon) == "number" or (type(icon) == "string" and icon ~= "")) and icon ~= 0 then
			return icon
		end
	end
	if type(GetItemIcon) == "function" then
		local icon = HuckIdentity.StoreValue(SafeCall(GetItemIcon, itemId))
		if (type(icon) == "number" or (type(icon) == "string" and icon ~= "")) and icon ~= 0 then
			return icon
		end
	end
	return nil
end

function Theme.PaintItemIcon(widget, itemId, quality)
	if type(widget) ~= "table" or widget.icon == nil then
		return
	end
	widget.itemId = itemId
	Theme.PaintBorder(widget.edges, Theme.QualityColor(quality))
	local path = Theme.LookupItemIcon(itemId)
	if path == nil then
		path = Theme.QUESTION_ICON
		if type(itemId) == "number" then
			local list = S.pendingIcons[itemId]
			if list == nil then
				list = {}
				S.pendingIcons[itemId] = list
			end
			list[#list + 1] = widget
		end
	end
	if widget.icon.SetTexture then
		widget.icon:SetTexture(path)
	end
	widget.path = path
end

function Theme.OnItemInfo(itemId)
	if type(itemId) ~= "number" then
		return
	end
	local list = S.pendingIcons[itemId]
	if type(list) ~= "table" then
		return
	end
	S.pendingIcons[itemId] = nil
	local path = Theme.LookupItemIcon(itemId) or Theme.QUESTION_ICON
	local i = 1
	while i <= #list do
		local widget = list[i]
		if type(widget) == "table" and widget.icon ~= nil and widget.itemId == itemId then
			if widget.icon.SetTexture then
				widget.icon:SetTexture(path)
			end
			widget.path = path
		end
		i = i + 1
	end
end

function Theme.TooltipSentences(text)
	if type(text) ~= "string" or text == "" then
		return {}
	end
	local lines = {}
	local pos = 1
	while true do
		local a, b = string.find(text, "%.%s+", pos)
		if a == nil then
			local rest = string.gsub(string.sub(text, pos), "^%s+", "")
			rest = string.gsub(rest, "%s+$", "")
			if rest ~= "" then
				lines[#lines + 1] = rest
			end
			break
		end
		local piece = string.gsub(string.sub(text, pos, a), "^%s+", "")
		if piece ~= "" then
			lines[#lines + 1] = piece
		end
		pos = b + 1
	end
	return lines
end

function Theme.AddLine(tip, text, rgb, wrap)
	if tip == nil or type(tip.AddLine) ~= "function" then
		return
	end
	if type(text) ~= "string" or text == "" then
		return
	end
	if type(rgb) ~= "table" then
		rgb = Theme.TEXT
	end
	local wrapOn = wrap
	if wrapOn == nil then
		wrapOn = true
	end
	tip:AddLine(text, rgb[1], rgb[2], rgb[3], wrapOn)
end

function Theme.Hover(frame, title, lines)
	if frame == nil then
		return
	end
	if frame.SetScript == nil then
		if type(frame.GetParent) == "function" then
			frame = frame:GetParent()
		else
			frame = frame.parent
		end
	end
	if frame == nil or frame.SetScript == nil then
		return
	end
	if frame.EnableMouse then
		frame:EnableMouse(true)
	end
	frame.themeTooltipEnter = function(self)
		local tip = GameTooltip
		if tip == nil or tip.SetOwner == nil then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		if tip.ClearLines then
			tip:ClearLines()
		end
		local heading = title
		if type(heading) == "function" then
			heading = heading()
		end
		if type(heading) == "string" and heading ~= "" then
			Theme.AddLine(tip, heading, Theme.ACCENT)
		end
		local body = lines
		if type(body) == "function" then
			body = body()
		end
		if type(body) == "string" then
			body = { body }
		end
		if type(body) == "table" then
			local i = 1
			while i <= #body do
				local line = body[i]
				if type(line) == "function" then
					line = line()
				end
				if type(line) == "string" and line ~= "" then
					local parts = Theme.TooltipSentences(line)
					if #parts == 0 then
						parts = { line }
					end
					local p = 1
					while p <= #parts do
						Theme.AddLine(tip, parts[p], Theme.TEXT)
						p = p + 1
					end
				end
				i = i + 1
			end
		end
		if tip.Show then
			tip:Show()
		end
	end
	frame.themeTooltipLeave = function()
		if GameTooltip ~= nil and GameTooltip.Hide then
			GameTooltip:Hide()
		end
	end
	BindHoverDispatch(frame)
	if GameTooltip ~= nil and GameTooltip.GetOwner and GameTooltip:GetOwner() == frame then
		local shown = true
		if GameTooltip.IsShown then
			shown = GameTooltip:IsShown() == true
		end
		if shown and type(frame.themeTooltipEnter) == "function" then
			frame.themeTooltipEnter(frame)
		end
	end
end

function Theme.ClearHover(frame)
	if frame == nil then
		return
	end
	frame.themeTooltipEnter = nil
	frame.themeTooltipLeave = nil
	if frame.themeStateEnter == nil and frame.SetScript ~= nil then
		frame.themeHoverBound = nil
		frame:SetScript("OnEnter", nil)
		frame:SetScript("OnLeave", nil)
	end
	if GameTooltip ~= nil and GameTooltip.GetOwner and GameTooltip:GetOwner() == frame and GameTooltip.Hide then
		GameTooltip:Hide()
	end
end

function Theme.ShortWords(text, maxWords)
	if type(text) ~= "string" then
		return ""
	end
	local limit = (type(maxWords) == "number" and maxWords >= 1) and maxWords or 6
	local words = {}
	for word in string.gmatch(text, "%S+") do
		words[#words + 1] = word
		if #words >= limit then
			break
		end
	end
	return table.concat(words, " ")
end

function Theme.Join(parts, sep)
	if type(parts) ~= "table" then
		return ""
	end
	return table.concat(parts, type(sep) == "string" and sep or "  ")
end

local function OnIconEvent(_, event, itemId)
	if event ~= "GET_ITEM_INFO_RECEIVED" then
		return
	end
	Theme.OnItemInfo(HuckIdentity.StoreValue(itemId))
end

function Theme.Init()
	if S.iconFrame ~= nil or type(CreateFrame) ~= "function" then
		return
	end
	S.iconFrame = CreateFrame("Frame", "HuckThemeFrame")
	HuckIdentity.RegisterEvent(S.iconFrame, "GET_ITEM_INFO_RECEIVED")
	S.iconFrame:SetScript("OnEvent", OnIconEvent)
end

Theme.SetShown = SetShown
Theme.SetText = SetText
Theme.SetColor = SetColor
Theme.SetFill = SetFill
Theme.SafeCall = SafeCall
Theme.StoreValue = HuckIdentity.StoreValue

HuckTheme = Theme
Theme.Init()
