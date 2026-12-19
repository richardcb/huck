return function(H)
	local api = H.api
	local root = H.root
	local check = H.check
	local read_file = H.read_file
	local toc_lua_files = H.toc_lua_files
	local load_addon = H.load_addon
	local drive_shots = H.drive_shots

local function addon_lua_files()
	local files = toc_lua_files(root .. "/Huck/Huck.toc")
	local out = {}
	local i = 1
	while i <= #files do
		out[#out + 1] = root .. "/Huck/" .. files[i]
		i = i + 1
	end
	return out
end

local function font_is_set(fs)
	if type(fs) ~= "table" then
		return false
	end
	if fs.fontPath ~= nil or fs.fontObject ~= nil then
		return true
	end
	return false
end

H.register("layout", "no_middle_dot_in_addon_lua", function()
	local files = addon_lua_files()
	check(#files > 0, "addon toc lists lua files for the middle-dot scan")
	local i = 1
	while i <= #files do
		local text = read_file(files[i])
		check(type(text) == "string", "can read " .. files[i])
		if type(text) == "string" then
			check(string.find(text, "\194\183", 1, true) == nil, files[i] .. " has no middle-dot character")
		end
		i = i + 1
	end
end)

H.register("layout", "theme_widgets_and_copy", function()
	load_addon()
	check(type(HuckTheme) == "table", "theme module loaded")
	check(HuckTheme.WINDOW_H == 620, "theme window height matches PRD 15a landscape shell")
	check(HuckTheme.TITLE_H == 44, "theme title bar is 44px")
	check(HuckTheme.TAB_H == 36, "theme tab bar is 36px")
	check(HuckTheme.GUTTER >= 12, "shared gutter is at least 12px")
	check(HuckTheme.ICON_ITEMS == 20, "Items icons are 20px")
	check(HuckTheme.ICON_ADVICE == 26, "Advice icons are 26px")
	check(HuckTheme.FONT_MIN == 11, "minimum font is 11px")
	check(HuckTheme.SLIDER_W == 10, "scrollbar thumb is draggable 10px")
	check(type(HuckTheme.BAR_TRACK) == "table", "progress remainder track is shared")
	check(
		HuckTheme.FitView(464, { 31, 58, 58, 58, 58, 58, 58, 58, 58 }) == 31 + 7 * 58,
		"FitView packs a complete group plus item rows"
	)
	check(
		HuckTheme.FitView(464, { 31, 58, 58, 58, 58, 58, 58, 69, 58 }) == 31 + 6 * 58 + 69,
		"FitView packs a complete note row instead of clipping it"
	)
	check(
		HuckTheme.FitView(464, { 31, 58, 58, 31, 58, 58, 58, 58, 58 }) == 31 + 2 * 58 + 31 + 4 * 58,
		"FitView packs a second group header plus complete item rows"
	)
	check(HuckTheme.FitView(464, { 31, 58 }) == 464, "FitView keeps the full viewport when all rows fit")
	check(HuckTheme.MINIMAP_BORDER == "Interface\\Minimap\\MiniMap-TrackingBorder", "minimap uses the native tracking border")
	check(HuckTheme.TICK_TEXTURE == "Interface\\Buttons\\UI-CheckBox-Check", "Verified tick uses a Huck-owned texture")
	check(HuckTheme.WARNING_TEXTURE == "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew", "stale warning uses a Huck-owned texture")
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local window = HuckFrame
	check(window:GetWidth() == 960, "window is 960 wide")
	check(window:GetHeight() == 620, "window is 620 tall")
	local mini = HuckMinimapButton
	check(mini.highlightTexture == HuckTheme.MINIMAP_HIGHLIGHT, "minimap uses the round highlight")
	check(mini.themeOverlay ~= nil and mini.themeOverlay.texture == HuckTheme.MINIMAP_BORDER, "minimap uses MiniMap-TrackingBorder")
	check(mini.themeIcon ~= nil and mini.themeIcon.mask == HuckTheme.MINIMAP_MASK, "minimap coin uses a circular mask")
	local goldSquare = false
	local ti = 1
	while ti <= #mini.textures do
		local tex = mini.textures[ti]
		if tex.allPoints == mini and type(tex.color) == "table" then
			goldSquare = true
		end
		ti = ti + 1
	end
	check(goldSquare == false, "minimap button has no gold square fill")
	check(HuckOverview.views.ageMoney.dot ~= nil, "Money/XP is a coloured status chip")
	check(HuckOverview.views.ageInv.dot ~= nil, "Inventory is a coloured status chip")
	check(HuckOverview.views.ageBank.dot ~= nil, "Bank is a coloured status chip")
	check(HuckOverview.views.agePrices.dot ~= nil, "Prices is a coloured status chip")
	local rangeAll = HuckOverview.views.rangeAll
	check(rangeAll.fill ~= nil and type(rangeAll.fill.color) == "table", "range segments have a fill")
	check(HuckOverview.views.rangeSeg ~= nil, "range switcher is a Theme segmented control")
	local soul = HuckOverview.views.soulboundBtn
	check(soul ~= nil and soul.label ~= nil, "Soulbound view is a Theme button")
	check(soul.label:GetText() == "Soulbound view", "Soulbound view label is on the button")
	check(soul.edges ~= nil, "Soulbound view keeps a bordered secondary frame")
	check(window.sessionDot ~= nil and window.sessionDot.mask == HuckTheme.CIRCLE_MASK, "title session marker is circular")
	check(window.titleIcon ~= nil and window.titleIcon.coin ~= nil, "title logo sits in a badge")
	check(window.titleIcon.coin.texture == HuckTheme.LOGO_ICON, "title badge uses the Huck logo")
	check(mini.coin ~= nil and mini.coin.texture == HuckTheme.LOGO_ICON, "minimap button uses the Huck logo")
	local markup = HuckTheme.MoneyMarkup(48123705)
	check(string.find(markup, "4,812", 1, true) ~= nil, "tooltip money commas gold")
	check(string.find(markup, "Interface\\MoneyFrame\\UI-GoldIcon", 1, true) ~= nil, "tooltip money uses the gold coin icon")
	check(string.find(markup, "05", 1, true) == nil, "tooltip money omits copper")
	mini.scripts.OnEnter(mini)
	check(GameTooltip.owner == mini, "minimap tooltip anchors to the button")
	check(GameTooltip.lines[1].left == "Huck", "minimap tooltip title matches A7")
	check(GameTooltip.lines[2].left == "Click" and GameTooltip.lines[2].right == "Open / close dashboard", "minimap tooltip Click line matches A7")
	check(GameTooltip.lines[3].left == "Drag" and GameTooltip.lines[3].right == "Move around the minimap", "minimap tooltip Drag line matches A7")
	check(GameTooltip.lines[4].left == "/huck show", "minimap tooltip lists /huck show")
	check(GameTooltip.lines[5].left == "/huck minimap", "minimap tooltip lists /huck minimap")
	check(GameTooltip.lines[6].left == "Net worth", "minimap tooltip ends with Net worth")
	check(string.find(GameTooltip.lines[6].right or "", "Interface\\MoneyFrame\\UI-GoldIcon", 1, true) ~= nil, "minimap Net worth uses real gold coins")
	check(string.find(GameTooltip.lines[6].right or "", "\194\183", 1, true) == nil, "minimap tooltip has no middle-dot")
	mini.scripts.OnLeave(mini)
	check(GameTooltip:IsShown() ~= true, "leaving the minimap hides the tooltip")
	local thumb = HuckItems.views.sliderThumb
	check(thumb ~= nil and thumb:GetWidth() == HuckTheme.SLIDER_W, "Items scrollbar thumb is slim")
	local heroMoney = HuckOverview.views.netWorth
	check(heroMoney.goldCoin.texture == "Interface\\MoneyFrame\\UI-GoldIcon", "hero uses the gold coin texture")
	check(heroMoney.silverCoin.texture == "Interface\\MoneyFrame\\UI-SilverIcon", "hero uses the silver coin texture")
	check(heroMoney.copperCoin.texture == "Interface\\MoneyFrame\\UI-CopperIcon", "hero uses the copper coin texture")
	local moneyHost = CreateFrame("Frame", nil, UIParent)
	local compact = HuckTheme.Money(moneyHost, { withCopper = true, size = 8, fontSize = 12 })
	HuckTheme.PlaceMoney(compact, moneyHost, "LEFT", 0, 0)
	HuckTheme.PaintMoney(compact, 75, { signed = true })
	check(compact.plain == "+75c", "copper-only income is +75c")
	check(compact.gold:IsShown() ~= true, "copper-only hides gold")
	check(compact.silver:IsShown() ~= true, "copper-only hides silver")
	check(compact.copperFs:GetText() == "75", "copper-only shows 75")
	check(compact.copperCoin:IsShown() == true, "copper-only keeps the copper coin")
	check(compact.copperCoin.texture == "Interface\\MoneyFrame\\UI-CopperIcon", "copper-only uses the copper coin texture")
	HuckTheme.PaintMoney(compact, -75, { signed = true })
	check(compact.plain == "-75c", "copper-only spend is -75c")
	HuckTheme.PaintMoney(compact, 203, { signed = true })
	check(compact.plain == "+2s 03c", "silver plus copper drops gold and pads copper")
	check(compact.silver:GetText() == "2", "leading silver is unpadded")
	check(compact.copperFs:GetText() == "03", "following copper is padded")
	HuckTheme.PaintMoney(compact, 0, { signed = true })
	check(compact.plain == "0", "a real zero is plain 0")
	check(compact.prefix:GetText() == "", "a real zero has no sign")
	check(compact.goldCoin:IsShown() ~= true, "a real zero hides coin icons")
	HuckTheme.PaintMoney(compact, 10000, { signed = true })
	check(compact.plain == "+1g", "exact gold drops silver and copper")
	HuckTheme.PlaceMoneyRight(compact, moneyHost, "RIGHT", 0, 0)
	HuckTheme.PaintMoney(compact, 75, { signed = true })
	check(compact.tail == compact.copperCoin, "right-aligned copper-only tail is the copper coin")
	check(compact.copperCoin.points[1][1] == "RIGHT", "right-aligned copper sits on the column edge")
	local hidden = HuckTheme.Money(moneyHost, { withCopper = false, size = 8, fontSize = 12 })
	HuckTheme.PlaceMoney(hidden, moneyHost, "LEFT", 0, 0)
	HuckTheme.PaintMoney(hidden, 75, { signed = true, hideCopper = true })
	check(hidden.plain == "+75c", "an amount under one gold shows its copper even where copper is hidden")
	HuckTheme.PaintMoney(hidden, 6766, { hideCopper = true })
	check(hidden.plain == "67s 66c", "an amount under one gold shows silver and copper")
	HuckTheme.PaintMoney(hidden, 12345, { signed = true, hideCopper = true })
	check(hidden.plain == "+1g 23s", "hideCopper drops copper from a gold or more")
	check(hidden.copperCoin:IsShown() ~= true, "the copper coin hides again above one gold")
	HuckTheme.PaintMoney(hidden, 0, { signed = true, hideCopper = true })
	check(hidden.plain == "0", "hideCopper zero is still plain 0")
	HuckOverview.Refresh()
	if type(HuckOverview.lastModel.goldPerHourCopper) == "number" then
		local suffix = HuckOverview.views.goldHourSuffix
		check(suffix:GetText() == "/hr", "gold/hr card keeps the unit")
		check(suffix.points[1][2] == HuckOverview.views.goldHour.tail, "gold/hr unit sits next to the amount")
	end
	HuckDashboard.SelectTab("ledger")
	HuckLedger.Refresh()
	HuckTheme.PaintMoney(HuckLedger.views.netMoney, -75, { signed = true })
	check(HuckLedger.views.netMoney.plain == "-75c", "Ledger net paints copper-only spend")
	check(HuckLedger.views.netMoney.copperCoin:IsShown() == true, "Ledger net keeps the copper coin")
	check(HuckOverview.views.heroTitle:GetText() == "NET WORTH", "hero title has no middle-dot")
	check(string.find(HuckOverview.views.characterChip:GetText() or "", "\194\183", 1, true) == nil, "character chip has no middle-dot")
	local itemRow = HuckItems.views.rows[1]
	if itemRow ~= nil and itemRow.itemIcon ~= nil then
		check(itemRow.itemIcon.size == 20, "Items row icon is 20px")
		check(itemRow.unit.goldCoin.texture == "Interface\\MoneyFrame\\UI-GoldIcon", "Items money uses gold coin texture")
	end
	HuckDashboard.SelectTab("advice")
	local adviceRow = HuckAdvice.views.rows[1]
	if adviceRow ~= nil and adviceRow.itemIcon ~= nil then
		check(adviceRow.itemIcon.size == 26, "Advice row icon is 26px")
	end
	if adviceRow ~= nil and adviceRow.frame ~= nil then
		HuckTheme.Hover(adviceRow.frame, "Linen Cloth", { "AH beats vendor and DE" })
		check(adviceRow.frame.scripts.OnEnter ~= nil, "item hover can be installed on a pooled row")
		HuckAdvice.Refresh()
		local g = 1
		while g <= #HuckAdvice.views.rows do
			local pooled = HuckAdvice.views.rows[g]
			if pooled.chip ~= nil and pooled.chip:IsShown() ~= true and pooled.frame:IsShown() == true then
				check(pooled.frame.scripts.OnEnter == nil, "group header does not keep an item tooltip")
			end
			g = g + 1
		end
	end
	check(string.find(HuckAdvice.views.filterAll.label:GetText() or "", "\194\183", 1, true) == nil, "Advice chips have no middle-dot")
	check(HuckAdvice.views.assumptions:GetText() == "", "assumptions paragraph is not on-screen")
	check(HuckAdvice.views.safe:GetText() == "", "advice-only disclaimer is not on-screen")
	HuckAdvice.SetForceEmpty(true)
	check(HuckAdvice.views.empty:IsShown() == true, "force-empty shows the Advice empty overlay")
	check(HuckAdvice.views.emptyTitle:GetText() == "No auction prices yet", "Advice empty state is one short title")
	check(HuckAdvice.views.tableCard:IsShown() ~= true, "force-empty hides the advice list")
	HuckAdvice.SetForceEmpty(false)
	HuckDashboard.SetCollapsed(true)
	check(HuckDashboard.IsCollapsed() == true, "dashboard can collapse to the ticker")
	check(window:GetWidth() == 640, "collapsed ticker is 640 wide")
	check(window.tickerBar:IsShown() == true, "collapsed ticker is shown")
	check(window.tabBar:IsShown() ~= true, "tabs hide when collapsed")
	check(window.tickerMoney.goldCoin.texture == "Interface\\MoneyFrame\\UI-GoldIcon", "collapsed ticker uses real gold coins")
	local moneyPoint = window.tickerMoney.prefix.points[1]
	check(moneyPoint[2] == window.tickerTitle, "ticker money starts after the title")
	check(moneyPoint[3] == "RIGHT", "ticker money is packed to the title's right")
	check(window.tickerTimeChip ~= nil, "ticker session time is a chip")
	check(window.tickerTimeChip.dot ~= nil and window.tickerTimeChip.dot.mask == HuckTheme.CIRCLE_MASK, "ticker session marker is circular")
	check(window.tickerRateChip ~= nil, "ticker gold/hr is a chip")
	local ratePoint = window.tickerRateChip.points[1]
	check(ratePoint[1] == "RIGHT", "ticker rate chip is right-aligned")
	check(ratePoint[2] == window.tickerCollapse, "ticker rate chip is anchored to the expand control")
	check(ratePoint[3] == "LEFT", "ticker rate chip sits left of the expand control")
	check(window.collapseBtnText:GetText() == "v", "collapsed ticker expand control matches Figma")
	HuckDashboard.SetCollapsed(false)
	check(window.tabBar:IsShown() == true, "tabs return when expanded")
	check(window:GetWidth() == 960, "expanded window is 960 wide")
	local cols = HuckTheme.Columns({ 100, 80, 60 }, 12)
	check(cols.xs[1] == 0, "first column starts at 0")
	check(cols.xs[2] == 112, "second column includes a 12px gutter")
	check(cols.gutter == 12, "grid gutter is 12")
end)

H.register("layout", "theme_settext_applies_font", function()
	load_addon()
	local parent = CreateFrame("Frame")
	local fs = parent:CreateFontString(nil, "OVERLAY")
	check(font_is_set(fs) == false, "a new FontString has no font")
	HuckTheme.SetText(fs, "Confirm")
	check(fs:GetText() == "Confirm", "Theme.SetText writes the label")
	check(font_is_set(fs), "Theme.SetText applies a font before SetText")
end)

H.register("layout", "theme_tooltip_wrap", function()
	load_addon()
	local keepAh = HuckTheme.TooltipSentences("Keep rows are not counted. AH sales are not guaranteed.")
	check(#keepAh == 2, "tooltip sentences split on period-space")
	check(keepAh[1] == "Keep rows are not counted.", "first sentence keeps its period")
	check(keepAh[2] == "AH sales are not guaranteed.", "second sentence is the rest")
	local advice = HuckTheme.TooltipSentences("Advice only. Nothing is sold, posted or disenchanted for you.")
	check(#advice == 2, "advice-only disclaimer is two lines")
	check(advice[1] == "Advice only.", "advice-only heading is its own line")
	local blob = "Estimates: vendor 30s, auction 45s, disenchant 60s (+10s if materials are listed). Scores are estimates. AH cut 5% with deposit deducted once per listing. Vendor sell value uses a verified game read only. Auctionator merchant buy prices are not vendor proceeds. Disenchant yields from bundled table v1 (Forever, armour + weapons). AH prices from Auctionator, max 250 item IDs per scan, stale = 7+ days. Skill-up credit needs rank-and-action evidence."
	local parts = HuckTheme.TooltipSentences(blob)
	check(#parts == 8, "assumptions blob splits into one idea per line")
	local pi = 1
	while pi <= #parts do
		check(string.find(parts[pi], ". ", 1, true) == nil, "split sentences do not keep a second sentence")
		pi = pi + 1
	end
	check(parts[1] == "Estimates: vendor 30s, auction 45s, disenchant 60s (+10s if materials are listed).", "effort estimates stay on one line")
	check(parts[5] == "Auctionator merchant buy prices are not vendor proceeds.", "Auctionator note is its own line")

	local host = CreateFrame("Frame")
	HuckTheme.Hover(host, "If you follow these actions", {
		"Keep rows are not counted. AH sales are not guaranteed.",
		blob,
		"Advice only. Nothing is sold, posted or disenchanted for you.",
	})
	GameTooltip.lines = {}
	host.scripts.OnEnter(host)
	check(GameTooltip.lines[1].left == "If you follow these actions", "hover title is the first line")
	check(#GameTooltip.lines >= 11, "concatenated body becomes several wrapped lines")
	local i = 1
	while i <= #GameTooltip.lines do
		check(GameTooltip.lines[i].wrap == true, "hover line " .. tostring(i) .. " sets AddLine wrap")
		i = i + 1
	end
	local fs = _G["GameTooltipTextLeft2"]
	check(type(fs) == "table", "AddLine exposes the left FontString")
	check(fs.width == nil or fs.width == 0, "Huck does not pin shared GameTooltip FontString width")
	check(fs.wordWrap ~= true, "Huck does not force word-wrap on shared GameTooltip lines")
	host.scripts.OnLeave(host)
	GameTooltip:ClearLines()
	GameTooltip:AddLine("Other add-on line")
	local leftover = _G["GameTooltipTextLeft1"]
	check(leftover.width == nil or leftover.width == 0, "later tooltips do not keep a Huck wrap width")
	GameTooltip.lines = {}
	host.scripts.OnEnter(host)

	HuckDashboard.SelectTab("advice")
	HuckAdvice.Refresh()
	local follow = HuckAdvice.views.follow
	check(follow ~= nil and follow.scripts.OnEnter ~= nil, "follow summary has a hover")
	GameTooltip.lines = {}
	follow.scripts.OnEnter(follow)
	check(GameTooltip.lines[1].left == "If you follow these actions", "follow tooltip title")
	local hasKeep = false
	local hasAh = false
	local hasEstimates = false
	local hasAuctionator = false
	local hasAdvice = false
	local glued = false
	i = 1
	while i <= #GameTooltip.lines do
		local left = GameTooltip.lines[i].left or ""
		check(GameTooltip.lines[i].wrap == true, "follow tooltip line wraps")
		if string.find(left, "Keep rows are not counted", 1, true) ~= nil then
			hasKeep = true
			if string.find(left, "AH sales", 1, true) ~= nil then
				glued = true
			end
		end
		if left == "AH sales are not guaranteed." then
			hasAh = true
		end
		if string.find(left, "Estimates:", 1, true) ~= nil then
			hasEstimates = true
			if string.find(left, "Auctionator", 1, true) ~= nil then
				glued = true
			end
		end
		if string.find(left, "Auctionator merchant buy prices", 1, true) ~= nil then
			hasAuctionator = true
		end
		if left == "Advice only." then
			hasAdvice = true
		end
		i = i + 1
	end
	check(hasKeep, "keep rows note is its own line")
	check(hasAh, "AH sales note is its own line")
	check(hasEstimates, "effort estimates are their own line")
	check(hasAuctionator, "Auctionator note is its own line")
	check(hasAdvice, "advice-only is its own line")
	check(glued == false, "follow tooltip does not glue several ideas onto one line")

	GameTooltip.lines = {}
	HuckTheme.AddLine(GameTooltip, "One idea.", HuckTheme.TEXT)
	check(GameTooltip.lines[1].wrap == true, "Theme.AddLine wraps by default")
	HuckTheme.AddLine(GameTooltip, "No wrap.", HuckTheme.TEXT, false)
	check(GameTooltip.lines[2].wrap == false, "Theme.AddLine can disable wrap")
end)

do
-- A 400x300 window holding one 200x100 card with a background, for the self-check rules.
local function selfcheck_card()
	local window = CreateFrame("Frame", nil, UIParent)
	window:SetSize(400, 300)
	window:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	local card = CreateFrame("Frame", nil, window)
	card:SetSize(200, 100)
	card:SetPoint("TOPLEFT", window, "TOPLEFT", 10, -10)
	card:CreateTexture(nil, "BACKGROUND"):SetAllPoints(card)
	return window, card
end

local function selfcheck_label(parent, text, x, y, width)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont("Fonts\\ARIALN.TTF", 12, "")
	fs:SetJustifyH("LEFT")
	fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	if width ~= nil then
		fs:SetWidth(width)
	end
	fs:SetText(text)
	return fs
end

local function test_selfcheck_rules()
	load_addon()
	local Check = HuckSelfCheck.Check

	local window, card = selfcheck_card()
	selfcheck_label(card, "Session time", 10, -10)
	selfcheck_label(card, "Cash change", 10, -40)
	local clean = Check(window)
	check(clean.leaves == 2, "two labels are two checked items")
	check(clean.counts.overlap == 0 and clean.counts.outside == 0, "separate labels inside a card are clean")
	check(clean.counts.truncated == 0 and clean.counts.straddle == 0, "a clean card has no cut-off or straddling text")

	selfcheck_label(card, "Overlapping", 20, -12)
	local overlap = Check(window)
	check(overlap.counts.overlap == 1, "two labels drawn on top of each other are one overlap")
	check(overlap.rows[1].kind == "overlap" and overlap.rows[1].a == "Session time", "the overlap row names the first label")
	check(overlap.rows[1].b == "Overlapping", "the overlap row names the second label")

	window, card = selfcheck_card()
	selfcheck_label(card, string.rep("Wide ", 30), 10, -10)
	local outside = Check(window)
	check(outside.counts.outside == 1, "text wider than its card spills outside it")
	check(outside.rows[1].by > 100, "the spill is measured")

	window, card = selfcheck_card()
	local cut = selfcheck_label(card, "A long label that cannot fit", 10, -10, 60)
	cut:SetWordWrap(false)
	check(Check(window).counts.truncated == 1, "fixed-width text with no wrap is cut off")
	cut.huckTruncates = true
	check(Check(window).counts.truncated == 0, "text that declares truncation is not a fault")

	window, card = selfcheck_card()
	local button = CreateFrame("Button", nil, card)
	button:SetSize(80, 22)
	button:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
	local caption = button:CreateFontString(nil, "OVERLAY")
	caption:SetFont("Fonts\\ARIALN.TTF", 12, "")
	caption:SetPoint("CENTER", button, "CENTER", 0, 0)
	caption:SetText("Save")
	local owned = Check(window)
	check(owned.leaves == 2, "a button and its caption are both checked")
	check(owned.counts.overlap == 0, "a button's own caption is not an overlap")
	selfcheck_label(card, "On top of the button", 14, -14)
	check(Check(window).counts.overlap >= 1, "a label drawn over a button is an overlap")

	window, card = selfcheck_card()
	local chip = CreateFrame("Button", nil, window)
	chip:SetSize(60, 22)
	chip:SetPoint("TOPLEFT", window, "TOPLEFT", 20, -2)
	local straddle = Check(window)
	check(straddle.counts.straddle == 1, "a control across the edge of a card it does not belong to is a straddle")
	check(straddle.rows[1].by == 8, "the straddle is measured by how far it sticks out")
	window:SetScale(0.8)
	check(Check(window).counts.straddle == 1, "window scale does not hide a fault")
	chip:Hide()
	check(Check(window).counts.straddle == 0, "hidden controls are ignored")
	card:Hide()
	selfcheck_label(card, "Inside a hidden card", 10, -10)
	check(Check(window).leaves == 0, "text inside a hidden card is ignored even though it is shown itself")

	window = selfcheck_card()
	local scroll = CreateFrame("ScrollFrame", nil, window)
	scroll:SetSize(150, 50)
	scroll:SetPoint("TOPLEFT", window, "TOPLEFT", 220, -10)
	local list = CreateFrame("Frame", nil, scroll)
	list:SetSize(150, 400)
	scroll:SetScrollChild(list)
	selfcheck_label(list, "Row in view", 4, -10)
	selfcheck_label(list, "Row scrolled away", 4, -200)
	check(Check(window).leaves == 1, "rows scrolled out of a list are not checked")
end

local function test_selfcheck_slash_and_fonts()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.messages = {}
	api.slash("selfcheck")
	check(HuckDB.selfCheck.runs[1].name == "panel", "after login the live panel is the only window checked")
	HuckLivePanel.Hide()
	api.messages = {}
	api.slash("selfcheck")
	check(string.find(api.messages[1], "no Huck window is open", 1, true) ~= nil, "selfcheck with nothing open says so")
	HuckLivePanel.Show()
	api.slash("show")
	api.messages = {}
	api.slash("selfcheck")
	check(string.find(api.messages[1], "^Huck self%-check: %d+ layout faults") ~= nil, "selfcheck prints one summary line")
	check(type(HuckDB.selfCheck) == "table" and HuckDB.selfCheck.version == 1, "selfcheck saves a versioned result")
	check(type(HuckDB.selfCheck.runs) == "table" and #HuckDB.selfCheck.runs >= 1, "selfcheck saves one run per open window")
	check(HuckDB.selfCheck.runs[1].name == "overview", "the dashboard run is named after its tab")
	check(HuckDB.selfCheck.runs[1].leaves > 20, "the dashboard run checked the visible text")
	check(type(HuckDB.selfCheck.at) == "string", "selfcheck records when it ran")
	local beforeReload = api.reloadCount
	local beforeHistory = #HuckDB.history
	api.slash("selfcheck fonts")
	local fonts = HuckDB.selfCheck.fonts
	check(type(fonts) == "table" and type(fonts.ARIALN) == "table" and type(fonts.FRIZ) == "table", "font probe saves both fonts")
	check(#fonts.ARIALN.widths == 95, "font probe measures every printable ASCII character")
	check(fonts.ARIALN.widths[1] > 0 and fonts.ARIALN.widths[46] > fonts.ARIALN.widths[1], "a capital M is wider than a space")
	check(#fonts.ARIALN.samples == 4, "font probe measures a sentence at four sizes")
	check(api.reloadCount == beforeReload and #HuckDB.history == beforeHistory, "selfcheck never snapshots or reloads")
	api.messages = {}
	api.slash("selfcheck nope")
	check(api.messages[1] == "Unknown command. Type /huck help", "selfcheck with a junk argument is unknown")
end

H.register("layout", "selfcheck_rules", test_selfcheck_rules)
H.register("layout", "selfcheck_slash_and_fonts", test_selfcheck_slash_and_fonts)
end

do
-- Layout faults the self-check finds in each screenshot step, on the bundled demo data
-- and on the sparse default fixture. This is a ratchet: fix a fault and lower its number.
-- A number may never go up. Steps not listed must be clean.
local LAYOUT_BASELINE = {
	["shots demo"] = {},
	["shots"] = {},
}

local function test_layout_faults_only_go_down()
	local commands = { "shots demo", "shots" }
	local c = 1
	while c <= #commands do
		local command = commands[c]
		load_addon()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash(command)
		drive_shots()
		local steps = HuckDB.shots.steps
		check(#steps == 12, command .. " records twelve steps")
		local i = 1
		while i <= #steps do
			local step = steps[i]
			local result = step.selfCheck
			check(type(result) == "table", command .. " " .. step.id .. " records a self-check")
			if type(result) == "table" then
				local faults = result.overlap
					+ result.outside
					+ result.truncated
					+ result.straddle
					+ (result.occluded or 0)
				local allowed = LAYOUT_BASELINE[command][step.id] or 0
				check(result.leaves > 5, command .. " " .. step.id .. " checked the visible text")
				check(
					faults == allowed,
					command .. " " .. step.id .. " has " .. faults .. " layout faults; the recorded number is " .. allowed
				)
				if faults ~= allowed or os.getenv("HUCK_LAYOUT_ROWS") == "1" then
					local r = 1
					while type(result.rows) == "table" and r <= #result.rows do
						local row = result.rows[r]
						io.write(
							"  " .. step.id .. ": " .. tostring(row.kind) .. " '" .. tostring(row.a) .. "'",
							row.b ~= nil and (" with '" .. tostring(row.b) .. "'") or "",
							row.by ~= nil and (" by " .. tostring(row.by)) or "",
							"\n"
						)
						r = r + 1
					end
				end
			end
			i = i + 1
		end
		c = c + 1
	end
end

H.register("layout", "layout_faults_only_go_down", test_layout_faults_only_go_down)
end

do
local function kit_label(parent, text)
	local fs = HuckTheme.Label(parent, "body", 11, HuckTheme.TEXT)
	fs:SetText(text)
	return fs
end

local function test_layout_kit()
	load_addon()
	local Theme = HuckTheme
	-- Text widths are fractional and placement rounds up, so compare within a pixel.
	local function near(x, y)
		return math.abs(x - y) < 1
	end
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetSize(600, 300)
	host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)

	local short = Theme.StatusChip(host, "Bank live")
	local long = Theme.StatusChip(host, "Bank cached 3 days ago")
	check(long:GetWidth() > short:GetWidth(), "a status chip is as wide as its text needs")
	check(short:GetWidth() == Theme.TextWidth(short.label) + 30, "a chip keeps 20 before its label and 10 after")
	local before = short:GetWidth()
	Theme.PaintStatusChip(short, "stale", "Bank live")
	check(short:GetWidth() == before + 12, "a stale chip makes room for its warning mark")
	Theme.PaintStatusChip(short, "live", "Bank live now and for ever")
	check(short:GetWidth() == Theme.TextWidth(short.label) + 30, "repainting a chip refits it to the new text")
	local fixed = Theme.StatusChip(host, "Fixed", 140)
	Theme.PaintStatusChip(fixed, "live", "A much longer label than before")
	check(fixed:GetWidth() == 140, "a chip given a width keeps it")

	local row = Theme.Row(host, 8)
	row:SetPoint("TOPLEFT", host, "TOPLEFT", 10, -10)
	local a = row:Add(kit_label(host, "DATA AGE"))
	local b = row:Add(Theme.StatusChip(host, "Money live"))
	local c = row:Add(Theme.StatusChip(host, "Inventory 2m"))
	local width = row:Layout()
	local aLeft, _, aWidth = a:GetRect()
	local bLeft, _, bWidth = b:GetRect()
	local cLeft, _, cWidth = c:GetRect()
	check(near(bLeft, aLeft + aWidth + 8), "the second row member starts one gap after the first")
	check(near(cLeft, bLeft + bWidth + 8), "the third row member starts one gap after the second")
	check(near(width, aWidth + bWidth + cWidth + 16), "the row is as wide as its members and gaps")
	check(row:GetWidth() == width and row:GetHeight() == 22, "the row takes the size of its contents")
	Theme.PaintStatusChip(b, "live", "Money and XP are both live right now")
	row:Layout()
	local bLeft2, _, bWidth2 = b:GetRect()
	check(near(c:GetRect(), bLeft2 + bWidth2 + 8), "a longer chip pushes its neighbour along")
	b:Hide()
	row:Layout()
	check(near(c:GetRect(), aLeft + aWidth + 8), "a hidden member leaves no gap behind")
	check(HuckSelfCheck.Check(host).counts.overlap == 0, "a laid-out row has no overlaps")

	local stack = Theme.Stack(host, 6)
	stack:SetPoint("TOPLEFT", host, "TOPLEFT", 10, -80)
	local first = stack:Add(kit_label(host, "First line"))
	local wrapped = stack:Add(Theme.Text(host, "body", 11, Theme.TEXT, 120, "wrap"))
	wrapped:SetText("A sentence that is long enough to need more than one line at this width")
	local last = stack:Add(kit_label(host, "Last line"))
	local _, height = stack:Layout()
	local _, firstBottom = first:GetRect()
	local _, wrappedBottom, _, wrappedHeight = wrapped:GetRect()
	local _, lastBottom, _, lastHeight = last:GetRect()
	check(wrappedHeight > 20, "wrapped text grows downward")
	check(near(firstBottom, wrappedBottom + wrappedHeight + 6), "the second stack member starts one gap under the first")
	check(near(wrappedBottom, lastBottom + lastHeight + 6), "the third stack member starts under the wrapped text")
	check(stack:GetHeight() == height, "the stack takes the height of its contents")

	local cut = Theme.Text(host, "body", 11, Theme.TEXT, 60)
	cut:SetPoint("TOPLEFT", host, "TOPLEFT", 300, -10)
	cut:SetText("Text that is cut on purpose")
	check(cut:IsTruncated() == true and cut.huckTruncates == true, "text that declares truncation is cut and says so")
	check(HuckSelfCheck.Check(host).counts.truncated == 0, "declared truncation is not a self-check fault")
end

H.register("layout", "layout_kit", test_layout_kit)

H.register("layout", "selfcheck_occluded_controls_and_title_bar_regression", function()
	-- 1. Synthetic hit-test occlusion checks
	load_addon()
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetSize(240, 120)
	host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -20)

	local btn = HuckTheme.Button(host, "Action", { width = 100, height = 28 })
	btn:SetPoint("TOPLEFT", host, "TOPLEFT", 20, -20)

	local blocker = CreateFrame("Frame", nil, host)
	blocker:SetSize(100, 28)
	blocker:SetPoint("TOPLEFT", host, "TOPLEFT", 20, -20)
	blocker:EnableMouse(true)

	local syn = HuckSelfCheck.Check(host)
	check(syn.counts.occluded == 1, "mouse-enabled sibling at same frame level occludes button")
	local hasOccludedRow = false
	local ri = 1
	while ri <= #syn.rows do
		if syn.rows[ri].kind == "occluded" then
			hasOccludedRow = true
		end
		ri = ri + 1
	end
	check(hasOccludedRow, "occlusion check emits an occluded diagnostic row")

	btn:SetFrameLevel(blocker:GetFrameLevel() + 1)
	check(HuckSelfCheck.Check(host).counts.occluded == 0, "raising button above sibling clears occlusion")

	blocker:SetFrameStrata("HIGH")
	check(HuckSelfCheck.Check(host).counts.occluded == 1, "higher strata mouse frame occludes lower strata button")

	blocker:EnableMouse(false)
	check(HuckSelfCheck.Check(host).counts.occluded == 0, "disabling mouse on blocker clears occlusion")

	local inner = CreateFrame("Frame", nil, btn)
	inner:SetAllPoints(btn)
	inner:EnableMouse(true)
	inner:SetFrameStrata("HIGH")
	inner:SetFrameLevel(btn:GetFrameLevel() + 5)
	check(HuckSelfCheck.Check(host).counts.occluded == 0, "descendant mouse frame inside button does not self-occlude")

	-- 2. Real 09bacf6 title-bar button occlusion regression on HuckFrame
	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDashboard.Show({ persist = false })
	local win = HuckDashboard.Window()
	check(win ~= nil, "dashboard window opens for occlusion check")
	check(HuckSelfCheck.Check(win).counts.occluded == 0, "dashboard opens with zero occluded controls")

	local titleLevel = win.titleBar:GetFrameLevel()
	local savedCloseLevel = win.closeBtn:GetFrameLevel()
	local savedCollapseLevel = win.titleCollapseBtn:GetFrameLevel()
	local savedSettingsLevel = win.settingsBtn:GetFrameLevel()
	win.closeBtn:SetFrameLevel(titleLevel)
	win.titleCollapseBtn:SetFrameLevel(titleLevel)
	win.settingsBtn:SetFrameLevel(titleLevel)
	check(HuckSelfCheck.Check(win).counts.occluded == 3, "09bacf6 regression: lowering title controls to titleBar level causes 3 occlusions")

	win.closeBtn:SetFrameLevel(savedCloseLevel)
	win.titleCollapseBtn:SetFrameLevel(savedCollapseLevel)
	win.settingsBtn:SetFrameLevel(savedSettingsLevel)
	check(HuckSelfCheck.Check(win).counts.occluded == 0, "restoring title controls above titleBar clears occlusions")

	-- 3. Real Ledger empty-state scroll occlusion regression
	HuckDashboard.SelectTab("ledger")
	local savedModelFn = HuckLedger.Model
	HuckLedger.Model = function()
		return {
			filter = "session",
			detailCount = 0,
			sessionCount = 3,
			incomeCopper = 0,
			spendCopper = 0,
			netCopper = 0,
			sourceCount = 0,
			sources = {},
			details = {},
		}
	end
	HuckLedger.SetFilter("session")
	HuckLedger.Refresh()
	local lv = HuckLedger.views
	check(lv.emptyRetainedBtn:IsShown() == true, "Ledger empty session shows View Retained Sessions button")
	check(lv.scroll:IsShown() == false, "Ledger empty session hides scroll frame so it cannot occlude CTA")
	check(lv.emptyRetainedBtn:GetFrameLevel() > lv.scroll:GetFrameLevel(), "Ledger CTA button sits above scroll frame")
	check(HuckSelfCheck.Check(win).counts.occluded == 0, "Ledger empty session has zero occluded controls")
	HuckLedger.Model = savedModelFn
end)
end
end
