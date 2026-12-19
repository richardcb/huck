return function(H)
	local api = H.api
	local root = H.root
	local tests_dir = H.tests_dir
	local check = H.check
	local read_file = H.read_file
	local load_lua_folder = H.load_lua_folder
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon
	local tel_records = H.tel_records
	local latest = H.latest
	local selected_snapshot = H.selected_snapshot
	local telemetry_snapshot_count = H.telemetry_snapshot_count
	local history_count = H.history_count
	local rep_named = H.rep_named
	local matching_bank_cache = H.matching_bank_cache
	local open_bank = H.open_bank
	local close_bank = H.close_bank
	local find_price = H.find_price
	local recipe_named = H.recipe_named
	local click = H.click
	local is_ascii = H.is_ascii
	local pct_value = H.pct_value
	local validated_yield_table = H.validated_yield_table
	local find_named_row = H.find_named_row
	local same_rgb = H.same_rgb
	local find_advice = H.find_advice
	local listing_opts = H.listing_opts
	local sell_opts = H.sell_opts
	local advice_snapshot = H.advice_snapshot
	local material_prices = H.material_prices
	local drive_shots = H.drive_shots

local function skill_line(skillId, name, rank, maxRank, extra)
	local row = {
		isHeader = false,
		skillID = skillId,
		name = name,
		rank = rank,
		maxRank = maxRank,
		modifier = 0,
		tempPoints = 0,
		skillLineCategoryID = 9,
		parentSkillLineID = 0,
	}
	if type(extra) == "table" then
		for key, value in pairs(extra) do
			row[key] = value
		end
	end
	return row
end

local function progress_faction(progress, name)
	if type(progress) ~= "table" or type(progress.reputations) ~= "table" then
		return nil
	end
	return rep_named(progress.reputations.factions, name)
end

local function first_window_scale_op(frame)
	if type(frame) ~= "table" or type(frame.ops) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #frame.ops do
		if frame.ops[i].op == "scale" or frame.ops[i].op == "point" then
			return frame.ops[i]
		end
		i = i + 1
	end
	return nil
end

H.register("dashboard", "price_coverage_and_items", function()
	load_addon()
	api.install_auctionator()
	api.tradeSkillReady = true
	api.container[0][2] = {
		itemID = 7777,
		stackCount = 3,
		quality = 2,
		hyperlink = "item:7777",
		isBound = false,
	}
	api.container[0][3] = {
		itemID = 2589,
		stackCount = 5,
		quality = 1,
		hyperlink = "item:2589",
		isBound = false,
	}
	api.container[1] = {
		[1] = {
			itemID = 8888,
			stackCount = 4,
			quality = 1,
			hyperlink = "item:8888",
			isBound = nil,
		},
	}
	api.numSlots[1] = 4
	api.itemInfo[7777] = { name = "Dark Rune", quality = 2 }
	api.itemInfo[8888] = { name = "Mystery Cloth", quality = 1 }
	api.slash()
	HuckDB.bankCache = {
		name = "Richard",
		realm = "Everlook",
		items = {
			{
				bag = 6,
				bagName = "purchasedTab1",
				slot = 1,
				itemId = 6948,
				count = 1,
				quality = 1,
				link = "item:6948",
				bound = true,
			},
			{
				bag = 6,
				bagName = "purchasedTab1",
				slot = 2,
				itemId = 2589,
				count = 8,
				quality = 1,
				link = "item:2589",
				bound = false,
			},
		},
		bagSlotCounts = { purchasedTab1 = { bag = 6, numSlots = 4 } },
		purchasedTabIDs = { 6 },
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
	}
	api.slash()
	local snap = latest()
	check(find_price(snap.prices.items, 7777) ~= nil, "queried unpriced item still has a price row")
	check(find_price(snap.prices.items, 7777).unitPrice == nil, "queried unpriced item has no AH quote")
	check(find_price(snap.prices.items, 7777).vendorPrice == nil, "queried unpriced item has no vendor")
	check(find_price(snap.prices.items, 6218) ~= nil, "recipe product is on the price list")
	check(snap.priceCoverage.queriedNoPrice >= 1, "queried-no-price is counted")
	check(snap.priceCoverage.noQuote >= 1, "no-quote is counted")
	check(snap.wealth.bank.priced == 1, "bank linen is priced from auction; hearthstone has no verified sell value")
	check(snap.wealth.bank.value == 8 * 1234, "bank linen uses AH; hearthstone vendor zero does not add")

	local ranked = HuckItems.Rank(snap, { location = "all", binding = "unbound" })
	local names = {}
	local i = 1
	while i <= #ranked.ranked do
		names[ranked.ranked[i].name] = ranked.ranked[i]
		i = i + 1
	end
	check(names["Runed Copper Rod"] == nil, "recipe rows are excluded from owned rankings")
	check(names["Strange Dust"] == nil, "recipe reagents are excluded from owned rankings")
	check(names["Linen Cloth"] ~= nil, "owned linen is ranked")
	local bagLinen
	local bankLinen
	i = 1
	while i <= #ranked.ranked do
		local row = ranked.ranked[i]
		if row.itemId == 2589 and row.location == "bags" then
			bagLinen = row
		end
		if row.itemId == 2589 and row.location == "bank" then
			bankLinen = row
		end
		i = i + 1
	end
	check(bagLinen ~= nil, "bag linen is a separate row")
	check(bankLinen ~= nil, "bank linen is a separate row")
	check(bagLinen.count == 25, "bag linen stacks are summed")
	check(bankLinen.count == 8, "bank linen keeps its own quantity")
	check(bagLinen.stackValue == 25 * 1234, "bag linen stack value is unit times quantity")
	check(bankLinen.stackValue == 8 * 1234, "bank linen stack value is not merged with bags")
	check(bagLinen.itemId == bankLinen.itemId, "same id can exist in bags and bank")
	local dark
	i = 1
	while i <= #ranked.unpriced do
		if ranked.unpriced[i].itemId == 7777 then
			dark = ranked.unpriced[i]
		end
		i = i + 1
	end
	check(dark ~= nil, "queried unpriced item is listed")
	check(dark.unpricedReason == "queried_no_price", "queried unpriced reason")
	local mystery
	i = 1
	while i <= #ranked.ranked do
		if ranked.ranked[i].itemId == 8888 then
			mystery = ranked.ranked[i]
		end
		i = i + 1
	end
	check(mystery == nil, "unknown binding is not in the unbound AH ranking")
	local bothUnknown = HuckItems.Rank(snap, { location = "all", binding = "both" })
	local mysteryBoth
	i = 1
	while i <= #bothUnknown.unpriced do
		if bothUnknown.unpriced[i].itemId == 8888 then
			mysteryBoth = bothUnknown.unpriced[i]
		end
		i = i + 1
	end
	check(mysteryBoth ~= nil and mysteryBoth.bound == nil, "unknown binding is grouped separately")
	i = 1
	while i <= #bothUnknown.ranked do
		check(bothUnknown.ranked[i].itemId ~= 8888 or bothUnknown.ranked[i].bound ~= false, "unknown binding is not mixed into unbound groups")
		i = i + 1
	end

	local bound = HuckItems.Rank(snap, { location = "all", binding = "soulbound" })
	check(#bound.ranked >= 1, "soulbound view ranks vendor-valued bound items")
	local hearth
	i = 1
	while i <= #bound.ranked do
		if bound.ranked[i].itemId == 6948 then
			hearth = bound.ranked[i]
		end
		i = i + 1
	end
	check(hearth ~= nil, "hearthstone is in the soulbound view")
	check(hearth.stackValue == 0, "zero vendor price is valid and not treated as missing")
	check(hearth.displayUnit == 0, "soulbound unit is vendor zero")

	local both = HuckItems.Rank(snap, { location = "bags", binding = "both" })
	check(both.ranked[1].location == "bags", "bags filter keeps bag rows")
	i = 1
	while i <= #both.ranked do
		check(both.ranked[i].location == "bags", "bags filter excludes bank and gear")
		i = i + 1
	end

	api.auctionAges[2589] = nil
	api.serverTime = api.serverTime + (8 * 86400)
	local aged = HuckItems.Rank(snap, { location = "all", binding = "unbound", now = api.serverTime })
	check(aged.staleCount >= 1, "known age advances from capture time")
	local staleLinen
	i = 1
	while i <= #aged.stale do
		if aged.stale[i].itemId == 2589 then
			staleLinen = aged.stale[i]
		end
		i = i + 1
	end
	check(staleLinen ~= nil, "linen becomes stale after seven days")
	check(staleLinen.age ~= nil and staleLinen.age >= 7, "effective age is at least seven days")

	local linenPrice = find_price(snap.prices.items, 2589)
	if linenPrice then
		linenPrice.age = nil
	end
	local unknownAge = HuckItems.Rank(snap, { location = "all", binding = "unbound", now = api.serverTime })
	local sawUnknown = false
	i = 1
	while i <= #unknownAge.stale do
		if unknownAge.stale[i].ageState == "unknown" then
			sawUnknown = true
		end
		i = i + 1
	end
	check(sawUnknown or unknownAge.staleCount >= 1, "unknown age is a separate stale-panel state")

	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "fresh open is Overview")
	HuckFrame.itemsTab.scripts.OnClick(HuckFrame.itemsTab)
	check(HuckDashboard.ActiveTab() == "items", "Items tab is selectable")
	check(HuckItems.lastModel ~= nil, "Items tab built a model")
	check(HuckItems.lastModel.ranked[1] ~= nil, "Items tab shows top owned rows")
	HuckItems.SetBinding("soulbound")
	check(HuckItems.lastModel.binding == "soulbound", "soulbound is a filter")
	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "fresh open resets to Overview")
	check(HuckItems.binding == "unbound", "fresh open resets Items filters")
end)

H.register("dashboard", "items_live_auctionator_quotes", function()
	load_addon()
	api.install_auctionator()
	api.itemInfo[4306] = { name = "Silk Cloth", quality = 1 }
	api.numSlots[0] = 250
	api.container[0] = {}
	local i = 1
	while i <= 250 do
		local itemId = 20000 + i
		api.container[0][i] = {
			itemID = itemId,
			stackCount = 1,
			quality = 1,
			hyperlink = "item:" .. itemId,
			isBound = false,
		}
		i = i + 1
	end
	api.container[6][1] = {
		itemID = 4306,
		stackCount = 20,
		quality = 1,
		hyperlink = "item:4306",
		isBound = false,
	}
	open_bank()
	api.flush()
	check(find_price(latest().prices.items, 4306) ~= nil, "bank item is queried even after 250 bag IDs")
	check(find_price(latest().prices.items, 4306).unitPrice == nil, "pre-scan bank item has no AH quote")
	local before = HuckItems.Rank(latest(), { location = "bank", binding = "unbound" })
	local silk
	i = 1
	while i <= #before.ranked do
		if before.ranked[i].itemId == 4306 then
			silk = before.ranked[i]
		end
		i = i + 1
	end
	check(silk == nil, "bank item is not ranked without an AH quote")
	check(before.ahPriced == 0, "bank unbound AH-priced is 0 before the scan")
	api.auctionPrices[4306] = 318
	api.auctionAges[4306] = 0
	local after = HuckItems.Rank(latest(), { location = "bank", binding = "unbound" })
	silk = nil
	i = 1
	while i <= #after.ranked do
		if after.ranked[i].itemId == 4306 then
			silk = after.ranked[i]
		end
		i = i + 1
	end
	check(silk ~= nil, "bank item is ranked from the live Auctionator cache")
	check(silk ~= nil and silk.unitPrice == 318, "live unit price is the Auctionator quote")
	check(silk ~= nil and silk.stackValue == 318 * 20, "stack value is unit times count")
	check(silk ~= nil and silk.age == 0, "live price age is the Auctionator age")
	check(after.ahPriced >= 1, "AH-priced count includes the bank stack")
	local pricedRow = find_price(latest().prices.items, 4306)
	if pricedRow ~= nil then
		pricedRow.unitPrice = 318
		pricedRow.age = 10
	end
	local rescanned = HuckItems.Rank(latest(), { location = "bank", binding = "unbound" })
	silk = nil
	i = 1
	while i <= #rescanned.ranked do
		if rescanned.ranked[i].itemId == 4306 then
			silk = rescanned.ranked[i]
		end
		i = i + 1
	end
	check(silk ~= nil and silk.age == 0, "a later scan uses the live Auctionator age")
	check(silk ~= nil and silk.ageState ~= "stale", "a later scan is not kept stale from the snapshot age")
	api.slash("show")
	HuckItems.SetLocation("bank")
	HuckItems.SetBinding("unbound")
	api.auctionPrices[4306] = 400
	api.fire_auctionator("full_scan_complete")
	local model = HuckItems.lastModel
	silk = nil
	i = 1
	while model ~= nil and i <= #model.ranked do
		if model.ranked[i].itemId == 4306 then
			silk = model.ranked[i]
		end
		i = i + 1
	end
	check(silk ~= nil, "scan complete refreshes the Items tab")
	check(silk ~= nil and silk.unitPrice == 400, "scan complete picks up the new quote")
	HuckDashboard.SelectTab("overview")
	api.auctionPrices[4306] = 500
	HuckDashboard.SelectTab("items")
	model = HuckItems.lastModel
	check(model.location == "bank", "reopening Items keeps the bank filter")
	silk = nil
	i = 1
	while model ~= nil and i <= #model.ranked do
		if model.ranked[i].itemId == 4306 then
			silk = model.ranked[i]
		end
		i = i + 1
	end
	check(silk ~= nil and silk.unitPrice == 500, "reopening Items reads the current Auctionator cache")
end)

