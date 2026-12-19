local MEDIA = "Interface\\AddOns\\Huck\\Media\\UnGoro\\"

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local SCRIM_TOP = Hex(18, 20, 18, 0.08)
local SCRIM_BOT = Hex(12, 14, 12, 0.16)

local UnGoro = {
	id = "ungoro",
	name = "Un'Goro Primordial",
	shortName = "Un'Goro",
	description = "Bronze-banded volcanic basalt rails, crater vista banner, Titan crystal veins, erupting crystal clasp, rays, and rising motes.",
	MEDIA = MEDIA,
	TEXTURES = {
		Floor = MEDIA .. "Floor",
		Banner = MEDIA .. "Banner",
		Corner = MEDIA .. "Corner",
		RailH = MEDIA .. "RailH",
		RailBot = MEDIA .. "RailBot",
		RailV = MEDIA .. "RailV",
		RailR = MEDIA .. "RailR",
		RowCue = MEDIA .. "RowCue",
	},
	motion = {
		label = "Crystal Rays + Motes",
		tooltip = "Titan crystal light rays, crater mist shadows, and rising motes behind Un'Goro Primordial wells.",
		mode = "rise",
		tumble = false,
		pulseAlpha = true,
		speedScale = 0.95,
		sizeScale = 0.95,
		light = {
			shaftColor = Rgb(120, 235, 212),
			shaftAlpha = 0.28,
			shadowColor = Rgb(16, 20, 16),
			shadowAlpha = 0.26,
			driftSpeed = 0.034,
		},
		textures = {
			MEDIA .. "Particle1",
			MEDIA .. "Particle2",
		},
	},
	tokens = {
		WINDOW = Hex(16, 17, 16, 1),
		CARD = Hex(28, 30, 27, 0.48),
		WELL = Hex(22, 23, 22, 0.44),
		CHROME_HEADER = Hex(47, 48, 41, 0.96),
		CHROME_HEADER_BOT = Hex(31, 32, 27, 0.96),
		CHROME_FRAME = Hex(58, 56, 44, 1),
		BORDER_FRAME = Hex(201, 146, 62, 1),
		BORDER = Hex(88, 82, 62, 1),
		BORDER_SUBTLE = Hex(58, 56, 46, 0.92),

		ACCENT = Rgb(240, 182, 84),
		BRASS = Rgb(201, 146, 62),
		LEAF_ACCENT = Rgb(72, 229, 216),
		LEAF_FOCUS = Rgb(72, 229, 216),
		TEXT = Rgb(244, 240, 230),
		TEXT_SECONDARY = Rgb(198, 194, 178),
		MUTED = Rgb(144, 142, 128),

		POSITIVE = Rgb(82, 201, 138),
		NEGATIVE = Rgb(229, 115, 92),
		WARNING = Rgb(230, 174, 69),
		INFO = Rgb(105, 171, 232),

		NET_LINE = Rgb(240, 182, 84),
		GOLD_LINE = Rgb(72, 229, 216),
		CHART_GRID = Hex(58, 56, 46, 0.9),
		CHART_BAND = Hex(20, 22, 19, 0.78),

		CASH_COL = Rgb(240, 182, 84),
		BAGS_COL = Rgb(72, 229, 216),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(72, 229, 216),
		RESTED_FILL = Rgb(105, 171, 232),

		CHIP = Hex(36, 37, 32, 0.95),
		CHIP_HOVER = Hex(52, 54, 46, 1),
		CHIP_ON = Hex(32, 60, 56, 1),
		TRACK = Hex(16, 17, 16, 0.92),
		BAR_TRACK = Hex(32, 34, 30, 0.95),

		INPUT_BG = Hex(16, 17, 16, 0.82),
		INPUT_BORDER = Hex(88, 82, 62, 1),
		INPUT_FOCUS = Hex(72, 229, 216, 1),

		SCROLL_TRACK = Hex(13, 14, 13, 0.94),
		SCROLL_THUMB = Hex(184, 138, 60, 1),
		SCROLL_THUMB_HOVER = Hex(224, 172, 78, 1),

		TAB_ACTIVE = Hex(62, 56, 36, 1),
		TAB_ACTIVE_BOT = Hex(36, 34, 24, 1),
		TAB_HOVER = Hex(48, 48, 38, 1),

		ROW_BG = Hex(22, 23, 22, 0.58),
		ROW_ALT = Hex(26, 28, 26, 0.62),
		ROW_HOVER = Hex(30, 46, 44, 0.72),
		ROW_SELECTED = Hex(34, 56, 54, 0.78),
		ROW_BORDER_HOVER = Hex(72, 229, 216, 1),

		BTN_PRIMARY = Hex(104, 72, 28, 1),
		BTN_PRIMARY_HOVER = Hex(132, 92, 36, 1),
		BTN_PRIMARY_PRESSED = Hex(70, 48, 18, 1),
		BTN_PRIMARY_BORDER = Hex(201, 146, 62, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(240, 182, 84, 1),
		BTN_PRIMARY_TEXT = Rgb(255, 242, 210),
		BTN_PRIMARY_TEXT_HOVER = Rgb(255, 247, 224),
		BTN_PRIMARY_HILITE = Hex(156, 114, 48, 0.72),

		BTN_SECONDARY = Hex(38, 40, 35, 0.96),
		BTN_SECONDARY_HOVER = Hex(54, 56, 48, 1),
		BTN_SECONDARY_PRESSED = Hex(26, 28, 24, 1),
		BTN_SECONDARY_BORDER = Hex(102, 96, 74, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(72, 229, 216, 1),
		BTN_SECONDARY_TEXT = Rgb(230, 226, 214),
		BTN_SECONDARY_TEXT_HOVER = Rgb(248, 245, 236),
		BTN_SECONDARY_HILITE = Hex(76, 78, 68, 0.7),

		BTN_DANGER = Hex(66, 34, 26, 1),
		BTN_DANGER_HOVER = Hex(112, 46, 34, 1),
		BTN_DANGER_PRESSED = Hex(76, 28, 20, 1),
		BTN_DANGER_BORDER = Hex(126, 72, 56, 1),
		BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1),
		BTN_DANGER_TEXT = Rgb(232, 210, 198),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 241, 206),
		BTN_DANGER_HILITE = Hex(132, 68, 54, 0.6),

		BTN_DISABLED = Hex(24, 25, 23, 0.72),
		BTN_DISABLED_BORDER = Hex(52, 52, 46, 0.72),
		BTN_DISABLED_TEXT = Rgb(122, 122, 112),

		PILL_LIVE_BG = Hex(22, 40, 28, 0.95),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(42, 34, 18, 0.95),
		PILL_CACHED_TEXT = Rgb(240, 212, 155),
		PILL_STALE_BG = Hex(46, 25, 20, 0.95),
		PILL_STALE_TEXT = Rgb(245, 181, 168),
		PILL_MUTED_BG = Hex(28, 29, 26, 0.92),
		PILL_MUTED_TEXT = Rgb(198, 194, 178),

		TAG_BG = Hex(28, 29, 26, 0.92),
		TAG_TEXT = Rgb(198, 194, 178),
		TAG_BORDER = Hex(66, 64, 52, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(37, 22, 46, 0.95),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(20, 34, 48, 0.95),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(42, 33, 18, 0.95),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(198, 194, 178),
		VERDICT_KEEP_BG = Hex(34, 35, 31, 0.95),
		VERDICT_KEEP_BORDER = Hex(84, 80, 62, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(22, 38, 27, 0.95),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(20, 34, 48, 0.95),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(144, 142, 128),
		CONF_UNKNOWN_BG = Hex(28, 29, 26, 0.95),
		CONF_UNKNOWN_BORDER = Hex(66, 64, 52, 1),

		QUALITY = {
			[0] = Rgb(157, 157, 157),
			[1] = Rgb(244, 237, 226),
			[2] = Rgb(46, 230, 64),
			[3] = Rgb(51, 145, 235),
			[4] = Rgb(184, 94, 232),
			[5] = Rgb(255, 138, 31),
		},

		STANDING_COLOR = {
			[1] = Rgb(229, 82, 72),
			[2] = Rgb(229, 115, 92),
			[3] = Rgb(230, 148, 82),
			[4] = Rgb(230, 188, 90),
			[5] = Rgb(140, 206, 86),
			[6] = Rgb(105, 171, 232),
			[7] = Rgb(82, 190, 210),
			[8] = Rgb(82, 201, 138),
		},
	},
}

if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.Attach) == "function" then
	HuckBiomeChrome.Attach(UnGoro, {
		chromeKey = "ungoroChrome",
		floor = UnGoro.TEXTURES.Floor,
		floorTile = MEDIA .. "FloorTile",
		banner = UnGoro.TEXTURES.Banner,
		corner = UnGoro.TEXTURES.Corner,
		cornerDecor = {
			topLeft = MEDIA .. "CornerTL",
			topRight = MEDIA .. "CornerTR",
			bottomLeft = MEDIA .. "CornerBL",
			bottomRight = MEDIA .. "CornerBR",
		},
		cornerDecorSizeMain = 240,
		cornerDecorSizeLive = 150,
		railH = UnGoro.TEXTURES.RailH,
		railBot = UnGoro.TEXTURES.RailBot,
		railV = UnGoro.TEXTURES.RailV,
		railR = UnGoro.TEXTURES.RailR,
		medallion = UnGoro.TEXTURES.RowCue,
		rowCue = UnGoro.TEXTURES.RowCue,
		railThicknessMain = 14,
		railOutsetMain = 5,
		railThicknessDrawer = 11,
		railOutsetDrawer = 4,
		railThicknessLive = 9,
		railOutsetLive = 3,
		medallionSizeMain = 34,
		medallionSizeDrawer = 28,
		medallionSizeLive = 20,
		cornerSizeMain = { 164, 138 },
		cornerOverhangMain = { 33, 35 },
		cornerSizeLive = { 100, 84 },
		cornerOverhangLive = { 20, 21 },
		scrimTop = SCRIM_TOP,
		scrimBot = SCRIM_BOT,
	})
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("ungoro", UnGoro)
end