H.register("dashboard", "items_scroll_align_and_stale_empty", function()
	load_addon()
	api.slash("show")
	HuckFrame.itemsTab.scripts.OnClick(HuckFrame.itemsTab)
	local bags = { items = {} }
	local prices = { items = {}, cachedServerTime = api.serverTime or 1 }
	local expectTotal = 0
	local n = 1
	while n <= 12 do
		local itemId = 40000 + n
		bags.items[n] = { itemId = itemId, count = n, quality = 1, bound = false }
		prices.items[n] = { itemId = itemId, unitPrice = 1000 * n, age = 1 }
		expectTotal = expectTotal + (1000 * n * n)
		n = n + 1
	end
	HuckDB.latest = {
		character = {
			name = UnitName("player"),
			realm = GetRealmName(),
			normalizedRealm = GetNormalizedRealmName(),
		},
		bags = bags,
		prices = prices,
	}
	local ranked = HuckItems.Rank(HuckDB.latest, { location = "all", binding = "unbound" })
	check(ranked.shown == 12, "shown is the filtered row count, not a top-8 cap")
	check(#ranked.ranked == 12, "all priced filtered rows are ranked")
	check(ranked.topTotal == expectTotal, "filtered total sums every ranked row")
	check(ranked.staleCount == 0, "fresh prices are not stale")
	HuckItems.Refresh()
	local views = HuckItems.views
	check(views.scroll ~= nil, "items list uses a ScrollFrame")
	check(views.scroll:GetObjectType() == "ScrollFrame", "scroll widget is a native ScrollFrame")
	check(views.scroll:GetScrollChild() == views.scrollChild, "scroll child is attached")
	check(views.scroll.mouseWheelEnabled == true, "mouse wheel is enabled")
	check(views.slider.GetThumbTexture ~= nil and views.slider:GetThumbTexture() ~= nil, "slider has a draggable thumb texture")
	check(#views.rows >= 12, "row pool grows to every ranked item")
	check(views.rows[12].parent:IsShown() ~= false, "row 12 is reachable")
	local unitPoint = views.rows[1].unit.silverCoin.points[1]
	check(unitPoint[1] == "RIGHT", "unit money is right-aligned in its cell")
	check(unitPoint[2] == views.rows[1].unitCell, "unit money is anchored to the unit cell")
	local stackPoint = views.rows[1].stack.silverCoin.points[1]
	check(stackPoint[1] == "RIGHT", "stack money is right-aligned in its cell")
	check(stackPoint[2] == views.rows[1].stackCell, "stack money is anchored to the stack cell")
	local agePoint = views.rows[1].age.points[1]
	check(agePoint[1] == "RIGHT" and agePoint[3] == "RIGHT", "age is right-aligned in its cell")
	check(agePoint[2] == views.rows[1].ageCell, "age is anchored to the age cell")
	local grid = HuckItems.GRID
	check(grid.ageW >= 70, "age column is wide enough for 10d stale")
	check(grid.age + grid.ageW + grid.tablePad + grid.sliderW + 4 <= grid.tableW, "scrollbar sits in a gutter outside PRICE AGE")
	check(views.staleEmpty:GetText() == "None", "empty stale panel shows None")
	check(views.rows[1].whereChip ~= nil, "WHERE is a Bags/Bank chip")
	check(views.rows[1].whereChip.label:GetText() == "Bags", "All-filter first row is in Bags")
	check(views.rows[1].itemIcon.size == 20, "Items icons are 20px")
	check(views.rows[1].itemIcon.path ~= nil, "Items icons use a texture path, not a filled square")
	check(views.tableNote:GetText() == "Showing 12 of 12", "table footer is Showing N of N")
	check(string.find(views.tableNote:GetText() or "", "\194\183", 1, true) == nil, "Items footer has no middle-dot")
	check(string.find(views.unpricedTitle:GetText() or "", "\194\183", 1, true) == nil, "Unpriced title has no middle-dot")
	check(string.find(views.staleTitle:GetText() or "", "\194\183", 1, true) == nil, "Stale title has no middle-dot")
	check(string.find(views.pillStale.label:GetText() or "", ">=", 1, true) == nil, "stale chip uses \226\137\165 not >=")
	check(grid.item + grid.itemW <= grid.qty, "Item and Qty columns do not overlap")
	check(grid.qty + grid.qtyW <= grid.where, "Qty and Where columns do not overlap")
	check(grid.where + grid.whereW <= grid.unit, "Where and Unit columns do not overlap")
	check(grid.unit + grid.unitW <= grid.stack, "Unit and Stack columns do not overlap")
	check(grid.stack + grid.stackW <= grid.age, "Stack and Price age columns do not overlap")
	check(grid.age + grid.ageW <= grid.width, "Price age stays inside the 688 grid")
	check(HuckItems.ROW_H == 36, "Items rows are 36px")
	check(views.qtyHead:GetText() == "Qty", "column header is Qty")
	check(views.ageHead:GetText() == "Price age", "column header is Price age")
	local maxV
	_, maxV = views.slider:GetMinMaxValues()
	check(type(maxV) == "number" and maxV > 0, "slider range covers rows below the viewport")
	local before = views.scroll:GetVerticalScroll()
	views.scroll.scripts.OnMouseWheel(views.scroll, -1)
	check(views.scroll:GetVerticalScroll() > before, "mouse wheel scrolls the list")
	views.slider:SetValue(maxV)
	check(views.scroll:GetVerticalScroll() == maxV, "slider moves the scroll child")
end)

H.register("dashboard", "items_a3_chips_and_overflow", function()
	load_addon()
	api.slash("show")
	HuckFrame.itemsTab.scripts.OnClick(HuckFrame.itemsTab)
	local bags = { items = {} }
	local i = 1
	while i <= 8 do
		bags.items[i] = { itemId = 50000 + i, count = i, quality = 1, bound = false }
		i = i + 1
	end
	HuckDB.latest = {
		character = {
			name = UnitName("player"),
			realm = GetRealmName(),
			normalizedRealm = GetNormalizedRealmName(),
		},
		bags = bags,
		prices = { items = {}, cachedServerTime = api.serverTime or 1 },
	}
	HuckItems.Refresh()
	local views = HuckItems.views
	local model = HuckItems.lastModel
	check(model.unpricedCount == 8, "eight unpriced stacks")
	check(views.unpricedRows[1].pill.label:GetText() == "lookup cap (250)", "unpriced reason is a pill")
	check(views.unpricedMore:GetText() == "+4 more", "overflow chip counts hidden unpriced rows")
	check(views.showAllLabel:GetText() == "show all", "show all chip is visible when rows overflow")
	check(views.unpricedRows[5] == nil or views.unpricedRows[5].parent:IsShown() ~= true, "fifth unpriced row is hidden until show all")
	check(views.unpricedCard:GetHeight() == HuckItems.SIDE_CARD_H, "Unpriced card stays 210px")
	check(views.unpricedScroll:GetHeight() == HuckItems.SIDE_VIEW_H, "unpriced viewport is four rows")
	check(34 + views.unpricedScroll:GetHeight() + 32 <= views.unpricedCard:GetHeight(), "unpriced viewport ends above the show-all chip")
	HuckItems.ToggleShowAll()
	check(views.unpricedRows[5].parent:IsShown() ~= false, "show all reveals extra unpriced rows")
	check(views.unpricedRows[8].parent:IsShown() ~= false, "show all paints every unpriced row, not a 6-row cap")
	check(views.unpricedChild:GetHeight() == 8 * HuckItems.SIDE_ROW_H, "show all grows the scroll child to every unpriced row")
	check(views.unpricedCard:GetHeight() == HuckItems.SIDE_CARD_H, "show all does not grow the 210px card")
	local row5Point = views.unpricedRows[5].parent.points[1]
	check(row5Point[2] == views.unpricedChild, "fifth unpriced row is inside the scroll child")
	check(row5Point[5] <= -HuckItems.SIDE_VIEW_H, "fifth row starts at or below the four-row viewport")
	check(views.showAllLabel:GetText() == "show less", "show all toggles to show less")
	check(views.unpricedMore:GetText() == "", "expanded list does not keep a leftover +N more count")
	HuckItems.ToggleShowAll()
	check(views.showAllLabel:GetText() == "show all", "second click collapses back to show all")
	check(views.unpricedRows[8].parent:IsShown() ~= true, "rows beyond the four-row viewport hide again")
	check(views.pillAh ~= nil and views.pillAh.dot ~= nil, "AH-priced status is a chip with a dot")
	check(views.pillUnpriced.label:GetText() == "8 unpriced", "unpriced status chip shows the count")
	check(string.find(views.staleTitle:GetText() or "", "\226\137\165", 1, true) ~= nil, "stale card title uses \226\137\165")
end)

H.register("dashboard", "slash_alias_and_hint", function()
	load_addon()
	check(SLASH_HUCK1 == "/huck", "SLASH_HUCK1 is /huck")
	check(SLASH_HUCK2 == "/fc", "SLASH_HUCK2 is /fc when free")

	load_lua_folder("Huck", "HuckDB", function()
		_G.SLASH_OTHER1 = "/FC"
	end)
	check(SLASH_HUCK1 == "/huck", "SLASH_HUCK1 still /huck when /fc is taken")
	check(SLASH_HUCK2 == nil, "SLASH_HUCK2 is nil when /fc is taken")

	load_addon()
	api.messages = {}
	api.fire("PLAYER_LOGIN")
	check(
		api.messages[1]
			== "Huck: no saved data yet. If you used ForeverCompanion, quit WoW and run the migration in the README.",
		"empty DB prints migration hint"
	)
	api.messages = {}
	api.fire("PLAYER_LOGIN")
	check(#api.messages == 0, "migration hint prints once per session")
end)

H.register("dashboard", "slash_commands", function()
	load_addon()
	local before = history_count()
	api.slash("help")
	check(history_count() == before, "help does not write a snapshot")
	check(api.reloadCount == 0, "help does not reload")
	check(api.messages[1] == "Huck:", "help prints a header")
	check(api.messages[2] == "  /huck          snapshot and reload to save data", "help lists /huck")
	check(api.messages[3] == "  /huck show     open the dashboard without a snapshot or reload", "help lists /huck show")
	check(api.messages[4] == "  /huck minimap  hide or restore the minimap button", "help lists /huck minimap")
	check(api.messages[5] == "  /huck panel    toggle the live panel (show|hide|reset|scale <80-120>)", "help lists /huck panel")
	check(api.messages[6] == "  /huck remind   toggle a chat hint after an Auctionator scan (off by default)", "help lists /huck remind")
	check(api.messages[7] == "  /huck help     this list", "help lists /huck help")
	check(api.messages[8] == "  /huck help dev  developer and self-check commands", "help lists /huck help dev")
	check(api.messages[9] == "  AH prices 7 days or older are stale. Unknown age is separate. Scan nudges are advice only.", "help lists stale threshold")
	check(api.messages[10] == "  Advice is on demand (open the tab or Recalculate). Recalculate requests the shared live refresh. It does not snapshot or reload.", "help lists advice on-demand")
	check(#api.messages == 10, "player help omits internal dev commands")

	api.messages = {}
	api.slash("help dev")
	check(history_count() == before, "help dev does not write a snapshot")
	check(api.reloadCount == 0, "help dev does not reload")
	check(api.messages[1] == "Huck (dev):", "help dev prints dev header")
	check(api.messages[2] == "  /huck shots    screenshot each tab for eval, then reload", "help dev lists /huck shots")
	check(api.messages[3] == "  /huck shots demo  same with bundled sample data (never exported)", "help dev lists /huck shots demo")
	check(api.messages[4] == "  /huck shots themes [demo]  screenshot every theme (full, settings, collapsed)", "help dev lists /huck shots themes")
	check(api.messages[5] == "  /huck shots theme <id> [demo]  screenshot one theme", "help dev lists /huck shots theme")
	check(api.messages[6] == "  /huck selfcheck  check the open Huck windows for overlapping or cut-off text", "help dev lists /huck selfcheck")
	check(api.messages[7] == "  /huck selfcheck all  the same for every tab", "help dev lists /huck selfcheck all")
	check(api.messages[8] == "  /huck selfcheck fonts  measure client font metrics for layout checks", "help dev lists /huck selfcheck fonts")
	check(api.messages[9] == "  /huck debug    texture wrap and 1024 support", "help dev lists /huck debug")
	check(api.messages[10] == "  /huck debug tooltip  which tooltip lookup returned nil", "help dev lists /huck debug tooltip")

	api.messages = {}
	api.slash("remind")
	check(HuckDB.remindAfterScan == true, "remind turns on")
	check(api.messages[1] == "Huck: Auctionator scan reminder on, but Auctionator is not loaded.", "remind without Auctionator")
	check(history_count() == before, "remind does not write a snapshot")
	check(api.reloadCount == 0, "remind does not reload")

	api.messages = {}
	api.slash("remind")
	check(HuckDB.remindAfterScan == false, "remind turns off")
	check(api.messages[1] == "Huck: Auctionator scan reminder off.", "remind off message")

	api.messages = {}
	api.slash("nope")
	check(api.messages[1] == "Unknown command. Type /huck help", "unknown command")
	check(history_count() == before, "unknown command does not write a snapshot")

	api.slash()
	check(latest().trigger == "slash", "empty /huck still writes slash")
	check(api.reloadCount == 1, "empty /huck reloads")
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "slash", "slash reload keeps the slash snapshot")

	load_addon()
	api.install_auctionator()
	api.slash("remind")
	check(HuckDB.remindAfterScan == true, "remind on with Auctionator")
	check(api.messages[1] == "Huck: Auctionator scan reminder on. Chat will suggest /huck after a full scan.", "remind on message")
	check(#api.auctionatorListeners == 1, "remind registers the Auctionator listener")
	api.messages = {}
	api.fire_auctionator("full_scan_complete")
	check(api.messages[1] == "Huck: Auctionator scan finished. Type /huck to save a fresh snapshot.", "scan remind prints")

	api.slash("remind")
	api.messages = {}
	api.fire_auctionator("full_scan_complete")
	check(#api.messages == 0, "scan remind is silent when off")

	load_addon()
	api.install_auctionator()
	api.fire_auctionator("full_scan_complete")
	check(#api.messages == 0, "scan remind is off by default")
end)

H.register("dashboard", "dashboard_commands_and_overview", function()
	load_addon()
	local beforeHistory = history_count()
	local beforeReload = api.reloadCount
	check(HuckMinimapButton ~= nil, "minimap button exists")
	check(HuckMinimapButton:GetParent() == Minimap, "minimap button is parented to Minimap")
	check(HuckMinimapButton:GetWidth() == 32, "minimap button is 32px")
	check(HuckMinimapButton:IsShown() == true, "minimap button is shown by default")
	check(HuckFrame ~= nil, "dashboard window exists")
	check(HuckFrame:GetWidth() == 960, "window is 960px wide")
	check(HuckFrame:IsShown() == false, "window starts hidden")
	check(type(HuckDB.ui) == "table", "ui preferences exist")
	check(HuckDB.ui.minimapHidden ~= true, "minimap is shown by default")

	api.slash("show")
	check(HuckFrame:IsShown() == true, "/huck show opens the window")
	check(history_count() == beforeHistory, "/huck show does not write a snapshot")
	check(api.reloadCount == beforeReload, "/huck show does not reload")
	check(HuckOverview.soulboundView == false, "fresh open is not soulbound view")
	local model = HuckOverview.lastModel
	check(type(model) == "table", "overview built a model")
	check(model.goldRateReason == "zero_duration" or model.goldPerHourCopper == nil, "zero duration has no gold rate")
	check(model.xpPerHour == nil, "zero duration has no xp rate")
	check(model.sessionSeconds == 0 or model.sessionSeconds == nil, "fresh session time is zero")

	local n = #api.frames
	api.slash("show")
	check(HuckFrame:IsShown() == true, "/huck show keeps the window open")
	check(#api.frames == n, "second show does not allocate frames")
	check(history_count() == beforeHistory, "second show does not snapshot")

	api.inCombat = true
	HuckFrame:Hide()
	api.slash("show")
	check(HuckFrame:IsShown() == true, "show works in combat")
	check(api.reloadCount == beforeReload, "show in combat does not reload")
	api.inCombat = false

	click(HuckMinimapButton)
	check(HuckFrame:IsShown() == false, "minimap click closes the window")
	click(HuckMinimapButton)
	check(HuckFrame:IsShown() == true, "minimap click opens the window")
	check(history_count() == beforeHistory, "minimap toggle does not snapshot")
	check(api.reloadCount == beforeReload, "minimap toggle does not reload")

	HuckFrame:Hide()
	check(HuckFrame:IsShown() == false, "close hides the window")
	local special = false
	local s = 1
	while s <= #UISpecialFrames do
		if UISpecialFrames[s] == "HuckFrame" then
			special = true
		end
		s = s + 1
	end
	check(special ~= true, "window is not in UISpecialFrames")

	api.slash("show")
	HuckFrame:ClearAllPoints()
	HuckFrame:SetPoint("CENTER", UIParent, "CENTER", 40, -25)
	HuckFrame.scripts.OnDragStop(HuckFrame)
	check(HuckDB.ui.windowPoint == "TOPLEFT", "drag saves the visible top-left point")
	check(HuckDB.ui.windowX == HuckFrame:GetLeft(), "saved window x is the visible left")
	check(HuckDB.ui.windowY == HuckFrame:GetTop(), "saved window y is the visible top")
	HuckFrame:Hide()

	api.messages = {}
	api.slash("minimap")
	check(HuckDB.ui.minimapHidden == true, "minimap hide preference")
	check(HuckMinimapButton:IsShown() == false, "minimap button hides")
	check(api.messages[1] == "Huck: minimap button hidden. Type /huck minimap to restore it.", "hide message")
	check(history_count() == beforeHistory, "minimap command does not snapshot")
	api.slash("show")
	check(HuckFrame:IsShown() == true, "show still works with hidden minimap")
	api.messages = {}
	api.slash("minimap")
	check(HuckMinimapButton:IsShown() == true, "minimap button restores")
	check(api.messages[1] == "Huck: minimap button restored.", "restore message")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.now = 3600
	api.money = 12345 + 3600
	api.fire("PLAYER_MONEY")
	local exported = HuckTelemetry.ExportCheckpoint(latest().character, latest().client)
	api.slash("show")
	check(api.reloadCount == 0, "show after a snapshot does not reload")
	check(latest().trigger == "login", "show does not replace the login snapshot")
	model = HuckOverview.lastModel
	check(model.sessionSeconds == exported.sessionSeconds, "overview session time matches lua export")
	check(model.netCashCopper == exported.netCashCopper, "overview cash change matches lua export")
	check(model.goldPerHourCopper == exported.goldPerHourCopper, "overview gold/hr matches lua export")
	check(model.xpPerHour == exported.xpPerHour, "overview xp/hr matches lua export")
	check(model.moneyCopper == exported.moneyCopper, "overview cash matches lua export")
	check(type(latest().wealth) == "table", "login snapshot has wealth")
	check(model.bagsValue == latest().wealth.bags.value, "bags value matches snapshot wealth")
	check(model.bankValue == latest().wealth.bank.value, "bank value matches snapshot wealth")
	check(model.gearValue == latest().wealth.equipment.value, "gear value matches snapshot wealth")
	check(model.boundValue == latest().wealth.boundValue, "soulbound is the snapshot subtotal")
	check(model.total == exported.moneyCopper + latest().wealth.itemsValue, "net worth is live cash plus item values")
	check(model.boundValue <= model.itemsValue, "soulbound is not an extra additive component")
	check(string.find(model.characterChip, "Lv 22", 1, true) ~= nil, "character chip has level")
	check(string.find(model.characterChip, "Forever", 1, true) ~= nil, "character chip names the client")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local peek = HuckTelemetry.Peek()
	check(peek ~= nil, "peek returns the open session before settle")
	check(peek.goldPerHourCopper == nil, "peek omits zero-duration rates")
	api.now = 10
	local peeked = HuckTelemetry.Peek()
	check(peeked.sessionSeconds == 10, "peek ticks session time")
	check(peek.sequence == peeked.sequence, "peek does not bump sequence")
	api.flush()
	check(latest() ~= nil, "settle still writes a snapshot")

	load_addon()
	api.secrets[api.money] = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.cashIncomplete == true, "missing cash is incomplete")
	check(model.totalIncomplete == true, "missing cash makes net worth incomplete")
	check(model.goldPerHourCopper == nil, "missing cash baseline omits gold/hr")
	check(model.goldRateReason == "invalid_baseline" or model.goldRateReason == "zero_duration", "missing cash has a rate reason")

	load_addon()
	api.xpMax = 0
	api.xp = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.now = 3600
	api.fire("PLAYER_XP_UPDATE")
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.xpPerHour == nil, "capped xp omits xp/hr")
	check(model.xpRateReason == "xp_not_meaningful", "capped xp reason is xp not meaningful")

	load_addon()
	api.auctionator = nil
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.pricesMissing == true, "no Auctionator means no prices")
	check(type(model.unpriced) == "number" and model.unpriced > 0, "unpriced items are counted")
	check(model.bagsValue == 0 or model.unpriced > 0, "missing prices are unvalued, not a zero worth claim")
	HuckOverview.SetSoulboundView(true)
	check(HuckOverview.lastModel.soulboundView == true, "soulbound view is a filter")
	check(HuckOverview.views.cashMoney.plain == "not bound", "soulbound cash is not bound, not incomplete")
	check(HuckOverview.views.cashMoney.gold:GetText() == "not bound", "soulbound cash paints not bound")
	api.slash("show")
	check(HuckOverview.soulboundView == false, "fresh open resets soulbound view")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local richard = latest().character
	local richardClient = latest().client
	local beforePeek = HuckTelemetry.ExportCheckpoint(richard, richardClient)
	check(beforePeek ~= nil, "richard has an open session")
	api.name = "Nobody"
	api.guid = "Player-1-00000099"
	api.now = 45
	local nobodyPeek = HuckTelemetry.Peek()
	check(nobodyPeek == nil, "peek does not return another character's session")
	api.name = "Richard"
	api.guid = "Player-1-00000001"
	local afterPeek = HuckTelemetry.ExportCheckpoint(richard, richardClient)
	check(afterPeek.sessionSeconds == beforePeek.sessionSeconds, "peek of a missing character does not tick another stream")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local liveWealth = latest().wealth.total
	local colliding = {
		session = {
			sessionId = latest().session.sessionId,
			character = { kind = "fallback", token = "Everlook-Nobody-pvp" },
		},
		wealth = {
			gold = 1,
			total = 999999999,
		},
	}
	table.insert(HuckDB.history, 1, colliding)
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.netWorthChange == model.total - liveWealth, "net-worth change ignores another character with the same session id")

	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(latest().wealth.bags.value > 0 or latest().wealth.equipment.value > 0, "login snapshot has item wealth")
	api.name = "Other"
	api.guid = "Player-1-00000002"
	api.slash("show")
	model = HuckOverview.lastModel
	check(string.find(model.characterChip, "Other", 1, true) ~= nil, "overview names the live character")
	check(model.bagsValue == 0, "overview does not show the previous character's bags")
	check(model.gearValue == 0, "overview does not show the previous character's gear")
	check(model.cashIncomplete == true, "overview does not reuse the previous character's cash")

	load_addon()
	api.slash("show")
	local shown = HuckFrame:IsShown()
	HuckMinimapButton.scripts.OnDragStart(HuckMinimapButton)
	HuckMinimapButton.scripts.OnDragStop(HuckMinimapButton)
	click(HuckMinimapButton)
	check(HuckFrame:IsShown() == shown, "minimap drag does not toggle the window")
	click(HuckMinimapButton)
	check(HuckFrame:IsShown() ~= shown, "minimap click still toggles after a drag")
end)

H.register("dashboard", "overview_soulbound_and_footer", function()
	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.now = 3600
	api.money = 12345 + 40000
	api.fire("PLAYER_MONEY")
	api.slash("show")
	local window = HuckFrame
	local views = HuckOverview.views
	check(window ~= nil and views ~= nil, "dashboard and overview views exist")
	if window == nil or views == nil then
		return
	end
	check(window.closeBtnText:GetText() == "x", "close uses ascii x")
	check(is_ascii(window.closeBtnText:GetText()), "close label is ascii")
	check(window.collapseBtnText ~= nil, "ticker keeps a collapse control")
	check(is_ascii(window.collapseBtnText:GetText()), "collapse label is ascii")
	local adviceText = views.adviceLink.label:GetText()
	local ledgerText = views.ledgerLink.label:GetText()
	check(type(adviceText) == "string" and string.find(adviceText, "->", 1, true) ~= nil, "advice link uses an ascii arrow")
	check(is_ascii(adviceText) and is_ascii(ledgerText), "quick link labels are ascii")

	check(window.footer ~= nil, "footer exists")
	check(window.footer:GetHeight() == 28, "footer is one line tall")
	check(window.footerThemeBtn ~= nil, "footer has a theme trigger button")
	check(window.footerCoverage == nil, "unvalued line is not a global footer")
	check(window.footerThemeBtn.parent == window.footer, "theme trigger is parented to the footer")
	check(window.footerScale ~= nil and window.footerScale.parent == window.footer, "scale indicator is parented to the footer")
	check(window.ageMoney ~= nil and window.ageInv ~= nil and window.ageBank ~= nil and window.agePrices ~= nil, "footer holds the data-age pills")
	check(window.content ~= nil, "content frame is stored")
	if window.content ~= nil then
		local bottom = window.content.points[2]
		check(type(bottom) == "table" and bottom[1] == "BOTTOMRIGHT", "content bottom is BOTTOMRIGHT")
		check(type(bottom) == "table" and bottom[5] == 30, "content leaves room for the one-line footer")
	end
	check(window:GetHeight() == 620, "window height matches PRD 15a landscape shell")
	check(window.tabBar ~= nil, "tab bar exists")
	check(window.tabBar:GetHeight() == 36, "tab bar matches PRD 15a bronze shell")

	local cashP = pct_value(views.cashPct:GetText())
	local bagsP = pct_value(views.bagsPct:GetText())
	local bankP = pct_value(views.bankPct:GetText())
	local gearP = pct_value(views.gearPct:GetText())
	local fullSum = (cashP or 0) + (bagsP or 0) + (bankP or 0) + (gearP or 0)
	check(fullSum >= 99 and fullSum <= 101, "full view percents add to about 100")
	local model = HuckOverview.lastModel
	check(type(model.total) == "number", "full view has a net worth")
	check(model.total == (model.moneyCopper or 0) + (model.itemsValue or 0), "full view net worth is cash plus items")

	HuckOverview.SetSoulboundView(true)
	model = HuckOverview.lastModel
	check(model.soulboundView == true, "soulbound view is on")
	check(views.brTitle:GetText() == "SOULBOUND BREAKDOWN", "soulbound relabels the breakdown")
	check((views.brHint:GetText() or "") == "", "soulbound justifying hint is not on-screen")
	check(views.cashMoney.plain == "not bound", "soulbound cash is labelled not bound")
	check(views.cashPct:GetText() == "n/a", "soulbound cash percent is n/a")
	check(views.cashAge:GetText() == "not bound", "soulbound cash age is not bound")
	check(views.barSegs[1]:IsShown() == false, "soulbound hides the cash bar segment")
	local sbBags = pct_value(views.bagsPct:GetText()) or 0
	local sbBank = pct_value(views.bankPct:GetText()) or 0
	local sbGear = pct_value(views.gearPct:GetText()) or 0
	if type(model.boundValue) == "number" and model.boundValue > 0 then
		local sbSum = sbBags + sbBank + sbGear
		check(sbSum >= 99 and sbSum <= 101, "soulbound bucket percents add to about 100")
	end
	check(views.bagsMoney.copper == (model.bagsBound or 0), "soulbound bags show the bound bucket")
	check(views.bankMoney.copper == (model.bankBound or 0), "soulbound bank show the bound bucket")
	check(views.gearMoney.copper == (model.gearBound or 0), "soulbound gear show the bound bucket")
	check(type(model.moneyCopper) == "number", "soulbound view keeps live cash in the model")
	check(model.total == model.moneyCopper + (model.itemsValue or 0), "soulbound view does not change net worth")

	HuckOverview.SetSoulboundView(false)
	check(views.brTitle:GetText() == "VALUE BREAKDOWN", "full view restores the breakdown title")
	check(views.cashPct:GetText() ~= "n/a", "full view restores cash percent")
end)

H.register("dashboard", "character_professions_and_recipes", function()
	load_addon()
	api.skills = {
		{ isHeader = true, name = "Professions" },
		skill_line(333, "Enchanting", 300, 300),
		skill_line(197, "Tailoring", 285, 300),
		{ isHeader = true, name = "Secondary Skills" },
		skill_line(129, "First Aid", 300, 300),
		skill_line(185, "Cooking", 225, 300),
		skill_line(356, "Fishing", 1, 300),
		{ isHeader = true, name = "Abilities" },
		skill_line(633, "Lockpicking", 75, 300),
		skill_line(95, "Defence", 100, 300, { skillLineCategoryID = 6 }),
	}
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local grouped = HuckCharacter.Summarize(latest().skills, latest().recipes)
	check(#grouped.primary == 2, "two primary professions")
	check(grouped.primary[1].name == "Enchanting", "enchanting stays first")
	check(grouped.primary[1].group == "primary", "enchanting is primary")
	check(grouped.primary[2].name == "Tailoring", "tailoring is primary")
	check(#grouped.secondary == 3, "three secondary professions")
	check(grouped.secondary[1].name == "First Aid", "first aid is secondary")
	check(grouped.secondary[3].name == "Fishing", "fishing is secondary")
	check(grouped.unscanned == 5, "closed windows are unscanned")
	check(latest().professions.recipeCount == grouped.recipeCount, "snapshot professions match lua summarize")
	check(latest().professions.unscanned == grouped.unscanned, "snapshot unscanned matches lua")
	local lockpicking = false
	local i = 1
	while i <= #grouped.primary do
		if grouped.primary[i].skillId == 633 then
			lockpicking = true
		end
		i = i + 1
	end
	i = 1
	while i <= #grouped.secondary do
		if grouped.secondary[i].skillId == 633 or grouped.secondary[i].name == "Defence" then
			lockpicking = true
		end
		i = i + 1
	end
	check(lockpicking == false, "lockpicking and defence are not professions")

	local incomplete = HuckCharacter.Summarize({
		{ name = "Enchanting", skillId = 333 },
	}, { items = {} })
	check(incomplete.primary[1].incomplete == true, "missing rank is incomplete")
	check(incomplete.primary[1].rank == nil, "missing rank is omitted")
	local namedOnly = HuckCharacter.Summarize({
		{ name = "Cooking", rank = 1, maxRank = 75 },
	}, { items = {} })
	check(#namedOnly.secondary == 1, "name fallback groups cooking as secondary")
	check(namedOnly.secondary[1].incomplete == true, "missing skill id is incomplete")

	api.tradeSkillReady = true
	api.profession = { professionName = "Enchanting", professionID = 333 }
	api.fire("TRADE_SKILL_SHOW")
	api.flush()
	check(latest().recipes.scanned == true, "enchanting scan is live")
	check(type(latest().recipes.scans) == "table", "live scan writes per-profession scans")
	check(latest().recipes.scans[1].profession == "Enchanting", "scan row names enchanting")
	check(latest().recipes.scans[1].professionId == 333, "scan row stores profession id")
	check(latest().professions.primary[1].scanned == true, "enchanting becomes scanned")
	check(latest().professions.primary[1].recipeCount == 2, "enchanting recipe count is from lua")
	check(latest().professions.primary[2].scanned ~= true, "unopened tailoring stays unscanned")
	check(HuckDB.recipeCache.scans[1].recipeCount == 2, "recipe cache stores scan counts")

	api.profession = { professionName = "Poisons", professionID = 40, isPrimaryProfession = false }
	api.recipes = {
		{ recipeID = 3420, name = "Crippling Poison", learned = true },
		{ recipeID = 5763, name = "Mind-numbing Poison", learned = true },
	}
	api.fire("TRADE_SKILL_CLOSE")
	api.fire("TRADE_SKILL_SHOW")
	api.flush()
	check(recipe_named(latest().recipes.items, "Runed Copper Rod") ~= nil, "later poison scan keeps enchanting")
	check(latest().professions.otherRecipeCount == 2, "poisons count as other recipes")
	check(latest().professions.recipeCount == 2, "profession recipeCount ignores poisons")

	api.profession = { professionName = "Fishing", professionID = 356 }
	api.recipes = {}
	api.fire("TRADE_SKILL_CLOSE")
	api.fire("TRADE_SKILL_SHOW")
	api.flush()
	local fishing
	i = 1
	while i <= #latest().professions.secondary do
		if latest().professions.secondary[i].skillId == 356 then
			fishing = latest().professions.secondary[i]
		end
		i = i + 1
	end
	check(fishing ~= nil and fishing.scanned == true, "empty fishing scan marks the profession scanned")
	check(fishing.recipeCount == 0, "fishing stays at zero recipes")
	check(recipe_named(latest().recipes.items, "Runed Copper Rod") ~= nil, "empty fishing scan keeps enchanting recipes")

	api.fire("TRADE_SKILL_CLOSE")
	api.tradeSkillReady = false
	api.slash()
	check(latest().recipes.fromCache == true, "closed slash uses the recipe cache")
	check(latest().professions.primary[1].scanned == true, "cached enchanting stays scanned")
	check(type(latest().recipes.scans) == "table" and #latest().recipes.scans >= 2, "cached scans survive close")

	local beforeHistory = history_count()
	local beforeReload = api.reloadCount
	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "show still opens Overview")
	click(HuckFrame.characterTab)
	check(HuckDashboard.ActiveTab() == "character", "character tab selects Character")
	check(history_count() == beforeHistory, "character tab does not snapshot")
	check(api.reloadCount == beforeReload, "character tab does not reload")
	local model = HuckCharacter.lastModel
	check(type(model) == "table", "character tab built a model")
	check(#model.primary == 2, "character tab uses exported primary professions")
	check(model.primary[1].recipeCount == latest().professions.primary[1].recipeCount, "character tab does not recount recipes")
	check(#model.rows >= 2, "learned recipes are grouped for display")
	HuckCharacter.SetFilter("copper")
	check(#HuckCharacter.lastModel.recipes == 1, "recipe filter is case-insensitive substring")
	check(HuckCharacter.lastModel.recipes[1].name == "Runed Copper Rod", "filter keeps matching recipes")
	HuckCharacter.SetFilter("")
	HuckCharacter.Select("id:333")
	check(HuckCharacter.lastModel.selectedKey == "id:333", "selecting enchanting filters the list")
	check(#HuckCharacter.lastModel.recipes == 2, "selected profession hides poisons")
	HuckCharacter.Select("id:333")
	check(HuckCharacter.lastModel.selectedKey == nil, "clicking the same profession clears the selection")
	check(#HuckCharacter.views.recipeRows == HuckCharacter.RECIPE_VIEW_ROWS, "recipe rows are a fixed pool")
	local pooled = #HuckCharacter.views.recipeRows
	HuckCharacter.Refresh()
	check(#HuckCharacter.views.recipeRows == pooled, "refresh reuses the recipe row pool")
	local professionRows = #HuckCharacter.views.primaryRows + #HuckCharacter.views.secondaryRows
	check(professionRows <= HuckCharacter.MAX_PROFESSION_ROWS, "profession rows stay bounded")
	api.slash("show")
	check(#HuckCharacter.views.recipeRows == pooled, "second show does not grow the recipe pool")
	check(HuckDashboard.ActiveTab() == "overview", "fresh open resets to Overview")
	check(HuckCharacter.filterText == "", "fresh open clears the recipe filter")
	check(HuckCharacter.selectedKey == nil, "fresh open clears profession selection")

	local many = {}
	local n = 1
	while n <= 25 do
		many[n] = {
			recipeId = 9000 + n,
			spellId = 9000 + n,
			name = string.format("Recipe %02d", n),
			profession = "Enchanting",
			professionId = 333,
		}
		n = n + 1
	end
	HuckDB.latest.recipes.items = many
	HuckDB.latest.professions = HuckCharacter.Summarize(
		HuckDB.latest.skills,
		HuckDB.latest.recipes
	)
	HuckCharacter.filterText = ""
	HuckCharacter.selectedKey = nil
	HuckCharacter.scrollOffset = 0
	HuckCharacter.Select("id:333")
	check(HuckCharacter.lastModel.selectedKey == "id:333", "overflow recipe test selects enchanting")
	local rowCount = #HuckCharacter.lastModel.rows
	check(rowCount > HuckCharacter.RECIPE_VIEW_ROWS, "recipe list is longer than the visible pool")
	local views = HuckCharacter.views
	local _, maxV = views.slider:GetMinMaxValues()
	local expectedMax = (rowCount - HuckCharacter.RECIPE_VIEW_ROWS) * HuckCharacter.RECIPE_ROW_H
	check(maxV == expectedMax, "slider max is based on the row pool, not the viewport height")
	check(views.slider:IsShown() ~= false, "slider is shown when recipes overflow the pool")
	local lastName = HuckCharacter.lastModel.rows[rowCount].name
	check(views.recipeRows[HuckCharacter.RECIPE_VIEW_ROWS].name:GetText() ~= lastName, "unscrolled pool does not show the last recipe")
	views.scroll.scripts.OnMouseWheel(views.scroll, -1)
	check(HuckCharacter.scrollOffset == HuckCharacter.RECIPE_ROW_H, "mouse wheel moves one recipe row")
	views.slider:SetValue(maxV)
	check(HuckCharacter.scrollOffset == maxV, "slider reaches the last recipe window")
	local seenLast = false
	local ri = 1
	while ri <= #views.recipeRows do
		local row = views.recipeRows[ri]
		if row.parent:IsShown() ~= false and row.name:GetText() == lastName then
			seenLast = true
		end
		ri = ri + 1
	end
	check(seenLast, "slider and wheel can reach the last recipe row")

	load_addon()
	api.skills = {
		skill_line(333, "Enchanting", 1, 75),
	}
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDB.recipeCache = {
		name = "Richard",
		realm = "Everlook",
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = 2,
		items = {
			{ recipeId = 7418, spellId = 7418, name = "Enchant Bracer - Minor Health", profession = "Enchanting", professionId = 333 },
		},
	}
	api.slash()
	check(latest().professions.primary[1].scanned == true, "legacy cache without scans still counts recipes as scanned")
	check(latest().professions.primary[1].cachedServerTime == 2, "legacy scanned profession uses recipes cache time")
	check(latest().professions.primary[1].recipeCount == 1, "legacy cache recipe count")

	load_addon()
	C_SkillInfo = nil
	api.slash()
	check(type(latest().professions) == "table", "missing skill APIs still export professions")
	check(#latest().professions.primary == 0, "missing skill APIs leave professions empty")
	api.slash("show")
	click(HuckFrame.characterTab)
	check(HuckCharacter.lastModel.apiMissing == true, "character tab records missing profession APIs")
end)

H.register("dashboard", "character_reputations_and_quests", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local progress = latest().characterProgress
	check(type(progress) == "table", "characterProgress is exported")
	check(progress.reputations.captured == #latest().reputations, "captured count matches reputations")
	check(progress.reputations.truncated == false, "default faction list is not truncated")
	local alliance = progress_faction(progress, "Alliance")
	check(alliance ~= nil and alliance.kind == "header", "grouping headers stay headers")
	check(alliance.barValid == false, "header without a band is not a valid bar")
	check(alliance.fill == 0, "header fill is zero")
	local city = progress_faction(progress, "City")
	check(city ~= nil and city.kind == "faction", "header with reputation is a faction row")
	check(city.barValid == true, "header with reputation keeps a valid band")
	check(city.current == 100, "city current is standing minus min")
	check(city.span == 3000, "city span is max minus min")
	local stormwind = progress_faction(progress, "Stormwind")
	check(stormwind ~= nil, "stormwind is in derived factions")
	check(stormwind.standing == 3000, "derived standing matches capture")
	check(stormwind.current == 0, "stormwind is at the bottom of friendly")
	check(stormwind.span == 6000, "stormwind band is 6000")
	check(stormwind.barValid == true, "zero fill can still be a valid bar")
	check(stormwind.fill == 0, "zero current is zero fill")
	check(stormwind.standingLabel == "Friendly", "standing label is copied")
	local ironforge = progress_faction(progress, "Ironforge")
	check(ironforge.current == 100, "ironforge current is standing minus min")
	check(ironforge.fill == (100 / 6000), "fill is computed once in lua")
	check(progress.quests.activeCount == 1, "one log quest")
	check(progress.quests.questLog[1].complete == true, "complete quest is flagged")
	check(progress.quests.questLog[1].barValid == true, "complete quest keeps a bar")
	check(progress.quests.questLog[1].fill == 1, "complete quest fill is 1")
	check(progress.quests.questLog[1].have == 1, "complete quest keeps have")
	check(progress.quests.questLog[1].need == 1, "complete quest keeps need")
	check(progress.quests.completedCount == 3, "completed count matches capture")
	check(progress.quests.storedCount == 3, "stored count matches ids")
	check(progress.quests.missingCompleted == false, "completed section is present")

	local zero = HuckCharacter.SummarizeProgress({
		{ name = "NoBand", standing = 12, min = 10, max = 10, isHeader = false },
		{ name = "MissingMax", standing = 12, min = 0, isHeader = false },
		{ name = "Header", isHeader = true, isHeaderWithRep = false, standing = 0, min = 0, max = 0 },
	}, {
		{ title = "No objectives", questId = 1, isComplete = false, objectives = {} },
		{ title = "Need zero", questId = 2, isComplete = false, objectives = { { text = "Nothing", have = 0, need = 0 } } },
		{ title = "Missing need", questId = 3, isComplete = false, objectives = { { text = "Vague", have = 1 } } },
		{ title = "Failed quest", questId = 4, isFailed = true, isComplete = false, objectives = { { text = "Kill", have = 2, need = 5 } } },
		{ title = "Done", questId = 5, isComplete = true, objectives = {} },
	}, nil)
	check(zero.reputations.factions[1].barValid == false, "equal min and max is a zero-width bar")
	check(zero.reputations.factions[1].fill == 0, "zero-width fill is 0")
	check(zero.reputations.factions[2].barValid == false, "missing max is a zero-width bar")
	check(zero.reputations.factions[3].kind == "header", "summarize keeps header rows")
	check(zero.quests.questLog[1].progressHidden == true, "missing objectives hide progress")
	check(zero.quests.questLog[1].barValid == false, "missing objectives are not a valid bar")
	check(zero.quests.questLog[2].progressHidden == true, "need of zero hides progress")
	check(zero.quests.questLog[3].progressHidden == true, "missing need hides progress")
	check(zero.quests.questLog[4].failed == true, "failed quests stay failed")
	check(zero.quests.questLog[4].barValid == true, "failed quests with need still have a bar")
	check(zero.quests.questLog[4].have == 2, "failed quest keeps have")
	check(zero.quests.questLog[5].complete == true, "completed quest without objectives is complete")
	check(zero.quests.questLog[5].barValid == true, "completed quest without objectives still gets a full bar")
	check(zero.quests.questLog[5].fill == 1, "completed quest fill is 1")
	check(zero.quests.missingCompleted == true, "missing completedQuests is flagged")
	check(zero.quests.completedCount == nil, "missing completedQuests omits the count")

	load_addon()
	local ids = {}
	local n = 1
	while n <= 4001 do
		ids[n] = n
		n = n + 1
	end
	api.completedQuestIDs = ids
	api.slash()
	check(latest().characterProgress.quests.truncated == true, "4001 ids mark truncation")
	check(latest().characterProgress.quests.completedCount == 4001, "completed count stays uncapped")
	check(latest().characterProgress.quests.storedCount == 4000, "stored count is the 4000-id cap")
	check(latest().characterProgress.quests.cap == 4000, "quest cap is 4000")

	load_addon()
	local factions = {}
	n = 1
	while n <= 401 do
		factions[n] = {
			isHeader = false,
			isHeaderWithRep = false,
			isCollapsed = false,
			factionID = n,
			name = "Faction " .. tostring(n),
			reaction = 4,
			currentStanding = n,
			currentReactionThreshold = 0,
			nextReactionThreshold = 3000,
		}
		n = n + 1
	end
	api.factions = factions
	api.slash()
	check(#latest().reputations == 400, "captured factions are capped at 400")
	check(latest().characterProgress.reputations.captured == 400, "derived captured is 400")
	check(latest().characterProgress.reputations.truncated == true, "400 factions mark truncation")
	check(#latest().characterProgress.reputations.factions == 400, "derived faction list is capped")
	check(latest().characterProgress.reputations.factions[400].name == "Faction 400", "cap keeps the first 400")

	load_addon()
	FACTION_STANDING_LABEL5 = nil
	FACTION_STANDING_LABEL4 = nil
	api.slash()
	local unlabeled = progress_faction(latest().characterProgress, "Stormwind")
	check(unlabeled.standingLabel == nil, "missing labels are omitted from derived rows")
	check(unlabeled.standing == 3000, "numeric standing remains when the label is missing")
	api.slash("show")
	click(HuckFrame.characterTab)
	HuckCharacter.Refresh()
	local views = HuckCharacter.views
	check(views.repRows[1] ~= nil, "reputation rows exist")
	local shownLabel
	local ri = 1
	while ri <= #views.repRows do
		local row = views.repRows[ri]
		if row.parent:IsShown() ~= false and row.name:GetText() == "Stormwind" then
			shownLabel = row.label:GetText()
		end
		ri = ri + 1
	end
	check(shownLabel == "3000", "dashboard shows numeric standing when labels are missing")

	load_addon()
	api.slash()
	check(api.factions[1].isCollapsed == true, "capture restores collapsed headers")
	api.slash("show")
	click(HuckFrame.characterTab)
	check(api.factions[1].isCollapsed == true, "character tab does not expand the faction panel")
	local model = HuckCharacter.lastModel
	local liveViews = HuckCharacter.views
	check(model.progress.reputations.factions[1].fill == latest().characterProgress.reputations.factions[1].fill, "character tab uses exported reputation fill")
	check(model.progress.quests.questLog[1].fill == latest().characterProgress.quests.questLog[1].fill, "character tab uses exported quest fill")
	check(#liveViews.repRows == HuckCharacter.REP_VIEW_ROWS, "reputation rows are a fixed pool")
	check(#liveViews.questRows == HuckCharacter.QUEST_VIEW_ROWS, "quest rows are a fixed pool")
	local pooledRep = #liveViews.repRows
	local pooledQuest = #liveViews.questRows
	HuckCharacter.Refresh()
	check(#HuckCharacter.views.repRows == pooledRep, "refresh reuses reputation rows")
	check(#HuckCharacter.views.questRows == pooledQuest, "refresh reuses quest rows")

	load_addon()
	C_Reputation = nil
	C_QuestLog = nil
	api.slash()
	check(type(latest().characterProgress) == "table", "missing APIs still export characterProgress")
	check(#latest().characterProgress.reputations.factions == 0, "missing reputation APIs leave factions empty")
	check(#latest().characterProgress.quests.questLog == 0, "missing quest APIs leave the log empty")
	check(latest().characterProgress.quests.missingCompleted == true, "missing quest APIs omit completed ids")
	api.slash("show")
	click(HuckFrame.characterTab)
	check(HuckCharacter.lastModel.reputationApiMissing == true, "character tab records missing reputation APIs")
	check(HuckCharacter.lastModel.questApiMissing == true, "character tab records missing quest APIs")
end)

H.register("dashboard", "character_data_fix", function()
	load_addon()
	local fixture = dofile(tests_dir .. "/fixtures/spaced-realm.lua")
	api.realm = "CAMWOW AU1 Realm 2 PvP"
	api.normalizedRealm = "CAMWOWAU1Realm2PvP"
	api.unitRealm = "CAMWOW AU1 Realm 2 PvP"

	local live = HuckIdentity.Live()
	check(type(live.realm) == "string" and string.find(live.realm, " ", 1, true) ~= nil, "live realm keeps spaces from GetRealmName")
	check(live.normalizedRealm == "CAMWOWAU1Realm2PvP", "live normalized realm has no spaces")
	check(HuckIdentity.Same(fixture.character, live) == true, "matcher treats spaced GetRealmName as the normalized realm")
	check(
		HuckIdentity.Same(fixture.character, { name = "Richard", realm = "CAMWOWAU1Realm2PvP" }) == true,
		"matcher matches saved realm to a live normalizedRealm"
	)
	check(
		HuckIdentity.Same(fixture.character, { name = "Richard", normalizedRealm = "CAMWOWAU1Realm2PvP" }) == true,
		"matcher matches on normalizedRealm alone"
	)
	check(
		HuckIdentity.Same(fixture.character, { name = "Richard", unitRealm = "CAMWOW AU1 Realm 2 PvP" }) == true,
		"matcher matches on unitRealm with spaces"
	)
	check(
		HuckIdentity.Same(fixture.character, { name = "Richard", realm = "Everlook" }) ~= true,
		"matcher rejects a different realm"
	)

	HuckDB.latest = fixture
	local model = HuckCharacter.Model()
	check(model.missingSnapshot ~= true, "Character keeps the snapshot when normalized realm omits spaces")
	check(#model.primary == 2, "duplicate profession skill lines collapse to two")
	check(model.primary[1].name == "Enchanting", "Enchanting is kept once")
	check(model.primary[1].skillId == 2940, "Enchanting keeps the higher skill id")
	check(model.primary[1].recipeCount == 4, "dedupe keeps the scanned recipe count")
	check(model.primary[2].name == "Skinning", "Skinning is kept once")
	check(model.primary[2].skillId == 2947, "Skinning keeps the higher skill id")
	check(#model.factions == 12, "Character shows 12 reputations")
	check(#model.questLog == 31, "Character shows 31 quests")

	local grouped = HuckCharacter.Summarize(fixture.skills)
	check(#grouped.primary == 2, "Summarize also dedupes Enchanting and Skinning")
	check(grouped.primary[1].skillId == 2940, "Summarize keeps Enchanting 2940")
	check(grouped.primary[2].skillId == 2947, "Summarize keeps Skinning 2947")

	api.slash("show")
	check(HuckOverview.chartRange == "all", "Overview chart opens on All")
	click(HuckFrame.characterTab)
	check(#HuckCharacter.lastModel.primary == 2, "Character tab paints one Enchanting and one Skinning")

	local items = HuckItems.Rank(fixture, { location = "all", binding = "unbound", now = 1700000000 })
	check(items.unpricedCount == #items.unpriced, "Unpriced heading matches the Unpriced list")
	check(items.unpricedCount == 0, "Unpriced follows the unbound filter")
	local sawHearth = false
	local sawGear = false
	local sawLinenUnpriced = false
	local i = 1
	while i <= #items.unpriced do
		if items.unpriced[i].itemId == 6948 then
			sawHearth = true
		end
		if items.unpriced[i].itemId == 11111 then
			sawGear = true
		end
		if items.unpriced[i].itemId == 2589 then
			sawLinenUnpriced = true
		end
		i = i + 1
	end
	check(sawHearth ~= true, "Unpriced omits the bound hearthstone in the unbound filter")
	check(sawGear ~= true, "Unpriced omits bound gear in the unbound filter")
	check(sawLinenUnpriced ~= true, "AH-priced linen is not in Unpriced")
	local soulbound = HuckItems.Rank(fixture, { location = "all", binding = "soulbound", now = 1700000000 })
	check(soulbound.unpricedCount == #soulbound.unpriced, "soulbound Unpriced heading matches the list")
	check(soulbound.unpricedCount == 2, "soulbound Unpriced lists bound stacks with no vendor price")
	local bagsOnly = HuckItems.Rank(fixture, { location = "bags", binding = "both", now = 1700000000 })
	local bagsHearth = false
	local bagsGear = false
	i = 1
	while i <= #bagsOnly.unpriced do
		if bagsOnly.unpriced[i].itemId == 6948 then
			bagsHearth = true
		end
		if bagsOnly.unpriced[i].itemId == 11111 then
			bagsGear = true
		end
		i = i + 1
	end
	check(bagsHearth == true, "bags Unpriced keeps the bag hearthstone")
	check(bagsGear ~= true, "bags Unpriced omits equipped gear")
	local search = HuckItems.Rank(fixture, { location = "all", binding = "both", filter = "hearth", now = 1700000000 })
	check(search.unpricedCount == 1, "text filter applies to Unpriced")
	check(search.unpriced[1] ~= nil and search.unpriced[1].itemId == 6948, "Unpriced search keeps the matching stack")
	fixture.bags.items[#fixture.bags.items + 1] = { itemId = 2592, count = 3, quality = 1, bound = false }
	fixture.prices.items[#fixture.prices.items + 1] = { itemId = 2592, vendorPrice = 10, age = 1 }
	local withVendor = HuckItems.Rank(fixture, { location = "all", binding = "unbound", now = 1700000000 })
	check(withVendor.unpricedCount == #withVendor.unpriced, "Unpriced heading still matches the list after a vendor-fallback stack")
	check(withVendor.unpricedCount == 0, "vendor-fallback unbound stacks are priced, not Unpriced")
	local vendorRow
	i = 1
	while i <= #withVendor.ranked do
		if withVendor.ranked[i].itemId == 2592 then
			vendorRow = withVendor.ranked[i]
		end
		i = i + 1
	end
	check(vendorRow ~= nil, "vendor-fallback unbound stacks stay in the main ranking")
	check(vendorRow ~= nil and vendorRow.stackValue == 30, "vendor-fallback ranking uses vendor unit times count")
	check(vendorRow ~= nil and vendorRow.vendorFallback == true, "vendor-fallback rows keep the fallback flag")
	local linen
	i = 1
	while i <= #items.ranked do
		if items.ranked[i].itemId == 2589 then
			linen = items.ranked[i]
		end
		i = i + 1
	end
	check(linen ~= nil and type(linen.age) == "number", "Items has an age for the priced stack")

	local advice = HuckAdvice.Compute(fixture, { now = 1700000000 })
	check(type(advice.priceAgeDays) == "number", "Advice has a price age when prices omit cachedServerTime")
	check(advice.priceAgeDays == linen.age, "Advice price age uses the same source as Items")
end)

H.register("dashboard", "character_a5_grid", function()
	load_addon()
	api.slash()
	api.slash("show")
	click(HuckFrame.characterTab)
	local views = HuckCharacter.views
	local grid = HuckCharacter.GRID
	check(HuckCharacter.QUEST_ROW_H == 40, "quest rows are 40px")
	check(#views.questRows == HuckCharacter.QUEST_VIEW_ROWS, "quest row pool size is unchanged")
	check(grid.name == 0 and grid.nameW == 218, "quest name column is x0 w218")
	check(grid.bar == 224 and grid.barW == 120, "quest bar column is x224 w120")
	check(grid.count == 350 and grid.countW == 60, "quest count column is x350 w60")
	check(grid.name + grid.nameW <= grid.bar, "quest name and bar columns do not overlap")
	check(grid.bar + grid.barW <= grid.count, "quest bar and count columns do not overlap")
	check(grid.count + grid.countW <= grid.width, "quest count stays inside the left split-pane grid")
	check(grid.count + grid.countW + grid.tablePad + grid.sliderW + 4 <= grid.tableW, "quest scrollbar sits in a gutter outside the count")
	local pooled = #views.questRows
	HuckDB.latest.professions = {
		primary = {
			{
				name = "Enchanting",
				skillId = 333,
				rank = 300,
				maxRank = 300,
				scanned = true,
				recipeCount = 182,
				cachedServerTime = (api.serverTime or 1000) - 100,
			},
		},
		secondary = {
			{ name = "Fishing", skillId = 356, rank = 1, maxRank = 300, scanned = false },
		},
		recipeCount = 182,
		otherRecipeCount = 0,
		scanned = 1,
		unscanned = 1,
	}
	HuckDB.latest.characterProgress = {
		reputations = {
			captured = 4,
			truncated = false,
			factions = {
				{
					kind = "faction",
					name = "Zandalar Tribe",
					reaction = 4,
					standingLabel = "Neutral",
					barValid = true,
					fill = 0.6,
					current = 1800,
					span = 3000,
				},
				{
					kind = "faction",
					name = "Thorium Brotherhood",
					reaction = 5,
					standingLabel = "Friendly",
					barValid = true,
					fill = 0.35,
					current = 2100,
					span = 6000,
				},
				{
					kind = "faction",
					name = "Timbermaw Hold",
					reaction = 6,
					standingLabel = "Honored",
					barValid = true,
					fill = 0.52,
					current = 6250,
					span = 12000,
				},
				{
					kind = "faction",
					name = "Darnassus",
					reaction = 8,
					standingLabel = "Exalted",
					barValid = true,
					fill = 0.999,
					current = 999,
					span = 1000,
				},
			},
		},
		quests = {
			activeCount = 3,
			completedCount = 1284,
			storedCount = 3,
			truncated = false,
			cap = 4000,
			missingCompleted = false,
			questLog = {
				{
					title = "Morrowgrain Research",
					objective = "Morrowgrain",
					have = 7,
					need = 10,
					fill = 0.7,
					barValid = true,
					complete = false,
					progressHidden = false,
				},
				{
					title = "Words of the High Chief",
					objective = "no objective with a valid total",
					progressHidden = true,
					complete = false,
					barValid = false,
					fill = 0,
				},
				{
					title = "Glyphed Oaken Branch",
					objective = "Glyphed Oaken Branch",
					have = 1,
					need = 1,
					fill = 1,
					barValid = true,
					complete = true,
					progressHidden = false,
				},
			},
		},
	}
	HuckCharacter.Refresh()
	check(#HuckCharacter.views.questRows == pooled, "A5 refresh reuses the quest row pool")
	local enchanting = find_named_row(views.primaryRows, function(row)
		return row.name
	end, "Enchanting")
	local fishing = find_named_row(views.secondaryRows, function(row)
		return row.name
	end, "Fishing")
	check(enchanting ~= nil, "Enchanting profession row is painted")
	check(fishing ~= nil, "Fishing profession row is painted")
	check(enchanting.rank:GetText() == "300 / 300", "scanned profession still shows rank / max")
	check(enchanting.barFill:IsShown() ~= false, "scanned profession paints a fill")
	check(fishing.rank:GetText() == "1 / 300", "unscanned Fishing still shows the skill-list rank")
	check(fishing.barFill:IsShown() ~= false, "unscanned Fishing paints a rank bar")
	check(string.find(fishing.detail:GetText() or "", "not scanned yet", 1, true) ~= nil, "unscanned Fishing still asks to open the window for recipes")
	check(string.find(enchanting.detail:GetText() or "", "\194\183", 1, true) == nil, "profession detail has no middle-dot")
	check(string.find(views.questCompleted:GetText() or "", "\194\183", 1, true) == nil, "completed chip has no middle-dot")
	local neutral = find_named_row(views.repRows, function(row)
		return row.name
	end, "Zandalar Tribe")
	local friendly = find_named_row(views.repRows, function(row)
		return row.name
	end, "Thorium Brotherhood")
	local honored = find_named_row(views.repRows, function(row)
		return row.name
	end, "Timbermaw Hold")
	local exalted = find_named_row(views.repRows, function(row)
		return row.name
	end, "Darnassus")
	check(neutral ~= nil and friendly ~= nil and honored ~= nil and exalted ~= nil, "standing rows are painted")
	check(same_rgb(neutral.barFill.color, HuckCharacter.StandingColor(4)), "Neutral bar uses standing yellow")
	check(same_rgb(friendly.barFill.color, HuckCharacter.StandingColor(5)), "Friendly bar uses standing green")
	check(same_rgb(honored.barFill.color, HuckCharacter.StandingColor(6)), "Honored bar uses standing blue")
	check(same_rgb(exalted.barFill.color, HuckCharacter.StandingColor(8)), "Exalted bar uses standing teal")
	local counted = find_named_row(views.questRows, function(row)
		return row.title
	end, "Morrowgrain Research")
	local hidden = find_named_row(views.questRows, function(row)
		return row.title
	end, "Words of the High Chief")
	local done = find_named_row(views.questRows, function(row)
		return row.title
	end, "Glyphed Oaken Branch")
	check(counted ~= nil and hidden ~= nil and done ~= nil, "quest rows share one pooled grid")
	check(counted.parent:GetHeight() == 40, "quest row height is 40")
	check(counted.parent:GetWidth() == grid.width, "quest row is the split-pane grid wide")
	local titlePoint = counted.title.points[1]
	local barPoint = counted.barTrack.points[1]
	local statusPoint = counted.status.points[1]
	check(titlePoint[1] == "TOPLEFT" and titlePoint[4] == grid.name + 2, "quest title sits in the name column")
	check(barPoint[1] == "LEFT" and barPoint[4] == grid.bar, "quest bar sits in the bar column")
	check(statusPoint[1] == "RIGHT", "quest count is right-aligned")
	check(counted.status:GetText() == "7 / 10", "counted quest shows have / need")
	check(counted.barTrack:IsShown() ~= false, "counted quest shows a bar")
	check(hidden.status:GetText() == "—", "progress-hidden count is an em-dash")
	check(hidden.hidden:GetText() == "progress not shown", "progress-hidden copy sits in the bar column")
	check(hidden.hidden:IsShown() ~= false, "progress-hidden label is shown")
	check(hidden.barTrack:IsShown() ~= true, "progress-hidden hides the bar")
	check(done.status:GetText() == "Complete", "complete quest count is Complete")
	check(counted.rule ~= nil, "quest rows have a hairline rule")
	check(views.questRows[4].parent.scripts.OnEnter == nil, "unused pooled quest rows clear hover")
	local extra = 4
	while extra <= 6 do
		HuckDB.latest.characterProgress.quests.questLog[extra] = {
			title = "Quest " .. tostring(extra),
			objective = "extra " .. tostring(extra),
			have = extra,
			need = 10,
			fill = extra / 10,
			barValid = true,
			complete = false,
			progressHidden = false,
		}
		extra = extra + 1
	end
	HuckDB.latest.characterProgress.quests.activeCount = 6
	HuckDB.latest.characterProgress.quests.storedCount = 6
	HuckCharacter.Refresh()
	local hovered = views.questRows[1]
	hovered.parent.scripts.OnEnter(hovered.parent)
	check(GameTooltip:GetOwner() == hovered.parent, "quest hover anchors to the pooled row")
	check(GameTooltip.lines[1].left == "Morrowgrain Research", "quest hover title is the painted quest")
	views.questCard.scripts.OnMouseWheel(views.questCard, -1)
	check(hovered.title:GetText() == "Words of the High Chief", "scroll rebinds the pooled quest row")
	check(GameTooltip.lines[1].left == "Words of the High Chief", "quest hover title follows the rebound row")
	hovered.parent.scripts.OnLeave(hovered.parent)
	check(GameTooltip:IsShown() ~= true, "leaving a quest row hides the tooltip")
	check(GameTooltip:GetOwner() == hovered.parent, "hiding the tooltip keeps the last owner")
	HuckCharacter.Refresh()
	check(GameTooltip:IsShown() ~= true, "refresh does not restore a hidden quest tooltip")
	HuckDB.latest.characterProgress.quests.questLog = {
		{
			title = "Cap of the Scarlet Savant",
			objective = "Cap of the Scarlet Savant",
			have = 0,
			need = 1,
			fill = 0,
			barValid = true,
			complete = false,
			progressHidden = false,
		},
	}
	HuckDB.latest.characterProgress.quests.activeCount = 1
	HuckCharacter.questOffset = 0
	HuckCharacter.Refresh()
	local emptyQuest = find_named_row(views.questRows, function(row)
		return row.title
	end, "Cap of the Scarlet Savant")
	check(emptyQuest ~= nil, "empty counted quest is painted")
	check(emptyQuest.status:GetText() == "0 / 1", "empty counted quest shows 0 / 1")
	check(emptyQuest.barTrack:IsShown() ~= false, "empty counted quest keeps the remainder track")
	check(same_rgb(emptyQuest.barTrack.color, HuckTheme.BAR_TRACK), "empty remainder uses the visible track")
	check(emptyQuest.barFill:IsShown() ~= true, "zero fill hides the fill on an empty counted quest")
end)

H.register("dashboard", "real_data_ui_controls", function()
	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	click(HuckFrame.adviceTab)
	local views = HuckAdvice.views
	check(views.priceAgeChip:GetObjectType() == "Frame", "price age is a passive status chip")
	check(views.pricedChip:GetObjectType() == "Frame", "price coverage is a passive status chip")
	check(views.skillChip:GetObjectType() == "Frame", "profession skill is a passive status chip")
	check(views.filterAll:GetObjectType() == "Button", "verdict filters stay clickable")
	check(views.recalc:GetObjectType() == "Button", "Recalculate stays an action")
	check(views.recalc.label:GetText() == "Rescan & Recalculate", "Recalculate names the shared refresh")
	check(views.source:GetText() == "Using live capture", "Advice names the live capture after login")
	views.recalc.scripts.OnEnter(views.recalc)
	local tipHasRefresh = false
	local tipNoSnapshot = false
	local li = 1
	while GameTooltip.lines ~= nil and li <= #GameTooltip.lines do
		local line = GameTooltip.lines[li].left or ""
		if string.find(line, "shared live refresh", 1, true) ~= nil then
			tipHasRefresh = true
		end
		if string.find(line, "Does not snapshot or reload", 1, true) ~= nil then
			tipNoSnapshot = true
		end
		li = li + 1
	end
	check(tipHasRefresh, "Recalculate tooltip names the shared live refresh")
	check(tipNoSnapshot, "Recalculate tooltip says it does not snapshot")
	views.recalc.scripts.OnLeave(views.recalc)

	api.money = api.money + 50000
	api.fire("PLAYER_MONEY")
	HuckOverview.Refresh()
	check(HuckOverview.views.cashChange.prefix:GetText() == "+", "session gain keeps a plus sign")
	api.money = api.money - 90000
	api.fire("PLAYER_MONEY")
	HuckOverview.Refresh()
	check(HuckOverview.views.cashChange.prefix:GetText() == "-", "session loss keeps a minus sign")

	load_addon()
	api.install_auctionator()
	api.auctionAges[2589] = 8
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local priceChip = HuckOverview.views.agePrices
	check(HuckOverview.lastModel.pricesStale == true, "stale quotes are modelled as stale")
	check(priceChip.label:GetText() == "1 price over 7d old", "a fresh read with one old price says how many are old")
	check(string.find(priceChip.label:GetText(), "live", 1, true) == nil, "the chip never reads live and stale at once")
	check(priceChip.kind == "stale" or priceChip.warn:IsShown() == true, "old prices keep the warning look")
	check(priceChip.warn ~= nil and priceChip.warn.texture == HuckTheme.WARNING_TEXTURE, "stale prices have a warning marker")
	check(priceChip.warn:IsShown() == true, "stale warning marker is shown")
	check(HuckOverview.views.ageMoney.label:GetText() == "Money/XP live", "live money keeps a live word")
	check(priceChip.warn:IsShown() == true, "stale state does not rely on colour alone")

	click(HuckFrame.ledgerTab)
	check(HuckLedger.views.netTick ~= nil, "Ledger keeps a reconciled tick texture")
	local savedModelFn = HuckLedger.Model
	HuckLedger.Model = function()
		return {
			filter = "session",
			reconciled = true,
			incomeCopper = 1,
			spendCopper = 0,
			netCopper = 1,
			sourceCount = 1,
			sources = {},
			details = {},
			detailCount = 0,
			sessionCount = 1,
		}
	end
	HuckLedger.Refresh()
	check(HuckLedger.views.netSub:GetText() == "reconciled with cash change", "reconciled caption has no tick character")
	check(HuckLedger.views.netTick:IsShown() == true, "reconciled tick is shown")
	HuckLedger.Model = function()
		return {
			filter = "session",
			reconciled = false,
			status = "not reconciled",
			incomeCopper = 1,
			spendCopper = 0,
			netCopper = 1,
			sourceCount = 1,
			sources = {},
			details = {},
			detailCount = 0,
			sessionCount = 1,
		}
	end
	HuckLedger.Refresh()
	check(HuckLedger.views.netTick:IsShown() ~= true, "unreconciled hides the tick")
	HuckLedger.Model = function()
		return {
			filter = "retained",
			reconciled = false,
			status = "Retained period",
			incomeCopper = 1,
			spendCopper = 0,
			netCopper = 1,
			sourceCount = 1,
			sources = {},
			details = {},
			detailCount = 0,
			sessionCount = 1,
		}
	end
	HuckLedger.Refresh()
	check(HuckLedger.views.netTick:IsShown() ~= true, "Retained hides the tick")
	check(string.find(HuckLedger.views.netSub:GetText() or "", "✓", 1, true) == nil, "Ledger status has no tick character")
	HuckLedger.Model = savedModelFn
end)

H.register("dashboard", "dashboard_scale_and_binding", function()
	load_addon()
	check(HEADER_HUCK == "Huck", "HEADER_HUCK is Huck")
	check(BINDING_HEADER_HUCK == "Huck", "BINDING_HEADER_HUCK is Huck")
	check(BINDING_NAME_TOGGLEHUCKDASHBOARD == "Toggle Huck dashboard", "binding action label is Toggle Huck dashboard")
	local xml = read_file(root .. "/Huck/Bindings.xml")
	check(type(xml) == "string", "Bindings.xml sits at the add-on root")
	check(string.find(xml, 'name="TOGGLEHUCKDASHBOARD"', 1, true) ~= nil, "binding has a name")
	check(string.find(xml, 'category="Huck"', 1, true) ~= nil, "binding groups under the Huck category")
	check(string.find(xml, "header=", 1, true) == nil, "binding does not use a HEADER_HUCK token")
	check(string.find(xml, "Huck_ToggleDashboard", 1, true) ~= nil, "binding calls Huck_ToggleDashboard")
	check(string.find(xml, "<Default", 1, true) == nil, "binding has no default key")
	check(string.find(xml, "runOnUp", 1, true) == nil, "binding does not run on up")
	local toc = read_file(root .. "/Huck/Huck.toc")
	local tocForever = read_file(root .. "/Huck/Huck_Forever.toc")
	check(string.find(toc, "Bindings.xml", 1, true) == nil, "Huck.toc omits Bindings.xml")
	check(string.find(tocForever, "Bindings.xml", 1, true) == nil, "Huck_Forever.toc omits Bindings.xml")

	local beforeHistory = history_count()
	local beforeReload = api.reloadCount
	Huck_ToggleDashboard()
	check(HuckFrame:IsShown() == true, "binding opens the dashboard")
	Huck_ToggleDashboard()
	check(HuckFrame:IsShown() == false, "binding closes the dashboard")
	Huck_ToggleDashboard()
	check(HuckFrame:IsShown() == true, "binding opens the dashboard a second time")
	Huck_ToggleDashboard()
	check(HuckFrame:IsShown() == false, "binding closes the dashboard a second time")
	check(history_count() == beforeHistory, "binding does not write a snapshot")
	check(api.reloadCount == beforeReload, "binding does not reload")

	api.slash("show")
	check(HuckDashboard.WindowScale() == 1, "missing scale preference is 100 percent")
	HuckFrame:ClearAllPoints()
	HuckFrame:SetPoint("CENTER", UIParent, "CENTER", 40, -25)
	HuckFrame.scripts.OnDragStop(HuckFrame)
	local oldLeft = HuckFrame:GetLeft()
	local oldScale = HuckFrame:GetScale()
	click(HuckFrame.scaleChips[5])
	check(math.abs(HuckDashboard.WindowScale() - 1.2) < 0.001, "120 percent chip stores 1.2")
	check(math.abs((HuckFrame:GetScale() or 0) - 1.2) < 0.001, "window scale is 1.2")
	local point = HuckFrame.points[1]
	check(point ~= nil and point[1] == "TOPLEFT", "live scale change re-anchors the top-left corner")
	check(math.abs((HuckFrame:GetLeft() * HuckFrame:GetScale()) - (oldLeft * oldScale)) < 0.01, "visible left edge stays put in screen space")
	check(type(HuckDB.ui.windowX) == "number", "new point offsets are saved")
	check(HuckDB.ui.windowScale == 1.2, "scale preference is saved")

	HuckDashboard.SetCollapsed(true)
	check(HuckDashboard.IsCollapsed() == true, "window still collapses after a scale change")
	check(math.abs((HuckFrame:GetScale() or 0) - 1.2) < 0.001, "collapsed window keeps the player scale")
	HuckDashboard.SetCollapsed(false)
	check(HuckDashboard.IsCollapsed() ~= true, "window still expands after a scale change")

	local savedX = HuckDB.ui.windowX
	local savedY = HuckDB.ui.windowY
	local savedPoint = HuckDB.ui.windowPoint
	local savedRelative = HuckDB.ui.windowRelative
	local screenLeft = HuckFrame:GetLeft() * HuckFrame:GetScale()
	local screenTop = HuckFrame:GetTop() * HuckFrame:GetScale()
	reload_addon()
	check(math.abs((HuckFrame:GetScale() or 0) - 1.2) < 0.001, "reload applies the saved scale")
	local first = first_window_scale_op(HuckFrame)
	check(first ~= nil and first.op == "scale", "saved scale is applied before the anchor is restored")
	check(math.abs((first.scale or 0) - 1.2) < 0.001, "reload scale is 1.2")
	local restored = HuckFrame.points[1]
	check(restored ~= nil and restored[1] == savedPoint, "reload restores the saved point")
	check(restored[4] == savedX and restored[5] == savedY, "reload restores the saved offsets")
	check((restored[3] or restored[1]) == (savedRelative or savedPoint), "reload restores the relative point")
	check(math.abs((HuckFrame:GetLeft() * HuckFrame:GetScale()) - screenLeft) < 0.01, "reload keeps the visible left edge")
	check(math.abs((HuckFrame:GetTop() * HuckFrame:GetScale()) - screenTop) < 0.01, "reload keeps the visible top edge")

	HuckDashboard.SetWindowScale(0.9)
	HuckFrame:ClearAllPoints()
	HuckFrame:SetPoint("CENTER", UIParent, "CENTER", 80, 40)
	HuckFrame.scripts.OnDragStop(HuckFrame)
	check(HuckDB.ui.windowPoint == "TOPLEFT", "drag saves the visible top-left point")
	check(HuckDB.ui.windowRelative == "BOTTOMLEFT", "drag saves a BOTTOMLEFT relative point")
	local dragLeft = HuckFrame:GetLeft() * HuckFrame:GetScale()
	local dragTop = HuckFrame:GetTop() * HuckFrame:GetScale()
	local dragScale = HuckFrame:GetScale()
	HuckDashboard.SetWindowScale(1.1)
	check(math.abs((HuckFrame:GetLeft() * HuckFrame:GetScale()) - dragLeft) < 0.01, "scale change keeps the dragged screen left")
	check(math.abs((HuckFrame:GetTop() * HuckFrame:GetScale()) - dragTop) < 0.01, "scale change keeps the dragged screen top")
	local scaledLeft = HuckFrame:GetLeft() * HuckFrame:GetScale()
	local scaledTop = HuckFrame:GetTop() * HuckFrame:GetScale()
	reload_addon()
	check(math.abs((HuckFrame:GetScale() or 0) - 1.1) < 0.001, "reload restores the scale from after the drag")
	check(math.abs((HuckFrame:GetLeft() * HuckFrame:GetScale()) - scaledLeft) < 0.01, "reload restores the top-left after a scale change")
	check(math.abs((HuckFrame:GetTop() * HuckFrame:GetScale()) - scaledTop) < 0.01, "reload restores the top edge after a scale change")
	check(math.abs(dragScale - 0.9) < 0.001, "the drag itself was at 90 percent")

	load_addon()
	HuckDB.ui.windowScale = 3
	reload_addon()
	check(HuckDashboard.WindowScale() == 1, "invalid scale falls back to 100 percent")
	check(math.abs((HuckFrame:GetScale() or 0) - 1) < 0.001, "invalid saved scale applies 1")

	load_addon()
	HuckDB.ui.windowScale = "tall"
	reload_addon()
	check(HuckDashboard.WindowScale() == 1, "non-numeric scale falls back to 100 percent")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	HuckDashboard.SetWindowScale(1.1)
	local pref = HuckDB.ui.windowScale
	local px = HuckDB.ui.windowX
	local py = HuckDB.ui.windowY
	api.slash("shots demo")
	check(HuckFrame.scale == 1, "shots centres the window at scale 1")
	check(HuckDB.ui.windowScale == pref, "shots does not overwrite the player scale preference")
	drive_shots()
	check(math.abs((HuckFrame:GetScale() or 0) - pref) < 0.001, "shots teardown restores the player scale")
	check(HuckDB.ui.windowScale == pref, "shots teardown leaves the scale preference intact")
	if type(px) == "number" then
		check(HuckDB.ui.windowX == px, "shots teardown leaves saved window x intact")
	end
	if type(py) == "number" then
		check(HuckDB.ui.windowY == py, "shots teardown leaves saved window y intact")
	end
end)

H.register("dashboard", "overview_capture_timing_and_bank_states", function()
	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local model = HuckOverview.lastModel
	check(model.timingCue == nil or model.timingCue == "", "matching cash and bag times have no split cue")

	local bagStamp = latest().capturedAt
	api.serverTime = api.serverTime + 3600
	api.now = api.now + 3600
	api.money = api.money + 250
	api.fire("PLAYER_MONEY")
	HuckOverview.Refresh()
	model = HuckOverview.lastModel
	check(model.timingCue == "Cash and bags from different captures", "later cash observation is labelled as a different capture")
	check(HuckOverview.views.timingCue:IsShown() == true, "split capture cue is visible")
	check(HuckOverview.views.timingCue:GetText() == "Cash and bags from different captures", "split capture cue names cash and bags")
	check(type(model.cashAt) == "string" and model.cashAt ~= bagStamp, "cash time follows the session observation")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	selected_snapshot().bags.fromCache = true
	selected_snapshot().bags.cachedAt = "2026-01-01T00:00:00Z"
	selected_snapshot().bags.cachedServerTime = latest().serverTime - 7200
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.timingCue == "Cash and bags from different captures", "cached bags older than cash are labelled")
	check(model.inventoryAt == "2026-01-01T00:00:00Z", "cached bags use cache metadata")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local oldPeek = HuckTelemetry.Peek
	HuckTelemetry.Peek = function()
		return nil
	end
	selected_snapshot().character.fromCache = true
	selected_snapshot().character.cachedAt = "2026-02-02T00:00:00Z"
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.cashCached == true, "missing session cash falls back to the snapshot")
	check(model.cashAt == "2026-02-02T00:00:00Z", "snapshot cash uses character cache time")
	HuckTelemetry.Peek = oldPeek

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	selected_snapshot().bags.fromCache = true
	selected_snapshot().bags.cachedAt = nil
	selected_snapshot().bags.cachedServerTime = nil
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.inventoryTimeUnknown == true, "cached bags without metadata have unknown inventory time")
	check(model.inventoryAge == nil, "cached bags without metadata do not borrow the snapshot age")
	check(model.timingCue == "Bag capture time unknown", "missing bag metadata is labelled unknown")
	check(HuckOverview.views.ageInv.label:GetText() == "Inventory unknown", "inventory chip stays unknown with the cue")
	check(HuckOverview.views.bagsAge:GetText() == "unknown", "bags column stays unknown with the cue")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local peek = HuckTelemetry.Peek
	HuckTelemetry.Peek = function()
		local session = peek(nil, nil)
		if type(session) ~= "table" then
			return session
		end
		local copy = {}
		for key, value in pairs(session) do
			copy[key] = value
		end
		copy.moneyAt = nil
		return copy
	end
	api.slash("show")
	model = HuckOverview.lastModel
	check(model.cashTimeUnknown == true, "session cash without moneyAt is unknown")
	check(model.timingCue == "Cash capture time unknown", "missing cash time is labelled unknown")
	HuckTelemetry.Peek = peek

	load_addon()
	open_bank()
	api.flush()
	api.slash("show")
	latest().bank.items = {}
	HuckOverview.Refresh()
	model = HuckOverview.lastModel
	check(model.bankState == "live" or HuckOverview.views.ageBank.label:GetText() == "Bank live", "empty live bank scan is still a scan")
	check(string.find(HuckOverview.views.ageBank.label:GetText() or "", "not yet scanned", 1, true) == nil, "empty live scan is not never-scanned")
	latest().bank.cachedServerTime = nil
	latest().bank.cachedAt = nil
	latest().bank.scanned = true
	HuckOverview.Refresh()
	check(HuckOverview.lastModel.bankState == "live", "timestamp-less live scan stays live")
	check(string.find(HuckOverview.views.ageBank.label:GetText() or "", "not yet scanned", 1, true) == nil, "live scan without age is not never-scanned")

	load_addon()
	local dated = matching_bank_cache({
		cachedAt = "2001-01-01T00:00:00Z",
		cachedServerTime = api.serverTime - 1800,
	})
	HuckDB.bankCache = dated
	api.slash()
	api.slash("show")
	check(HuckOverview.lastModel.bankFromCache == true, "dated matching cache is cached")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank 30m cached", "dated matching cache shows its own age")

	load_addon()
	local legacy = matching_bank_cache()
	legacy.cachedAt = nil
	legacy.cachedServerTime = nil
	HuckDB.bankCache = legacy
	api.slash()
	api.slash("show")
	check(HuckOverview.lastModel.bankState == "cached_unknown", "timestamp-less matching cache is age unknown")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank cached, age unknown", "legacy cache chip is age unknown")
	check(HuckOverview.views.bankAge:GetText() == "cached, age unknown", "legacy cache column is age unknown")
	check(string.find(HuckOverview.views.ageBank.label:GetText() or "", "not yet scanned", 1, true) == nil, "age-unknown cache is not never-scanned")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	latest().bank = nil
	api.slash("show")
	HuckOverview.Refresh()
	check(HuckOverview.lastModel.bankState == "never_scanned", "missing bank section is never scanned")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank not yet scanned", "missing bank section chip is never scanned")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank not yet scanned", "failed first scan is never scanned")
	check(HuckOverview.lastModel.bankAge == nil, "failed first scan does not borrow the snapshot time")

	load_addon()
	HuckDB.bankCache = matching_bank_cache({ name = "Other", realm = "Elsewhere" })
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	check(HuckOverview.lastModel.bankState == "never_scanned", "unrelated cache is not a scan for this character")
	check(HuckOverview.views.ageBank.label:GetText() == "Bank not yet scanned", "unrelated cache chip is never scanned")
end)

H.register("dashboard", "unified_home", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local views = HuckOverview.views
	local model = HuckOverview.Model()
	check(HuckPlan == nil, "HuckPlan module is removed")
	check(HuckFrame.tabModeHost == nil, "tabModeHost is removed")
	check(views.modeSeg == nil and views.modeAuto == nil, "mode switcher is removed")
	check(views.planCard == nil and views.planAskBox == nil, "coach plan pane is removed")
	check(model.showLevellingStrip == true, "level 22 home shows the levelling strip")
	check(views.levelStrip:IsShown() ~= false, "levelling strip is shown below 60")
	check(views.hero:IsShown() ~= false, "net worth chart is shown alongside the levelling strip")
	check(views.breakdownCard:IsShown() ~= false, "value breakdown is shown alongside the levelling strip")
	check(views.profCard:IsShown() ~= false, "professions card is shown alongside the levelling strip")
	check(views.actionsCard:IsShown() ~= false, "do next card is shown")
	check(views.ledgerCard:IsShown() ~= false, "recent ledger card is shown")
	check(model.restedKnown == true, "positive rested XP is known")
	check(model.restedXp == 50, "rested XP matches the capture")
	check(views.restedText:GetText() == "Rested 50", "rested label shows the known amount")
	check(model.etaReason == "rate", "zero-duration session has no ETA")
	check(model.etaSeconds == nil, "rate-missing ETA is unavailable")
	check(views.etaText:GetText() == "ETA unavailable", "ETA paints unavailable")
	check(type(model.sessionSeconds) == "number", "session duration comes from Peek")
	check(model.savingsGold == 100, "default savings goal is 100g")
	check(model.savingsLabel == "Likely", "default savings goal is labelled Likely")
	check(model.savingsUnavailable ~= true, "capture wallet is present")
	check(type(model.professions) == "table", "unified home has a profession list")

	load_addon()
	api.level = 60
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	views = HuckOverview.views
	model = HuckOverview.Model()
	check(model.showLevellingStrip ~= true, "level 60 hides the levelling strip")
	check(views.levelStrip:IsShown() ~= true, "levelling strip is hidden at 60")
	check(views.hero:IsShown() ~= false, "level 60 keeps the net worth card")
	check(views.hero:GetHeight() == 276, "level 60 expands net worth card height")
	check(model.etaReason == "capped", "capped level has no ETA")

	load_addon()
	api.level = nil
	api.slash("show")
	views = HuckOverview.views
	model = HuckOverview.Model()
	check(model.showLevellingStrip ~= true, "missing level hides the levelling strip")
	check(views.hero:IsShown() ~= false and views.hero:GetHeight() == 276, "unknown level expands net worth card")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.now = 3600
	api.money = 12345 + 3600
	api.xp = 100 + 1800
	api.fire("PLAYER_MONEY")
	api.fire("PLAYER_XP_UPDATE")
	api.flush()
	api.slash()
	api.slash("show")
	views = HuckOverview.views
	model = HuckOverview.Model()
	check(type(model.xpPerHour) == "number" and model.xpPerHour > 0, "complete session has an XP rate")
	check(type(model.etaSeconds) == "number" and model.etaSeconds > 0, "complete session has an ETA")
	check(views.ledgerRows ~= nil and views.ledgerRows[1].parent:IsShown() == true, "recent ledger shows session activity")
	click(views.ledgerRows[1].parent)
	check(HuckDashboard.ActiveTab() == "ledger", "clicking a recent ledger row opens the Ledger tab")
	HuckDashboard.SelectTab("overview")
	click(views.ledgerLink)
	check(HuckDashboard.ActiveTab() == "ledger", "Open Ledger link opens the Ledger tab")
	check(model.netCashCopper == 3600, "signed cash movement comes from Peek")
	check(model.xpGained == 1800, "session XP gained comes from Peek")
	check(model.sessionSeconds == 3600, "session duration comes from Peek")
	check(model.savingsWallet ~= model.netCashCopper, "savings uses capture wallet, not session cash")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckCapture.view.wealthGroup.state = "cached"
	model = HuckOverview.Model()
	check(model.etaReason == "cached_bar", "cached bar makes ETA unavailable")
	local peek = HuckTelemetry.Peek()
	local originalPeek = HuckTelemetry.Peek
	peek.coverageSufficient = false
	HuckTelemetry.Peek = function()
		return peek
	end
	model = HuckOverview.Model()
	check(model.etaReason == "coverage", "insufficient coverage makes ETA unavailable")
	peek.coverageSufficient = true
	peek.xpSequenceComplete = false
	model = HuckOverview.Model()
	check(model.etaReason == "incomplete_level", "incomplete level-up makes ETA unavailable")
	HuckTelemetry.Peek = originalPeek

	load_addon()
	api.rested = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	model = HuckOverview.Model()
	check(model.restedKnown ~= true, "rested 0 is unknown until probe 4")
	check(HuckOverview.views.restedText:GetText() == "Rested unknown", "rested 0 paints unknown")
	api.rested = nil
	HuckCapture.Request({ "wallet" }, { immediate = true })
	model = HuckOverview.Model()
	check(model.restedKnown ~= true, "rested nil is unknown")
	check(HuckOverview.views.restedText:GetText() == "Rested unknown", "rested nil paints unknown")

	load_addon()
	api.secrets[api.money] = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	model = HuckOverview.Model()
	check(model.savingsUnavailable == true, "missing wallet makes savings unavailable")
	check(HuckOverview.views.savingsNote:GetText() == "Wallet unavailable", "missing wallet paints unavailable")

	load_addon()
	api.skills = {
		{ isHeader = true, name = "Professions" },
		{
			isHeader = false,
			skillID = 333,
			name = "Enchanting",
			rank = 0,
			maxRank = 75,
			skillLineCategoryID = 8,
			parentSkillLineID = 0,
		},
		{
			isHeader = false,
			skillID = 197,
			name = "Tailoring",
			rank = 50,
			skillLineCategoryID = 8,
			parentSkillLineID = 0,
		},
	}
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	model = HuckOverview.Model()
	local zeroRank
	local noCap
	local p = 1
	while p <= #model.professions do
		if model.professions[p].skillId == 333 then
			zeroRank = model.professions[p]
		end
		if model.professions[p].skillId == 197 then
			noCap = model.professions[p]
		end
		p = p + 1
	end
	check(zeroRank ~= nil and zeroRank.rank == 0, "rank 0 stays rank 0")
	check(zeroRank.incomplete ~= true, "rank 0 with a cap is complete")
	check(noCap ~= nil and noCap.maxRank == nil, "missing cap is omitted")
	check(noCap.incomplete == true, "missing cap is incomplete, not zero")

	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckAdvice.Compute(HuckCapture.Select().snapshot)
	HuckOverview.Refresh()
	model = HuckOverview.lastModel
	check(#model.homeActions <= 4, "home actions are at most four")
	local a = 1
	while a <= #model.homeActions do
		local verdict = model.homeActions[a].verdict
		check(verdict == "disenchant" or verdict == "ah" or verdict == "vendor", "home actions exclude keep")
		a = a + 1
	end
	local adviceItems = HuckAdvice.lastModel.items
	local expected = {}
	a = 1
	while a <= #adviceItems and #expected < 4 do
		if adviceItems[a].verdict == "disenchant" or adviceItems[a].verdict == "ah" or adviceItems[a].verdict == "vendor" then
			expected[#expected + 1] = adviceItems[a]
		end
		a = a + 1
	end
	check(#model.homeActions == #expected, "home actions do not pad")
	a = 1
	while a <= #expected do
		check(model.homeActions[a].itemId == expected[a].itemId, "home action order matches Advice")
		check(model.homeActions[a].confidence == expected[a].confidence, "home action confidence matches Advice")
		check(model.homeActions[a].priceAgeDays == expected[a].priceAgeDays, "home action age matches Advice")
		a = a + 1
	end
	click(HuckOverview.views.adviceLink)
	check(HuckDashboard.ActiveTab() == "advice", "Advice link opens the Advice tab")
	HuckAdvice.lastModel = {
		items = {
			{ itemId = 999, verdict = "vendor", confidence = "Likely", priceAgeDays = 0 },
		},
	}
	if type(HuckCapture.view) == "table" then
		HuckCapture.view.advice = { items = {} }
	end
	HuckOverview.Refresh()
	check(#HuckOverview.lastModel.homeActions == 0, "home actions do not reuse a prior capture's advice")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckCapture.SetSavingsGoalGold(40)
	HuckOverview.Refresh()
	model = HuckOverview.lastModel
	check(model.savingsGold == 40, "edited goal is 40g")
	local savingsBox = HuckOverview.views.savingsBox
	savingsBox.focused = true
	savingsBox:SetText("12")
	HuckOverview.Refresh()
	check(savingsBox:GetText() == "12", "ticker refresh does not replace an in-progress savings edit")
	savingsBox.focused = false
	HuckOverview.Refresh()
	check(savingsBox:GetText() == "40", "unfocused savings box shows the stored goal")
	check(model.savingsSource == "override", "edited goal is an override")
	reload_addon()
	api.slash("show")
	model = HuckOverview.Model()
	check(model.savingsGold == 40, "edited goal survives reload")
	click(HuckOverview.views.savingsReset)
	model = HuckOverview.lastModel
	check(model.savingsGold == 100, "reset restores 100g")
	check(model.savingsLabel == "Likely", "reset restores the Likely label")
	api.name = "Other"
	api.guid = "Player-1-00000002"
	HuckCapture.SetSavingsGoalGold(25)
	model = HuckOverview.Model()
	check(model.savingsGold == 25, "other character can set its own goal")
	api.name = "Richard"
	api.guid = "Player-1-00000001"
	model = HuckOverview.Model()
	check(model.savingsGold == 100, "original character does not inherit the other goal")
end)

H.register("dashboard", "shots_harness", function()
	load_addon()
	check(type(HuckShots) == "table", "shots module loaded")
	check(type(HuckSampleData) == "table", "sample data module loaded")
	check(#HuckShots.StepIds() == 12, "shots walks twelve tab/filter steps")

	api.inCombat = true
	local beforeReload = api.reloadCount
	local beforeShots = api.screenshotCount
	api.messages = {}
	api.slash("shots demo")
	check(HuckShots.IsRunning() ~= true, "shots refuse to start in combat")
	check(api.reloadCount == beforeReload, "combat shots do not reload")
	check(api.screenshotCount == beforeShots, "combat shots do not screenshot")
	check(api.messages[1] == "Huck: /huck shots is blocked in combat.", "combat shots print a block")
	api.inCombat = false

	api.messages = {}
	api.slash("shots nope")
	check(api.messages[1] == "Unknown command. Type /huck help", "shots with a junk argument is unknown")
	check(HuckShots.IsRunning() ~= true, "junk shots argument does not start")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local latestBefore = HuckDB.latest
	local historyBefore = #HuckDB.history
	beforeReload = api.reloadCount
	HuckDB.ui.windowX = 40
	HuckDB.ui.windowY = -25
	HuckDB.ui.chartRange = "7d"
	api.slash("shots demo")
	check(HuckShots.IsRunning() == true, "shots demo starts")
	check(HuckShots.IsDemo() == true, "shots demo flag is on")
	check(HuckFrame:IsShown() == true, "shots opens the window")
	check(HuckFrame.sampleBadge:IsShown() == true, "SAMPLE DATA badge shows in demo")
	check(HuckFrame.scale == 1, "shots centres the window at scale 1")
	check(api.cvars.screenshotFormat == "png", "shots switches screenshotFormat to png")
	check(api.cvars.screenshotQuality == "10", "shots switches screenshotQuality to 10")
	local _, ranges = drive_shots()
	check(HuckShots.IsRunning() ~= true, "shots demo finishes")
	check(HuckShots.IsDemo() ~= true, "demo flag clears after the run")
	check(api.screenshotCount == 12, "demo run takes one screenshot per step")
	check(api.reloadCount == beforeReload, "shots does not ask for a reload the client refuses from a timer")
	check(
		api.messages[#api.messages] == "Huck: shots finished. Type /reload to save the results.",
		"shots tells the player to reload"
	)
	check(api.cvars.screenshotFormat == "jpeg", "shots restores screenshotFormat")
	check(api.cvars.screenshotQuality == "3", "shots restores screenshotQuality")
	local manifest = HuckDB.ui.shots
	check(type(manifest) == "table", "shots writes a manifest")
	check(manifest.demo == true, "manifest records demo")
	check(manifest.stepCount == 12, "manifest has twelve steps")
	check(#manifest.steps == 12, "manifest step list is twelve long")
	check(manifest.steps[1].id == "overview-levelling", "first step is the Levelling home")
	check(manifest.steps[2].id == "overview-all", "second step is Overview All")
	check(manifest.steps[3].id == "overview-session", "second step is Overview Session")
	check(manifest.steps[4].id == "items-all", "third step is Items All")
	check(manifest.steps[5].id == "items-bank", "fourth step is Items Bank")
	check(manifest.steps[6].id == "character", "fifth step is Character")
	check(manifest.steps[7].id == "ledger-session", "sixth step is Ledger Session")
	check(manifest.steps[8].id == "ledger-retained", "seventh step is Ledger Retained")
	check(manifest.steps[9].id == "advice-all", "eighth step is Advice All")
	check(manifest.steps[10].id == "advice-ah", "ninth step is Advice Sell AH")
	check(manifest.steps[11].id == "advice-empty", "tenth step is Advice empty")
	check(manifest.steps[12].id == "minimap", "eleventh step is minimap/collapsed ticker")
	check(type(HuckDB.shots) == "table", "shots also persist at the SavedVariables root")
	check(HuckDB.shots.stepCount == 12, "root shots copy has twelve steps")
	local s = 1
	while s <= #manifest.steps do
		check(manifest.steps[s].status == "succeeded", "step " .. manifest.steps[s].id .. " succeeded")
		check(type(manifest.steps[s].left) == "number", "step " .. manifest.steps[s].id .. " has a scaled left")
		check(type(manifest.steps[s].effectiveScale) == "number", "step " .. manifest.steps[s].id .. " has effective scale")
		s = s + 1
	end
	check(manifest.screenWidth == 1920, "manifest stores GetScreenWidth")
	check(manifest.screenHeight == 1080, "manifest stores GetScreenHeight")
	check(manifest.physicalWidth == 3840, "manifest stores GetPhysicalScreenSize width")
	check(manifest.physicalHeight == 1080, "manifest stores GetPhysicalScreenSize height")
	check(ranges[2] == "all", "overview-all capture uses All")
	check(ranges[3] == "session", "overview-session capture uses Session")
	check(HuckDB.ui.chartRange == "7d", "shots does not persist harness chart range")
	check(HuckDB.latest == latestBefore, "demo sample is not written to latest")
	check(#HuckDB.history == historyBefore, "demo sample is not appended to history")
	api.fire("PLAYER_LOGOUT")
	check(type(HuckDB.ui.shots) == "table", "PLAYER_LOGOUT keeps the shots manifest")
	check(HuckDB.ui.shots.stepCount == 12, "logout flush keeps twelve steps")
	check(HuckDB.latest ~= latestBefore, "a logout after a shots run still saves its snapshot")
	check(HuckDB.latest.trigger == "logout", "that snapshot is a logout, not a reload")
	check(HuckDB.latest.character.name ~= "Elandria", "the logout snapshot holds live data, not the demo sample")
	check(#HuckDB.history == historyBefore + 1, "the logout after a shots run appends one history row")
	check(HuckDB.ui.windowX == 40, "shots does not clobber saved window x")
	check(HuckDB.ui.windowY == -25, "shots does not clobber saved window y")
	check(HuckFrame.sampleBadge:IsShown() ~= true, "SAMPLE DATA badge hides after the run")
	local sample = HuckSampleData.Build()
	check(type(sample.snapshot) == "table", "sample dataset builds a snapshot")
	check(sample.snapshot.trigger == "demo", "sample snapshot is labelled demo")
	check(sample.character.name == "Elandria", "sample character matches the Figma name")
	check(sample.snapshot.ledger.gap ~= true, "sample ledger interval is not flagged incomplete")
	check(sample.snapshot.ledger.complete == true, "sample ledger interval is complete")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.screenshotResult = "none"
	api.slash("shots")
	check(HuckShots.IsDemo() ~= true, "bare /huck shots is live data")
	check(HuckFrame.sampleBadge:IsShown() ~= true, "live shots do not show SAMPLE DATA")
	local liveBefore = HuckDB.latest
	local liveHistoryBefore = history_count()
	drive_shots()
	local live = HuckDB.ui.shots
	check(type(live) == "table", "live shots still write a manifest")
	check(live.demo ~= true, "live manifest is not demo")
	check(live.steps[1].status == "timeout", "missing screenshot event times out")
	api.fire("PLAYER_LOGOUT")
	check(HuckDB.latest ~= liveBefore, "a logout after live shots still saves its snapshot")
	check(HuckDB.latest.trigger == "logout", "the snapshot after live shots is a logout")
	check(history_count() == liveHistoryBefore + 1, "the logout after live shots appends one history row")
	api.screenshotResult = "succeed"

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local midHistory = history_count()
	api.slash("shots demo")
	check(HuckShots.IsRunning() == true, "mid-run logout starts shots")
	local waitedShot = 0
	while api.screenshotCount == 0 and waitedShot < 50 do
		if api.step() ~= true then
			break
		end
		waitedShot = waitedShot + 1
	end
	check(HuckShots.IsRunning() == true, "shots still running at logout")
	check(HuckShots.IsDemo() == true, "demo flag is on at logout")
	check(api.cvars.screenshotFormat == "png", "shots still uses png at logout")
	check(api.cvars.screenshotQuality == "10", "shots still uses quality 10 at logout")
	api.fire("PLAYER_LOGOUT")
	check(api.cvars.screenshotFormat == "jpeg", "logout during shots restores screenshotFormat")
	check(api.cvars.screenshotQuality == "3", "logout during shots restores screenshotQuality")
	check(latest() ~= nil and latest().trigger == "logout", "logout during shots still commits")
	check(latest().character.name == "Richard", "logout during shots is live data")
	check(latest().character.name ~= "Elandria", "logout during demo shots is not the sample character")
	check(history_count() == midHistory + 1, "logout during shots appends one live snapshot")
	local function contains_sample(value)
		if type(value) == "string" then
			if string.find(value, "demo-s1", 1, true) ~= nil then
				return true
			end
			if string.find(value, "Elandria", 1, true) ~= nil then
				return true
			end
			return false
		end
		if type(value) == "table" then
			local k, v = next(value)
			while k ~= nil do
				if contains_sample(k) or contains_sample(v) then
					return true
				end
				k, v = next(value, k)
			end
		end
		return false
	end
	check(contains_sample(latest()) == false, "logout during demo shots does not publish sample data")

	load_addon()
	HuckDB.ui = HuckDB.ui or {}
	HuckDB.ui.pendingShots = "demo"
	api.fire("PLAYER_ENTERING_WORLD", false, false)
	local waited = 0
	while HuckShots.IsRunning() ~= true and waited < 20 do
		if api.step() ~= true then
			break
		end
		waited = waited + 1
	end
	check(HuckShots.IsRunning() == true, "pendingShots demo runs after login")
	check(HuckDB.ui.pendingShots == nil, "pendingShots is cleared when the run starts")
	drive_shots()
	check(HuckDB.ui.shots.demo == true, "pending demo shots write a demo manifest")
end)

H.register("dashboard", "items_unpriced_filters_and_bank_retention", function()
	load_addon()
	api.install_auctionator()
	api.auctionPrices[4306] = 318
	api.auctionAges[4306] = 0
	api.itemInfo[4306] = { name = "Silk Cloth", quality = 1 }
	api.container[6][1] = {
		itemID = 4306,
		stackCount = 12,
		quality = 1,
		hyperlink = "item:4306",
		isBound = false,
	}
	open_bank()
	api.flush()
	close_bank()
	api.flush()
	local saved = latest()
	check(type(saved.bank) == "table" and type(saved.bank.items) == "table", "complete bank scan is saved")
	local savedSilk = false
	local i = 1
	while saved.bank.items ~= nil and i <= #saved.bank.items do
		if saved.bank.items[i].itemId == 4306 then
			savedSilk = true
		end
		i = i + 1
	end
	check(savedSilk == true, "saved bank scan includes the silk stack")
	HuckCapture.Invalidate()
	HuckCapture.Seed(saved)
	local selected = HuckCapture.Select()
	check(selected.source == "live", "Seed plus live refresh selects the live view")
	check(type(selected.snapshot) == "table" and type(selected.snapshot.bank) == "table", "live snapshot still has a bank section")
	local ranked = HuckItems.Rank(selected.snapshot, { location = "bank", binding = "unbound" })
	local silk
	i = 1
	while i <= #ranked.ranked do
		if ranked.ranked[i].itemId == 4306 then
			silk = ranked.ranked[i]
		end
		i = i + 1
	end
	check(silk ~= nil, "saved bank rows still rank after Seed plus live refresh")
	check(silk ~= nil and silk.unitPrice == 318, "saved bank prices still reach Items.Rank")
end)

H.register("dashboard", "profession_craft_classic_and_switch", function()
	load_addon()
	C_TradeSkillUI = nil
	api.profession = { professionName = "Enchanting", professionID = 333 }
	api.tradeSkillLine = nil
	api.crafts = {
		{
			name = "Enchant Bracer - Minor Health",
			craftType = "optimal",
			link = "|Henchant:7418|h[Enchant Bracer - Minor Health]|h",
		},
		{
			name = "Fake Enchant",
			craftType = "optimal",
			link = "|Henchant:30816|h[Fake Enchant]|h",
		},
	}
	api.craftSkillLine = "Enchanting"
	api.fire("CRAFT_SHOW")
	api.flush()
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "Craft API captures Enchanting")
	check(latest().recipes.scans[1].profession == "Enchanting", "Craft scan names Enchanting")
	api.fire("CRAFT_CLOSE")

	api.classicTradeSkills = {
		{ name = "Spice Bread", skillType = "optimal", itemLink = "|Hitem:30816|h[Spice Bread]|h" },
		{ name = "Charred Wolf Meat", skillType = "optimal" },
	}
	api.profession = { professionName = "Cooking", professionID = 185 }
	api.tradeSkillLine = "Cooking"
	api.fire("TRADE_SKILL_SHOW")
	api.flush()
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "Cooking scan keeps Enchanting")
	local bread = recipe_named(latest().recipes.items, "Spice Bread")
	check(bread ~= nil, "classic item-link-only Cooking recipe is stored")
	check(bread ~= nil and bread.recipeId == 30816, "item-link-only recipe uses the item id")
	check(bread ~= nil and bread.spellId == nil, "item-link-only recipe does not publish the item id as spellId")
	local cookingEnchant = 0
	local ri = 1
	while latest().recipes.items ~= nil and ri <= #latest().recipes.items do
		local row = latest().recipes.items[ri]
		if row.name == "Enchant Bracer - Minor Health" and row.profession == "Cooking" then
			cookingEnchant = cookingEnchant + 1
		end
		ri = ri + 1
	end
	check(cookingEnchant == 0, "closed Craft leftovers are not stored as Cooking")
	local meat = recipe_named(latest().recipes.items, "Charred Wolf Meat")
	check(meat ~= nil, "classic name-only Cooking recipe is stored")
	check(meat ~= nil and meat.recipeId == "Cooking:Charred Wolf Meat", "name-only recipe uses a profession+name key")
	check(recipe_named(latest().recipes.items, "Fake Enchant") ~= nil, "Enchanting spell id 30816 is stored")
	check(recipe_named(latest().recipes.items, "Fake Enchant").profession == "Enchanting", "same-number Craft recipe stays Enchanting")
	check(recipe_named(latest().recipes.items, "Spice Bread").profession == "Cooking", "same-number Cooking recipe stays Cooking")

	api.tradeSkillLine = "Enchanting"
	api.profession = { professionName = "Enchanting", professionID = 333 }
	api.fire("TRADE_SKILL_UPDATE")
	api.flush()
	local breadAfterUpdate = recipe_named(latest().recipes.items, "Spice Bread")
	check(breadAfterUpdate ~= nil and breadAfterUpdate.profession == "Cooking", "UPDATE does not relabel Cooking under a transitional name")
	local enchantedBread = 0
	ri = 1
	while latest().recipes.items ~= nil and ri <= #latest().recipes.items do
		local row = latest().recipes.items[ri]
		if row.name == "Spice Bread" and row.profession == "Enchanting" then
			enchantedBread = enchantedBread + 1
		end
		ri = ri + 1
	end
	check(enchantedBread == 0, "transitional UPDATE does not store Cooking recipes as Enchanting")
	api.tradeSkillLine = "Cooking"
	api.profession = { professionName = "Cooking", professionID = 185 }

	local cached = HuckDB.recipeCache
	api.tradeSkillReady = false
	api.classicTradeSkills = {}
	api.fire("TRADE_SKILL_CLOSE")
	api.profession = { professionName = "Cooking", professionID = 185 }
	api.fire("TRADE_SKILL_SHOW")
	api.fire("TRADE_SKILL_CLOSE")
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "not-ready close keeps Enchanting")
	check(recipe_named(latest().recipes.items, "Spice Bread") ~= nil, "not-ready close keeps Cooking")
	check(HuckDB.recipeCache == cached or recipe_named(HuckDB.recipeCache.items, "Enchant Bracer - Minor Health") ~= nil, "not-ready close does not wipe recipeCache")
	api.slash()
	cookingEnchant = 0
	ri = 1
	while latest().recipes.items ~= nil and ri <= #latest().recipes.items do
		local row = latest().recipes.items[ri]
		if row.name == "Enchant Bracer - Minor Health" and row.profession == "Cooking" then
			cookingEnchant = cookingEnchant + 1
		end
		if row.name == "Fake Enchant" and row.profession == "Cooking" then
			cookingEnchant = cookingEnchant + 1
		end
		ri = ri + 1
	end
	check(cookingEnchant == 0, "slash after close does not relabel leftover Craft rows as Cooking")

	reload_addon()
	api.tradeSkillReady = false
	C_TradeSkillUI = nil
	api.slash()
	check(recipe_named(latest().recipes.items, "Enchant Bracer - Minor Health") ~= nil, "reload still attaches cached Enchanting")
	check(recipe_named(latest().recipes.items, "Spice Bread") ~= nil, "reload still attaches cached Cooking")

	local source = read_file(root .. "/Huck/Huck.lua")
	check(string.find(source, "OpenTradeSkill", 1, true) == nil, "Huck never auto-opens trade skill windows")
	check(string.find(source, "CastSpellByName", 1, true) == nil, "Huck never casts profession spells")
end)

H.register("dashboard", "unified_home_scale_alignment", function()
	load_addon()
	api.level = 22
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local views = HuckOverview.views
	check(type(views) == "table", "Overview views exist")
	check(views.levelStrip:IsShown() ~= false, "levelling strip shows below 60")
	check(views.hero:IsShown() ~= false, "Unified Home shows the net worth card")
	check(views.modeSeg == nil, "mode switcher is absent on Overview")
	local actPoint = views.actionsCard.points[1]
	check(type(actPoint) == "table" and actPoint[4] == 584 and actPoint[5] == -12, "Do Next occupies the right split-pane top")
	local _, footerBottom, _, footerHeight = HuckFrame.footer:GetRect()
	local _, ledgerBottom = views.ledgerCard:GetRect()
	check(ledgerBottom >= footerBottom + footerHeight - 2, "Recent Ledger sits above the footer data-age bar")
	local ageChips = { views.ageMoney, views.ageInv, views.ageBank, views.agePrices }
	local ac = 1
	while ac < #ageChips do
		local left, _, width = ageChips[ac]:GetRect()
		local nextLeft = ageChips[ac + 1]:GetRect()
		check(left + width <= nextLeft, "data-age item " .. ac .. " ends before the next one starts")
		ac = ac + 1
	end
	ac = 1
	while ac <= #ageChips do
		local chip = ageChips[ac]
		check(chip:GetWidth() >= HuckTheme.TextWidth(chip.label) + 30, "data-age chip " .. ac .. " is wide enough for its text")
		ac = ac + 1
	end

	local function point_y(frame)
		local p = frame and frame.points and frame.points[1]
		if type(p) ~= "table" then
			return nil
		end
		return p[5]
	end

	local function assert_layout(label)
		local _, stripBottom = views.levelStrip:GetRect()
		local _, heroBottom, _, heroRectH = views.hero:GetRect()
		local heroY = point_y(views.hero)
		local heroH = views.hero:GetHeight()
		local brY = point_y(views.breakdownCard)
		local actY = point_y(views.actionsCard)
		local stripY = point_y(views.levelStrip)
		check(type(stripBottom) == "number" and type(heroBottom) == "number" and type(heroRectH) == "number", label .. ": strip and hero have resolved rects")
		check(stripBottom >= heroBottom + heroRectH, label .. ": levelling strip sits above the net worth card without overlapping")
		check(stripY == actY, label .. ": left and right columns share the top inset")
		check(type(brY) == "number" and (heroY - heroH) >= brY, label .. ": net worth card does not overlap value breakdown")
	end

	assert_layout("100%")
	local chips = HuckFrame.scaleChips
	check(type(chips) == "table" and #chips == 5, "scale presets are 80/90/100/110/120")
	local i = 1
	while i <= #chips do
		click(chips[i])
		local pct = "scale"
		if chips[i].label ~= nil and chips[i].label.GetText ~= nil then
			pct = chips[i].label:GetText() or pct
		end
		assert_layout(pct)
		i = i + 1
	end

	HuckOverview.SetDetail(true)
	local heroY = point_y(views.hero)
	local tableY = point_y(views.sessionTable)
	local heroBottom = heroY - views.hero:GetHeight()
	check(type(tableY) == "number" and type(heroBottom) == "number", "chart detail has a session table")
	check((tableY - heroBottom) <= 8, "chart detail does not cover the session table")
	check(views.ledgerCard:IsShown() ~= false, "chart detail keeps recent ledger on the right")
	HuckOverview.SetDetail(false)
end)

local function special_has(name)
	local i = 1
	while i <= #UISpecialFrames do
		if UISpecialFrames[i] == name then
			return true
		end
		i = i + 1
	end
	return false
end

H.register("dashboard", "live_panel_and_screenshot", function()
	local loaded, err = pcall(function()
		load_lua_folder("Huck", "HuckDB", function()
			api.unknownEvents = {
				PLAYER_TARGET_CHANGED = true,
				BAG_UPDATE_DELAYED = true,
				QUEST_WATCH_LIST_CHANGED = true,
				PLAYER_EQUIPMENT_CHANGED = true,
			}
		end)
	end)
	check(loaded == true, "addon loads when live-panel events are unknown")
	if loaded ~= true then
		check(false, "live panel unknown-event load error: " .. tostring(err))
		return
	end
	check(api.registered.BAG_UPDATE ~= true, "unknown live events do not register BAG_UPDATE at load")
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(HuckLivePanel.IsShown() == true, "panel still shows when optional events are unknown")
	check(api.registered.PLAYER_TARGET_CHANGED ~= true, "skips unknown PLAYER_TARGET_CHANGED")
	check(api.registered.BAG_UPDATE_DELAYED ~= true, "skips unknown BAG_UPDATE_DELAYED")
	check(api.registered.BAG_UPDATE == true, "falls back to BAG_UPDATE when DELAYED is unknown")

	load_addon()
	check(api.registered.BAG_UPDATE ~= true, "BAG_UPDATE stays unregistered at load")
	check(HuckCapture._live.families.bags.confirmed == false, "live families stay unconfirmed")
	check(HuckCapture._live.families.equipment.confirmed == false, "equipment family stays unconfirmed")
	check(HuckCapture._live.families.quests.confirmed == false, "quests family stays unconfirmed")
	local toc = read_file(root .. "/Huck/Huck.toc")
	local tocForever = read_file(root .. "/Huck/Huck_Forever.toc")
	check(string.find(toc, "LivePanel.lua", 1, true) ~= nil, "Huck.toc lists LivePanel.lua")
	check(string.find(tocForever, "LivePanel.lua", 1, true) ~= nil, "Huck_Forever.toc lists LivePanel.lua")
	check(BINDING_NAME_TOGGLEHUCKLIVEPANEL == "Toggle Huck live panel", "live panel binding label")
	check(BINDING_NAME_HUCKCAPTURESCREENSHOT == "Capture Huck live screenshot", "screenshot binding label")
	local xml = read_file(root .. "/Huck/Bindings.xml")
	check(string.find(xml, 'name="TOGGLEHUCKLIVEPANEL"', 1, true) ~= nil, "Bindings.xml names the live panel toggle")
	check(string.find(xml, 'name="HUCKCAPTURESCREENSHOT"', 1, true) ~= nil, "Bindings.xml names the screenshot action")
	check(string.find(xml, "Huck_ToggleLivePanel", 1, true) ~= nil, "live panel binding calls Huck_ToggleLivePanel")
	check(string.find(xml, "Huck_CaptureLiveScreenshot", 1, true) ~= nil, "screenshot binding calls Huck_CaptureLiveScreenshot")

	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(HuckLivePanel.IsShown() == true, "panel is shown by default after login")
	check(HuckLivePanelFrame:IsShown() == true, "HuckLivePanelFrame is shown")
	check(special_has("HuckLivePanelFrame") ~= true, "live panel is not in UISpecialFrames")
	check(api.registered.BAG_UPDATE ~= true, "shown panel prefers BAG_UPDATE_DELAYED")
	check(HuckLivePanelEvents.events.BAG_UPDATE_DELAYED == true, "shown panel registers BAG_UPDATE_DELAYED")
	check(HuckLivePanelEvents.events.PLAYER_TARGET_CHANGED == true, "shown panel registers PLAYER_TARGET_CHANGED")
	check(HuckCapture._live.families.bags.confirmed == false, "showing the panel does not confirm bag family")
	local rows = HuckLivePanelFrame.rows
	check(rows.xp.label:GetText() == "XP", "XP row is labelled")
	check(rows.xp.value:GetText() == "Lv 22", "XP shows current level")
	check(rows.xp.detail:GetText() == "100 / 20000 (1%)", "XP shows current / max as a number")
	check(rows.xp.rested:GetText() == "Rested 50", "XP shows rested when positive")
	check(rows.gold.label:GetText() == "Gold", "Gold row is labelled")
	check(rows.gold.money.copper == 12345, "Gold uses Theme.Money with live copper")
	check(rows.zone.label:GetText() == "Zone", "Zone row is labelled")
	check(rows.zone.value:GetText() == "Stormwind City / Trade District", "Zone shows zone and subzone")
	check(rows.coords.value:GetText() == "40.0, 60.0", "Coords are map percent")
	check(rows.target.value:GetText() == "None", "no target is None")
	check(rows.quest.value:GetText() == "The First Quest", "quest falls back to the log")
	check(rows.quest.detail:GetText() == "Ready", "complete quest summary is Ready")
	check(rows.quest.count:GetText() == "1 active", "quest count is labelled")
	api.quests[#api.quests + 1] = {
		isHeader = false,
		questLogIndex = 3,
		questID = 800,
		title = "Fresh Work",
		level = 3,
	}
	api.objectives[800] = {
		{ text = "Collect", type = "item", numFulfilled = 0, numRequired = 3, finished = false },
	}
	api.questComplete[800] = false
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Fresh Work", "a new incomplete quest beats a complete log fallback")
	api.quests[#api.quests] = nil
	api.objectives[800] = nil
	api.questComplete[800] = nil
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "The First Quest", "removing the new quest restores the complete fallback")
	api.quests[#api.quests + 1] = {
		isHeader = false,
		questLogIndex = 3,
		questID = 410,
		title = "Early Work",
		level = 3,
	}
	api.objectives[410] = {
		{ text = "Collect", type = "item", numFulfilled = 0, numRequired = 5, finished = false },
	}
	api.questComplete[410] = false
	api.quests[#api.quests + 1] = {
		isHeader = false,
		questLogIndex = 4,
		questID = 420,
		title = "Tracked Work",
		level = 4,
	}
	api.objectives[420] = {
		{ text = "Collect", type = "item", numFulfilled = 1, numRequired = 5, finished = false },
	}
	api.questComplete[420] = false
	api.superTrackedQuestID = 420
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Tracked Work", "super-tracked quest is preferred over the first incomplete")
	api.objectives[420][1].numFulfilled = 2
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Tracked Work", "super-tracked quest still wins after it progresses")
	api.superTrackedQuestID = nil
	api.questWatches = {}
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Tracked Work", "progress while super-tracked stays selected after the track is cleared")
	api.superTrackedQuestID = 420
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	api.objectives[410][1].numFulfilled = 1
	api.objectives[420][1].numFulfilled = 3
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	api.superTrackedQuestID = nil
	api.questWatches = {}
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Tracked Work", "watched progress keeps focus when an earlier log row also moved")
	api.quests[#api.quests] = nil
	api.quests[#api.quests] = nil
	api.objectives[410] = nil
	api.objectives[420] = nil
	api.questComplete[410] = nil
	api.questComplete[420] = nil
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "The First Quest", "removing the tracked pair restores the complete fallback")
	check(rows.bags.value:GetText() == "3/4 free", "bags show free/total")
	check(rows.recent.value:GetText() == "No changes yet", "recent starts empty")
	check(rows.bank.value:GetText() == "Bank not yet scanned", "bank provenance is honest")
	check(HuckLivePanelFrame.statusChip.label:GetText() == "Live", "status chip starts Live")

	api.level = 60
	api.fire("PLAYER_LEVEL_UP")
	check(rows.xp.value:GetText() == "Lv 60  Max level", "level 60 is max-level copy")
	api.level = 22
	api.fire("PLAYER_XP_UPDATE")

	api.zone = "|cff00ff00Elwynn|r Forest"
	api.subzone = "|cffaabbccNorthshire|r"
	api.fire("ZONE_CHANGED")
	check(rows.zone.value:GetText() == "Elwynn Forest / Northshire", "zone markup is stripped")
	api.zone = "Stormwind City"
	api.subzone = "Trade District"
	api.inInstance = true
	api.fire("ZONE_CHANGED_NEW_AREA")
	check(string.find(rows.zone.value:GetText(), "(instance)", 1, true) ~= nil, "instance zone is labelled")
	check(rows.coords.value:GetText() == "Unavailable", "instance coords stay Unavailable")
	api.inInstance = false
	api.fire("ZONE_CHANGED")
	check(rows.coords.value:GetText() == "40.0, 60.0", "open-world coords return")

	api.target = { exists = true, isSelf = true }
	api.fire("PLAYER_TARGET_CHANGED")
	check(rows.target.value:GetText() == "Self", "self target is Self")
	api.target = { exists = true, isPlayer = true, name = "OtherPlayer", level = 30 }
	api.fire("PLAYER_TARGET_CHANGED")
	check(rows.target.value:GetText() == "Player  Lv 30", "other players omit their name")
	api.target = { exists = true, name = "Murloc Raider", level = 12, classification = "elite" }
	api.fire("PLAYER_TARGET_CHANGED")
	check(rows.target.value:GetText() == "Murloc Raider  Lv 12  Elite", "NPC target includes level and classification")
	api.target = { exists = true, name = "HiddenMob", secret = true }
	api.secrets[api.target.name] = true
	api.inCombat = true
	api.fire("PLAYER_TARGET_CHANGED")
	check(rows.target.value:GetText() == "Hidden (combat)", "secret target in combat is Hidden (combat)")
	api.secrets[api.target.name] = nil
	api.target = nil
	api.inCombat = false
	api.fire("PLAYER_TARGET_CHANGED")
	check(rows.target.value:GetText() == "None", "cleared target is None")

	api.quests[#api.quests + 1] = {
		isHeader = false,
		questLogIndex = 3,
		questID = 600,
		title = "Watched Work",
		level = 5,
	}
	api.objectives[600] = {
		{ text = "Collect", type = "item", numFulfilled = 2, numRequired = 5, finished = false },
	}
	api.questComplete[600] = false
	api.superTrackedQuestID = 600
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Watched Work", "super-tracked quest is preferred")
	check(rows.quest.detail:GetText() == "2/5", "quest objective is have/need")
	check(rows.quest.count:GetText() == "2 active", "active quest count updates")

	api.superTrackedQuestID = 0
	api.questWatches = { 600 }
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Watched Work", "zero super-track falls through to watched quest")

	api.superTrackedQuestID = nil
	api.questWatches = {}
	api.quests[#api.quests + 1] = {
		isHeader = false,
		questLogIndex = 4,
		questID = 700,
		title = "Later Work",
		level = 6,
	}
	api.objectives[700] = {
		{ text = "Collect", type = "item", numFulfilled = 0, numRequired = 4, finished = false },
	}
	api.questComplete[700] = false
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Watched Work", "first incomplete quest is used without a watch")

	api.objectives[700][1].numFulfilled = 1
	api.fire("QUEST_LOG_UPDATE")
	api.flush()
	check(rows.quest.value:GetText() == "Later Work", "progress this session beats the first incomplete quest")
	check(rows.quest.detail:GetText() == "1/4", "progressed quest shows the new have/need")
	api.target = { exists = true, name = "Murloc Raider", level = 12, classification = "elite" }
	api.fire("PLAYER_TARGET_CHANGED")
	check(rows.quest.value:GetText() == "Later Work", "progressed quest stays selected across a light refresh")
	api.target = nil
	api.fire("PLAYER_TARGET_CHANGED")

	local beforeHistory = history_count()
	local beforeReload = api.reloadCount
	local beforeTel = telemetry_snapshot_count()
	local savedLatest = HuckDB.latest
	api.container[0][2] = {
		itemID = 2589,
		stackCount = 3,
		quality = 1,
		hyperlink = "item:2589",
		isBound = false,
	}
	api.fire("BAG_UPDATE_DELAYED")
	api.fire("BAG_UPDATE_DELAYED")
	api.fire("BAG_UPDATE_DELAYED")
	api.flush()
	check(string.find(rows.recent.value:GetText(), "+3 Linen Cloth", 1, true) ~= nil, "bag burst becomes one recent gain")
	check(rows.bags.value:GetText() == "2/4 free", "bag occupancy updates once after the burst")
	api.inventory[1] = nil
	api.fire("PLAYER_EQUIPMENT_CHANGED")
	api.flush()
	check(string.find(rows.recent.value:GetText(), "Unequipped Test Helm", 1, true) ~= nil, "unequip is recorded")
	check(history_count() == beforeHistory, "live panel never writes a snapshot")
	check(api.reloadCount == beforeReload, "live panel never reloads")
	check(telemetry_snapshot_count() == beforeTel, "live panel never writes telemetry")
	check(HuckDB.latest == savedLatest, "live panel does not replace latest")

	api.inCombat = true
	api.fire("PLAYER_REGEN_DISABLED")
	api.container[0][3] = {
		itemID = 6948,
		stackCount = 1,
		quality = 1,
		hyperlink = "item:6948",
		isBound = true,
	}
	api.fire("BAG_UPDATE_DELAYED")
	api.flush()
	check(HuckLivePanelFrame.statusChip.label:GetText() == "Combat deferred", "combat defers bag rescans")
	check(string.find(rows.recent.value:GetText() or "", "Hearthstone", 1, true) == nil, "combat does not apply bag diffs")
	api.inCombat = false
	api.fire("PLAYER_REGEN_ENABLED")
	api.flush()
	check(string.find(rows.recent.value:GetText(), "+1 Hearthstone", 1, true) ~= nil, "regen flushes the deferred bag scan")

	HuckDB.bankCache = {
		name = api.name,
		realm = api.realm,
		cachedServerTime = api.serverTime - 3600,
	}
	HuckLivePanel.OnBankUpdated()
	check(rows.bank.value:GetText() == "Bank cached 1h", "bank age uses cachedServerTime")
	api.fire("BANKFRAME_OPENED")
	check(rows.bank.value:GetText() == "Bank open", "open bank is labelled open")
	api.fire("BANKFRAME_CLOSED")
	check(rows.bank.value:GetText() == "Bank cached 1h", "closed bank returns to cached age")

	local hiddenPref = HuckDB.ui.livePanelHidden
	beforeHistory = history_count()
	beforeReload = api.reloadCount
	HuckLivePanel.HideForShots()
	check(HuckLivePanel.IsShown() ~= true, "shots hide the live panel")
	check(HuckDB.ui.livePanelHidden == hiddenPref, "shots do not persist livePanelHidden")
	check(HuckLivePanelEvents.events.BAG_UPDATE_DELAYED ~= true, "hiding unregisters busy events")
	HuckLivePanel.RestoreAfterShots()
	check(HuckLivePanel.IsShown() == true, "shots restore the previous shown state")

	api.slash("panel hide")
	check(HuckLivePanel.IsShown() ~= true, "/huck panel hide closes the panel")
	check(HuckDB.ui.livePanelHidden == true, "hide persists livePanelHidden")
	check(history_count() == beforeHistory, "panel hide does not snapshot")
	check(api.reloadCount == beforeReload, "panel hide does not reload")
	api.slash("panel")
	check(HuckLivePanel.IsShown() == true, "/huck panel toggles the panel back on")
	api.slash("panel scale 110")
	check(math.abs((HuckDB.ui.livePanelScale or 0) - 1.1) < 0.001, "scale 110 stores 1.1")
	api.slash("panel reset")
	check(HuckDB.ui.livePanelScale == 1, "reset restores scale 1")
	check(HuckDB.ui.livePanelHidden == false, "reset shows the panel")
	check(HuckLivePanel.IsShown() == true, "reset leaves the panel shown")
	check(history_count() == beforeHistory, "panel commands do not snapshot")
	check(api.reloadCount == beforeReload, "panel commands do not reload")

	local shots = api.screenshotCount
	check(Huck_CaptureLiveScreenshot() == true, "screenshot hotkey is available")
	api.flush()
	check(api.screenshotCount == shots + 1, "screenshot hotkey calls Screenshot")
	check(api.reloadCount == beforeReload, "screenshot hotkey does not reload")
	local savedRunning = HuckShots.IsRunning
	HuckShots.IsRunning = function()
		return true
	end
	check(Huck_CaptureLiveScreenshot() == false, "screenshot hotkey refuses while shots run")
	HuckShots.IsRunning = savedRunning
	local savedShot = Screenshot
	Screenshot = nil
	check(Huck_CaptureLiveScreenshot() == false, "missing Screenshot API returns false")
	Screenshot = savedShot

	load_addon()
	api.inCombat = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(HuckLivePanel.IsShown() ~= true, "lockdown defers first frame creation")
	api.inCombat = false
	api.fire("PLAYER_REGEN_ENABLED")
	api.flush()
	check(HuckLivePanel.IsShown() == true, "regen creates the deferred panel")

	load_addon()
	HuckDB.ui = HuckDB.ui or {}
	HuckDB.ui.livePanelHidden = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(HuckLivePanel.IsShown() ~= true, "saved hide keeps the panel closed")
	api.slash("panel show")
	check(HuckLivePanel.IsShown() == true, "/huck panel show reopens it")

	local onUpdate = HuckLivePanelFrame.scripts and HuckLivePanelFrame.scripts.OnUpdate
	check(type(onUpdate) == "function", "live panel has an OnUpdate ticker")
	api.now = api.now + 12
	onUpdate(HuckLivePanelFrame, 2)
	check(
		HuckLivePanelFrame.statusChip.label:GetText() == "Updated 12s",
		"idle 2s tick ages status chip to Updated <age>"
	)
	api.x = 0.77
	api.now = api.now + 2
	onUpdate(HuckLivePanelFrame, 2)
	check(
		HuckLivePanelFrame.statusChip.label:GetText() == "Live",
		"coord change on 2s tick refreshes status chip back to Live"
	)

	local savedExists = UnitExists
	local savedSecret = issecretvalue
	UnitExists = function()
		return "secret-exists"
	end
	issecretvalue = function(v)
		return v == "secret-exists"
	end
	api.inCombat = true
	api.fire("PLAYER_TARGET_CHANGED")
	check(HuckLivePanelFrame.rows.target.value:GetText() == "Hidden (combat)", "secret UnitExists in combat shows Hidden (combat)")
	api.inCombat = false
	api.fire("PLAYER_TARGET_CHANGED")
	check(HuckLivePanelFrame.rows.target.value:GetText() == "Unavailable", "secret UnitExists out of combat shows Unavailable")
	UnitExists = savedExists
	issecretvalue = savedSecret

	local savedContainer = C_Container
	C_Container = nil
	HuckLivePanel.RefreshNow()
	check(HuckLivePanelFrame.rows.bags.value:GetText() == "Unavailable", "missing C_Container renders Bags as Unavailable")
	C_Container = savedContainer
end)

do
local function test_typed_fields_share_one_visible_style()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	local views = HuckOverview.views
	local boxes = {
		{ "savings goal", views.savingsBox },
	}
	local i = 1
	while i <= #boxes do
		local label, box = boxes[i][1], boxes[i][2]
		check(type(box) == "table", label .. " box exists")
		if type(box) == "table" then
			check(box.themeInput == true, label .. " box uses the shared text input style")
			check(type(box.themeSize) == "number" and box.themeSize >= 11, label .. " box has a font before any text is set")
			check(box.themeFill ~= nil, label .. " box has a fill")
			check(box.themeBorder ~= nil, label .. " box has a border")
		end
		i = i + 1
	end
end

H.register("dashboard", "typed_fields_share_one_visible_style", test_typed_fields_share_one_visible_style)

end

do
	H.register("dashboard", "title_bar_buttons_above_chrome_and_mouse_enabled_title", function()
		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		api.slash("show")

		local title = HuckFrame.titleBar
		local buttons = {
			{ name = "Settings", frame = HuckFrame.settingsBtn },
			{ name = "collapse", frame = HuckFrame.titleCollapseBtn },
			{ name = "close", frame = HuckFrame.closeBtn },
		}
		local driver = HuckThemeMotion.Driver()
		check(driver ~= nil and driver.mouseEnabled == false, "theme motion driver does not take mouse input")
		check(title ~= nil and title.mouseEnabled == true, "title bar stays mouse-enabled for drag and double-click")

		local themes = HuckTheme.ListThemes()
		local ti = 1
		while ti <= #themes do
			local id = themes[ti].id
			HuckTheme.SetTheme(id)
			local spec = HuckTheme.GetTheme(id)
			local chromeKey = (spec ~= nil and spec.chromeKey) or (id .. "Chrome")
			local chrome = HuckFrame[chromeKey]
			local overlay = chrome ~= nil and chrome.overlay or nil
			if overlay ~= nil and overlay:IsShown() == true then
				check(overlay.mouseEnabled == false, id .. " biome chrome overlay does not take mouse input")
				check(title:GetFrameLevel() > overlay:GetFrameLevel(), id .. " title bar sits above biome chrome overlay")
				check(driver:GetFrameLevel() < overlay:GetFrameLevel(), id .. " motion driver sits below biome chrome overlay")
			end
			local bi = 1
			while bi <= #buttons do
				local btn = buttons[bi].frame
				local label = buttons[bi].name
				check(btn ~= nil and btn.mouseEnabled == true, id .. " " .. label .. " button is mouse-enabled")
				check(
					btn:GetFrameLevel() > title:GetFrameLevel(),
					id .. " " .. label .. " button sits above the mouse-enabled title bar"
				)
				if overlay ~= nil and overlay:IsShown() == true then
					check(
						btn:GetFrameLevel() > overlay:GetFrameLevel(),
						id .. " " .. label .. " button sits above biome chrome overlay"
					)
				end
				bi = bi + 1
			end
			ti = ti + 1
		end
	end)
end

do
	local function huck_lines(tooltip)
		local out = {}
		local lines = tooltip and tooltip.lines
		if type(lines) ~= "table" then
			return out
		end
		local i = 1
		while i <= #lines do
			local line = lines[i]
			local left = line and line.left
			local right = line and line.right
			local isHuck = false
			if type(left) == "string" then
				if string.find(left, "|cffFFD100Huck|r", 1, true) ~= nil
					or string.sub(left, 1, 9) == "|cff4A5066"
					or left == "AH price"
					or string.find(left, "Interface\\Buttons\\WHITE8X8", 1, true) ~= nil
				then
					isHuck = true
				end
			end
			if type(right) == "string" and string.find(right, "% of best", 1, true) ~= nil then
				isHuck = true
			end
			if isHuck then
				out[#out + 1] = line
			end
			i = i + 1
		end
		return out
	end

	local function blob(lines)
		local parts = {}
		local i = 1
		while i <= #lines do
			parts[#parts + 1] = tostring(lines[i].left or "")
			parts[#parts + 1] = tostring(lines[i].right or "")
			i = i + 1
		end
		return table.concat(parts, "\n")
	end

	local function paint_bag(itemId, isBound, count, link)
		api.container[0] = {
			[1] = {
				itemID = itemId,
				stackCount = count or 1,
				hyperlink = link or ("item:" .. tostring(itemId)),
				isBound = isBound == true,
			},
		}
		GameTooltip.lines = { { left = "ItemTree ilvl 18 Equipped" } }
		GameTooltip.info = { getterName = "GetBagItem", getterArgs = { 0, 1 } }
		api.fire_item_tooltip(GameTooltip)
		return huck_lines(GameTooltip)
	end

	local function assert_clean(text, label)
		local banned = {
			"skill-up",
			"credit unavailable",
			"scoring copper alone",
			"Bags",
			"ilvl",
			"Equipped",
			"stale",
			"cached",
			"unknown age",
			"Soulbound",
			"Vendor unavailable",
			"AH unavailable",
			"Need Enchanting",
			"low AH sell rate",
		}
		local i = 1
		while i <= #banned do
			check(string.find(text, banned[i], 1, true) == nil, label .. " omits " .. banned[i])
			i = i + 1
		end
	end

	H.register("dashboard", "minimal_tooltip_sell_on_ah_has_header_price_and_vendor_bar", function()
		load_addon()
		api.install_auctionator()
		local linen = {
			itemId = 2589,
			name = "Linen Cloth",
			quality = 1,
			count = 20,
			classID = 7,
			bound = false,
			link = "item:2589",
		}
		local model = HuckAdvice.Compute(advice_snapshot({ linen }, {
			{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
		}), sell_opts({ [2589] = 13 }))
		local row = find_advice(model.items, 2589, "bags")
		check(row ~= nil and row.verdict == "ah", "priced unbound linen is SELL ON AH")
		local lines = paint_bag(2589, false, 20, "item:2589")
		check(#lines == 4, "SELL ON AH paints divider, header, AH price and bar")
		check(GameTooltip.lines[1].left == "ItemTree ilvl 18 Equipped", "Huck block sits under ItemTree lines")
		check(string.find(lines[1].left, "|cff4A5066", 1, true) ~= nil, "first Huck row is the divider")
		check(string.find(lines[1].left, "WHITE8X8:1:200:0:0:8:8:0:8:0:8:74:80:102", 1, true) ~= nil, "divider tints WHITE8X8 to #4A5066")
		check(string.find(lines[2].left, HuckTooltip.HEADER_MARK, 1, true) ~= nil, "header names Huck in gold")
		check(string.find(lines[2].left, HuckTooltip.ICON, 1, true) ~= nil, "header uses the Huck icon fallback")
		check(string.find(lines[2].right, "[ SELL ON AH ]", 1, true) ~= nil, "header pill is SELL ON AH")
		check(string.find(lines[2].right, "|cff56B4E9", 1, true) ~= nil, "SELL ON AH pill uses #56B4E9")
		check(lines[3].left == HuckTooltip.AH_LABEL, "AH price label is on the left")
		check(lines[3].right == GetCoinTextureString(1234), "AH price uses GetCoinTextureString")
		check(string.find(lines[4].left, "Interface\\Buttons\\WHITE8X8:5:60:0:0:8:8:0:8:0:8:42:45:58", 1, true) ~= nil, "bar is a 60x5 WHITE8X8 strip tinted #2A2D3A")
		local pct = math.floor(row.runnerCopper / row.bestCopper * 100 + 0.5)
		check(string.find(lines[4].right, "Vendor " .. tostring(pct) .. "% of best", 1, true) ~= nil, "bar names Vendor as percent of best")
		check(string.find(lines[4].right, "|cff56B4E9", 1, true) ~= nil, "bar label uses the SELL ON AH colour")
		assert_clean(blob(lines), "SELL ON AH tooltip")
		local hover = HuckAdvice.ItemHoverLines(row)
		check(string.find(table.concat(hover, "\n"), "Bags", 1, true) ~= nil, "Advice hover still has location detail")
	end)

	H.register("dashboard", "minimal_tooltip_vendor_soulbound_is_header_only", function()
		load_addon()
		api.install_auctionator()
		local boundLinen = {
			itemId = 2589,
			name = "Linen Cloth",
			quality = 1,
			count = 20,
			classID = 7,
			bound = true,
			link = "item:2589",
		}
		local model = HuckAdvice.Compute(advice_snapshot({ boundLinen }, {
			{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
		}), sell_opts({ [2589] = 13 }))
		local row = find_advice(model.items, 2589, "bags")
		check(row ~= nil and row.verdict == "vendor", "soulbound linen vendors")
		local lines = paint_bag(2589, true, 20, "item:2589")
		check(#lines == 2, "VENDOR soulbound paints divider and header only")
		check(string.find(lines[2].right, "[ VENDOR ]", 1, true) ~= nil, "header pill is VENDOR")
		check(string.find(lines[2].right, "|cffA8ABB3", 1, true) ~= nil, "VENDOR pill uses #A8ABB3")
		local text = blob(lines)
		check(string.find(text, "AH price", 1, true) == nil, "VENDOR soulbound drops the AH price row")
		check(string.find(text, "% of best", 1, true) == nil, "VENDOR soulbound drops the bar")
		assert_clean(text, "VENDOR tooltip")
	end)

	H.register("dashboard", "minimal_tooltip_disenchant_has_ah_price_and_ah_bar", function()
		load_addon()
		api.install_auctionator()
		api.itemInfo[4304] = { name = "Green Cap", quality = 2, itemLevel = 18, classID = 4 }
		api.auctionPrices[4304] = 100
		local green = {
			itemId = 4304,
			name = "Green Cap",
			quality = 2,
			count = 1,
			classID = 4,
			itemLevel = 18,
			requiredSkill = 1,
			bound = false,
			link = "item:4304",
		}
		local prices = material_prices()
		prices[#prices + 1] = { itemId = 4304, unitPrice = 100, vendorPrice = 20, age = 0 }
		local model = HuckAdvice.Compute(advice_snapshot({ green }, prices), listing_opts({
			table = validated_yield_table(),
			enchantingSkill = 100,
			disenchantKnown = true,
			upgradeStatus = { [4304] = "none" },
			listingMinCopper = 0,
		}))
		local row = find_advice(model.items, 4304, "bags")
		check(row ~= nil and row.verdict == "disenchant", "validated green disenchants")
		local lines = paint_bag(4304, false, 1, "item:4304")
		check(#lines == 4, "DISENCHANT paints divider, header, AH price and bar")
		check(string.find(lines[2].right, "[ DISENCHANT ]", 1, true) ~= nil, "header pill is DISENCHANT")
		check(string.find(lines[2].right, "|cffB970F5", 1, true) ~= nil, "DISENCHANT pill uses #B970F5")
		check(lines[3].left == HuckTooltip.AH_LABEL, "DISENCHANT keeps the AH price row")
		check(lines[3].right == GetCoinTextureString(100), "DISENCHANT AH price uses GetCoinTextureString")
		local pct = math.floor(row.runnerCopper / row.bestCopper * 100 + 0.5)
		check(string.find(lines[4].right, "AH " .. tostring(pct) .. "% of best", 1, true) ~= nil, "bar names AH as percent of best")
		assert_clean(blob(lines), "DISENCHANT tooltip")
	end)

	H.register("dashboard", "minimal_tooltip_keep_has_header_and_ah_price_without_bar", function()
		load_addon()
		api.install_auctionator()
		local linen = {
			itemId = 2589,
			name = "Linen Cloth",
			quality = 1,
			count = 20,
			classID = 7,
			bound = false,
			link = "item:2589",
		}
		local model = HuckAdvice.Compute(advice_snapshot({ linen }, {
			{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
		}), listing_opts({ keepItems = { [2589] = true } }))
		local row = find_advice(model.items, 2589, "bags")
		check(row ~= nil and row.verdict == "keep", "keep-all linen stays KEEP")
		local lines = paint_bag(2589, false, 20, "item:2589")
		check(#lines == 3, "KEEP paints divider, header and AH price")
		check(string.find(lines[2].right, "[ KEEP ]", 1, true) ~= nil, "header pill is KEEP")
		check(string.find(lines[2].right, "|cffF0E442", 1, true) ~= nil, "KEEP pill uses #F0E442")
		check(lines[3].left == HuckTooltip.AH_LABEL, "KEEP keeps the AH price row")
		check(string.find(blob(lines), "% of best", 1, true) == nil, "KEEP drops the bar")
		assert_clean(blob(lines), "KEEP tooltip")
	end)

	H.register("dashboard", "minimal_tooltip_dedupes_and_clears_and_skips_unowned", function()
		load_addon()
		api.install_auctionator()
		local linen = {
			itemId = 2589,
			name = "Linen Cloth",
			quality = 1,
			count = 20,
			classID = 7,
			bound = false,
			link = "item:2589",
		}
		HuckAdvice.Compute(advice_snapshot({ linen }, {
			{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
		}), sell_opts({ [2589] = 13 }))
		local first = paint_bag(2589, false, 20, "item:2589")
		api.fire_item_tooltip(GameTooltip)
		check(#huck_lines(GameTooltip) == #first, "repeated post-calls leave one Huck block")
		local beforeSecret = #GameTooltip.lines
		local si = 1
		while si <= #GameTooltip.lines do
			GameTooltip.lines[si].left = "secret-huck-line"
			GameTooltip.lines[si].right = "secret-huck-line"
			si = si + 1
		end
		api.secrets["secret-huck-line"] = true
		api.fire_item_tooltip(GameTooltip)
		check(#GameTooltip.lines == beforeSecret, "unreadable existing lines do not stack another Huck block")
		api.secrets["secret-huck-line"] = nil
		if GameTooltip.scripts.OnTooltipCleared then
			GameTooltip.scripts.OnTooltipCleared(GameTooltip)
		end
		check(#huck_lines(GameTooltip) == 0, "OnTooltipCleared strips the Huck block")

		GameTooltip.lines = {}
		GameTooltip.info = { getterName = "GetHyperlink", getterArgs = { "item:2589" } }
		api.fire_item_tooltip(GameTooltip)
		check(#huck_lines(GameTooltip) == 0, "hyperlink tooltips do not get the Huck block")

		ShoppingTooltip1.lines = {}
		ShoppingTooltip1.info = { getterName = "GetBagItem", getterArgs = { 0, 1 } }
		api.fire_item_tooltip(ShoppingTooltip1)
		check(#huck_lines(ShoppingTooltip1) == 0, "comparison tooltips do not get the Huck block")

		GameTooltip.lines = {}
		GameTooltip.info = { getterName = "GetBagItem", getterArgs = { 0, 1 }, excludeLines = true }
		api.fire_item_tooltip(GameTooltip)
		check(#huck_lines(GameTooltip) == 0, "excludeLines skips the Huck block")

		ItemRefTooltip.lines = { { left = "ItemTree" } }
		ItemRefTooltip.info = { getterName = "GetBagItem", getterArgs = { 0, 1 } }
		api.container[0][1] = {
			itemID = 2589,
			stackCount = 20,
			hyperlink = "item:2589",
			isBound = false,
		}
		api.fire_item_tooltip(ItemRefTooltip)
		check(#huck_lines(ItemRefTooltip) >= 2, "ItemRefTooltip accepts the same bag-slot block")

		local name = GameTooltip:GetName()
		paint_bag(2589, false, 20, "item:2589")
		local header = _G[name .. "TextLeft" .. tostring(#GameTooltip.lines - 2)]
			or _G[name .. "TextLeft2"]
		if type(header) == "table" then
			check(header.fontObject == GameFontNormal, "header uses GameFontNormal")
		end
	end)
end

do
	(function()
		local function huck_lines(tooltip)
			local out = {}
			local lines = tooltip and tooltip.lines
			if type(lines) ~= "table" then
				return out
			end
			local i = 1
			while i <= #lines do
				local line = lines[i]
				local left = line and line.left
				local right = line and line.right
				local isHuck = false
				if type(left) == "string" then
					if string.find(left, "|cffFFD100Huck|r", 1, true) ~= nil
						or string.sub(left, 1, 9) == "|cff4A5066"
						or left == "AH price"
						or string.find(left, "Interface\\Buttons\\WHITE8X8", 1, true) ~= nil
					then
						isHuck = true
					end
				end
				if type(right) == "string" and string.find(right, "% of best", 1, true) ~= nil then
					isHuck = true
				end
				if isHuck then
					out[#out + 1] = line
				end
				i = i + 1
			end
			return out
		end

		local function blob(lines)
			local parts = {}
			local i = 1
			while i <= #lines do
				parts[#parts + 1] = tostring(lines[i].left or "")
				parts[#parts + 1] = tostring(lines[i].right or "")
				i = i + 1
			end
			return table.concat(parts, "\n")
		end

		local function seed_linen()
			api.install_auctionator()
			api.container[0] = {
				[1] = {
					itemID = 2589,
					stackCount = 20,
					hyperlink = "item:2589",
				},
			}
			HuckAdvice.Compute(advice_snapshot({
				{
					itemId = 2589,
					name = "Linen Cloth",
					quality = 1,
					count = 20,
					classID = 7,
					bound = false,
					link = "item:2589",
				},
			}, {
				{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
			}), sell_opts({ [2589] = 13 }))
		end

		local function clear_tooltip_info()
			GameTooltip.info = nil
			GameTooltip.processingInfo = nil
			GameTooltip.data = nil
			GameTooltip.lines = { { left = "ItemTree ilvl 18 Equipped" } }
		end

		H.register("dashboard", "tooltip_uses_post_call_data_when_tooltip_has_no_info", function()
			load_addon()
			seed_linen()
			clear_tooltip_info()
			api.fire_item_tooltip(GameTooltip, { getterName = "GetBagItem", getterArgs = { 0, 1 } })
			check(#huck_lines(GameTooltip) >= 2, "post-call data alone paints the Huck block")
		end)

		H.register("dashboard", "tooltip_post_call_reads_owner_bag_button", function()
			load_addon()
			seed_linen()
			clear_tooltip_info()
			local bags = CreateFrame("Frame", "ContainerFrameCombinedBags")
			local btn = api.make_bag_button(bags, 0, 1)
			GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
			GameTooltip.lines = { { left = "ItemTree ilvl 18 Equipped" } }
			api.fire_item_tooltip(GameTooltip)
			check(#huck_lines(GameTooltip) >= 2, "post-call with a GetBagID owner paints the Huck block")
		end)

		H.register("dashboard", "tooltip_on_set_item_reads_container_frame_owner", function()
			load_lua_folder("Huck", "HuckDB", function()
				TooltipDataProcessor = nil
			end)
			seed_linen()
			clear_tooltip_info()
			local parent = CreateFrame("Frame", "ContainerFrame1")
			parent:SetID(0)
			local btn = CreateFrame("Button", nil, parent)
			btn:SetID(1)
			GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
			GameTooltip.lines = { { left = "ItemTree ilvl 18 Equipped" } }
			check(api.fire_tooltip_set_item(GameTooltip) == true, "OnTooltipSetItem is registered without TooltipDataProcessor")
			check(#huck_lines(GameTooltip) >= 2, "OnTooltipSetItem with a ContainerFrame owner paints the Huck block")
		end)

		H.register("dashboard", "tooltip_merchant_owner_does_not_reuse_backpack_slot", function()
			load_addon()
			seed_linen()
			clear_tooltip_info()
			local merchant = CreateFrame("Frame", "MerchantFrame")
			merchant:SetID(0)
			local btn = CreateFrame("Button", nil, merchant)
			btn:SetID(1)
			GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
			GameTooltip.lines = { { left = "Merchant item" } }
			api.fire_item_tooltip(GameTooltip)
			check(#huck_lines(GameTooltip) == 0, "a merchant owner does not paint backpack advice")
			api.fire_item_tooltip(GameTooltip, { getterName = "GetBagItem", getterArgs = { 0, 1 } })
			check(#huck_lines(GameTooltip) >= 2, "a later SetBagItem post-call can still paint after a merchant miss")
		end)

		H.register("dashboard", "tooltip_set_bag_item_hook_supplies_slot_without_info", function()
			load_addon()
			seed_linen()
			clear_tooltip_info()
			GameTooltip:SetBagItem(0, 1)
			api.fire_item_tooltip(GameTooltip)
			check(#huck_lines(GameTooltip) >= 2, "SetBagItem hook paints the Huck block without tooltip.info")
		end)

		H.register("dashboard", "tooltip_hyperlink_does_not_reuse_set_bag_item_slot", function()
			load_addon()
			seed_linen()
			clear_tooltip_info()
			GameTooltip:SetBagItem(0, 1)
			GameTooltip.info = { getterName = "GetHyperlink", getterArgs = { "item:2589" } }
			api.fire_item_tooltip(GameTooltip)
			check(#huck_lines(GameTooltip) == 0, "a hyperlink getter does not reuse the SetBagItem slot")
		end)

		H.register("dashboard", "tooltip_paints_when_isbound_and_does_item_exist_are_nil", function()
			load_addon()
			seed_linen()
			C_Item.DoesItemExist = nil
			C_Item.IsBound = nil
			clear_tooltip_info()
			api.fire_item_tooltip(GameTooltip, { getterName = "GetBagItem", getterArgs = { 0, 1 } })
			check(#huck_lines(GameTooltip) >= 2, "missing DoesItemExist and IsBound still paints the Huck block")
			check(string.find(blob(huck_lines(GameTooltip)), "[ SELL ON AH ]", 1, true) ~= nil, "unknown bind still matches the unbound advice row")
		end)

		H.register("dashboard", "tooltip_builds_advice_model_when_none_exists_yet", function()
			load_addon()
			api.install_auctionator()
			HuckAdvice.lastModel = nil
			HuckDB.latest = advice_snapshot({
				{
					itemId = 2589,
					name = "Linen Cloth",
					quality = 1,
					count = 20,
					classID = 7,
					bound = false,
					link = "item:2589",
				},
			}, {
				{ itemId = 2589, unitPrice = 1234, vendorPrice = 13, age = 0 },
			})
			api.container[0] = {
				[1] = {
					itemID = 2589,
					stackCount = 20,
					hyperlink = "item:2589",
					isBound = false,
				},
			}
			clear_tooltip_info()
			api.fire_item_tooltip(GameTooltip, { getterName = "GetBagItem", getterArgs = { 0, 1 } })
			check(type(HuckAdvice.lastModel) == "table", "tooltip lazily builds the Advice model")
			check(#huck_lines(GameTooltip) >= 2, "first hover of the session paints the Huck block")
		end)

		H.register("dashboard", "huck_debug_tooltip_names_the_nil_check", function()
			load_addon()
			seed_linen()
			clear_tooltip_info()
			api.fire_item_tooltip(GameTooltip)
			api.messages = {}
			api.slash("debug tooltip")
			local line = api.messages[1] or ""
			check(string.find(line, "Huck tooltip:", 1, true) ~= nil, "/huck debug tooltip prints a probe line")
			check(string.find(line, "evidence=nil", 1, true) ~= nil, "probe names a missing evidence lookup")
			check(string.find(line, "item:", 1, true) == nil, "probe does not print item links")

			clear_tooltip_info()
			api.fire_item_tooltip(GameTooltip, { getterName = "GetBagItem", getterArgs = { 0, 1 } })
			api.messages = {}
			api.slash("debug tooltip")
			line = api.messages[1] or ""
			check(string.find(line, "miss=none", 1, true) ~= nil, "successful probe reports miss=none")
			check(string.find(line, "advice=ok", 1, true) ~= nil, "successful probe reports advice=ok")
		end)
	end)()
end

do
	H.register("dashboard", "escape_does_not_close_huck_and_shown_state_restores", function()
		local function special_listed(name)
			local i = 1
			while i <= #UISpecialFrames do
				if UISpecialFrames[i] == name then
					return true
				end
				i = i + 1
			end
			return false
		end
		local function close_special_windows()
			local i = 1
			while i <= #UISpecialFrames do
				local name = UISpecialFrames[i]
				local frame = _G[name]
				if type(frame) == "table" and type(frame.Hide) == "function" then
					frame:Hide()
				end
				i = i + 1
			end
		end

		load_addon()
		api.install_auctionator()
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		check(HuckFrame:IsShown() == false, "first login does not open Huck")
		check(HuckDB.ui.windowShown ~= true, "first login does not persist shown")
		check(special_listed("HuckFrame") ~= true, "HuckFrame is not in UISpecialFrames")
		check(HuckFrame.scripts.OnKeyDown == nil, "HuckFrame has no OnKeyDown Escape handler")

		api.slash("show")
		check(HuckFrame:IsShown() == true, "/huck show opens the dashboard")
		check(HuckDB.ui.windowShown == true, "opening persists windowShown")
		local dummy = CreateFrame("Frame", "HuckEscapeDummy", UIParent)
		UISpecialFrames[#UISpecialFrames + 1] = "HuckEscapeDummy"
		close_special_windows()
		check(dummy:IsShown() == false, "CloseSpecialWindows hides listed frames")
		check(HuckFrame:IsShown() == true, "Escape does not close Huck")
		check(HuckDB.ui.windowShown == true, "Escape does not persist Huck closed")

		click(HuckFrame.settingsBtn)
		check(HuckSettingsDrawer.IsShown() == true, "Settings still opens on a single click")
		click(HuckFrame.settingsBtn)
		check(HuckSettingsDrawer.IsShown() ~= true, "Settings still toggles on a second click")

		click(HuckFrame.titleCollapseBtn)
		check(HuckDashboard.IsCollapsed() == true, "collapse still works on a single click")
		check(HuckDB.ui.windowCollapsed == true, "collapse persists windowCollapsed")
		check(HuckFrame:GetWidth() == 640, "collapsed ticker stays 640 wide")
		click(HuckFrame.tickerCollapse)
		check(HuckDashboard.IsCollapsed() == false, "expand still works on a single click")

		api.now = 40
		HuckFrame.titleBar.scripts.OnMouseUp(HuckFrame.titleBar)
		api.now = 40.2
		HuckFrame.titleBar.scripts.OnMouseUp(HuckFrame.titleBar)
		check(HuckDashboard.IsCollapsed() == true, "double-click title still switches to heads-up")

		HuckFrame:ClearAllPoints()
		HuckFrame:SetPoint("CENTER", UIParent, "CENTER", 80, -40)
		HuckFrame.scripts.OnDragStop(HuckFrame)
		local savedX = HuckDB.ui.windowX
		local savedY = HuckDB.ui.windowY
		check(type(savedX) == "number" and type(savedY) == "number", "drag saves position")

		reload_addon()
		check(HuckFrame:IsShown() == false, "reload recreates Huck hidden")
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		check(HuckFrame:IsShown() == true, "reload restores an open window")
		check(HuckDashboard.IsCollapsed() == true, "reload restores heads-up view")
		check(HuckFrame:GetWidth() == 640, "reload restores collapsed size")
		check(HuckDB.ui.windowX == savedX and HuckDB.ui.windowY == savedY, "reload restores saved position")
		check(special_listed("HuckFrame") ~= true, "reload still leaves Huck out of UISpecialFrames")

		HuckFrame:Hide()
		check(HuckDB.ui.windowShown == true, "a loading-screen hide does not persist closed")
		api.fire("PLAYER_ENTERING_WORLD", false, false)
		check(HuckFrame:IsShown() == true, "loading screen PEW restores an open window")
		check(HuckDashboard.IsCollapsed() == true, "loading screen PEW keeps heads-up view")

		click(HuckFrame.closeBtn)
		check(HuckFrame:IsShown() == false, "close button still hides Huck")
		check(HuckDB.ui.windowShown == false, "close button persists closed")

		api.slash("selfcheck all")
		check(HuckFrame:IsShown() == true, "selfcheck all opens a closed dashboard")
		check(HuckDB.ui.windowShown == false, "selfcheck all does not persist shown")
		check(HuckDB.ui.windowCollapsed == true, "selfcheck all does not persist expanded")

		reload_addon()
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		api.flush()
		check(HuckFrame:IsShown() == false, "a closed window stays closed after reload")
		check(HuckDB.ui.windowShown == false, "closed preference survives reload")
	end)
end

H.register("dashboard", "shots_themes_mode", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()

	local themes = HuckTheme.ListThemes()
	local allIds = HuckShots.ThemeStepIds()
	check(#allIds == #themes * 3, "ThemeStepIds returns 3 steps per registered theme")
	check(allIds[1] == "theme-" .. themes[1].id, "first theme step is full view")
	check(allIds[2] == "theme-" .. themes[1].id .. "-settings", "second theme step is settings drawer view")
	check(allIds[3] == "theme-" .. themes[1].id .. "-collapsed", "third theme step is collapsed view")

	local singleIds = HuckShots.ThemeStepIds("ungoro")
	check(type(singleIds) == "table" and #singleIds == 3, "ThemeStepIds filters to a single theme")
	check(singleIds[1] == "theme-ungoro" and singleIds[2] == "theme-ungoro-settings" and singleIds[3] == "theme-ungoro-collapsed", "single theme step ids match")
	check(HuckShots.ThemeStepIds("not-a-theme") == nil, "ThemeStepIds returns nil for unknown theme")

	HuckTheme.SetTheme("elwynn")
	check(HuckDB.ui.theme == "elwynn", "saved theme starts as elwynn")
	HuckSettingsDrawer.Hide()

	api.messages = {}
	api.slash("shots theme bogus")
	check(HuckShots.IsRunning() ~= true, "unknown theme does not start shots")
	check(type(api.messages[1]) == "string" and string.find(api.messages[1], "unknown theme", 1, true) ~= nil, "unknown theme prints a hint")

	api.screenshotCount = 0
	api.slash("shots themes demo")
	check(HuckShots.IsRunning() == true, "shots themes demo starts")
	check(HuckShots.IsDemo() == true, "shots themes demo enables demo mode")
	local guard = 0
	while HuckShots.IsRunning() == true and guard < 400 do
		guard = guard + 1
		if not api.step() then
			break
		end
	end
	check(HuckShots.IsRunning() ~= true, "shots themes demo finishes")
	check(api.screenshotCount == #themes * 3, "shots themes demo captures 3 shots per theme")
	check(HuckTheme.ActiveThemeId() == "elwynn", "shots themes restores original active theme")
	check(HuckDB.ui.theme == "elwynn", "shots themes does not overwrite persisted theme")
	check(HuckSettingsDrawer.IsShown() ~= true, "shots themes restores original settings drawer state")
	local manifest = HuckDB.shots
	check(type(manifest) == "table" and manifest.mode == "themes", "manifest records mode=themes")
	check(manifest.demo == true, "theme demo manifest records demo=true")
	check(manifest.stepCount == #themes * 3, "theme demo manifest records all steps")
	check(manifest.steps[1].themeId == themes[1].id and manifest.steps[1].variant == "full", "step 1 records themeId and full variant")
	check(manifest.steps[2].variant == "settings" and type(manifest.steps[2].drawerSelfCheck) == "table", "settings step records drawerSelfCheck")
	check(manifest.steps[3].variant == "collapsed" and manifest.steps[3].height == 44, "collapsed step records 44px collapsed height")
	check(HuckDashboard.IsCollapsed() ~= true, "shots themes restores expanded dashboard state after final collapsed step")

	api.fire("PLAYER_LOGOUT")
	check(HuckDB.shots.mode == "themes", "PLAYER_LOGOUT after finished theme run preserves mode=themes")
	check(HuckDB.shots.demo == true, "PLAYER_LOGOUT after finished theme demo preserves demo=true")
	check(HuckDB.shots.stepCount == #themes * 3, "PLAYER_LOGOUT after finished theme demo preserves stepCount")

	HuckSettingsDrawer.Show()
	api.screenshotCount = 0
	api.slash("shots theme ungoro demo")
	check(HuckShots.IsRunning() == true, "shots theme <id> demo starts")
	guard = 0
	while HuckShots.IsRunning() == true and guard < 100 do
		guard = guard + 1
		if not api.step() then
			break
		end
	end
	check(HuckShots.IsRunning() ~= true, "single-theme demo finishes")
	check(api.screenshotCount == 3, "single-theme demo captures 3 screenshots")
	check(HuckTheme.ActiveThemeId() == "elwynn", "single-theme demo restores original theme")
	check(HuckDashboard.IsCollapsed() ~= true, "single-theme demo restores expanded dashboard before drawer")
	check(HuckSettingsDrawer.IsShown() == true, "single-theme demo restores open settings drawer onto expanded dashboard")

	HuckSettingsDrawer.Show()
	api.slash("shots themes demo")
	check(HuckShots.IsRunning() == true, "shots starts before manual stop")
	api.messages = {}
	api.slash("shots stop")
	check(HuckShots.IsRunning() ~= true, "shots stop halts an active run")
	check(api.messages[#api.messages] == "Huck: shots stopped.", "shots stop prints confirmation")
	check(HuckTheme.ActiveThemeId() == "elwynn", "shots stop restores theme")
	check(HuckSettingsDrawer.IsShown() == true, "shots stop restores open settings drawer")
	HuckSettingsDrawer.Hide()
end)
end
